import ExplorerCore
import ExplorerOperations
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// What came of freeing many files (DEV-212).
public nonisolated struct CloudSpaceSummary: Hashable, Sendable {
    /// The files that are only in the cloud now, and the space that is free.
    public var freed = CloudSpaceSurvey.Tally()
    /// The files that had to stay after all, by reason.
    public var stayed: [CloudSpaceObstacle: Int] = [:]
    /// How often the cloud refused, or nothing happened.
    public var refusedCount = 0
    /// How many files had their turn.
    public var checkedCount = 0
    /// The cloud refused several times in a row, so the rest was not tried.
    public var isStoppedByCloud = false
    /// The user cancelled; the rest was not tried.
    public var wasCancelled = false

    /// Nothing happened yet.
    public init() {}
}

/// Frees the space of files that came into a cloud through MacExplorer, once they are uploaded
/// (DEV-210), and keeps track of clouds that refuse to free space.
///
/// Nothing runs before ``start()``, which only the production app calls. What is still to be freed
/// is in a file, so it survives a restart. There is one timer, set to the next file that is worth
/// a look: soon after a copy, then less and less often, at most once an hour. While MacExplorer
/// copies, and in Low Power Mode, nothing is freed.
@Observable
@MainActor
public final class CloudSpaceCenter {
    /// The clouds that did not free space several times in a row, with the reason, by cloud
    /// identifier. MacExplorer does not ask them again until the user wants to (DEV-211).
    public private(set) var problems: [String: CloudSpaceStanding.Problem] = [:]
    /// How many files and folders wait.
    public private(set) var waitingCount = 0
    /// Whether space is freed in this app (not in tests, snapshots and headless modes).
    public private(set) var isStarted = false

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private let store: CloudSpaceStore
    @ObservationIgnored private var appToken: ObserverToken?
    @ObservationIgnored private var uploads: Task<Void, Never>?
    @ObservationIgnored private var timer: ScheduledWork?
    @ObservationIgnored private var work: Task<Void, Never>?

    /// How long to wait while MacExplorer is busy or the Mac has to save energy.
    static let busyDelay: TimeInterval = 120
    /// The longest timer; a changed clock is noticed then.
    static let longestDelay: TimeInterval = 3_600
    /// The most tickets of one look; the next look follows shortly after.
    static let batchSize = 50
    /// How often the status of an item may be unknown before that counts as a refusal.
    static let unknownRounds = 3
    /// Dates of a folder and of its files come from different clocks.
    static let dateTolerance: TimeInterval = 5

    init(app: AppModel) {
        self.app = app
        store = app.stores.cloudSpace
        publish()
    }

    private var service: (any CloudSpaceServicing)? { app?.services.cloudSpace }

    // MARK: Start and stop

    /// Starts freeing space. Only the production app calls this.
    public func start() {
        guard !isStarted, let app, service != nil else { return }
        isStarted = true
        appToken = app.addObserver { [weak self] event in self?.handle(event) }
        if let events = app.services.cloud?.uploadEvents() {
            uploads = Task { [weak self] in
                for await event in events {
                    guard case .finished = event else { continue }
                    self?.uploadsEnded()
                }
            }
        }
        arm()
    }

    /// Stops (the app quits). What is still to be freed stays in the store.
    func stop() {
        isStarted = false
        appToken = nil
        uploads?.cancel()
        timer?.cancel()
        work?.cancel()
        (uploads, timer, work) = (nil, nil, nil)
    }

    private func handle(_ event: AppModelEvent) {
        switch event {
        case .settingsChanged(let keys) where keys.isEmpty || keys.contains(AppSettings.Keys.filesCloudFreeAfterUpload.name):
            dropTicketsOfClosedClouds()
        case .cloudRootsChanged:
            Task { [weak self] in
                guard let self, let clouds = await self.service?.clouds() else { return }
                self.change { $0.keep(clouds: Set(clouds.map(\.id))) }
            }
        case .didBecomeActive: arm()
        default: break
        }
    }

    /// The user turned the setting of a cloud off: what waits because of it is forgotten.
    private func dropTicketsOfClosedClouds() {
        guard let app else { return }
        let closed = Set(store.queue.tickets.map(\.cloudID)).filter { app.settings.files.cloudFreePolicy(for: $0) == .never }
        guard !closed.isEmpty else { return }
        change { queue in closed.forEach { queue.removeTickets(of: .setting, cloudID: $0) } }
        arm()
    }

    private func uploadsEnded() {
        guard let app else { return }
        change { queue in
            for cloud in Set(queue.tickets.map(\.cloudID)) { queue.uploadsEnded(in: cloud, at: app.scheduler.date) }
        }
        arm()
    }

    // MARK: What came into a cloud

    /// The kinds of operations that put new contents into a folder.
    private static let kinds: Set<FileOperationKind> = [.copy, .move, .duplicate, .newDocument, .pasteAsNewFile, .compress, .extract]

    /// Remembers what an operation put into a cloud whose space is freed after the upload, and
    /// follows waiting items that were moved.
    func operationFinished(_ outcome: OperationOutcome, kind: FileOperationKind) {
        guard isStarted, let app else { return }
        func path(_ path: String) -> String { URL(filePath: path).modelPath }
        let moves = (outcome.undo?.items ?? []).compactMap { item -> (from: String, to: String)? in
            guard case .path(let before) = item.before, case .path(let after) = item.after, before.path != after.path else { return nil }
            return (path(before.path), path(after.path))
        }
        var isWithinCloud: Set<String> = []
        for move in moves {
            let target = app.cloudIdentifier(of: move.to)
            guard target == app.cloudIdentifier(of: move.from) else { continue }
            isWithinCloud.insert(move.to)
        }
        if !moves.isEmpty, !store.queue.tickets.isEmpty {
            change { queue in
                for move in moves {
                    queue.follow(from: move.from, to: move.to)
                    // It left its cloud: that cloud has nothing to free any more.
                    if !isWithinCloud.contains(move.to) { queue.remove(move.to) }
                }
            }
        }
        guard Self.kinds.contains(kind) else { return }
        let produced = kind == .move ? moves.map(\.to) : outcome.createdItems.map(\.modelPath)
        var new: [String: [String]] = [:]
        for path in produced where !isWithinCloud.contains(path) {
            guard let cloud = app.cloudIdentifier(of: path), app.settings.files.cloudFreePolicy(for: cloud) != .never else { continue }
            new[cloud, default: []].append(path)
        }
        guard !new.isEmpty else { return }
        change { queue in
            for (cloud, paths) in new { queue.add(paths, cloudID: cloud, origin: .setting, at: app.scheduler.date) }
        }
        arm()
    }

    /// An automatic rule wants a file to be freed as soon as it is uploaded (RULE-013).
    /// `false`: the file is in no cloud.
    @discardableResult
    func freeAfterUpload(_ url: URL) -> Bool {
        guard let app, let cloud = app.cloudIdentifier(of: url.modelPath) else { return false }
        change { $0.add([url.modelPath], cloudID: cloud, origin: .rule, at: app.scheduler.date) }
        arm()
        return true
    }

    // MARK: Freeing

    /// Frees one file or package now and keeps track of refusals. `nil`: the cloud refused before,
    /// so it is not asked again.
    func free(_ url: URL) async -> CloudSpaceOutcome? {
        guard let app, let service, let cloud = app.cloudIdentifier(of: url.modelPath) else { return .skipped(.notInCloud) }
        guard !store.queue.isSuspended(cloud) else { return nil }
        let outcome = await service.free(url)
        record(outcome, in: cloud)
        return outcome
    }

    /// Frees files one after the other because the user asked for it (Free Up Space in a whole
    /// cloud, DEV-212), the largest first. A cloud that refused before gets another chance; it is
    /// left alone again when it keeps refusing. Cancelling the task stops after the current file.
    public func free(_ files: [CloudSpaceSurvey.File], in cloud: CloudProvider, progress: (CloudSpaceSummary) -> Void = { _ in }) async -> CloudSpaceSummary {
        var summary = CloudSpaceSummary()
        guard let app, let service else { return summary }
        change { $0.resume(cloud.id, at: app.scheduler.date) }
        for file in files.sorted(by: { $0.bytes > $1.bytes }) {
            if Task.isCancelled {
                summary.wasCancelled = true
                break
            }
            let outcome = await service.free(URL(filePath: file.path))
            switch outcome {
            case .freed(let bytes):
                summary.freed.add(bytes)
                change { $0.recordSuccess(in: cloud.id) }
            case .alreadyCloudOnly: break
            case .skipped(let obstacle): summary.stayed[obstacle, default: 0] += 1
            case .refused, .noEffect:
                summary.refusedCount += 1
                // The sheet says it; a notification would say it twice.
                summary.isStoppedByCloud = change { $0.recordRefusal(in: cloud.id, problem: .refused) }
            }
            summary.checkedCount += 1
            if summary.isStoppedByCloud { break }
            progress(summary)
        }
        arm()
        return summary
    }

    /// Whether a cloud refused to free space, so MacExplorer stopped asking.
    public func problem(at path: String) -> CloudSpaceStanding.Problem? {
        app?.cloudIdentifier(of: path).flatMap { problems[$0] }
    }

    /// The user wants MacExplorer to ask a cloud again.
    public func tryAgain(_ cloudID: String) {
        guard let app else { return }
        change { $0.resume(cloudID, at: app.scheduler.date) }
        arm()
    }

    private func record(_ outcome: CloudSpaceOutcome, in cloud: String) {
        if case .freed = outcome { change { $0.recordSuccess(in: cloud) } }
        if outcome.isRefusal { recordRefusal(.refused, in: cloud) }
    }

    private func recordRefusal(_ problem: CloudSpaceStanding.Problem, in cloud: String) {
        guard change({ $0.recordRefusal(in: cloud, problem: problem) }) else { return }
        Log.ops.notice("A cloud does not free space: \(problem.rawValue, privacy: .public)")
        report(problem, in: cloud)
    }

    /// Tells the user once that a cloud does not free space, and offers to open its app.
    private func report(_ problem: CloudSpaceStanding.Problem, in cloudID: String) {
        guard let service else { return }
        Task { [weak self] in
            guard let cloud = await service.clouds().first(where: { $0.id == cloudID }), let self, let app = self.app else { return }
            var request = UserNotificationRequest(id: UUID(), title: loc("cloudSpace.problem.title \(cloud.displayName)"),
                                                  body: Self.explanation(of: problem, cloudName: cloud.displayName), action: .none)
            if cloud.appBundleIdentifier != nil { request.buttons = [.init(id: "openCloudApp", title: cloud.openAppTitle)] }
            app.postNotification(request) { button in
                guard button == "openCloudApp" else { return }
                Task { _ = await service.openApp(of: cloud) }
            }
        }
    }

    /// What a problem means and what helps, in plain words.
    public static func explanation(of problem: CloudSpaceStanding.Problem, cloudName: String) -> String {
        switch problem {
        case .refused: loc("cloudSpace.problem.refused \(cloudName)")
        case .unknownStatus: loc("cloudSpace.problem.unknownStatus \(cloudName)")
        }
    }

    // MARK: Looking at what waits

    @discardableResult
    private func change<T: Sendable>(_ body: (inout CloudSpaceQueue) -> T) -> T {
        let result = store.update(body)
        publish()
        return result
    }

    private func publish() {
        let queue = store.queue
        let new = queue.standings.compactMapValues(\.problem)
        if new != problems { problems = new }
        if queue.tickets.count != waitingCount { waitingCount = queue.tickets.count }
    }

    /// Sets the timer to the next ticket.
    private func arm(after minimum: TimeInterval = 1) {
        guard isStarted, work == nil, let app else { return }
        timer?.cancel()
        timer = nil
        guard let next = store.queue.nextLook else { return }
        let delay = min(max(next.timeIntervalSince(app.scheduler.date), minimum), Self.longestDelay)
        timer = app.scheduler.schedule(after: delay) { [weak self] in
            self?.timer = nil
            self?.look()
        }
    }

    /// Whether nothing speaks against working in the background now.
    private var isCalm: Bool {
        guard let app else { return false }
        return app.operations.activeJobs.isEmpty && !app.resources.isLowPowerModeEnabled && !app.resources.pausesFolderSizes
    }

    private func look() {
        guard isStarted, work == nil else { return }
        guard isCalm else { return arm(after: Self.busyDelay) }
        work = Task { [weak self] in
            let isDone = await self?.processDueTickets() ?? true
            guard let self, !Task.isCancelled else { return }
            self.work = nil
            self.arm(after: isDone ? 1 : Self.busyDelay)
        }
    }

    /// Waits until the current look ended (tests).
    func waitUntilIdle() async {
        while let work {
            await work.value
            if self.work == work { return }
        }
    }

    /// Returns `false` when something came in between and the rest has to wait.
    private func processDueTickets() async -> Bool {
        guard let app else { return true }
        for ticket in store.queue.due(at: app.scheduler.date).prefix(Self.batchSize) {
            guard isStarted, isCalm else { return false }
            // An earlier ticket may have shown that the cloud refuses.
            guard !store.queue.isSuspended(ticket.cloudID) else { continue }
            guard await process(ticket) else { return false }
        }
        return true
    }

    private func process(_ ticket: CloudSpaceTicket) async -> Bool {
        guard let app, let service else { return true }
        let policy = app.settings.files.cloudFreePolicy(for: ticket.cloudID)
        guard app.cloudIdentifier(of: ticket.path) == ticket.cloudID,
              let interval = ticket.origin == .rule ? 0 : policy.unopenedInterval else {
            change { $0.remove(ticket.path) }
            return true
        }
        let url = URL(filePath: ticket.path)
        guard let survey = try? await service.survey([url], progress: nil) else { return false }
        var isBlocked = survey.kept.keys.contains { $0.isTemporary }
        var nextWait: Date?
        for file in survey.freeable {
            // Files that others put into a copied folder later are theirs.
            if file.path != ticket.path, !Location.path(file.path, isInside: ticket.path) { continue }
            if file.path != ticket.path, file.dateAdded.map({ $0 > ticket.date.addingTimeInterval(Self.dateTolerance) }) ?? true { continue }
            let ready = max(ticket.date, file.lastUsed).addingTimeInterval(interval)
            guard ready <= app.scheduler.date || interval == 0 else {
                nextWait = min(nextWait ?? ready, ready)
                continue
            }
            guard isStarted, isCalm, !Task.isCancelled else { return false }
            let outcome = await service.free(URL(filePath: file.path))
            record(outcome, in: ticket.cloudID)
            if outcome.isRefusal {
                isBlocked = true
                break
            }
            if case .skipped(let obstacle) = outcome, obstacle.isTemporary { isBlocked = true }
        }
        if survey.kept[.unknownStatus] != nil, ticket.rounds >= Self.unknownRounds { recordRefusal(.unknownStatus, in: ticket.cloudID) }
        let now = app.scheduler.date
        change { queue in
            // The same item came into the cloud again meanwhile, or was moved: that ticket is new.
            guard queue.tickets.contains(where: { $0.path == ticket.path && $0.date == ticket.date }) else { return }
            if isBlocked {
                queue.postpone(ticket.path, at: now)
            } else if let nextWait {
                queue.wait(ticket.path, until: nextWait)
            } else {
                queue.remove(ticket.path)
            }
        }
        return true
    }
}
