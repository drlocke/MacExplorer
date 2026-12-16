import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSearch

/// The search box drop-down data: file suggestions (SRCH-088), tag suggestions (SEARCH-G017) and
/// the filtered recent searches (SRCH-084).
@Suite(.timeLimit(.minutes(3)))
struct SuggestionProviderTests {
    let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)

    func result(_ path: String, hidden: Bool = false, folder: Bool = false) -> SpotlightResult {
        var attributes: [String: SpotlightValue] = ["kMDItemFSName": .string((path as NSString).lastPathComponent)]
        if hidden { attributes["kMDItemFSInvisible"] = .number(1) }
        if folder { attributes["kMDItemContentTypeTree"] = .strings(["public.folder", "public.directory", "public.item"]) }
        return SpotlightResult(url: URL(fileURLWithPath: path, isDirectory: folder), attributes: attributes)
    }

    func provider(_ runner: FakeSpotlightRunner, cacheLifetime: Duration = .seconds(60)) -> SuggestionProvider {
        SuggestionProvider(spotlight: runner, homeDirectory: home, tagCacheLifetime: cacheLifetime)
    }

    // MARK: - File suggestions (SRCH-088)

    @Test func fileRequestMatchesWordPrefixesNewestUseFirst() {
        let request = SuggestionProvider.fileRequest(for: "rep", scopes: [.folder(home)], settings: SearchSettings(), limit: 24)
        // No kMDItemFSInvisible clause (the index cannot answer it); hidden results are filtered.
        #expect(request.predicate == .queryString(#"(kMDItemFSName == "rep*"cdw || kMDItemDisplayName == "rep*"cdw)"#))
        #expect(request.sortAttribute == "kMDItemLastUsedDate")
        #expect(!request.sortAscending)
        #expect(request.limit == 24)
        #expect(request.scopes == [.folder(home)])
        #expect(!request.isLive)
        #expect(request.predicate.makePredicate() != nil)
    }

    @Test func fileRequestFollowsDiacriticsHiddenItemsAndColonNames() {
        var settings = SearchSettings()
        settings.distinguishesDiacritics = true
        settings.showsHiddenItems = true
        let request = SuggestionProvider.fileRequest(for: "AC/", scopes: [.localComputer], settings: settings, limit: 8)
        // NAV-G006: the display "/" is ":" in kMDItemFSName; no invisibility clause with hidden items shown.
        #expect(request.predicate == .queryString(#"(kMDItemFSName == "AC:*"cw || kMDItemDisplayName == "AC/*"cw)"#))
        let quoted = SuggestionProvider.fileRequest(for: #"say "hi"#, scopes: [.localComputer], settings: SearchSettings(), limit: 8)
        #expect(quoted.predicate.makePredicate() != nil)
    }

    @Test func indexedScopesListAtMostEightWordPrefixMatchesInSpotlightOrder() async throws {
        var results = (0..<12).map { result("/Users/alex/Documents/report \($0).txt") }
        results.insert(result("/Users/alex/Documents/myreport.txt"), at: 3)
        results.insert(result("/Users/alex/Documents/.report-hidden.txt"), at: 0)
        results.insert(result("/Users/alex/Documents/flagged report.txt", hidden: true), at: 1)
        results.insert(result("/Users/alex/Reports", folder: true), at: 2)
        let runner = FakeSpotlightRunner(results: results)
        let scope = SearchScope(location: .home)
        let suggestions = await provider(runner).fileSuggestions(for: "rep", scope: scope, settings: SearchSettings(), usesSpotlight: true)
        #expect(suggestions.count == SuggestionProvider.fileLimit)
        #expect(suggestions.map(\.item.name).prefix(3) == ["Reports", "report 0.txt", "report 1.txt"])
        #expect(!suggestions.contains { $0.item.name == "myreport.txt" })
        #expect(!suggestions.contains { $0.item.isHiddenByFlagOrName })
        #expect(suggestions.first?.item.kind == .folder)
        #expect(suggestions.first?.parentPath == "~")
        #expect(suggestions[1].parentPath == "~/Documents")
        let highlight = try #require(suggestions[1].highlightRanges.first)
        #expect(String(suggestions[1].item.displayName[highlight]) == "rep")
        let request = runner.requests.first
        #expect(request?.scopes == [.indexedLocalComputer])
        #expect(request?.limit == SuggestionProvider.fileLimit * 3)
    }

    @Test func folderScopesStayInsideTheirFolder() async {
        let runner = FakeSpotlightRunner(results: [
            result("/Users/alex/Projects/report.txt"), result("/Users/alex/Projects/sub/report plan.txt"), result("/Users/alex/Other/report.txt"),
        ])
        let folder = URL(fileURLWithPath: "/Users/alex/Projects", isDirectory: true)
        let recursive = await provider(runner).fileSuggestions(for: "report", scope: SearchScope(location: .folder(folder)), settings: SearchSettings(), usesSpotlight: true)
        #expect(recursive.map(\.item.url.path) == ["/Users/alex/Projects/report.txt", "/Users/alex/Projects/sub/report plan.txt"])
        #expect(runner.requests.first?.scopes == [.folder(folder)])
        let shallow = await provider(runner).fileSuggestions(
            for: "report", scope: SearchScope(location: .folder(folder), includesSubfolders: false), settings: SearchSettings(), usesSpotlight: true
        )
        #expect(shallow.map(\.item.url.path) == ["/Users/alex/Projects/report.txt"])
    }

    @Test func crawledScopesUseTheLoadedItemsOnly() async {
        let runner = FakeSpotlightRunner(results: [result("/Volumes/NAS/report.txt")])
        let folder = URL(fileURLWithPath: "/Volumes/NAS", isDirectory: true)
        let old = FileItem(url: folder.appending(path: "report old.txt"), kind: .file, dateModified: TestSupport.now.addingTimeInterval(-86_400))
        var recent = FileItem(url: folder.appending(path: "Report new.txt"), kind: .file, dateModified: TestSupport.now.addingTimeInterval(-3 * 86_400))
        recent.dateAccessed = TestSupport.now
        let hidden = FileItem(url: folder.appending(path: ".report.txt"), kind: .file, flags: [.hidden])
        let other = FileItem(url: folder.appending(path: "notes.txt"), kind: .file)
        let suggestions = await provider(runner).fileSuggestions(
            for: "rep", scope: SearchScope(location: .folder(folder)), settings: SearchSettings(), usesSpotlight: false, loadedItems: [old, hidden, other, recent]
        )
        #expect(suggestions.map(\.item.name) == ["Report new.txt", "report old.txt"])
        #expect(suggestions.first?.parentPath == "/Volumes/NAS")
        #expect(runner.requests.isEmpty)
        var shown = SearchSettings()
        shown.showsHiddenItems = true
        let withHidden = await provider(runner).fileSuggestions(
            for: "rep", scope: SearchScope(location: .folder(folder)), settings: shown, usesSpotlight: false, loadedItems: [old, hidden, other, recent]
        )
        #expect(withHidden.count == 3)
    }

    @Test func emptyTextAndZeroLimitsSuggestNothing() async {
        let runner = FakeSpotlightRunner(results: [result("/Users/alex/report.txt")])
        let provider = provider(runner)
        #expect(await provider.fileSuggestions(for: "  ", scope: .thisMac, settings: SearchSettings(), usesSpotlight: true).isEmpty)
        #expect(await provider.fileSuggestions(for: "rep", scope: .thisMac, settings: SearchSettings(), usesSpotlight: true, limit: 0).isEmpty)
        #expect(runner.requests.isEmpty)
        #expect(await provider.tagSuggestions(for: "", registry: [TagRef(name: "Work")]).isEmpty)
    }

    @Test func colonNamesAreSuggestedForSlashAndColonText() async {
        // NAV-G006: `AC:DC.txt` on disk is displayed as `AC/DC.txt`.
        let runner = FakeSpotlightRunner(results: [result("/Users/alex/AC:DC.txt")])
        for text in ["AC/", "AC:"] {
            let suggestions = await provider(runner).fileSuggestions(for: text, scope: .thisMac, settings: SearchSettings(), usesSpotlight: true)
            #expect(suggestions.map(\.item.displayName) == ["AC/DC.txt"], "\(text)")
        }
    }

    @Test func failingSpotlightQueriesSuggestNothing() async {
        let runner = FakeSpotlightRunner { _ in .init(error: ExplorerError(.timeout)) }
        #expect(await provider(runner).fileSuggestions(for: "rep", scope: .thisMac, settings: SearchSettings(), usesSpotlight: true).isEmpty)
    }

    @Test func scopesWithoutSpotlightFallBackToLoadedItems() async {
        let runner = FakeSpotlightRunner(results: [result("/Users/alex/.Trash/report.txt")])
        let loaded = [FileItem(url: URL(fileURLWithPath: "/Users/alex/.Trash/report.txt"), kind: .file)]
        let suggestions = await provider(runner).fileSuggestions(for: "rep", scope: SearchScope(location: .trash), settings: SearchSettings(), usesSpotlight: true, loadedItems: loaded)
        #expect(suggestions.count == 1)
        #expect(runner.requests.isEmpty)
    }

    // MARK: - Tag suggestions (SEARCH-G017)

    @Test func tagsMatchByNameOrColourNameWithCountsMostUsedFirst() async {
        let runner = FakeSpotlightRunner(valueLists: ["kMDItemUserTags": [
            .init(value: "Rot", count: 4), .init(value: "Rosen", count: 9), .init(value: "Projekt X", count: 2), .init(value: "rot", count: 1),
        ]])
        let registry = [TagRef(name: "Rot", color: .red), TagRef(name: "Kunde", color: .red), TagRef(name: "Blau", color: .blue)]
        let provider = provider(runner)
        let ro = await LocalizationOverride.withLanguage("de") { await provider.tagSuggestions(for: "ro", registry: registry) }
        #expect(ro.map(\.tag.name) == ["Rosen", "Rot", "Kunde"])
        #expect(ro.map(\.count) == [9, 5, 0])
        // English colour names also match in the German UI: "red" lists every colour-6 tag.
        let red = await LocalizationOverride.withLanguage("de") { await provider.tagSuggestions(for: "red", registry: registry) }
        #expect(red.map(\.tag.name) == ["Rot", "Kunde"])
        #expect(red.first?.tag.color == .red)
        let blue = await LocalizationOverride.withLanguage("de") { await provider.tagSuggestions(for: "BL", registry: registry) }
        #expect(blue.map(\.tag.name) == ["Blau"])
        // One shared value-list query over This Mac.
        #expect(runner.requests.count == 1)
        #expect(runner.requests.first?.valueListAttributes == ["kMDItemUserTags"])
        #expect(runner.requests.first?.scopes == [.localComputer])
    }

    @Test func atMostFiveTags() async {
        let runner = FakeSpotlightRunner(valueLists: ["kMDItemUserTags": (0..<9).map { .init(value: "Work \($0)", count: 10 - $0) }])
        let suggestions = await provider(runner).tagSuggestions(for: "wo", registry: [])
        #expect(suggestions.count == SuggestionProvider.tagLimit)
        #expect(suggestions.map(\.tag.name) == ["Work 0", "Work 1", "Work 2", "Work 3", "Work 4"])
    }

    @Test func tagCountsAreCachedUntilInvalidated() async throws {
        let runner = FakeSpotlightRunner(valueLists: ["kMDItemUserTags": [.init(value: "Work", count: 3)]])
        let provider = provider(runner)
        _ = await provider.tagSuggestions(for: "w", registry: [])
        _ = await provider.tagSuggestions(for: "wo", registry: [])
        #expect(runner.requests.count == 1)
        provider.invalidateCaches()
        _ = await provider.tagSuggestions(for: "w", registry: [])
        #expect(runner.requests.count == 2)
        let shortLived = self.provider(runner, cacheLifetime: .milliseconds(10))
        _ = await shortLived.tagSuggestions(for: "w", registry: [])
        try await Task.sleep(for: .milliseconds(50))
        _ = await shortLived.tagSuggestions(for: "w", registry: [])
        #expect(runner.requests.count == 4)
    }

    @Test func tagPrefixRule() {
        #expect(SuggestionProvider.tag(TagRef(name: "Workshop"), matchesPrefix: "WORK"))
        #expect(!SuggestionProvider.tag(TagRef(name: "Homework"), matchesPrefix: "work"))
        #expect(SuggestionProvider.tag(TagRef(name: "Cafe\u{301}"), matchesPrefix: "caf\u{e9}"))
        LocalizationOverride.withLanguage("en") {
            #expect(SuggestionProvider.tag(TagRef(name: "Important", color: .orange), matchesPrefix: "ora"))
            #expect(!SuggestionProvider.tag(TagRef(name: "Important", color: .none), matchesPrefix: "ora"))
        }
    }

    // MARK: - Recent searches (SRCH-084)

    @Test func recentSearchesAreFilteredByWordPrefixAndDeduplicated() {
        let history = ["Invoice 2024", "annual report", "invoice 2024", "Report draft", "kind:picture", "myreport"]
        #expect(SuggestionProvider.recentSearches(history, matching: "") == ["Invoice 2024", "annual report", "Report draft", "kind:picture", "myreport"])
        #expect(SuggestionProvider.recentSearches(history, matching: "rep") == ["annual report", "Report draft"])
        #expect(SuggestionProvider.recentSearches(history, matching: "INV") == ["Invoice 2024"])
        let long = (0..<30).map { "query \($0)" }
        #expect(SuggestionProvider.recentSearches(long, matching: "").count == SuggestionProvider.recentLimit)
        #expect(SuggestionProvider.recentSearches(long, matching: "query", limit: 3) == ["query 0", "query 1", "query 2"])
    }
}
