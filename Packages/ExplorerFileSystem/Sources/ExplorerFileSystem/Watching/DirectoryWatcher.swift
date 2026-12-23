import CoreServices
import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// A clock that can sleep; injectable so polling tests run on accelerated time (VIEWS-G265).
public protocol SleepingClock: Sendable {
    /// Suspends for `duration` of this clock's time; throws when the task is cancelled.
    func sleep(for duration: Duration) async throws
}

/// The real clock.
public struct ContinuousSleepingClock: SleepingClock {
    public init() {}

    public func sleep(for duration: Duration) async throws {
        try await ContinuousClock().sleep(for: duration)
    }
}

/// A clock that runs `factor` times faster than real time (test-only accelerated time).
public struct AcceleratedSleepingClock: SleepingClock {
    public let factor: Double

    public init(factor: Double) {
        self.factor = max(1, factor)
    }

    public func sleep(for duration: Duration) async throws {
        try await ContinuousClock().sleep(for: duration / factor)
    }
}

/// Options of a ``DirectoryWatcher``.
public struct DirectoryWatcherOptions: Sendable, Hashable {
    /// How changes are observed.
    public enum Mechanism: Sendable, Hashable {
        /// From the volume (VIEW-204): FSEvents locally, vnode events on SMB, polling on NFS/WebDAV.
        case automatic
        case fileSystemEvents
        case vnodeEvents
        case polling
    }

    /// The FSEvents latency (0.1 s, §4.4).
    public var latency: TimeInterval
    public var mechanism: Mechanism
    /// The poll interval of volumes without notifications (5 s, VIEW-204).
    public var pollInterval: Duration
    /// Folders below the watched folder whose direct children are reported too (folders expanded
    /// in Details, VIEWS-G233), as absolute paths.
    public var includedSubfolders: Set<String>

    public init(latency: TimeInterval = 0.1, mechanism: Mechanism = .automatic, pollInterval: Duration = .seconds(5),
                includedSubfolders: Set<String> = []) {
        self.latency = latency
        self.mechanism = mechanism
        self.pollInterval = pollInterval
        self.includedSubfolders = Set(includedSubfolders.map(Location.normalizedPath))
    }
}

/// Watches one folder and reports coalesced ``DirectoryChangeSet``s of its direct children
/// (VIEW-204, §4.4).
///
/// - Local volumes: an FSEvents stream (`FileEvents | UseCFTypes`, latency 0.1 s) filtered to
///   the folder's direct children (plus ``DirectoryWatcherOptions/includedSubfolders``); each
///   reported path is re-checked with `lstat`, so a rename appears as removed + added. Lost
///   events (`MustScanSubDirs`, `UserDropped`, `KernelDropped`) and a renamed or removed root
///   set ``DirectoryChangeSet/requiresRescan``. The stream is created without `WatchRoot`:
///   that flag costs a descriptor per path component (OPS-G019), and a per-location stream
///   must not spend them; the FSEvents rename and remove events of the watched folder itself
///   stand in for `RootChanged`.
/// - SMB volumes: kernel vnode events on an `O_EVTONLY` descriptor (never blocks an unmount);
///   a change triggers a debounced re-listing that is diffed against the previous one.
/// - Volumes without notifications (NFS, WebDAV): the folder is listed every
///   ``DirectoryWatcherOptions/pollInterval`` and diffed. The model keeps such a watcher only
///   while the folder is visible in the key window (VIEWS-G260).
///
/// The stream ends when the consumer cancels; every descriptor and stream is released then.
public enum DirectoryWatcher {
    /// Starts watching `directory`.
    public static func watch(
        _ directory: URL, options: DirectoryWatcherOptions = DirectoryWatcherOptions(),
        lister: any DirectoryEnumerating = DirectoryLister(), clock: any SleepingClock = ContinuousSleepingClock()
    ) -> AsyncStream<DirectoryChangeSet> {
        let path = Location.normalizedPath(POSIX.path(directory))
        let mechanism = resolvedMechanism(options.mechanism, path: path)
        switch mechanism {
        case .fileSystemEvents:
            return fileSystemEventStream(path: path, options: options)
        case .vnodeEvents:
            return vnodeStream(path: path, lister: lister)
        case .polling, .automatic:
            return pollingStream(path: path, interval: options.pollInterval, lister: lister, clock: clock)
        }
    }

    static func resolvedMechanism(_ mechanism: DirectoryWatcherOptions.Mechanism, path: String) -> DirectoryWatcherOptions.Mechanism {
        guard mechanism == .automatic else { return mechanism }
        guard let facts = try? VolumeClassifier.mountFacts(forPath: path) else { return .fileSystemEvents }
        switch facts.changeNotificationMechanism {
        case .fileSystemEvents: return .fileSystemEvents
        case .vnodeEvents: return .vnodeEvents
        case .polling: return .polling
        }
    }

    /// Signals that something in a folder changed, without saying what (RULE-002): in its direct
    /// children, or anywhere below it. Several changes become one signal while the consumer is
    /// busy. Network volumes without notifications are signalled every `pollInterval`, because
    /// comparing a whole folder tree would cost more than looking at it again.
    public static func changeSignals(in directory: URL, includesSubfolders: Bool, pollInterval: Duration = .seconds(60),
                                     clock: any SleepingClock = ContinuousSleepingClock()) -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let path = Location.normalizedPath(POSIX.path(directory))
        guard includesSubfolders else {
            let task = Task.detached(priority: .utility) {
                for await _ in watch(directory, options: DirectoryWatcherOptions(pollInterval: pollInterval), clock: clock) { continuation.yield() }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
            return stream
        }
        guard resolvedMechanism(.automatic, path: path) == .fileSystemEvents else {
            let task = Task.detached(priority: .utility) {
                while (try? await clock.sleep(for: pollInterval)) != nil { continuation.yield() }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
            return stream
        }
        let eventStream = FileSystemEventStream(paths: [PathMapper(logicalRoot: path).realRoot], latency: 0.5, flags: kFSEventStreamCreateFlagNoDefer,
                                                queue: FileSystemEventStream.makeQueue(label: "de.macexplorer.fs.watcher.tree")) { _ in
            continuation.yield()
        }
        continuation.onTermination = { _ in eventStream.stop() }
        if !eventStream.start() { Log.fs.error("Could not start FSEvents for \(path, privacy: .private)") }
        return stream
    }

    // MARK: FSEvents

    static func fileSystemEventStream(path: String, options: DirectoryWatcherOptions) -> AsyncStream<DirectoryChangeSet> {
        let (stream, continuation) = AsyncStream.makeStream(of: DirectoryChangeSet.self)
        let mapper = PathMapper(logicalRoot: path)
        let included = Set(options.includedSubfolders.map { mapper.realPath(forLogical: $0) })
        let queue = FileSystemEventStream.makeQueue(label: "de.macexplorer.fs.watcher")
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer
        let eventStream = FileSystemEventStream(paths: [mapper.realRoot], latency: options.latency, flags: flags, queue: queue) { events in
            let changes = changeSet(for: events, mapper: mapper, includedRealFolders: included)
            if !changes.isEmpty { continuation.yield(changes) }
        }
        continuation.onTermination = { _ in eventStream.stop() }
        if !eventStream.start() {
            Log.fs.error("Could not start FSEvents for \(path, privacy: .private)")
            continuation.yield(DirectoryChangeSet(requiresRescan: true))
        }
        return stream
    }

    /// Turns FSEvents events into a change set of the watched folder's direct children.
    static func changeSet(for events: [FileSystemEventStream.Event], mapper: PathMapper, includedRealFolders: Set<String>) -> DirectoryChangeSet {
        var changes = DirectoryChangeSet()
        var states: [String: (exists: Bool, isNew: Bool)] = [:]
        var order: [String] = []
        for event in events {
            let real = mapper.normalizedEventPath(event.path)
            if event.requiresRescan { changes.requiresRescan = true }
            if real == mapper.realRoot || Location.path(mapper.realRoot, isInside: real) {
                if event.isRootChanged || event.isUnmount { changes.requiresRescan = true }
                if real == mapper.realRoot, event.isRenamedOrRemoved { changes.requiresRescan = true }
                continue
            }
            let parent = POSIX.parent(real)
            guard parent == mapper.realRoot || includedRealFolders.contains(parent) else {
                if event.isUnmount || event.isMount, Location.path(real, isInside: mapper.realRoot) { changes.requiresRescan = true }
                continue
            }
            let created = event.has(kFSEventStreamEventFlagItemCreated) || event.has(kFSEventStreamEventFlagItemRenamed)
            if states[real] == nil { order.append(real) }
            let previous = states[real]
            states[real] = (POSIX.exists(real), (previous?.isNew ?? false) || created)
        }
        for real in order {
            guard let state = states[real] else { continue }
            let url = URL(filePath: mapper.logicalPath(forReal: real))
            if !state.exists {
                changes.removed.append(url)
            } else if state.isNew {
                changes.added.append(url)
            } else {
                changes.modified.append(url)
            }
        }
        return changes
    }

    // MARK: Vnode events (SMB)

    static func vnodeStream(path: String, lister: any DirectoryEnumerating) -> AsyncStream<DirectoryChangeSet> {
        let (stream, continuation) = AsyncStream.makeStream(of: DirectoryChangeSet.self)
        let descriptor = open(path, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else {
            continuation.yield(DirectoryChangeSet(requiresRescan: true))
            continuation.finish()
            return stream
        }
        let differ = SnapshotDiffer(path: path, lister: lister, continuation: continuation)
        let source = makeVnodeSource(descriptor: descriptor, differ: differ, continuation: continuation)
        continuation.onTermination = { _ in
            source.cancel()
            differ.stop()
        }
        differ.start()
        source.resume()
        return stream
    }

    private static func makeVnodeSource(descriptor: Int32, differ: SnapshotDiffer,
                                        continuation: AsyncStream<DirectoryChangeSet>.Continuation) -> any DispatchSourceFileSystemObject {
        let queue = DispatchQueue(label: "de.macexplorer.fs.watcher.vnode", qos: .userInitiated)
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .link, .attrib, .rename, .delete, .revoke],
                                                               queue: queue)
        source.setEventHandler { @Sendable [weak source] in
            guard let source else { return }
            let events = source.data
            if events.contains(.rename) || events.contains(.delete) || events.contains(.revoke) {
                continuation.yield(DirectoryChangeSet(requiresRescan: true))
            } else {
                differ.scheduleRescan()
            }
        }
        source.setCancelHandler { @Sendable in close(descriptor) }
        return source
    }

    // MARK: Polling

    static func pollingStream(path: String, interval: Duration, lister: any DirectoryEnumerating,
                              clock: any SleepingClock) -> AsyncStream<DirectoryChangeSet> {
        let (stream, continuation) = AsyncStream.makeStream(of: DirectoryChangeSet.self)
        let task = Task.detached(priority: .utility) {
            var snapshot = await DirectorySnapshot.list(path: path, lister: lister)
            while !Task.isCancelled {
                do {
                    try await clock.sleep(for: interval)
                } catch {
                    break
                }
                let newer = await DirectorySnapshot.list(path: path, lister: lister)
                guard let previous = snapshot, let current = newer else {
                    if (snapshot == nil) != (newer == nil) { continuation.yield(DirectoryChangeSet(requiresRescan: true)) }
                    snapshot = newer
                    continue
                }
                let changes = previous.changes(to: current)
                snapshot = current
                if !changes.isEmpty { continuation.yield(changes) }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }
}

/// Maps between the logical path the caller watches (`/tmp/x`, firmlinked `/Users/…`) and the
/// real path FSEvents reports.
struct PathMapper: Sendable {
    let logicalRoot: String
    let realRoot: String
    private let firmlinks: FirmlinkTable

    init(logicalRoot: String, firmlinks: FirmlinkTable = .current) {
        let logical = Location.normalizedPath(logicalRoot)
        let resolved = (try? POSIX.realPath(logical)).map(Location.normalizedPath) ?? logical
        self.init(logicalRoot: logical, realRoot: firmlinks.userFacingPath(resolved), firmlinks: firmlinks)
    }

    init(logicalRoot: String, realRoot: String, firmlinks: FirmlinkTable = .current) {
        self.logicalRoot = Location.normalizedPath(logicalRoot)
        self.realRoot = Location.normalizedPath(realRoot)
        self.firmlinks = firmlinks
    }

    /// An event path in the comparison form of ``realRoot``.
    func normalizedEventPath(_ path: String) -> String {
        firmlinks.userFacingPath(Location.normalizedPath(path))
    }

    func logicalPath(forReal path: String) -> String {
        guard realRoot != logicalRoot, Location.path(path, isInside: realRoot) else { return path }
        return logicalRoot + path.dropFirst(realRoot.count)
    }

    func realPath(forLogical path: String) -> String {
        let path = Location.normalizedPath(path)
        guard realRoot != logicalRoot, Location.path(path, isInside: logicalRoot) else { return path }
        return realRoot + path.dropFirst(logicalRoot.count)
    }
}

/// The per-item signatures of a listing, for diffing re-listings (vnode and polling watchers).
struct DirectorySnapshot: Sendable, Hashable {
    struct Signature: Sendable, Hashable {
        var kind: ItemKind
        var size: Int64?
        var dateModified: Date?
        var dateCreated: Date?
        var flags: UInt32
    }

    var entries: [String: Signature]

    init(items: [FileItem]) {
        var entries: [String: Signature] = [:]
        for item in items {
            entries[POSIX.path(item.url)] = Signature(kind: item.kind, size: item.size, dateModified: item.dateModified,
                                                      dateCreated: item.dateCreated, flags: item.flags.rawValue)
        }
        self.entries = entries
    }

    static func list(path: String, lister: any DirectoryEnumerating) async -> DirectorySnapshot? {
        var items: [FileItem] = []
        do {
            for try await batch in lister.enumerate(URL(filePath: path, directoryHint: .isDirectory), options: DirectoryEnumerationOptions()) {
                items += batch
            }
        } catch {
            return nil
        }
        return DirectorySnapshot(items: items)
    }

    /// The changes from this snapshot to `newer` (sorted by path for stable output).
    func changes(to newer: DirectorySnapshot) -> DirectoryChangeSet {
        var changes = DirectoryChangeSet()
        for (path, signature) in newer.entries.sorted(by: { $0.key < $1.key }) {
            if let old = entries[path] {
                if old != signature { changes.modified.append(URL(filePath: path)) }
            } else {
                changes.added.append(URL(filePath: path))
            }
        }
        for path in entries.keys.sorted() where newer.entries[path] == nil {
            changes.removed.append(URL(filePath: path))
        }
        return changes
    }
}

/// Re-lists a folder after vnode events (debounced) and yields the differences.
final class SnapshotDiffer: Sendable {
    private struct State {
        var snapshot: DirectorySnapshot?
        var isScheduled = false
        var task: Task<Void, Never>?
        var isStopped = false
    }

    let path: String
    let lister: any DirectoryEnumerating
    let continuation: AsyncStream<DirectoryChangeSet>.Continuation
    let debounce: Duration
    private let state = Mutex(State())

    init(path: String, lister: any DirectoryEnumerating, continuation: AsyncStream<DirectoryChangeSet>.Continuation,
         debounce: Duration = .milliseconds(100)) {
        self.path = path
        self.lister = lister
        self.continuation = continuation
        self.debounce = debounce
    }

    func start() {
        let task = Task.detached(priority: .userInitiated) { [self] in
            let snapshot = await DirectorySnapshot.list(path: path, lister: lister)
            state.withLock { $0.snapshot = snapshot }
        }
        state.withLock { $0.task = task }
    }

    func scheduleRescan() {
        let shouldSchedule = state.withLock { state -> Bool in
            guard !state.isScheduled, !state.isStopped else { return false }
            state.isScheduled = true
            return true
        }
        guard shouldSchedule else { return }
        let task = Task.detached(priority: .userInitiated) { [self] in
            try? await Task.sleep(for: debounce)
            let newer = await DirectorySnapshot.list(path: path, lister: lister)
            let previous = state.withLock { state -> DirectorySnapshot? in
                state.isScheduled = false
                defer { state.snapshot = newer }
                return state.snapshot
            }
            guard !Task.isCancelled else { return }
            if let previous, let newer {
                let changes = previous.changes(to: newer)
                if !changes.isEmpty { continuation.yield(changes) }
            } else {
                continuation.yield(DirectoryChangeSet(requiresRescan: true))
            }
        }
        state.withLock { $0.task = task }
    }

    func stop() {
        let task = state.withLock { state -> Task<Void, Never>? in
            state.isStopped = true
            return state.task
        }
        task?.cancel()
    }
}
