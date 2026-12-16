import ExplorerCore
import ExplorerFileSystem
import Foundation
import Observation

/// The loading state of a directory model.
public nonisolated enum DirectoryLoadState: Hashable, Sendable {
    /// Nothing was loaded yet (or the model was discarded to free memory).
    case idle
    /// Loading; `startedAt` is scheduler time (the 300 ms "Working on it…" watchdog).
    case loading(startedAt: TimeInterval)
    /// Loading was stopped by the user (⌘., NAV-022): the delivered items stay.
    case stopped
    /// Everything is loaded.
    case loaded
    /// Loading failed.
    case failed(LocationFailure)

    /// Whether the first batch or a failure is still outstanding.
    public var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}

/// What changed in a directory model (delivered to the tabs' ``FolderContents``).
public enum DirectoryModelEvent {
    /// Items were added by loading (`isFirst`: the first batch; `isFinal`: complete).
    case loaded(added: [ItemID], isFirst: Bool, isFinal: Bool)
    /// Items changed incrementally or by a refresh. `isExternal` is false for changes the model
    /// knows are caused by the app's own jobs; `isCatchUp` for catch-up diffs (TABS-G13).
    case changed(added: [ItemID], updated: [ItemID], removed: [ItemID], isExternal: Bool, isCatchUp: Bool)
    /// The load state changed.
    case stateChanged(DirectoryLoadState)
    /// A slow first response (VIEWS-G263).
    case slow(LocationSlowReason)
    /// The sections changed.
    case sections
    /// The location moved, was deleted or its volume went away.
    case identity(LocationIdentityChange)
    /// Extended values were loaded for items (MetadataScheduler).
    case valuesLoaded([ItemID])
    /// The model is about to be discarded: its items are still there, so tabs record their
    /// selection, focus and scroll position now (VIEWS-G283).
    case willDiscard
    /// The model was discarded to free memory (VIEWS-G281); it reloads when a tab activates it.
    case discarded
}

/// The shared model of one location's items (VIEWS-G281): tabs, windows and panes that show the
/// same location share one directory model; each tab keeps only its projection
/// (``FolderContents``) and selection.
///
/// The model owns the ``LocationSession`` of its provider, applies its events to an immutable
/// ``ItemTable`` (hidden items included; filtering happens per tab at snapshot time, VIEW-085),
/// keeps the sparse side table of extended values and publishes ``DirectoryModelEvent``s. It is
/// created and reference-counted by ``DirectoryModelRegistry``.
@Observable
public final class DirectoryModel {
    /// The location.
    public private(set) var location: Location
    /// The sharing key (``LocationProvider/modelKey(for:)``).
    public let key: String
    /// The provider's identifier.
    public let providerIdentifier: String
    /// What the location supports.
    public private(set) var capabilities: LocationCapabilities
    /// The items (hidden items included).
    public private(set) var table: ItemTable = .empty {
        didSet { tableVersion &+= 1 }
    }
    /// The provider's sections (Home, This Mac).
    public private(set) var sections: [LocationSection] = []
    /// The load state.
    public private(set) var loadState: DirectoryLoadState = .idle
    /// The slow-response reason while the first response is slow.
    public private(set) var slowReason: LocationSlowReason?
    /// The provider's progress line.
    public private(set) var progress: LocationProgress?
    /// The access class of the folder (NAV-G020).
    public private(set) var accessClass: FolderAccessClass?
    /// The folder is list-only (NAV-G026, "Limited access").
    public private(set) var isLimitedAccess = false
    /// The network and slow-volume policy applies (VIEWS-G273).
    public private(set) var usesNetworkPolicy = false
    /// Increments with every content change.
    public private(set) var revision = 0
    /// Whether the model was discarded to free memory.
    public private(set) var isDiscarded = false
    /// Whether the running session delivered a batch (possibly empty: a search results page
    /// appears before its first hit).
    public private(set) var hasDeliveredBatch = false
    /// The extended values of visible items (VIEWS-G280 side table).
    public private(set) var extendedValues = ExtendedValueCache()
    /// When a tab last activated the model (scheduler time; budget eviction order).
    public internal(set) var lastActivation: TimeInterval = 0

    @ObservationIgnored private let provider: any LocationProvider
    @ObservationIgnored private let scheduler: any ModelScheduling
    @ObservationIgnored private(set) var configuration: LocationLoadConfiguration
    @ObservationIgnored private var session: (any LocationSession)?
    @ObservationIgnored private let observers = ObserverList<DirectoryModelEvent>()
    @ObservationIgnored private var activity = LocationActivity(tier: .cold)
    @ObservationIgnored private var ownChangeIDs: [ItemID: TimeInterval] = [:]
    @ObservationIgnored private var ownJobCount = 0
    @ObservationIgnored private var ownJobEndedAt: TimeInterval?
    /// How long after one of the app's own jobs ended its changes still count as its own (the
    /// folder events of its last writes arrive late).
    public static let ownJobGrace: TimeInterval = 2
    @ObservationIgnored private var estimatedBytesCache: (revision: Int, bytes: Int)?
    @ObservationIgnored var pins = 0
    /// Increments with every change of ``table`` (a table computed off the main actor applies
    /// only to the version it started from).
    @ObservationIgnored private var tableVersion = 0
    /// The table change of a large location being computed off the main actor (GATE-R1).
    @ObservationIgnored private var offMainTask: Task<Void, Never>?
    /// The session's events that arrived while ``offMainTask`` runs, applied in order after it.
    @ObservationIgnored private var queuedEvents: [LocationEvent] = []
    /// Called right before the table grows, with the model and the estimated growth in bytes:
    /// ``DirectoryModelRegistry`` makes room within its budget before the batch is admitted
    /// (VIEWS-G281), instead of after the use already went past it.
    @ObservationIgnored var willGrow: ((DirectoryModel, Int) -> Void)?

    /// Batches, changes and resets of the session that leave or meet a table of more than this
    /// many items are applied off the main actor (like the arrangement of such a folder,
    /// ``FolderContents/defaultSynchronousLimit``): one batch of a 100 000-item folder would
    /// otherwise block it for longer than the 50 ms of GATE-R1.
    public static let offMainThreshold = FolderContents.defaultSynchronousLimit

    /// A model; ``DirectoryModelRegistry`` creates them.
    public init(location: Location, key: String, provider: any LocationProvider, configuration: LocationLoadConfiguration, scheduler: any ModelScheduling) {
        self.location = location
        self.key = key
        self.provider = provider
        providerIdentifier = provider.identifier
        capabilities = provider.capabilities(for: location)
        self.configuration = configuration
        self.scheduler = scheduler
    }

    /// Observes the model's events; the handler runs until the token is cancelled.
    public func addObserver(_ handler: @escaping (DirectoryModelEvent) -> Void) -> ObserverToken {
        observers.add(handler)
    }

    // MARK: Loading

    /// Starts the session if it is not running (a tab attached, or a discarded model was
    /// activated again).
    public func load() {
        guard session == nil else { return }
        cancelOffMainWork()
        isDiscarded = false
        hasDeliveredBatch = false
        if isAdministratorListing { endAdministratorListing() }
        let session = provider.makeSession(for: location, configuration: configuration)
        self.session = session
        setState(.loading(startedAt: scheduler.now))
        session.start { [weak self, weak session] event in
            guard let self, let session, self.session === session else { return }
            self.receive(event)
        }
        session.setActivity(activity)
    }

    /// Refresh (⌘R, F5, VIEW-203): loads everything again and applies the difference; with
    /// `invalidatingCaches` the extended values are dropped too.
    public func reload(invalidatingCaches: Bool) {
        if invalidatingCaches { extendedValues.removeAll() }
        guard let session else {
            load()
            return
        }
        if !loadState.isLoading { setState(.loading(startedAt: scheduler.now)) }
        session.reload(invalidatingCaches: invalidatingCaches)
    }

    /// Stops a running load and keeps the delivered items (⌘., ⎋; NAV-022).
    public func stopLoading() {
        guard loadState.isLoading else { return }
        session?.stopLoading()
        slowReason = nil
        setState(.stopped)
    }

    /// Stops the session (the last tab left).
    public func stop() {
        session?.stop()
        session = nil
        cancelOffMainWork()
        if loadState.isLoading { setState(.stopped) }
    }

    /// Discards the items to free memory (VIEWS-G281, VIEWS-G284); a tab that activates the
    /// model later loads it again.
    public func discard() {
        observers.send(.willDiscard)
        session?.stop()
        session = nil
        cancelOffMainWork()
        table = .empty
        sections = []
        extendedValues.removeAll()
        isDiscarded = true
        revision += 1
        estimatedBytesCache = nil
        loadState = .idle
        observers.send(.discarded)
    }

    // MARK: Administrator listing (DEV-162)

    /// Whether the items were listed with administrator rights (Open as Administrator
    /// (Read-Only)): nothing can be created, pasted, renamed or deleted, and the listing does not
    /// follow the folder. The next load (Refresh) lists the folder as the user again.
    public private(set) var isAdministratorListing = false

    /// Shows the items of a folder the user cannot read, listed with administrator rights (the
    /// helper's `ls`): the session stops, the items replace the table, and the location is
    /// read-only and not live until the next ``load()``.
    public func showAdministratorListing(_ items: [FileItem]) {
        session?.stop()
        session = nil
        cancelOffMainWork()
        isDiscarded = false
        hasDeliveredBatch = true
        let change = table.replacing(with: items)
        admit(change.table)
        extendedValues.removeAll()
        accessClass = nil
        isLimitedAccess = false
        slowReason = nil
        isAdministratorListing = true
        capabilities = Self.administratorCapabilities(of: provider.capabilities(for: location))
        revision += 1
        if !change.isEmpty {
            observers.send(.changed(added: change.added, updated: change.updated, removed: change.removed, isExternal: false, isCatchUp: false))
        }
        // A failed load becomes a loaded one: the tabs drop the access-denied page.
        if loadState != .loaded { setState(.loaded) }
    }

    /// The capabilities of an administrator listing: viewing only.
    nonisolated static func administratorCapabilities(of base: LocationCapabilities) -> LocationCapabilities {
        LocationCapabilities(supportsSearch: false, supportsFilters: base.supportsFilters, supportsHiddenItems: base.supportsHiddenItems,
                             isLive: false, hasSections: false, viewTemplate: base.viewTemplate,
                             itemsComeFromSeveralFolders: base.itemsComeFromSeveralFolders)
    }

    /// Drops the administrator listing before the folder is listed as the user again.
    private func endAdministratorListing() {
        isAdministratorListing = false
        let change = table.replacing(with: [])
        table = change.table
        revision += 1
        applyAccessClass()
        if !change.isEmpty {
            observers.send(.changed(added: [], updated: [], removed: change.removed, isExternal: false, isCatchUp: false))
        }
    }

    /// Sets the activity of the model's tabs (TABS-G12).
    public func setActivity(_ activity: LocationActivity) {
        guard activity != self.activity else { return }
        let promoted = activity.tier > self.activity.tier
        self.activity = activity
        if promoted { lastActivation = scheduler.now }
        session?.setActivity(activity)
    }

    /// The current activity.
    public var currentActivity: LocationActivity { activity }

    /// Whether the model holds search results (discarded only under memory pressure, VIEWS-G281).
    public var isSearchResults: Bool {
        if case .search = location { return true }
        return false
    }

    /// Updates the configuration (visible columns changed); a running session keeps its
    /// configuration until the next reload.
    public func updateConfiguration(_ configuration: LocationLoadConfiguration) {
        self.configuration = configuration
    }

    /// Marks items as changed by the app itself (a paste or rename of this tab), so their change
    /// events are not announced as external changes (A11Y-G022).
    public func noteOwnChanges(to ids: [ItemID]) {
        let now = scheduler.now
        for id in ids { ownChangeIDs[id] = now }
    }

    /// Applies a change the app made itself before the location reports it (optimistic tag
    /// edits in tag views, SEARCH-G009): the items count as the app's own changes and are not
    /// announced; the provider's later report of the same change is a no-op.
    public func applyLocalChanges(_ changes: LocationChangeSet) {
        noteOwnChanges(to: changes.added.map(\.id) + changes.updated.map(\.id) + changes.removed)
        handle(.changes(changes))
    }

    /// Applies the outcome of one of MacExplorer's own operations before (or instead of) the
    /// location reporting it (SRCH-027: a search with live results off): renamed or moved items
    /// are replaced in their rows, removed items (Move to Trash, Delete) go. The changes count as
    /// the app's own and are not announced; a later report of the same change is a no-op.
    public func applyLocalRelocations(_ relocations: [(old: ItemID, new: FileItem)], removing removedIDs: [ItemID]) {
        var change = table.replacing(relocations.filter { table.contains($0.old) })
        let removable = removedIDs.filter { change.table.contains($0) }
        if !removable.isEmpty {
            let removal = change.table.applying(added: [], updated: [], removed: removable)
            change = ItemTable.Change(table: removal.table, added: change.added, updated: change.updated, removed: change.removed + removal.removed)
        }
        guard !change.isEmpty else { return }
        noteOwnChanges(to: change.added + change.updated + change.removed)
        table = change.table
        extendedValues.remove(change.removed)
        for id in change.updated { extendedValues.remove([id]) }
        revision += 1
        observers.send(.changed(added: change.added, updated: change.updated, removed: change.removed, isExternal: false, isCatchUp: false))
    }

    /// A job of MacExplorer writes into or removes from the folder (a paste, a move, Move to
    /// Trash started in a tab): until it ended (plus ``ownJobGrace``), the folder's changes are
    /// the app's own and are not announced as external changes (A11Y-G022).
    public func beginOwnJob() {
        ownJobCount += 1
    }

    /// The job of ``beginOwnJob()`` ended.
    public func endOwnJob() {
        ownJobCount = max(0, ownJobCount - 1)
        ownJobEndedAt = scheduler.now
    }

    // MARK: Values

    /// The item with an identity.
    public func item(withID id: ItemID) -> FileItem? { table.item(withID: id) }

    /// The value of an extended property, `nil` while not loaded.
    public func extendedValue(of id: ItemID, key: PropertyKey) -> PropertyValue? {
        extendedValues.value(of: id, key: key)
    }

    /// Stores loaded extended values (MetadataScheduler).
    public func storeExtendedValues(_ values: [ItemID: [PropertyKey: PropertyValue]]) {
        guard !values.isEmpty else { return }
        for (id, itemValues) in values where table.contains(id) {
            extendedValues.store(itemValues, for: id)
        }
        observers.send(.valuesLoaded(Array(values.keys)))
    }

    /// Removes one extended property of items (folder sizes turned off, VIEWS-G252); the views
    /// refresh the rows.
    public func removeExtendedValues(for ids: [ItemID], keys: Set<PropertyKey>) {
        guard !ids.isEmpty, !keys.isEmpty else { return }
        for key in keys { extendedValues.removeValues(of: key, for: ids) }
        observers.send(.valuesLoaded(ids))
    }

    /// Tells the views that what rows show changed without a stored value (the "Calculating…"
    /// and "—" states of the Size column, VIEW-029).
    public func noteValuesChanged(_ ids: [ItemID]) {
        guard !ids.isEmpty else { return }
        observers.send(.valuesLoaded(ids))
    }

    /// Merges loaded T2 details (tags, link targets, cloud status, quarantine …) into the items;
    /// the items keep their positions and no change is announced (MetadataScheduler).
    public func applyDetails(_ details: [ItemID: ItemDetails]) {
        var updated: [FileItem] = []
        for (id, detail) in details {
            guard var item = table.item(withID: id) else { continue }
            detail.apply(to: &item)
            updated.append(item)
        }
        guard !updated.isEmpty else { return }
        let change = table.applying(added: [], updated: updated, removed: [])
        guard !change.isEmpty else { return }
        table = change.table
        revision += 1
        observers.send(.valuesLoaded(change.updated))
    }

    /// Drops the extended values of items that are not in `ids` (memory pressure).
    public func trimExtendedValues(keeping ids: Set<ItemID>) {
        extendedValues.retainOnly(ids)
    }

    /// An estimate of the model's memory (items plus side table).
    public var estimatedBytes: Int {
        if let cache = estimatedBytesCache, cache.revision == revision { return cache.bytes }
        let bytes = table.estimatedBytes + extendedValues.count * 256
        estimatedBytesCache = (revision, bytes)
        return bytes
    }

    // MARK: Events

    private func setState(_ state: DirectoryLoadState) {
        guard state != loadState else { return }
        loadState = state
        observers.send(.stateChanged(state))
    }

    // MARK: Large locations (GATE-R1)

    /// What applying an event does to the table, computed off the main actor.
    private nonisolated enum TableUpdate: Sendable {
        case batch(table: ItemTable, added: [ItemID])
        case change(ItemTable.Change)
    }

    /// A session event: large tables are updated off the main actor, and while that runs the
    /// following events wait, so they apply in order.
    private func receive(_ event: LocationEvent) {
        if offMainTask != nil {
            queuedEvents.append(event)
            return
        }
        guard table.count + Self.size(of: event) > Self.offMainThreshold || Self.isLaterBatch(event, tableCount: table.count) else {
            handle(event)
            return
        }
        switch event {
        case .batch, .changes, .reset: break
        default:
            handle(event)
            return
        }
        let base = table
        let version = tableVersion
        let current = session
        offMainTask = Task { [weak self] in
            let update = await Task.detached(priority: .userInitiated) { Self.tableUpdate(for: event, on: base) }.value
            guard let self, !Task.isCancelled, self.session === current else { return }
            self.offMainTask = nil
            if self.tableVersion == version {
                self.handle(event, precomputed: update)
            } else {
                // Something else changed the table meanwhile (loaded details of visible rows, one
                // of the app's own changes): the event is computed again on the current table,
                // still off the main actor.
                self.queuedEvents.insert(event, at: 0)
            }
            self.drainQueuedEvents()
        }
    }

    private func drainQueuedEvents() {
        while offMainTask == nil, !queuedEvents.isEmpty {
            receive(Self.takeNextEvent(from: &queuedEvents))
        }
    }

    /// The next queued event; consecutive batches of the same load that waited behind an update
    /// merge into one (SRCH-020). An update of a large table copies it once, so 100,000 search
    /// hits in 500-hit batches cost one copy per merged group instead of one per batch, and
    /// appending stays proportional to the hits that arrived.
    ///
    /// Consecutive change sets merge the same way (VIEWS-G280: a burst of folder events in a
    /// 100,000-item folder costs one table update per group, not one per event).
    nonisolated static func takeNextEvent(from queue: inout [LocationEvent]) -> LocationEvent {
        let first = queue.removeFirst()
        if case .changes(let changes) = first {
            var sets = [changes]
            while case .changes(let next)? = queue.first, next.isCatchUp == changes.isCatchUp {
                queue.removeFirst()
                sets.append(next)
            }
            return sets.count == 1 ? first : .changes(LocationChangeSet.merging(sets))
        }
        guard case .batch(var merged) = first, !merged.isFinal else { return first }
        while case .batch(let next)? = queue.first, !next.isFirst {
            queue.removeFirst()
            merged.items += next.items
            merged.isFinal = next.isFinal
            merged.accessClass = next.accessClass ?? merged.accessClass
            merged.isLimitedAccess = next.isLimitedAccess
            merged.usesNetworkPolicy = next.usesNetworkPolicy
            if next.isFinal { break }
        }
        return .batch(merged)
    }

    private func cancelOffMainWork() {
        offMainTask?.cancel()
        offMainTask = nil
        queuedEvents.removeAll()
    }

    /// A batch after the first of a streaming location (search hits, tag views, a folder's later
    /// listing batches) that grows the table beyond ``laterBatchThreshold``: the first batch
    /// appears at once, the later ones never block the main actor (SEARCH-G014: at most 8 ms
    /// per batch).
    private nonisolated static func isLaterBatch(_ event: LocationEvent, tableCount: Int) -> Bool {
        guard case .batch(let batch) = event, !batch.isFirst, !batch.items.isEmpty else { return false }
        return tableCount + batch.items.count > laterBatchThreshold
    }

    /// Tables up to this size take later batches at once (the size of a listing's first batch).
    public nonisolated static let laterBatchThreshold = 500

    private nonisolated static func size(of event: LocationEvent) -> Int {
        switch event {
        case .batch(let batch): batch.items.count
        case .reset(let items, _): items.count
        case .changes(let changes): changes.added.count + changes.updated.count + changes.removed.count
        default: 0
        }
    }

    private nonisolated static func tableUpdate(for event: LocationEvent, on table: ItemTable) -> TableUpdate? {
        switch event {
        case .batch(let batch):
            let (newTable, added) = appending(batch.items, to: table)
            return .batch(table: newTable, added: added)
        case .changes(let changes):
            return .change(table.applying(added: changes.added, updated: changes.updated, removed: changes.removed))
        case .reset(let items, _):
            return .change(table.replacing(with: items))
        default:
            return nil
        }
    }

    /// The table with a batch appended, and the identities that are new.
    private nonisolated static func appending(_ items: [FileItem], to table: ItemTable) -> (ItemTable, [ItemID]) {
        var seen = Set<ItemID>()
        let added = items.compactMap { item -> ItemID? in
            guard !table.contains(item.id), seen.insert(item.id).inserted else { return nil }
            return item.id
        }
        return (table.appending(items), added)
    }

    // MARK: Applying events

    private func handle(_ event: LocationEvent, precomputed: TableUpdate? = nil) {
        switch event {
        case .batch(let batch):
            hasDeliveredBatch = true
            let added: [ItemID]
            if case .batch(let newTable, let newIDs)? = precomputed {
                admit(newTable)
                added = newIDs
            } else {
                let (newTable, newIDs) = Self.appending(batch.items, to: table)
                admit(newTable)
                added = newIDs
            }
            if let batchAccess = batch.accessClass, batchAccess != accessClass {
                accessClass = batchAccess
                applyAccessClass()
            }
            isLimitedAccess = batch.isLimitedAccess
            usesNetworkPolicy = batch.usesNetworkPolicy
            revision += 1
            if batch.isFirst || batch.isFinal { slowReason = nil }
            observers.send(.loaded(added: added, isFirst: batch.isFirst, isFinal: batch.isFinal))
            if batch.isFinal {
                setState(.loaded)
            }
        case .changes(let changes):
            let change: ItemTable.Change
            if case .change(let computed)? = precomputed {
                change = computed
            } else {
                change = table.applying(added: changes.added, updated: changes.updated, removed: changes.removed)
            }
            guard !change.isEmpty else { return }
            admit(change.table)
            extendedValues.remove(change.removed)
            for id in change.updated { extendedValues.remove([id]) }
            revision += 1
            observers.send(.changed(added: change.added, updated: change.updated, removed: change.removed,
                                    isExternal: isExternal(change), isCatchUp: changes.isCatchUp))
        case .reset(let items, let isCatchUp):
            let change: ItemTable.Change
            if case .change(let computed)? = precomputed { change = computed } else { change = table.replacing(with: items) }
            admit(change.table)
            extendedValues.remove(change.removed)
            revision += 1
            if !change.isEmpty {
                observers.send(.changed(added: change.added, updated: change.updated, removed: change.removed,
                                        isExternal: isExternal(change), isCatchUp: isCatchUp))
            }
            slowReason = nil
            setState(.loaded)
        case .sections(let sections):
            self.sections = sections
            observers.send(.sections)
        case .status(let status):
            switch status {
            case .loading:
                if !loadState.isLoading { setState(.loading(startedAt: scheduler.now)) }
            case .slow(let reason):
                slowReason = reason
                observers.send(.slow(reason))
            case .loaded:
                slowReason = nil
                setState(.loaded)
            }
        case .progress(let progress):
            self.progress = progress
        case .identity(let change):
            if case .moved(let newLocation) = change {
                location = newLocation
                applyAccessClass()
            }
            observers.send(.identity(change))
        case .failed(let failure):
            slowReason = nil
            setState(.failed(failure))
        }
    }

    /// Replaces the table with a grown or changed one; a growth is announced to ``willGrow``
    /// first, so the registry can discard background models before the use exceeds its budget.
    private func admit(_ newTable: ItemTable) {
        if let willGrow {
            let growth = newTable.estimatedBytes - table.estimatedBytes
            if growth > 0 { willGrow(self, growth) }
        }
        table = newTable
    }

    /// The provider's capabilities restricted by the folder's access class (DEV-061, NAV-G014):
    /// a folder the user cannot write offers no New, Paste, Rename or Delete.
    private func applyAccessClass() {
        var updated = provider.capabilities(for: location)
        if let accessClass { updated = updated.restricted(by: accessClass) }
        if updated != capabilities { capabilities = updated }
    }

    private func isExternal(_ change: ItemTable.Change) -> Bool {
        let now = scheduler.now
        if ownJobCount > 0 { return false }
        if let ended = ownJobEndedAt, now - ended < Self.ownJobGrace { return false }
        ownChangeIDs = ownChangeIDs.filter { now - $0.value < 5 }
        let ids = change.added + change.updated + change.removed
        guard !ids.isEmpty else { return false }
        return !ids.allSatisfy { ownChangeIDs[$0] != nil }
    }
}

/// A tab's claim on a directory model; releasing the last lease stops the model.
/// Explicitly `@MainActor` because of its `isolated deinit` (see ``ObserverToken``).
@MainActor
public final class DirectoryModelLease {
    /// The model.
    public let model: DirectoryModel
    private weak var registry: DirectoryModelRegistry?
    private var isReleased = false

    init(model: DirectoryModel, registry: DirectoryModelRegistry) {
        self.model = model
        self.registry = registry
    }

    /// Releases the lease (idempotent).
    public func release() {
        guard !isReleased else { return }
        isReleased = true
        registry?.release(model)
    }

    isolated deinit {
        if !isReleased { registry?.release(model) }
    }
}

/// The directory models of the app (VIEWS-G281): one per location key, reference-counted by
/// the tabs that show it, within a global memory budget of clamp(physical memory × 2 %,
/// 128 MB, 512 MB).
///
/// Over budget, the least recently activated models of background tabs are discarded (the tabs
/// keep location, history, selection IDs and scroll anchor and reload on activation); network
/// locations go last; models of foreground tabs, models that are still loading (a running
/// enumeration or search) and pinned models (folder-size walks) are never discarded. Search
/// results are discarded only under memory pressure (their tabs then offer [Search Again]). The
/// budget is enforced when a model is about to grow past it, before the batch or change is
/// admitted, so the live models never exceed it while others load (the growing model itself
/// is spared; when it is the one that has to go, it is checked ``budgetCheckDelay`` later).
public final class DirectoryModelRegistry {
    /// The delay of the follow-up check for a background model that grew past the budget by
    /// itself (a change in a folder no tab shows): it is not discarded while it delivers its
    /// own event.
    public static let budgetCheckDelay: TimeInterval = 1

    /// The budget of live item models for a physical memory size.
    public nonisolated static func budget(forPhysicalMemory bytes: UInt64) -> Int {
        let twoPercent = Double(bytes) * 0.02
        return Int(min(max(twoPercent, 128 * 1_048_576), 512 * 1_048_576))
    }

    private struct Entry {
        var model: DirectoryModel
        var leases: Int
    }

    private let providers: LocationProviderRegistry
    private let scheduler: any ModelScheduling
    private var entries: [String: Entry] = [:]
    private var growthTokens: [String: ObserverToken] = [:]
    private var budgetCheck: ScheduledWork?
    /// The number of automatic budget checks that ran (diagnostics and tests).
    public private(set) var budgetCheckCount = 0
    /// The memory budget in bytes.
    public var budget: Int
    /// The configuration new models start with.
    public var configuration = LocationLoadConfiguration()

    /// A registry.
    public init(providers: LocationProviderRegistry, scheduler: any ModelScheduling,
                budget: Int = DirectoryModelRegistry.budget(forPhysicalMemory: ProcessInfo.processInfo.physicalMemory)) {
        self.providers = providers
        self.scheduler = scheduler
        self.budget = budget
    }

    /// The live models.
    public var models: [DirectoryModel] { entries.values.map(\.model) }

    /// The number of models.
    public var count: Int { entries.count }

    /// The model of a location, if one exists.
    public func existingModel(for location: Location) -> DirectoryModel? {
        guard let provider = providers.provider(for: location) else { return nil }
        return entries[provider.modelKey(for: location)]?.model
    }

    /// The number of leases of a model.
    public func leaseCount(of model: DirectoryModel) -> Int { entries[model.key]?.leases ?? 0 }

    /// Claims the model of a location (created and loaded when needed); `nil` when no provider
    /// serves the location.
    public func acquire(_ location: Location) -> DirectoryModelLease? {
        guard let provider = providers.provider(for: location) else { return nil }
        let key = provider.modelKey(for: location)
        let model: DirectoryModel
        if var entry = entries[key] {
            entry.leases += 1
            entries[key] = entry
            model = entry.model
        } else {
            model = DirectoryModel(location: location, key: key, provider: provider, configuration: configuration, scheduler: scheduler)
            entries[key] = Entry(model: model, leases: 1)
            model.willGrow = { [weak self] model, bytes in self?.makeRoom(forGrowth: bytes, of: model) }
            growthTokens[key] = model.addObserver { [weak self, weak model] event in
                switch event {
                case .loaded, .changed: if let model { self?.modelDidGrow(model) }
                default: break
                }
            }
        }
        model.lastActivation = scheduler.now
        if model.isDiscarded || model.loadState == .idle { model.load() }
        return DirectoryModelLease(model: model, registry: self)
    }

    fileprivate func release(_ model: DirectoryModel) {
        guard var entry = entries[model.key], entry.model === model else { return }
        entry.leases -= 1
        if entry.leases <= 0 {
            entries[model.key] = nil
            growthTokens.removeValue(forKey: model.key)?.cancel()
            model.willGrow = nil
            model.stop()
        } else {
            entries[model.key] = entry
        }
    }

    /// Pins a model: it is never discarded while pinned (a running search, a folder-size walk).
    public func pin(_ model: DirectoryModel) { model.pins += 1 }

    /// Removes a pin.
    public func unpin(_ model: DirectoryModel) { model.pins = max(0, model.pins - 1) }

    /// The memory used by the live models.
    public var usedBytes: Int { entries.values.reduce(0) { $0 + $1.model.estimatedBytes } }

    /// A model is about to grow by `bytes`: background models are discarded first, so that the
    /// use including the growth stays within the budget (VIEWS-G281, VIEWS-G286).
    private func makeRoom(forGrowth bytes: Int, of model: DirectoryModel) {
        guard usedBytes + bytes > budget else { return }
        budgetCheckCount += 1
        enforceBudget(targetBytes: budget - bytes, sparing: model)
    }

    /// A model grew: the budget is enforced at once (the estimate before the growth can be
    /// short, for example by the extended values). The grown model itself is spared while it
    /// delivers its event; if it has to go, a follow-up check runs ``budgetCheckDelay`` later.
    private func modelDidGrow(_ model: DirectoryModel) {
        guard usedBytes > budget else { return }
        budgetCheckCount += 1
        enforceBudget(sparing: model)
        if usedBytes > budget { scheduleBudgetCheck() }
    }

    /// The follow-up budget check (debounced by ``budgetCheckDelay``).
    private func scheduleBudgetCheck() {
        guard budgetCheck == nil else { return }
        budgetCheck = scheduler.schedule(after: Self.budgetCheckDelay) { [weak self] in
            guard let self else { return }
            self.budgetCheck = nil
            self.budgetCheckCount += 1
            self.enforceBudget()
        }
    }

    /// Discards background models until the used memory is at most `targetBytes` (default: the
    /// budget). Models whose tier is foreground, models that are still loading and pinned
    /// models are kept; search results only go with `includesSearchResults` (memory pressure);
    /// network models are discarded last; `sparing` (a model applying its own event) is kept.
    /// Returns the discarded models.
    @discardableResult
    public func enforceBudget(targetBytes: Int? = nil, includesSearchResults: Bool = false, sparing: DirectoryModel? = nil) -> [DirectoryModel] {
        let target = targetBytes ?? budget
        var used = usedBytes
        guard used > target else { return [] }
        let candidates = entries.values.map(\.model)
            .filter { model in
                model !== sparing && model.currentActivity.tier != .foreground && model.pins == 0 && !model.isDiscarded
                    && !model.loadState.isLoading && (includesSearchResults || !model.isSearchResults)
            }
            .sorted { lhs, rhs in
                if lhs.usesNetworkPolicy != rhs.usesNetworkPolicy { return !lhs.usesNetworkPolicy }
                return lhs.lastActivation < rhs.lastActivation
            }
        var discarded: [DirectoryModel] = []
        for model in candidates where used > target {
            used -= model.estimatedBytes
            model.discard()
            discarded.append(model)
        }
        return discarded
    }

    /// Discards every background model that is not loading and not pinned, search results
    /// included (critical memory pressure; running searches keep their results).
    @discardableResult
    public func discardBackgroundModels() -> [DirectoryModel] {
        enforceBudget(targetBytes: -1, includesSearchResults: true)
    }

    /// Stops the searches that still run in background tabs and keeps what they found
    /// (critical memory pressure, VIEWS-G284: "running searches pause and keep their
    /// results"); their tabs re-run them with Refresh or [Search Again]. Returns the stopped
    /// models.
    @discardableResult
    public func pauseBackgroundSearches() -> [DirectoryModel] {
        let running = entries.values.map(\.model).filter { model in
            model.isSearchResults && model.loadState.isLoading && model.currentActivity.tier != .foreground && model.pins == 0
        }
        for model in running { model.stopLoading() }
        return running
    }
}
