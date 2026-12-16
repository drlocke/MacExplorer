import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import Foundation

/// A ``FolderSizeMeasuring`` over a ``FakeFileSystem`` (VIEW-029): a walk sums the sizes of the
/// files below the measured path, reports a partial snapshot first and the complete one after;
/// a dataless root reports ``FolderSizeSnapshot/isDatalessRoot`` without counting anything.
/// Tests can hold the walks of a path, count walks and see cancellations.
public nonisolated final class FakeFolderSizes: FolderSizeMeasuring, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private let fileSystem: FakeFileSystem
    private var gates: [String: ListingGate] = [:]
    private var started: [String] = []
    private var cancelled: [String] = []
    private var finished: [String] = []
    private var invalidated: [String] = []
    private var active = 0

    /// Sizes over a fake file system.
    public init(fileSystem: FakeFileSystem) {
        self.fileSystem = fileSystem
    }

    /// Holds every walk of `path` after its first partial snapshot until the gate opens.
    @discardableResult
    public func hold(_ path: String) -> ListingGate {
        let gate = ListingGate()
        lock.withLock { gates[Location.normalizedPath(path)] = gate }
        return gate
    }

    /// Releases a held path.
    public func release(_ path: String) {
        let gate = lock.withLock { gates.removeValue(forKey: Location.normalizedPath(path)) }
        gate?.open()
    }

    /// The paths of the walks started, in order.
    public var startedWalks: [String] { lock.withLock { started } }
    /// The paths of the walks that were cancelled before they completed.
    public var cancelledWalks: [String] { lock.withLock { cancelled } }
    /// The paths of the walks that completed.
    public var finishedWalks: [String] { lock.withLock { finished } }
    /// The paths whose cached sizes were invalidated.
    public var invalidatedPaths: [String] { lock.withLock { invalidated } }
    /// The walks running now.
    public var activeWalkCount: Int { lock.withLock { active } }

    public func measure(_ url: URL) -> AsyncStream<FolderSizeSnapshot> {
        let path = url.supportPath
        let (stream, continuation) = AsyncStream.makeStream(of: FolderSizeSnapshot.self, bufferingPolicy: .bufferingNewest(1))
        let flag = CancelFlag()
        // The walk ends when its consumer stops (a paused or replaced walk) or when it finished.
        continuation.onTermination = { [self] termination in
            lock.withLock {
                active -= 1
                if case .cancelled = termination {
                    flag.cancel()
                    cancelled.append(path)
                }
            }
        }
        let gate = lock.withLock { () -> ListingGate? in
            started.append(path)
            active += 1
            return gates[path]
        }
        let total = snapshot(of: path)
        Task.detached { [self] in
            if total.isDatalessRoot {
                lock.withLock { finished.append(path) }
                continuation.yield(total)
                continuation.finish()
                return
            }
            var partial = total
            partial.isComplete = false
            partial.logicalSize = total.logicalSize / 2
            partial.fileCount = total.fileCount / 2
            continuation.yield(partial)
            if let gate { await gate.wait() }
            guard !flag.isCancelled else { return }
            lock.withLock { finished.append(path) }
            continuation.yield(total)
            continuation.finish()
        }
        return stream
    }

    public func invalidate(_ url: URL) {
        lock.withLock { invalidated.append(url.supportPath) }
    }

    /// The complete size of a path in the fake file system now.
    public func snapshot(of path: String) -> FolderSizeSnapshot {
        let root = Location.normalizedPath(path)
        var result = FolderSizeSnapshot(isComplete: true)
        if fileSystem.storedItem(root)?.flags.contains(.dataless) == true {
            result.isDatalessRoot = true
            return result
        }
        var pending = [root]
        while let folder = pending.popLast() {
            for child in fileSystem.children(of: folder) {
                if child.isFolderLike, child.kind != .package {
                    result.folderCount += 1
                    pending.append(child.url.supportPath)
                } else if child.kind == .package {
                    result.fileCount += 1
                    pending.append(child.url.supportPath)
                } else {
                    result.fileCount += 1
                    result.logicalSize += child.size ?? 0
                    result.allocatedSize += child.allocatedSize ?? child.size ?? 0
                }
            }
        }
        return result
    }

    private final class CancelFlag: @unchecked Sendable {
        // @unchecked: every access goes through `lock`.
        private let lock = NSLock()
        private var value = false
        var isCancelled: Bool { lock.withLock { value } }
        func cancel() { lock.withLock { value = true } }
    }
}
