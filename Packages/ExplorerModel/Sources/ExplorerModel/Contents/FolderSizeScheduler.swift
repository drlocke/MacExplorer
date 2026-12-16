import ExplorerCore
import ExplorerFileSystem
import Foundation
import Observation

/// What the Size cell of a folder or package shows besides a known value (VIEW-029).
public nonisolated enum FolderSizeState: Hashable, Sendable {
    /// The size is being measured: "Calculating…" / „Wird berechnet …“.
    case calculating
    /// The recursive logical size is known (also the directory model's `.size` value).
    case measured(Int64)
    /// A dataless cloud folder: "—", nothing is enumerated (VIEWS-G274).
    case unavailable
}

/// Measures the recursive sizes of folders and packages for one tab's Size column (VIEW-029,
/// VIEWS-G252):
///
/// - Packages (`.app`, `.rtfd`, `.photoslibrary`, …) are files: their size is measured whenever the
///   Size column is shown or the view sorts, groups or filters by size (on network volumes only
///   when folder sizes are on for the folder). Folders are measured only with folder sizes on: the
///   folder's own "Calculate all sizes", else `view.calculateFolderSizes` on volumes whose policy
///   allows it (never on network volumes by default).
/// - Visible rows go first; when the arrangement reads sizes, every other row follows. A row
///   shows "Calculating…" until its walk completes and then its size; known sizes are stored in
///   the directory model's side table, so the Size cell, sorting and grouping read them (pending
///   sizes sort and group like missing values).
/// - Dataless cloud folders show "—" and are never walked.
/// - A measured folder that is visible is watched; when its contents change it is measured
///   again (the old size stays until the new one is known).
/// - Walks run only while the tab is in the foreground and neither thermal state nor memory
///   pressure pauses folder sizes (TABS-G12, TABS-G15). A paused walk stops and keeps its last
///   progress (``progress(of:)``); the row stays "Calculating…" and the walk runs again when the
///   tab is shown or the condition clears, while sizes already known (and the walker's cached
///   results) are never measured again.
@Observable
public final class FolderSizeScheduler {
    /// Walks of one tab running at the same time (the sizes lane limits all walks app-wide).
    public static let maximumConcurrentWalks = 2
    /// The most visible measured folders watched for changes.
    public static let maximumWatchedFolders = 64
    /// The pause between a change inside a measured folder and its new walk.
    public static let changeDelay: TimeInterval = 0.5
    /// Sizes measured within this time re-arrange a view sorted by Size once.
    public static let arrangementDelay: TimeInterval = 0.2

    /// The states of the items measured, being measured or unavailable.
    public private(set) var states: [ItemID: FolderSizeState] = [:]
    /// Whether walks are paused (tab not in the foreground, thermal state or memory pressure).
    public private(set) var isPaused = true
    /// The walks started so far (diagnostics and tests).
    @ObservationIgnored public private(set) var walksStarted = 0

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored weak var tab: TabModel?
    @ObservationIgnored private var visible: [ItemID] = []
    @ObservationIgnored private var columns: Set<PropertyKey> = []
    @ObservationIgnored private var running: [ItemID: (walk: UUID, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private var queue: [ItemID] = []
    @ObservationIgnored private var queueRevision: Int?
    @ObservationIgnored private var progress: [ItemID: FolderSizeSnapshot] = [:]
    @ObservationIgnored private var stale: Set<ItemID> = []
    @ObservationIgnored private var watches: [ItemID: Task<Void, Never>] = [:]
    @ObservationIgnored private var changeWork: [ItemID: ScheduledWork] = [:]
    @ObservationIgnored private var directoryIdentity: ObjectIdentifier?
    @ObservationIgnored private var arrangementWork: ScheduledWork?

    init(app: AppModel) {
        self.app = app
    }

    // MARK: Reading

    /// The text of an item's Size cell while no size value is shown: "Calculating…" while it is
    /// measured, "—" for a dataless folder; `nil` otherwise (the cell shows the value or stays
    /// blank, VIEW-029).
    public func placeholderText(for id: ItemID) -> String? {
        switch states[id] {
        case .calculating?: SizeFormatter.calculatingText
        case .unavailable?: ValueFormatter.unavailableText
        case .measured?, nil: nil
        }
    }

    /// The progress of a walk that is running or paused (the details pane can show it).
    public func progress(of id: ItemID) -> FolderSizeSnapshot? { progress[id] }

    /// The measured size of an item, `nil` while unknown.
    public func size(of id: ItemID) -> Int64? {
        if case .size(let bytes)? = tab?.directory?.extendedValue(of: id, key: .size) { return bytes }
        if case .measured(let bytes)? = states[id] { return bytes }
        return nil
    }

    /// Whether folders (not only packages) are measured in the tab's location now: the
    /// folder's "Calculate all sizes", else `view.calculateFolderSizes` where the volume policy
    /// allows it (VIEWS-G252).
    public var calculatesFolderSizes: Bool {
        guard let tab else { return false }
        if let explicit = tab.viewSettings.calculateFolderSizes { return explicit }
        return app.volumePolicy.policy(for: tab.location).calculatesFolderSizes
    }

    // MARK: Calculate all sizes (VIEWS-G252)

    /// "Calculating folder sizes on a network volume can take a long time and slow down the
    /// server. Calculate anyway?"
    public nonisolated static var networkConfirmationText: String { loc("metadata.folderSizes.networkConfirm") }
    /// "Calculate" / „Berechnen“.
    public nonisolated static var calculateButtonTitle: String { loc("metadata.folderSizes.calculate") }
    nonisolated static let calculateButtonID = "calculate"

    /// The confirmation before folder sizes are turned on for a folder on a network volume.
    nonisolated static var networkConfirmation: AlertRequest {
        AlertRequest(message: networkConfirmationText,
                     buttons: [AlertButton(id: calculateButtonID, title: calculateButtonTitle, role: .default), .cancel], style: .warning)
    }

    /// Whether turning folder sizes on for this folder asks first (a network volume).
    public var needsConfirmationToCalculate: Bool {
        guard let tab else { return false }
        if let resolution = tab.resolvedView.resolution { return resolution.calculatingFolderSizesNeedsConfirmation }
        return app.volumePolicy.policy(for: tab.location).isNetworkPolicy
    }

    /// View Options ▸ "Calculate all sizes" of the tab's folder (VIEWS-G252): stores the choice
    /// for this folder only (other folders keep following `view.calculateFolderSizes`). On a
    /// network volume turning it on asks first; Cancel leaves it off. Returns whether the
    /// setting is on afterwards.
    @discardableResult
    public func setCalculatesAllSizes(_ on: Bool) async -> Bool {
        guard let tab else { return false }
        if on, needsConfirmationToCalculate {
            guard let dialogs = app.dialogs else { return calculatesFolderSizes }
            let response = await dialogs.showAlert(Self.networkConfirmation, anchor: .window(tab.window?.id))
            guard response.buttonID == Self.calculateButtonID else { return calculatesFolderSizes }
        }
        tab.updateView { $0.calculateFolderSizes = on }
        return calculatesFolderSizes
    }

    // MARK: Inputs (MetadataScheduler forwards the views' calls)

    /// The rows visible now, top to bottom.
    func update(visible ids: [ItemID]) {
        visible = ids
        updateWatches()
        schedule()
    }

    /// The visible columns.
    func setColumns(_ keys: Set<PropertyKey>) {
        guard keys != columns else { return }
        columns = keys
        reconsider()
    }

    /// The view settings, the arrangement or `view.calculateFolderSizes` changed: rows that are
    /// no longer measured lose their state, others start.
    func reconsider() {
        guard let directory = tab?.directory else { return }
        let rules = eligibility
        let removable = states.keys.filter { id in
            guard let item = directory.item(withID: id) else { return true }
            return !rules.includes(item)
        }
        if !removable.isEmpty {
            // Folder sizes turned off for the folder: its folder cells are blank again. Other
            // changes (a hidden Size column) keep the values, which another tab on the folder
            // may show.
            let foldersOff = !calculatesFolderSizes
            let blanked = removable.filter { id in foldersOff && directory.item(withID: id)?.kind == .folder }
            forget(Array(removable))
            if !blanked.isEmpty { directory.removeExtendedValues(for: blanked, keys: [.size]) }
        }
        queueRevision = nil
        updateWatches()
        schedule()
    }

    /// The tab's tier or the resource conditions changed: walks pause or continue.
    func updateRunState() {
        let paused = (tab?.activityTier ?? .cold) != .foreground || app.resources.pausesFolderSizes
        guard paused != isPaused else { return }
        isPaused = paused
        if paused {
            pauseWalks()
            stopWatches()
        } else {
            updateWatches()
            schedule()
        }
    }

    /// The tab shows another directory model (navigation, reload of a discarded model).
    func directoryChanged() {
        let identity = tab?.directory.map(ObjectIdentifier.init)
        guard identity != directoryIdentity else { return }
        directoryIdentity = identity
        cancelAll()
        states.removeAll()
        progress.removeAll()
        stale.removeAll()
        queue = []
        queueRevision = nil
        schedule()
    }

    /// Items of the folder changed: removed rows are forgotten, updated folders and packages
    /// are measured again.
    func itemsChanged(added: [ItemID], updated: [ItemID], removed: [ItemID]) {
        if !removed.isEmpty { forget(removed) }
        for id in updated where states[id] != nil { markStale(id) }
        if !added.isEmpty || !updated.isEmpty { schedule() }
    }

    /// Refresh (⌘R, F5): every size is measured again.
    func invalidateAll() {
        guard let directory = tab?.directory, let service = app.services.folderSizes else { return }
        for id in Array(states.keys) {
            if let item = directory.item(withID: id) { service.invalidate(item.url) }
            markStale(id)
        }
        schedule()
    }

    /// Stops everything (the tab closed).
    func tearDown() {
        cancelAll()
        states.removeAll()
        progress.removeAll()
    }

    // MARK: Eligibility

    /// Whether the Size column or the arrangement needs sizes.
    private var needsSizes: Bool {
        columns.contains(.size) || readsSizesForArrangement
    }

    /// Whether the view sorts, groups or filters by size (every row is measured, not only the
    /// visible ones).
    private var readsSizesForArrangement: Bool {
        guard let tab else { return false }
        let settings = tab.contents.settings
        return settings.sort.contains { $0.key == .size } || settings.groupBy == .size
            || settings.activeColumnFilters.contains { $0.key == .size }
    }

    /// Which kinds of rows are measured now (computed once per pass).
    private struct Eligibility {
        var measuresPackages: Bool
        var measuresFolders: Bool

        func includes(_ item: FileItem) -> Bool {
            switch item.kind {
            case .package: measuresPackages && item.size == nil && !VirtualItems.isVirtual(item)
            case .folder: measuresFolders && !VirtualItems.isVirtual(item)
            default: false
            }
        }
    }

    private var eligibility: Eligibility {
        guard needsSizes, let tab else { return Eligibility(measuresPackages: false, measuresFolders: false) }
        let folders = calculatesFolderSizes
        // Packages on network volumes cost the server a walk each: only with folder sizes on.
        let isNetwork = app.volumePolicy.policy(for: tab.location).isNetworkPolicy
        return Eligibility(measuresPackages: !isNetwork || folders, measuresFolders: folders)
    }

    // MARK: Walks

    private func schedule() {
        guard !isPaused, let directory = tab?.directory, app.services.folderSizes != nil, needsSizes else { return }
        let rules = eligibility
        var changed: [ItemID] = []
        // Visible rows first, then (sorting, grouping or filtering by size) every other row.
        for id in visible where running[id] == nil {
            guard running.count < Self.maximumConcurrentWalks else { break }
            consider(id, in: directory, rules: rules, changed: &changed)
        }
        rebuildQueueIfNeeded(directory, rules: rules)
        while running.count < Self.maximumConcurrentWalks, let id = queue.popLast() {
            guard running[id] == nil else { continue }
            consider(id, in: directory, rules: rules, changed: &changed)
        }
        if !changed.isEmpty { directory.noteValuesChanged(changed) }
    }

    /// Starts the walk of a row that needs one; dataless folders become unavailable at once.
    private func consider(_ id: ItemID, in directory: DirectoryModel, rules: Eligibility, changed: inout [ItemID]) {
        guard let item = directory.item(withID: id), rules.includes(item) else { return }
        if item.flags.contains(.dataless) {
            // VIEWS-G274: a dataless folder is never enumerated.
            if states[id] != .unavailable {
                states[id] = .unavailable
                changed.append(id)
            }
            return
        }
        if states[id] == .unavailable { return }
        if case .size(let bytes)? = directory.extendedValue(of: id, key: .size), !stale.contains(id) {
            if states[id] != .measured(bytes) { states[id] = .measured(bytes) }
            return
        }
        let isKnown = directory.extendedValue(of: id, key: .size) != nil
        start(item, in: directory)
        // A size measured again keeps its old value until the new one is known.
        if !isKnown, states[id] != .calculating {
            states[id] = .calculating
            changed.append(id)
        }
    }

    /// The rows still to measure for an arrangement by size, in table order.
    private func rebuildQueueIfNeeded(_ directory: DirectoryModel, rules: Eligibility) {
        guard readsSizesForArrangement else {
            queue = []
            queueRevision = nil
            return
        }
        guard queueRevision != directory.revision else { return }
        queueRevision = directory.revision
        let shown = Set(visible)
        queue = directory.table.rows.reversed().compactMap { item in
            guard !shown.contains(item.id), rules.includes(item) else { return nil }
            if directory.extendedValue(of: item.id, key: .size) != nil, !stale.contains(item.id) { return nil }
            return item.id
        }
    }

    private func start(_ item: FileItem, in directory: DirectoryModel) {
        guard let service = app.services.folderSizes else { return }
        let id = item.id
        walksStarted += 1
        stale.remove(id)
        let stream = service.measure(item.url)
        let walk = UUID()
        let task = Task { [weak self, weak directory] in
            var last: FolderSizeSnapshot?
            for await snapshot in stream {
                guard !Task.isCancelled else { break }
                last = snapshot
                self?.progress[id] = snapshot
            }
            guard let self, self.running[id]?.walk == walk else { return }
            self.running[id] = nil
            guard !Task.isCancelled, let directory, directory.item(withID: id) != nil else { return }
            if let last, last.isComplete {
                self.progress[id] = nil
                if last.isDatalessRoot {
                    self.states[id] = .unavailable
                    directory.noteValuesChanged([id])
                } else {
                    self.states[id] = .measured(last.logicalSize)
                    directory.storeExtendedValues([id: [.size: .size(last.logicalSize)]])
                    self.scheduleArrangement()
                }
                self.updateWatches()
            }
            self.schedule()
        }
        running[id] = (walk, task)
    }

    /// A view sorted, grouped or filtered by Size arranges again once the sizes measured in a
    /// short time are stored.
    private func scheduleArrangement() {
        guard arrangementWork == nil else { return }
        arrangementWork = app.scheduler.schedule(after: Self.arrangementDelay, tolerance: 0.05) { [weak self] in
            self?.arrangementWork = nil
            self?.tab?.contents.folderSizesChanged()
        }
    }

    /// Stops the running walks and keeps their progress; they continue on ``schedule()``.
    private func pauseWalks() {
        for (id, walk) in running {
            walk.task.cancel()
            // The walk did not finish: it runs again when the tab is shown (completed sizes stay).
            if directoryHasValue(id) { stale.insert(id) }
        }
        running.removeAll()
        for work in changeWork.values { work.cancel() }
        changeWork.removeAll()
    }

    private func cancelAll() {
        pauseWalks()
        stopWatches()
        arrangementWork?.cancel()
        arrangementWork = nil
    }

    private func directoryHasValue(_ id: ItemID) -> Bool {
        tab?.directory?.extendedValue(of: id, key: .size) != nil
    }

    private func markStale(_ id: ItemID) {
        stale.insert(id)
        running.removeValue(forKey: id)?.task.cancel()
    }

    /// Stops measuring rows; rows that showed "Calculating…" or "—" are drawn again.
    private func forget(_ ids: [ItemID]) {
        var placeholders: [ItemID] = []
        for id in ids {
            running.removeValue(forKey: id)?.task.cancel()
            watches.removeValue(forKey: id)?.cancel()
            changeWork.removeValue(forKey: id)?.cancel()
            progress[id] = nil
            stale.remove(id)
            switch states.removeValue(forKey: id) {
            case .calculating?, .unavailable?: placeholders.append(id)
            case .measured?, nil: break
            }
        }
        if !placeholders.isEmpty, let directory = tab?.directory {
            directory.noteValuesChanged(placeholders.filter { directory.item(withID: $0) != nil })
        }
    }

    // MARK: Watching measured folders

    /// Watches the visible measured folders (the foreground tab only), so a file added inside
    /// one updates its size.
    private func updateWatches() {
        guard !isPaused, let directory = tab?.directory else {
            stopWatches()
            return
        }
        let wanted = visible.filter { id in
            guard let item = directory.item(withID: id), item.kind == .folder, states[id] != nil, states[id] != .unavailable else { return false }
            return true
        }.prefix(Self.maximumWatchedFolders)
        let wantedSet = Set(wanted)
        for (id, task) in watches where !wantedSet.contains(id) {
            task.cancel()
            watches[id] = nil
        }
        let watcher = app.services.watcher
        for id in wanted where watches[id] == nil {
            guard let url = directory.item(withID: id)?.url else { continue }
            watches[id] = Task { [weak self] in
                let subscription = await watcher.watchContents(of: url, tier: .foreground)
                // The iteration ends when the task is cancelled (the folder left the view).
                for await _ in subscription.changes {
                    guard !Task.isCancelled else { break }
                    self?.contentsChanged(of: id, url: url)
                }
                await watcher.release(subscription)
            }
        }
    }

    private func stopWatches() {
        for task in watches.values { task.cancel() }
        watches.removeAll()
    }

    /// The contents of a measured folder changed: it is measured again shortly after.
    private func contentsChanged(of id: ItemID, url: URL) {
        app.services.folderSizes?.invalidate(url)
        changeWork[id]?.cancel()
        changeWork[id] = app.scheduler.schedule(after: Self.changeDelay, tolerance: 0.1) { [weak self] in
            guard let self else { return }
            self.changeWork[id] = nil
            self.markStale(id)
            self.schedule()
        }
    }
}
