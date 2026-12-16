import ExplorerCore
import Foundation
import Observation

/// The indicator of a slow load (VIEW-202, VIEWS-G263).
public nonisolated struct LoadingIndicator: Hashable, Sendable {
    /// "Working on it…", "Waking disk “Name”…" or "Connecting to “server”…".
    public var text: String
    /// Whether the address bar shows the progress line and Refresh becomes Stop (NAV-022).
    public var showsProgress: Bool

    /// An indicator.
    public init(text: String, showsProgress: Bool = true) {
        self.text = text
        self.showsProgress = showsProgress
    }
}

/// The loading state a tab's content area shows.
public nonisolated enum ContentLoadingState: Hashable, Sendable {
    /// No location attached.
    case idle
    /// Loading; the indicator appears after 300 ms without a first batch (`nil` before).
    case loading(LoadingIndicator?)
    /// Loaded (items may still stream in while `isStreaming` is true).
    case loaded
    /// Stopped by the user; the delivered items stay (NAV-022).
    case stopped
    /// Loading failed.
    case failed(LocationFailure)

    /// Whether the progress line and the Stop button are shown.
    public var showsProgress: Bool {
        if case .loading(let indicator) = self { return indicator?.showsProgress ?? false }
        return false
    }
}

/// A change of the displayed contents.
public struct ContentsChange {
    /// The snapshot before.
    public var previous: ContentsSnapshot
    /// The snapshot after.
    public var current: ContentsSnapshot
    /// Items that left the visible set (removed or filtered out).
    public var removedIDs: Set<ItemID> {
        get { difference.removed }
        set { difference = VisibleDifference(removed: newValue, added: difference.added) }
    }
    /// Items that entered the visible set.
    public var addedIDs: Set<ItemID> {
        get { difference.added }
        set { difference = VisibleDifference(removed: difference.removed, added: newValue) }
    }
    /// The visible-set difference; computed when first read for large or unknown changes (a
    /// 100 000-item listing builds no identity sets nobody reads, GATE-R1).
    private var difference: VisibleDifference {
        get { storage.difference }
        set { storage = DifferenceStorage(newValue) }
    }
    private var storage: DifferenceStorage
    /// Whether the difference is known without comparing the snapshots (tests).
    var isDifferenceKnown: Bool { storage.isKnown }
    /// Items whose values changed in place (loaded details and extended values): the views
    /// reload those rows without re-layout (VIEWS-G272 fade-in).
    public var updatedIDs: Set<ItemID> = []
    /// Whether the change came from outside the app (A11Y-G022).
    public var isExternal: Bool
    /// Whether it is a catch-up diff (TABS-G13: no animations, no announcements).
    public var isCatchUp: Bool
    /// The cause.
    public var cause: Cause

    /// A change with its visible-set difference.
    public init(previous: ContentsSnapshot, current: ContentsSnapshot, removedIDs: Set<ItemID>, addedIDs: Set<ItemID>, updatedIDs: Set<ItemID> = [],
                isExternal: Bool, isCatchUp: Bool, cause: Cause) {
        self.init(previous: previous, current: current, storage: DifferenceStorage(VisibleDifference(removed: removedIDs, added: addedIDs)),
                  updatedIDs: updatedIDs, isExternal: isExternal, isCatchUp: isCatchUp, cause: cause)
    }

    init(previous: ContentsSnapshot, current: ContentsSnapshot, storage: DifferenceStorage, updatedIDs: Set<ItemID>, isExternal: Bool,
         isCatchUp: Bool, cause: Cause) {
        self.previous = previous
        self.current = current
        self.storage = storage
        self.updatedIDs = updatedIDs
        self.isExternal = isExternal
        self.isCatchUp = isCatchUp
        self.cause = cause
    }

    /// Why the snapshot changed.
    public enum Cause: Hashable, Sendable {
        /// Items were loaded.
        case loading
        /// Items changed on disk or through a refresh.
        case itemsChanged
        /// Sort, grouping, filters or hidden items changed.
        case arrangement
        /// A new location was attached.
        case location
        /// Extended values of visible items arrived (the order is unchanged).
        case values
    }
}

/// The contents of one tab: the items of its ``DirectoryModel`` after the hidden-items rule,
/// column filters, the kind filter and search refinements, sorted and grouped (VIEW-045,
/// VIEW-085, VIEW-065), plus the loading state (VIEW-202, VIEWS-G263) and the status bar counts.
///
/// Arrangements of more than ``synchronousLimit`` items run off the main actor on the immutable
/// table and are applied with a generation counter, so stale results are dropped (§4.4). While a
/// location streams further batches after its first (searches, tag views, large folders) every
/// arrangement runs off the main actor; the visible-set difference of a change is computed from
/// the items the change named, or only when an observer reads it: a batch never blocks the main
/// thread for the whole list (SEARCH-G014: ≤ 8 ms per batch; GATE-R1).
@Observable
public final class FolderContents {
    /// Folders up to this size are arranged synchronously (no flicker, no hop).
    public static let defaultSynchronousLimit = 2_000
    /// The delay before the "Working on it…" indicator (VIEW-202).
    public static let indicatorDelay: TimeInterval = 0.3

    /// The displayed snapshot.
    public private(set) var snapshot = ContentsSnapshot.empty
    /// The arrangement settings.
    public var settings: ArrangementSettings {
        didSet {
            guard settings != oldValue else { return }
            // A new sort, grouping or label shows the same items in another order: the change
            // names no shown or hidden item, so a 100,000-item re-sort never compares the
            // snapshots' identities on the main thread (VIEWS-G286).
            rearrange(cause: .arrangement, hint: ArrangementSettings.showSameItems(oldValue, settings) ? .none : .unknown)
        }
    }
    /// Collapsed group identifiers (VIEW-052; stored per folder in the view settings).
    public var collapsedGroups: Set<String> = []
    /// The loading state.
    public private(set) var loadingState: ContentLoadingState = .idle
    /// Whether an arrangement is being computed off the main actor.
    public private(set) var isArranging = false
    /// The directory model's ``DirectoryModel/revision`` the shown snapshot was arranged from.
    @ObservationIgnored private var shownRevision: Int?
    /// Whether the snapshot shows the directory model's current items: no arrangement runs or
    /// waits, and the last one started from the model's latest revision. While a large folder
    /// streams, its model can be loaded already while the arrangements of its last batches are
    /// still to come (they are coalesced), so the load state alone does not say the order is
    /// final (VIEWS-G281: a scroll position restored then would move again).
    public var showsLatestItems: Bool {
        !isArranging && coalesced == nil && shownRevision == directory?.revision
    }
    /// The generation of the latest requested arrangement.
    public private(set) var generation = 0
    /// Whether more batches are still arriving.
    public private(set) var isStreaming = false
    /// The directory model shown.
    public private(set) var directory: DirectoryModel?

    /// Folders up to this size are arranged synchronously.
    @ObservationIgnored public var synchronousLimit = FolderContents.defaultSynchronousLimit
    /// Supplies the time, calendar and locale of an arrangement.
    @ObservationIgnored public var contextProvider: () -> ContentsArranger.Context = { ContentsArranger.Context() }
    /// The rows of items running transfers are writing into the shown folder (OPS-G005): merged
    /// as dimmed rows until the real items are published.
    @ObservationIgnored public var inFlightItems: (URL) -> [FileItem] = { _ in [] }
    /// The progress of an item in flight (0…1), `nil` for other items.
    @ObservationIgnored public var inFlightFraction: (ItemID) -> Double? = { _ in nil }

    /// The progress ring of a row whose item is still being written (OPS-G005): the views draw
    /// such a row dimmed with a circular progress ring; `nil` for every other row, also once the
    /// real item was published under the name.
    public func inFlightProgress(of id: ItemID) -> Double? {
        guard directory?.table.contains(id) != true else { return nil }
        return inFlightFraction(id)
    }

    @ObservationIgnored private let scheduler: any ModelScheduling
    @ObservationIgnored private var directoryToken: ObserverToken?
    @ObservationIgnored private var indicatorWork: ScheduledWork?
    @ObservationIgnored private let observers = ObserverList<ContentsChange>()
    /// Handlers that run after every observer saw a change (see ``addSettledObserver(_:)``).
    @ObservationIgnored private let settledObservers = ObserverList<ContentsChange>()
    @ObservationIgnored private var pendingExternal = false
    @ObservationIgnored private var pendingCatchUp = false
    @ObservationIgnored private var pendingUpdatedIDs: Set<ItemID> = []
    @ObservationIgnored private var arrangementTask: Task<Void, Never>?
    /// What the requested (not yet applied) arrangement reports when it is applied: the items
    /// whose visibility it can have changed, its external, catch-up and updated items.
    @ObservationIgnored private var arrangementNotes = ChangeNotes()
    /// Data changes that arrived while an arrangement runs off the main actor: they arrange
    /// once it is applied (one arrangement of a streaming 100 000-item folder at a time instead
    /// of one per batch, GATE-R1).
    @ObservationIgnored private var coalesced: (cause: ContentsChange.Cause, hint: ChangeHint)?

    /// What an applied arrangement reports.
    struct ChangeNotes {
        var hint = ChangeHint.none
        var isExternal = false
        var isCatchUp = false
        var updatedIDs: Set<ItemID> = []

        func merged(with other: ChangeNotes) -> ChangeNotes {
            ChangeNotes(hint: hint.merged(with: other.hint), isExternal: isExternal || other.isExternal, isCatchUp: isCatchUp || other.isCatchUp,
                        updatedIDs: updatedIDs.union(other.updatedIDs))
        }
    }

    /// Which items a change can have shown or hidden: none, the named items of the directory
    /// model's events, or any (the arrangement itself changed).
    enum ChangeHint {
        case none
        case items(Set<ItemID>)
        case unknown

        /// More named items than this are not tracked (their difference is computed on demand).
        static let limit = 2_048

        init(_ ids: [ItemID]) {
            self = ids.isEmpty ? .none : (ids.count > Self.limit ? .unknown : .items(Set(ids)))
        }

        func merged(with other: ChangeHint) -> ChangeHint {
            switch (self, other) {
            case (.none, let hint), (let hint, .none): return hint
            case (.items(let a), .items(let b)): return a.count + b.count > Self.limit ? .unknown : .items(a.union(b))
            default: return .unknown
            }
        }
    }

    /// Contents with arrangement settings.
    public init(settings: ArrangementSettings = ArrangementSettings(), scheduler: any ModelScheduling) {
        self.settings = settings
        self.scheduler = scheduler
    }

    /// Observes snapshot changes (SelectionModel pruning, announcements, pending selections).
    public func addObserver(_ handler: @escaping (ContentsChange) -> Void) -> ObserverToken {
        observers.add(handler)
    }

    /// Observes snapshot changes after every ``addObserver(_:)`` handler ran, so the item views
    /// already show the new snapshot: a tab restores a recorded scroll position only once its
    /// view has the anchor's row (VIEWS-G281: a discarded model reloading in batches).
    func addSettledObserver(_ handler: @escaping (ContentsChange) -> Void) -> ObserverToken {
        settledObservers.add(handler)
    }

    /// The counts of the status bar.
    public var counts: ContentCounts { snapshot.counts }

    /// The visible item with an identity.
    public func item(withID id: ItemID) -> FileItem? { snapshot.item(withID: id) }

    /// Any item of the directory (visible or not) with an identity.
    public func anyItem(withID id: ItemID) -> FileItem? { directory?.item(withID: id) }

    /// The rows shown, collapsed groups removed (the item views' data source).
    public var displayedRows: [Int] {
        guard !snapshot.groups.isEmpty, !collapsedGroups.isEmpty else { return Array(0..<snapshot.count) }
        return snapshot.groups.filter { !collapsedGroups.contains($0.id) }.flatMap { Array($0.rows) }
    }

    // MARK: Attaching

    /// Shows a directory model (a navigation); `nil` detaches.
    public func attach(_ directory: DirectoryModel?) {
        directoryToken?.cancel()
        directoryToken = nil
        indicatorWork?.cancel()
        arrangementTask?.cancel()
        arrangementNotes = ChangeNotes()
        coalesced = nil
        self.directory = directory
        guard let directory else {
            let previous = snapshot
            snapshot = .empty
            shownRevision = nil
            loadingState = .idle
            isStreaming = false
            notify(previous: previous, cause: .location, isExternal: false, isCatchUp: false)
            return
        }
        directoryToken = directory.addObserver { [weak self] event in self?.handle(event) }
        syncLoadingState()
        rearrange(cause: .location)
    }

    private func handle(_ event: DirectoryModelEvent) {
        switch event {
        case .loaded(let added, let isFirst, let isFinal):
            if isFirst || isFinal { indicatorWork?.cancel() }
            isStreaming = !isFinal
            if isFirst, case .loading = loadingState { loadingState = .loaded }
            rearrange(cause: .loading, hint: ChangeHint(added))
        case .changed(let added, let updated, let removed, let isExternal, let isCatchUp):
            pendingUpdatedIDs.formUnion(updated)
            pendingExternal = pendingExternal || isExternal
            pendingCatchUp = pendingCatchUp || isCatchUp
            rearrange(cause: .itemsChanged, hint: ChangeHint(added + updated + removed))
        case .stateChanged:
            syncLoadingState()
        case .slow(let reason):
            if case .loading = loadingState { loadingState = .loading(Self.indicator(for: reason)) }
        case .valuesLoaded(let ids):
            if !settings.readsExtendedProperties.isEmpty || isArranging {
                pendingUpdatedIDs.formUnion(ids)
                rearrange(cause: .values, hint: ChangeHint(ids))
            } else if let directory, directory.location.folderURL.map({ inFlightItems($0).isEmpty }) ?? true,
                      let replaced = snapshot.replacingTable(directory.table) {
                let previous = snapshot
                snapshot = replaced
                shownRevision = directory.revision
                pendingUpdatedIDs.formUnion(ids)
                // The same rows in the same order: nothing was shown or hidden.
                notify(previous: previous, cause: .values, isExternal: false, isCatchUp: false, hint: .none)
            } else {
                pendingUpdatedIDs.formUnion(ids)
                rearrange(cause: .values, hint: ChangeHint(ids))
            }
        case .discarded:
            let previous = snapshot
            snapshot = ContentsSnapshot(table: .empty, order: [], groups: [], counts: ContentCounts(), generation: generation)
            shownRevision = directory?.revision
            notify(previous: previous, cause: .itemsChanged, isExternal: false, isCatchUp: true)
            loadingState = .idle
        case .sections:
            if settings.appliesProviderOrder { rearrange(cause: .arrangement) }
        case .identity, .willDiscard:
            break
        }
    }

    private func syncLoadingState() {
        guard let directory else { return }
        indicatorWork?.cancel()
        switch directory.loadState {
        case .idle:
            loadingState = .idle
        case .loading(let startedAt):
            isStreaming = true
            if directory.table.isEmpty {
                let elapsed = scheduler.now - startedAt
                if let reason = directory.slowReason {
                    loadingState = .loading(Self.indicator(for: reason))
                } else if elapsed >= Self.indicatorDelay {
                    loadingState = .loading(LoadingIndicator(text: loc("loading.workingOnIt")))
                } else {
                    loadingState = .loading(nil)
                    indicatorWork = scheduler.schedule(after: Self.indicatorDelay - elapsed, tolerance: 0.02) { [weak self] in
                        guard let self, case .loading(nil) = self.loadingState else { return }
                        self.loadingState = .loading(LoadingIndicator(text: loc("loading.workingOnIt")))
                    }
                }
            } else {
                loadingState = .loaded
            }
        case .stopped:
            isStreaming = false
            loadingState = .stopped
        case .loaded:
            isStreaming = false
            loadingState = .loaded
        case .failed(let failure):
            isStreaming = false
            loadingState = .failed(failure)
        }
    }

    /// The indicator text of a slow response.
    public static func indicator(for reason: LocationSlowReason) -> LoadingIndicator {
        switch reason {
        case .wakingDisk(let name): LoadingIndicator(text: loc("loading.wakingDisk \(name)"))
        case .connecting(let server): LoadingIndicator(text: loc("loading.connecting \(server)"))
        }
    }

    // MARK: Arranging

    /// Recomputes the snapshot now (the date buckets changed at midnight, the locale changed).
    public func refreshArrangement() {
        rearrange(cause: .arrangement)
    }

    /// Items in flight into the shown folder came or went (OPS-G005): the folder arranges again.
    public func inFlightItemsChanged() {
        guard directory != nil else { return }
        rearrange(cause: .itemsChanged)
    }

    /// The progress of items in flight moved: their rows are drawn again.
    public func inFlightProgressChanged(_ ids: [ItemID]) {
        let shown = ids.filter { snapshot.contains($0) }
        guard !shown.isEmpty else { return }
        pendingUpdatedIDs.formUnion(shown)
        notify(previous: snapshot, cause: .values, isExternal: false, isCatchUp: false, hint: .none)
    }

    /// Folder or package sizes were measured (VIEW-029): a view sorted, grouped or filtered by
    /// Size arranges again; other views only refresh the rows (their `valuesLoaded`).
    public func folderSizesChanged() {
        guard settings.readsSizeValues else { return }
        rearrange(cause: .values)
    }

    private func rearrange(cause: ContentsChange.Cause, hint: ChangeHint = .unknown) {
        // Items arriving or changing while an arrangement runs off the main actor wait for it
        // (the same settings; the next arrangement sees every change). Other causes supersede it.
        if isArranging, arrangementTask != nil, Self.coalesces(cause) {
            coalesced = (coalesced.map { Self.dominant($0.cause, cause) } ?? cause, (coalesced?.hint ?? .none).merged(with: hint))
            return
        }
        if let pending = coalesced {
            coalesced = nil
            arrangementNotes = arrangementNotes.merged(with: ChangeNotes(hint: pending.hint))
        }
        // An arrangement still running is superseded: what it would report, this one reports.
        arrangementNotes = arrangementNotes.merged(with: ChangeNotes(hint: hint, isExternal: pendingExternal, isCatchUp: pendingCatchUp,
                                                                     updatedIDs: pendingUpdatedIDs))
        pendingExternal = false
        pendingCatchUp = false
        pendingUpdatedIDs = []
        generation += 1
        let current = generation
        let revision = directory?.revision
        var merged = directory?.table ?? .empty
        // Items in flight appear under their final names until the real items replace them.
        if let folder = directory?.location.folderURL {
            let pending = inFlightItems(folder).filter { !merged.contains($0.id) }
            if !pending.isEmpty { merged = merged.appending(pending) }
        }
        let table = merged
        var context = contextProvider()
        // Without loaded values every item falls back to its own (no lookup per item).
        if let directory, directory.extendedValues.count > 0, !settings.readsExtendedProperties.isEmpty || settings.readsSizeValues {
            context.valueProvider = directory.extendedValues.valueProvider
        }
        let settings = settings
        let arrangementContext = context
        let sections = settings.appliesProviderOrder ? (directory?.sections ?? []) : []
        arrangementTask?.cancel()
        // Later batches of a streaming location arrange off the main actor; the first batch and
        // small folders appear at once.
        let isLaterBatch = cause == .loading && isStreaming && snapshot.table.count > 0
        if table.count <= synchronousLimit, !isLaterBatch {
            isArranging = false
            shownRevision = revision
            apply(Self.arrange(table, settings: settings, context: arrangementContext, generation: current, sections: sections), cause: cause)
            return
        }
        isArranging = true
        arrangementTask = Task { [weak self] in
            let snapshot = await Task.detached(priority: .userInitiated) {
                let token = ModelSignposts.begin(.sort, "\(table.count) by \(settings.sort.first?.key.rawValue ?? "name")")
                defer { ModelSignposts.end(token) }
                return Self.arrange(table, settings: settings, context: arrangementContext, generation: current, sections: sections)
            }.value
            guard let self, self.generation == current, !Task.isCancelled else { return }
            self.isArranging = false
            self.shownRevision = revision
            self.apply(snapshot, cause: cause)
            if let pending = self.coalesced {
                self.coalesced = nil
                self.rearrange(cause: pending.cause, hint: pending.hint)
            }
        }
    }

    /// Data changes wait for a running arrangement; sorting, grouping, filtering and a new
    /// location supersede it.
    private nonisolated static func coalesces(_ cause: ContentsChange.Cause) -> Bool {
        switch cause {
        case .loading, .itemsChanged, .values: true
        case .arrangement, .location: false
        }
    }

    /// The cause of several coalesced data changes (an item change wins over loading, loading
    /// over values: the selection follows removed items only for item changes).
    private nonisolated static func dominant(_ a: ContentsChange.Cause, _ b: ContentsChange.Cause) -> ContentsChange.Cause {
        func rank(_ cause: ContentsChange.Cause) -> Int {
            switch cause {
            case .itemsChanged: 3
            case .loading: 2
            case .values: 1
            case .arrangement, .location: 0
            }
        }
        return rank(a) >= rank(b) ? a : b
    }

    /// Sorts, groups and filters `table`; with sections the provider's order is kept inside
    /// each group (``ArrangementSettings/keepsProviderOrder``).
    private nonisolated static func arrange(_ table: ItemTable, settings: ArrangementSettings, context: ContentsArranger.Context, generation: Int,
                                            sections: [LocationSection]) -> ContentsSnapshot {
        let snapshot = ContentsArranger.arrange(table, settings: settings, context: context, generation: generation)
        return sections.isEmpty ? snapshot : snapshot.inProviderOrder(of: sections)
    }

    private func apply(_ newSnapshot: ContentsSnapshot, cause: ContentsChange.Cause) {
        let token = ModelSignposts.begin(.snapshotApply, "\(newSnapshot.count) rows")
        defer { ModelSignposts.end(token) }
        let previous = snapshot
        snapshot = newSnapshot
        let notes = arrangementNotes
        arrangementNotes = ChangeNotes()
        notify(previous: previous, cause: cause, notes: notes)
    }

    /// Notifies a change outside an arrangement (the items' values, the in-flight progress, a
    /// discard): the pending flags and updated items go with it.
    private func notify(previous: ContentsSnapshot, cause: ContentsChange.Cause, isExternal: Bool, isCatchUp: Bool, hint: ChangeHint = .unknown) {
        let notes = ChangeNotes(hint: hint, isExternal: isExternal, isCatchUp: isCatchUp, updatedIDs: pendingUpdatedIDs)
        pendingUpdatedIDs = []
        notify(previous: previous, cause: cause, notes: notes)
    }

    private func notify(previous: ContentsSnapshot, cause: ContentsChange.Cause, notes: ChangeNotes) {
        guard !observers.isEmpty || !settledObservers.isEmpty else { return }
        // A few named items: their difference now; otherwise when an observer first reads it.
        let storage: DifferenceStorage
        switch notes.hint {
        case .none: storage = DifferenceStorage(VisibleDifference(removed: [], added: []))
        case .items(let candidates): storage = DifferenceStorage(VisibleDifference(from: previous, to: snapshot, candidates: candidates))
        case .unknown: storage = DifferenceStorage(previous: previous, current: snapshot)
        }
        let change = ContentsChange(previous: previous, current: snapshot, storage: storage, updatedIDs: notes.updatedIDs,
                                    isExternal: notes.isExternal, isCatchUp: notes.isCatchUp, cause: cause)
        observers.send(change)
        settledObservers.send(change)
    }

    /// Waits until the latest arrangement is applied (tests, deterministic restores).
    public func waitForArrangement() async {
        while isArranging {
            await arrangementTask?.value
        }
    }
}

/// The items that left and entered the visible set between two snapshots.
nonisolated struct VisibleDifference: Sendable {
    var removed: Set<ItemID>
    var added: Set<ItemID>

    init(removed: Set<ItemID>, added: Set<ItemID>) {
        self.removed = removed
        self.added = added
    }

    /// The full difference: every visible identity of both snapshots (O(n)).
    init(from previous: ContentsSnapshot, to current: ContentsSnapshot) {
        let old = previous.visibleIDs
        let new = current.visibleIDs
        removed = old.subtracting(new)
        added = new.subtracting(old)
    }

    /// The difference when only `candidates` can have changed their visibility (the items a
    /// change of the directory model named, with unchanged arrangement settings): O(candidates).
    init(from previous: ContentsSnapshot, to current: ContentsSnapshot, candidates: Set<ItemID>) {
        var removed = Set<ItemID>()
        var added = Set<ItemID>()
        for id in candidates {
            let was = previous.contains(id), isNow = current.contains(id)
            if was, !isNow { removed.insert(id) } else if isNow, !was { added.insert(id) }
        }
        self.removed = removed
        self.added = added
    }
}

/// The visible-set difference of a ``ContentsChange``: given, or computed from the two snapshots
/// on first use and kept (the change is copied to every observer).
final class DifferenceStorage {
    private var computed: VisibleDifference?
    private let snapshots: (previous: ContentsSnapshot, current: ContentsSnapshot)?

    /// A given difference.
    init(_ difference: VisibleDifference) {
        computed = difference
        snapshots = nil
    }

    /// The difference of two snapshots, computed when it is first read.
    init(previous: ContentsSnapshot, current: ContentsSnapshot) {
        computed = nil
        snapshots = (previous, current)
    }

    /// Whether the difference is known without comparing the snapshots.
    var isKnown: Bool { computed != nil }

    var difference: VisibleDifference {
        if let computed { return computed }
        guard let snapshots else { return VisibleDifference(removed: [], added: []) }
        let difference = VisibleDifference(from: snapshots.previous, to: snapshots.current)
        computed = difference
        return difference
    }
}
