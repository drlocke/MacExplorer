import ExplorerCore
import ExplorerFileSystem
import ExplorerSearch
import Foundation
import Observation

/// The "Reading details for 4,812 items…" progress of a sort, grouping or filter by an extended
/// property (VIEWS-G272).
public nonisolated struct MetadataReadingProgress: Hashable, Sendable {
    /// The property being read.
    public var property: PropertyKey
    /// The items read so far.
    public var completed: Int
    /// The items to read.
    public var total: Int

    /// The status-bar text.
    public var text: String { loc("metadata.reading \(total)") }
    /// The fraction 0…1.
    public var fraction: Double { total == 0 ? 1 : Double(completed) / Double(total) }
}

/// Loads the extended (T2/T3) values of visible items for one tab's view (VIEWS-G272):
///
/// - Jobs are ordered visible rows top to bottom first, then the ±1-screen prefetch (local volumes
///   only, and only while ``ResourcePolicy/allowsPrefetch``).
/// - On network volumes no new job starts during live scrolling until scrolling paused 150 ms.
/// - Jobs whose rows leave the visible + prefetch window are cancelled.
/// - T2 details (tags, link targets, cloud status, quarantine …) come from the file system's
///   details loader and update the items; T3 values (Spotlight, ImageIO, AVFoundation, PDFKit …)
///   come from ExplorerSearch's `MetadataProvider` and go to the directory model's side table.
/// - ``prepareArrangement(by:)`` reads a property for all items before sorting, grouping or
///   filtering by it, with a confirmation on network volumes above 1 000 items.
///
/// - Jobs run only while the tab is in the foreground: a warm or cold tab starts no job and
///   cancels the running ones; they load again when the tab is shown (TABS-G12).
///
/// The views call ``update(visible:prefetch:)``, ``setColumns(_:)`` and ``setLiveScrolling(_:)``;
/// the visible rows and columns also drive the tab's ``FolderSizeScheduler`` (VIEW-029).
@Observable
public final class MetadataScheduler {
    /// The pause after live scrolling before network jobs start.
    public static let scrollPause: TimeInterval = 0.15
    /// Network folders above this size ask before reading a property for every item.
    public static let confirmationThreshold = 1_000

    /// The jobs running now.
    public private(set) var inFlightCount = 0
    /// The progress of a read for an arrangement, `nil` otherwise.
    public private(set) var readingProgress: MetadataReadingProgress?
    /// The number of loads started (diagnostics and budget tests).
    public private(set) var loadsStarted = 0
    /// Whether jobs are suspended (the tab is not in the foreground, TABS-G12).
    public private(set) var isSuspended = false

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored weak var tab: TabModel?
    @ObservationIgnored private var visible: [ItemID] = []
    @ObservationIgnored private var prefetch: [ItemID] = []
    @ObservationIgnored private var columns: Set<PropertyKey> = []
    @ObservationIgnored private var isLiveScrolling = false
    @ObservationIgnored private var scrollPauseWork: ScheduledWork?
    @ObservationIgnored private var running: [ItemID: (job: UUID, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private var loadedDetails: [ItemID: ItemDetailKeys] = [:]
    @ObservationIgnored private var directoryRevision: ObjectIdentifier?

    init(app: AppModel) {
        self.app = app
    }

    // MARK: Inputs

    /// The rows visible now (top to bottom) and the prefetch window.
    public func update(visible: [ItemID], prefetch: [ItemID] = []) {
        self.visible = visible
        self.prefetch = prefetch
        cancelOutsideWindow()
        schedule()
        tab?.folderSizes.update(visible: visible)
        tab?.git.update(visible: visible)
        // The parents of visible search results are observed for other apps' progress (MAC-G050).
        if case .search? = tab?.location { app.foreignProgress.visibleFoldersChanged() }
    }

    /// The rows visible now, top to bottom.
    var visibleItemIDs: [ItemID] { visible }

    /// The visible columns and badges whose values are needed.
    public func setColumns(_ keys: Set<PropertyKey>) {
        guard keys != columns else { return }
        columns = keys
        schedule()
        tab?.folderSizes.setColumns(keys)
        tab?.git.setColumns(keys)
    }

    /// The tab's tier changed: a tab that is not in the foreground suspends its jobs, a tab
    /// shown again loads its visible rows (TABS-G12).
    func updateRunState() {
        let suspended = (tab?.activityTier ?? .cold) != .foreground
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        if suspended {
            for (id, job) in running {
                job.task.cancel()
                loadedDetails[id] = nil
            }
            running.removeAll()
            inFlightCount = 0
        } else {
            schedule()
        }
    }

    /// Live scrolling started or ended (`NSScrollView.willStartLiveScrollNotification` …).
    public func setLiveScrolling(_ scrolling: Bool) {
        isLiveScrolling = scrolling
        scrollPauseWork?.cancel()
        scrollPauseWork = nil
        if !scrolling {
            scrollPauseWork = app.scheduler.schedule(after: Self.scrollPause, tolerance: 0.02) { [weak self] in
                self?.scrollPauseWork = nil
                self?.schedule()
            }
        }
    }

    /// Forgets the loaded details of items that changed on disk (their new snapshots are read
    /// again when visible).
    public func invalidate(_ ids: [ItemID]) {
        for id in ids {
            loadedDetails[id] = nil
            if let job = running.removeValue(forKey: id) {
                job.task.cancel()
                inFlightCount = max(0, inFlightCount - 1)
            }
        }
    }

    /// Re-evaluates the visible rows (items were added or updated).
    public func refresh() {
        schedule()
    }

    /// Cancels every job (the tab left the folder or became cold).
    public func cancelAll() {
        for job in running.values { job.task.cancel() }
        running.removeAll()
        inFlightCount = 0
        loadedDetails.removeAll()
    }

    // MARK: Scheduling

    private var directory: DirectoryModel? { tab?.directory }

    private var usesNetworkPolicy: Bool { directory?.usesNetworkPolicy ?? false }

    private var concurrency: Int {
        let policy = tab.map { app.volumePolicy.policy(for: $0.location) }
        return min(policy?.thumbnailConcurrency ?? 4, app.resources.thumbnailConcurrency) * 2
    }

    /// The T2 detail keys the columns need.
    public var detailKeys: ItemDetailKeys {
        var keys = ItemDetailKeys.keys(for: columns)
        if usesNetworkPolicy { keys.subtract(.localOnly) }
        return keys
    }

    /// The T3 keys the columns need (MetadataProvider).
    public var valueKeys: Set<PropertyKey> {
        let policy = tab.map { app.volumePolicy.policy(for: $0.location) }
        return columns.filter { key in
            guard PropertyRegistry.isProvided(key) else { return false }
            if policy?.readsContentColumns == false, PropertyCatalog.descriptor(for: key)?.tier == .t3 { return false }
            return true
        }
    }

    private func schedule() {
        guard !isSuspended, let directory else { return }
        if directoryRevision != ObjectIdentifier(directory) {
            directoryRevision = ObjectIdentifier(directory)
            loadedDetails.removeAll()
        }
        if usesNetworkPolicy, isLiveScrolling || scrollPauseWork != nil { return }
        let allowsPrefetch = !usesNetworkPolicy && app.resources.allowsPrefetch
        let order = visible + (allowsPrefetch ? prefetch.filter { !visible.contains($0) } : [])
        let detailKeys = detailKeys
        let valueKeys = valueKeys
        guard !detailKeys.isEmpty || !valueKeys.isEmpty else { return }
        for id in order where running[id] == nil {
            guard running.count < concurrency else { break }
            guard let item = directory.item(withID: id) else { continue }
            let missingDetails = detailKeys.subtracting(loadedDetails[id] ?? [])
            let missingValues = valueKeys.subtracting(directory.extendedValues.loadedKeys(of: id))
            guard !missingDetails.isEmpty || !missingValues.isEmpty else { continue }
            start(item, details: missingDetails, values: missingValues, in: directory)
        }
    }

    private func start(_ item: FileItem, details: ItemDetailKeys, values: Set<PropertyKey>, in directory: DirectoryModel) {
        let id = item.id
        let loader = app.services.details
        let metadata = app.services.metadata
        let allowsSpotlight = tab.map { app.volumePolicy.policy(for: $0.location).readsSpotlightColumns } ?? true
        loadsStarted += 1
        inFlightCount += 1
        loadedDetails[id, default: []].formUnion(details)
        let job = UUID()
        let task = Task { [weak self, weak directory] in
            let token = ModelSignposts.begin(.metadataJob, "\(details.rawValue) \(values.count)")
            defer { ModelSignposts.end(token) }
            var loaded: ItemDetails?
            if !details.isEmpty { loaded = try? await loader.details(of: item, keys: details) }
            var extended: [PropertyKey: PropertyValue] = [:]
            if !values.isEmpty, !Task.isCancelled { extended = await metadata.values(for: item, keys: values, allowsSpotlight: allowsSpotlight) }
            // A job that was cancelled (and possibly replaced) left the table already.
            guard let self, self.running[id]?.job == job else { return }
            self.running[id] = nil
            self.inFlightCount = max(0, self.inFlightCount - 1)
            if Task.isCancelled {
                self.loadedDetails[id]?.subtract(details)
            } else if let directory {
                if let loaded { directory.applyDetails([id: loaded]) }
                if !values.isEmpty {
                    // Keys without a value are stored as known-absent, so they are not read again.
                    var stored = extended
                    for key in values where stored[key] == nil { stored[key] = PropertyValue.none }
                    directory.storeExtendedValues([id: stored])
                }
            }
            self.schedule()
        }
        running[id] = (job, task)
    }

    private func cancelOutsideWindow() {
        let window = Set(visible).union(prefetch)
        for (id, job) in running where !window.contains(id) {
            job.task.cancel()
            running[id] = nil
            inFlightCount = max(0, inFlightCount - 1)
            loadedDetails[id] = nil
        }
    }

    // MARK: Arrangements

    /// Reads `property` for every item before a sort, grouping or filter uses it. On network
    /// volumes with more than 1 000 items it asks "Sorting by Dimensions needs to read 4,812 files
    /// on “server”. Continue?" first. Returns `false` when the user cancelled (the previous
    /// arrangement stays).
    public func prepareArrangement(by property: PropertyKey) async -> Bool {
        guard let directory, let tab else { return true }
        let isDetail = !ItemDetailKeys.keys(for: [property]).isEmpty
        let isValue = PropertyRegistry.isProvided(property)
        guard isDetail || isValue else { return true }
        let items = directory.table.rows.filter { item in
            isValue ? !directory.extendedValues.loadedKeys(of: item.id).contains(property) : true
        }
        guard !items.isEmpty else { return true }
        if directory.usesNetworkPolicy, items.count > Self.confirmationThreshold, let dialogs = app.dialogs {
            let volumeName = app.volumes.volume(containing: tab.folderURL ?? URL(filePath: "/"))?.name ?? tab.titleInfo.baseTitle
            let title = PropertyCatalog.descriptor(for: property)?.title ?? property.rawValue
            let request = MetadataReadConfirmation(property: property, itemCount: items.count, volumeName: volumeName,
                                                   message: loc("metadata.confirm \(title) \(items.count) \(volumeName)"))
            guard await dialogs.confirmMetadataRead(request, anchor: .window(tab.window?.id)) else { return false }
        }
        readingProgress = MetadataReadingProgress(property: property, completed: 0, total: items.count)
        defer { readingProgress = nil }
        let loader = app.services.details
        let metadata = app.services.metadata
        let detailKeys = ItemDetailKeys.keys(for: [property])
        let allowsSpotlight = app.volumePolicy.policy(for: tab.location).readsSpotlightColumns
        let batchSize = 200
        var completed = 0
        for start in stride(from: 0, to: items.count, by: batchSize) {
            guard !Task.isCancelled else { return false }
            let batch = Array(items[start..<min(start + batchSize, items.count)])
            var details: [ItemID: ItemDetails] = [:]
            var values: [ItemID: [PropertyKey: PropertyValue]] = [:]
            await withTaskGroup(of: (ItemID, ItemDetails?, [PropertyKey: PropertyValue]?).self) { group in
                for item in batch {
                    group.addTask {
                        let loadedDetails = isDetail ? try? await loader.details(of: item, keys: detailKeys) : nil
                        let loadedValues = isValue ? await metadata.values(for: item, keys: [property], allowsSpotlight: allowsSpotlight) : nil
                        return (item.id, loadedDetails, loadedValues)
                    }
                }
                for await (id, loadedDetails, loadedValues) in group {
                    if let loadedDetails { details[id] = loadedDetails }
                    if let loadedValues { values[id] = loadedValues[property] == nil ? loadedValues.merging([property: PropertyValue.none]) { old, _ in old } : loadedValues }
                }
            }
            if !details.isEmpty { directory.applyDetails(details) }
            if !values.isEmpty { directory.storeExtendedValues(values) }
            completed += batch.count
            readingProgress?.completed = completed
        }
        return true
    }
}
