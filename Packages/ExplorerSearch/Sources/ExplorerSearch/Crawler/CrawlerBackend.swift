import ExplorerCore
import Foundation
import Synchronization

/// Searches folders by walking them (SRCH-099 crawled sub-plans, SRCH-016, SRCH-032, SRCH-033).
///
/// Traversal rules: symbolic links and aliases are results but never entered; mount points are
/// not crossed (except in This Mac); packages are leaves unless *System Files* is on; system
/// folders are skipped while *System Files* is off; `.Spotlight-V100`, `.fseventsd`,
/// `.DocumentRevisions-V100`, `.Trashes` (outside Trash searches), `/System/Volumes/Data`,
/// `/dev` and `/Volumes` (below `/`) are never entered; hidden folders are not entered while
/// hidden items are off. Every item is reported at most once (firmlinks are canonicalized).
///
/// Directory reads go through the injected `DirectoryEnumerating` with bounded parallelism per
/// volume class (SSD 8, rotational and network 2). Unreadable folders are skipped silently and
/// reported (`EACCES` permission denied, `EPERM` privacy protection, timeouts as unreachable).
/// Candidates are evaluated in stages: the cheap conjuncts first, then extended metadata is
/// loaded (`MetadataProvider`) and contents are matched (`ContentMatcher`) for the survivors.
/// Archives met during the walk are searched with *Zipped (Compressed) Folders* on (SRCH-068).
///
/// Live results (SRCH-028, `search.liveResults`; tag scans always): the roots are watched with an
/// FSEvents stream started before the walk, so no change between the walk and the watch is lost.
/// After gathering, changed folders are listed again and their items re-evaluated: new matches
/// arrive as hits, changed ones as updates, and items that disappeared or no longer match as
/// removals; new folders are walked, removed ones drop their results.
public struct CrawlerBackend: SearchBackend {
    /// Reads directories (production: ExplorerFileSystem's bulk lister).
    public let enumerator: any DirectoryEnumerating
    /// The time after which a directory read counts as unreachable (network, SRCH-032).
    public let directoryTimeout: Duration
    /// The FSEvents latency of live results (SRCH-028: a new match appears within 2 s).
    public let watchLatency: TimeInterval
    /// The private queues that evaluate candidates (dataless policy off, DEV-067).
    let pool: BlockingWorkPool

    /// - Parameters:
    ///   - enumerator: reads directories.
    ///   - directoryTimeout: a read taking longer counts as unreachable.
    ///   - evaluationWidth: the number of private queues that evaluate candidates.
    ///   - watchLatency: the coalescing latency of the file-system watch of live results.
    public init(
        enumerator: any DirectoryEnumerating = FileManagerDirectoryEnumerator(), directoryTimeout: Duration = .seconds(30), evaluationWidth: Int = 8,
        watchLatency: TimeInterval = 0.3
    ) {
        self.enumerator = enumerator
        self.directoryTimeout = directoryTimeout
        self.watchLatency = watchLatency
        pool = BlockingWorkPool(label: "crawler", width: evaluationWidth)
    }

    /// Folder names that are never entered below a volume root or anywhere (SRCH-033).
    static let excludedNames: Set<String> = SearchPaths.alwaysExcludedNames

    /// Crawls the roots of the sub-plan (see the type description); live jobs keep watching them.
    public func run(_ subPlan: SearchSubPlan, job: SearchJob) -> AsyncThrowingStream<BackendEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: BackendEvent.self, throwing: (any Error).self)
        let task = Task {
            let context = CrawlContext(subPlan: subPlan, job: job, backend: self)
            // The watch starts before the walk, so changes made while it runs are seen.
            let live = job.isLive ? CrawlLiveState(roots: subPlan.roots) : nil
            let watcher = live.flatMap { CrawlWatcher(roots: $0.roots, latency: watchLatency) }
            await crawl(subPlan.roots, context: context, live: watcher == nil ? nil : live, seen: SeenPaths(), continuation: continuation) { hits in
                continuation.yield(.hits(hits))
            }
            continuation.yield(.gathered)
            if let watcher, let live, !Task.isCancelled {
                await followChanges(watcher.events, context: context, live: live, continuation: continuation)
            }
            watcher?.stop()
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// What every directory read of one sub-plan shares.
    struct CrawlContext: Sendable {
        var subPlan: SearchSubPlan
        var job: SearchJob
        var matcher: SearchMatcher
        var filter: ResultFilter
        var excludedPaths: Set<String>

        init(subPlan: SearchSubPlan, job: SearchJob, backend: CrawlerBackend) {
            self.subPlan = subPlan
            self.job = job
            let contentMatcher = subPlan.matchesContentsForTerms || job.query.restrictsContents ? job.contentMatcher : nil
            matcher = job.matcher(for: subPlan, contentMatcher: contentMatcher)
            filter = job.resultFilter(for: subPlan)
            excludedPaths = backend.excludedPaths(for: subPlan)
        }
    }

    /// One directory to read.
    struct Work: Sendable {
        var url: URL
        var isRoot: Bool
    }

    /// The result of reading and evaluating one directory.
    struct DirectoryResult: Sendable {
        /// The canonical path of the directory.
        var directory = ""
        var hits: [SearchHit] = []
        var subdirectories: [URL] = []
        var archives: [FileItem] = []
        var itemCount = 0
        var skipped: SkippedFolder?
    }

    /// Walks `roots` (the sub-plan's roots, or new folders of a live search). Hits go to
    /// `onHits` (after they are recorded in `live`); skipped folders, archives and progress go
    /// to the continuation.
    func crawl(
        _ roots: [URL], context: CrawlContext, live: CrawlLiveState?, seen: SeenPaths, continuation: AsyncThrowingStream<BackendEvent, any Error>.Continuation,
        onHits: ([SearchHit]) -> Void
    ) async {
        let subPlan = context.subPlan
        let job = context.job
        let matcher = context.matcher
        let filter = context.filter
        let excludedPaths = context.excludedPaths
        var pending = roots.map { Work(url: $0, isRoot: true) }
        let width = max(1, subPlan.parallelism)
        await withTaskGroup(of: DirectoryResult.self) { group in
            var running = 0
            while !pending.isEmpty || running > 0 {
                while running < width, !pending.isEmpty, !Task.isCancelled {
                    let work = pending.removeFirst()
                    running += 1
                    group.addTask {
                        await self.process(work, subPlan: subPlan, job: job, matcher: matcher, filter: filter, excludedPaths: excludedPaths, seen: seen)
                    }
                }
                guard let result = await group.next() else { break }
                running -= 1
                if Task.isCancelled {
                    group.cancelAll()
                    continue
                }
                if let skipped = result.skipped { continuation.yield(.skippedFolder(skipped)) }
                continuation.yield(.scanned(folders: 1, items: result.itemCount))
                if result.skipped == nil { live?.enter(result.directory) }
                if !result.hits.isEmpty {
                    live?.record(result.hits)
                    onHits(result.hits)
                }
                if subPlan.isRecursive {
                    // Depth-first order keeps the frontier small in deep trees.
                    pending.insert(contentsOf: result.subdirectories.map { Work(url: $0, isRoot: false) }, at: 0)
                }
                for archive in result.archives {
                    guard let archives = job.archives, !Task.isCancelled else { break }
                    switch await archives.search(archive.url, matcher: matcher, showsHiddenItems: subPlan.includesHiddenItems) {
                    case .hits(let hits): if !hits.isEmpty { continuation.yield(.hits(hits)) }
                    case .skipped(let skipped): continuation.yield(.skippedArchive(skipped))
                    }
                }
            }
        }
    }

    /// The absolute paths that are never entered for this sub-plan.
    func excludedPaths(for subPlan: SearchSubPlan) -> Set<String> {
        var paths: Set<String> = DirectoryEnumerationOptions.crawlerExclusions
        // A search of `/Volumes` itself (or below it) keeps its root.
        for root in subPlan.roots {
            let path = SearchPaths.canonicalPath(root.path(percentEncoded: false))
            paths = paths.filter { !SearchPaths.isPath(path, inside: $0) }
        }
        return paths
    }

    // MARK: - One directory

    func process(
        _ work: Work, subPlan: SearchSubPlan, job: SearchJob, matcher: SearchMatcher, filter: ResultFilter, excludedPaths: Set<String>,
        seen: SeenPaths
    ) async -> DirectoryResult {
        var result = DirectoryResult(directory: SearchPaths.path(of: work.url))
        guard !Task.isCancelled else { return result }
        let options = DirectoryEnumerationOptions(
            includesHiddenItems: subPlan.includesHiddenItems, isRecursive: false, descendsIntoPackages: subPlan.includesSystemFiles,
            crossesMountPoints: subPlan.crossesMountPoints, excludedPaths: excludedPaths, firstBatchSize: 500, batchSize: 2_000,
            includesTags: subPlan.tag != nil || matcher.readsTags
        )
        var items: [FileItem] = []
        do {
            items = try await read(work.url, options: options)
        } catch {
            if Task.isCancelled { return result }
            result.skipped = SkippedFolder(url: work.url, reason: Self.skipReason(for: error))
            return result
        }
        result.itemCount = items.count
        var candidates: [FileItem] = []
        for item in items {
            let path = SearchPaths.canonicalPath(item.url.path(percentEncoded: false))
            guard seen.insert(path) else { continue }
            if shouldDescend(into: item, path: path, subPlan: subPlan, job: job, excludedPaths: excludedPaths) {
                result.subdirectories.append(item.url)
            }
            if subPlan.includesArchives, job.archives != nil, ArchiveSearchProvider.isSearchableArchive(item) {
                result.archives.append(item)
            }
            guard filter.accepts(item) else { continue }
            candidates.append(item)
        }
        guard !candidates.isEmpty, !Task.isCancelled else { return result }
        result.hits = await evaluate(candidates, matcher: matcher, job: job, subPlan: subPlan)
        return result
    }

    func read(_ directory: URL, options: DirectoryEnumerationOptions) async throws -> [FileItem] {
        let enumerator = enumerator
        let timeout = directoryTimeout
        let outcome = await AsyncTimeout.run(timeout) { () -> Result<[FileItem], any Error> in
            do {
                var items: [FileItem] = []
                for try await batch in enumerator.enumerate(directory, options: options) {
                    items += batch
                    if Task.isCancelled { break }
                }
                return .success(items)
            } catch {
                return .failure(error)
            }
        }
        guard let outcome else {
            if Task.isCancelled { throw CancellationError() }
            throw ExplorerError(.timeout, url: directory)
        }
        return try outcome.get()
    }

    /// Whether the crawl enters a listed folder.
    func shouldDescend(into item: FileItem, path: String, subPlan: SearchSubPlan, job: SearchJob, excludedPaths: Set<String>) -> Bool {
        guard subPlan.isRecursive else { return false }
        switch item.kind {
        case .folder: break
        case .package: guard subPlan.includesSystemFiles else { return false }
        case .volume:
            guard subPlan.crossesMountPoints else { return false }
        case .file, .symlink, .alias, .virtual, .archiveEntry, .archiveFolder:
            return false
        }
        if item.flags.contains(.mountPoint), !subPlan.crossesMountPoints { return false }
        if !subPlan.includesHiddenItems, ResultFilter.isHidden(item) { return false }
        if excludedPaths.contains(path) { return false }
        let name = item.name
        if Self.excludedNames.contains(name) { return false }
        if !subPlan.searchesTrash, name == ".Trashes" || path == SearchPaths.path(of: job.homeDirectory) + "/.Trash" {
            return false
        }
        if !subPlan.includesSystemFiles {
            for folder in job.systemFolders(for: subPlan) where path == folder { return false }
        }
        return true
    }

    /// Evaluates the candidates of one directory: cheap conjuncts, then metadata, then contents.
    func evaluate(_ candidates: [FileItem], matcher: SearchMatcher, job: SearchJob, subPlan: SearchSubPlan) async -> [SearchHit] {
        var candidates = candidates
        if matcher.readsOwner {
            // Listings carry no owner (SRCH-060): one lstat per candidate.
            let listed = candidates
            candidates = await pool.perform { _ in listed.map(FileOwnerReader.withOwner) }
        }
        if let tag = subPlan.tag {
            // Tag scans keep the members of the tag only (exact membership, SEARCH-G013).
            let all = candidates
            candidates = await pool.perform { _ in
                all.filter { TagMatcher.matches($0, tag: tag, legacyLabel: Self.legacyLabel(of: $0)) }
            }
        }
        let keys = matcher.metadataKeys
        let survivors: [FileItem]
        if keys.isEmpty {
            survivors = candidates
        } else {
            let snapshot = candidates
            let cheap = await pool.perform { _ in snapshot.filter(matcher.passesCheapConjuncts) }
            // Non-indexed and network volumes have no Spotlight values (VIEWS-G273).
            survivors = await job.metadata.loading(keys, into: cheap, allowsSpotlight: false)
        }
        guard !survivors.isEmpty, !Task.isCancelled else { return [] }
        return await pool.perform { flag in
            var hits: [SearchHit] = []
            for item in survivors {
                if flag.isCancelled { break }
                if let hit = matcher.hit(for: item, source: subPlan.source) { hits.append(hit) }
            }
            return hits
        }
    }

    /// The Finder label of a label-only file (SEARCH-G013): a label without the user-tags
    /// attribute (tagged files have a label derived from their tags). Blocking (one xattr read).
    static func legacyLabel(of item: FileItem) -> TagColor? {
        guard case .integer(let number)? = item.extra[.legacyFinderLabel], number > 0,
              ExtendedAttributeReader.attribute(FinderTag.userTagsAttributeName, of: item.url) == nil else { return nil }
        return TagColor(rawValue: Int(number))
    }

    /// The skip reason of a failed directory read (SRCH-032).
    static func skipReason(for error: any Error) -> SkippedFolderReason {
        let explorerError = ExplorerError(error)
        if explorerError.posixCode == EPERM { return .privacyDenied }
        switch explorerError.kind {
        case .privacyDenied: return .privacyDenied
        case .accessDenied: return explorerError.posixCode == EPERM ? .privacyDenied : .permissionDenied
        case .notFound: return .notFound
        case .timeout, .network, .networkLost, .deviceGone, .deviceNotReady: return .unreachable
        default: return .readFailed
        }
    }
}

/// The canonical paths a crawl has already reported (each item at most once, SRCH-033).
final class SeenPaths: Sendable {
    private let paths = Mutex(Set<String>())

    /// Inserts a path; returns `false` when it was already seen.
    func insert(_ path: String) -> Bool {
        paths.withLock { $0.insert(path).inserted }
    }
}
