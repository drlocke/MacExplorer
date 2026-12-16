import ExplorerCore
import Foundation

/// The details-pane Git section of a repository (DEV-124).
public struct GitRepositoryInfo: Sendable, Hashable {
    public var status: GitRepositoryStatus
    public var lastCommit: GitCommitInfo?

    public init(status: GitRepositoryStatus, lastCommit: GitCommitInfo?) {
        self.status = status
        self.lastCommit = lastCommit
    }

    public var branch: GitBranchInfo { status.branch }
}

/// Git integration (DEV-123…DEV-127): repository detection, status per file and folder, branch
/// and last-commit data.
///
/// Safety and performance rules (DEV-127):
/// - git is located without triggering the Command Line Tools dialog (``GitToolLocator``);
/// - every call runs with `GIT_OPTIONAL_LOCKS=0` (never takes `index.lock`),
///   `GIT_TERMINAL_PROMPT=0`, `-c core.fsmonitor=false -c core.hooksPath=/dev/null`
///   (no hooks, no fsmonitor commands) and `--untracked-files=normal`;
/// - `safe.directory` is respected (a refused repository shows no status);
/// - status calls time out after 2 s and never block the UI;
/// - results are cached per repository, keyed by the contents of `HEAD`, the current ref and
///   the index's modification date; FSEvents on `.git/HEAD`, `.git/index`, `.git/refs`
///   (500 ms debounce) and the folder watchers (``invalidate(repositoryAt:)``) refresh them;
/// - last-commit data is computed only for the rows the caller asks for (visible rows), with
///   at most 4 concurrent git processes, cached by (HEAD, path);
/// - the repository files read in-process (`HEAD`, the current ref, `commondir`, the index's
///   modification date) are read on a private serial work queue with the dataless-file policy
///   "do not materialize" (DEV-067), never on the cooperative pool; git itself is a child
///   process that cannot inherit the thread policy, so repositories in cloud folders are
///   skipped unless the user lists them (``GitRepositoryLocator``);
/// - ``releaseVolume(_:)`` terminates the processes of a volume that is about to unmount.
public actor GitStatusService {
    /// The per-call timeout of a status call.
    public static let statusTimeout: Duration = .seconds(2)
    /// The maximum number of concurrent `git log` processes for last-commit columns.
    public static let maximumLogWorkers = 4

    /// The environment of every git process.
    public static let environment: [String: String] = ["GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0"]
    /// The configuration overrides placed before every git subcommand.
    public static let safetyArguments = ["-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null"]

    private let processRunner: any ProcessRunning
    private let toolLocator: GitToolLocator
    private let repositoryLocator: GitRepositoryLocator
    private let statusTimeout: Duration
    private let watchesMetadata: Bool

    private var gitExecutable: URL??
    private var statusCache: [String: (key: String, status: GitRepositoryStatus)] = [:]
    private var inFlight: [String: Task<Result<GitRepositoryStatus, GitUnavailableReason>, Never>] = [:]
    private var headCommitCache: [String: (key: String, commit: GitCommitInfo?)] = [:]
    private var pathCommitCache: [String: GitCommitInfo?] = [:]
    private var watchers: [String: GitMetadataWatcher] = [:]
    private var subscribers: [UUID: AsyncStream<URL>.Continuation] = [:]
    /// Reads the repository files behind the cache keys (DEV-067: dataless files stay dataless).
    private let workQueue = DeviceWorkQueue(label: "de.macexplorer.system.git")

    /// - Parameters:
    ///   - processRunner: runs git (tests inject a recording fake or the real runner).
    ///   - toolLocator: finds git (tests inject "no git").
    ///   - repositoryLocator: finds repository roots.
    ///   - statusTimeout: the per-call timeout (2 s).
    ///   - watchesMetadata: whether FSEvents watchers are started for repositories in use.
    public init(
        processRunner: any ProcessRunning = ProcessRunner(),
        toolLocator: GitToolLocator? = nil,
        repositoryLocator: GitRepositoryLocator = GitRepositoryLocator(),
        statusTimeout: Duration = GitStatusService.statusTimeout,
        watchesMetadata: Bool = true
    ) {
        self.processRunner = processRunner
        self.toolLocator = toolLocator ?? GitToolLocator(processRunner: processRunner)
        self.repositoryLocator = repositoryLocator
        self.statusTimeout = statusTimeout
        self.watchesMetadata = watchesMetadata
    }

    // MARK: - Availability and repositories

    /// The git executable, located once; `nil` without a usable git.
    public func executable() async -> URL? {
        if let gitExecutable { return gitExecutable }
        let located = await toolLocator.locate()
        gitExecutable = .some(located)
        return located
    }

    /// `nil` when git is usable, otherwise the Settings hint of DEV-127.
    public func unavailableReason() async -> GitUnavailableReason? {
        await executable() == nil ? .gitNotInstalled : nil
    }

    /// The repository whose Git data is shown for `folder` under `settings` (DEV-123).
    public nonisolated func repository(for folder: URL, settings: GitIntegrationSettings) -> GitRepository? {
        repositoryLocator.repository(for: folder, settings: settings)
    }

    // MARK: - Status

    /// The status of a repository (cached; one git process per repository at a time).
    public func status(of repository: GitRepository) async -> Result<GitRepositoryStatus, GitUnavailableReason> {
        let rootKey = IntegrationSupport.canonicalPath(repository.root)
        let cacheKey = await workQueue.perform { Self.cacheKey(of: repository) }
        if let cached = statusCache[rootKey], cached.key == cacheKey { return .success(cached.status) }
        if let running = inFlight[rootKey] { return await running.value }
        guard let git = await executable() else { return .failure(.gitNotInstalled) }
        if watchesMetadata { startWatching(repository) }
        let runner = processRunner, timeout = statusTimeout
        let task = Task { await Self.runStatus(git: git, repository: repository, runner: runner, timeout: timeout) }
        inFlight[rootKey] = task
        let result = await task.value
        inFlight[rootKey] = nil
        if case .success(let status) = result { statusCache[rootKey] = (cacheKey, status) }
        return result
    }

    /// The status column value of an item (D-29), `nil` when clean, ignored or unavailable.
    public func fileStatus(of url: URL, isDirectory: Bool, in repository: GitRepository) async -> GitFileStatus? {
        guard case .success(let status) = await status(of: repository) else { return nil }
        return status.status(of: url, isDirectory: isDirectory)
    }

    /// The details-pane section (DEV-124): branch, upstream, changes and the last commit.
    public func repositoryInfo(of repository: GitRepository) async -> Result<GitRepositoryInfo, GitUnavailableReason> {
        switch await status(of: repository) {
        case .failure(let reason): return .failure(reason)
        case .success(let status): return .success(GitRepositoryInfo(status: status, lastCommit: await lastCommit(of: repository)))
        }
    }

    /// The repository's last commit (`git log -1`), cached by HEAD.
    public func lastCommit(of repository: GitRepository) async -> GitCommitInfo? {
        let rootKey = IntegrationSupport.canonicalPath(repository.root)
        let headKey = await workQueue.perform { Self.headKey(of: repository) }
        if let cached = headCommitCache[rootKey], cached.key == headKey { return cached.commit }
        guard let git = await executable() else { return nil }
        let request = Self.request(git: git, root: repository.root,
                                   arguments: ["log", "-1", "--format=%H%x00%an%x00%aI%x00%s"], timeout: statusTimeout)
        let commit: GitCommitInfo?
        if let result = try? await processRunner.run(request), result.succeeded {
            commit = GitPorcelainParser.parseCommit(result.standardOutputText, includesHash: true)
        } else {
            commit = nil
        }
        headCommitCache[rootKey] = (headKey, commit)
        return commit
    }

    /// Last-commit columns for the visible rows only (DEV-125): `git log -1 --format=%s%x00%an%x00%aI -- <path>`
    /// in at most 4 concurrent processes, cached by (HEAD, path).
    public func lastCommits(for urls: [URL], in repository: GitRepository) async -> [URL: GitCommitInfo] {
        guard let git = await executable() else { return [:] }
        let rootKey = IntegrationSupport.canonicalPath(repository.root)
        let headKey = await workQueue.perform { Self.headKey(of: repository) }
        var result: [URL: GitCommitInfo] = [:]
        var missing: [(URL, String)] = []
        let probe = GitRepositoryStatus(root: repository.root, branch: GitBranchInfo(), entries: [])
        for url in urls {
            guard let relative = probe.relativePath(of: url), !relative.isEmpty else { continue }
            let key = "\(rootKey)|\(headKey)|\(relative)"
            if let cached = pathCommitCache[key] {
                if let cached { result[url] = cached }
            } else {
                missing.append((url, relative))
            }
        }
        guard !missing.isEmpty else { return result }
        let runner = processRunner, root = repository.root, timeout = statusTimeout
        let computed: [(URL, String, GitCommitInfo?)] = await withTaskGroup(of: (URL, String, GitCommitInfo?).self) { group in
            var iterator = missing.makeIterator()
            var collected: [(URL, String, GitCommitInfo?)] = []
            func addNext() -> Bool {
                guard let (url, relative) = iterator.next() else { return false }
                group.addTask {
                    let request = Self.request(git: git, root: root, arguments: ["log", "-1", "--format=%s%x00%an%x00%aI", "--", relative], timeout: timeout)
                    guard let output = try? await runner.run(request), output.succeeded else { return (url, relative, nil) }
                    return (url, relative, GitPorcelainParser.parseCommit(output.standardOutputText, includesHash: false))
                }
                return true
            }
            for _ in 0..<Self.maximumLogWorkers where addNext() {}
            while let next = await group.next() {
                collected.append(next)
                _ = addNext()
            }
            return collected
        }
        for (url, relative, commit) in computed {
            pathCommitCache["\(rootKey)|\(headKey)|\(relative)"] = .some(commit)
            if let commit { result[url] = commit }
        }
        return result
    }

    // MARK: - Invalidation

    /// Drops the cached status of a repository (worktree changes seen by a folder watcher).
    public func invalidate(repositoryAt root: URL) {
        let rootKey = IntegrationSupport.canonicalPath(root)
        statusCache[rootKey] = nil
        for subscriber in subscribers.values { subscriber.yield(root) }
    }

    /// Drops every cache (settings changed).
    public func invalidateAll() {
        let roots = Array(statusCache.keys)
        statusCache.removeAll()
        headCommitCache.removeAll()
        pathCommitCache.removeAll()
        for root in roots { for subscriber in subscribers.values { subscriber.yield(URL(fileURLWithPath: root, isDirectory: true)) } }
    }

    /// Repositories whose status changed (metadata FSEvents or ``invalidate(repositoryAt:)``).
    public func changes() -> AsyncStream<URL> {
        let (stream, continuation) = AsyncStream.makeStream(of: URL.self, bufferingPolicy: .bufferingNewest(64))
        let id = UUID()
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSubscriber(id) }
        }
        return stream
    }

    private func removeSubscriber(_ id: UUID) { subscribers[id] = nil }

    /// Stops the git processes and watchers of repositories on a volume that is about to
    /// unmount, and drops their caches (DEVICES-G10).
    public func releaseVolume(_ volumeRoot: URL) {
        let volumePath = IntegrationSupport.canonicalPath(volumeRoot)
        for root in Set(Array(statusCache.keys) + Array(inFlight.keys) + Array(watchers.keys)) where IntegrationSupport.path(root, isInside: volumePath) {
            inFlight[root]?.cancel()
            inFlight[root] = nil
            statusCache[root] = nil
            headCommitCache[root] = nil
            watchers.removeValue(forKey: root)?.stop()
        }
        pathCommitCache = pathCommitCache.filter { !IntegrationSupport.path(String($0.key.split(separator: "|").first ?? ""), isInside: volumePath) }
    }

    /// Stops every watcher (app quit).
    public func stopWatching() {
        for watcher in watchers.values { watcher.stop() }
        watchers.removeAll()
    }

    private func startWatching(_ repository: GitRepository) {
        let rootKey = IntegrationSupport.canonicalPath(repository.root)
        guard watchers[rootKey] == nil else { return }
        let root = repository.root
        let watcher = GitMetadataWatcher(gitDirectory: repository.gitDirectory) { [weak self] in
            Task { await self?.invalidate(repositoryAt: root) }
        }
        watcher.start()
        watchers[rootKey] = watcher
    }

    // MARK: - Processes

    static func request(git: URL, root: URL, arguments: [String], timeout: Duration) -> ProcessRequest {
        ProcessRequest(executable: git, arguments: safetyArguments + ["-C", root.path] + arguments, environment: environment,
                       timeout: timeout, terminationGracePeriod: .milliseconds(500))
    }

    /// The status arguments of DEV-124.
    public static let statusArguments = ["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=normal"]

    static func runStatus(git: URL, repository: GitRepository, runner: any ProcessRunning, timeout: Duration)
        async -> Result<GitRepositoryStatus, GitUnavailableReason> {
        let request = request(git: git, root: repository.root, arguments: statusArguments, timeout: timeout)
        let output: ProcessResult
        do {
            output = try await runner.run(request)
        } catch {
            let explorerError = ExplorerError(error)
            if case .timeout = explorerError.kind {
                Log.system.error("git status timed out for \(repository.root.path, privacy: .private)")
                return .failure(.timeout)
            }
            return .failure(.failed)
        }
        guard output.succeeded else {
            let message = output.standardErrorText.lowercased()
            if message.contains("dubious ownership") || message.contains("safe.directory") { return .failure(.refused) }
            Log.system.error("git status failed (\(output.exitStatus, privacy: .public)) for \(repository.root.path, privacy: .private)")
            return .failure(.failed)
        }
        let parsed = GitPorcelainParser.parse(output.standardOutput)
        return .success(GitRepositoryStatus(root: repository.root, branch: parsed.branch, entries: parsed.entries))
    }

    // MARK: - Cache keys

    /// The dataless-file policy of the work queue that reads the cache-key files (DEV-067).
    func workerPolicy() async -> DatalessIOPolicy {
        await workQueue.perform { DatalessIOPolicy.currentThread }
    }

    /// HEAD's contents plus the modification date and size of the ref it names.
    static func headKey(of repository: GitRepository) -> String {
        let headURL = repository.gitDirectory.appendingPathComponent("HEAD")
        let head = (try? String(contentsOf: headURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var key = head
        if head.hasPrefix("ref: ") {
            let ref = String(head.dropFirst(5))
            let common = commonDirectory(of: repository)
            key += "|" + fileStamp(common.appendingPathComponent(ref)) + "|" + fileStamp(common.appendingPathComponent("packed-refs")) // posix-name: POSIX ref path read from HEAD
        }
        return key
    }

    /// The HEAD key plus the index's modification date and size.
    static func cacheKey(of repository: GitRepository) -> String {
        headKey(of: repository) + "|" + fileStamp(repository.gitDirectory.appendingPathComponent("index"))
    }

    /// Worktrees keep refs in the main repository (`commondir`).
    static func commonDirectory(of repository: GitRepository) -> URL {
        let file = repository.gitDirectory.appendingPathComponent("commondir")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return repository.gitDirectory }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return repository.gitDirectory }
        return value.hasPrefix("/") ? URL(fileURLWithPath: value, isDirectory: true)
            : repository.gitDirectory.appendingPathComponent(value, isDirectory: true).standardizedFileURL // posix-name: POSIX path read from the commondir file
    }

    static func fileStamp(_ url: URL) -> String {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return "-" }
        return "\(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec):\(info.st_size)"
    }
}

// MARK: - Releasing volumes (DEVICES-G10)

extension GitStatusService: VolumeUser {
    /// Stops the git processes and watchers of repositories on a volume that is about to be
    /// unmounted or ejected (the URL form of `releaseVolume`).
    public func releaseVolume(_ volume: VolumeRecord) async {
        releaseVolume(volume.mountPoint)
    }
}
