import ExplorerCore
import Foundation

/// The search engine (plan §4.2, SRCH-099, SRCH-020, NAV-G006): parses the request's AQS text,
/// plans one sub-plan per root, runs the backends concurrently and streams merged,
/// de-duplicated, ranked results.
///
/// Streaming rules (SRCH-020): the first batch is delivered as soon as it exists, later batches
/// at most every 200 ms or per 500 hits; progress at most five times per second; `finished`
/// when every sub-plan has gathered. Without live results the stream then ends; with live
/// results (`search.liveResults`, always for tag views) Spotlight updates keep arriving as
/// `added`, `updated` and `removed` until the consumer cancels. Cancelling the consuming task
/// stops every backend promptly (SRCH-033). A Spotlight sub-plan that fails falls back to the
/// crawler for its folders.
public final class SearchEngine: Sendable {
    /// The injectable services of the engine.
    public struct Dependencies: Sendable {
        /// Bulk directory enumeration (production: ExplorerFileSystem; fallback: `FileManager`).
        public var directoryEnumerator: any DirectoryEnumerating
        /// Archive listing (production: ExplorerFileSystem `ArchiveReader`).
        public var archiveListing: any ArchiveListing
        /// Spotlight queries (production: `NSMetadataQuery`).
        public var spotlight: any SpotlightQuerying
        /// The mounted volumes and their index state.
        public var volumes: any SearchVolumeProviding
        /// Extended properties of candidates.
        public var metadata: MetadataProvider
        /// MacExplorer's own name index (SRCH-106), when enabled.
        public var nameIndex: NameIndex?
        /// Pauses live queries of hidden tabs (TABS-G12).
        public var spotlightControl: SpotlightQueryControl?
        /// The user's home folder.
        public var homeDirectory: URL
        /// The current time (relative dates, SRCH-054).
        public var now: @Sendable () -> Date
        /// The calendar of relative dates (first weekday, time zone).
        public var calendar: Calendar
        /// The locale of absolute dates and decimal separators.
        public var locale: Locale
        /// The keyword language (English always, plus the UI language).
        public var language: @Sendable () -> AQSKeywordTable.Language
        /// Backends that replace the built-in ones (tests, diagnostics).
        public var backendOverrides: [SearchSubPlan.Backend: any SearchBackend]
        /// The time between result batches and progress events.
        public var batchInterval: Duration
        /// The number of hits that forces a batch.
        public var batchSize: Int
        /// Subtrees Spotlight never indexes, crawled on every volume (the temporary folders).
        public var neverIndexedPaths: [String]
        /// How long Spotlight may stay silent about a folder before the crawler starts beside it.
        public var companionCrawlDelay: Duration

        /// Creates dependencies; the defaults are the production implementations of this package.
        public init(
            directoryEnumerator: any DirectoryEnumerating = FileManagerDirectoryEnumerator(),
            archiveListing: any ArchiveListing = FallbackArchiveLister(),
            spotlight: any SpotlightQuerying = MetadataQueryRunner(),
            volumes: (any SearchVolumeProviding)? = nil,
            metadata: MetadataProvider = MetadataProvider(),
            nameIndex: NameIndex? = nil,
            spotlightControl: SpotlightQueryControl? = nil,
            homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
            now: @escaping @Sendable () -> Date = { Date() },
            calendar: Calendar = .autoupdatingCurrent,
            locale: Locale = .autoupdatingCurrent,
            language: @escaping @Sendable () -> AQSKeywordTable.Language = { .current },
            backendOverrides: [SearchSubPlan.Backend: any SearchBackend] = [:],
            batchInterval: Duration = .milliseconds(200),
            batchSize: Int = 500,
            neverIndexedPaths: [String] = SearchPaths.temporaryRoots,
            companionCrawlDelay: Duration = .milliseconds(300)
        ) {
            self.companionCrawlDelay = companionCrawlDelay
            self.neverIndexedPaths = neverIndexedPaths
            self.directoryEnumerator = directoryEnumerator
            self.archiveListing = archiveListing
            self.spotlight = spotlight
            self.volumes = volumes ?? MountedVolumeProvider(indexStatus: IndexStatusService())
            self.metadata = metadata
            self.nameIndex = nameIndex
            self.spotlightControl = spotlightControl
            self.homeDirectory = homeDirectory
            self.now = now
            self.calendar = calendar
            self.locale = locale
            self.language = language
            self.backendOverrides = backendOverrides
            self.batchInterval = batchInterval
            self.batchSize = max(1, batchSize)
        }
    }

    /// Per-search facts that other packages own (libraries, Trash, Gallery, custom roots …).
    public struct Locations: Sendable, Hashable {
        /// The folders of each library (SRCH-015).
        public var libraryRoots: [LibraryID: [URL]]
        /// The Trash folders; `nil` uses `~/.Trash` and each volume's `.Trashes/<uid>`.
        public var trashRoots: [URL]?
        /// The folders of the Gallery (SRCH-018).
        public var galleryRoots: [URL]
        /// The union folders; `nil` uses Finder's Applications and Utilities folders.
        public var specialFolderRoots: [SpecialFolderID: [URL]]?
        /// Folders whose index probe failed (SRCH-022).
        public var knownUnindexedFolders: [URL]
        /// Search Again In ▸ Custom… (SRCH-013).
        public var customRoots: [URL]
        /// Tag views: non-indexed volumes to scan (SEARCH-G015).
        public var tagScanRoots: [URL]

        /// Creates the per-search locations; `nil` values use the defaults of this Mac.
        public init(
            libraryRoots: [LibraryID: [URL]] = [:], trashRoots: [URL]? = nil, galleryRoots: [URL] = [],
            specialFolderRoots: [SpecialFolderID: [URL]]? = nil, knownUnindexedFolders: [URL] = [], customRoots: [URL] = [],
            tagScanRoots: [URL] = []
        ) {
            self.libraryRoots = libraryRoots
            self.trashRoots = trashRoots
            self.galleryRoots = galleryRoots
            self.specialFolderRoots = specialFolderRoots
            self.knownUnindexedFolders = knownUnindexedFolders
            self.customRoots = customRoots
            self.tagScanRoots = tagScanRoots
        }
    }

    /// The injected services.
    public let dependencies: Dependencies
    let planner = SearchPlanner()

    /// Creates an engine.
    public init(dependencies: Dependencies = Dependencies()) {
        self.dependencies = dependencies
    }

    /// The query a request runs: its parsed AQS text, or every item for a Finder smart folder
    /// (its raw Spotlight query decides, SRCH-091).
    public func parsedQuery(of request: SearchRequest) -> SearchQuery {
        request.rawSpotlightQuery == nil ? parse(request.query) : .all
    }

    /// Parses AQS text with the engine's clock, calendar, locale and keyword language.
    public func parse(_ text: String) -> SearchQuery {
        AQSParser(language: dependencies.language(), locale: dependencies.locale, calendar: dependencies.calendar, now: dependencies.now()).parse(text)
    }

    /// The plan of a request (for the status bar, the non-indexed notice and tests).
    public func plan(_ request: SearchRequest, settings: SearchSettings, locations: Locations = Locations(), query: SearchQuery? = nil) async -> SearchPlan {
        let volumes = await dependencies.volumes.volumes()
        return planner.plan(request, query: query ?? parsedQuery(of: request), settings: settings, context: context(volumes: volumes, locations: locations))
    }

    func context(volumes: [SearchVolume], locations: Locations) -> SearchPlanner.Context {
        let home = dependencies.homeDirectory
        return SearchPlanner.Context(
            volumes: volumes, homeDirectory: home, libraryRoots: locations.libraryRoots,
            trashRoots: locations.trashRoots ?? SearchPlanner.Context.defaultTrashRoots(homeDirectory: home, volumes: volumes),
            galleryRoots: locations.galleryRoots,
            specialFolderRoots: locations.specialFolderRoots ?? SearchPlanner.Context.defaultSpecialFolderRoots(homeDirectory: home),
            knownUnindexedFolders: locations.knownUnindexedFolders,
            nameIndexLocations: dependencies.nameIndex?.readyLocations() ?? [],
            customRoots: locations.customRoots, tagScanRoots: locations.tagScanRoots, neverIndexedPaths: dependencies.neverIndexedPaths
        )
    }

    /// A matcher for re-evaluating items of a running or finished search in memory (live
    /// updates of crawled roots, refinements, SRCH-028, SRCH-107).
    public func matcher(for request: SearchRequest, settings: SearchSettings, query: SearchQuery? = nil, matchesContents: Bool? = nil) -> SearchMatcher {
        SearchMatcher(
            query: query ?? parsedQuery(of: request), settings: settings, matchesContentsForTerms: matchesContents ?? request.options.includesFileContents,
            contentMatcher: ContentMatcher(settings: settings)
        )
    }

    /// Runs a search. `query` replaces the parsed request text (tag views with a prepared
    /// refinement). The stream ends after `finished` unless results are live.
    public func search(_ request: SearchRequest, settings: SearchSettings, locations: Locations = Locations(), query: SearchQuery? = nil) -> AsyncThrowingStream<SearchEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: SearchEvent.self, throwing: (any Error).self)
        let driver = Task {
            await self.drive(request, settings: settings, locations: locations, query: query, continuation: continuation)
        }
        continuation.onTermination = { _ in driver.cancel() }
        return stream
    }

    // MARK: - Driver

    enum Message: Sendable {
        case event(Int, BackendEvent)
        case ended(Int, (any Error)?)
        case tick
        /// Time to crawl beside a Spotlight sub-plan that has not reported anything.
        case startCompanion(Int)
    }

    func drive(_ request: SearchRequest, settings: SearchSettings, locations: Locations, query override: SearchQuery?, continuation: AsyncThrowingStream<SearchEvent, any Error>.Continuation) async {
        let query = override ?? parsedQuery(of: request)
        let volumes = await dependencies.volumes.volumes()
        // A search cancelled while the volumes were read starts no backend.
        guard !Task.isCancelled else {
            continuation.finish()
            return
        }
        let plan = planner.plan(request, query: query, settings: settings, context: context(volumes: volumes, locations: locations))
        continuation.yield(.planned(plan))
        Log.search.info("Search planned with \(plan.subPlans.count, privacy: .public) sub-plans: \(plan.backends.map(\.rawValue).joined(separator: ","), privacy: .public)")
        let isTag: Bool = if case .tag = request.scope { true } else { false }
        let isLive = settings.liveResults || isTag
        let job = SearchJob(
            request: request, query: query, settings: settings, plan: plan, homeDirectory: dependencies.homeDirectory,
            metadata: dependencies.metadata, contentMatcher: ContentMatcher(settings: settings),
            phraseVerifier: ContentMatcher(settings: settings, phraseVerificationLimit: settings.verifiesExactPhrases ? 500 : 0),
            archives: ArchiveSearchProvider(listing: dependencies.archiveListing), isLive: isLive
        )
        var state = MergeState(plan: plan, batchSize: dependencies.batchSize)
        guard !plan.isEmpty else {
            continuation.yield(.finished(state.summary()))
            continuation.finish()
            return
        }
        let (messages, sink) = AsyncStream.makeStream(of: Message.self, bufferingPolicy: .unbounded)
        var subPlans = plan.subPlans
        var tasks: [Task<Void, Never>] = []
        func start(_ index: Int) {
            let subPlan = subPlans[index]
            let backend = self.backend(for: subPlan.backend)
            tasks.append(Task {
                do {
                    for try await event in backend.run(subPlan, job: job) {
                        sink.yield(.event(index, event))
                    }
                    sink.yield(.ended(index, nil))
                } catch {
                    sink.yield(.ended(index, error))
                }
            })
        }
        for index in subPlans.indices { start(index) }
        // SRCH-099: a folder is crawled beside a Spotlight query that stays silent, so the search
        // never waits for the metadata server. Spotlight usually answers first and nothing is
        // crawled. The crawl takes over when the query fails.
        var companions: [Int: Int] = [:]
        // The folders a companion could not read: they only matter when its results count.
        var companionSkips: [Int: [SkippedFolder]] = [:]
        var heardFrom = Set<Int>()
        func startCrawler(for index: Int) -> Int {
            var crawl = subPlans[index]
            crawl.backend = .crawler
            crawl.matchesContentsForTerms = request.options.includesFileContents
            crawl.parallelism = SearchPlanner.parallelism(for: crawl.volumeClass)
            subPlans.append(crawl)
            state.expect(crawl)
            start(subPlans.count - 1)
            return subPlans.count - 1
        }
        let companionDelay = dependencies.companionCrawlDelay
        let companionTimer = Task {
            try? await Task.sleep(for: companionDelay)
            guard !Task.isCancelled else { return }
            for (index, subPlan) in plan.subPlans.enumerated()
            where subPlan.backend == .spotlight && !subPlan.volumeClass.usesNetworkPolicy && SpotlightBackend.canCrawl(subPlan, job: job) {
                sink.yield(.startCompanion(index))
            }
        }
        let interval = dependencies.batchInterval
        let ticker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                sink.yield(.tick)
            }
        }
        defer {
            ticker.cancel()
            companionTimer.cancel()
            for task in tasks { task.cancel() }
            sink.finish()
        }
        await withTaskCancellationHandler {
            for await message in messages {
                if Task.isCancelled { break }
                switch message {
                case .tick:
                    state.flush(into: continuation, force: false)
                    if let progress = state.progressIfChanged() { continuation.yield(.progress(progress)) }
                case .startCompanion(let index):
                    guard !heardFrom.contains(index), !state.gathered.contains(index), !state.ended.contains(index) else { continue }
                    companions[index] = startCrawler(for: index)
                case .event(let index, let event):
                    heardFrom.insert(index)
                    if case .skippedFolder(let folder) = event, companions.values.contains(index) {
                        companionSkips[index, default: []].append(folder)
                        continue
                    }
                    state.apply(event, from: index, continuation: continuation)
                    guard case .gathered = event else { break }
                    if let companion = companions[index], !state.gathered.contains(companion) {
                        // Spotlight answered after all: the rest of the crawl is not needed.
                        tasks[companion].cancel()
                        companionSkips[companion] = nil
                        state.markEnded(companion)
                    } else if query.isAnsweredByListing, companionSkips[index] == nil,
                              let spotlight = companions.first(where: { $0.value == index })?.key {
                        // The crawl read every name: Spotlight has nothing to add.
                        state.gathered.insert(spotlight)
                    }
                case .ended(let index, let error):
                    if let error, !(error is CancellationError), !Task.isCancelled {
                        Log.search.error("Search backend \(subPlans[index].backend.rawValue, privacy: .public) failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
                        // A failed Spotlight query of folder roots falls back to crawling them.
                        if subPlans[index].backend == .spotlight, !subPlans[index].roots.isEmpty, !state.gathered.contains(index),
                           companions[index] == nil {
                            _ = startCrawler(for: index)
                        }
                    }
                    state.markEnded(index)
                }
                if state.allGathered, !state.didFinish {
                    for folder in companionSkips.values.joined() where !state.skippedFolders.contains(folder) { state.skippedFolders.append(folder) }
                    state.flush(into: continuation, force: true)
                    state.didFinish = true
                    continuation.yield(.finished(state.summary()))
                    if !isLive { break }
                }
                if state.allEnded { break }
            }
        } onCancel: {
            sink.finish()
        }
        if !state.didFinish, !Task.isCancelled {
            state.flush(into: continuation, force: true)
            continuation.yield(.finished(state.summary()))
        }
        continuation.finish()
    }

    func backend(for kind: SearchSubPlan.Backend) -> any SearchBackend {
        if let override = dependencies.backendOverrides[kind] { return override }
        switch kind {
        case .spotlight:
            return SpotlightBackend(runner: dependencies.spotlight, control: dependencies.spotlightControl)
        case .tag:
            return TagSearchBackend(runner: dependencies.spotlight, control: dependencies.spotlightControl)
        case .crawler:
            return CrawlerBackend(enumerator: dependencies.directoryEnumerator)
        case .nameIndex:
            if let index = dependencies.nameIndex { return NameIndexBackend(index: index) }
            return CrawlerBackend(enumerator: dependencies.directoryEnumerator)
        case .archive:
            return ArchiveBackend(provider: ArchiveSearchProvider(listing: dependencies.archiveListing))
        }
    }
}

/// The merge state of one search: de-duplication, batching, progress and the summary.
struct MergeState {
    let batchSize: Int
    var subPlanCount: Int
    var hits: [String: SearchHit] = [:]
    var delivered = Set<String>()
    var pendingAdded: [String] = []
    var pendingUpdated = Set<String>()
    var pendingRemoved: [ItemID] = []
    var gathered = Set<Int>()
    var ended = Set<Int>()
    var didFinish = false
    var progress = SearchProgress()
    var lastProgress: SearchProgress?
    var skippedFolders: [SkippedFolder] = []
    var skippedArchives: [SkippedArchive] = []
    var sourcesUsed: Set<SearchSource>
    let nonIndexedRoots: [URL]
    let searchesNetwork: Bool

    init(plan: SearchPlan, batchSize: Int) {
        self.batchSize = batchSize
        subPlanCount = plan.subPlans.count
        sourcesUsed = Set(plan.subPlans.map(\.source))
        nonIndexedRoots = plan.nonIndexedRoots
        searchesNetwork = plan.searchesNetwork
        progress.isSearchingNetwork = plan.searchesNetwork
    }

    var allGathered: Bool { gathered.count >= subPlanCount }
    var allEnded: Bool { ended.count >= subPlanCount }

    mutating func expect(_ subPlan: SearchSubPlan) {
        subPlanCount += 1
        sourcesUsed.insert(subPlan.source)
    }

    mutating func markEnded(_ index: Int) {
        gathered.insert(index)
        ended.insert(index)
    }

    /// The de-duplication key: the canonical path (firmlinks folded, SRCH-012) plus the path
    /// inside an archive.
    static func key(for id: ItemID) -> String {
        guard !id.rawValue.hasPrefix("archive:"), id.rawValue.hasPrefix("/") else { return id.rawValue }
        return SearchPaths.canonicalPath(id.rawValue)
    }

    mutating func apply(_ event: BackendEvent, from index: Int, continuation: AsyncThrowingStream<SearchEvent, any Error>.Continuation) {
        switch event {
        case .hits(let found):
            for hit in found { merge(hit, isUpdate: false) }
            if delivered.isEmpty, !pendingAdded.isEmpty { flush(into: continuation, force: true) }
            if pendingAdded.count >= batchSize { flush(into: continuation, force: true) }
        case .updated(let changed):
            for hit in changed { merge(hit, isUpdate: true) }
        case .removed(let ids):
            for id in ids {
                let key = Self.key(for: id)
                guard let hit = hits.removeValue(forKey: key) else { continue }
                if delivered.remove(key) != nil {
                    pendingRemoved.append(hit.id)
                } else {
                    pendingAdded.removeAll { $0 == key }
                }
                pendingUpdated.remove(key)
            }
            progress.hitCount = hits.count
            if didFinish { flush(into: continuation, force: false) }
        case .skippedFolder(let folder):
            if !skippedFolders.contains(folder) { skippedFolders.append(folder) }
        case .skippedArchive(let archive):
            if !skippedArchives.contains(archive) { skippedArchives.append(archive) }
        case .scanned(let folders, let items):
            progress.scannedFolders += folders
            progress.scannedItems += items
        case .gathered:
            gathered.insert(index)
        }
    }

    mutating func merge(_ hit: SearchHit, isUpdate: Bool) {
        let key = Self.key(for: hit.id)
        if var existing = hits[key] {
            existing.sources.formUnion(hit.sources)
            existing.matchedIn.formUnion(hit.matchedIn)
            if isUpdate {
                let sources = existing.sources
                existing = hit
                existing.sources = sources
            } else {
                existing.rank = max(existing.rank, hit.rank)
                existing.isFuzzy = existing.isFuzzy && hit.isFuzzy
                if existing.contentRelevance == nil { existing.contentRelevance = hit.contentRelevance }
            }
            existing.item.extra[.searchRank] = .integer(Int64(existing.rank))
            hits[key] = existing
            if delivered.contains(key) { pendingUpdated.insert(key) }
        } else {
            hits[key] = hit
            pendingAdded.append(key)
        }
        progress.hitCount = hits.count
    }

    /// Delivers pending changes (`force` ignores nothing: ticks deliver whatever is pending).
    mutating func flush(into continuation: AsyncThrowingStream<SearchEvent, any Error>.Continuation, force: Bool) {
        if !pendingAdded.isEmpty {
            let batch = pendingAdded.compactMap { hits[$0] }
            for key in pendingAdded { delivered.insert(key) }
            pendingAdded.removeAll(keepingCapacity: true)
            if !batch.isEmpty { continuation.yield(.added(batch)) }
        }
        if !pendingUpdated.isEmpty {
            let batch = pendingUpdated.compactMap { hits[$0] }
            pendingUpdated.removeAll()
            if !batch.isEmpty { continuation.yield(.updated(batch)) }
        }
        if !pendingRemoved.isEmpty {
            continuation.yield(.removed(pendingRemoved))
            pendingRemoved.removeAll()
        }
    }

    mutating func progressIfChanged() -> SearchProgress? {
        guard progress != lastProgress, !didFinish else { return nil }
        lastProgress = progress
        return progress
    }

    func summary() -> SearchSummary {
        SearchSummary(
            sourcesUsed: sourcesUsed, nonIndexedRoots: nonIndexedRoots, skippedFolders: skippedFolders, skippedArchives: skippedArchives,
            hitCount: hits.count, searchedNetwork: searchesNetwork
        )
    }
}

/// Searches one archive as a location (a search inside an opened archive, SRCH-017).
struct ArchiveBackend: SearchBackend {
    let provider: ArchiveSearchProvider

    func run(_ subPlan: SearchSubPlan, job: SearchJob) -> AsyncThrowingStream<BackendEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: BackendEvent.self, throwing: (any Error).self)
        let task = Task {
            let matcher = job.matcher(for: subPlan)
            for archive in subPlan.roots {
                if Task.isCancelled { break }
                switch await provider.search(archive, innerPath: subPlan.archiveInnerPath ?? "", recursive: subPlan.isRecursive, matcher: matcher, showsHiddenItems: subPlan.includesHiddenItems) {
                case .hits(let hits): if !hits.isEmpty { continuation.yield(.hits(hits)) }
                case .skipped(let skipped): continuation.yield(.skippedArchive(skipped))
                }
            }
            continuation.yield(.gathered)
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }
}
