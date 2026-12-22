import ExplorerCore
import Foundation

/// Answers indexed scopes with Spotlight (SRCH-099 Spotlight sub-plans, SRCH-011, SRCH-012,
/// SRCH-020, SRCH-028, SRCH-031, SRCH-068).
///
/// The query is compiled by ``SpotlightQueryCompiler``; results are copied into `FileItem`s at
/// once (``SpotlightItemFactory``), filtered by the ``ResultFilter`` rules (hidden items,
/// package contents, system folders, Trash, direct children for *Current folder only*) and
/// post-filtered with the evaluator on the conjuncts Spotlight cannot decide exactly (after
/// loading their extended properties). Live queries keep reporting added, changed and removed
/// items (SRCH-028). With *Zipped (Compressed) Folders* on, a follow-up query lists the archives
/// of the scope (`kMDItemContentTypeTree == "public.archive"`) and searches their entries.
///
/// Folder scopes are guarded in two ways, both ending in the engine's crawler fallback: a query
/// that reports nothing for ``folderStallTimeout`` fails, and so does one that returns only items
/// from outside its folders: Spotlight silently searches the whole Mac when the app may not read
/// the folder (Privacy & Security ▸ Files & Folders). Single results from outside are stale paths
/// of the index and are dropped.
public struct SpotlightBackend: SearchBackend {
    /// The Spotlight query runner.
    public let runner: any SpotlightQuerying
    /// Pauses and resumes live queries of hidden tabs (TABS-G12).
    public let control: SpotlightQueryControl?

    /// - Parameters:
    ///   - runner: runs the compiled queries.
    ///   - control: pauses live queries of hidden tabs.
    public init(runner: any SpotlightQuerying = MetadataQueryRunner(), control: SpotlightQueryControl? = nil) {
        self.runner = runner
        self.control = control
    }

    /// How long a query of folders may gather without a report before the crawler takes over.
    static let folderStallTimeout: Duration = .seconds(10)

    /// The compiler options of a sub-plan.
    static func compilerOptions(for subPlan: SearchSubPlan, job: SearchJob) -> SpotlightQueryCompiler.Options {
        SpotlightQueryCompiler.Options(
            nameMatching: job.settings.nameMatching, distinguishesDiacritics: job.settings.distinguishesDiacritics,
            verifiesExactPhrases: job.settings.verifiesExactPhrases, fuzzyNames: job.settings.fuzzyNames,
            showsFileNameExtensions: job.settings.showsFileNameExtensions, includesHiddenItems: subPlan.includesHiddenItems,
            includesSystemFiles: subPlan.includesSystemFiles, systemFolders: job.systemFolders(for: subPlan)
        )
    }

    /// The Spotlight request of a sub-plan (exposed for inspection in tests and diagnostics).
    public static func request(for subPlan: SearchSubPlan, job: SearchJob) -> (request: SpotlightQueryRequest, compilation: SpotlightQueryCompiler.Compilation)? {
        let compiler = SpotlightQueryCompiler(options: compilerOptions(for: subPlan, job: job))
        let compilation: SpotlightQueryCompiler.Compilation
        if let raw = job.request.rawSpotlightQuery?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            // A Finder smart folder (SRCH-091): the raw query runs verbatim, with MacExplorer's
            // hidden-item and system-file rules around it; nothing is post-filtered.
            compilation = SpotlightQueryCompiler.Compilation(queryString: (["(\(raw))"] + compiler.environmentClauses()).joined(separator: " && "),
                                                             residual: .all)
        } else {
            compilation = compiler.compile(job.query)
        }
        guard let predicate = compilation.predicate else { return nil }
        var query = job.query
        if let implicitFilter = job.plan.implicitFilter { query = .and([query, implicitFilter]) }
        let request = SpotlightQueryRequest(
            predicate: predicate, scopes: subPlan.spotlightScopes, attributes: SpotlightItemFactory.attributes(for: query),
            isLive: job.isLive, stallTimeout: canCrawl(subPlan, job: job) ? folderStallTimeout : nil, failsWhenStalled: canCrawl(subPlan, job: job)
        )
        return (request, compilation)
    }

    /// Whether the crawler can answer the sub-plan instead: folder scopes, except the raw query
    /// of a Finder smart folder, which only Spotlight understands (SRCH-091).
    static func canCrawl(_ subPlan: SearchSubPlan, job: SearchJob) -> Bool {
        !subPlan.roots.isEmpty && (job.request.rawSpotlightQuery ?? "").isEmpty
    }

    /// Compiles the query, runs it and post-filters the candidates (see the type description).
    public func run(_ subPlan: SearchSubPlan, job: SearchJob) -> AsyncThrowingStream<BackendEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: BackendEvent.self, throwing: (any Error).self)
        let task = Task {
            do {
                try await execute(subPlan, job: job, continuation: continuation)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    func execute(_ subPlan: SearchSubPlan, job: SearchJob, continuation: AsyncThrowingStream<BackendEvent, any Error>.Continuation) async throws {
        guard let (request, compilation) = Self.request(for: subPlan, job: job) else {
            continuation.yield(.gathered)
            return
        }
        let processor = CandidateProcessor(subPlan: subPlan, job: job, compilation: compilation)
        let scope = SpotlightFolderScope(roots: subPlan.roots)
        let canCrawl = Self.canCrawl(subPlan, job: job)
        var gathered = false
        var foundInside = false
        for try await event in runner.run(request, control: control) {
            switch event {
            case .results(let found):
                let results = found.filter(scope.contains)
                if !results.isEmpty { foundInside = true }
                if !foundInside, !found.isEmpty, canCrawl {
                    Log.search.notice("Spotlight ignored the folder scope (no access to the folder?)")
                    throw ExplorerError(.unsupported, itemName: "Spotlight")
                }
                // A large delivery (the initial gathering of a big folder) is processed in chunks,
                // so the first rows appear before every candidate was checked (SRCH-020).
                for chunk in Self.chunks(of: results) {
                    if Task.isCancelled { return }
                    let hits = await processor.hits(for: chunk)
                    if !hits.isEmpty { continuation.yield(.hits(hits)) }
                    continuation.yield(.scanned(folders: 0, items: chunk.count))
                }
            case .finishedGathering:
                if subPlan.includesArchives, let archives = job.archives {
                    await searchArchives(subPlan, job: job, archives: archives, continuation: continuation)
                }
                gathered = true
                continuation.yield(.gathered)
                if !job.isLive { return }
            case .changes(let allAdded, let removed, let allChanged):
                let added = allAdded.filter(scope.contains)
                let changed = allChanged.filter(scope.contains)
                let addedHits = await processor.hits(for: added)
                if !addedHits.isEmpty { continuation.yield(.hits(addedHits)) }
                var removedIDs = removed.map { ItemID(url: SearchPaths.canonicalURL($0)) }
                var updated: [SearchHit] = []
                let changedHits = await processor.hits(for: changed)
                let matchingIDs = Set(changedHits.map(\.id))
                for result in changed {
                    let id = ItemID(url: SearchPaths.canonicalURL(result.url))
                    if !matchingIDs.contains(id) { removedIDs.append(id) }
                }
                updated = changedHits
                if !updated.isEmpty { continuation.yield(.updated(updated)) }
                if !removedIDs.isEmpty { continuation.yield(.removed(removedIDs)) }
            }
        }
        if !gathered { continuation.yield(.gathered) }
    }

    /// The most candidates checked before their hits are delivered.
    static let chunkSize = 256

    /// Splits a delivery into chunks of at most ``chunkSize`` results.
    static func chunks(of results: [SpotlightResult]) -> [[SpotlightResult]] {
        guard results.count > chunkSize else { return results.isEmpty ? [] : [results] }
        return stride(from: 0, to: results.count, by: chunkSize).map { Array(results[$0..<min($0 + chunkSize, results.count)]) }
    }

    /// The follow-up pass over the archives of the scope (SRCH-068).
    func searchArchives(_ subPlan: SearchSubPlan, job: SearchJob, archives: ArchiveSearchProvider, continuation: AsyncThrowingStream<BackendEvent, any Error>.Continuation) async {
        var clauses = [#"(kMDItemContentTypeTree == "public.archive")"#]
        clauses += SpotlightQueryCompiler(options: Self.compilerOptions(for: subPlan, job: job)).environmentClauses()
        let request = SpotlightQueryRequest(
            predicate: .queryString(clauses.joined(separator: " && ")), scopes: subPlan.spotlightScopes,
            attributes: SpotlightItemFactory.baseAttributes, isLive: false
        )
        let filter = job.resultFilter(for: subPlan, roots: Self.filterRoots(subPlan))
        let matcher = job.matcher(for: subPlan)
        let scope = SpotlightFolderScope(roots: subPlan.roots)
        do {
            for try await event in runner.run(request, control: nil) {
                guard case .results(let results) = event else { continue }
                for result in results where scope.contains(result) {
                    if Task.isCancelled { return }
                    let item = SpotlightItemFactory.item(from: result)
                    guard filter.accepts(item), ArchiveSearchProvider.isSearchableArchive(item) else { continue }
                    switch await archives.search(item.url, matcher: matcher, showsHiddenItems: subPlan.includesHiddenItems) {
                    case .hits(let hits): if !hits.isEmpty { continuation.yield(.hits(hits)) }
                    case .skipped(let skipped): continuation.yield(.skippedArchive(skipped))
                    }
                }
            }
        } catch {
            Log.search.error("Archive follow-up query failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    /// The roots the result filter judges items against: the folder scopes, or `/` for the
    /// computer-wide scopes.
    static func filterRoots(_ subPlan: SearchSubPlan) -> [URL] {
        var roots = subPlan.roots
        for scope in subPlan.spotlightScopes {
            switch scope {
            case .folder(let url): if !roots.contains(url) { roots.append(url) }
            case .localComputer, .indexedLocalComputer, .indexedNetwork: roots.append(URL(fileURLWithPath: "/", isDirectory: true))
            }
        }
        return roots
    }
}

/// The folders of a Spotlight sub-plan, to recognize results from elsewhere. Folders are compared
/// as given and with their symbolic links resolved (Spotlight reports real paths), without case.
struct SpotlightFolderScope: Sendable {
    private let paths: [String]

    init(roots: [URL]) {
        var paths = Set<String>()
        for root in roots {
            for url in [root, root.resolvingSymlinksInPath()] { paths.insert(Self.key(url)) }
        }
        self.paths = Array(paths)
    }

    private static func key(_ url: URL) -> String {
        SearchPaths.canonicalPath(url.path(percentEncoded: false)).precomposedStringWithCanonicalMapping.lowercased()
    }

    /// Whether a result lies in one of the folders (always for computer-wide scopes).
    func contains(_ result: SpotlightResult) -> Bool {
        guard !paths.isEmpty else { return true }
        let path = Self.key(result.url)
        return paths.contains { SearchPaths.isPath(path, inside: $0) }
    }
}

/// Turns Spotlight results into hits: item creation, result filter, residual post-filter,
/// "Matched in" and rank.
struct CandidateProcessor: Sendable {
    let subPlan: SearchSubPlan
    let job: SearchJob
    let compilation: SpotlightQueryCompiler.Compilation
    let filter: ResultFilter
    let matcher: SearchMatcher
    let residualMatcher: SearchMatcher?
    let referencedKeys: Set<PropertyKey>
    private let pool = BlockingWorkPool(label: "spotlight.filter", width: 2)

    init(subPlan: SearchSubPlan, job: SearchJob, compilation: SpotlightQueryCompiler.Compilation) {
        self.subPlan = subPlan
        self.job = job
        self.compilation = compilation
        filter = job.resultFilter(for: subPlan, roots: SpotlightBackend.filterRoots(subPlan))
        // Indexed scopes always match contents for bare terms.
        var fullSubPlan = subPlan
        fullSubPlan.matchesContentsForTerms = true
        matcher = job.matcher(for: fullSubPlan, contentMatcher: job.phraseVerifier)
        if compilation.isExact {
            residualMatcher = nil
        } else {
            residualMatcher = SearchMatcher(
                query: compilation.residual, settings: job.settings, matchesContentsForTerms: true, contentMatcher: job.phraseVerifier
            )
        }
        var keys = job.query.referencedProperties
        if let implicitFilter = job.plan.implicitFilter { keys.formUnion(implicitFilter.referencedProperties) }
        referencedKeys = keys
    }

    func hits(for results: [SpotlightResult]) async -> [SearchHit] {
        guard !results.isEmpty else { return [] }
        var items: [(FileItem, Double?)] = []
        items.reserveCapacity(results.count)
        for result in results {
            let item = SpotlightItemFactory.item(from: result, referencedKeys: referencedKeys)
            guard filter.accepts(item) else { continue }
            items.append((item, result.relevance))
        }
        guard !items.isEmpty else { return [] }
        // Extended properties the residual needs and Spotlight did not return (C.5.2).
        if let residualMatcher {
            let keys = residualMatcher.metadataKeys
            if !keys.isEmpty {
                var loaded: [(FileItem, Double?)] = []
                for (item, relevance) in items {
                    let missing = keys.filter { item.extra[$0] == nil }
                    var item = item
                    if !missing.isEmpty {
                        for (key, value) in await job.metadata.values(for: item, keys: missing, allowsSpotlight: false) { item.extra[key] = value }
                    }
                    loaded.append((item, relevance))
                }
                items = loaded
            }
        }
        let snapshot = items
        let matcher = matcher
        let residualMatcher = residualMatcher
        let implicitFilter = job.plan.implicitFilter
        let readsHiddenFlags = !filter.showsHiddenItems
        return await pool.perform { flag in
            var hits: [SearchHit] = []
            for (candidate, relevance) in snapshot {
                if flag.isCancelled { break }
                // The index can neither be asked for kMDItemFSInvisible nor reports UF_HIDDEN
                // items as invisible (macOS 27): the flag is read here (one lstat, no download).
                let item = readsHiddenFlags ? HiddenFlagReader.marking(candidate) : candidate
                if readsHiddenFlags, item.flags.contains(.hidden) { continue }
                if let implicitFilter, !AQSEvaluator(query: implicitFilter, options: matcher.evaluatorOptions).matches(item) { continue }
                if let residualMatcher, !Self.passesResidual(item, residualMatcher) { continue }
                let explanation = matcher.explainSpotlightMatch(item)
                hits.append(matcher.makeHit(item, source: .spotlight, matchedIn: explanation.matchedIn, isFuzzy: explanation.isFuzzy, contentRelevance: relevance))
            }
            return hits
        }
    }

    /// Evaluates the residual; content checks run only when the cheaper evaluation without
    /// contents cannot decide (monotone queries).
    static func passesResidual(_ item: FileItem, _ matcher: SearchMatcher) -> Bool {
        if SearchMatcher.contentIsMonotone(matcher.query) {
            var options = matcher.evaluatorOptions
            options.matchesContentsForTerms = false
            if AQSEvaluator(query: matcher.query, options: options).matches(item) { return true }
        }
        return matcher.hit(for: item, source: .spotlight) != nil
    }
}

/// The `UF_HIDDEN` flag of Spotlight candidates (SRCH-031): Spotlight results carry
/// `kMDItemFSInvisible = 0` for flagged files on macOS 27, and the attribute cannot be queried,
/// so hidden items are recognized from their `lstat` record. Blocking; runs on the backends'
/// private queues (no download: `lstat` never materializes a dataless file).
enum HiddenFlagReader {
    /// The item with `.hidden` when its `UF_HIDDEN` flag is set; unchanged otherwise (also when
    /// it cannot be read or is an archive entry).
    static func marking(_ item: FileItem) -> FileItem {
        guard !item.flags.contains(.hidden), item.archivePath == nil else { return item }
        var info = stat()
        let result = item.url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return lstat(path, &info)
        }
        guard result == 0, info.st_flags & UInt32(UF_HIDDEN) != 0 else { return item }
        var copy = item
        copy.flags.insert(.hidden)
        return copy
    }
}
