import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerSearch
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The search commands beyond round 1 (SRCH-013, SRCH-069, SRCH-075 … SRCH-078, SRCH-081,
/// SRCH-082, SRCH-089, SRCH-092, SEARCH-G016, D-58).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct SearchRefineCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["report.pdf", "notes.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    /// Setup with a running search for `query`.
    private func searching(_ query: String = "report") async throws -> (CommandFixture, WindowModel, TabModel) {
        let (fixture, window, tab) = try await setup()
        await tab.search.search(query, commit: true)
        return (fixture, window, tab)
    }

    private func query(of tab: TabModel) -> String? {
        if case .search(let request) = tab.location { return request.query }
        return nil
    }

    private func entries(_ source: MenuLayout.DynamicSource, parent: CommandID, _ fixture: CommandFixture) async -> [CommandMenuEntry] {
        await fixture.handlers.menus.entries(for: source, parent: parent, in: fixture.context())
    }

    private func normalized(_ text: String) -> String { text.replacingOccurrences(of: "\u{00A0}", with: " ") }

    // MARK: SRCH-013 Search Again In

    @Test func searchAgainInListsTheScopesInOrder() async throws {
        let (fixture, _, _) = try await searching()
        let list = await entries(.searchAgainInScopes, parent: .searchSearchAgainIn, fixture)
        #expect(list.map(\.kind) == [.item, .item, .separator, .item, .item, .separator, .item], "This Mac, Home | File Contents, Internet | Custom…")
        #expect(list.first?.payload == .location(.thisMac))
        #expect(list[1].payload == .location(.home))
        #expect(list[3].payload == .string(SearchRefineCommands.AgainPayload.fileContents))
        #expect(list[4].payload == .string(SearchRefineCommands.AgainPayload.internet))
        #expect(list.last?.payload == .string(SearchRefineCommands.AgainPayload.custom))
        #expect(list.allSatisfy { $0.kind == .separator || $0.command == .searchSearchAgainIn })
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.searchAgainFileContents == "Dateiinhalte")
            #expect(CommandTexts.searchAgainInternet == "Internet")
        }
    }

    @Test func searchAgainInListsLibrariesWhenShownAndMountedVolumes() async throws {
        let (fixture, _, _) = try await searching()
        try await fixture.set(true, for: AppSettings.Keys.navigationPaneShowLibraries)
        let volume = FakeVolumeEvents.volume(name: "STICK", mountPoint: "/Volumes/STICK", uuid: "STICK-UUID", fileSystemType: "apfs")
        try await fixture.setVolumes([volume])
        let list = await entries(.searchAgainInScopes, parent: .searchSearchAgainIn, fixture)
        let payloads = list.compactMap(\.payload)
        #expect(payloads.contains(.location(.libraries)))
        #expect(payloads.contains(.location(.folder(at: volume.mountPoint))))
        let libraries = try #require(payloads.firstIndex(of: .location(.libraries)))
        let stick = try #require(payloads.firstIndex(of: .location(.folder(at: volume.mountPoint))))
        #expect(stick < libraries, "volumes come before Libraries")
    }

    @Test func searchAgainInListsAndRunsSearchConnectors() async throws {
        // SRCH-094: the user's connectors after Internet; ⌥ reveals Remove “<name>” (undoable).
        let (fixture, _, tab) = try await searching()
        let store = fixture.app.stores.searchConnectors
        let contoso = SearchConnector(shortName: "Contoso Docs", template: "https://docs.example.com/rss?q={searchTerms}")
        _ = store.add(contoso)
        let list = await entries(.searchAgainInScopes, parent: .searchSearchAgainIn, fixture)
        let internet = try #require(list.firstIndex { $0.payload == .string(SearchRefineCommands.AgainPayload.internet) })
        let entry = list[internet + 1]
        #expect(entry.title == "Contoso Docs")
        let run = CommandPayload.string(SearchRefineCommands.AgainPayload.connector(contoso.id))
        let remove = CommandPayload.string(SearchRefineCommands.AgainPayload.removeConnector(contoso.id))
        #expect(entry.payload == run && entry.isEnabled)
        #expect(entry.alternate?.command == .searchSearchAgainIn && entry.alternate?.payload == remove)
        #expect(LocalizationOverride.withLanguage("en") { contoso.removeTitle } == "Remove “Contoso Docs”")

        #expect(!fixture.state(.searchSearchAgainIn, payload: run).isChecked)
        #expect(await fixture.perform(.searchSearchAgainIn, payload: run) == .performed)
        #expect(tab.search.connector == contoso)
        #expect(tab.history.back.count == 2, "a new Back entry")
        try await eventuallyOnMain("the connector runs") { fixture.fakes.searchConnectors.queries.map(\.query) == ["report"] }
        #expect(fixture.state(.searchSearchAgainIn, payload: run).isChecked)

        #expect(await fixture.perform(.searchSearchAgainIn, payload: remove) == .performed)
        #expect(store.connectors.isEmpty)
        #expect(!fixture.state(.searchSearchAgainIn, payload: run).isEnabled, "a removed connector cannot run")
        _ = await fixture.app.undo.undo()
        try await eventuallyOnMain("Undo puts the connector back") { store.connectors.map(\.id) == [contoso.id] }
    }

    @Test func searchAgainInThisMacRerunsTheQueryThere() async throws {
        let (fixture, _, tab) = try await searching()
        #expect(!fixture.state(.searchSearchAgainIn, payload: .location(.thisMac)).isChecked)
        #expect(await fixture.perform(.searchSearchAgainIn, payload: .location(.thisMac)) == .performed)
        #expect(tab.search.scope == .thisMac)
        #expect(query(of: tab) == "report")
        #expect(fixture.state(.searchSearchAgainIn, payload: .location(.thisMac)).isChecked)
    }

    @Test func searchAgainInFileContentsIncludesContents() async throws {
        let (fixture, _, tab) = try await searching()
        #expect(tab.search.request?.options.includesFileContents != true)
        await fixture.perform(.searchSearchAgainIn, payload: .string(SearchRefineCommands.AgainPayload.fileContents))
        #expect(tab.search.request?.options.includesFileContents == true)
    }

    @Test func searchAgainInInternetOpensTheWebSearchWithoutLocalPaths() async throws {
        let (fixture, _, _) = try await searching("report kind:document")
        #expect(fixture.state(.searchSearchAgainIn, payload: .string(SearchRefineCommands.AgainPayload.internet)).isEnabled)
        await fixture.perform(.searchSearchAgainIn, payload: .string(SearchRefineCommands.AgainPayload.internet))
        let opened = try #require(fixture.fakes.applications.openedAddresses.last)
        #expect(opened.absoluteString == "https://www.google.com/search?q=report%20kind:document")
        #expect(!opened.absoluteString.contains(fixture.root))
        try await fixture.set("https://duckduckgo.com/?q=%@", for: AppSettings.Keys.searchWebSearchURL)
        await fixture.perform(.searchSearchAgainIn, payload: .string(SearchRefineCommands.AgainPayload.internet))
        #expect(fixture.fakes.applications.openedAddresses.last?.absoluteString == "https://duckduckgo.com/?q=report%20kind:document")
    }

    @Test(arguments: [
        ("a&b=c", "https://example.com/?q=%@", "https://example.com/?q=a%26b%3Dc"),
        ("Größe 1+1", "https://example.com/?q=%@", "https://example.com/?q=Gr%C3%B6%C3%9Fe%201%2B1"),
        ("   ", "https://example.com/?q=%@", nil),
        ("report", "https://example.com/", nil),
    ])
    func webSearchURLsEncodeTheQuery(query: String, template: String, expected: String?) {
        #expect(SearchRefineCommands.webSearchURL(template: template, query: query)?.absoluteString == expected)
    }

    @Test func customScopeSearchesTheChosenFolder() async throws {
        let (fixture, _, tab) = try await searching()
        fixture.dialogs.chosenFolder = nil
        #expect(await fixture.perform(.searchSearchAgainIn, payload: .string(SearchRefineCommands.AgainPayload.custom)) == .cancelled)
        #expect(!fixture.state(.searchScopeCustom).isChecked, "the folder with subfolders is a standard scope")
        fixture.dialogs.chosenFolder = fixture.folderURL("Downloads")
        #expect(await fixture.perform(.searchScopeCustom) == .performed)
        #expect(tab.search.scope == SearchScope(location: fixture.location("Downloads"), includesSubfolders: true))
        #expect(query(of: tab) == "report")
        guard case .chooseFolders(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the folder picker")
            return
        }
        #expect(request.initialFolder?.commandPath == fixture.folderURL("Documents").commandPath)
        #expect(request.allowsMultipleSelection, "Custom… takes several folders")
        #expect(fixture.state(.searchScopeCustom).isChecked)
        await fixture.perform(.searchSearchAgainIn, payload: .location(.home))
        #expect(!fixture.state(.searchScopeCustom).isChecked, "Home is a Search Again In scope")
        #expect(fixture.state(.searchSearchAgainIn, payload: .location(.home)).isChecked)
    }

    @Test func customScopeWithSeveralFoldersSearchesThemTogetherAndBackReturns() async throws {
        let (fixture, _, tab) = try await searching()
        let before = try #require(tab.search.scope)
        fixture.dialogs.chosenFolders = [fixture.folderURL("Downloads"), fixture.folderURL("Desktop")]
        #expect(await fixture.perform(.searchScopeCustom) == .performed)
        let scope = try #require(tab.search.scope)
        #expect(scope.isMultiRoot)
        #expect(Set(scope.roots.map(\.commandPath)) == [fixture.folderURL("Downloads").commandPath, fixture.folderURL("Desktop").commandPath])
        #expect(query(of: tab) == "report")
        #expect(tab.canGoBack)
        _ = await tab.goBack()
        try await eventuallyOnMain("Back shows the previous scope's results") {
            if case .search(let request) = tab.location { return SearchScope(request) == before }
            return false
        }
    }

    @Test func searchAgainInAddsABackEntry() async throws {
        let (fixture, _, tab) = try await searching()
        let before = try #require(tab.search.scope)
        await fixture.perform(.searchSearchAgainIn, payload: .location(.thisMac))
        #expect(tab.search.scope == .thisMac)
        _ = await tab.goBack()
        try await eventuallyOnMain("Back returns to the previous scope") {
            if case .search(let request) = tab.location { return SearchScope(request) == before }
            return false
        }
    }

    @Test func searchAgainInNeedsAShownSearch() async throws {
        let (fixture, _, _) = try await setup()
        #expect(!fixture.state(.searchSearchAgainIn, payload: .location(.thisMac)).isEnabled)
        #expect(!fixture.state(.searchScopeCustom).isEnabled)
    }

    // MARK: SRCH-075 Date Modified

    @Test func dateModifiedListsThePeriodsAndCustomRange() async throws {
        let (fixture, _, _) = try await searching()
        let list = await entries(.datePeriods, parent: .searchDateModified, fixture)
        #expect(list.count == AQSQueryEditor.dateModifiedChoices.count + 2)
        #expect(list[list.count - 2].kind == .separator)
        #expect(list.last?.payload == .integer(SearchRefineCommands.customRangePayload))
        #expect(list.prefix(8).map(\.payload) == (0..<8).map { .integer($0) })
        LocalizationOverride.withLanguage("de") {
            #expect(AQSQueryEditor.dateModifiedChoices.map(AQSQueryEditor.title(for:)) == [
                "Heute", "Gestern", "Diese Woche", "Letzte Woche", "Dieser Monat", "Letzter Monat", "Dieses Jahr", "Letztes Jahr",
            ])
            #expect(normalized(CommandTexts.customDateRange) == "Eigener Zeitraum …")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(AQSQueryEditor.dateModifiedChoices.map(AQSQueryEditor.title(for:)).first == "Today")
            #expect(CommandTexts.customDateRange == "Custom Range…")
        }
    }

    @Test func dateModifiedAddsAndReplacesTheDateTerm() async throws {
        let (fixture, _, tab) = try await searching("report size:large")
        let thisWeek = try #require(AQSQueryEditor.dateModifiedChoices.firstIndex(of: .thisWeek))
        let lastWeek = try #require(AQSQueryEditor.dateModifiedChoices.firstIndex(of: .lastWeek))
        await fixture.perform(.searchDateModified, payload: .integer(thisWeek))
        let first = try #require(query(of: tab))
        #expect(first == AQSQueryEditor.setDateModified(.thisWeek, in: "report size:large"))
        #expect(AQSQueryEditor.activeDateModified(in: first) == .thisWeek)
        #expect(AQSQueryEditor.activeSize(in: first) == .large, "the other terms stay")
        #expect(fixture.state(.searchDateModified, payload: .integer(thisWeek)).isChecked)
        await fixture.perform(.searchDateModified, payload: .integer(lastWeek))
        let second = try #require(query(of: tab))
        #expect(AQSQueryEditor.activeDateModified(in: second) == .lastWeek)
        #expect(second == AQSQueryEditor.setDateModified(.lastWeek, in: first), "the date term is replaced, not added")
        #expect(!fixture.state(.searchDateModified, payload: .integer(thisWeek)).isChecked)
        #expect(!fixture.state(.searchDateModified, payload: .integer(99)).isEnabled)
    }

    @Test func customRangeOpensTheDateKeywordInTheSearchField() async throws {
        let (fixture, window, _) = try await searching("report datemodified:today")
        await fixture.perform(.searchDateModified, payload: .integer(SearchRefineCommands.customRangePayload))
        let keyword = (AQSKeywordTable.keyword(for: .dateModified, language: .current) ?? "datemodified") + ":"
        let text = try #require(fixture.chrome(window).searchQueries.last ?? nil)
        #expect(text.hasSuffix(keyword))
        #expect(AQSQueryEditor.activeDateModified(in: text) == nil, "the old date term is removed")
    }

    // MARK: SRCH-076 Kind

    @Test func kindListsTheKindsWithSymbolsAndReplacesTheTerm() async throws {
        let (fixture, _, tab) = try await searching()
        let list = await entries(.kinds, parent: .searchKind, fixture)
        #expect(list.map(\.payload) == AQSQueryEditor.kindChoices.map { .string($0.rawValue) })
        #expect(list.allSatisfy { $0.symbolName != nil })
        await fixture.perform(.searchKind, payload: .string(AQSKeywordTable.Kind.picture.rawValue))
        #expect(query(of: tab).map { AQSQueryEditor.activeKind(in: $0) } == .picture)
        #expect(fixture.state(.searchKind, payload: .string(AQSKeywordTable.Kind.picture.rawValue)).isChecked)
        await fixture.perform(.searchKind, payload: .string(AQSKeywordTable.Kind.document.rawValue))
        let text = try #require(query(of: tab))
        #expect(AQSQueryEditor.activeKind(in: text) == .document)
        #expect(text == AQSQueryEditor.setKind(.document, in: AQSQueryEditor.setKind(.picture, in: "report")))
        #expect(!fixture.state(.searchKind, payload: .string("no-such-kind")).isEnabled)
    }

    @Test func kindTermsFollowTheUILanguage() {
        #expect(AQSQueryEditor.setKind(.picture, in: "", language: AQSKeywordTable.Language(identifier: "en")) == "kind:=picture")
        #expect(AQSQueryEditor.setKind(.picture, in: "", language: AQSKeywordTable.Language(identifier: "de")) == "art:=bild")
    }

    // MARK: SRCH-077 Size

    @Test func sizeListsTheBucketsInTheViewUnits() async throws {
        let (fixture, _, tab) = try await searching()
        let binary = await entries(.sizeBuckets, parent: .searchSize, fixture)
        #expect(binary.count == 7)
        #expect(binary.map(\.payload) == AQSQueryEditor.sizeChoices.map { .string($0.rawValue) })
        #expect(!binary.contains { $0.title.contains("kB") })
        try await fixture.set(.decimal, for: AppSettings.Keys.viewSizeUnits)
        let decimal = await entries(.sizeBuckets, parent: .searchSize, fixture)
        #expect(decimal.contains { $0.title.contains("kB") })
        await fixture.perform(.searchSize, payload: .string(AQSKeywordTable.SizeBucket.large.rawValue))
        #expect(query(of: tab).map { AQSQueryEditor.activeSize(in: $0) } == .large)
        #expect(fixture.state(.searchSize, payload: .string(AQSKeywordTable.SizeBucket.large.rawValue)).isChecked)
    }

    // MARK: SRCH-078 Other Properties

    @Test func otherPropertiesFollowTheSearchedFoldersType() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["song.mp3"], in: "Music")
        let window = try await fixture.openWindow(at: "Music")
        let tab = try #require(window.activeTab)
        await fixture.perform(.viewOptimizeFolderFor, payload: .string(FolderType.music.rawValue))
        try await eventuallyOnMain("the folder is optimized for music") { tab.viewSettings.folderType == .music }
        await tab.search.search("song", commit: true)
        #expect(await SearchRefineCommands.searchedFolderType(of: tab, app: fixture.app) == .music)
        let list = await entries(.otherProperties, parent: .searchOtherProperties, fixture)
        #expect(list.map(\.payload) == [.property(.album), .property(.artist), .property(.genre), .property(.duration)])
        await fixture.perform(.searchOtherProperties, payload: .property(.album))
        let text = try #require(fixture.chrome(window).searchQueries.last ?? nil)
        #expect(text == AQSQueryEditor.insertKeyword(for: .album, in: "song", atUTF16Offset: 4).text)
        #expect(text.hasSuffix(":"), "the caret goes after the colon")
    }

    @Test func otherPropertiesOfPictures() {
        #expect(SearchRefineCommands.otherProperties(for: .pictures) == [.dateTaken, .tags, .type, .name, .folderPath])
        #expect(SearchRefineCommands.otherProperties(for: .generalItems) == [.type, .name, .folderPath, .tags])
    }

    // MARK: SRCH-082 Search Options (the refinements agree with Edit ▸ Find)

    @Test func refinementsWorkWithoutASearchAndStartOne() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(fixture.state(.searchKind).isEnabled, "the submenu opens")
        await fixture.perform(.searchKind, payload: .string(AQSKeywordTable.Kind.document.rawValue))
        #expect(tab.search.isActive)
        #expect(query(of: tab).map { AQSQueryEditor.activeKind(in: $0) } == .document)
    }

    // MARK: SRCH-069, search syntax

    @Test func changeIndexedLocationsOpensTheSearchSettings() async throws {
        let (fixture, _, _) = try await setup()
        await fixture.perform(.searchChangeIndexedLocations)
        guard case .showSettings(let tab)? = fixture.dialogs.calls.last else {
            Issue.record("expected Settings")
            return
        }
        #expect(tab == .search)
        LocalizationOverride.withLanguage("en") { #expect(CommandCatalog.title(of: .searchChangeIndexedLocations) == "Change Indexed Locations…") }
        LocalizationOverride.withLanguage("de") { #expect(normalized(CommandCatalog.title(of: .searchChangeIndexedLocations)) == "Indizierte Orte ändern …") }
    }

    @Test func searchSyntaxOpensItsHelpPage() async throws {
        let (fixture, _, _) = try await setup()
        await fixture.perform(.searchSyntaxHelp)
        #expect(fixture.panels.calls == ["help:" + SearchRefineCommands.syntaxHelpAnchor])
    }

    // MARK: SRCH-081, SRCH-089 Save Search

    @Test func saveSearchWritesTheFileAndPinsIt() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.searchSave).isEnabled, "a folder view")
        await tab.search.search("report", commit: true)
        #expect(fixture.state(.searchSave).isEnabled)
        fixture.dialogs.saveSearchResult = nil
        #expect(await fixture.perform(.searchSave) == .cancelled)
        let target = fixture.temp.url("Saved Searches/report.savedSearch")
        fixture.dialogs.saveSearchResult = SaveSearchResult(url: target, addsToQuickAccess: true, tags: ["Work"])
        #expect(await fixture.perform(.searchSave) == .performed)
        guard case .saveSearch(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the save panel")
            return
        }
        #expect(request.suggestedName == "report.savedSearch")
        #expect(request.suggestedFolder == fixture.app.stores.savedSearches.directory)
        #expect(request.request.query == "report")
        let data = try Data(contentsOf: target)
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(plist["RawQuery"] as? String != nil)
        var saved = target
        saved.removeAllCachedResourceValues()
        #expect(try saved.resourceValues(forKeys: [.tagNamesKey]).tagNames == ["Work"], "the panel's tags are set on the file")
        try await eventuallyOnMain("the saved search is pinned") {
            fixture.app.stores.quickAccess.pins.contains { if case .savedSearch = $0.target { true } else { false } }
        }
    }

    // MARK: SEARCH-G016, SRCH-092 Tag views and links

    @Test func aTagViewSavesAndLinksByItsTag() async throws {
        let fixture = try await CommandFixture.make()
        let window = await fixture.app.openWindow(at: .tag(TagRef(name: "Rot", color: .red)))
        fixture.attach(window)
        fixture.app.keyWindowID = window.id
        #expect(fixture.state(.searchSave).isEnabled)
        #expect(fixture.state(.searchCopyLink).isEnabled)
        fixture.dialogs.saveSearchResult = SaveSearchResult(url: fixture.temp.url("Rot.savedSearch"), addsToQuickAccess: false)
        await fixture.perform(.searchSave)
        guard case .saveSearch(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the save panel")
            return
        }
        #expect(request.suggestedName == "Rot.savedSearch")
        await fixture.perform(.searchCopyLink)
        let copied = try #require(fixture.testPasteboard.pasteboard.string(forType: .string))
        #expect(copied == SearchURLCodec.url(for: TagRef(name: "Rot", color: .red))?.absoluteString)
        #expect(copied.hasPrefix("macexplorer://search?tag=Rot"))
    }

    @Test func copySearchLinkCopiesTheSearchURL() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.searchCopyLink).isEnabled)
        await tab.search.search("report", commit: true)
        await fixture.perform(.searchCopyLink)
        guard case .search(let request) = tab.location else {
            Issue.record("expected a search")
            return
        }
        let copied = try #require(fixture.testPasteboard.pasteboard.string(forType: .string))
        #expect(copied == SearchURLCodec.url(for: request)?.absoluteString)
        #expect(copied.hasPrefix("macexplorer://search?"))
    }
}
