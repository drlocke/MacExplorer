import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// What a folder comparison includes.
public struct FolderComparisonOptions: Hashable, Sendable {
    /// Compare hidden items too.
    public var includesHiddenItems: Bool

    /// Options; hidden items are included, because a comparison must not hide a difference.
    public init(includesHiddenItems: Bool = true) {
        self.includesHiddenItems = includesHiddenItems
    }
}

/// A step of a folder comparison (CMP-002, CMP-005).
public enum FolderComparisonEvent: Sendable {
    /// Items found so far while both folders are read.
    case listing(itemCount: Int)
    /// Both folders are read: the tree by size and date. `total` files are compared by content
    /// next.
    case tree(ComparisonTree, total: Int)
    /// Results of the content comparison by pair index, and the files compared so far.
    case verdicts([Int: ComparisonVerdict], completed: Int)
}

/// Compares two folders (CMP-002, CMP-005): reads both trees, pairs their items by relative path,
/// then compares the contents of the files that have the same size.
///
/// The work runs on queues of its own, so a long comparison never delays a folder listing. Cloud-only
/// files are never downloaded: they stay compared by size and date. Symbolic links are compared by
/// their target and never followed. `.DS_Store` files are left out. Contents results are kept by path,
/// size and date, so comparing again after a change reads only the changed files.
public final class FolderComparer: Sendable {
    /// The files compared at the same time.
    static let workerCount = 4
    /// The most contents results kept.
    static let maximumCachedResults = 200_000

    private struct CacheKey: Hashable {
        var left: FileStamp
        var right: FileStamp
    }

    private struct FileStamp: Hashable {
        var path: String
        var size: Int64
        var modified: Date
    }

    private let cache = Mutex<[CacheKey: ComparisonVerdict]>([:])
    private let reportInterval: Duration
    private let types: TypeDescriptions

    /// A comparer; results are reported at most once per `reportInterval`.
    public init(reportInterval: Duration = .milliseconds(100), typeDescriptions: TypeDescriptions = .shared) {
        self.reportInterval = reportInterval
        types = typeDescriptions
    }

    /// Compares two folders. The stream throws when one of them cannot be read; ending the
    /// consumer stops the work.
    public func compare(left: URL, right: URL, options: FolderComparisonOptions = FolderComparisonOptions()) -> AsyncThrowingStream<FolderComparisonEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: FolderComparisonEvent.self)
        let cancelled = CancellationFlag()
        continuation.onTermination = { _ in cancelled.cancel() }
        let leftPath = POSIX.path(left)
        let rightPath = POSIX.path(right)
        DispatchQueue(label: "de.macexplorer.fs.comparison", qos: .userInitiated).async { [self] in
            withIOPolicy(.doNotMaterialize) {
                do {
                    var scan = TreeScan(options: options, types: types, reportInterval: reportInterval, cancelled: cancelled) {
                        continuation.yield(.listing(itemCount: $0))
                    }
                    let pairs = try scan.run(left: leftPath, right: rightPath)
                    guard !cancelled.isCancelled else { return continuation.finish() }
                    compareContents(of: pairs, left: leftPath, right: rightPath, cancelled: cancelled, continuation: continuation)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
        return stream
    }

    // MARK: Contents

    private struct Progress {
        var next = 0
        var completed: Int
        var pending: [Int: ComparisonVerdict] = [:]
        var lastReport = ContinuousClock.now
    }

    private func compareContents(of listed: [ComparisonPair], left: String, right: String, cancelled: CancellationFlag,
                                 continuation: AsyncThrowingStream<FolderComparisonEvent, any Error>.Continuation) {
        var pairs = listed
        var open: [Int] = []
        var count = 0
        cache.withLock { cache in
            for index in pairs.indices where pairs[index].needsContentComparison {
                count += 1
                if let key = Self.key(of: pairs[index], left: left, right: right), let known = cache[key] {
                    pairs[index].verdict = known
                } else {
                    open.append(index)
                }
            }
        }
        let total = count
        continuation.yield(.tree(ComparisonTree(pairs: pairs), total: total))
        let work = open
        let all = pairs
        let progress = Mutex(Progress(completed: total - work.count))
        let interval = reportInterval
        DispatchQueue.concurrentPerform(iterations: min(Self.workerCount, work.count)) { _ in
            withIOPolicy(.doNotMaterialize) {
                let buffers = ComparisonBuffers()
                while !cancelled.isCancelled {
                    let index = progress.withLock { state -> Int? in
                        guard state.next < work.count else { return nil }
                        state.next += 1
                        return work[state.next - 1]
                    }
                    guard let index else { return }
                    let pair = all[index]
                    guard let verdict = FileContents.compare(POSIX.child(left, pair.path(.left)), POSIX.child(right, pair.path(.right)),
                                                             buffers: buffers, cancelled: cancelled) else { return }
                    if verdict != .unreadable, let key = Self.key(of: pair, left: left, right: right) {
                        cache.withLock { cache in
                            if cache.count >= Self.maximumCachedResults { cache.removeAll() }
                            cache[key] = verdict
                        }
                    }
                    progress.withLock { state in
                        state.completed += 1
                        state.pending[index] = verdict
                        let now = ContinuousClock.now
                        guard now - state.lastReport >= interval || state.completed == total else { return }
                        // Reported inside the lock, so the counts arrive in order.
                        continuation.yield(.verdicts(state.pending, completed: state.completed))
                        state.pending = [:]
                        state.lastReport = now
                    }
                }
            }
        }
        continuation.finish()
    }

    private static func key(of pair: ComparisonPair, left: String, right: String) -> CacheKey? {
        guard let l = pair.left, let r = pair.right else { return nil }
        return CacheKey(left: FileStamp(path: POSIX.child(left, pair.path(.left)), size: l.size, modified: l.modified),
                        right: FileStamp(path: POSIX.child(right, pair.path(.right)), size: r.size, modified: r.modified))
    }
}

// MARK: - Reading both trees

/// Reads two folders at the same time and builds the pairs depth first.
private struct TreeScan {
    let options: FolderComparisonOptions
    let types: TypeDescriptions
    let reportInterval: Duration
    let cancelled: CancellationFlag
    let report: (Int) -> Void
    var pairs: [ComparisonPair] = []
    var itemCount = 0
    var lastReport = ContinuousClock.now

    init(options: FolderComparisonOptions, types: TypeDescriptions, reportInterval: Duration, cancelled: CancellationFlag, report: @escaping (Int) -> Void) {
        self.options = options
        self.types = types
        self.reportInterval = reportInterval
        self.cancelled = cancelled
        self.report = report
    }

    mutating func run(left: String, right: String) throws(ExplorerError) -> [ComparisonPair] {
        let l = try entries(of: left)
        let r = try entries(of: right)
        append(l, r, left: left, right: right, leftPath: "", rightPath: "", parent: nil, depth: 0)
        return pairs
    }

    /// Appends the pairs of one folder with everything below them.
    private mutating func append(_ left: [ComparisonEntry], _ right: [ComparisonEntry], left leftRoot: String, right rightRoot: String,
                                 leftPath: String, rightPath: String, parent: Int?, depth: Int) {
        for (l, r) in ComparisonTree.align(left: left, right: right) {
            if cancelled.isCancelled { return }
            let leftChild = l.map { leftPath.isEmpty ? $0.name : leftPath + "/" + $0.name }
            let rightChild = r.map { rightPath.isEmpty ? $0.name : rightPath + "/" + $0.name }
            var pair = ComparisonPair(relativePath: leftChild ?? rightChild ?? "", left: l, right: r, parent: parent, depth: depth)
            if let leftChild, let rightChild, leftChild != rightChild { pair.rightRelativePath = rightChild }
            if case .link(let target)? = l?.kind, case .link(let other)? = r?.kind { pair.verdict = target == other ? .equal : .different }
            let index = pairs.count
            pairs.append(pair)
            itemCount += (l == nil ? 0 : 1) + (r == nil ? 0 : 1)
            reportProgress()
            if pair.isContainer {
                var children: ([ComparisonEntry], [ComparisonEntry]) = ([], [])
                do throws(ExplorerError) {
                    if l != nil, let leftChild { children.0 = try entries(of: POSIX.child(leftRoot, leftChild)) }
                    if r != nil, let rightChild { children.1 = try entries(of: POSIX.child(rightRoot, rightChild)) }
                    append(children.0, children.1, left: leftRoot, right: rightRoot, leftPath: leftChild ?? "", rightPath: rightChild ?? "",
                           parent: index, depth: depth + 1)
                } catch {
                    // Nothing is known about the contents, so neither side's children are listed.
                    pairs[index].verdict = .unreadable
                }
            }
            pairs[index].subtreeEnd = pairs.count
        }
    }

    private mutating func reportProgress() {
        let now = ContinuousClock.now
        guard now - lastReport >= reportInterval else { return }
        lastReport = now
        report(itemCount)
    }

    /// The items of one folder.
    private func entries(of path: String) throws(ExplorerError) -> [ComparisonEntry] {
        var result: [ComparisonEntry] = []
        for (name, _) in try POSIX.directoryEntries(path) where name != ".DS_Store" {
            // An item that was removed since the folder was read is simply gone.
            guard let info = try? POSIX.lstat(POSIX.child(path, name)) else { continue }
            if !options.includesHiddenItems, name.hasPrefix(".") || info.st_flags & FileFlags.userHidden != 0 { continue }
            let kind: ComparisonEntry.Kind = switch info.st_mode & S_IFMT {
            case S_IFDIR: types.isPackageExtension((name as NSString).pathExtension) ? .package : .folder
            case S_IFREG: .file
            case S_IFLNK: .link(target: (try? POSIX.readLink(POSIX.child(path, name))) ?? "")
            default: .special
            }
            result.append(ComparisonEntry(name: name, kind: kind, size: kind == .file ? Int64(info.st_size) : 0,
                                          modified: POSIX.date(info.st_mtimespec) ?? .distantPast,
                                          isCloudOnly: info.st_flags & FileFlags.systemDataless != 0))
        }
        return result
    }
}
