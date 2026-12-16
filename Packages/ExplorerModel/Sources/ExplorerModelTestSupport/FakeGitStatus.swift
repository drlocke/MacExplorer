import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// A scriptable ``GitStatusProviding`` (DEV-125): repositories by root, their porcelain entries
/// and last commits; it counts status reads and records which URLs last commits were asked for.
public nonisolated final class FakeGitStatus: GitStatusProviding, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var repositories: [String: GitRepository] = [:]
    private var entries: [String: [GitStatusEntry]] = [:]
    private var failures: [String: GitUnavailableReason] = [:]
    private var commits: [String: GitCommitInfo] = [:]
    private var commitRequests: [[URL]] = []
    private var statusReadCount = 0
    private var invalidated: [String] = []
    private var subscribers: [UUID: AsyncStream<URL>.Continuation] = [:]

    /// No repositories.
    public init() {}

    /// Declares a repository at `root` with porcelain entries (paths relative to the root).
    public func setRepository(at root: String, entries: [GitStatusEntry]) {
        let path = Location.normalizedPath(root)
        lock.withLock {
            repositories[path] = GitRepository(root: URL(filePath: path, directoryHint: .isDirectory),
                                               gitDirectory: URL(filePath: path + "/.git", directoryHint: .isDirectory), isListed: true)
            self.entries[path] = entries
        }
    }

    /// Replaces a repository's entries (the next status read sees them).
    public func setEntries(_ newEntries: [GitStatusEntry], at root: String) {
        lock.withLock { entries[Location.normalizedPath(root)] = newEntries }
    }

    /// Makes status reads of a repository fail.
    public func setFailure(_ reason: GitUnavailableReason?, at root: String) {
        lock.withLock { failures[Location.normalizedPath(root)] = reason }
    }

    /// The last commit touching a path.
    public func setLastCommit(_ commit: GitCommitInfo, for path: String) {
        lock.withLock { commits[Location.normalizedPath(path)] = commit }
    }

    /// The URL lists last commits were asked for, in order.
    public var lastCommitRequests: [[URL]] { lock.withLock { commitRequests } }
    /// The number of status reads.
    public var statusReads: Int { lock.withLock { statusReadCount } }
    /// The roots invalidated by working-tree changes.
    public var invalidatedRoots: [String] { lock.withLock { invalidated } }

    /// Reports a change of a repository (HEAD, refs or index) to every subscriber.
    public func sendChange(of root: String) {
        let targets = lock.withLock { Array(subscribers.values) }
        for continuation in targets { continuation.yield(URL(filePath: Location.normalizedPath(root), directoryHint: .isDirectory)) }
    }

    public func repository(for folder: URL, settings: GitIntegrationSettings) async -> GitRepository? {
        guard settings.showsStatus else { return nil }
        let path = folder.supportPath
        return lock.withLock {
            repositories.filter { Location.path(path, isInside: $0.key) }.max { $0.key.count < $1.key.count }?.value
        }
    }

    public func status(of repository: GitRepository) async -> Result<GitRepositoryStatus, GitUnavailableReason> {
        let root = repository.root.supportPath
        return lock.withLock {
            statusReadCount += 1
            if let failure = failures[root] { return .failure(failure) }
            return .success(GitRepositoryStatus(root: repository.root, branch: GitBranchInfo(head: "main"), entries: entries[root] ?? []))
        }
    }

    public func lastCommits(for urls: [URL], in repository: GitRepository) async -> [URL: GitCommitInfo] {
        lock.withLock {
            commitRequests.append(urls)
            var result: [URL: GitCommitInfo] = [:]
            for url in urls { if let commit = commits[url.supportPath] { result[url] = commit } }
            return result
        }
    }

    public func invalidate(repositoryAt root: URL) async {
        lock.withLock { invalidated.append(root.supportPath) }
        sendChange(of: root.supportPath)
    }

    public func changes() async -> AsyncStream<URL> {
        let (stream, continuation) = AsyncStream.makeStream(of: URL.self, bufferingPolicy: .bufferingNewest(64))
        let id = UUID()
        lock.withLock { subscribers[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            self.lock.withLock { self.subscribers[id] = nil }
        }
        return stream
    }
}

/// Scriptable ``OperationTemporaryNames`` (OPS-G011): the temps a test declares as belonging to a
/// running operation.
public nonisolated final class FakeTemporaryNames: OperationTemporaryNames, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var names: [String: Set<String>] = [:]

    /// No temps.
    public init() {}

    /// A running operation uses `name` inside `folder`.
    public func register(_ name: String, inFolder folder: String) {
        lock.withLock { _ = names[Location.normalizedPath(folder), default: []].insert(name) }
    }

    /// The operation ended.
    public func unregister(_ name: String, inFolder folder: String) {
        lock.withLock { _ = names[Location.normalizedPath(folder)]?.remove(name) }
    }

    public func isActive(_ name: String, inFolder folderPath: String) -> Bool {
        lock.withLock { names[Location.normalizedPath(folderPath)]?.contains(name) ?? false }
    }

    public var activeNames: [String: Set<String>] { lock.withLock { names } }
}
