import ExplorerCore
import ExplorerSearch
import Foundation
import Observation

/// The state of one running search (the tab's ``SearchSession`` and the status bar read it).
@Observable
public final class SearchRun {
    /// The request.
    public let request: SearchRequest
    /// Whether results are still gathered.
    public private(set) var isRunning = false
    /// Whether every source finished gathering (live updates may follow).
    public private(set) var isSettled = false
    /// The latest counters.
    public private(set) var progress: SearchProgress?
    /// The summary of the settled search (skipped folders, Full Disk Access hints).
    public private(set) var summary: SearchSummary?
    /// The number of results so far.
    public private(set) var hitCount = 0
    /// When the run started (scheduler time).
    public private(set) var startedAt: TimeInterval = 0
    /// The failure that ended it.
    public private(set) var failure: ExplorerError?
    /// What matched the query in each result (name, tags, contents, another property).
    @ObservationIgnored private var matches: [ItemID: Set<AQSEvaluator.MatchedIn>] = [:]

    init(request: SearchRequest) {
        self.request = request
    }

    /// "Matched in: Contents" / „Übereinstimmung in: Inhalt“ for a result (the details pane,
    /// SRCH-099); `nil` when nothing specific matched or the item is no result of this run.
    public func matchedInText(for id: ItemID) -> String? {
        guard let matched = matches[id], !matched.isEmpty else { return nil }
        return SearchHit(item: FileItem(id: id, url: URL(filePath: "/"), kind: .file), sources: [], matchedIn: matched).matchedInText
    }

    /// "Searched with Spotlight", "Searched by scanning folders" or both, once the run settled
    /// (the status bar, SRCH-099).
    public var sourceStatusText: String? { summary?.sourceStatusText }

    func recordMatches(_ hits: [SearchHit]) {
        for hit in hits { matches[hit.id] = hit.matchedIn }
    }

    func forgetMatches(_ ids: [ItemID]) {
        for id in ids { matches[id] = nil }
    }

    func begin(at time: TimeInterval) {
        isRunning = true
        isSettled = false
        progress = nil
        summary = nil
        failure = nil
        hitCount = 0
        startedAt = time
        matches = [:]
    }

    func record(_ progress: SearchProgress) { self.progress = progress }
    func add(_ count: Int) { hitCount += count }
    func remove(_ count: Int) { hitCount = max(0, hitCount - count) }

    func settle(_ summary: SearchSummary) {
        self.summary = summary
        hitCount = summary.hitCount
        isSettled = true
    }

    func end(failure: ExplorerError? = nil) {
        isRunning = false
        if let failure { self.failure = failure }
    }
}

/// The provider of `Location.search` (SRCH-007, SRCH-028): runs ExplorerSearch's engine and
/// streams the hits into the tab's directory model; live updates add, update and remove rows;
/// refinements are seeded with the in-memory filtered previous results (SRCH-107).
///
/// Providers for special scopes (Home, Trash, Gallery searches, SRCH-014/SRCH-018) register
/// with a higher priority, or supply their roots through ``locations``.
public final class SearchResultsProvider: LocationProvider {
    public let identifier = "search"

    private let runner: any SearchRunning
    private let scheduler: any ModelScheduling
    /// The current settings (`search.*`, hidden items).
    public var settings: () -> AppSettings
    /// Per-search facts owned by other providers (library, Trash, Gallery, special-folder roots).
    public var locations: (SearchRequest) -> SearchEngine.Locations = { _ in SearchEngine.Locations() }
    /// Runs searches of search connectors (SRCH-094); `nil`: connector searches fail.
    public var connectorRunner: (any SearchConnectorRunning)?
    /// Home's favourite and recent files (SRCH-014): Home searches list the matching ones first
    /// (favourites, then recent items, then everything else by relevance), also when Spotlight
    /// does not index them.
    public var homeItems: () -> HomeSearchItems = { HomeSearchItems() }
    /// The items in the Trash under their original names (SRCH-018): a Trash search matches
    /// them by those names; the crawl of the trash folders contributes only what lies inside
    /// trashed folders.
    public var trashItems: () -> [FileItem] = { [] }
    /// The listing a search filters by itself where the engine has nothing to search (the
    /// Network page, a host's shares, the Libraries root, All Tags, a device; SRCH-001): the
    /// listed items, matched without recursion. `nil` for every other scope.
    public var listedItems: (SearchRequest) -> [FileItem]? = { _ in nil }
    /// The colour of a tag name (the tag registry): Spotlight and the name index know only names.
    public var tagColor: (String) -> TagColor = { _ in .none }
    private var runs: [String: WeakReference<SearchRun>] = [:]
    private var seeds: [String: [FileItem]] = [:]

    /// A provider over a search runner.
    public init(runner: any SearchRunning, scheduler: any ModelScheduling, settings: @escaping () -> AppSettings) {
        self.runner = runner
        self.scheduler = scheduler
        self.settings = settings
    }

    public func handles(_ location: Location) -> Bool {
        if case .search = location { return true }
        return false
    }

    public func capabilities(for location: Location) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: false, canPaste: false, canRenameItems: true, canMoveItemsToTrash: true, canDeleteItems: true, canCutItems: true,
            dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: false, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: false, isLive: settings()[AppSettings.Keys.searchLiveResults], hasSections: false,
            viewTemplate: .searchResults, itemsComeFromSeveralFolders: true
        )
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        guard case .search(let request) = location else { return EmptyLocationSession() }
        let key = location.identityKey
        let run = runs[key]?.object ?? SearchRun(request: request)
        runs[key] = WeakReference(run)
        if let connector = request.connector {
            return ConnectorSearchSession(query: request.query, connector: connector, run: run, runner: connectorRunner, scheduler: scheduler)
        }
        let session = SearchResultsSession(request: request, run: run, runner: runner, scheduler: scheduler, settings: settings,
                                           locations: locations(request), seed: seeds.removeValue(forKey: key))
        session.tagColor = tagColor
        if request.scope == .home, request.connector == nil { session.homeItems = homeItems() }
        if request.scope == .trash, request.connector == nil { session.trashItems = trashItems() }
        if request.connector == nil, let listed = listedItems(request) { session.listedItems = listed }
        return session
    }

    /// The run of a search, while a tab shows it.
    public func run(for request: SearchRequest) -> SearchRun? {
        runs[Location.search(request).identityKey]?.object
    }

    /// Seeds the next session of `request` with items shown at once (SRCH-107 refinements).
    public func seed(_ items: [FileItem], for request: SearchRequest) {
        seeds[Location.search(request).identityKey] = items
    }
}

/// The search of a search connector (SRCH-094): one request to the connector's OpenSearch
/// template; the RSS or Atom results become link items (Name, Date modified, Location = the
/// host) that open in the default browser. The network is used only when the search runs or
/// is refreshed.
final class ConnectorSearchSession: LocationSession {
    private let query: String
    private let connector: SearchConnector
    private let run: SearchRun
    private let runner: (any SearchConnectorRunning)?
    private let scheduler: any ModelScheduling
    private var handler: ((LocationEvent) -> Void)?
    private var task: Task<Void, Never>?
    private var generation = 0

    init(query: String, connector: SearchConnector, run: SearchRun, runner: (any SearchConnectorRunning)?, scheduler: any ModelScheduling) {
        self.query = query
        self.connector = connector
        self.run = run
        self.runner = runner
        self.scheduler = scheduler
    }

    /// The link item of a result: a virtual item that opens its URL with the default handler.
    nonisolated static func item(for result: OpenSearchResult) -> FileItem {
        VirtualItems.item(
            id: ItemID(rawValue: "opensearch:" + result.url.absoluteString), target: .openURL(result.url), name: result.title,
            symbolName: "globe", typeDescription: result.host, dateModified: result.date,
            extra: [.location: .string(result.host)]
        )
    }

    func start(_ handler: @escaping (LocationEvent) -> Void) {
        self.handler = handler
        handler(.batch(LocationBatch(items: [], isFirst: true, isFinal: false)))
        begin(isReload: false)
    }

    func stop() {
        generation += 1
        task?.cancel()
        handler = nil
        run.end()
    }

    func stopLoading() {
        generation += 1
        task?.cancel()
        run.end()
        handler?(.status(.loaded))
    }

    func reload(invalidatingCaches: Bool) {
        begin(isReload: true)
    }

    func setActivity(_ activity: LocationActivity) {}

    private func begin(isReload: Bool) {
        generation += 1
        let current = generation
        task?.cancel()
        run.begin(at: scheduler.now)
        guard let runner else {
            fail(ExplorerError(.unsupported, itemName: connector.shortName), generation: current)
            return
        }
        let query = query
        let connector = connector
        task = Task { [weak self] in
            do {
                let results = try await runner.results(of: query, connector: connector)
                guard let self, self.generation == current, !Task.isCancelled else { return }
                let items = results.map(Self.item(for:))
                self.run.add(items.count)
                if isReload {
                    self.handler?(.reset(items, isCatchUp: false))
                } else {
                    self.handler?(.batch(LocationBatch(items: items, isFirst: false, isFinal: true)))
                }
                self.run.settle(SearchSummary(hitCount: items.count, searchedNetwork: true))
                self.run.end()
            } catch {
                guard let self, self.generation == current, !(error is CancellationError), !Task.isCancelled else { return }
                let explorerError = (error as? ExplorerError) ?? ExplorerError(.network(.unreachable), itemName: connector.shortName)
                self.fail(explorerError, generation: current)
            }
        }
    }

    private func fail(_ error: ExplorerError, generation current: Int) {
        guard generation == current else { return }
        run.end(failure: error)
        handler?(.failed(LocationFailure(kind: .other, error: error)))
    }
}

/// The favourite and recent files of Home that a Home search ranks first (SRCH-014).
public struct HomeSearchItems: Sendable {
    /// The favourite files (Home's Favorites).
    public var favorites: [FileItem]
    /// The recent files (Home's Recent).
    public var recent: [FileItem]

    /// The items; their identities become the files' own.
    public init(favorites: [FileItem] = [], recent: [FileItem] = []) {
        self.favorites = favorites.map { $0.withID(ItemID(url: $0.url)) }
        self.recent = recent.map { $0.withID(ItemID(url: $0.url)) }
    }

    /// The rank offsets that keep favourites above recent items above other results.
    static let favoriteBoost: Int64 = 2_000_000
    static let recentBoost: Int64 = 1_000_000

    var isEmpty: Bool { favorites.isEmpty && recent.isEmpty }

    /// The boost of an item of the results.
    func boost(for id: ItemID) -> Int64 {
        if favorites.contains(where: { $0.id == id }) { return Self.favoriteBoost }
        if recent.contains(where: { $0.id == id }) { return Self.recentBoost }
        return 0
    }
}

/// A session that delivers nothing (a location a provider cannot serve).
final class EmptyLocationSession: LocationSession {
    func start(_ handler: @escaping (LocationEvent) -> Void) {
        handler(.batch(LocationBatch(items: [], isFirst: true, isFinal: true)))
    }
    func stop() {}
    func stopLoading() {}
    func reload(invalidatingCaches: Bool) {}
    func setActivity(_ activity: LocationActivity) {}
}

/// One running search.
final class SearchResultsSession: LocationSession {
    /// Cold search tabs stop after this long and re-run on activation (TABS-G12).
    static let coldStopDelay: TimeInterval = 600

    private let request: SearchRequest
    private let run: SearchRun
    private let runner: any SearchRunning
    private let scheduler: any ModelScheduling
    private let settings: () -> AppSettings
    private let locations: SearchEngine.Locations
    /// Supplies the locations of each run when set (tag views whose scan roots change).
    var locationsProvider: (() -> SearchEngine.Locations)?
    private let alwaysLive: Bool
    private var seed: [FileItem]?
    private var handler: ((LocationEvent) -> Void)?
    private var task: Task<Void, Never>?
    private var generation = 0
    private var coldWork: ScheduledWork?
    private var stoppedWhileCold = false
    private var tier: TabActivityTier = .cold
    /// Home's favourite and recent files (SRCH-014, Home searches only).
    var homeItems = HomeSearchItems()
    /// The trashed items under their original names (SRCH-018, Trash searches only).
    var trashItems: [FileItem] = []
    /// The listing filtered in memory (SRCH-001: the Network page, a host's shares …).
    var listedItems: [FileItem] = []
    /// The colour of a tag name, for hits whose source reports names only.
    var tagColor: (String) -> TagColor = { _ in .none }

    /// A search session; `alwaysLive` keeps it live regardless of `search.liveResults` (tag
    /// views, Gallery; SEARCH-G014, PANE-066).
    init(request: SearchRequest, run: SearchRun, runner: any SearchRunning, scheduler: any ModelScheduling, settings: @escaping () -> AppSettings,
         locations: SearchEngine.Locations, seed: [FileItem]?, alwaysLive: Bool = false) {
        self.request = request
        self.run = run
        self.runner = runner
        self.scheduler = scheduler
        self.settings = settings
        self.locations = locations
        self.seed = seed
        self.alwaysLive = alwaysLive
    }

    func start(_ handler: @escaping (LocationEvent) -> Void) {
        self.handler = handler
        // The results page appears at once with the search progress (SRCH-007): the first batch
        // is the refinement seed, or Home's matching favourites and recent files, or empty while
        // the engine looks for hits.
        let home = preMatches()
        let first = (seed ?? []).isEmpty ? home : (seed ?? [])
        handler(.batch(LocationBatch(items: first, isFirst: true, isFinal: false)))
        begin(isReload: !(seed ?? []).isEmpty)
        seed = nil
    }

    /// Home's favourite and recent files that match the query (SRCH-014), favourites first,
    /// ranked above every other result; each file once.
    private func homeMatches() -> [FileItem] {
        guard !homeItems.isEmpty else { return [] }
        let matcher = runner.matcher(for: request, settings: SearchSettings(settings()), query: nil)
        var seen = Set<ItemID>()
        var result: [FileItem] = []
        for item in homeItems.favorites + homeItems.recent where seen.insert(item.id).inserted {
            guard let hit = matcher.hit(for: item, source: .crawler) else { continue }
            var ranked = item
            ranked.extra[.searchRank] = .integer(Int64(hit.rank) + homeItems.boost(for: item.id))
            result.append(ranked)
        }
        return result
    }

    /// The trashed items whose original names match (SRCH-018).
    private func trashMatches() -> [FileItem] {
        guard !trashItems.isEmpty else { return [] }
        let matcher = runner.matcher(for: request, settings: SearchSettings(settings()), query: nil)
        return trashItems.compactMap { item in
            // Only the original name counts, never the name the Trash stored the item under.
            var probe = item
            probe.name = item.displayName
            guard let hit = matcher.hit(for: probe, source: .crawler) else { return nil }
            var ranked = item
            ranked.extra[.searchRank] = .integer(Int64(hit.rank))
            return ranked
        }
    }

    /// The results listed before the engine answers: Home's favourites and recent files, the
    /// trashed items found by their original names.
    private func preMatches() -> [FileItem] {
        homeMatches() + trashMatches() + listedMatches()
    }

    /// The listed hosts, shares, libraries, tags or device items that match (SRCH-001).
    private func listedMatches() -> [FileItem] {
        guard !listedItems.isEmpty else { return [] }
        let matcher = runner.matcher(for: request, settings: SearchSettings(settings()), query: nil)
        return listedItems.compactMap { item in
            guard let hit = matcher.hit(for: item, source: .crawler) else { return nil }
            var ranked = item
            ranked.extra[.searchRank] = .integer(Int64(hit.rank))
            return ranked
        }
    }

    /// A hit's item with the colours of its tags and the Home boost of its rank (SRCH-014).
    private func rankedItem(for hit: SearchHit) -> FileItem {
        var item = Self.item(for: hit)
        for index in item.tags.indices where item.tags[index].color == .none {
            item.tags[index].color = tagColor(item.tags[index].name)
        }
        let boost = homeItems.boost(for: item.id)
        if boost > 0 { item.extra[.searchRank] = .integer(Int64(hit.rank) + boost) }
        return item
    }

    func stop() {
        generation += 1
        task?.cancel()
        coldWork?.cancel()
        handler = nil
        run.end()
    }

    func stopLoading() {
        generation += 1
        task?.cancel()
        run.end()
        handler?(.status(.loaded))
    }

    func reload(invalidatingCaches: Bool) {
        begin(isReload: true)
    }

    func setActivity(_ activity: LocationActivity) {
        tier = activity.tier
        coldWork?.cancel()
        if activity.tier == .cold, run.isRunning || run.isSettled {
            coldWork = scheduler.schedule(after: Self.coldStopDelay) { [weak self] in
                guard let self, self.tier == .cold else { return }
                self.generation += 1
                self.task?.cancel()
                self.stoppedWhileCold = true
                self.run.end()
            }
        } else if activity.tier == .foreground, stoppedWhileCold {
            stoppedWhileCold = false
            begin(isReload: true)
        }
    }

    /// The failure of a search whose scope folder itself was refused (POSIX permissions or
    /// privacy protection) and that found nothing (GATE-R7); `nil` when the scope could be read
    /// or results arrived anyway (Spotlight, other roots).
    nonisolated static func refusal(of request: SearchRequest, summary: SearchSummary) -> LocationFailure? {
        guard summary.hitCount == 0, let root = request.scope.folderURL else { return nil }
        let rootPath = root.modelPath
        guard let skipped = summary.skippedFolders.first(where: { $0.url.modelPath == rootPath }) else { return nil }
        switch skipped.reason {
        case .permissionDenied:
            return LocationFailure(kind: .accessDenied, error: ExplorerError(.accessDenied, url: root))
        case .privacyDenied:
            return LocationFailure(kind: .privacyDenied, error: ExplorerError(.privacyDenied, url: root))
        case .unreachable, .notFound, .readFailed:
            return nil
        }
    }

    private static func item(for hit: SearchHit) -> FileItem {
        var item = hit.item
        item.extra[.searchRank] = .integer(Int64(hit.rank))
        return item
    }

    private func begin(isReload: Bool) {
        generation += 1
        let current = generation
        task?.cancel()
        run.begin(at: scheduler.now)
        let appSettings = settings()
        let searchSettings = SearchSettings(appSettings)
        let stream = runner.search(request, settings: searchSettings, locations: locationsProvider?() ?? locations, query: nil)
        let live = alwaysLive || appSettings[AppSettings.Keys.searchLiveResults]
        // Home's matching favourites and recent files are listed already (SRCH-014), and so
        // are the trashed items matched by their original names; the crawl's hits for trashed
        // items themselves (stored under other names) are left out (SRCH-018).
        let homeMatches = preMatches()
        let listedHomeIDs = Set(homeMatches.map(\.id)).union(trashItems.map(\.id))
        task = Task { [weak self] in
            var collected: [FileItem] = isReload ? homeMatches : []
            do {
                for try await event in stream {
                    guard let self, self.generation == current else { return }
                    switch event {
                    case .planned:
                        break
                    case .added(let hits):
                        self.run.recordMatches(hits)
                        let items = hits.map(self.rankedItem(for:)).filter { !listedHomeIDs.contains($0.id) }
                        guard !items.isEmpty else { continue }
                        self.run.add(items.count)
                        if isReload, !self.run.isSettled {
                            collected += items
                        } else if self.run.isSettled {
                            // Live results after the search settled are changes, not loading
                            // ("2 more results", A11Y-G023).
                            self.handler?(.changes(LocationChangeSet(added: items)))
                        } else {
                            self.handler?(.batch(LocationBatch(items: items, isFirst: false, isFinal: false)))
                        }
                    case .updated(let hits):
                        guard live || !self.run.isSettled else { continue }
                        self.run.recordMatches(hits)
                        if isReload, !self.run.isSettled {
                            let updated = Dictionary(hits.map { ($0.id, self.rankedItem(for: $0)) }, uniquingKeysWith: { $1 })
                            collected = collected.map { updated[$0.id] ?? $0 }
                        } else {
                            self.handler?(.changes(LocationChangeSet(updated: hits.map(self.rankedItem(for:)))))
                        }
                    case .removed(let ids):
                        guard live || !self.run.isSettled else { continue }
                        self.run.remove(ids.count)
                        self.run.forgetMatches(ids)
                        if isReload, !self.run.isSettled {
                            let removed = Set(ids)
                            collected.removeAll { removed.contains($0.id) }
                        } else {
                            self.handler?(.changes(LocationChangeSet(removed: ids)))
                        }
                    case .progress(let progress):
                        self.run.record(progress)
                        self.handler?(.progress(LocationProgress(text: progress.statusText)))
                    case .finished(let summary):
                        self.run.settle(summary)
                        // GATE-R7: a search whose scope could not be read at all is a failure
                        // ("“Sealed” can't be searched …"), not an empty result.
                        if collected.isEmpty, self.run.hitCount == 0, let failure = Self.refusal(of: self.request, summary: summary) {
                            self.run.end(failure: failure.error)
                            self.handler?(.failed(failure))
                            return
                        }
                        if isReload {
                            self.handler?(.reset(collected, isCatchUp: false))
                        } else {
                            self.handler?(.batch(LocationBatch(items: [], isFirst: false, isFinal: true)))
                        }
                        self.handler?(.progress(nil))
                        if !live {
                            self.run.end()
                            return
                        }
                    }
                }
                guard let self, self.generation == current else { return }
                if !self.run.isSettled {
                    if isReload { self.handler?(.reset(collected, isCatchUp: false)) } else {
                        self.handler?(.batch(LocationBatch(items: [], isFirst: false, isFinal: true)))
                    }
                }
                self.run.end()
            } catch {
                guard let self, self.generation == current, !(error is CancellationError) else { return }
                let explorerError = (error as? ExplorerError) ?? ExplorerError(error, url: nil)
                self.run.end(failure: explorerError)
                self.handler?(.failed(LocationFailure(kind: .other, error: explorerError)))
            }
        }
    }
}
