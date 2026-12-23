import ExplorerCore
import ExplorerSearch
import Foundation
import Observation

/// "Use the Previous Search Scope" (SEARCH-G002): one remembered scope kind for the whole app,
/// persisted in `ui.search.previousScope`, written only by explicit user choices.
public final class SearchScopeMemory {
    private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    /// The remembered kind.
    public var kind: SearchScopeResolver.ScopeKind? { app.settings[AppSettings.Keys.uiSearchPreviousScope] }

    /// Remembers an explicit choice (scope-bar segment, Search Again In ▸ This Mac or the current
    /// folder, Find ▸ Search In). Scopes forced by the location, Custom…, volumes, File Contents,
    /// Internet, restored scopes and refinements are never remembered.
    public func remember(_ kind: SearchScopeResolver.ScopeKind) {
        app.stores.settings.set(kind, for: AppSettings.Keys.uiSearchPreviousScope)
    }

    /// The scope of a new search at `location` (SEARCH-G001 … G003).
    public func initialScope(at location: Location, locationName: String, hasSharedVolumes: Bool) -> SearchScopeResolver.Resolution {
        SearchScopeResolver.initialScope(
            location: location, setting: app.settings[AppSettings.Keys.searchDefaultScope], previous: kind,
            context: SearchScopeResolver.Context(locationName: locationName, hasSharedVolumes: hasSharedVolumes)
        )
    }
}

/// The search of one tab (SRCH-007, SRCH-028, SRCH-030, SRCH-107, SEARCH-G010).
///
/// Each tab owns its query, scope, options, results, selection and scroll position. The first
/// live results push one `Location.search` history entry; later edits of the same search replace
/// it, so keystrokes never add entries; clearing the box before the search was committed removes
/// the entry again. Refinements that extend the previous query with AND filter the settled
/// results in memory at once and re-run in the background (SRCH-107). Close Search returns to the
/// searched location with its view state (Back), so Forward shows the results again.
@Observable
public final class SearchSession {
    /// The delay after which live results count as committed (SRCH-007: 2 s).
    public static let liveCommitDelay: TimeInterval = 2

    /// The current request (also while typing).
    public private(set) var request: SearchRequest?
    /// The query text as typed.
    public private(set) var queryText = ""
    /// The scope of the current search.
    public private(set) var scope: SearchScope?
    /// Whether the search was committed (↩ or live results for 2 s).
    public private(set) var isCommitted = false
    /// The scope the next search starts in (Find in This Mac, Find in Folder with an empty
    /// field, SEARCH-G004); ``search(_:scope:rememberScope:commit:)`` uses it once, and it is
    /// dropped when the tab navigates elsewhere.
    public private(set) var presetScope: SearchScope?
    /// The tab.
    @ObservationIgnored public weak var tab: TabModel?

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var commitWork: ScheduledWork?
    @ObservationIgnored private var pushedEntry = false
    @ObservationIgnored private var presetLocation: Location?
    @ObservationIgnored private var highlighterState: (request: SearchRequest, highlighter: SearchHighlighter)?
    @ObservationIgnored private var snippetTasks: [ItemID: Task<ContentSnippet?, Never>] = [:]
    @ObservationIgnored private var snippetCache: [ItemID: SnippetEntry] = [:]
    @ObservationIgnored private var resultSnapshots: [(key: String, items: [FileItem])] = []
    @ObservationIgnored let announcer: SearchAnnouncements

    /// How many searches the tab keeps the results of (SRCH-007: the last 5 search entries).
    static let snapshotLimit = 5
    /// Larger result lists are not kept (they re-run like a new search; memory budget, VIEWS-G281).
    static let snapshotItemLimit = 10_000

    init(app: AppModel) {
        self.app = app
        announcer = SearchAnnouncements(app: app)
    }

    /// The run of the shown search.
    public var run: SearchRun? {
        guard case .search(let request) = tab?.location else { return nil }
        return app.searchProvider.run(for: request)
    }

    /// Whether results are being gathered: a search that settled is no longer running while
    /// its live updates continue (the view leaves "Searching…", Refresh replaces Stop; GATE-R7).
    public var isRunning: Bool {
        guard let run else { return false }
        return run.isRunning && !run.isSettled
    }

    /// "Matched in: Name, Contents" for a result of the shown search (the details pane line,
    /// SRCH-099); `nil` outside search results.
    public func matchedInText(for item: FileItem) -> String? { run?.matchedInText(for: item.id) }

    /// The search backends the shown search used, once it settled (the status bar, SRCH-099).
    public var sourceStatusText: String? { run?.sourceStatusText }

    /// Whether the tab shows search results.
    public var isActive: Bool {
        if case .search = tab?.location { return true }
        return false
    }

    /// The raw Spotlight query of a shown Finder smart folder (SRCH-091): the search box shows
    /// it read-only, because it has no AQS equivalent; `nil` for every other search.
    public var rawSpotlightQuery: String? {
        guard case .search(let request) = tab?.location else { return nil }
        return request.rawSpotlightQuery
    }

    /// Whether the search box may be edited (false while a Finder smart folder is shown; typing
    /// there would start a new AQS search in the same scope).
    public var isQueryEditable: Bool { rawSpotlightQuery == nil }

    /// The placeholder of the search field: "Search Documents", "Search “Red”" (SEARCH-G010);
    /// with a preset scope the preset's ("Search This Mac").
    public var placeholder: String {
        guard let tab else { return "" }
        if let presetScope, !isActive {
            let base = baseLocation(of: tab)
            let context = SearchScopeResolver.Context(locationName: title(of: presetScope.location, in: tab), hasSharedVolumes: app.hasSharedVolumes)
            return SearchScopeResolver.resolution(for: presetScope, at: base, context: context).placeholder
        }
        let resolution = initialResolution(for: tab)
        return resolution.placeholder
    }

    /// Presets the scope of the next search of this tab (Find in This Mac, Find in Folder with no
    /// typed query, SEARCH-G004); `remember` stores the scope kind as the previous scope
    /// (SEARCH-G002) like an explicit scope-bar choice. `nil` clears the preset.
    public func presetNextScope(_ scope: SearchScope?, remember kind: SearchScopeResolver.ScopeKind? = nil) {
        presetScope = scope
        presetLocation = scope == nil ? nil : tab?.location
        if let kind, scope != nil { app.searchScopeMemory.remember(kind) }
    }

    /// The preset scope when the tab still shows the location it was preset at.
    private var effectivePresetScope: SearchScope? {
        guard let presetScope, let tab, let presetLocation, tab.location.isSameLocation(as: presetLocation) else { return nil }
        return presetScope
    }

    /// Restores a stored request (session restore).
    func restore(request: SearchRequest?) {
        self.request = request
        queryText = request?.query ?? ""
        scope = request.map(SearchScope.init)
        isCommitted = request != nil
    }

    /// Follows the location the tab committed: Back, Forward and the history menus return to
    /// earlier searches with their own query and scope (a later Search Again In or refinement
    /// starts from that search); a location that is not a search clears the box (like Windows,
    /// where Back from the results shows the folder with an empty search box). The session's own
    /// navigations commit the request it set already and change nothing.
    func follow(_ location: Location) {
        guard case .search(let shown) = location else {
            guard request != nil || !queryText.isEmpty else { return }
            commitWork?.cancel()
            commitWork = nil
            request = nil
            queryText = ""
            scope = nil
            isCommitted = false
            pushedEntry = false
            naturalLanguageQuery = nil
            return
        }
        guard shown != request else { return }
        commitWork?.cancel()
        commitWork = nil
        request = shown
        queryText = shown.query
        scope = SearchScope(shown)
        isCommitted = true
        pushedEntry = false
    }

    // MARK: Result snapshots (SRCH-007)

    /// Keeps the results of a search the tab leaves, so Back or Forward to it shows them at once
    /// (the search runs again behind them and replaces them when it settled). The last
    /// ``snapshotLimit`` searches are kept; connector results are web links and are not kept.
    func rememberResults(of model: DirectoryModel) {
        guard case .search(let request) = model.location, request.connector == nil, model.hasDeliveredBatch else { return }
        guard !model.table.isEmpty, model.table.count <= Self.snapshotItemLimit else { return }
        let items = model.table.items
        let key = model.location.identityKey
        resultSnapshots.removeAll { $0.key == key }
        resultSnapshots.append((key, items))
        if resultSnapshots.count > Self.snapshotLimit { resultSnapshots.removeFirst(resultSnapshots.count - Self.snapshotLimit) }
    }

    /// Seeds a search the tab returns to with its kept results (no model of it is alive).
    func seedRememberedResults(for target: Location) {
        guard case .search(let request) = target, app.directoryModels.existingModel(for: target) == nil,
              let snapshot = resultSnapshots.last(where: { $0.key == target.identityKey }) else { return }
        app.searchProvider.seed(snapshot.items, for: request)
    }

    /// The searches whose results the tab keeps (tests).
    var rememberedResultCount: Int { resultSnapshots.count }

    private func initialResolution(for tab: TabModel) -> SearchScopeResolver.Resolution {
        let base = baseLocation(of: tab)
        return app.searchScopeMemory.initialScope(at: base, locationName: title(of: base, in: tab), hasSharedVolumes: app.hasSharedVolumes)
    }

    /// The title of a location for the search box: the tab's own title facts when it is the
    /// tab's location (the placeholder is read on every tab switch, and building a breadcrumb
    /// for it each time showed in the chrome profile, TABS-G16), else the title provider's.
    private func title(of location: Location, in tab: TabModel) -> String {
        // A search inside a disk space analysis searches the folder: "Search Movies".
        if case .storage(let view) = location { return app.displayName(ofFolder: view.folder) }
        if location.isSameLocation(as: tab.location), tab.titleLanguage == LocalizationOverride.effectiveLanguage { return tab.titleInfo.baseTitle }
        return app.titles.info(for: location, cachedTitle: nil).baseTitle
    }

    /// The name of the folder a new search starts in.
    var baseTitle: String {
        tab.map { title(of: baseLocation(of: $0), in: $0) } ?? ""
    }

    private func baseLocation(of tab: TabModel) -> Location {
        if case .search(let current) = tab.location { return current.scope }
        return tab.location
    }

    // MARK: Searching

    // MARK: Natural language (SRCH-065)

    /// Whether natural-language search can be offered on this Mac (the setting and the sparkle
    /// toggle are hidden otherwise).
    public var isNaturalLanguageAvailable: Bool { app.services.naturalLanguage?.isAvailable ?? false }

    /// Whether queries are read as natural language (`search.naturalLanguage`, the sparkle
    /// toggle of the search field) and can be.
    public var readsNaturalLanguage: Bool { isNaturalLanguageAvailable && app.settings[AppSettings.Keys.searchNaturalLanguage] }

    /// The query the user typed before its AQS translation replaced it ("pdfs from last week"),
    /// `nil` when the shown query was not translated.
    public private(set) var naturalLanguageQuery: String?

    /// Runs a natural-language query (↩ with ``readsNaturalLanguage``): the AQS translation
    /// replaces ``queryText`` — the field shows it, editable — and then runs as a normal search; a
    /// failed translation runs the literal text.
    private func searchNaturalLanguage(_ text: String, scope explicitScope: SearchScope?, rememberScope: SearchScopeResolver.ScopeKind?) async {
        guard let translator = app.services.naturalLanguage else { return }
        let translation = await translator.translate(text, language: .current)
        naturalLanguageQuery = translation.usedModel ? text : nil
        queryText = translation.aqs
        await runSearch(translation.aqs, scope: explicitScope, rememberScope: rememberScope, commit: true)
    }

    /// Runs `text` (typing with `search.resultsWhileTyping`, or ↩ with `commit`). While
    /// natural-language search is on, typing only edits the query and ↩ translates it first
    /// (SRCH-065).
    ///
    /// - Parameters:
    ///   - text: the AQS query.
    ///   - scope: an explicit scope (scope bar); `nil` keeps the current or the initial scope.
    ///   - rememberScope: the scope was chosen explicitly (SEARCH-G002 memory).
    ///   - commit: ↩ was pressed; the search is recorded in the search history.
    public func search(_ text: String, scope explicitScope: SearchScope? = nil, rememberScope: SearchScopeResolver.ScopeKind? = nil, commit: Bool) async {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            naturalLanguageQuery = nil
            await close()
            return
        }
        if readsNaturalLanguage, request?.connector == nil {
            guard commit else {
                queryText = trimmed
                return
            }
            // A translated query that the user edits runs as AQS when ↩ is pressed again.
            if naturalLanguageQuery == nil || !isActive {
                await searchNaturalLanguage(trimmed, scope: explicitScope, rememberScope: rememberScope)
                return
            }
        }
        await runSearch(trimmed, scope: explicitScope, rememberScope: rememberScope, commit: commit)
    }

    private func runSearch(_ trimmed: String, scope explicitScope: SearchScope?, rememberScope: SearchScopeResolver.ScopeKind?, commit: Bool) async {
        guard let tab else { return }
        if let rememberScope { app.searchScopeMemory.remember(rememberScope) }
        let scope = explicitScope ?? self.scope ?? effectivePresetScope ?? initialResolution(for: tab).scope
        presetScope = nil
        presetLocation = nil
        var options = request?.options ?? SearchOptions(includesSubfolders: scope.includesSubfolders)
        options.includesSubfolders = scope.includesSubfolders
        var newRequest = scope.request(query: trimmed, options: options)
        // A new query in a connector's results asks the same connector (SRCH-094).
        if explicitScope == nil, isActive, let connector = request?.connector {
            newRequest = SearchRequest.connectorSearch(query: trimmed, connector: connector)
        }
        let previous = request
        queryText = trimmed
        self.scope = scope
        request = newRequest
        announcer.searchStarted(tab: tab, scopeName: app.titles.info(for: scope.location, cachedTitle: nil).baseTitle)
        if case .search(let shown) = tab.location {
            if let previous, SearchScope(previous) == scope, let run = app.searchProvider.run(for: shown), run.isSettled,
               isConjunctiveExtension(newRequest, of: previous) {
                app.searchProvider.seed(refined(tab.contents.snapshot.items, request: newRequest), for: newRequest)
            }
            _ = await tab.replaceLocation(with: .search(newRequest), viewState: .empty, origin: .user)
        } else {
            // Typing in a tag view filters its items at once; the query inside the tag runs
            // behind them (SEARCH-G010).
            if case .tag = tab.location, scope.location.isSameLocation(as: tab.location), newRequest.connector == nil,
               tab.directory?.hasDeliveredBatch == true {
                app.searchProvider.seed(refined(tab.contents.snapshot.items, request: newRequest), for: newRequest)
            }
            pushedEntry = true
            isCommitted = false
            _ = await tab.navigate(to: .search(newRequest), origin: .user)
        }
        if commit {
            commitNow()
        } else if !isCommitted {
            commitWork?.cancel()
            commitWork = app.scheduler.schedule(after: Self.liveCommitDelay) { [weak self] in self?.commitNow() }
        }
    }

    private func isConjunctiveExtension(_ new: SearchRequest, of old: SearchRequest) -> Bool {
        let newQuery = app.services.search.parse(new.query)
        let oldQuery = app.services.search.parse(old.query)
        return newQuery.isConjunctiveExtension(of: oldQuery)
    }

    private func refined(_ items: [FileItem], request: SearchRequest) -> [FileItem] {
        let matcher = app.services.search.matcher(for: request, settings: SearchSettings(app.settings), query: nil)
        return items.filter { matcher.hit(for: $0, source: .crawler) != nil }
    }

    private func commitNow() {
        commitWork?.cancel()
        commitWork = nil
        guard !isCommitted, let request else { return }
        isCommitted = true
        pushedEntry = false
        _ = app.stores.searchHistory.record(request.query)
    }

    /// Changes the scope (scope bar, Search Again In): the search re-runs. With
    /// `pushesHistoryEntry` (Search Again In, SRCH-013) the new scope is a new Back entry, so Back
    /// returns to the results of the previous scope; otherwise (the scope bar) the entry is
    /// replaced.
    public func changeScope(_ newScope: SearchScope, remember kind: SearchScopeResolver.ScopeKind? = nil, pushesHistoryEntry: Bool = false) async {
        guard pushesHistoryEntry, let tab, case .search = tab.location, !queryText.isEmpty else {
            scope = newScope
            await search(queryText, scope: newScope, rememberScope: kind, commit: isCommitted)
            return
        }
        if let kind { app.searchScopeMemory.remember(kind) }
        var options = request?.options ?? SearchOptions(includesSubfolders: newScope.includesSubfolders)
        options.includesSubfolders = newScope.includesSubfolders
        let newRequest = newScope.request(query: queryText, options: options)
        scope = newScope
        request = newRequest
        announcer.searchStarted(tab: tab, scopeName: app.titles.info(for: newScope.location, cachedTitle: nil).baseTitle)
        // The search was committed with the previous scope; the new entry is committed at once.
        commitWork?.cancel()
        commitWork = nil
        isCommitted = true
        pushedEntry = false
        _ = await tab.navigate(to: .search(newRequest), origin: .user)
    }

    /// Search Again In ▸ <connector> (SRCH-094): the query runs through a search connector as
    /// a new Back entry (Back returns to the file results). Only this sends the query to the
    /// connector's server.
    public func runConnector(_ connector: SearchConnector) async {
        guard let tab, case .search = tab.location, !queryText.isEmpty else { return }
        let newRequest = SearchRequest.connectorSearch(query: queryText, connector: connector)
        scope = SearchScope(newRequest)
        request = newRequest
        announcer.searchStarted(tab: tab, scopeName: connector.shortName)
        commitWork?.cancel()
        commitWork = nil
        isCommitted = true
        pushedEntry = false
        _ = await tab.navigate(to: .search(newRequest), origin: .user)
    }

    /// The connector whose results are shown, `nil` for file searches (SRCH-094).
    public var connector: SearchConnector? {
        guard case .search(let request) = tab?.location else { return nil }
        return request.connector
    }

    /// Changes the options (Search Options ▾): the search re-runs.
    public func changeOptions(_ change: (inout SearchOptions) -> Void) async {
        guard var request else { return }
        change(&request.options)
        self.request = request
        guard let tab, case .search = tab.location else { return }
        _ = await tab.replaceLocation(with: .search(request), viewState: .empty, origin: .user)
    }

    /// ⌘R, F5, [Search Again]: re-runs the search (SRCH-028), also after its results were
    /// cleared to free memory (VIEWS-G281).
    public func rerun() {
        if case .searchResultsCleared? = tab?.placeholder {
            tab?.searchAgainAfterClearing()
            return
        }
        tab?.directory?.reload(invalidatingCaches: false)
    }

    /// ⌘., ⎋: stops gathering; the results stay.
    public func stop() {
        tab?.directory?.stopLoading()
    }

    /// Close Search (SRCH-030): cancels the queries and returns to the searched location with
    /// its view state (Back); Forward returns to the results. A search that was never committed
    /// leaves no history entry.
    public func close(returningToScope: Bool = true) async {
        commitWork?.cancel()
        commitWork = nil
        let wasCommitted = isCommitted
        request = nil
        queryText = ""
        scope = nil
        isCommitted = false
        guard returningToScope, let tab, case .search = tab.location else { return }
        tab.directory?.stopLoading()
        if pushedEntry, !wasCommitted {
            pushedEntry = false
            await tab.dropUncommittedSearchEntry()
        } else if let origin = Self.searchedEntry(in: tab.history) {
            // Search Again In added entries for other scopes (SRCH-013): Close Search returns to
            // the searched location, not to the previous scope's results.
            _ = await tab.jump(toEntry: origin.id)
        } else {
            _ = await tab.goBack()
        }
    }

    /// The entry Close Search returns to when more than one search entry precedes the current
    /// one: the newest Back entry before the trailing run of search entries; `nil` when the
    /// previous entry is not a search (a plain Back does it).
    nonisolated static func searchedEntry(in history: NavigationHistory) -> NavigationHistory.Entry? {
        var skipped = 0
        for entry in history.back.reversed() {
            if case .search = entry.location {
                skipped += 1
                continue
            }
            return skipped > 0 ? entry : nil
        }
        return nil
    }

    // MARK: Hit highlighting (SRCH-024)

    /// Whether the shown results highlight their hits (`search.highlightMatches`, default on).
    public var highlightsMatches: Bool {
        isActive && app.settings[AppSettings.Keys.searchHighlightMatches]
    }

    /// The highlighter of the shown search, built with the engine's parse and matching options
    /// (`nil` while no search is shown).
    public var highlighter: SearchHighlighter? {
        guard case .search(let request) = tab?.location else { return nil }
        if let state = highlighterState, state.request == request { return state.highlighter }
        let highlighter = SearchHighlighter(request: request, runner: app.services.search, settings: app.settings)
        highlighterState = (request, highlighter)
        cancelSnippets()
        snippetCache.removeAll()
        return highlighter
    }

    /// The ranges of the matched name terms in a result's displayed name (every layout
    /// highlights them in the Name cell); empty when highlighting is off.
    public func highlightRanges(in displayName: String) -> [Range<String.Index>] {
        guard highlightsMatches, let highlighter else { return [] }
        return highlighter.nameRanges(in: displayName)
    }

    /// Increments whenever a snippet arrives (views redraw the row of ``snippetItemID``).
    public private(set) var snippetRevision = 0
    /// The item whose snippet arrived last.
    @ObservationIgnored public private(set) var snippetItemID: ItemID?

    /// The snippet of a result when it was extracted already (no work).
    public func cachedSnippet(for item: FileItem) -> ContentSnippet? {
        guard highlightsMatches, highlighter?.hasSnippets == true, let entry = snippetCache[item.id], entry.modified == item.dateModified else {
            return nil
        }
        return entry.snippet
    }

    /// The content snippet of a visible result (the Content layout's snippet line): extracted
    /// once per file version off the main actor, only while highlighting is on and the search
    /// has content terms; `nil` for folders, unsupported formats and files without a hit.
    public func snippet(for item: FileItem) async -> ContentSnippet? {
        guard highlightsMatches, let highlighter, highlighter.hasSnippets, let extractor = app.services.snippets,
              !item.isFolderLike || item.kind == .package else { return nil }
        if let entry = snippetCache[item.id], entry.modified == item.dateModified { return entry.snippet }
        if let running = snippetTasks[item.id] { return await running.value }
        let settings = SearchSettings(app.settings)
        let needles = highlighter.contentNeedles
        let request = highlighterState?.request
        let task = Task { await extractor.snippet(of: item, needles: needles, settings: settings) }
        snippetTasks[item.id] = task
        let snippet = await task.value
        if snippetTasks[item.id] == task { snippetTasks[item.id] = nil }
        guard !task.isCancelled, highlighterState?.request == request else { return nil }
        if snippetCache.count >= Self.snippetCacheLimit { snippetCache.removeAll() }
        snippetCache[item.id] = SnippetEntry(modified: item.dateModified, snippet: snippet)
        snippetItemID = item.id
        snippetRevision += 1
        return snippet
    }

    /// The results visible now: extractions of every other row are cancelled (snippets are
    /// made for visible rows only and stop when rows scroll out).
    public func setVisibleSnippetItems(_ ids: Set<ItemID>) {
        for (id, task) in snippetTasks where !ids.contains(id) {
            task.cancel()
            snippetTasks[id] = nil
        }
    }

    /// The number of snippet extractions running (diagnostics and tests).
    public var runningSnippetCount: Int { snippetTasks.count }

    /// The snippets kept per search.
    static let snippetCacheLimit = 1_000

    private struct SnippetEntry {
        var modified: Date?
        var snippet: ContentSnippet?
    }

    private func cancelSnippets() {
        for task in snippetTasks.values { task.cancel() }
        snippetTasks.removeAll()
    }

    /// Ends the session when the tab closes.
    func teardown() {
        commitWork?.cancel()
        commitWork = nil
        cancelSnippets()
        snippetCache.removeAll()
    }

    /// The tab's tier changed (TABS-G12).
    func setActivity(_ tier: TabActivityTier) {
        announcer.tierChanged(tier)
    }
}

/// The search announcements of a tab (A11Y-G023): nothing per keystroke; "Searching <folder>"
/// when a search still runs after 1 s; "23 results" (or the no-results text) when it settles;
/// later live additions coalesced as "2 more results".
public final class SearchAnnouncements {
    /// The delay of the "Searching" announcement.
    public static let progressDelay: TimeInterval = 1

    private let app: AppModel
    private var progressWork: ScheduledWork?
    private var settledCount: Int?
    private var observation: ObserverToken?
    private var isForeground = true

    init(app: AppModel) {
        self.app = app
    }

    /// "23 results" / "1 result".
    public nonisolated static func resultsText(count: Int) -> String {
        count == 0 ? noResultsText : loc("accessibility.search.results \(count)")
    }

    /// "No items match your search." (the VIEW-201 empty state uses the same key).
    public nonisolated static var noResultsText: String { loc("search.noResults") }

    /// "2 more results".
    public nonisolated static func moreResultsText(count: Int) -> String { loc("accessibility.search.moreResults \(count)") }

    /// "Searching Documents".
    public nonisolated static func searchingText(scopeName: String) -> String { loc("accessibility.search.searching \(scopeName)") }

    func tierChanged(_ tier: TabActivityTier) {
        isForeground = tier == .foreground
    }

    func searchStarted(tab: TabModel, scopeName: String) {
        progressWork?.cancel()
        settledCount = nil
        observation?.cancel()
        progressWork = app.scheduler.schedule(after: Self.progressDelay) { [weak self, weak tab] in
            guard let self, let tab, tab.search.isRunning, !(tab.search.run?.isSettled ?? false) else { return }
            self.post(Self.searchingText(scopeName: scopeName), tab: tab, priority: .low)
        }
        observeSettling(tab: tab)
    }

    private func observeSettling(tab: TabModel) {
        observation = tab.contents.addObserver { [weak self, weak tab] change in
            guard let self, let tab, let run = tab.search.run else { return }
            if run.isSettled, self.settledCount == nil {
                self.progressWork?.cancel()
                self.settledCount = change.current.counts.visible
                self.post(Self.resultsText(count: change.current.counts.visible), tab: tab, priority: .medium)
            } else if let settled = self.settledCount, change.cause == .itemsChanged, !change.addedIDs.isEmpty {
                let added = change.current.counts.visible - settled
                guard added > 0 else { return }
                self.settledCount = change.current.counts.visible
                self.post(Self.moreResultsText(count: added), tab: tab, priority: .low)
            }
        }
    }

    private func post(_ text: String, tab: TabModel, priority: AnnouncementPriority) {
        guard isForeground, let window = tab.window else { return }
        app.announcements.announce(Announcement(category: .search, key: tab.id.uuidString, text: text, priority: priority,
                                                scope: .tab(windowID: window.id, tabID: tab.id)))
    }
}
