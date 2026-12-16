import ExplorerCore
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// SEARCH-G004 (preset scopes), SRCH-013 (Search Again In adds a Back entry), SRCH-024 (hit
/// highlighting and snippets) and OPS-G034 (item-list tabs).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct SearchAdditionsTests {
    private func setup(settings: [String: SettingValue] = [:]) async throws -> (ModelFixture, TabModel) {
        let fixture = try await ModelFixture.make(settings: settings)
        fixture.files(["report.pdf", "report-final.pdf", "notes.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        fixture.app.keyWindowID = window.id
        return (fixture, try #require(window.activeTab))
    }

    private func scope(of tab: TabModel) -> Location? {
        if case .search(let request) = tab.location { return request.scope }
        return nil
    }

    // MARK: SEARCH-G004

    @Test func aPresetScopeIsUsedByTheNextSearchOnly() async throws {
        let (fixture, tab) = try await setup()
        let thisMac = SearchScope(location: .thisMac)
        tab.search.presetNextScope(thisMac)
        #expect(tab.search.presetScope == thisMac)
        LocalizationOverride.withLanguage("en") { #expect(tab.search.placeholder.contains("This Mac")) }
        await tab.search.search("report", commit: true)
        #expect(scope(of: tab) == .thisMac)
        #expect(tab.search.presetScope == nil, "the preset is used once")
        await tab.search.close()
        await tab.search.search("notes", commit: true)
        #expect(scope(of: tab)?.isSameLocation(as: fixture.location("Documents")) == true)
    }

    @Test func aPresetScopeIsDroppedWhenTheTabNavigatesAway() async throws {
        let (fixture, tab) = try await setup()
        tab.search.presetNextScope(SearchScope(location: .thisMac))
        _ = await tab.navigate(to: fixture.location("Downloads"), origin: .user)
        await tab.search.search("report", commit: true)
        #expect(scope(of: tab)?.isSameLocation(as: fixture.location("Downloads")) == true)
        tab.search.presetNextScope(nil)
        #expect(tab.search.presetScope == nil)
    }

    // MARK: SRCH-013

    @Test func searchAgainInAddsABackEntryAndCloseSearchReturnsToTheFolder() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        let backBefore = tab.history.back.count
        await tab.search.changeScope(SearchScope(location: .thisMac), pushesHistoryEntry: true)
        #expect(scope(of: tab) == .thisMac)
        #expect(tab.history.back.count == backBefore + 1, "Back returns to the results of the previous scope")
        #expect(tab.search.isCommitted)
        _ = await tab.goBack()
        #expect(scope(of: tab)?.isSameLocation(as: fixture.location("Documents")) == true)
        _ = await tab.goForward()
        await tab.search.close()
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")), "Close Search skips the earlier scopes")
    }

    @Test func theScopeBarStillReplacesTheEntry() async throws {
        let (_, tab) = try await setup()
        await tab.search.search("report", commit: true)
        let backBefore = tab.history.back.count
        await tab.search.changeScope(SearchScope(location: .thisMac))
        #expect(tab.history.back.count == backBefore)
    }

    @Test func theSearchedEntryIsFoundBehindSeveralSearches() {
        var history = NavigationHistory(location: .home)
        let folder = Location.folderLocation(URL(filePath: "/data", directoryHint: .isDirectory))
        _ = history.push(folder)
        _ = history.push(.search(SearchRequest(query: "a", scope: folder)))
        #expect(SearchSession.searchedEntry(in: history) == nil, "one search: a plain Back")
        _ = history.push(.search(SearchRequest(query: "a", scope: .thisMac)))
        #expect(SearchSession.searchedEntry(in: history)?.location == folder)
    }

    // MARK: SRCH-024

    @Test func namesAreHighlightedWithTheSearchTerms() async throws {
        let (_, tab) = try await setup()
        #expect(tab.search.highlightRanges(in: "report.pdf").isEmpty, "no search, no highlighting")
        await tab.search.search("report", commit: true)
        #expect(tab.search.highlightsMatches)
        let name = "Final report.pdf"
        let ranges = tab.search.highlightRanges(in: name)
        #expect(ranges.map { String(name[$0]) } == ["report"])
    }

    @Test func highlightingFollowsTheSetting() async throws {
        let (_, tab) = try await setup(settings: [AppSettings.Keys.searchHighlightMatches.name: .bool(false)])
        await tab.search.search("report", commit: true)
        #expect(!tab.search.highlightsMatches)
        #expect(tab.search.highlightRanges(in: "report.pdf").isEmpty)
    }

    @Test func theHighlighterCollectsContentNeedles() {
        let parser = AQSParser(language: .english, locale: Locale(identifier: "en_US"))
        let terms = SearchHighlighter(query: parser.parse("budget -draft"), options: AQSEvaluator.Options(), matchesContentsForTerms: true)
        #expect(terms.contentNeedles == ["budget"], "negated terms are no needles")
        let names = SearchHighlighter(query: parser.parse("budget"), options: AQSEvaluator.Options(), matchesContentsForTerms: false)
        #expect(!names.hasSnippets, "name-only searches have no snippets")
        let content = SearchHighlighter(query: parser.parse("content:\"annual plan\" kind:document"), options: AQSEvaluator.Options(),
                                        matchesContentsForTerms: false)
        #expect(content.contentNeedles == ["annual plan"])
    }

    @Test func snippetsSurroundTheFirstHit() throws {
        let text = String(repeating: "lorem ipsum ", count: 20) + "The annual Budget was approved.\n\nNext  paragraph " + String(repeating: "dolor ", count: 40)
        let snippet = try #require(ContentSnippet.make(from: text, needles: ["budget"], radius: 20))
        #expect(snippet.text.hasPrefix("…") && snippet.text.hasSuffix("…"))
        #expect(!snippet.text.contains("\n") && !snippet.text.contains("  "), "whitespace is collapsed")
        #expect(snippet.highlights.map { String(snippet.text[$0]) } == ["Budget"])
        #expect(snippet.highlightNSRanges.count == 1)
        #expect(ContentSnippet.make(from: "Budget at the start", needles: ["budget"])?.text == "Budget at the start")
        #expect(ContentSnippet.make(from: "nothing here", needles: ["budget"]) == nil)
        #expect(ContentSnippet.make(from: "Crème brûlée", needles: ["creme"])?.highlights.count == 1, "diacritics are ignored")
        #expect(ContentSnippet.make(from: "Crème brûlée", needles: ["creme"], distinguishesDiacritics: true) == nil)
    }

    @Test func snippetsAreExtractedOnceForVisibleRows() async throws {
        let (fixture, tab) = try await setup()
        let report = FileItem.file(fixture.home + "/Documents/report.pdf", modified: Date(timeIntervalSince1970: 1))
        fixture.fakes.snippets.setContents("Plan for the budget of next year", forFile: report.url.modelPath)
        await tab.search.search("content:budget", commit: true)
        #expect(tab.search.highlighter?.hasSnippets == true)
        #expect(tab.search.cachedSnippet(for: report) == nil)
        let revision = tab.search.snippetRevision
        let snippet = try #require(await tab.search.snippet(for: report))
        #expect(snippet.highlights.map { String(snippet.text[$0]) } == ["budget"])
        #expect(tab.search.snippetRevision == revision + 1)
        #expect(tab.search.snippetItemID == report.id)
        #expect(tab.search.cachedSnippet(for: report) == snippet)
        _ = await tab.search.snippet(for: report)
        #expect(fixture.fakes.snippets.requestedPaths == [report.url.modelPath], "a file version is extracted once")
        var changed = report
        changed.dateModified = Date(timeIntervalSince1970: 2)
        #expect(tab.search.cachedSnippet(for: changed) == nil, "a new version is extracted again")
        #expect(await tab.search.snippet(for: FileItem.folder(fixture.home + "/Documents/Sub")) == nil, "folders have no snippet")
        tab.search.setVisibleSnippetItems([])
        #expect(tab.search.runningSnippetCount == 0)
    }

    @Test func nameSearchesHaveNoSnippets() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        #expect(await tab.search.snippet(for: FileItem.file(fixture.home + "/Documents/report.pdf")) == nil)
        #expect(fixture.fakes.snippets.requestedPaths.isEmpty)
    }

    // MARK: OPS-G034

    @Test func itemListQueriesMatchExactlyTheirPaths() throws {
        let urls = [URL(filePath: "/data/A/one.txt"), URL(filePath: "/data/B/Quote \"x\".txt"), URL(filePath: "/data/A/one.txt")]
        let query = ItemListSearch.query(for: urls)
        #expect(query == "path:=\"/data/A/one.txt\" OR path:=\"/data/B/Quote \"\"x\"\".txt\"")
        #expect(ItemListSearch.commonFolder(of: urls).modelPath == "/data")
        #expect(ItemListSearch.commonFolder(of: [URL(filePath: "/data/A/one.txt")]).modelPath == "/data/A")
        #expect(ItemListSearch.commonFolder(of: [URL(filePath: "/a/x"), URL(filePath: "/b/y")]).modelPath == "/")
        let parsed = AQSParser(language: .english, locale: Locale(identifier: "en_US")).parse(query)
        let evaluator = AQSEvaluator(query: parsed)
        #expect(evaluator.matches(FileItem.file("/data/A/one.txt")))
        #expect(evaluator.matches(FileItem.file("/data/B/Quote \"x\".txt")))
        #expect(!evaluator.matches(FileItem.file("/data/A/one.txt.bak")))
        #expect(!evaluator.matches(FileItem.file("/data/A/two.txt")))
        let request = ItemListSearch.request(for: urls)
        #expect(request.options.includesHiddenItems && request.options.includesSystemFiles && request.options.includesSubfolders)
    }

    @Test func showItemsOpensASearchTabOfTheItemsThatStillExist() async throws {
        let (fixture, tab) = try await setup()
        let window = try #require(tab.window)
        fixture.files(["c.txt"], in: "Downloads")
        let urls = [fixture.url("Documents/notes.txt"), fixture.url("Downloads/c.txt"), fixture.url("Downloads/gone.txt")]
        let shown = try #require(await fixture.app.showItems(urls, in: window))
        #expect(window.activeTab === shown)
        guard case .search(let request) = shown.location else {
            Issue.record("expected a search tab")
            return
        }
        #expect(request.scope.isSameLocation(as: .folderLocation(URL(filePath: fixture.home, directoryHint: .isDirectory))))
        #expect(!request.query.contains("gone.txt"), "items that no longer exist are left out")
        #expect(shown.search.queryText == request.query)
        try await eventuallyOnMain("the seeded items show at once") { shown.contents.snapshot.count == 2 }
        #expect(await fixture.app.showItems([fixture.url("Documents/missing.txt")], in: window) == nil)
    }
}
