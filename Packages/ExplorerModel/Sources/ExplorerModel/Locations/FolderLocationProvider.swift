import ExplorerCore
import ExplorerFileSystem
import ExplorerSystem
import Foundation

/// The provider of file-system folders (`Location.folder`): DirectoryLister batches,
/// DirectoryWatchHub identity and content watching, warm-tab change accumulation with
/// catch-up (TABS-G13), network polling for foreground tabs of the key window (VIEWS-G260),
/// the slow-volume watchdog (VIEWS-G263) and the 10 s network timeout (NAV-154).
public final class FolderLocationProvider: LocationProvider {
    /// The dependencies of the folder sessions.
    public struct Dependencies {
        /// Folder listing.
        public var lister: any FolderListing
        /// Identity and content watching.
        public var watcher: any FolderWatching
        /// Stat, volume facts.
        public var fileSystem: any FileSystemAccess
        /// Timers.
        public var scheduler: any ModelScheduling
        /// The mounted volume that contains a URL (capabilities, remount URLs).
        public var volumeLookup: (URL) -> VolumeRecord?

        /// Dependencies.
        public init(lister: any FolderListing, watcher: any FolderWatching, fileSystem: any FileSystemAccess, scheduler: any ModelScheduling,
                    volumeLookup: @escaping (URL) -> VolumeRecord? = { _ in nil }) {
            self.lister = lister
            self.watcher = watcher
            self.fileSystem = fileSystem
            self.scheduler = scheduler
            self.volumeLookup = volumeLookup
        }
    }

    public let identifier = "folder"
    /// The dependencies.
    public var dependencies: Dependencies

    /// A provider.
    public init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    public func handles(_ location: Location) -> Bool {
        if case .folder = location { return true }
        return false
    }

    public func capabilities(for location: Location) -> LocationCapabilities {
        guard let url = location.folderURL else { return .none }
        let readOnly = dependencies.volumeLookup(url)?.isReadOnly ?? false
        return .folder(url, isReadOnly: readOnly)
    }

    public func modelKey(for location: Location) -> String { location.identityKey }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        FolderSession(url: location.folderURL ?? URL(filePath: "/"), configuration: configuration, dependencies: dependencies)
    }
}

/// The session of one folder.
final class FolderSession: LocationSession {
    private var url: URL
    private let configuration: LocationLoadConfiguration
    private let dependencies: FolderLocationProvider.Dependencies
    private var handler: ((LocationEvent) -> Void)?
    private var isStopped = false

    private var generation = 0
    private var listingTask: Task<Void, Never>?
    private var receivedFirstResponse = false
    private var isListing = false
    private var slowWork: ScheduledWork?
    private var timeoutWork: ScheduledWork?
    private var listingTimeoutWork: ScheduledWork?
    private var volume: VolumeInfo?
    private var volumeTask: Task<Void, Never>?

    private var identity: FolderIdentitySubscription?
    private var identityTask: Task<Void, Never>?
    private var content: FolderContentSubscription?
    private var contentTask: Task<Void, Never>?
    private var contentGeneration = 0
    /// The event anchor of the last complete listing (`ListingBatch.eventAnchor`): the content
    /// watch that starts after it replays the changes made since the folder was read.
    private var listingAnchor: UInt64?

    private var activity = LocationActivity(tier: .cold)
    private var accumulator: ChangeAccumulator
    private var needsReloadOnPromotion = false
    private var hasLoadedOnce = false
    /// The folder is only in the cloud and its tab is in the background: the listing is loaded
    /// when the user comes to the tab (DEV-067).
    private var isWaitingForCloudListing = false
    private var pollTimer: RepeatingTimer?

    init(url: URL, configuration: LocationLoadConfiguration, dependencies: FolderLocationProvider.Dependencies) {
        self.url = url
        self.configuration = configuration
        self.dependencies = dependencies
        accumulator = ChangeAccumulator(capacity: configuration.warmChangeCapacity)
    }

    // MARK: LocationSession

    func start(_ handler: @escaping (LocationEvent) -> Void) {
        self.handler = handler
        let fileSystem = dependencies.fileSystem
        let folder = url
        volumeTask = Task { [weak self] in
            let info = try? await fileSystem.volumeInfo(for: folder)
            guard let self, !self.isStopped else { return }
            self.volume = info
            self.updatePolling()
        }
        beginListing(isReload: false, isCatchUp: false)
        startIdentityWatch()
    }

    func stop() {
        isStopped = true
        handler = nil
        generation += 1
        listingTask?.cancel()
        volumeTask?.cancel()
        slowWork?.cancel()
        timeoutWork?.cancel()
        listingTimeoutWork?.cancel()
        pollTimer?.stop()
        stopContentWatch()
        identityTask?.cancel()
        if let identity {
            let watcher = dependencies.watcher
            Task { await watcher.release(identity) }
        }
        identity = nil
    }

    func stopLoading() {
        generation += 1
        isListing = false
        isWaitingForCloudListing = false
        listingTask?.cancel()
        listingTask = nil
        slowWork?.cancel()
        timeoutWork?.cancel()
        listingTimeoutWork?.cancel()
    }

    func reload(invalidatingCaches: Bool) {
        beginListing(isReload: true, isCatchUp: false)
    }

    func setActivity(_ newActivity: LocationActivity) {
        let old = activity
        activity = newActivity
        guard !isStopped else { return }
        switch newActivity.tier {
        case .foreground:
            if content == nil, hasLoadedOnce { startContentWatch(tier: .foreground) } else { setContentTier(.foreground) }
            if isWaitingForCloudListing {
                beginListing(isReload: hasLoadedOnce, isCatchUp: hasLoadedOnce, loadsCloudOnlyFolder: true)
            } else if old.tier < .foreground {
                catchUp(fromTier: old.tier)
            }
        case .warm:
            if content == nil, hasLoadedOnce { startContentWatch(tier: .warm) } else { setContentTier(.warm) }
        case .cold:
            stopContentWatch()
            if hasLoadedOnce { needsReloadOnPromotion = true }
        }
        updatePolling()
    }

    // MARK: Listing

    private func emit(_ event: LocationEvent) {
        guard !isStopped else { return }
        handler?(event)
    }

    private func listingOptions(loadsCloudOnlyFolder: Bool) -> ListingOptions {
        ListingOptions(includesHiddenItems: true, firstBatchSize: configuration.firstBatchSize, batchSize: configuration.batchSize,
                       extraProperties: configuration.extraProperties, loadsCloudOnlyFolder: loadsCloudOnlyFolder)
    }

    /// Lists the folder. Every listing starts without permission to load a cloud-only folder; one
    /// that fails for that reason is repeated with it while the user is looking at the tab.
    private func beginListing(isReload: Bool, isCatchUp: Bool, loadsCloudOnlyFolder: Bool = false) {
        generation += 1
        isWaitingForCloudListing = false
        let current = generation
        listingTask?.cancel()
        receivedFirstResponse = false
        isListing = true
        armWatchdogs(generation: current)
        let lister = dependencies.lister
        let folder = url
        let options = listingOptions(loadsCloudOnlyFolder: loadsCloudOnlyFolder)
        if !isReload { emit(.status(.loading)) }
        let signpost = ModelSignposts.begin(.enumerate, isReload ? "reload" : "load")
        listingTask = Task { [weak self] in
            var count = 0
            defer { ModelSignposts.end(signpost, "\(count) items") }
            var collected: [FileItem] = []
            var sawFinal = false
            var anchor: UInt64?
            do {
                for try await batch in lister.list(folder, options: options) {
                    guard let self, self.generation == current else { return }
                    self.noteFirstResponse()
                    count += batch.items.count
                    if anchor == nil { anchor = batch.eventAnchor }
                    if isReload {
                        collected += batch.items
                    } else {
                        self.emit(.batch(LocationBatch(items: batch.items, isFirst: batch.isFirstBatch, isFinal: batch.isFinal,
                                                       accessClass: batch.accessClass, isLimitedAccess: batch.isLimitedAccess,
                                                       usesNetworkPolicy: batch.usesNetworkPolicy)))
                    }
                    if batch.isFinal { sawFinal = true }
                }
                guard let self, self.generation == current, !Task.isCancelled else { return }
                self.noteFirstResponse()
                self.isListing = false
                self.listingAnchor = anchor
                if isReload {
                    self.emit(.reset(collected, isCatchUp: isCatchUp))
                } else if !sawFinal {
                    self.emit(.batch(LocationBatch(items: [], isFirst: false, isFinal: true)))
                }
                self.didFinishListing()
            } catch {
                guard let self, self.generation == current, !(error is CancellationError), !Task.isCancelled else { return }
                if !loadsCloudOnlyFolder, (error as? ExplorerError)?.kind == .notDownloaded {
                    if self.activity.tier == .foreground {
                        self.beginListing(isReload: isReload, isCatchUp: isCatchUp, loadsCloudOnlyFolder: true)
                        return
                    }
                    self.isWaitingForCloudListing = true
                }
                self.noteFirstResponse()
                self.isListing = false
                let failure = await self.classify(error)
                guard self.generation == current else { return }
                self.emit(.failed(failure))
            }
        }
    }

    private func didFinishListing() {
        hasLoadedOnce = true
        needsReloadOnPromotion = false
        if content == nil, activity.tier != .cold {
            // The first watch after a listing replays the changes made since the folder was read.
            startContentWatch(tier: activity.tier == .foreground ? .foreground : .warm, since: listingAnchor)
        }
        updatePolling()
    }

    private func noteFirstResponse() {
        guard !receivedFirstResponse else { return }
        receivedFirstResponse = true
        slowWork?.cancel()
        timeoutWork?.cancel()
        listingTimeoutWork?.cancel()
    }

    /// Whether the folder lies on a network volume: the mounted volume list knows it at once;
    /// the folder's own volume facts once its `statfs` answered.
    private var isOnNetworkVolume: Bool {
        if dependencies.volumeLookup(url)?.volumeClass.usesNetworkPolicy == true { return true }
        guard let volume else { return false }
        return !volume.isLocal || volume.volumeClass == .network
    }

    private func armWatchdogs(generation current: Int) {
        slowWork?.cancel()
        timeoutWork?.cancel()
        listingTimeoutWork?.cancel()
        slowWork = dependencies.scheduler.schedule(after: configuration.slowThreshold) { [weak self] in
            guard let self, self.generation == current, !self.receivedFirstResponse else { return }
            if let reason = self.slowReason() { self.emit(.status(.slow(reason))) }
        }
        // NAV-154: a network folder that does not even answer its `stat` within 10 s rolls the
        // navigation back with the Location-not-available sheet.
        timeoutWork = dependencies.scheduler.schedule(after: configuration.networkTimeout) { [weak self] in
            guard let self, self.generation == current, !self.receivedFirstResponse, self.volume == nil, self.isOnNetworkVolume else { return }
            self.timeOut(LocationFailure(kind: .unavailable(remountURL: self.dependencies.volumeLookup(self.url)?.remountURL),
                                         error: ExplorerError(.timeout, url: self.url, itemName: FileNameCodec.displayName(of: self.url))))
        }
        // DEV-052: a network folder that answered but whose listing does not come within 15 s is
        // a server that stopped responding.
        listingTimeoutWork = dependencies.scheduler.schedule(after: configuration.listingTimeout) { [weak self] in
            guard let self, self.generation == current, !self.receivedFirstResponse, self.isOnNetworkVolume else { return }
            let record = self.dependencies.volumeLookup(self.url)
            let host = record?.serverHost ?? record?.name ?? self.volume?.name ?? FileNameCodec.displayName(of: self.url)
            self.timeOut(LocationFailure(kind: .serverNotResponding(host: host, remountURL: record?.remountURL),
                                         error: ExplorerError(.timeout, url: self.url, itemName: FileNameCodec.displayName(of: self.url))))
        }
    }

    /// Gives up waiting for the listing (it keeps running in the file system until it returns).
    private func timeOut(_ failure: LocationFailure) {
        generation += 1
        isListing = false
        listingTask?.cancel()
        slowWork?.cancel()
        timeoutWork?.cancel()
        listingTimeoutWork?.cancel()
        emit(.failed(failure))
    }

    private func slowReason() -> LocationSlowReason? {
        if isOnNetworkVolume {
            let record = dependencies.volumeLookup(url)
            return .connecting(server: record?.serverHost ?? volume?.name ?? record?.name ?? FileNameCodec.displayName(of: url))
        }
        guard let volume else { return nil }
        if volume.volumeClass == .localRotational { return .wakingDisk(volumeName: volume.name) }
        return nil
    }

    // MARK: Failures

    private func classify(_ error: any Error) async -> LocationFailure {
        let explorerError = (error as? ExplorerError) ?? ExplorerError(error, url: url)
        let remount = dependencies.volumeLookup(url)?.remountURL
        switch explorerError.kind {
        case .privacyDenied:
            return LocationFailure(kind: .privacyDenied, error: explorerError)
        case .accessDenied:
            if let blocking = await blockingAncestor() {
                return LocationFailure(kind: .ancestorDenied(blocking), error: explorerError)
            }
            return LocationFailure(kind: .accessDenied, error: explorerError)
        case .notFound, .timeout, .network, .networkLost, .deviceGone, .deviceNotReady:
            return LocationFailure(kind: .unavailable(remountURL: remount), error: explorerError)
        case .unsupported:
            return LocationFailure(kind: .unsupported, error: explorerError)
        default:
            return LocationFailure(kind: .other, error: explorerError)
        }
    }

    /// The deepest ancestor that can be examined while its child on the path cannot (an
    /// ancestor without search permission, NAV-151); `nil` when the folder itself denies access.
    private func blockingAncestor() async -> URL? {
        let fileSystem = dependencies.fileSystem
        if (try? await fileSystem.item(at: url)) != nil { return nil }
        var child = url
        var parent = url.deletingLastPathComponent()
        while parent.modelPath != child.modelPath {
            if (try? await fileSystem.item(at: parent)) != nil { return parent }
            child = parent
            parent = parent.deletingLastPathComponent()
        }
        return nil
    }

    // MARK: Identity

    private func startIdentityWatch() {
        let watcher = dependencies.watcher
        let folder = url
        identityTask = Task { [weak self] in
            let subscription = await watcher.watchIdentity(of: folder)
            guard let self, !self.isStopped else {
                await watcher.release(subscription)
                return
            }
            self.identity = subscription
            for await event in subscription.events {
                guard !self.isStopped else { return }
                self.handleIdentity(event)
            }
        }
    }

    private func handleIdentity(_ event: FolderIdentityEvent) {
        switch event {
        case .renamed(let newURL):
            url = newURL
            stopContentWatch()
            emit(.identity(.moved(to: .folderLocation(newURL))))
            beginListing(isReload: true, isCatchUp: false)
        case .deleted:
            stopContentWatch()
            emit(.identity(.deleted))
        case .volumeUnmounted:
            stopContentWatch()
            generation += 1
            listingTask?.cancel()
            emit(.identity(.volumeUnmounted))
        }
    }

    private func revalidateIdentity() {
        guard let identity else { return }
        let watcher = dependencies.watcher
        Task { [weak self] in
            guard let event = await watcher.revalidate(identity) else { return }
            self?.handleIdentity(event)
        }
    }

    // MARK: Content watching

    /// Starts the content watch; `since` is the event anchor of a listing that just finished
    /// (changes made while the folder was read are delivered too). Watches that start later (a
    /// tab promoted from cold) catch up with a listing of their own instead.
    private func startContentWatch(tier: FolderWatchTier, since anchor: UInt64? = nil) {
        guard content == nil, contentTask == nil, !isStopped else { return }
        contentGeneration += 1
        let current = contentGeneration
        let watcher = dependencies.watcher
        let folder = url
        contentTask = Task { [weak self] in
            let subscription = await watcher.watchContents(of: folder, tier: tier, since: anchor)
            guard let self, !self.isStopped, self.contentGeneration == current else {
                await watcher.release(subscription)
                return
            }
            self.content = subscription
            let wanted: FolderWatchTier = self.activity.tier == .foreground ? .foreground : .warm
            if wanted != tier { await watcher.setTier(wanted, for: subscription) }
            for await changes in subscription.changes {
                guard !self.isStopped, self.contentGeneration == current else { return }
                self.receive(changes)
            }
        }
    }

    private func setContentTier(_ tier: FolderWatchTier) {
        guard let content else { return }
        let watcher = dependencies.watcher
        Task { await watcher.setTier(tier, for: content) }
    }

    private func stopContentWatch() {
        contentGeneration += 1
        contentTask?.cancel()
        contentTask = nil
        if let content {
            let watcher = dependencies.watcher
            Task { await watcher.release(content) }
        }
        content = nil
    }

    private func receive(_ changes: DirectoryChangeSet) {
        switch activity.tier {
        case .foreground:
            apply(changes, isCatchUp: false)
        case .warm:
            accumulator.add(changes)
        case .cold:
            needsReloadOnPromotion = true
        }
    }

    /// TABS-G13: warm tabs re-stat the reported names; overflows, lost events and cold tabs
    /// re-enumerate; the identity is validated.
    private func catchUp(fromTier tier: TabActivityTier) {
        guard hasLoadedOnce else { return }
        revalidateIdentity()
        if needsReloadOnPromotion || tier == .cold {
            needsReloadOnPromotion = false
            accumulator = ChangeAccumulator(capacity: configuration.warmChangeCapacity)
            beginListing(isReload: true, isCatchUp: true)
            return
        }
        guard !accumulator.isEmpty else { return }
        let pending = accumulator.take()
        apply(pending, isCatchUp: true)
    }

    private func apply(_ changes: DirectoryChangeSet, isCatchUp: Bool) {
        if changes.requiresRescan {
            beginListing(isReload: true, isCatchUp: isCatchUp)
            return
        }
        guard !changes.isEmpty else { return }
        let fileSystem = dependencies.fileSystem
        let folder = url.modelPath
        Task { [weak self] in
            var added: [FileItem] = []
            var updated: [FileItem] = []
            var removed = changes.removed.map { ItemID(url: $0) }
            for changed in changes.added + changes.modified where changed.deletingLastPathComponent().modelPath == folder {
                if let item = try? await fileSystem.item(at: changed) {
                    if changes.added.contains(changed) { added.append(item) } else { updated.append(item) }
                } else {
                    removed.append(ItemID(url: changed))
                }
            }
            guard let self, !self.isStopped else { return }
            self.emit(.changes(LocationChangeSet(added: added, updated: updated, removed: removed, isCatchUp: isCatchUp)))
        }
    }

    // MARK: Network polling (VIEWS-G260, TABS-G12)

    private var usesPolling: Bool {
        guard let volume else { return false }
        return !volume.isLocal || volume.volumeClass == .network
    }

    private func updatePolling() {
        let shouldPoll = usesPolling && hasLoadedOnce && activity.tier == .foreground && activity.isInKeyWindow && !isStopped
        guard shouldPoll else {
            pollTimer?.stop()
            return
        }
        if pollTimer == nil {
            pollTimer = RepeatingTimer(scheduler: dependencies.scheduler, interval: activity.pollInterval) { [weak self] in
                self?.poll()
            }
        }
        if pollTimer?.interval != activity.pollInterval { pollTimer?.interval = activity.pollInterval }
        if pollTimer?.isRunning == false {
            pollTimer?.start()
            poll()
        }
    }

    private func poll() {
        guard !isListing else { return }
        beginListing(isReload: true, isCatchUp: true)
    }
}
