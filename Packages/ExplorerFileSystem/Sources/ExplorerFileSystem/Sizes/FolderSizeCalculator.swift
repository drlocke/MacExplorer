import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// The recursive size of a folder or package at one moment (PANE-135, VIEW-029).
public struct FolderSizeSnapshot: Sendable, Hashable {
    /// Files counted; a package counts as one file (Finder semantics), symbolic links count as
    /// files but add no size, hard-linked files count once.
    public var fileCount: Int
    /// Subfolders counted (the measured folder itself is not included).
    public var folderCount: Int
    /// The logical size (data + resource fork, D-03).
    public var logicalSize: Int64
    /// The allocated size ("Size on disk").
    public var allocatedSize: Int64
    /// Subfolders that could not be read ("Some items couldn't be read.").
    public var unreadableFolderCount: Int
    /// Dataless (cloud-only) folders that were not entered (VIEWS-G274).
    public var skippedDatalessFolderCount: Int
    /// The measured item itself is a dataless folder: nothing was enumerated and the Size cell
    /// shows "—" (VIEW-029).
    public var isDatalessRoot: Bool
    /// The walk finished (false while counting).
    public var isComplete: Bool

    public init(fileCount: Int = 0, folderCount: Int = 0, logicalSize: Int64 = 0, allocatedSize: Int64 = 0, unreadableFolderCount: Int = 0,
                skippedDatalessFolderCount: Int = 0, isDatalessRoot: Bool = false, isComplete: Bool = false) {
        self.fileCount = fileCount
        self.folderCount = folderCount
        self.logicalSize = logicalSize
        self.allocatedSize = allocatedSize
        self.unreadableFolderCount = unreadableFolderCount
        self.skippedDatalessFolderCount = skippedDatalessFolderCount
        self.isDatalessRoot = isDatalessRoot
        self.isComplete = isComplete
    }

    /// Whether some items could not be read.
    public var hasUnreadableItems: Bool { unreadableFolderCount > 0 }

    /// "Contains: 1,000 Files, 50 Folders" / „Enthält: 1.000 Dateien, 50 Ordner“ (PANE-135).
    public var containsText: String {
        loc("fs.size.contains \(Int64(fileCount)) \(Int64(folderCount))")
    }

    /// "Some items couldn't be read." / „Einige Objekte konnten nicht gelesen werden.“
    public static var someItemsUnreadableText: String { loc("fs.size.someItemsUnreadable") }
}

/// Options of a size walk.
public struct FolderSizeOptions: Sendable, Hashable {
    /// Count packages as one file and add their inner sizes (Finder, PANE-135).
    public var countsPackagesAsFiles: Bool
    /// Walk into volumes mounted below the folder.
    public var crossesMountPoints: Bool

    public init(countsPackagesAsFiles: Bool = true, crossesMountPoints: Bool = false) {
        self.countsPackagesAsFiles = countsPackagesAsFiles
        self.crossesMountPoints = crossesMountPoints
    }
}

/// Computes folder and package sizes (VIEW-029, PANE-135).
///
/// The walker reads each folder with `getattrlistbulk` (`ATTR_CMN_OBJTYPE`,
/// `ATTR_FILE_TOTALSIZE`, `ATTR_FILE_ALLOCSIZE`, `ATTR_CMN_FILEID`, link count, flags,
/// FinderInfo) on the low-priority sizes lane of the ``IOScheduler`` with the dataless policy
/// off: symbolic links are never followed, hard-linked files are counted once per
/// (device, file ID), dataless folders are not entered, other volumes are not crossed and
/// unreadable subfolders are skipped and counted. Live snapshots are published at most
/// ``reportInterval`` apart (10 per second); cancelling the consumer stops the walk at the next
/// folder or bulk read.
///
/// Final results are cached per folder path until ``invalidate(_:)`` (change events) removes
/// them together with the cached sizes of every ancestor.
///
/// **Pausing** (TABS-G12): a walk whose consumer stops listening before it completes is
/// paused, not lost. The calculator keeps its counts, the hard links it has seen and the folders
/// still to read; the next ``sizes(of:options:)`` for the same item and options first delivers
/// the paused snapshot and continues from there instead of starting again. A folder whose bulk
/// read was interrupted is read again in full, so nothing is counted twice. ``invalidate(_:)``
/// drops paused walks like cached results, and at most ``maximumPausedWalks`` are kept (the
/// least recently paused go first).
public final class FolderSizeCalculator: Sendable {
    /// The most paused walks kept for resuming.
    public static let maximumPausedWalks = 64

    /// The scheduler whose sizes lane runs the walks.
    public let scheduler: IOScheduler
    /// The shortest time between two live snapshots.
    public let reportInterval: Duration
    let types: TypeDescriptions

    private struct State {
        var cache: [String: FolderSizeSnapshot] = [:]
        var activeWalks = 0
        /// Walks stopped before they completed, by item path and options.
        var paused: [PausedKey: PausedWalk] = [:]
        var pauseCounter: UInt64 = 0
        /// Running walks by path; `true` once an invalidation touched the path while it ran (its
        /// result is neither cached nor kept for resuming).
        var running: [UUID: (path: String, invalidated: Bool)] = [:]
    }

    /// Identifies a paused walk: the same item measured with the same options.
    struct PausedKey: Hashable {
        var path: String
        var options: FolderSizeOptions
    }

    /// Everything a stopped walk needs to continue.
    struct PausedWalk {
        var walk: Walk
        /// When it was paused (the oldest is dropped first).
        var order: UInt64
    }

    private let state = Mutex(State())

    public init(scheduler: IOScheduler = .shared, reportInterval: Duration = .milliseconds(100), typeDescriptions: TypeDescriptions = .shared) {
        self.scheduler = scheduler
        self.reportInterval = reportInterval
        types = typeDescriptions
    }

    /// The number of walks running now (a closed Properties window leaves none behind).
    public var activeWalkCount: Int { state.withLock { $0.activeWalks } }

    /// The number of paused walks kept for resuming.
    public var pausedWalkCount: Int { state.withLock { $0.paused.count } }

    /// The progress of the paused walk of `url`, if one waits to be resumed.
    public func pausedSize(of url: URL, options: FolderSizeOptions = FolderSizeOptions()) -> FolderSizeSnapshot? {
        let key = PausedKey(path: Location.normalizedPath(POSIX.path(url)), options: options)
        return state.withLock { $0.paused[key]?.walk.snapshot }
    }

    /// Forgets the paused walk of `url` (its next measurement starts from the beginning).
    public func discardPausedWalk(of url: URL, options: FolderSizeOptions = FolderSizeOptions()) {
        let key = PausedKey(path: Location.normalizedPath(POSIX.path(url)), options: options)
        state.withLock { _ = $0.paused.removeValue(forKey: key) }
    }

    /// Streams live snapshots of the size of `url`; the last one has ``FolderSizeSnapshot/isComplete``.
    /// A cached final result is delivered at once. A paused walk of the same item and options
    /// continues: its progress is the first snapshot (TABS-G12). Ending the consumer before
    /// the last snapshot pauses the walk.
    public func sizes(of url: URL, options: FolderSizeOptions = FolderSizeOptions()) -> AsyncStream<FolderSizeSnapshot> {
        let path = Location.normalizedPath(POSIX.path(url))
        let (stream, continuation) = AsyncStream.makeStream(of: FolderSizeSnapshot.self, bufferingPolicy: .bufferingNewest(1))
        if let cached = cachedSize(of: url) {
            continuation.yield(cached)
            continuation.finish()
            return stream
        }
        let key = PausedKey(path: path, options: options)
        let resumed = state.withLock { $0.paused.removeValue(forKey: key)?.walk }
        if let resumed { continuation.yield(resumed.snapshot) }
        let cancelled = CancellationFlag()
        continuation.onTermination = { _ in cancelled.cancel() }
        let id = UUID()
        state.withLock { state in
            state.activeWalks += 1
            state.running[id] = (path, false)
        }
        scheduler.perform(.sizes, for: url, policy: .doNotMaterialize) { [self] in
            defer { state.withLock { $0.activeWalks -= 1 } }
            let result = walk(path: path, options: options, resuming: resumed, cancelled: cancelled, report: { continuation.yield($0) })
            let invalidated = state.withLock { $0.running.removeValue(forKey: id)?.invalidated ?? false }
            switch result {
            case .completed(let snapshot):
                if !invalidated { state.withLock { $0.cache[path] = snapshot } }
                continuation.yield(snapshot)
            case .paused(let walk):
                if !invalidated { keepPaused(walk, key: key) }
            }
            continuation.finish()
        }
        return stream
    }

    /// Keeps a stopped walk for resuming.
    private func keepPaused(_ walk: Walk, key: PausedKey) {
        state.withLock { state in
            state.pauseCounter += 1
            state.paused[key] = PausedWalk(walk: walk, order: state.pauseCounter)
            while state.paused.count > Self.maximumPausedWalks, let oldest = state.paused.min(by: { $0.value.order < $1.value.order })?.key {
                state.paused[oldest] = nil
            }
        }
    }

    /// The final size of `url` (from the cache when present). Throws `notFound` for a missing
    /// item and `CancellationError` when the task is cancelled.
    public func size(of url: URL, options: FolderSizeOptions = FolderSizeOptions()) async throws -> FolderSizeSnapshot {
        let path = POSIX.path(url)
        guard POSIX.exists(path) else { throw ExplorerError.posix(ENOENT, url: url) }
        var last: FolderSizeSnapshot?
        for await snapshot in sizes(of: url, options: options) { last = snapshot }
        try Task.checkCancellation()
        guard let last, last.isComplete else { throw ExplorerError(.cancelled, url: url) }
        return last
    }

    /// The cached final size of `url`, if any.
    public func cachedSize(of url: URL) -> FolderSizeSnapshot? {
        let path = Location.normalizedPath(POSIX.path(url))
        return state.withLock { $0.cache[path] }
    }

    /// Drops the cached sizes of `url`, of everything inside it and of every ancestor (a change
    /// inside a folder changes the sizes of all folders above it).
    public func invalidate(_ url: URL) {
        let path = Location.normalizedPath(POSIX.path(url))
        func isAffected(_ key: String) -> Bool { Location.path(key, isInside: path) || Location.path(path, isInside: key) }
        state.withLock { state in
            state.cache = state.cache.filter { key, _ in !isAffected(key) }
            state.paused = state.paused.filter { key, _ in !isAffected(key.path) }
            for (id, walk) in state.running where isAffected(walk.path) { state.running[id]?.invalidated = true }
        }
    }

    /// Drops every cached size and every paused walk.
    public func invalidateAll() {
        state.withLock { state in
            state.cache.removeAll()
            state.paused.removeAll()
            for id in state.running.keys { state.running[id]?.invalidated = true }
        }
    }

    // MARK: - Walking

    /// The state of a walk: what was counted and the folders still to read.
    struct Walk {
        var snapshot = FolderSizeSnapshot()
        var seenHardLinks = Set<FileIdentity>()
        var lastReport = ContinuousClock.now
        /// Folders still to read (a stack).
        var pending: [(path: String, insidePackage: Bool)] = []
        /// The device of the measured folder (other volumes are not crossed).
        var rootDevice: Int32?
    }

    /// How a walk ended.
    enum WalkResult {
        /// The walk finished (``FolderSizeSnapshot/isComplete``).
        case completed(FolderSizeSnapshot)
        /// The walk was stopped; the state continues it.
        case paused(Walk)

        var completedSnapshot: FolderSizeSnapshot? {
            if case .completed(let snapshot) = self { return snapshot }
            return nil
        }
    }

    /// What one folder adds to a walk; merged only when the folder was read completely, so a
    /// folder interrupted by a pause is read again without counting anything twice.
    private struct FolderDelta {
        var snapshot = FolderSizeSnapshot()
        var hardLinks = Set<FileIdentity>()
        var children: [(path: String, insidePackage: Bool)] = []
    }

    /// Walks `path` synchronously; returns `nil` when cancelled.
    func walk(path: String, options: FolderSizeOptions, cancelled: CancellationFlag, report: (FolderSizeSnapshot) -> Void) -> FolderSizeSnapshot? {
        walk(path: path, options: options, resuming: nil, cancelled: cancelled, report: report).completedSnapshot
    }

    /// Walks `path` synchronously, continuing `resuming` when given.
    func walk(path: String, options: FolderSizeOptions, resuming: Walk?, cancelled: CancellationFlag,
              report: (FolderSizeSnapshot) -> Void) -> WalkResult {
        BlockingCallGuard.check()
        var walk: Walk
        if let resuming {
            walk = resuming
            walk.lastReport = ContinuousClock.now
        } else {
            walk = Walk()
            guard let root = try? AttributeList.record(atPath: path) else {
                walk.snapshot.isComplete = true
                walk.snapshot.unreadableFolderCount = 1
                return .completed(walk.snapshot)
            }
            switch root.objectType {
            case .directory:
                if root.isDataless {
                    walk.snapshot.isDatalessRoot = true
                    walk.snapshot.isComplete = true
                    return .completed(walk.snapshot)
                }
            case .symbolicLink:
                walk.snapshot.fileCount = 1
                walk.snapshot.isComplete = true
                return .completed(walk.snapshot)
            default:
                walk.snapshot.fileCount = 1
                walk.snapshot.logicalSize = root.totalSize ?? 0
                walk.snapshot.allocatedSize = root.allocatedSize ?? 0
                walk.snapshot.isComplete = true
                return .completed(walk.snapshot)
            }
            walk.rootDevice = root.deviceID
            walk.pending = [(path, false)]
        }
        let request = AttributeList.sizeRequest()
        let clock = ContinuousClock()
        while let folder = walk.pending.popLast() {
            if cancelled.isCancelled {
                walk.pending.append(folder)
                return .paused(walk)
            }
            let descriptor = open(folder.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            guard descriptor >= 0 else {
                if errno == EDEADLK {
                    walk.snapshot.skippedDatalessFolderCount += 1
                } else {
                    walk.snapshot.unreadableFolderCount += 1
                }
                continue
            }
            var delta = FolderDelta()
            let seen = walk.seenHardLinks
            let rootDevice = walk.rootDevice
            let result = DirectoryLister.bulkRead(descriptor: descriptor, bufferSize: 128 * 1024, request: request, cancelled: cancelled,
                                                  counters: nil) { record in
                count(record, in: folder, rootDevice: rootDevice, options: options, seenHardLinks: seen, delta: &delta)
            }
            close(descriptor)
            switch result {
            case .cancelled:
                // The folder is read again in full when the walk continues.
                walk.pending.append(folder)
                return .paused(walk)
            case .failed(let code):
                if code == EDEADLK { walk.snapshot.skippedDatalessFolderCount += 1 } else { walk.snapshot.unreadableFolderCount += 1 }
            case .completed:
                break
            }
            merge(delta, into: &walk)
            let now = clock.now
            if now - walk.lastReport >= reportInterval {
                walk.lastReport = now
                report(walk.snapshot)
            }
        }
        walk.snapshot.isComplete = true
        return .completed(walk.snapshot)
    }

    private func merge(_ delta: FolderDelta, into walk: inout Walk) {
        walk.snapshot.fileCount += delta.snapshot.fileCount
        walk.snapshot.folderCount += delta.snapshot.folderCount
        walk.snapshot.logicalSize += delta.snapshot.logicalSize
        walk.snapshot.allocatedSize += delta.snapshot.allocatedSize
        walk.snapshot.unreadableFolderCount += delta.snapshot.unreadableFolderCount
        walk.snapshot.skippedDatalessFolderCount += delta.snapshot.skippedDatalessFolderCount
        walk.seenHardLinks.formUnion(delta.hardLinks)
        walk.pending.append(contentsOf: delta.children)
    }

    private func count(_ record: AttributeRecord, in folder: (path: String, insidePackage: Bool), rootDevice: Int32?,
                       options: FolderSizeOptions, seenHardLinks: Set<FileIdentity>, delta: inout FolderDelta) {
        if record.error != 0, record.objectType == .none {
            delta.snapshot.unreadableFolderCount += 1
            return
        }
        let childPath = POSIX.child(folder.path, record.name)
        switch record.objectType {
        case .directory:
            if record.isMountPoint && !options.crossesMountPoints { return }
            if let rootDevice, let device = record.deviceID, device != rootDevice, !options.crossesMountPoints { return }
            if record.isDataless {
                if !folder.insidePackage { delta.snapshot.folderCount += 1 }
                delta.snapshot.skippedDatalessFolderCount += 1
                return
            }
            let isPackage = options.countsPackagesAsFiles
                && (record.finderInfo?.hasBundle == true || types.isPackageExtension((record.name as NSString).pathExtension))
            if folder.insidePackage {
                delta.children.append((childPath, true))
            } else if isPackage {
                delta.snapshot.fileCount += 1
                delta.children.append((childPath, true))
            } else {
                delta.snapshot.folderCount += 1
                delta.children.append((childPath, false))
            }
        case .symbolicLink:
            if !folder.insidePackage { delta.snapshot.fileCount += 1 }
        default:
            if let links = record.linkCount, links > 1, let device = record.deviceID, let fileID = record.fileID {
                let identity = FileIdentity(device: device, inode: fileID)
                guard !seenHardLinks.contains(identity), delta.hardLinks.insert(identity).inserted else { return }
            }
            if !folder.insidePackage { delta.snapshot.fileCount += 1 }
            delta.snapshot.logicalSize += record.totalSize ?? 0
            delta.snapshot.allocatedSize += record.allocatedSize ?? 0
        }
    }
}
