import CoreServices
import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// The only owner of folder watchers (TABS-G11, TAB-022, TABS-G13, VIEW-204).
///
/// **Identity watchers** tell a tab that its folder was renamed, moved, deleted or that its
/// volume went away (TAB-022, NAV-152, NAV-153): a kqueue source on an `O_EVTONLY` descriptor
/// (`.rename`, `.delete`, `.revoke`; `F_GETPATH` gives the new path; `O_EVTONLY` never blocks
/// an unmount). Watchers are deduplicated by folder identity (device + inode, canonical path as
/// fallback) with reference counts, so 50 tabs on one folder cost one descriptor. They draw from
/// the watcher pool of the ``DescriptorBudget`` (1 024 descriptors with the raised limit); beyond
/// it the least recently activated folders fall back to FSEvents root tracking: one stream
/// over those folders whose rename and remove events re-resolve the folder's bookmark, plus
/// bookmark re-resolution on activation (NAV-152). That stream is created without
/// `kFSEventStreamCreateFlagWatchRoot`, which would open a descriptor per path component of
/// every folder (OPS-G019) exactly when the budget is used up.
///
/// **Content watching** uses one FSEvents stream per volume (`FileEvents | WatchRoot | NoDefer`,
/// latency 0.1 s) that covers the folders of foreground and warm tabs; when the folder set
/// changes, the stream is recreated after a 250 ms debounce with `sinceWhen` = the oldest event
/// a subscriber still needs, so no change is lost. `WatchRoot` costs (path components + 3)
/// descriptors per folder, so a folder is watched with it only while its cost fits the content
/// share of the watcher pool (half of it, foreground folders first, identity watchers always
/// first); the other folders of the volume share a second stream without `WatchRoot`, where
/// the rename and remove events of a folder itself stand in for `RootChanged`. The process
/// therefore never spends descriptors on FSEvents beyond the ``DescriptorBudget`` (OPS-G022). A subscriber that listed its folder first
/// passes the event ID taken before the listing (``ListingBatch/eventAnchor``,
/// ``currentEventID``): changes between the listing and the subscription are replayed, and each
/// subscriber receives every event once. Events are routed to subscribers by parent path. Network volumes get
/// vnode watchers for foreground tabs only (at most 16 app-wide); other network tabs are polled
/// or caught up on activation by the model (TABS-G12, TABS-G13). No watcher is ever opened from
/// the main actor: every descriptor is opened on the hub's own serial queue.
///
/// Before an unmount (``volumeWillUnmount(_:)``) every watcher and stream on the volume is
/// dropped, so the eject is never blocked.
public actor DirectoryWatchHub {
    /// What happened to a watched folder itself.
    public enum IdentityEvent: Sendable, Hashable {
        /// The folder now lives at this URL (renamed or moved; the tab follows without a new
        /// history entry).
        case renamed(URL)
        /// The folder was deleted (the tab goes to the nearest existing ancestor).
        case deleted
        /// The folder's volume was unmounted or ejected (the tab goes to This Mac).
        case volumeUnmounted
    }

    /// How visible the tab of a content subscription is.
    public enum ContentTier: String, Sendable, Hashable {
        /// The tab is visible: network volumes get vnode watchers.
        case foreground
        /// The tab is in the background but kept warm: local volumes only.
        case warm
    }

    /// Tunables (tests use small values).
    public struct Configuration: Sendable, Hashable {
        /// The identity watcher budget when no ``DescriptorBudget`` is injected.
        public var identityWatcherLimit: Int
        /// The most vnode content watchers on network volumes (16).
        public var networkContentWatcherLimit: Int
        /// The debounce before a volume stream is recreated (250 ms).
        public var streamRecreationDelay: Duration
        /// The FSEvents latency (0.1 s).
        public var latency: TimeInterval
        /// The descriptors content streams may spend on `WatchRoot` when no ``DescriptorBudget``
        /// is injected (with a budget: half its watcher pool).
        public var contentRootWatchDescriptorLimit: Int

        public init(identityWatcherLimit: Int = 1_024, networkContentWatcherLimit: Int = 16,
                    streamRecreationDelay: Duration = .milliseconds(250), latency: TimeInterval = 0.1,
                    contentRootWatchDescriptorLimit: Int = 512) {
            self.identityWatcherLimit = identityWatcherLimit
            self.networkContentWatcherLimit = networkContentWatcherLimit
            self.streamRecreationDelay = streamRecreationDelay
            self.latency = latency
            self.contentRootWatchDescriptorLimit = max(0, contentRootWatchDescriptorLimit)
        }
    }

    /// A subscription to a folder's identity events.
    public final class IdentityWatch: Sendable, Hashable {
        public let id = UUID()
        /// The folder as requested (logical path).
        public let folder: URL
        /// Identity events for this subscriber.
        public let events: AsyncStream<IdentityEvent>
        let continuation: AsyncStream<IdentityEvent>.Continuation
        let key: String

        init(folder: URL, key: String) {
            self.folder = folder
            self.key = key
            (events, continuation) = AsyncStream.makeStream(of: IdentityEvent.self)
        }

        public static func == (lhs: IdentityWatch, rhs: IdentityWatch) -> Bool { lhs.id == rhs.id }
        public func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    /// A subscription to a folder's content changes.
    public final class ContentWatch: Sendable, Hashable {
        public let id = UUID()
        public let folder: URL
        /// Coalesced change sets of the folder's direct children.
        public let changes: AsyncStream<DirectoryChangeSet>
        let continuation: AsyncStream<DirectoryChangeSet>.Continuation
        let realPath: String
        let mountPoint: String
        let isNetwork: Bool
        /// The FSEvents ID up to which the subscriber has seen the folder's changes: events with
        /// this ID or older are not delivered again when a recreated stream replays them.
        private let deliveredThrough: Mutex<FSEventStreamEventId>

        init(folder: URL, realPath: String, mountPoint: String, isNetwork: Bool, since: FSEventStreamEventId) {
            self.folder = folder
            self.realPath = realPath
            self.mountPoint = mountPoint
            self.isNetwork = isNetwork
            deliveredThrough = Mutex(since)
            (changes, continuation) = AsyncStream.makeStream(of: DirectoryChangeSet.self)
        }

        /// The ID of the last event the subscriber has seen.
        var seenEventID: FSEventStreamEventId { deliveredThrough.withLock { $0 } }

        /// Records that the subscriber has seen every event up to `eventID`.
        func markSeen(through eventID: FSEventStreamEventId) {
            deliveredThrough.withLock { $0 = max($0, eventID) }
        }

        public static func == (lhs: ContentWatch, rhs: ContentWatch) -> Bool { lhs.id == rhs.id }
        public func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    /// The watcher state for diagnostics (TABS-G11 rule 7).
    public struct Diagnostics: Sendable, Hashable, CustomStringConvertible {
        public var openDescriptorCount: Int
        /// Folders with a kqueue identity watcher.
        public var identityWatcherCount: Int
        /// Folders tracked through FSEvents root tracking (beyond the budget).
        public var rootTrackedFolderCount: Int
        public var identitySubscriptionCount: Int
        public var identityWatcherLimit: Int
        /// FSEvents content streams per volume with their paths.
        public var contentStreams: [String: [String]]
        /// The content folders watched with `WatchRoot`, per volume.
        public var rootWatchedContentPaths: [String: [String]]
        /// The descriptors the `WatchRoot` content streams cost (paid from the watcher pool).
        public var contentRootWatchDescriptorCost: Int
        public var contentSubscriptionCount: Int
        public var networkContentWatcherCount: Int

        public var description: String {
            var lines = [
                "Open descriptors: \(openDescriptorCount)",
                "Identity watchers (kqueue): \(identityWatcherCount) of \(identityWatcherLimit)",
                "Root-tracked folders (FSEvents): \(rootTrackedFolderCount)",
                "Identity subscriptions: \(identitySubscriptionCount)",
                "Content subscriptions: \(contentSubscriptionCount)",
                "WatchRoot content folders: \(rootWatchedContentPaths.values.reduce(0) { $0 + $1.count }) (\(contentRootWatchDescriptorCost) descriptors)",
                "Network content watchers: \(networkContentWatcherCount)",
            ]
            for (volume, paths) in contentStreams.sorted(by: { $0.key < $1.key }) {
                lines.append("FSEvents stream \(volume): \(paths.count) paths")
            }
            return lines.joined(separator: "\n")
        }
    }

    // MARK: - State

    private let configuration: Configuration
    private let budget: DescriptorBudget?
    private let scheduler: IOScheduler
    private let firmlinks: FirmlinkTable
    private let queue: DispatchQueue
    private var identityEntries: [String: IdentityEntry] = [:]
    private var activationCounter: UInt64 = 0
    private var rootTracker: RootTracker?
    private var rootTrackerRebuild: Task<Void, Never>?
    private var contentWatches: [UUID: ContentWatch] = [:]
    private var contentTiers: [UUID: ContentTier] = [:]
    private var volumeStreams: [String: VolumeStream] = [:]
    private var volumeRebuilds: [String: Task<Void, Never>] = [:]
    private var networkWatchers: [UUID: Task<Void, Never>] = [:]
    /// Content streams give up `WatchRoot` while identity watchers lack slots (identity first).
    private var contentRootWatchSuspended = false
    /// Volumes whose stream must be recreated even when its folder set is unchanged.
    private var volumesNeedingRootWatchUpdate: Set<String> = []
    /// Volumes whose content folders did not all get WatchRoot because the pool had no free
    /// slots; they try again when slots are returned.
    private var volumesWaitingForRootWatchSlots: Set<String> = []

    /// Creates a hub. With a `budget`, identity watchers take slots of its watcher pool;
    /// otherwise ``Configuration/identityWatcherLimit`` applies.
    public init(budget: DescriptorBudget? = nil, configuration: Configuration = Configuration(), firmlinks: FirmlinkTable = .current,
                scheduler: IOScheduler = .shared) {
        self.budget = budget
        self.scheduler = scheduler
        self.configuration = configuration
        self.firmlinks = firmlinks
        queue = FileSystemEventStream.makeQueue(label: "de.macexplorer.fs.watchhub")
    }

    private var identityLimit: Int {
        budget.map { $0.sizes.capacity(of: .watchers) } ?? configuration.identityWatcherLimit
    }

    // MARK: - Identity watching

    /// Watches the identity of `folder` (TAB-022). Every subscriber gets its own event stream;
    /// subscribers of the same folder share one watcher.
    public func watchIdentity(of folder: URL) async -> IdentityWatch {
        let path = Location.normalizedPath(POSIX.path(folder))
        let firmlinks = firmlinks
        let (reference, realPath, mountPoint) = await blocking(for: path) { () -> (FolderReference, String, String) in
            let reference = FolderReference.capture(URL(filePath: path))
            let real = (try? POSIX.realPath(path)).map { firmlinks.userFacingPath(Location.normalizedPath($0)) } ?? path
            let mount = (try? VolumeClassifier.mountFacts(forPath: path).mountPoint) ?? "/"
            return (reference, real, mount)
        }
        let key = reference.identity.map { "\($0.device):\($0.inode)" } ?? "path:" + Location.canonicalPath(path)
        let watch = IdentityWatch(folder: URL(filePath: path, directoryHint: .isDirectory), key: key)
        activationCounter += 1
        if let entry = identityEntries[key] {
            entry.add(watch)
            entry.lastActivation = activationCounter
            return watch
        }
        let entry = IdentityEntry(key: key, reference: reference, realPath: realPath, mountPoint: mountPoint, firmlinks: firmlinks)
        entry.add(watch)
        entry.lastActivation = activationCounter
        identityEntries[key] = entry
        await attachIdentityWatcher(entry)
        return watch
    }

    /// Ends a subscription; the watcher closes with its last subscriber.
    public func release(_ watch: IdentityWatch) {
        watch.continuation.finish()
        guard let entry = identityEntries[watch.key] else { return }
        entry.remove(watch)
        guard entry.isEmpty else { return }
        identityEntries[watch.key] = nil
        let wasRootTracked = entry.isRootTracked
        entry.close()
        if wasRootTracked { scheduleRootTrackerRebuild() }
        resumeContentRootWatchIfPossible()
        retryWaitingRootWatches()
    }

    /// Marks a folder as recently activated (the tab became active); a root-tracked folder gets a
    /// kqueue watcher again when the budget allows, after re-validating its location.
    public func activate(_ watch: IdentityWatch) async {
        guard let entry = identityEntries[watch.key] else { return }
        activationCounter += 1
        entry.lastActivation = activationCounter
        if entry.isRootTracked {
            let reference = entry.reference
            let firmlinks = firmlinks
            let resolution = await blocking(for: reference.path) { reference.resolve(firmlinks: firmlinks) }
            entry.apply(resolution)
            if case .gone = resolution { return }
            await attachIdentityWatcher(entry)
            scheduleRootTrackerRebuild()
            resumeContentRootWatchIfPossible()
        }
    }

    /// Re-validates a folder's location now (a cold tab becomes visible, TABS-G13 step 2):
    /// `nil` when it is unchanged.
    public func revalidate(_ watch: IdentityWatch) async -> IdentityEvent? {
        guard let entry = identityEntries[watch.key] else { return nil }
        let reference = entry.reference
        let firmlinks = firmlinks
        let resolution = await blocking(for: reference.path) { reference.resolve(firmlinks: firmlinks) }
        return entry.apply(resolution)
    }

    /// Re-validates a remembered folder without a watcher (cold tabs).
    public nonisolated func revalidate(_ reference: FolderReference) async -> IdentityEvent? {
        let firmlinks = firmlinks
        let resolution = (try? await scheduler.run(.watching, for: URL(filePath: reference.path)) { reference.resolve(firmlinks: firmlinks) })
            ?? .gone
        switch resolution {
        case .unchanged: return nil
        case .moved(let path): return .renamed(URL(filePath: path, directoryHint: .isDirectory))
        case .gone: return .deleted
        }
    }

    private func attachIdentityWatcher(_ entry: IdentityEntry) async {
        if !acquireIdentitySlot(for: entry), !(suspendContentRootWatch() && acquireIdentitySlot(for: entry)) {
            demoteLeastRecentlyActivated(excluding: entry.key)
            if !acquireIdentitySlot(for: entry) {
                entry.isRootTracked = true
                scheduleRootTrackerRebuild()
                return
            }
        }
        let path = entry.reference.path
        let queue = queue
        let descriptor = await blocking(for: path) { open(path, O_EVTONLY | O_CLOEXEC) }
        guard descriptor >= 0 else {
            entry.releaseSlot()
            entry.isRootTracked = true
            scheduleRootTrackerRebuild()
            return
        }
        entry.isRootTracked = false
        entry.attach(descriptor: descriptor, queue: queue)
    }

    private func acquireIdentitySlot(for entry: IdentityEntry) -> Bool {
        if let budget {
            guard let token = budget.tryAcquire(.watchers) else { return false }
            entry.store(token: token)
            entry.isSlotReserved = true
            return true
        }
        let inUse = identityEntries.values.filter(\.isSlotReserved).count
        guard inUse < identityLimit else { return false }
        entry.isSlotReserved = true
        return true
    }

    /// Moves the least recently activated kqueue watcher to root tracking.
    private func demoteLeastRecentlyActivated(excluding key: String) {
        guard let victim = identityEntries.values.filter({ $0.hasDescriptor && $0.key != key }).min(by: { $0.lastActivation < $1.lastActivation }) else {
            return
        }
        victim.detachDescriptor()
        victim.releaseSlot()
        victim.isRootTracked = true
        scheduleRootTrackerRebuild()
    }

    private func scheduleRootTrackerRebuild() {
        rootTrackerRebuild?.cancel()
        let delay = configuration.streamRecreationDelay
        rootTrackerRebuild = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.rebuildRootTracker()
        }
    }

    private func rebuildRootTracker() {
        let tracked = identityEntries.values.filter(\.isRootTracked)
        let old = rootTracker
        guard !tracked.isEmpty else {
            rootTracker = nil
            old?.stop()
            return
        }
        let entries = Dictionary(grouping: tracked, by: \.realPath)
        let tracker = RootTracker(entries: entries, since: old?.lastEventID, latency: configuration.latency, firmlinks: firmlinks, queue: queue) { [weak self] in
            // A tracked folder moved: the stream must follow its new path.
            Task { await self?.scheduleRootTrackerRebuild() }
        }
        rootTracker = tracker
        old?.stop()
    }

    // MARK: - WatchRoot budget of the content streams

    /// The descriptors content streams may spend on `WatchRoot`: half the watcher pool (the
    /// other half and everything the content streams leave stays with the identity watchers).
    private var contentRootWatchShare: Int {
        budget.map { $0.sizes.capacity(of: .watchers) / 2 } ?? configuration.contentRootWatchDescriptorLimit
    }

    /// Identity first: when an identity watcher finds no slot, the content streams give up their
    /// `WatchRoot` descriptors. Returns whether slots were freed.
    private func suspendContentRootWatch() -> Bool {
        guard budget != nil else { return false }
        let rooted = volumeStreams.filter { !$0.value.rootedPaths.isEmpty }
        guard !rooted.isEmpty else { return false }
        contentRootWatchSuspended = true
        for mountPoint in rooted.keys { rebuildVolumeStream(mountPoint, forced: true) }
        return true
    }

    /// Gives the content streams their `WatchRoot` back once no identity watcher waits for a
    /// slot.
    private func resumeContentRootWatchIfPossible() {
        guard contentRootWatchSuspended, !identityEntries.values.contains(where: \.isRootTracked) else { return }
        contentRootWatchSuspended = false
        for mountPoint in volumeStreams.keys {
            volumesNeedingRootWatchUpdate.insert(mountPoint)
            scheduleVolumeRebuild(mountPoint)
        }
    }

    /// Volumes that ran out of pool slots for WatchRoot try again (slots were returned).
    private func retryWaitingRootWatches() {
        guard !volumesWaitingForRootWatchSlots.isEmpty, !contentRootWatchSuspended else { return }
        let waiting = volumesWaitingForRootWatchSlots
        volumesWaitingForRootWatchSlots.removeAll()
        for mountPoint in waiting where volumeStreams[mountPoint] != nil {
            volumesNeedingRootWatchUpdate.insert(mountPoint)
            scheduleVolumeRebuild(mountPoint)
        }
    }

    /// Chooses the folders of a volume stream that get `WatchRoot` and takes their descriptors
    /// from the pool: foreground folders first, each only when its whole cost fits.
    private func allocateRootWatch(for watches: [ContentWatch], paths: [String], excluding mountPoint: String) -> RootWatchAllocation {
        guard !contentRootWatchSuspended else { return RootWatchAllocation() }
        // Folders that wait for an identity watcher slot come first; the content streams get
        // their WatchRoot back when none waits any more.
        if budget != nil, identityEntries.values.contains(where: \.isRootTracked) {
            contentRootWatchSuspended = true
            return RootWatchAllocation()
        }
        let spentElsewhere = volumeStreams.filter { $0.key != mountPoint }.values.reduce(0) { $0 + $1.rootWatchDescriptorCost }
        var available = contentRootWatchShare - spentElsewhere
        let foreground = Set(watches.filter { contentTiers[$0.id] == .foreground }.map(\.realPath))
        let ordered = paths.filter { foreground.contains($0) } + paths.filter { !foreground.contains($0) }
        var allocation = RootWatchAllocation()
        for path in ordered {
            let cost = FileSystemEventStream.watchRootDescriptorCost(of: path)
                + (allocation.paths.isEmpty ? FileSystemEventStream.watchRootStreamOverhead : 0)
            guard cost <= available else { continue }
            if let budget {
                var acquired: [IdentityEntry.TokenBox] = []
                for _ in 0..<cost {
                    guard let token = budget.tryAcquire(.watchers) else { break }
                    acquired.append(IdentityEntry.TokenBox(token))
                }
                guard acquired.count == cost else {
                    acquired.forEach { $0.release() }
                    allocation.isMissingSlots = true
                    break
                }
                allocation.tokens += acquired
            }
            allocation.paths.insert(path)
            allocation.cost += cost
            available -= cost
        }
        return allocation
    }

    // MARK: - Content watching

    /// The current FSEvents event ID. A client that lists a folder before it subscribes takes it
    /// before the listing (``ListingBatch/eventAnchor`` carries it) and passes it as `since`.
    public nonisolated static var currentEventID: UInt64 { FSEventsGetCurrentEventId() }

    /// Watches the direct children of `folder` for a tab of the given visibility.
    ///
    /// - Parameter since: an FSEvents event ID taken before the folder was listed
    ///   (``ListingBatch/eventAnchor``). Changes after it are delivered even when they happened
    ///   before the subscription, so nothing between the end of the listing and the start of the
    ///   watch is lost; `nil` delivers changes from now on. Network volumes (vnode watchers) have
    ///   no event history and ignore it.
    public func watchContents(of folder: URL, tier: ContentTier = .foreground, since: UInt64? = nil) async -> ContentWatch {
        let path = Location.normalizedPath(POSIX.path(folder))
        let firmlinks = firmlinks
        let (realPath, facts) = await blocking(for: path) { () -> (String, VolumeClassifier.MountFacts?) in
            let real = (try? POSIX.realPath(path)).map { firmlinks.userFacingPath(Location.normalizedPath($0)) } ?? path
            return (real, try? VolumeClassifier.mountFacts(forPath: path))
        }
        let isNetwork = facts.map { $0.changeNotificationMechanism != .fileSystemEvents } ?? false
        let now = FSEventsGetCurrentEventId()
        let watch = ContentWatch(folder: URL(filePath: path, directoryHint: .isDirectory), realPath: realPath,
                                 mountPoint: facts?.mountPoint ?? "/", isNetwork: isNetwork, since: min(since ?? now, now))
        contentWatches[watch.id] = watch
        contentTiers[watch.id] = tier
        if isNetwork {
            updateNetworkWatcher(for: watch)
        } else {
            scheduleVolumeRebuild(watch.mountPoint)
        }
        return watch
    }

    /// Changes the tier of a content subscription (a tab became visible or went to the background).
    public func setTier(_ tier: ContentTier, for watch: ContentWatch) {
        guard contentWatches[watch.id] != nil else { return }
        contentTiers[watch.id] = tier
        if watch.isNetwork { updateNetworkWatcher(for: watch) }
    }

    /// Ends a content subscription.
    public func release(_ watch: ContentWatch) {
        watch.continuation.finish()
        guard contentWatches.removeValue(forKey: watch.id) != nil else { return }
        contentTiers[watch.id] = nil
        if watch.isNetwork {
            networkWatchers.removeValue(forKey: watch.id)?.cancel()
            promoteWaitingNetworkWatchers()
        } else {
            scheduleVolumeRebuild(watch.mountPoint)
        }
    }

    private func updateNetworkWatcher(for watch: ContentWatch) {
        let wantsWatcher = contentTiers[watch.id] == .foreground
        if !wantsWatcher {
            networkWatchers.removeValue(forKey: watch.id)?.cancel()
            promoteWaitingNetworkWatchers()
            return
        }
        guard networkWatchers[watch.id] == nil, networkWatchers.count < configuration.networkContentWatcherLimit else { return }
        let stream = DirectoryWatcher.watch(watch.folder, options: DirectoryWatcherOptions(mechanism: .vnodeEvents))
        let continuation = watch.continuation
        networkWatchers[watch.id] = Task.detached(priority: .utility) {
            for await changes in stream { continuation.yield(changes) }
        }
    }

    private func promoteWaitingNetworkWatchers() {
        for (id, watch) in contentWatches where watch.isNetwork && networkWatchers[id] == nil && contentTiers[id] == .foreground {
            guard networkWatchers.count < configuration.networkContentWatcherLimit else { return }
            updateNetworkWatcher(for: watch)
        }
    }

    private func scheduleVolumeRebuild(_ mountPoint: String) {
        volumeRebuilds[mountPoint]?.cancel()
        let delay = volumeStreams[mountPoint] == nil ? Duration.zero : configuration.streamRecreationDelay
        volumeRebuilds[mountPoint] = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            await self?.rebuildVolumeStream(mountPoint)
        }
    }

    private func rebuildVolumeStream(_ mountPoint: String, forced: Bool = false) {
        volumeRebuilds[mountPoint] = nil
        let watches = contentWatches.values.filter { !$0.isNetwork && $0.mountPoint == mountPoint }
        let old = volumeStreams[mountPoint]
        if watches.isEmpty {
            volumeStreams[mountPoint] = nil
            volumesNeedingRootWatchUpdate.remove(mountPoint)
            volumesWaitingForRootWatchSlots.remove(mountPoint)
            old?.stop()
            if (old?.rootWatchDescriptorCost ?? 0) > 0 { retryWaitingRootWatches() }
            return
        }
        let router = old?.router ?? ContentRouter()
        router.update(watches)
        let needsRootWatchUpdate = volumesNeedingRootWatchUpdate.remove(mountPoint) != nil
        if let old, old.paths == router.paths, !forced, !needsRootWatchUpdate {
            return
        }
        // The old stream's WatchRoot descriptors go back to the pool before the new stream takes
        // its own (FSEvents closes them right after the old stream stops).
        old?.releaseRootWatchTokens()
        let allocation = allocateRootWatch(for: watches, paths: router.paths, excluding: mountPoint)
        if allocation.isMissingSlots {
            volumesWaitingForRootWatchSlots.insert(mountPoint)
        } else {
            volumesWaitingForRootWatchSlots.remove(mountPoint)
        }
        // Replay from the oldest event a subscriber has not seen: the old stream's position for
        // folders it covered, the listing anchor (or the subscription time) for new ones.
        let since = watches.map(\.seenEventID).min()
        let stream = VolumeStream(paths: router.paths, rootWatch: allocation, router: router, since: since, latency: configuration.latency,
                                  firmlinks: firmlinks, queue: queue)
        volumeStreams[mountPoint] = stream
        old?.stop()
    }

    // MARK: - Volumes

    /// Drops every watcher and stream on the volume mounted at `mountPoint` before it unmounts
    /// (`NSWorkspace.willUnmountNotification`, DEV-014). Identity subscribers get
    /// ``IdentityEvent/volumeUnmounted``; content subscribers a change set that requires a rescan.
    public func volumeWillUnmount(_ mountPoint: URL) {
        let root = Location.normalizedPath(POSIX.path(mountPoint))
        guard root != "/" else { return }
        for entry in identityEntries.values where Location.path(entry.mountPoint, isInside: root) {
            entry.detachDescriptor()
            entry.releaseSlot()
            entry.isRootTracked = false
            entry.isUnmounted = true
            entry.broadcast(.volumeUnmounted)
        }
        volumeRebuilds.removeValue(forKey: root)?.cancel()
        volumeStreams.removeValue(forKey: root)?.stop()
        volumesWaitingForRootWatchSlots.remove(root)
        volumesNeedingRootWatchUpdate.remove(root)
        for watch in contentWatches.values where Location.path(watch.mountPoint, isInside: root) {
            networkWatchers.removeValue(forKey: watch.id)?.cancel()
            watch.continuation.yield(DirectoryChangeSet(requiresRescan: true))
        }
        scheduleRootTrackerRebuild()
        retryWaitingRootWatches()
    }

    // MARK: - Diagnostics

    /// The current watcher state (TABS-G11 rule 7).
    public func diagnostics() -> Diagnostics {
        Diagnostics(
            openDescriptorCount: DescriptorLimit.openDescriptorCount(),
            identityWatcherCount: identityEntries.values.filter(\.hasDescriptor).count,
            rootTrackedFolderCount: identityEntries.values.filter(\.isRootTracked).count,
            identitySubscriptionCount: identityEntries.values.reduce(0) { $0 + $1.subscriberCount },
            identityWatcherLimit: identityLimit,
            contentStreams: volumeStreams.mapValues(\.paths),
            rootWatchedContentPaths: volumeStreams.mapValues { $0.rootedPaths.sorted() }.filter { !$0.value.isEmpty },
            contentRootWatchDescriptorCost: volumeStreams.values.reduce(0) { $0 + $1.rootWatchDescriptorCost },
            contentSubscriptionCount: contentWatches.count,
            networkContentWatcherCount: networkWatchers.count
        )
    }

    /// Waits until pending stream recreations ran (tests).
    public func settle() async {
        let tasks = Array(volumeRebuilds.values) + [rootTrackerRebuild].compactMap { $0 }
        for task in tasks { await task.value }
    }

    // MARK: - Helpers

    /// Runs a blocking call on the watching lane of the volume of `path` (a hung server delays
    /// only its own volume, never the cooperative pool).
    private func blocking<T: Sendable>(for path: String, _ body: @escaping @Sendable () -> T) async -> T {
        let queue = scheduler.queue(.watching, for: URL(filePath: path))
        return await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
            queue.async { continuation.resume(returning: withIOPolicy(.doNotMaterialize) { body() }) }
        }
    }
}

// MARK: - Identity entries

/// One watched folder identity with its subscribers; thread-safe (the kqueue handler runs on the
/// hub's queue, bookkeeping on the actor).
final class IdentityEntry: Sendable {
    let key: String
    let mountPoint: String
    let firmlinks: FirmlinkTable

    private struct State {
        var reference: FolderReference
        var realPath: String
        var subscribers: [UUID: DirectoryWatchHub.IdentityWatch] = [:]
        var source: (any DispatchSourceFileSystemObject)?
        var token: TokenBox?
        var isSlotReserved = false
        var isRootTracked = false
        var isUnmounted = false
        var lastActivation: UInt64 = 0
    }

    /// Holds a noncopyable budget token.
    final class TokenBox: Sendable {
        private let token: Mutex<DescriptorToken?>

        init(_ token: consuming DescriptorToken) {
            self.token = Mutex(Optional(token))
        }

        func release() {
            token.withLock { value in
                if let token = value.take() { token.release() }
            }
        }
    }

    private let state: Mutex<State>

    init(key: String, reference: FolderReference, realPath: String, mountPoint: String, firmlinks: FirmlinkTable) {
        self.key = key
        self.mountPoint = mountPoint
        self.firmlinks = firmlinks
        state = Mutex(State(reference: reference, realPath: realPath))
    }

    var reference: FolderReference { state.withLock { $0.reference } }
    /// The folder's real path (FSEvents form), kept current on renames.
    var realPath: String { state.withLock { $0.realPath } }
    var isEmpty: Bool { state.withLock { $0.subscribers.isEmpty } }
    var subscriberCount: Int { state.withLock { $0.subscribers.count } }
    var hasDescriptor: Bool { state.withLock { $0.source != nil } }
    var isSlotReserved: Bool {
        get { state.withLock { $0.isSlotReserved } }
        set { state.withLock { $0.isSlotReserved = newValue } }
    }
    var isRootTracked: Bool {
        get { state.withLock { $0.isRootTracked } }
        set { state.withLock { $0.isRootTracked = newValue } }
    }
    var isUnmounted: Bool {
        get { state.withLock { $0.isUnmounted } }
        set { state.withLock { $0.isUnmounted = newValue } }
    }
    var lastActivation: UInt64 {
        get { state.withLock { $0.lastActivation } }
        set { state.withLock { $0.lastActivation = newValue } }
    }

    func add(_ watch: DirectoryWatchHub.IdentityWatch) {
        state.withLock { $0.subscribers[watch.id] = watch }
    }

    func remove(_ watch: DirectoryWatchHub.IdentityWatch) {
        state.withLock { _ = $0.subscribers.removeValue(forKey: watch.id) }
    }

    func store(token: consuming DescriptorToken) {
        let box = TokenBox(token)
        state.withLock { $0.token = box }
    }

    func releaseSlot() {
        let box = state.withLock { state -> TokenBox? in
            state.isSlotReserved = false
            defer { state.token = nil }
            return state.token
        }
        box?.release()
    }

    func broadcast(_ event: DirectoryWatchHub.IdentityEvent) {
        let subscribers = state.withLock { Array($0.subscribers.values) }
        for subscriber in subscribers { subscriber.continuation.yield(event) }
    }

    /// Applies a resolution; returns the event it implies (and broadcasts it).
    @discardableResult
    func apply(_ resolution: FolderReference.Resolution) -> DirectoryWatchHub.IdentityEvent? {
        switch resolution {
        case .unchanged:
            return nil
        case .moved(let path):
            let real = (try? POSIX.realPath(path)).map { firmlinks.userFacingPath(Location.normalizedPath($0)) } ?? path
            state.withLock { state in
                state.reference.path = path
                state.realPath = real
            }
            let event = DirectoryWatchHub.IdentityEvent.renamed(URL(filePath: path, directoryHint: .isDirectory))
            broadcast(event)
            return event
        case .gone:
            broadcast(.deleted)
            return .deleted
        }
    }

    /// Starts the kqueue source on an open `O_EVTONLY` descriptor.
    func attach(descriptor: Int32, queue: DispatchQueue) {
        let source = Self.makeSource(descriptor: descriptor, queue: queue, entry: self)
        state.withLock { $0.source = source }
        source.resume()
    }

    func detachDescriptor() {
        let source = state.withLock { state -> (any DispatchSourceFileSystemObject)? in
            defer { state.source = nil }
            return state.source
        }
        source?.cancel()
    }

    func close() {
        detachDescriptor()
        releaseSlot()
    }

    fileprivate func handle(events: DispatchSource.FileSystemEvent, descriptor: Int32) {
        if events.contains(.revoke) {
            broadcast(.volumeUnmounted)
            return
        }
        if events.contains(.rename) {
            guard let real = POSIX.path(ofDescriptor: descriptor) else { return }
            let original = reference.path
            let newReal = firmlinks.userFacingPath(Location.normalizedPath(real))
            let logical = FolderReference.logicalPath(forReal: newReal, originalLogical: original, firmlinks: firmlinks)
            if Self.isInTrash(logical) {
                broadcast(.deleted)
                return
            }
            state.withLock { state in
                state.reference.path = logical
                state.realPath = newReal
            }
            broadcast(.renamed(URL(filePath: logical, directoryHint: .isDirectory)))
            return
        }
        if events.contains(.delete) { broadcast(.deleted) }
    }

    /// A folder moved into a trash folder counts as deleted for the tab (NAV-152).
    static func isInTrash(_ path: String) -> Bool {
        let components = path.split(separator: "/")
        return components.contains(".Trash") || components.contains(".Trashes")
    }

    private static func makeSource(descriptor: Int32, queue: DispatchQueue, entry: IdentityEntry) -> any DispatchSourceFileSystemObject {
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.rename, .delete, .revoke], queue: queue)
        source.setEventHandler { @Sendable [weak entry, weak source] in
            guard let entry, let source else { return }
            entry.handle(events: source.data, descriptor: descriptor)
        }
        source.setCancelHandler { @Sendable in Darwin.close(descriptor) }
        return source
    }
}

// MARK: - Root tracking beyond the budget

/// One FSEvents stream over the folders beyond the identity budget; a rename or removal of a
/// folder itself re-resolves its bookmark. Created without `WatchRoot` (OPS-G019): that flag
/// would open a descriptor on every path component of every folder; renames of a folder's
/// ancestors are caught by the bookmark re-resolution on activation instead (NAV-152).
final class RootTracker: Sendable {
    private let stream: FileSystemEventStream

    init(entries: [String: [IdentityEntry]], since: FSEventStreamEventId?, latency: TimeInterval, firmlinks: FirmlinkTable, queue: DispatchQueue,
         onMove: @escaping @Sendable () -> Void) {
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer
        stream = FileSystemEventStream(
            paths: Array(entries.keys), sinceWhen: since ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency: latency,
            flags: flags, queue: queue
        ) { events in
            var resolved: Set<String> = []
            for event in events where event.isRootChanged || event.isRenamedOrRemoved {
                let path = firmlinks.userFacingPath(Location.normalizedPath(event.path))
                guard let tracked = entries[path], resolved.insert(path).inserted else { continue }
                for entry in tracked {
                    if case .renamed = entry.apply(entry.reference.resolve(firmlinks: firmlinks)) { onMove() }
                }
            }
        }
        stream.start()
    }

    var lastEventID: FSEventStreamEventId { stream.lastEventID }

    func stop() { stream.stop() }
}

// MARK: - Content streams

/// Routes volume stream events to content subscribers by parent path.
final class ContentRouter: Sendable {
    private let routes = Mutex<[String: [DirectoryWatchHub.ContentWatch]]>([:])

    func update(_ watches: [DirectoryWatchHub.ContentWatch]) {
        routes.withLock { $0 = Dictionary(grouping: watches, by: \.realPath) }
    }

    var paths: [String] { routes.withLock { Array($0.keys).sorted() } }

    func watches(for folder: String) -> [DirectoryWatchHub.ContentWatch] { routes.withLock { $0[folder] ?? [] } }

    func allWatches() -> [DirectoryWatchHub.ContentWatch] { routes.withLock { $0.values.flatMap { $0 } } }
}

/// The folders of a volume stream watched with `WatchRoot` and the watcher-pool slots that pay
/// for their descriptors.
struct RootWatchAllocation {
    var paths: Set<String> = []
    var tokens: [IdentityEntry.TokenBox] = []
    /// The descriptors the FSEvents client library opens for them.
    var cost = 0
    /// The pool had no free slots for every folder that fits the share.
    var isMissingSlots = false
}

/// The FSEvents streams of one volume: the folders whose `WatchRoot` cost fits the budget in
/// one stream with `WatchRoot`, the others in one without.
final class VolumeStream: Sendable {
    let paths: [String]
    /// The folders watched with `WatchRoot`.
    let rootedPaths: Set<String>
    /// The descriptors `WatchRoot` costs this volume.
    let rootWatchDescriptorCost: Int
    let router: ContentRouter
    private let streams: [FileSystemEventStream]
    private let tokens: [IdentityEntry.TokenBox]

    init(paths: [String], rootWatch: RootWatchAllocation, router: ContentRouter, since: FSEventStreamEventId?, latency: TimeInterval,
         firmlinks: FirmlinkTable, queue: DispatchQueue) {
        self.paths = paths
        self.router = router
        rootedPaths = rootWatch.paths
        rootWatchDescriptorCost = rootWatch.cost
        tokens = rootWatch.tokens
        let groups = [(paths.filter { rootWatch.paths.contains($0) }, true), (paths.filter { !rootWatch.paths.contains($0) }, false)]
        var streams: [FileSystemEventStream] = []
        for (group, watchesRoot) in groups where !group.isEmpty {
            var flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer
            if watchesRoot { flags |= kFSEventStreamCreateFlagWatchRoot }
            let covered = Set(group)
            let stream = FileSystemEventStream(
                paths: group, sinceWhen: since ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency: latency, flags: flags,
                queue: queue
            ) { events in
                VolumeStream.route(events, router: router, coveredPaths: covered, firmlinks: firmlinks)
            }
            stream.start()
            streams.append(stream)
        }
        self.streams = streams
    }

    var lastEventID: FSEventStreamEventId { streams.map(\.lastEventID).min() ?? 0 }

    /// Returns the watcher-pool slots of the `WatchRoot` folders (once).
    func releaseRootWatchTokens() {
        tokens.forEach { $0.release() }
    }

    func stop() {
        streams.forEach { $0.stop() }
        releaseRootWatchTokens()
    }

    /// Delivers a batch of events to the subscribers of their folders. A subscriber receives only
    /// events newer than the ones it has seen (a recreated stream replays history), and the
    /// subscribers of folders this stream covers are marked as having seen the batch.
    static func route(_ events: [FileSystemEventStream.Event], router: ContentRouter, coveredPaths: Set<String>, firmlinks: FirmlinkTable) {
        var byFolder: [String: [FileSystemEventStream.Event]] = [:]
        var dropped: [FileSystemEventStream.Event] = []
        var rescans: [(path: String, id: FSEventStreamEventId)] = []
        // A watched folder itself was renamed or removed (streams without WatchRoot).
        var rootChanges: [(path: String, id: FSEventStreamEventId)] = []
        for event in events {
            let path = firmlinks.userFacingPath(Location.normalizedPath(event.path))
            if coveredPaths.contains(path), event.isRenamedOrRemoved, !event.isRootChanged { rootChanges.append((path, event.id)) }
            if event.has(kFSEventStreamEventFlagUserDropped) || event.has(kFSEventStreamEventFlagKernelDropped)
                || event.has(kFSEventStreamEventFlagEventIdsWrapped) {
                dropped.append(event)
                continue
            }
            if event.has(kFSEventStreamEventFlagMustScanSubDirs) || event.isRootChanged {
                rescans.append((path, event.id))
                continue
            }
            if event.isHistoryDone { continue }
            byFolder[POSIX.parent(path), default: []].append(event)
        }
        let latest = events.map(\.id).max() ?? 0
        for watch in router.allWatches() {
            let seen = watch.seenEventID
            func isNew(_ id: FSEventStreamEventId) -> Bool { id == 0 || id > seen }
            let mapper = PathMapper(precomputedLogical: POSIX.path(watch.folder), real: watch.realPath)
            var changes = DirectoryChangeSet()
            let rescanFolders = rescans.filter { isNew($0.id) }.map(\.path)
            if dropped.contains(where: { isNew($0.id) }) || rescanFolders.contains(where: {
                Location.path(watch.realPath, isInside: $0) || Location.path($0, isInside: watch.realPath) && POSIX.parent($0) == watch.realPath
            }) || rootChanges.contains(where: { $0.path == watch.realPath && isNew($0.id) }) {
                changes.requiresRescan = true
            }
            if let folderEvents = byFolder[watch.realPath]?.filter({ isNew($0.id) }), !folderEvents.isEmpty {
                let set = DirectoryWatcher.changeSet(for: folderEvents, mapper: mapper, includedRealFolders: [])
                changes.added = set.added
                changes.removed = set.removed
                changes.modified = set.modified
                if set.requiresRescan { changes.requiresRescan = true }
            }
            if latest > 0, coveredPaths.contains(watch.realPath) { watch.markSeen(through: latest) }
            if !changes.isEmpty { watch.continuation.yield(changes) }
        }
    }
}

extension PathMapper {
    /// A mapper whose real root is already known (no `realpath` call on the event queue).
    init(precomputedLogical logical: String, real: String) {
        self.init(logicalRoot: logical, realRoot: real, firmlinks: .current)
    }
}
