import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// The progress of a running disk space analysis.
public struct StorageProgress: Sendable, Hashable {
    /// Files counted so far.
    public var fileCount: Int
    /// The space they take on the disk.
    public var allocatedSize: Int64
    /// The folder being read.
    public var currentPath: String

    public init(fileCount: Int = 0, allocatedSize: Int64 = 0, currentPath: String = "") {
        self.fileCount = fileCount
        self.allocatedSize = allocatedSize
        self.currentPath = currentPath
    }
}

/// A started disk space analysis.
public struct StorageAnalysisRun: Sendable {
    /// The tree the analysis fills (readable at any time).
    public let tree: StorageTree
    /// The progress, at most ``StorageAnalyzer/reportInterval`` apart; it finishes with the
    /// analysis. Ending the iteration cancels the analysis.
    public let progress: AsyncStream<StorageProgress>
}

/// Measures what takes up space in a folder or on a drive (DEV-206). It runs only when it is
/// called, never on its own.
///
/// Folders are read with `getattrlistbulk` by a few workers on the analysis lane of the
/// ``IOScheduler`` with the dataless policy off, so nothing is ever downloaded. Sizes are
/// allocated sizes; a hard-linked file counts once; symbolic links are not followed; volumes
/// mounted inside the folder are left out and listed; unreadable folders are listed. On the
/// startup volume the folders of the Data volume are reached through their firm links, and its
/// own mount point is skipped like every other one, so nothing is counted twice.
public final class StorageAnalyzer: Sendable {
    public let scheduler: IOScheduler
    /// The shortest time between two progress values.
    public let reportInterval: Duration
    let workerCount: Int
    let types: TypeDescriptions

    /// Kernel paths in the root folder that lead back to the whole file system.
    static let rootExclusions: Set<String> = [".nofollow", ".resolve", ".vol", "dev"]
    private static let volumeRoot = "/System/Volumes/Data"

    public init(scheduler: IOScheduler = .shared, reportInterval: Duration = .milliseconds(200), workerCount: Int = 4,
                typeDescriptions: TypeDescriptions = .shared) {
        self.scheduler = scheduler
        self.reportInterval = reportInterval
        self.workerCount = max(1, workerCount)
        types = typeDescriptions
    }

    /// Starts the analysis of a folder or drive.
    public func analyze(_ url: URL) -> StorageAnalysisRun {
        let path = Location.normalizedPath(POSIX.path(url))
        let tree = StorageTree(rootPath: path)
        let (stream, continuation) = AsyncStream.makeStream(of: StorageProgress.self, bufferingPolicy: .bufferingNewest(1))
        let cancelled = CancellationFlag()
        let work = WorkQueue([Work(path: path, node: 0)], cancelled: cancelled)
        continuation.onTermination = { _ in
            cancelled.cancel()
            work.wakeAll()
        }
        let reporter = Reporter(interval: reportInterval) { continuation.yield($0) }
        let remaining = Mutex(workerCount)
        for _ in 0..<workerCount {
            scheduler.perform(.analysis, for: url, policy: .doNotMaterialize) { [self] in
                run(work, tree: tree, cancelled: cancelled) { reporter.report($0, tree: tree) }
                let isLast = remaining.withLock { count in
                    count -= 1
                    return count == 0
                }
                if isLast { continuation.finish() }
            }
        }
        return StorageAnalysisRun(tree: tree, progress: stream)
    }

    /// Reads one folder of a finished analysis again after a change: vanished items disappear, new
    /// ones are measured, other subfolders keep their sizes. A path inside a package measures the
    /// package again. Does nothing for paths outside the analysis.
    public func refresh(_ folder: URL, in tree: StorageTree) async {
        let path = Location.normalizedPath(POSIX.path(folder))
        try? await scheduler.run(.analysis, for: folder) { [self] in
            BlockingCallGuard.check()
            refreshSynchronously(path, in: tree)
        }
    }

    // MARK: - Walking

    struct Work: Sendable {
        var path: String
        var node: Int32
    }

    /// The folders still to read, shared by the workers of one analysis.
    final class WorkQueue: Sendable {
        private struct State {
            var pending: [Work]
            var busy = 0
        }

        private let condition = NSCondition()
        private let state: Mutex<State>
        private let cancelled: CancellationFlag

        init(_ work: [Work], cancelled: CancellationFlag) {
            state = Mutex(State(pending: work))
            self.cancelled = cancelled
        }

        /// The next folder; waits while other workers may still find some, `nil` at the end.
        func next() -> Work? {
            condition.lock()
            defer { condition.unlock() }
            while !cancelled.isCancelled {
                let (work, isDone) = state.withLock { state -> (Work?, Bool) in
                    if let work = state.pending.popLast() {
                        state.busy += 1
                        return (work, false)
                    }
                    return (nil, state.busy == 0)
                }
                if let work { return work }
                if isDone { return nil }
                condition.wait()
            }
            return nil
        }

        /// A worker finished a folder and found `work`.
        func finish(adding work: [Work]) {
            condition.lock()
            state.withLock { state in
                state.pending.append(contentsOf: work)
                state.busy -= 1
            }
            condition.broadcast()
            condition.unlock()
        }

        func wakeAll() {
            condition.lock()
            condition.broadcast()
            condition.unlock()
        }
    }

    /// Limits the progress values of all workers together.
    private final class Reporter: Sendable {
        private let last = Mutex(ContinuousClock.now)
        private let interval: Duration
        private let yield: @Sendable (StorageProgress) -> Void

        init(interval: Duration, yield: @escaping @Sendable (StorageProgress) -> Void) {
            self.interval = interval
            self.yield = yield
        }

        func report(_ path: String, tree: StorageTree) {
            let now = ContinuousClock.now
            let isDue = last.withLock { last in
                guard now - last >= interval else { return false }
                last = now
                return true
            }
            guard isDue else { return }
            let totals = tree.state.withLock { $0.nodes[0].totals }
            yield(StorageProgress(fileCount: Int(totals.files), allocatedSize: totals.allocated, currentPath: path))
        }
    }

    private func run(_ queue: WorkQueue, tree: StorageTree, cancelled: CancellationFlag, report: (String) -> Void) {
        BlockingCallGuard.check()
        while let work = queue.next() {
            report(work.path)
            queue.finish(adding: read(work, tree: tree, cancelled: cancelled))
        }
    }

    /// Reads one folder into the tree and returns its subfolders.
    private func read(_ work: Work, tree: StorageTree, cancelled: CancellationFlag) -> [Work] {
        switch contents(of: work.path, cancelled: cancelled) {
        case .success(let contents):
            return tree.state.withLock { $0.merge(contents, into: work.node) }
                .map { Work(path: POSIX.child(work.path, $0.name), node: $0.node) }
        case .failure(let failure):
            tree.state.withLock { $0.record(failure, path: work.path, node: work.node) }
            return []
        }
    }

    private func refreshSynchronously(_ path: String, in tree: StorageTree) {
        // The deepest folder or package on the path that the tree knows.
        guard path == tree.rootPath || Location.path(path, isInside: tree.rootPath) else { return }
        var target = path
        var found: (index: Int32, kind: StorageEntryKind)?
        while found == nil {
            found = tree.state.withLock { state in
                guard let index = state.node(at: target, root: tree.rootPath) else { return nil }
                let kind = state.nodes[Int(index)].kind
                return kind == .file ? nil : (index, kind)
            }
            if found == nil {
                guard target != tree.rootPath else { return }
                target = POSIX.parent(target)
            }
        }
        guard let found else { return }
        let cancelled = CancellationFlag()
        var pending: [Work]
        if found.kind == .package {
            tree.state.withLock { $0.reset(found.index) }
            pending = [Work(path: target, node: found.index)]
        } else {
            guard case .success(let contents) = contents(of: target, cancelled: cancelled) else { return }
            pending = tree.state.withLock { $0.update(found.index, path: target, with: contents) }
                .map { Work(path: POSIX.child(target, $0.name), node: $0.node) }
        }
        while let work = pending.popLast() { pending += read(work, tree: tree, cancelled: cancelled) }
    }

    // MARK: - Reading one folder

    enum ReadFailure: Error {
        case cancelled
        case dataless
        case unreadable
    }

    func contents(of path: String, cancelled: CancellationFlag) -> Result<StorageTree.FolderContents, ReadFailure> {
        let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return .failure(errno == EDEADLK ? .dataless : .unreadable) }
        defer { close(descriptor) }
        var contents = StorageTree.FolderContents()
        func readAll(_ request: attrlist, options: UInt64) -> DirectoryLister.BulkResult {
            DirectoryLister.bulkRead(descriptor: descriptor, bufferSize: 128 * 1024, request: request, options: options,
                                     cancelled: cancelled, counters: nil) { add($0, in: path, to: &contents) }
        }
        var result = readAll(AttributeList.storageRequest(), options: UInt64(FSOPT_ATTR_CMN_EXTENDED))
        if case .failed(let code) = result, code == EINVAL || code == ENOTSUP {
            // The file system does not know clones.
            contents = StorageTree.FolderContents()
            lseek(descriptor, 0, SEEK_SET)
            result = readAll(AttributeList.sizeRequest(), options: 0)
        }
        switch result {
        case .completed: return .success(contents)
        case .cancelled: return .failure(.cancelled)
        case .failed(let code): return .failure(code == EDEADLK ? .dataless : .unreadable)
        }
    }

    private func add(_ record: AttributeRecord, in path: String, to contents: inout StorageTree.FolderContents) {
        guard record.error == 0 || record.objectType != .none else { return }
        switch record.objectType {
        case .directory:
            if path == "/", Self.rootExclusions.contains(record.name) { return }
            if record.isMountPoint {
                let childPath = POSIX.child(path, record.name)
                if childPath != Self.volumeRoot { contents.skippedVolumes.append(childPath) }
                return
            }
            if record.isDataless {
                contents.totals.cloudFolders += 1
                return
            }
            contents.folders.append((record.name, isPackage(record)))
        case .symbolicLink:
            contents.totals.files += 1
        default:
            let allocated = max(0, record.allocatedSize ?? 0)
            var totals = StorageTree.Totals(allocated: allocated, files: 1)
            if record.isDataless { totals.cloudOnly = max(0, record.totalSize ?? 0) }
            if record.mayShareBlocks, let privateSize = record.privateSize { totals.shared = max(0, allocated - privateSize) }
            if let links = record.linkCount, links > 1, let device = record.deviceID, let fileID = record.fileID {
                contents.hardLinks.append((FileIdentity(device: device, inode: fileID), record.name, totals))
                return
            }
            contents.totals += totals
            if allocated > 0 { contents.files.append((record.name, totals)) }
        }
    }

    private func isPackage(_ record: AttributeRecord) -> Bool {
        record.finderInfo?.hasBundle == true || types.isPackageExtension((record.name as NSString).pathExtension)
    }
}

extension StorageTree.State {
    mutating func record(_ failure: StorageAnalyzer.ReadFailure, path: String, node: Int32) {
        switch failure {
        case .cancelled: return
        case .dataless: add(StorageTree.Totals(cloudFolders: 1), to: node)
        case .unreadable: unreadable.insert(path)
        }
        revision += 1
    }
}
