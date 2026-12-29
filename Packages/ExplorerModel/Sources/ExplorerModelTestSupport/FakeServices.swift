import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerPreview
import ExplorerSearch
import ExplorerSystem
import Foundation

// Scriptable test doubles of every service protocol of ``AppServices`` (test-support API; also
// used by ExplorerCommands' and the UI packages' tests). They never touch the disk, the network,
// the pasteboard or system settings.

// MARK: - Watching

/// A ``FolderWatching`` whose identity and content events the test sends.
public nonisolated final class FakeFolderWatcher: FolderWatching, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var identityContinuations: [UUID: (folder: String, continuation: AsyncStream<FolderIdentityEvent>.Continuation)] = [:]
    private var contentContinuations: [UUID: (folder: String, continuation: AsyncStream<DirectoryChangeSet>.Continuation, tier: FolderWatchTier)] = [:]
    private var unmounted: [String] = []
    private var anchors: [String: [UInt64?]] = [:]

    /// A watcher without subscriptions.
    public init() {}

    public func watchIdentity(of folder: URL) async -> FolderIdentitySubscription {
        let (stream, continuation) = AsyncStream.makeStream(of: FolderIdentityEvent.self)
        let subscription = FolderIdentitySubscription(folder: folder, events: stream)
        lock.withLock { identityContinuations[subscription.id] = (folder.supportPath, continuation) }
        return subscription
    }

    public func revalidate(_ subscription: FolderIdentitySubscription) async -> FolderIdentityEvent? {
        nil
    }

    public func release(_ subscription: FolderIdentitySubscription) async {
        let entry = lock.withLock { identityContinuations.removeValue(forKey: subscription.id) }
        entry?.continuation.finish()
    }

    public func watchContents(of folder: URL, tier: FolderWatchTier) async -> FolderContentSubscription {
        await watchContents(of: folder, tier: tier, since: nil)
    }

    public func watchContents(of folder: URL, tier: FolderWatchTier, since eventID: UInt64?) async -> FolderContentSubscription {
        let (stream, continuation) = AsyncStream.makeStream(of: DirectoryChangeSet.self)
        let subscription = FolderContentSubscription(folder: folder, changes: stream)
        lock.withLock {
            contentContinuations[subscription.id] = (folder.supportPath, continuation, tier)
            anchors[folder.supportPath, default: []].append(eventID)
        }
        return subscription
    }

    /// The event anchors content subscriptions of a folder started from, in order (`nil` =
    /// from now on).
    public func contentAnchors(for folder: String) -> [UInt64?] {
        lock.withLock { anchors[Location.normalizedPath(folder)] ?? [] }
    }

    public func setTier(_ tier: FolderWatchTier, for subscription: FolderContentSubscription) async {
        lock.withLock { contentContinuations[subscription.id]?.tier = tier }
    }

    public func release(_ subscription: FolderContentSubscription) async {
        let entry = lock.withLock { contentContinuations.removeValue(forKey: subscription.id) }
        entry?.continuation.finish()
    }

    public func volumeWillUnmount(_ mountPoint: URL) async {
        lock.withLock { unmounted.append(mountPoint.supportPath) }
    }

    // MARK: Driving

    /// Sends a change set to every content subscription of a folder.
    public func sendChanges(_ changes: DirectoryChangeSet, in folder: String) {
        let path = Location.normalizedPath(folder)
        let targets = lock.withLock { contentContinuations.values.filter { $0.folder == path }.map(\.continuation) }
        for continuation in targets { continuation.yield(changes) }
    }

    /// Sends an identity event to every identity subscription of a folder.
    public func sendIdentity(_ event: FolderIdentityEvent, for folder: String) {
        let path = Location.normalizedPath(folder)
        let targets = lock.withLock { identityContinuations.values.filter { $0.folder == path }.map(\.continuation) }
        for continuation in targets { continuation.yield(event) }
    }

    /// The number of live content subscriptions of a folder.
    public func contentSubscriptionCount(for folder: String) -> Int {
        let path = Location.normalizedPath(folder)
        return lock.withLock { contentContinuations.values.filter { $0.folder == path }.count }
    }

    /// The tiers of the live content subscriptions of a folder.
    public func tiers(for folder: String) -> [FolderWatchTier] {
        let path = Location.normalizedPath(folder)
        return lock.withLock { contentContinuations.values.filter { $0.folder == path }.map(\.tier) }
    }

    /// The number of live identity subscriptions of a folder.
    public func identitySubscriptionCount(for folder: String) -> Int {
        let path = Location.normalizedPath(folder)
        return lock.withLock { identityContinuations.values.filter { $0.folder == path }.count }
    }

    /// The mount points released before an unmount.
    public var unmountedVolumes: [String] { lock.withLock { unmounted } }
}

// MARK: - Links, cloud, volumes, network

/// A ``LinkResolving`` with scripted open actions.
public nonisolated final class FakeLinkResolver: LinkResolving, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var actions: [String: ExplorerFileSystem.LinkResolver.OpenAction] = [:]
    private var mountTargets: [String: URL] = [:]

    /// A resolver; unscripted items open themselves.
    public init() {}

    /// Scripts the action of an item.
    public func setAction(_ action: ExplorerFileSystem.LinkResolver.OpenAction, for path: String) {
        lock.withLock { actions[Location.normalizedPath(path)] = action }
    }

    /// Scripts the target an alias resolves to after mounting.
    public func setMountTarget(_ target: URL, for path: String) {
        lock.withLock { mountTargets[Location.normalizedPath(path)] = target }
    }

    /// A resolver for the items without a scripted action (a ``LiveLinkResolver`` over real
    /// link files in a temporary folder); `nil` lets them open themselves.
    public func setUnscriptedResolver(_ resolver: (any LinkResolving)?) {
        lock.withLock { unscripted = resolver }
    }
    private var unscripted: (any LinkResolving)?

    public func openAction(for item: FileItem) async -> ExplorerFileSystem.LinkResolver.OpenAction {
        let (scripted, resolver) = lock.withLock { (actions[item.url.supportPath], unscripted) }
        if let scripted { return scripted }
        if let resolver { return await resolver.openAction(for: item) }
        return item.isFolderLike ? .navigate(item.url, keepsLinkPath: false) : .openFile(item.url)
    }

    public func resolveAliasForOpening(at url: URL, allowsMounting: Bool) async throws -> URL {
        guard let target = lock.withLock({ mountTargets[url.supportPath] }) else { throw ExplorerError(.notFound, url: url) }
        return target
    }
}

/// A ``CloudRootProviding`` with fixed roots.
public nonisolated final class FakeCloudRoots: CloudRootProviding, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var roots: [Location.VolumeSnapshot.CloudRoot]
    private var iCloud: URL?

    /// Roots and the iCloud Drive folder.
    public init(roots: [Location.VolumeSnapshot.CloudRoot] = [], iCloudDrive: URL? = nil) {
        self.roots = roots
        iCloud = iCloudDrive
    }

    /// Replaces the roots.
    public func set(roots: [Location.VolumeSnapshot.CloudRoot], iCloudDrive: URL?) {
        lock.withLock {
            self.roots = roots
            iCloud = iCloudDrive
        }
    }

    /// The home folders iCloud Desktop & Documents stores in iCloud Drive (DEV-075).
    public var syncedHomeFolders: [URL] {
        get { lock.withLock { synced } }
        set { lock.withLock { synced = newValue } }
    }
    private var synced: [URL] = []

    public func cloudRoots() async -> [Location.VolumeSnapshot.CloudRoot] { lock.withLock { roots } }
    public func iCloudDriveFolder() async -> URL? { lock.withLock { iCloud } }
    public func iCloudSyncedHomeFolders() async -> [URL] { lock.withLock { synced } }
}

/// A ``CloudStatusProviding`` with scripted providers and upload events.
public nonisolated final class FakeCloudStatus: CloudStatusProviding, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var providers: [String: String] = [:]
    private var paused: Set<String> = []
    private var continuations: [AsyncStream<CloudUploadEvent>.Continuation] = []
    private var watched: [UUID: [URL]] = [:]
    private var syncStates: [String: CloudItemState] = [:]
    private var sharingInfo: [String: CloudSharingInfo] = [:]

    /// A fake without cloud folders.
    public init() {}

    /// Sets the sharing facts ``sharing(of:)`` reports for an item (`nil`: not shared).
    public func setSharing(_ sharing: CloudSharingInfo?, for item: String) {
        let path = Location.normalizedPath(item)
        lock.withLock { sharingInfo[path] = sharing }
    }

    public func sharing(of items: [URL]) async -> [URL: CloudSharingInfo] {
        lock.withLock {
            var result: [URL: CloudSharingInfo] = [:]
            for item in items { if let info = sharingInfo[item.supportPath] { result[item] = info } }
            return result
        }
    }

    /// Sets the sync state ``syncState(of:)`` reports for a folder (`nil` removes it).
    public func setSyncState(_ state: CloudItemState?, forFolder folder: String) {
        let path = Location.normalizedPath(folder)
        lock.withLock { syncStates[path] = state }
    }

    public func syncState(of folder: URL) async -> CloudItemState? {
        let path = folder.supportPath
        return lock.withLock {
            syncStateReadCount += 1
            return syncStates[path]
        }
    }

    private var syncStateReadCount = 0
    /// The number of sync-state reads (File Provider queries, TABS-G12).
    public var syncStateReads: Int { lock.withLock { syncStateReadCount } }

    private var downloads: [URL] = []
    private var downloadHandler: (@Sendable (URL) -> Void)?
    /// Runs when a download is requested (tests create the downloaded file).
    public var onDownloadRequest: (@Sendable (URL) -> Void)? {
        get { lock.withLock { downloadHandler } }
        set { lock.withLock { downloadHandler = newValue } }
    }

    /// The downloads requested, in order.
    public var requestedDownloads: [URL] { lock.withLock { downloads } }

    public func requestDownload(of url: URL) async throws(ExplorerError) {
        let handler = lock.withLock {
            downloads.append(url)
            return downloadHandler
        }
        handler?(url)
    }

    /// Declares a cloud folder of a provider ("iCloud Drive").
    public func setProvider(_ name: String?, forFolder folder: String, syncPaused: Bool = false) {
        let path = Location.normalizedPath(folder)
        lock.withLock {
            providers[path] = name
            if syncPaused { paused.insert(path) } else { paused.remove(path) }
        }
    }

    private func root(for url: URL) -> String? {
        let path = url.supportPath
        return lock.withLock { providers.keys.filter { path == $0 || path.hasPrefix($0 + "/") }.max { $0.count < $1.count } }
    }

    public func providerName(for url: URL) async -> String? {
        guard let root = root(for: url) else { return nil }
        return lock.withLock { providers[root] }
    }

    public func isSyncPaused(for url: URL) async -> Bool {
        guard let root = root(for: url) else { return false }
        return lock.withLock { paused.contains(root) }
    }

    public func uploadEvents() -> AsyncStream<CloudUploadEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: CloudUploadEvent.self)
        lock.withLock { continuations.append(continuation) }
        return stream
    }

    public func watchUploads(of items: [URL], job: UUID) async {
        lock.withLock { watched[job] = items }
    }

    public func stopWatchingUploads(job: UUID) async {
        lock.withLock { watched[job] = nil }
    }

    /// Sends an upload event.
    public func send(_ event: CloudUploadEvent) {
        let targets = lock.withLock { continuations }
        for continuation in targets { continuation.yield(event) }
    }

    /// The watched items of a job.
    public func watchedItems(of job: UUID) -> [URL]? { lock.withLock { watched[job] } }
}

/// A ``VolumeEventSource`` whose events the test sends.
public nonisolated final class FakeVolumeEvents: VolumeEventSource, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var list: VolumeList
    private var continuations: [AsyncStream<VolumeEvent>.Continuation] = []
    /// The callers of ``start()`` waiting while the first list is held back; `nil` while not held.
    private var heldStarts: [CheckedContinuation<Void, Never>]?

    /// A source with an initial list.
    public init(list: VolumeList = VolumeList()) {
        self.list = list
    }

    public func start() async -> VolumeList {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let waits: Bool = lock.withLock {
                guard heldStarts != nil else { return false }
                heldStarts?.append(continuation)
                return true
            }
            if !waits { continuation.resume() }
        }
        return lock.withLock { list }
    }

    /// Holds back the first volume list: ``start()`` returns only after ``releaseStart()`` (a
    /// slow volume monitor at launch, TABS-G14).
    public func holdStart() {
        lock.withLock { if heldStarts == nil { heldStarts = [] } }
    }

    /// Lets every held ``start()`` return the current list.
    public func releaseStart() {
        let waiting: [CheckedContinuation<Void, Never>] = lock.withLock {
            defer { heldStarts = nil }
            return heldStarts ?? []
        }
        for continuation in waiting { continuation.resume() }
    }

    /// Whether a ``start()`` call waits for ``releaseStart()``.
    public var hasHeldStart: Bool { lock.withLock { !(heldStarts?.isEmpty ?? true) } }

    /// Replaces the list ``start()`` returns without sending an event.
    public func setStartList(_ newList: VolumeList) {
        lock.withLock { list = newList }
    }

    public func events() -> AsyncStream<VolumeEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: VolumeEvent.self)
        lock.withLock { continuations.append(continuation) }
        return stream
    }

    /// Sends an event (``VolumeEvent/volumesChanged(_:)`` also replaces the start list).
    public func send(_ event: VolumeEvent) {
        let targets: [AsyncStream<VolumeEvent>.Continuation] = lock.withLock {
            if case .volumesChanged(let newList) = event { list = newList }
            return continuations
        }
        for continuation in targets { continuation.yield(event) }
    }

    /// A local volume record for tests.
    public static func volume(name: String, mountPoint: String, uuid: String? = nil, kind: VolumeKind = .usbDrive, fileSystemType: String = "apfs",
                              isReadOnly: Bool = false, remountURL: URL? = nil, volumeClass: VolumeClass = .localFast) -> VolumeRecord {
        VolumeRecord(id: VolumeID(rawValue: uuid ?? mountPoint), mountPoint: URL(filePath: mountPoint, directoryHint: .isDirectory), name: name,
                     fileSystemType: fileSystemType, uuid: uuid, kind: kind, isLocal: remountURL == nil, isRemovable: kind == .usbDrive,
                     isEjectable: kind != .startup, isReadOnly: isReadOnly, remountURL: remountURL, volumeClass: volumeClass)
    }
}

/// A ``NetworkMounting`` that records mounts and answers with scripted mount points.
public nonisolated final class FakeNetworkMounter: NetworkMounting, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var mountPoints: [String: URL] = [:]
    private var failure: ExplorerError?
    /// The URLs mounted, in order.
    public private(set) var mounted: [URL] {
        get { lock.withLock { mountedStorage } }
        set { lock.withLock { mountedStorage = newValue } }
    }
    private var mountedStorage: [URL] = []

    /// A mounter.
    public init() {}

    /// Scripts the mount point of a server URL.
    public func setMountPoint(_ mountPoint: URL, for url: URL) {
        lock.withLock { mountPoints[url.absoluteString] = mountPoint }
    }

    /// Makes every mount fail.
    public func setFailure(_ error: ExplorerError?) {
        lock.withLock { failure = error }
    }

    private var refusesPassword = false
    /// Lets the server refuse the saved password (SRV-011).
    public func setRefusesPassword(_ refuses: Bool) { lock.withLock { refusesPassword = refuses } }

    public func connect(to url: URL, usingDifferentCredentials: Bool) async throws -> MountedAddress {
        var address = try await defaultConnect(to: url, usingDifferentCredentials: usingDifferentCredentials)
        address.refusedPassword = lock.withLock { refusesPassword }
        return address
    }

    private var credentialRequests: [URL] = []
    /// The URLs mounted with "Connect using different credentials", in order.
    public var mountedWithDifferentCredentials: [URL] { lock.withLock { credentialRequests } }

    public func mount(_ url: URL, usingDifferentCredentials: Bool) async throws -> URL {
        if usingDifferentCredentials { lock.withLock { credentialRequests.append(url) } }
        return try await mount(url)
    }

    public func mount(_ url: URL) async throws -> URL {
        let (point, error): (URL?, ExplorerError?) = lock.withLock {
            mountedStorage.append(url)
            return (mountPoints[url.absoluteString], failure)
        }
        if let error { throw error }
        return point ?? URL(filePath: "/Volumes/" + (url.lastPathComponent.isEmpty ? "Share" : url.lastPathComponent), directoryHint: .isDirectory)
    }
}

// MARK: - Operations

/// A job built by ``FakeJobBuilder`` for an intent; its outcome is decided by the test through
/// ``FakeOperationRunner``.
public nonisolated struct FakeOperationJob: OperationJob {
    /// The intent the job was built for (`nil` for jobs built directly).
    public var intent: FileOperationIntent?
    public var kind: FileOperationKind
    public var initialProgress: OperationProgress
    public var involvedVolumeURLs: [URL]

    /// A job of a kind.
    public init(kind: FileOperationKind, intent: FileOperationIntent? = nil, destination: URL? = nil, totalItems: Int? = nil) {
        self.intent = intent
        self.kind = kind
        initialProgress = OperationProgress(kind: kind, destinationName: destination?.lastPathComponent, totalItems: totalItems,
                                            startedAt: Date(timeIntervalSinceReferenceDate: 800_000_000))
        involvedVolumeURLs = destination.map { [$0] } ?? []
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        OperationOutcome()
    }
}

/// An ``OperationJobBuilding`` that records intents and builds ``FakeOperationJob``s.
public nonisolated final class FakeJobBuilder: OperationJobBuilding, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var intentsStorage: [FileOperationIntent] = []
    private var deletes: [(items: [URL], permanently: Bool)] = []
    private var confirmation: DeleteConfirmation?
    private var buildError: ExplorerError?

    /// A builder.
    public init() {}

    /// The intents built, in order.
    public var intents: [FileOperationIntent] { lock.withLock { intentsStorage } }
    /// The delete plans requested.
    public var deleteRequests: [(items: [URL], permanently: Bool)] { lock.withLock { deletes } }

    /// The confirmation the next delete plans carry.
    public func setDeleteConfirmation(_ confirmation: DeleteConfirmation?) {
        lock.withLock { self.confirmation = confirmation }
    }

    /// Makes building fail.
    public func setBuildError(_ error: ExplorerError?) {
        lock.withLock { buildError = error }
    }

    public func makeJob(for intent: FileOperationIntent, settings: AppSettings) throws -> any OperationJob {
        if let error = lock.withLock({ buildError }) { throw error }
        lock.withLock { intentsStorage.append(intent) }
        if case .job(let job) = intent { return job }
        return FakeOperationJob(kind: intent.kind, intent: intent, destination: intent.destinationFolder, totalItems: intent.itemCount)
    }

    public func planDelete(_ items: [URL], permanently: Bool, settings: AppSettings) async -> DeleteRequestPlan {
        let confirmation: DeleteConfirmation? = lock.withLock {
            deletes.append((items, permanently))
            return self.confirmation
        }
        let intent: FileOperationIntent = permanently ? .deletePermanently(items: items) : .moveToTrash(items: items, confirmed: true)
        let job = FakeOperationJob(kind: permanently ? .deletePermanently : .moveToTrash, intent: intent, totalItems: items.count)
        return DeleteRequestPlan(confirmation: confirmation ?? (permanently ? DeleteConfirmation(kind: .deletePermanently, names: items.map(\.lastPathComponent)) : nil),
                                 job: job)
    }
}

/// A ``FileOperationRunning`` that records submitted jobs and finishes them when the test says
/// so (or immediately with ``autoOutcome``).
public nonisolated final class FakeOperationRunner: FileOperationRunning, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var continuations: [AsyncStream<OperationUpdate>.Continuation] = []
    private var jobsStorage: [(id: UUID, job: any OperationJob)] = []
    private var progress: [UUID: OperationProgress] = [:]
    private var waiters: [UUID: [CheckedContinuation<OperationOutcome, any Error>]] = [:]
    private var outcomes: [UUID: Result<OperationOutcome, OperationFailure>] = [:]
    private var controls: [(String, UUID?)] = []
    private var auto: (@Sendable (any OperationJob) -> OperationOutcome?)?

    /// A runner.
    public init() {}

    /// Finishes every submitted job at once with the returned outcome (`nil` keeps it running).
    public func setAutoOutcome(_ outcome: (@Sendable (any OperationJob) -> OperationOutcome?)?) {
        lock.withLock { auto = outcome }
    }

    /// The submitted jobs in order.
    public var submittedJobs: [(id: UUID, job: any OperationJob)] { lock.withLock { jobsStorage } }
    /// The control calls ("pause", "resume", "cancel", "cancelAll", "startNow") with their job.
    public var controlCalls: [(String, UUID?)] { lock.withLock { controls } }

    public func updates() -> AsyncStream<OperationUpdate> {
        let (stream, continuation) = AsyncStream.makeStream(of: OperationUpdate.self)
        lock.withLock { continuations.append(continuation) }
        return stream
    }

    private func send(_ update: OperationUpdate) {
        let targets = lock.withLock { continuations }
        for continuation in targets { continuation.yield(update) }
    }

    public func submit(_ job: any OperationJob) async -> UUID {
        let id = UUID()
        var snapshot = job.initialProgress
        snapshot.id = id
        let autoOutcome: OperationOutcome? = lock.withLock {
            jobsStorage.append((id, job))
            progress[id] = snapshot
            return auto?(job)
        }
        send(.submitted(snapshot))
        if let autoOutcome {
            Task { self.finish(id, outcome: autoOutcome) }
        }
        return id
    }

    /// Reports progress of a job.
    public func report(_ id: UUID, completedItems: Int, totalItems: Int? = nil, detail: OperationStatusDetail? = nil) {
        let snapshot: OperationProgress? = lock.withLock {
            guard var current = progress[id] else { return nil }
            current.completedItems = completedItems
            if let totalItems { current.totalItems = totalItems }
            current.phase = .running
            progress[id] = current
            return current
        }
        if let snapshot { send(.progress(snapshot, detail: detail)) }
    }

    /// Finishes a job.
    public func finish(_ id: UUID, outcome: OperationOutcome) {
        let (snapshot, waiting): (OperationProgress?, [CheckedContinuation<OperationOutcome, any Error>]) = lock.withLock {
            var current = progress[id]
            current?.phase = outcome.wasCancelled ? .cancelled : .finished
            if let total = current?.totalItems { current?.completedItems = total }
            outcomes[id] = .success(outcome)
            return (current, waiters.removeValue(forKey: id) ?? [])
        }
        if let snapshot { send(.finished(snapshot, outcome)) }
        for waiter in waiting { waiter.resume(returning: outcome) }
    }

    /// Fails a job.
    public func fail(_ id: UUID, failure: OperationFailure) {
        let (snapshot, waiting): (OperationProgress?, [CheckedContinuation<OperationOutcome, any Error>]) = lock.withLock {
            var current = progress[id]
            current?.phase = .failed
            outcomes[id] = .failure(failure)
            return (current, waiters.removeValue(forKey: id) ?? [])
        }
        if let snapshot { send(.failed(snapshot, failure)) }
        for waiter in waiting { waiter.resume(throwing: failure) }
    }

    public func outcome(of id: UUID) async throws -> OperationOutcome {
        try await withCheckedThrowingContinuation { continuation in
            let result: Result<OperationOutcome, OperationFailure>? = lock.withLock {
                if let result = outcomes[id] { return result }
                waiters[id, default: []].append(continuation)
                return nil
            }
            if let result { continuation.resume(with: result.mapError { $0 as any Error }) }
        }
    }

    public func pause(_ id: UUID) async { lock.withLock { controls.append(("pause", id)) } }
    public func resume(_ id: UUID) async { lock.withLock { controls.append(("resume", id)) } }
    public func cancel(_ id: UUID) async { lock.withLock { controls.append(("cancel", id)) } }
    public func cancelAll() async { lock.withLock { controls.append(("cancelAll", nil)) } }
    public func startNow(_ id: UUID) async { lock.withLock { controls.append(("startNow", id)) } }
}

/// An ``UndoExecuting`` with scripted validations; its inverse jobs are ``FakeOperationJob``s.
public nonisolated final class FakeUndoExecutor: UndoExecuting, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var validations: [UUID: UndoRecord.Validation] = [:]
    private var built: [(record: UndoRecord, onlyItems: [Int]?)] = []

    /// An executor that validates every record as ready.
    public init() {}

    /// Scripts the validation of a record.
    public func setValidation(_ validation: UndoRecord.Validation, for record: UndoRecord) {
        lock.withLock { validations[record.id] = validation }
    }

    /// The inverse jobs built, in order.
    public var builtJobs: [(record: UndoRecord, onlyItems: [Int]?)] { lock.withLock { built } }

    public func validate(_ record: UndoRecord) async -> UndoRecord.Validation {
        lock.withLock { validations[record.id] } ?? .ready
    }

    public func job(for record: UndoRecord, onlyItems: [Int]?) -> any OperationJob {
        lock.withLock { built.append((record, onlyItems)) }
        return FakeOperationJob(kind: record.kind)
    }
}

// MARK: - Apps, sounds, system

/// An ``ApplicationOpening`` that records what was opened.
public nonisolated final class FakeApplications: ApplicationOpening, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var openedStorage: [URL] = []
    private var openedWith: [(urls: [URL], application: URL, always: Bool)] = []
    private var addresses: [URL] = []
    private var unassociated: Set<String> = []
    /// Whether default handlers accept URLs.
    public var handlesAddresses = true
    private var schemeHandlerStorage: [String: ApplicationInfo] = [:]
    private var openWithStorage: (@Sendable ([URL]) -> [ApplicationInfo])?
    /// The apps that open every one of the given files (Open With ▸); `nil`: TextEdit opens
    /// everything.
    public var sharedApplications: (@Sendable ([URL]) -> [ApplicationInfo])? {
        get { lock.withLock { openWithStorage } }
        set { lock.withLock { openWithStorage = newValue } }
    }
    /// The default apps of URL schemes (`ftp` → an FTP client).
    public var schemeHandlers: [String: ApplicationInfo] {
        get { lock.withLock { schemeHandlerStorage } }
        set { lock.withLock { schemeHandlerStorage = newValue } }
    }

    /// A fake.
    public init() {}

    /// The files opened with their default apps, in order.
    public var opened: [URL] { lock.withLock { openedStorage } }
    /// The Open With calls.
    public var openedWithApplication: [(urls: [URL], application: URL, always: Bool)] { lock.withLock { openedWith } }
    /// The addresses opened with default handlers.
    public var openedAddresses: [URL] { lock.withLock { addresses } }

    /// Declares a file type without a default app.
    public func setUnassociated(_ path: String) {
        lock.withLock { _ = unassociated.insert(Location.normalizedPath(path)) }
    }

    private static let app = ApplicationInfo(url: URL(filePath: "/Applications/TextEdit.app", directoryHint: .isDirectory),
                                             bundleIdentifier: "com.apple.TextEdit", name: "TextEdit")

    public func openPlan(for urls: [URL]) async -> OpenPlan {
        let (associated, missing) = lock.withLock { (urls.filter { !unassociated.contains($0.supportPath) }, urls.filter { unassociated.contains($0.supportPath) }) }
        return OpenPlan(groups: associated.isEmpty ? [] : [OpenPlan.Group(application: Self.app, urls: associated)], unassociated: missing)
    }

    public func open(_ plan: OpenPlan) async -> [ApplicationOpenFailure] {
        lock.withLock { openedStorage += plan.groups.flatMap(\.urls) }
        return []
    }

    public func open(_ urls: [URL], with applicationURL: URL) async throws(ExplorerError) {
        lock.withLock { openedWith.append((urls, applicationURL, false)) }
    }

    public func openAlways(_ urls: [URL], with applicationURL: URL) async throws(ExplorerError) {
        lock.withLock { openedWith.append((urls, applicationURL, true)) }
    }

    public func openWithDefaultHandler(_ url: URL) async -> Bool {
        lock.withLock { addresses.append(url) }
        return handlesAddresses
    }

    public func openWithList(for urls: [URL]) async -> OpenWithList {
        if let shared = sharedApplications {
            let applications = shared(urls)
            return OpenWithList(entries: applications.enumerated().map { OpenWithList.Entry(application: $1, isDefault: $0 == 0) },
                                defaultApplication: applications.first, appStoreSearchURL: nil)
        }
        return OpenWithList(entries: [OpenWithList.Entry(application: Self.app, isDefault: true)], defaultApplication: Self.app, appStoreSearchURL: nil)
    }

    public func defaultApplication(forURLScheme scheme: String) async -> ApplicationInfo? {
        lock.withLock { schemeHandlerStorage[scheme.lowercased()] }
    }
}

/// A ``UISoundPlaying`` that records sounds and beeps.
public nonisolated final class FakeSounds: UISoundPlaying, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var played: [String] = []

    /// A fake.
    public init() {}

    /// The sounds played ("click", "moveToTrash", "emptyTrash", "beep").
    public var sounds: [String] { lock.withLock { played } }

    public func playNavigationClick(enabled: Bool, sound: NavigationClickSound) -> Bool {
        guard enabled else { return false }
        lock.withLock { played.append("click") }
        return true
    }

    public func playTrashSound(_ sound: TrashSound, enabled: Bool) -> Bool {
        guard enabled else { return false }
        lock.withLock { played.append(sound == .emptyTrash ? "emptyTrash" : "moveToTrash") }
        return true
    }

    public func beep() {
        lock.withLock { played.append("beep") }
    }
}

/// A ``SystemShortcutProviding`` with a fixed snapshot.
public nonisolated final class FakeSystemShortcuts: SystemShortcutProviding, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var current: SystemShortcutSnapshot

    /// A provider of `snapshot`.
    public init(snapshot: SystemShortcutSnapshot = SystemShortcutSnapshot(hotKeys: [])) {
        current = snapshot
    }

    /// Replaces the snapshot.
    public func set(_ snapshot: SystemShortcutSnapshot) { lock.withLock { current = snapshot } }

    public func snapshot() -> SystemShortcutSnapshot { lock.withLock { current } }
}

/// A ``PrivacyServicing`` that records the panes opened.
public nonisolated final class FakePrivacy: PrivacyServicing, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var status: PrivacyAccessStatus
    private var opened: [PrivacyCategory] = []

    /// A fake with a Full Disk Access state.
    public init(fullDiskAccess: PrivacyAccessStatus = .granted) {
        status = fullDiskAccess
    }

    /// Changes the Full Disk Access state.
    public func setFullDiskAccess(_ status: PrivacyAccessStatus) { lock.withLock { self.status = status } }
    /// The categories whose settings were opened.
    public var openedCategories: [PrivacyCategory] { lock.withLock { opened } }

    public func fullDiskAccessStatus() async -> PrivacyAccessStatus { lock.withLock { status } }

    public func openPrivacySettings(for category: PrivacyCategory) async -> Bool {
        lock.withLock { opened.append(category) }
        return true
    }
}

// MARK: - Search, metadata, Quick Look

/// A ``SearchRunning`` whose event streams the test drives.
public nonisolated final class FakeSearchRunner: SearchRunning, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var continuations: [(request: SearchRequest, continuation: AsyncThrowingStream<SearchEvent, any Error>.Continuation)] = []
    private var requests: [SearchRequest] = []
    private var locationsStorage: [SearchEngine.Locations] = []
    private var settingsStorage: [SearchSettings] = []

    /// A runner.
    public init() {}

    /// The settings of every search started, in order.
    public var startedSettings: [SearchSettings] { lock.withLock { settingsStorage } }

    /// Every search started, in order.
    public var startedRequests: [SearchRequest] { lock.withLock { requests } }
    /// The locations of every search started, in order.
    public var startedLocations: [SearchEngine.Locations] { lock.withLock { locationsStorage } }
    /// The number of searches whose streams are still open.
    public var openStreamCount: Int { lock.withLock { continuations.count } }

    public func search(_ request: SearchRequest, settings: SearchSettings, locations: SearchEngine.Locations,
                       query: SearchQuery?) -> AsyncThrowingStream<SearchEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: SearchEvent.self, throwing: (any Error).self)
        lock.withLock {
            requests.append(request)
            locationsStorage.append(locations)
            settingsStorage.append(settings)
            continuations.append((request, continuation))
        }
        continuation.onTermination = { [weak self] _ in
            self?.lock.withLock { self?.continuations.removeAll { $0.request == request } }
        }
        return stream
    }

    public func matcher(for request: SearchRequest, settings: SearchSettings, query: SearchQuery?) -> SearchMatcher {
        SearchMatcher(query: query ?? parse(request.query), settings: settings)
    }

    public func parse(_ text: String) -> SearchQuery {
        AQSParser(language: .english, locale: Locale(identifier: "en_US")).parse(text)
    }

    /// Sends an event to the latest search of a query (or the latest search).
    public func send(_ event: SearchEvent, query: String? = nil) {
        let target = lock.withLock { continuations.last { query == nil || $0.request.query == query }?.continuation }
        target?.yield(event)
    }

    /// Ends the latest search of a query.
    public func finishStream(query: String? = nil) {
        let target = lock.withLock { continuations.last { query == nil || $0.request.query == query }?.continuation }
        target?.finish()
    }
}

/// A ``SearchConnectorRunning`` with scripted results per connector; nothing touches the network.
public nonisolated final class FakeSearchConnectors: SearchConnectorRunning, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var answers: [UUID: [OpenSearchResult]] = [:]
    private var failures: [UUID: ExplorerError] = [:]
    private var runs: [(query: String, connector: UUID)] = []

    public init() {}

    /// The searches run, in order (query and connector).
    public var queries: [(query: String, connector: UUID)] { lock.withLock { runs } }

    /// Scripts the results of a connector.
    public func set(_ results: [OpenSearchResult], for connector: SearchConnector) {
        lock.withLock { answers[connector.id] = results }
    }

    /// Makes a connector fail (`nil` removes the failure).
    public func setFailure(_ error: ExplorerError?, for connector: SearchConnector) {
        lock.withLock { failures[connector.id] = error }
    }

    public func results(of query: String, connector: SearchConnector) async throws -> [OpenSearchResult] {
        let (results, failure) = lock.withLock { () -> ([OpenSearchResult], ExplorerError?) in
            runs.append((query, connector.id))
            return (answers[connector.id] ?? [], failures[connector.id])
        }
        if let failure { throw failure }
        return results
    }
}

/// A ``MetadataLoading`` that returns scripted values and counts calls.
public nonisolated final class FakeMetadataLoader: MetadataLoading, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var values: [String: [PropertyKey: PropertyValue]] = [:]
    private var calls: [(path: String, keys: Set<PropertyKey>)] = []
    private var invalidated: [URL] = []

    /// A loader.
    public init() {}

    /// Scripts values of an item.
    public func setValues(_ values: [PropertyKey: PropertyValue], for path: String) {
        lock.withLock { self.values[Location.normalizedPath(path)] = values }
    }

    /// The loads made.
    public var loadCalls: [(path: String, keys: Set<PropertyKey>)] { lock.withLock { calls } }
    /// The invalidated URLs.
    public var invalidatedURLs: [URL] { lock.withLock { invalidated } }

    public func values(for item: FileItem, keys: Set<PropertyKey>, allowsSpotlight: Bool) async -> [PropertyKey: PropertyValue] {
        let path = item.url.supportPath
        return lock.withLock {
            calls.append((path, keys))
            return (values[path] ?? [:]).filter { keys.contains($0.key) }
        }
    }

    public func invalidate(_ url: URL) {
        lock.withLock { invalidated.append(url) }
    }
}

/// A ``QuickLookFilePreparing`` that returns URLs in a virtual preview folder and records calls.
public nonisolated final class FakeQuickLookFiles: QuickLookFilePreparing, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var calls: [String] = []
    private var blocked: Set<String> = []
    private var sessionFolderStorage: URL
    private var extraction: (@Sendable (_ entryPath: String, _ archive: URL, _ destination: URL) throws -> Void)?
    private var requiredPassword: String?
    private var triedPasswordsValue: [String?] = []

    /// The session folder the prepared files are placed in: a virtual folder by default; tests
    /// that need real files (a promised archive entry's contents, DEV-081) set a temporary folder
    /// and an extraction with ``setExtraction(_:)``.
    public var sessionFolder: URL {
        get { lock.withLock { sessionFolderStorage } }
        set { lock.withLock { sessionFolderStorage = newValue } }
    }

    /// A fake over a session folder (virtual by default; the fake itself never writes there).
    public init(sessionFolder: URL = URL(filePath: "/QuickLookPreview/session", directoryHint: .isDirectory)) {
        sessionFolderStorage = sessionFolder
    }

    /// The calls ("extract:<entry>", "clone:<path>", "thumbnail:<path>", "placeholder:<path>", "cleanup:<age>").
    public var recordedCalls: [String] { lock.withLock { calls } }

    /// What extracting an archive entry does besides returning its path in the session folder
    /// (the test writes the entry's contents there, or throws to fail the extraction).
    public func setExtraction(_ handler: (@Sendable (_ entryPath: String, _ archive: URL, _ destination: URL) throws -> Void)?) {
        lock.withLock { extraction = handler }
    }

    /// Declares a file as a quarantined web file.
    public func setBlockedWebFile(_ path: String) {
        lock.withLock { _ = blocked.insert(Location.normalizedPath(path)) }
    }

    /// Makes every archive entry encrypted with `password` (`nil`: unencrypted): extracting
    /// without it fails with `wrongPassword` like ExplorerFileSystem's ZIP reader (DEV-085).
    public func setRequiredPassword(_ password: String?) {
        lock.withLock { requiredPassword = password }
    }

    /// The passwords the extractions tried, in order (`nil` = none).
    public var triedPasswords: [String?] { lock.withLock { triedPasswordsValue } }

    public func extractArchiveEntry(_ entryPath: String, of archive: URL) async throws -> URL {
        try await extractArchiveEntry(entryPath, of: archive, password: nil)
    }

    public func extractArchiveEntry(_ entryPath: String, of archive: URL, password: ArchivePassword?) async throws -> URL {
        let (folder, handler, required) = lock.withLock {
            calls.append("extract:" + entryPath)
            triedPasswordsValue.append(password?.value)
            return (sessionFolderStorage, extraction, requiredPassword)
        }
        if let required, password?.value != required {
            throw ExplorerError(.archiveError(.wrongPassword), url: archive, itemName: (entryPath as NSString).lastPathComponent)
        }
        let destination = folder.appending(components: archive.lastPathComponent, entryPath) // posix-name: the archive’s POSIX name and the entry’s POSIX path
        try handler?(entryPath, archive, destination)
        return destination
    }

    public func cloneForPreview(_ url: URL) async throws -> URL {
        lock.withLock { calls.append("clone:" + url.supportPath) }
        return sessionFolder.appending(component: url.lastPathComponent) // posix-name: the file’s POSIX name
    }

    public func thumbnailFile(for url: URL, title: String) async -> URL? {
        lock.withLock { calls.append("thumbnail:" + url.supportPath) }
        return sessionFolder.appending(component: FileNameCodec.posix(fromDisplay: title) + ".png")
    }

    public func blockedWebFilePlaceholder(for url: URL, text: String) async -> URL? {
        lock.withLock { calls.append("placeholder:" + url.supportPath) }
        return sessionFolder.appending(components: "Placeholders", url.pathExtension + ".png") // posix-name: a generated name from the extension
    }

    public func isBlockedWebFile(_ url: URL) async -> Bool {
        lock.withLock { blocked.contains(url.supportPath) }
    }

    public func removeTemporaryFiles(olderThan age: TimeInterval?) async {
        lock.withLock { calls.append("cleanup:" + (age.map { String(Int($0)) } ?? "session")) }
    }
}

// MARK: - Keyboard, accessibility, feedback

/// A ``KeyboardLayoutProviding`` over a table of key caps (test layouts).
public final class FakeKeyboardLayouts: KeyboardLayoutProviding {
    /// The active layout.
    public var currentLayout: KeyboardLayoutInfo
    /// Key code → (unshifted, shifted) characters.
    public var table: [UInt16: (plain: String, shifted: String)]

    /// A layout with a table.
    public init(layout: KeyboardLayoutInfo = .us, table: [UInt16: (plain: String, shifted: String)] = FakeKeyboardLayouts.usTable) {
        currentLayout = layout
        self.table = table
    }

    public func translate(keyCode: UInt16, modifiers: KeyChord.Modifiers) -> KeyTranslation? {
        guard let entry = table[keyCode] else { return nil }
        return KeyTranslation(characters: modifiers.contains(.shift) ? entry.shifted : entry.plain)
    }

    /// The US ANSI key caps of the character keys.
    public nonisolated static let usTable: [UInt16: (plain: String, shifted: String)] = [
        0x00: ("a", "A"), 0x01: ("s", "S"), 0x02: ("d", "D"), 0x03: ("f", "F"), 0x04: ("h", "H"), 0x05: ("g", "G"), 0x06: ("z", "Z"),
        0x07: ("x", "X"), 0x08: ("c", "C"), 0x09: ("v", "V"), 0x0B: ("b", "B"), 0x0C: ("q", "Q"), 0x0D: ("w", "W"), 0x0E: ("e", "E"),
        0x0F: ("r", "R"), 0x10: ("y", "Y"), 0x11: ("t", "T"), 0x12: ("1", "!"), 0x13: ("2", "@"), 0x14: ("3", "#"), 0x15: ("4", "$"),
        0x16: ("6", "^"), 0x17: ("5", "%"), 0x18: ("=", "+"), 0x19: ("9", "("), 0x1A: ("7", "&"), 0x1B: ("-", "_"), 0x1C: ("8", "*"),
        0x1D: ("0", ")"), 0x1E: ("]", "}"), 0x1F: ("o", "O"), 0x20: ("u", "U"), 0x21: ("[", "{"), 0x22: ("i", "I"), 0x23: ("p", "P"),
        0x25: ("l", "L"), 0x26: ("j", "J"), 0x27: ("'", "\""), 0x28: ("k", "K"), 0x29: (";", ":"), 0x2A: ("\\", "|"), 0x2B: (",", "<"),
        0x2C: ("/", "?"), 0x2D: ("n", "N"), 0x2E: ("m", "M"), 0x2F: (".", ">"), 0x32: ("`", "~"),
    ]

    /// The German ISO key caps (the keys that differ from US: `ü` on 0x21, `ö` on 0x29, `ä` on
    /// 0x27, `ß` on 0x1B, `z`/`y` swapped, `-` on 0x2C).
    public nonisolated static let germanTable: [UInt16: (plain: String, shifted: String)] = {
        var table = usTable
        table[0x10] = ("z", "Z")
        table[0x06] = ("y", "Y")
        table[0x21] = ("ü", "Ü")
        table[0x29] = ("ö", "Ö")
        table[0x27] = ("ä", "Ä")
        table[0x1B] = ("ß", "?")
        table[0x18] = ("´", "`")
        table[0x1E] = ("+", "*")
        table[0x2A] = ("#", "'")
        table[0x2B] = (",", ";")
        table[0x2F] = (".", ":")
        table[0x2C] = ("-", "_")
        table[0x12] = ("1", "!")
        table[0x13] = ("2", "\"")
        table[0x14] = ("3", "§")
        table[0x16] = ("6", "&")
        table[0x1A] = ("7", "/")
        table[0x1C] = ("8", "(")
        table[0x19] = ("9", ")")
        table[0x1D] = ("0", "=")
        table[0x32] = ("<", ">")
        return table
    }()

    /// The German layout description.
    public nonisolated static let german = KeyboardLayoutInfo(identifier: "com.apple.keylayout.German", localizedName: "German", languageCode: "de")
}

/// A ``UserKeyEquivalentsProviding`` with fixed App Shortcuts.
public final class FakeUserKeyEquivalents: UserKeyEquivalentsProviding {
    /// Title → `NSUserKeyEquivalents` code.
    public var equivalents: [String: String]

    /// App Shortcuts.
    public init(_ equivalents: [String: String] = [:]) {
        self.equivalents = equivalents
    }

    public func userKeyEquivalents() -> [String: String] { equivalents }
}

/// A ``ScreenReaderStatusProviding`` the test switches.
public final class FakeScreenReader: ScreenReaderStatusProviding {
    public var onChange: (() -> Void)?
    /// Whether VoiceOver runs; changes call ``onChange``.
    public var isVoiceOverRunning: Bool {
        didSet { onChange?() }
    }

    /// A screen reader state.
    public init(isVoiceOverRunning: Bool = true) {
        self.isVoiceOverRunning = isVoiceOverRunning
    }
}

/// An ``AnnouncementSink`` that records posts.
public final class RecordingAnnouncementSink: AnnouncementSink {
    /// The posted texts with priorities, in order.
    public private(set) var posts: [(text: String, priority: AnnouncementPriority)] = []

    /// A sink.
    public init() {}

    public func post(_ text: String, priority: AnnouncementPriority) {
        posts.append((text, priority))
    }

    /// The posted texts.
    public var texts: [String] { posts.map(\.text) }

    /// Forgets the posts.
    public func reset() { posts.removeAll() }
}

/// Content snippets from scripted file contents (``ContentSnippetExtracting``).
public nonisolated final class FakeContentSnippets: ContentSnippetExtracting, @unchecked Sendable {
    private let lock = NSLock()
    private var contents: [String: String] = [:]
    private var requests: [String] = []

    /// A fake without contents.
    public init() {}

    /// Sets the text contents of a file (`nil` removes them: the format counts as unsupported).
    public func setContents(_ text: String?, forFile path: String) {
        let key = Location.normalizedPath(path)
        lock.withLock { contents[key] = text }
    }

    /// The paths snippets were requested for, in order.
    public var requestedPaths: [String] { lock.withLock { requests } }

    public func snippet(of item: FileItem, needles: [String], settings: SearchSettings) async -> ContentSnippet? {
        let path = item.url.supportPath
        let text = lock.withLock { () -> String? in
            requests.append(path)
            return contents[path]
        }
        guard let text, !Task.isCancelled else { return nil }
        return ContentSnippet.make(from: text, needles: needles, distinguishesDiacritics: settings.distinguishesDiacritics)
    }
}
