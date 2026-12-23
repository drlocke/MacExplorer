import ExplorerCore
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// The automatic rules of the app (RULE-001 … RULE-012): the list and its changes, watching the
/// folders of the rules that are on, running them one after the other, and the activity list.
///
/// Nothing runs before ``start()``, which only the production app calls. Rules that are off, and
/// an app without rules, cost nothing: there is no watcher and no timer (RULE-010).
///
/// An item is handled in this order: something changes in the folder → half a second later the
/// folder is read → items that are new for the rule and complete are matched → the item is
/// written into the ledger → the actions run as jobs of the file operation engine → the results
/// are written into the ledger, too, so that no rule handles them a second time.
@Observable
@MainActor
public final class RulesCenter {
    /// The rules in the user's order; the first one gets an item first.
    public private(set) var rules: [FileRule] = []
    /// What the rules did, newest first.
    public private(set) var activities: [RuleActivity] = []
    /// Whether the rules run in this app (not in tests, snapshots and headless modes).
    public private(set) var isStarted = false

    private var problems: [UUID: RuleStatus] = [:]
    private var running: UUID?

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private let store: RulesStore
    @ObservationIgnored private var appToken: ObserverToken?
    @ObservationIgnored private var runtimes: [UUID: Runtime] = [:]
    @ObservationIgnored private var pending: [UUID: Reason] = [:]
    @ObservationIgnored private var lastWork: Task<Void, Never>?

    /// The time between a change and reading the folder.
    static let debounceDelay: TimeInterval = 0.5
    /// How often a missing folder is looked for.
    static let missingFolderDelay: TimeInterval = 60
    /// The longest timer of a schedule: a Mac that slept or whose clock changed is noticed then.
    static let longestScheduleDelay: TimeInterval = 900
    /// The most freed files of one run that get a line in the activity list.
    static let freedActivityLimit = 100
    /// The most items the preview lists.
    public static let previewLimit = 200

    /// What the center keeps for a rule that is on.
    private struct Runtime {
        /// Tells this start of the rule from an earlier one whose check still runs.
        let token = UUID()
        var watch: Task<Void, Never>?
        var debounce: ScheduledWork?
        var timer: ScheduledWork?
        var settling = RuleSettling()
        var settlingRounds = 0
        var rate = RuleRateGuard()
        /// Items that did not match a condition about contents, which is slow to check again.
        var rejected: Set<UInt64> = []

        mutating func cancel() {
            watch?.cancel()
            debounce?.cancel()
            timer?.cancel()
            watch = nil
            debounce = nil
            timer = nil
        }
    }

    /// Why a rule runs.
    private enum Reason {
        case automatic
        case scheduled
    }

    init(app: AppModel) {
        self.app = app
        store = app.stores.rules
        rules = store.rules
        activities = store.history.activities
    }

    // MARK: Start and stop

    /// Starts the rules that are on. Only the production app calls this.
    public func start() {
        guard !isStarted, let app else { return }
        isStarted = true
        appToken = app.addObserver { [weak self] event in self?.handle(event) }
        for rule in rules { activate(rule) }
    }

    /// Stops watching and running (the app quits).
    func stop() {
        isStarted = false
        appToken = nil
        pending = [:]
        for id in Array(runtimes.keys) { deactivate(id) }
    }

    private func handle(_ event: AppModelEvent) {
        switch event {
        case .volume(.mounted(let volume)):
            for rule in enabledRules(below: volume.mountPoint.modelPath) { activate(rule) }
        case .volume(.willUnmount(let volume)):
            // A watcher must not keep a drive from being ejected.
            for rule in enabledRules(below: volume.mountPoint.modelPath) {
                deactivate(rule.id)
                runtimes[rule.id] = Runtime()
                problems[rule.id] = .driveMissing(volume.name)
                // Another app can keep the drive from being ejected; then the rule goes on.
                lookAgainLater(rule)
            }
        case .volume(.unmounted(let volume)):
            for rule in enabledRules(below: volume.mountPoint.modelPath) { activate(rule) }
        case .didBecomeActive:
            // Folders come back and permissions change while another app is in front.
            for rule in rules where rule.isEnabled && (problems[rule.id] != nil || rule.trigger.event == .schedule) { activate(rule) }
        case .historyCleared:
            activities = store.history.activities
        default: break
        }
    }

    private func enabledRules(below mountPoint: String) -> [FileRule] {
        rules.filter { $0.isEnabled && Location.path(Location.normalizedPath($0.folderPath), isInside: mountPoint) }
    }

    // MARK: Reading

    /// A rule by identity.
    public func rule(_ id: UUID) -> FileRule? { rules.first { $0.id == id } }

    /// How a rule is doing.
    public func status(of rule: FileRule) -> RuleStatus {
        if let pause = rule.pause { return .paused(pause) }
        if let issue = issues(of: rule).first { return .incomplete(issue) }
        guard rule.isEnabled else { return .off }
        if running == rule.id { return .running }
        if let problem = problems[rule.id] { return problem }
        if rule.onlyFreesSpace, let app, app.cloudSpace.problem(at: rule.folderPath) != nil { return .cloudRefuses(app.cloudName(of: rule.folderPath) ?? "") }
        if let last = activities.first(where: { $0.ruleID == rule.id }), last.failure != nil, last.undoneAt == nil { return .failed(last.itemName) }
        return .active
    }

    /// What keeps a rule from being turned on.
    public func issues(of rule: FileRule) -> [RuleIssue] {
        rule.issues(homeDirectory: app?.homeDirectory.modelPath, isInCloud: app.map { app in { app.cloudIdentifier(of: $0) != nil } })
    }

    /// The names of the user's shortcuts (the menu of Run a Shortcut).
    public func shortcutNames() async -> [String] {
        await app?.services.rules.shortcutNames() ?? []
    }

    // MARK: Changing the list

    /// Adds a rule, off, at the end or after another one.
    @discardableResult
    public func add(_ rule: FileRule, after id: UUID? = nil) -> UUID {
        var rule = rule
        rule.turnOff()
        change { rules in
            let index = id.flatMap { id in rules.firstIndex { $0.id == id } }.map { $0 + 1 } ?? rules.count
            rules.insert(rule, at: index)
        }
        return rule.id
    }

    /// Copies a rule; the copy is off.
    @discardableResult
    public func duplicate(_ id: UUID) -> UUID? {
        guard let rule = rule(id) else { return nil }
        let title = RuleSentence.title(of: rule)
        let titles = Set(rules.map(RuleSentence.title(of:)))
        let name = NameGenerator().uniqueName(for: title, isFolder: true, strategy: .copySuffix) { titles.contains($0) }
        return add(rule.copy(named: name), after: id)
    }

    /// Deletes rules; what they did stays in the activity list.
    public func delete(_ ids: Set<UUID>) {
        for id in ids { deactivate(id) }
        change { $0.removeAll { ids.contains($0.id) } }
        store.updateHistory { history in ids.forEach { history.forget(rule: $0) } }
    }

    /// Moves a rule by a number of places (negative: up).
    @discardableResult
    public func move(_ id: UUID, by offset: Int) -> Bool {
        guard let index = rules.firstIndex(where: { $0.id == id }), rules.indices.contains(index + offset) else { return false }
        change { $0.insert($0.remove(at: index), at: index + offset) }
        return true
    }

    /// Moves a rule in front of another one, or to the end.
    public func move(_ id: UUID, before target: UUID?) {
        guard id != target, let rule = rule(id) else { return }
        change { rules in
            rules.removeAll { $0.id == id }
            rules.insert(rule, at: target.flatMap { target in rules.firstIndex { $0.id == target } } ?? rules.count)
        }
    }

    /// Saves an edited rule. A rule that is on goes on with its new conditions and actions for
    /// items that appear from now on; if something is missing in it, it is turned off.
    public func save(_ rule: FileRule) {
        guard let saved = self.rule(rule.id), saved != rule else { return }
        var rule = rule
        (rule.isEnabled, rule.activeSince, rule.includesExistingItems, rule.pause) = (saved.isEnabled, saved.activeSince, saved.includesExistingItems, saved.pause)
        let isChanged = !rule.behavesLike(saved)
        if isChanged, rule.isEnabled || rule.pause != nil { rule.turnOff() }
        replace(rule)
        guard isChanged, saved.isEnabled else { return }
        deactivate(rule.id)
        if issues(of: rule).isEmpty { turnOn(rule.id, includingExistingItems: false) }
    }

    private func replace(_ rule: FileRule) {
        change { rules in
            if let index = rules.firstIndex(where: { $0.id == rule.id }) { rules[index] = rule }
        }
    }

    private func change(_ body: (inout [FileRule]) -> Void) {
        store.updateRules(body)
        rules = store.rules
    }

    // MARK: Turning on and off

    /// Turns a rule on. Items that are in the folder already are handled only with
    /// `includingExistingItems` (RULE-008). Returns `false` when something is missing.
    @discardableResult
    public func turnOn(_ id: UUID, includingExistingItems: Bool) -> Bool {
        guard let app, var rule = rule(id), issues(of: rule).isEmpty else { return false }
        deactivate(id)
        rule.turnOn(at: app.scheduler.date, includingExistingItems: includingExistingItems)
        replace(rule)
        store.updateHistory { history in
            history.forget(rule: id)
            history.lastRuns[id] = rule.activeSince
        }
        problems[id] = nil
        let enabled = rule
        // What the folder holds now is what the rule leaves alone; reading it comes before the
        // first run in the same queue.
        serialize { [weak self] in
            if !includingExistingItems { await self?.recordBaseline(enabled) }
            guard let self, self.rule(id) == enabled else { return }
            self.activate(enabled)
        }
        return true
    }

    /// Turns a rule off.
    public func turnOff(_ id: UUID) {
        guard var rule = rule(id) else { return }
        deactivate(id)
        rule.turnOff()
        replace(rule)
    }

    private func recordBaseline(_ rule: FileRule) async {
        guard let listing = try? await scanner(for: rule)?.list() else { return }
        store.updateHistory { history in
            var baseline = RuleBaseline()
            baseline.update(with: listing.all, event: rule.trigger.event)
            history.baselines[rule.id] = baseline
        }
    }

    // MARK: Watching

    private func activate(_ rule: FileRule) {
        guard isStarted, rule.isEnabled, let app else { return }
        deactivate(rule.id)
        let runtime = Runtime()
        runtimes[rule.id] = runtime
        let fileSystem = app.services.fileSystem
        Task { [weak self] in
            let problem = await Self.problem(withFolder: rule.folderPath, fileSystem: fileSystem)
            guard let self, self.isStarted, self.runtimes[rule.id]?.token == runtime.token, self.rule(rule.id)?.isEnabled == true else { return }
            self.problems[rule.id] = problem
            if problem == nil { self.watch(rule) } else { self.lookAgainLater(rule) }
        }
    }

    private func deactivate(_ id: UUID) {
        runtimes[id]?.cancel()
        runtimes[id] = nil
        pending[id] = nil
        problems[id] = nil
    }

    private func watch(_ rule: FileRule) {
        guard let app else { return }
        switch rule.trigger.event {
        case .manual: break
        case .driveConnected: enqueue(rule.id, .automatic)
        case .schedule: armSchedule(rule)
        case .itemAdded, .itemChanged:
            let changes = app.services.rules.changes(in: URL(filePath: rule.folderPath, directoryHint: .isDirectory), includesSubfolders: rule.includesSubfolders)
            runtimes[rule.id]?.watch = Task { [weak self] in
                for await _ in changes {
                    guard !Task.isCancelled else { return }
                    self?.folderChanged(rule.id)
                }
            }
            // Items that arrived while MacExplorer was not running, or before the watcher ran.
            enqueue(rule.id, .automatic)
        }
    }

    private func folderChanged(_ id: UUID) {
        guard let app, runtimes[id] != nil, runtimes[id]?.debounce == nil else { return }
        runtimes[id]?.debounce = app.scheduler.schedule(after: Self.debounceDelay) { [weak self] in
            self?.runtimes[id]?.debounce = nil
            self?.enqueue(id, .automatic)
        }
    }

    private func lookAgainLater(_ rule: FileRule) {
        guard let app, runtimes[rule.id] != nil else { return }
        runtimes[rule.id]?.watch?.cancel()
        runtimes[rule.id]?.timer?.cancel()
        runtimes[rule.id]?.timer = app.scheduler.schedule(after: Self.missingFolderDelay) { [weak self] in
            guard let self, let rule = self.rule(rule.id) else { return }
            self.activate(rule)
        }
    }

    private func armSchedule(_ rule: FileRule) {
        guard let app, runtimes[rule.id] != nil else { return }
        let now = app.scheduler.date
        let last = store.history.lastRuns[rule.id] ?? rule.activeSince ?? now
        if rule.trigger.schedule.isDue(lastRun: last, now: now, calendar: .current) { return enqueue(rule.id, .scheduled) }
        let delay = rule.trigger.schedule.next(after: now, calendar: .current).timeIntervalSince(now)
        runtimes[rule.id]?.timer?.cancel()
        runtimes[rule.id]?.timer = app.scheduler.schedule(after: min(max(delay, 1), Self.longestScheduleDelay)) { [weak self] in
            guard let self, let rule = self.rule(rule.id), rule.isEnabled else { return }
            self.armSchedule(rule)
        }
    }

    // MARK: Running

    /// Runs work after everything that was started before it: rules never work at the same time.
    private func serialize(_ body: @escaping @MainActor () async -> Void) {
        let previous = lastWork
        lastWork = Task {
            await previous?.value
            await body()
        }
    }

    /// Waits until everything that was started is done (tests, quitting).
    public func waitUntilIdle() async {
        while true {
            let work = lastWork
            await work?.value
            if lastWork == work { return }
        }
    }

    private func enqueue(_ id: UUID, _ reason: Reason) {
        let isNew = pending.updateValue(reason, forKey: id) == nil
        guard isNew else { return }
        serialize { [weak self] in
            // Several waiting rules run in the order of the list, whichever was woken first.
            guard let self, let next = self.rules.first(where: { self.pending[$0.id] != nil }), let reason = self.pending.removeValue(forKey: next.id) else { return }
            await self.run(next, reason: reason)
        }
    }

    private func run(_ rule: FileRule, reason: Reason) async {
        guard isStarted, rule.isEnabled, runtimes[rule.id] != nil, let app, let scanner = scanner(for: rule) else { return }
        let listing: RuleScanner.Listing
        do {
            listing = try await scanner.list()
        } catch {
            let problem = await Self.problem(withFolder: rule.folderPath, fileSystem: app.services.fileSystem)
            problems[rule.id] = problem ?? .noPermission(RuleSentence.folderName(rule.folderPath))
            return lookAgainLater(rule)
        }
        guard isCurrent(rule) else { return }
        problems[rule.id] = listing.isTruncated ? .tooManyItems : nil
        guard !listing.isTruncated else { return lookAgainLater(rule) }

        let history = store.history
        // The folder could not be read when the rule was turned on: what it holds now counts as existing.
        let baseline = history.baselines[rule.id] ?? rule.firstBaseline(for: listing.all)
        var waiting: Set<UInt64> = []
        var handled = 0
        for item in listing.finished where rule.isTriggered(by: item, baseline: baseline) {
            let key = RuleItemKey(item)
            guard rule.looksAgain || !history.ledger.hasHandled(key, rule: rule.id, event: rule.trigger.event),
                  runtimes[rule.id]?.rejected.contains(key.version) != true else { continue }
            let contents = await scanner.contentSignature(of: item)
            guard isCurrent(rule) else { return }
            guard runtimes[rule.id]?.settling.isSettled(item, contents: contents, now: app.scheduler.date) == true else {
                waiting.insert(key.path)
                continue
            }
            guard let match = await scanner.match(item) else {
                waiting.insert(key.path)
                // The contents of a file in the cloud were not read; it gets its turn once it is here.
                if scanner.matcher.query.restrictsContents, !item.isCloudOnly { runtimes[rule.id]?.rejected.insert(key.version) }
                continue
            }
            guard isCurrent(rule) else { return }
            let plan = scanner.planner.plan(for: match)
            if plan.downloadsItem(cloudRoot: { app.cloudIdentifier(of: $0) }) {
                // RULE-014: a rule never downloads a file. It is handled when it was downloaded.
                waiting.insert(key.path)
                continue
            }
            if rule.looksAgain {
                guard !plan.isEmpty else { continue }
                running = rule.id
                let goesOn = await freeSpace(match, with: scanner.planner, activityCount: &handled)
                running = nil
                guard isCurrent(rule) else { return }
                guard goesOn else { break }
                continue
            }
            // Existing items the user confirmed are no sign of a rule gone wild.
            let isExisting = rule.includesExistingItems && (item.dateAdded ?? item.dateCreated ?? .distantPast) < (rule.activeSince ?? .distantPast)
            if !isExisting, let pause = runtimes[rule.id]?.rate.record(key, event: rule.trigger.event, at: app.scheduler.date) {
                return self.pause(rule, reason: pause, item: item)
            }
            running = rule.id
            await handle(match, with: scanner.planner)
            running = nil
            handled += 1
            guard isCurrent(rule) else { return }
        }
        finish(rule, reason: reason, listing: listing, waiting: waiting)
        if handled > 0 { Log.ops.info("Automatic rule handled \(handled, privacy: .public) items") }
    }

    private func finish(_ rule: FileRule, reason: Reason, listing: RuleScanner.Listing, waiting: Set<UInt64>) {
        guard let app else { return }
        let items = listing.all.filter { item in
            RuleBaseline.needsBaseline(item, event: rule.trigger.event)
        }
        let old = store.history.baselines[rule.id] ?? RuleBaseline()
        var new = RuleBaseline()
        new.update(with: items, event: rule.trigger.event)
        // Items that are not complete yet, or do not match yet, stay as they were known.
        let unfinished = Set(items.map(\.url)).subtracting(listing.finished.map(\.url)).map { RuleItemKey.path(of: $0) }
        new.keep(from: old, for: waiting.union(unfinished))
        if new != store.history.baselines[rule.id] || reason == .scheduled {
            store.updateHistory { history in
                history.baselines[rule.id] = new
                if reason == .scheduled { history.lastRuns[rule.id] = app.scheduler.date }
            }
        }
        runtimes[rule.id]?.settling.keep(only: Set(listing.finished.map(\.url.modelPath)))
        if runtimes[rule.id]?.settling.isWaiting == true {
            // Look again soon, then less and less often while a long copy runs.
            let rounds = runtimes[rule.id]?.settlingRounds ?? 0
            runtimes[rule.id]?.settlingRounds = rounds + 1
            runtimes[rule.id]?.debounce?.cancel()
            runtimes[rule.id]?.debounce = app.scheduler.schedule(after: min(RuleSettling.quietTime + 0.2 + Double(rounds), 15)) { [weak self] in
                self?.runtimes[rule.id]?.debounce = nil
                self?.enqueue(rule.id, reason)
            }
        } else {
            runtimes[rule.id]?.settlingRounds = 0
            if rule.trigger.event == .schedule { armSchedule(rule) }
        }
    }

    /// Whether a rule is still on and unchanged after an `await`.
    private func isCurrent(_ rule: FileRule) -> Bool {
        isStarted && self.rule(rule.id).map { $0.isEnabled && $0.behavesLike(rule) } == true && runtimes[rule.id] != nil
    }

    private func pause(_ rule: FileRule, reason: RulePause.Reason, item: FileItem) {
        guard let app, var paused = self.rule(rule.id) else { return }
        deactivate(rule.id)
        paused.turnOff()
        paused.pause = RulePause(reason: reason, date: app.scheduler.date, itemName: item.displayName)
        replace(paused)
        Log.ops.notice("Automatic rule paused itself: \(reason.rawValue, privacy: .public)")
        let request = UserNotificationRequest(id: UUID(), title: RuleSentence.title(of: rule), body: paused.pause?.message ?? "", action: .none)
        if let presenter = app.notifications { Task { await presenter.post(request) } }
    }

    /// Runs the actions on one item and remembers it.
    private func handle(_ item: FileItem, with planner: RulePlanner) async {
        guard let app else { return }
        let rule = planner.rule
        let key = RuleItemKey(item)
        let rules = store.history.ledger.rules(for: key).union([rule.id])
        // First the ledger, then the action: after a crash an item is rather left alone than
        // handled twice.
        store.updateHistory { $0.ledger.record(key, rules: rules) }
        guard !planner.plan(for: item).isEmpty else { return }
        let result = await RuleRunner(app: app, planner: planner).run(on: item)
        await remember(result.results, rules: rules)
        store.updateHistory { $0.add([result.activity]) }
        activities = store.history.activities
    }

    /// Frees the space of one item for a rule that looks again and again (RULE-013). The ledger
    /// stays out of it, and files that have to stay are no news; what was freed is, up to a limit,
    /// so that the activity list keeps what can be undone. `false`: the cloud refuses.
    private func freeSpace(_ item: FileItem, with planner: RulePlanner, activityCount: inout Int) async -> Bool {
        guard let app else { return false }
        guard app.cloudSpace.problem(at: item.url.modelPath) == nil else { return false }
        let result = await RuleRunner(app: app, planner: planner).run(on: item)
        if result.activity.steps.contains(where: { $0.outcome != .skipped }) {
            activityCount += 1
            if activityCount <= Self.freedActivityLimit {
                store.updateHistory { $0.add([result.activity]) }
                activities = store.history.activities
            }
        }
        return app.cloudSpace.problem(at: item.url.modelPath) == nil
    }

    /// Writes the results of a rule into the ledger with every rule that had a part in them.
    private func remember(_ results: [URL], rules: Set<UUID>) async {
        guard let app else { return }
        for url in Set(results) {
            guard let item = try? await app.services.fileSystem.item(at: url) else { continue }
            let key = RuleItemKey(item)
            store.updateHistory { $0.ledger.record(key, rules: rules) }
        }
    }

    private func scanner(for rule: FileRule) -> RuleScanner? {
        guard let app else { return nil }
        let compiler = RuleQueryCompiler(now: app.scheduler.date, calendar: .current) { [search = app.services.search] in search.parse($0) }
        let query = compiler.query(for: rule.conditions)
        let request = SearchRequest(query: "", scope: .folder(URL(filePath: rule.folderPath, directoryHint: .isDirectory)))
        let matcher = app.services.search.matcher(for: request, settings: SearchSettings(app.settings), query: query)
        return RuleScanner(rule: rule, planner: RulePlanner(rule: rule), matcher: matcher, fileSystem: app.services.fileSystem, metadata: app.services.metadata)
    }

    // MARK: Preview and Run Now

    /// The items in the folder that match a rule right now, and what would happen to each
    /// (RULE-007). Changes nothing; also works for rules that are off or not saved yet.
    public func preview(of rule: FileRule) async -> RulePreview {
        var preview = RulePreview()
        // Missing actions do not hide which items match, so the user can go on step by step.
        let issues = issues(of: rule)
        if let issue = issues.first {
            preview.problem = .incomplete(issue)
            for issue in issues {
                switch issue {
                case .noFolder, .protectedFolder, .homeWithSubfolders, .incompleteCondition, .unsupportedPart: return preview
                case .folderNotOnDrive, .noActions, .incompleteAction, .actionAfterTrash, .protectedTarget, .notInCloud: break
                }
            }
        }
        guard let app, let scanner = scanner(for: rule) else { return preview }
        do {
            let listing = try await scanner.list()
            preview.itemCount = listing.finished.count
            var claimed: Set<String> = []
            for item in listing.finished {
                try Task.checkCancellation()
                guard let match = await scanner.match(item) else { continue }
                let plan = scanner.planner.plan(for: match)
                guard !plan.isEmpty || !issues.isEmpty else { continue }
                preview.matchCount += 1
                guard preview.items.count < Self.previewLimit else { continue }
                let conflict = await conflict(of: plan, policy: rule.conflicts, claimed: &claimed, fileSystem: app.services.fileSystem)
                preview.items.append(RulePreview.Item(plan: plan, conflict: conflict, obstacle: await obstacle(of: plan)))
            }
            if listing.isTruncated { preview.problem = .tooManyItems }
        } catch is CancellationError {
            return preview
        } catch {
            preview.problem = await Self.problem(withFolder: rule.folderPath, fileSystem: app.services.fileSystem)
                ?? .noPermission(RuleSentence.folderName(rule.folderPath))
        }
        return preview
    }

    /// Why a rule leaves a matching item alone although there is something to do (RULE-013, RULE-014).
    private func obstacle(of plan: RulePlan) async -> String? {
        guard let app else { return nil }
        if plan.downloadsItem(cloudRoot: { app.cloudIdentifier(of: $0) }) { return loc("rules.preview.cloudOnly") }
        guard plan.steps.contains(.freeUpSpace(afterUpload: false)), let obstacle = await app.services.cloudSpace?.obstacle(for: plan.item.url) else { return nil }
        return loc("rules.preview.staysLocal \(obstacle.text)")
    }

    private func conflict(of plan: RulePlan, policy: RuleConflictPolicy, claimed: inout Set<String>, fileSystem: any FileSystemAccess) async -> RulePreview.Conflict? {
        let start = RuleItemState(item: plan.item)
        guard plan.result.path != start.path, plan.steps.last != .moveToTrash else { return nil }
        let isCaseChange = plan.result.path.compare(start.path, options: .caseInsensitive) == .orderedSame
        func isTaken(_ path: String) async -> Bool {
            if claimed.contains(path.lowercased()) { return true }
            if isCaseChange { return false }
            let existing = try? await fileSystem.item(at: URL(filePath: path))
            return existing != nil
        }
        guard await isTaken(plan.result.path) else {
            claimed.insert(plan.result.path.lowercased())
            return nil
        }
        switch policy {
        case .skip: return .skipped
        case .replace: return .replaces
        case .keepBoth:
            var result = plan.result
            for candidate in NameGenerator().candidates(for: plan.result.name, isFolder: plan.item.isFolderLike, strategy: .numbered) {
                result.name = candidate
                if await !isTaken(result.path) { break }
            }
            claimed.insert(result.path.lowercased())
            return .renamed(result.name)
        }
    }

    /// Runs a rule once on every matching item in its folder, whether it is on or not (RULE-002).
    /// Returns how many items it handled.
    @discardableResult
    public func runNow(_ id: UUID) async -> Int {
        var count = 0
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            serialize { [weak self] in
                count = await self?.runOnce(id) ?? 0
                continuation.resume()
            }
        }
        return count
    }

    private func runOnce(_ id: UUID) async -> Int {
        guard let app, let rule = rule(id), issues(of: rule).isEmpty, let scanner = scanner(for: rule), let listing = try? await scanner.list(), !listing.isTruncated
        else { return 0 }
        running = id
        defer { running = nil }
        // The user asks for it now, so a cloud that refused gets another chance.
        if rule.onlyFreesSpace, let cloud = app.cloudIdentifier(of: rule.folderPath) { app.cloudSpace.tryAgain(cloud) }
        var settling = RuleSettling()
        var ready: [FileItem] = []
        var unsettled: [FileItem] = []
        for item in listing.finished {
            let contents = await scanner.contentSignature(of: item)
            if settling.isSettled(item, contents: contents, now: app.scheduler.date) { ready.append(item) } else { unsettled.append(item) }
        }
        if !unsettled.isEmpty {
            // One more look; what still changes then is left out.
            await wait(RuleSettling.quietTime + 0.1)
            for item in unsettled {
                guard let current = try? await app.services.fileSystem.item(at: item.url) else { continue }
                let contents = await scanner.contentSignature(of: current)
                if settling.isSettled(current, contents: contents, now: app.scheduler.date) { ready.append(item) }
            }
        }
        var count = 0
        for item in ready {
            guard !Task.isCancelled, self.rule(id)?.behavesLike(rule) == true else { break }
            // An earlier item may have taken this one along (a folder with its contents).
            guard let match = await scanner.match(item), (try? await app.services.fileSystem.item(at: item.url)) != nil else { continue }
            let plan = scanner.planner.plan(for: match)
            guard !plan.isEmpty, !plan.downloadsItem(cloudRoot: { app.cloudIdentifier(of: $0) }) else { continue }
            guard rule.looksAgain else {
                await handle(match, with: scanner.planner)
                count += 1
                continue
            }
            guard await freeSpace(match, with: scanner.planner, activityCount: &count) else { break }
        }
        return count
    }

    private func wait(_ delay: TimeInterval) async {
        guard let app else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            app.scheduler.schedule(after: delay) { continuation.resume() }
        }
    }

    // MARK: Undo and activity

    /// Undoes what a rule did with an item, last step first (RULE-007). The item is then left
    /// alone by the rules that handled it. Returns the problem, or `nil`.
    public func undo(_ activityID: UUID) async -> String? {
        guard let app, let activity = activities.first(where: { $0.id == activityID }), activity.canUndo else { return loc("rules.undo.impossible") }
        var problem: String?
        var left = activity.undo
        while let record = left.last {
            let remaining: [Int]?
            switch await app.services.undo.validate(record) {
            case .ready: remaining = nil
            case .partial(let items), .volumePartlyDisconnected(_, let items): remaining = items
            case .volumeDisconnected(let name): problem = loc("rules.status.driveMissing \(name)"); remaining = []
            case .noLongerInTrash: problem = loc("rules.undo.notInTrash"); remaining = []
            case .needsConfirmation: problem = loc("rules.undo.changed"); remaining = []
            case .impossible: problem = loc("rules.undo.impossible"); remaining = []
            }
            guard problem == nil else { break }
            let job = app.services.undo.job(for: record, onlyItems: remaining)
            let outcome = await app.operations.performAutomatically(job, conflicts: .keepBoth, destination: nil)
            guard let outcome, outcome.failures.isEmpty, !outcome.wasCancelled else {
                problem = outcome?.failures.first?.error.message ?? loc("rules.undo.impossible")
                break
            }
            left.removeLast()
            await remember(outcome.affectedItems + outcome.createdItems, rules: Set(rules.map(\.id)))
        }
        await remember([URL(filePath: activity.sourcePath)], rules: Set(rules.map(\.id)))
        let rest = left
        let date = app.scheduler.date
        store.updateHistory { history in
            guard let index = history.activities.firstIndex(where: { $0.id == activityID }) else { return }
            history.activities[index].undo = rest
            if rest.isEmpty { history.activities[index].undoneAt = date }
        }
        activities = store.history.activities
        return problem
    }

    /// Empties the activity list.
    public func clearActivity() {
        store.clearActivity()
        activities = []
    }

    // MARK: Export and import

    /// The rules as a file for another Mac or person.
    public func exportData(_ ids: Set<UUID>) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(RuleExport(rules: rules.filter { ids.contains($0.id) }.map { $0.copy() }))
    }

    /// Adds the rules of a file; they are off (RULE-008). Returns their identities, or `nil` when
    /// the file holds no rules.
    public func importRules(_ data: Data) -> [UUID]? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let export = try? decoder.decode(RuleExport.self, from: data), !export.rules.isEmpty else { return nil }
        return export.rules.map { add($0.copy()) }
    }

    // MARK: Folders

    /// What is wrong with a watched folder.
    static func problem(withFolder path: String, fileSystem: any FileSystemAccess) async -> RuleStatus? {
        if let drive = await missingDrive(of: path, fileSystem: fileSystem) { return .driveMissing(drive) }
        let name = RuleSentence.folderName(path)
        do {
            let item = try await fileSystem.item(at: URL(filePath: path, directoryHint: .isDirectory))
            return item.isFolderLike ? nil : .folderMissing(name)
        } catch {
            return (error as? ExplorerError)?.kind == .accessDenied ? .noPermission(name) : .folderMissing(name)
        }
    }

    /// The name of the drive a path is on when it is not connected.
    static func missingDrive(of path: String, fileSystem: any FileSystemAccess) async -> String? {
        let components = Location.normalizedPath(path).split(separator: "/")
        guard components.count >= 2, components[0] == "Volumes" else { return nil }
        let mountPoint = "/Volumes/" + components[1]
        // An unmounted drive can leave an empty folder behind, which is on the startup disk.
        guard (try? await fileSystem.item(at: URL(filePath: mountPoint, directoryHint: .isDirectory))) != nil,
              let info = try? await fileSystem.volumeInfo(for: URL(filePath: mountPoint, directoryHint: .isDirectory)), info.mountPoint.modelPath != "/"
        else { return FileNameCodec.display(fromPOSIX: String(components[1])) }
        return nil
    }
}

/// The file Export writes.
nonisolated struct RuleExport: Codable {
    var format = "MacExplorer rules"
    var version = 1
    var rules: [FileRule]
}
