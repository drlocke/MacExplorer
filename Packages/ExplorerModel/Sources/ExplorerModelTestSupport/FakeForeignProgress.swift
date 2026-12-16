import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import Foundation

/// A scriptable ``ForeignProgressObserving`` (MAC-G050): records the visible folders and own
/// publications the model sets and the actions it takes; tests publish snapshots like another
/// app would.
public final class FakeForeignProgress: ForeignProgressObserving {
    public let updates: AsyncStream<ForeignProgressMonitor.Snapshot>
    private let continuation: AsyncStream<ForeignProgressMonitor.Snapshot>.Continuation
    /// Every list of visible folders set, in order.
    public private(set) var folderHistory: [[URL]] = []
    /// The URLs registered as MacExplorer's own publications now.
    public private(set) var ownPublications: Set<String> = []
    /// The progresses cancelled, paused and resumed, in order ("cancel <id>" …).
    public private(set) var actions: [String] = []

    /// No progress.
    public init() {
        (updates, continuation) = AsyncStream.makeStream(of: ForeignProgressMonitor.Snapshot.self)
    }

    public var subscribedFolders: [URL] { folderHistory.last ?? [] }

    public func setVisibleFolders(_ folders: [URL]) {
        folderHistory.append(Array(folders.prefix(ForeignProgressMonitor.maximumSubscriptions)))
    }

    public func registerOwnPublication(_ url: URL) { ownPublications.insert(Location.canonicalPath(url.supportPath)) }

    public func unregisterOwnPublication(_ url: URL) { ownPublications.remove(Location.canonicalPath(url.supportPath)) }

    public func cancel(_ id: UUID) { actions.append("cancel \(id)") }

    public func pause(_ id: UUID) { actions.append("pause \(id)") }

    public func resume(_ id: UUID) { actions.append("resume \(id)") }

    /// Another app publishes (or updates) progress for a file; own publications are ignored like
    /// the real monitor does.
    public func publish(_ snapshot: ForeignProgressMonitor.Snapshot) {
        guard !ownPublications.contains(Location.canonicalPath(snapshot.fileURL.supportPath)) else { return }
        continuation.yield(snapshot)
    }
}
