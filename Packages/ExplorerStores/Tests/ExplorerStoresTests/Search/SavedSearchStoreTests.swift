import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `SavedSearchStore` (SRCH-089, SRCH-091, SEARCH-G016).
@Suite(.timeLimit(.minutes(3)))
struct SavedSearchStoreTests {
    private func store(_ fixture: StoreFixture) -> SavedSearchStore {
        SavedSearchStore(environment: fixture.environment, directory: fixture.url("Saved Searches"))
    }

    private func sampleSearch(_ fixture: StoreFixture) throws -> SavedSearch {
        let scope = try fixture.folder("Projects")
        var options = SearchOptions()
        options.includesFileContents = true
        options.includesArchives = true
        let request = SearchScope(location: .folder(scope), includesSubfolders: false).request(query: "kind:document budget", options: options)
        let view = ViewSettings.Preset(
            layout: .details,
            sort: [ExplorerCore.SortDescriptor(key: .dateModified, ascending: false)],
            groupBy: .type,
            columns: [ColumnSetting(.name, width: 300), ColumnSetting(.dateModified, width: 140), ColumnSetting(.folderPath, width: 220)]
        )
        return SavedSearch(request: request, view: view, rawQuery: "(kMDItemContentTypeTree == \"public.content\") && (kMDItemTextContent == \"budget*\"cd)")
    }

    @Test func defaultDirectoryIsFindersSavedSearchesFolderOfTheHome() throws {
        let fixture = try StoreFixture()
        let store = SavedSearchStore(environment: fixture.environment)
        #expect(store.directory.path == fixture.home.appendingPathComponent("Library/Saved Searches").path)
    }

    @Test func suggestedNameIsTheQueryOrTheTagName() throws {
        let fixture = try StoreFixture()
        let search = try sampleSearch(fixture)
        #expect(SavedSearchStore.suggestedFileName(for: search) == "kind-document budget.savedSearch")
        let tagView = SavedSearch.tagView(TagRef(name: "Rot", color: .red))
        #expect(SavedSearchStore.suggestedFileName(for: tagView) == "Rot.savedSearch")
        let empty = SavedSearch(request: SearchScope.thisMac.request(query: "  "), rawQuery: "")
        #expect(LocalizationOverride.withLanguage("en") { SavedSearchStore.suggestedFileName(for: empty) } == "Search.savedSearch")
        #expect(LocalizationOverride.withLanguage("de") { SavedSearchStore.suggestedFileName(for: empty) } == "Suche.savedSearch")
        #expect(store(fixture).suggestedURL(for: tagView).deletingLastPathComponent().lastPathComponent == "Saved Searches")
    }

    @Test func writtenFileHasFindersKeysAndTheMacExplorerKeysAndTags() async throws {
        let fixture = try StoreFixture()
        let store = store(fixture)
        let search = try sampleSearch(fixture)
        let url = store.suggestedURL(for: search)
        try await store.write(search, to: url, tags: ["Finance"])
        let plist = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        #expect(plist["CompatibleVersion"] as? Int == 1)
        #expect(plist["RawQuery"] as? String == search.rawQuery)
        let rawDictionary = try #require(plist["RawQueryDict"] as? [String: Any])
        #expect(rawDictionary["RawQuery"] as? String == search.rawQuery)
        #expect(rawDictionary["SearchScopes"] as? [String] == [fixture.url("Projects").path])
        #expect(rawDictionary["FinderFilesOnly"] as? Bool == true)
        #expect(rawDictionary["UserFilesOnly"] as? Bool == true)
        #expect(plist["SearchCriteria"] != nil)
        #expect(plist["ViewSettings"] != nil)
        #expect(plist["MacExplorerAQS"] as? String == "kind:document budget")
        #expect(plist["MacExplorerScope"] != nil)
        #expect(plist["MacExplorerOptions"] != nil)
        #expect(plist["MacExplorerView"] != nil)
        #expect(plist["MacExplorerTag"] == nil)
        #expect(try url.resourceValues(forKeys: [.tagNamesKey]).tagNames == ["Finance"])
    }

    @Test func reopeningRestoresQueryScopeOptionsAndViewExactly() async throws {
        let fixture = try StoreFixture()
        let store = store(fixture)
        let search = try sampleSearch(fixture)
        let url = store.suggestedURL(for: search)
        try await store.write(search, to: url)
        guard case .macExplorer(let restored) = try await store.read(url) else {
            Issue.record("expected a MacExplorer search")
            return
        }
        #expect(restored == search)
        #expect(restored.location == .search(search.request))
        #expect(await store.savedSearchFiles() == [url])
    }

    @Test func tagViewsSaveMembershipHygieneAndTheTag() async throws {
        let fixture = try StoreFixture()
        let store = store(fixture)
        let red = TagRef(name: "Rot", color: .red)
        // "Rot" is the red colour name in German: the legacy clause applies in a German UI.
        let search = LocalizationOverride.withLanguage("de") { SavedSearch.tagView(red) }
        #expect(!LocalizationOverride.withLanguage("en") { SavedSearch.tagView(red) }.rawQuery.contains("_kMDItemFinderLabel"))
        #expect(LocalizationOverride.withLanguage("en") { SavedSearch.tagView(TagRef(name: "Red", color: .red)) }.rawQuery.contains("_kMDItemFinderLabel == 6"))
        #expect(search.searchScopes == ["kMDQueryScopeComputer"])
        #expect(search.rawQuery.contains(#"kMDItemUserTags == "Rot"c"#))
        #expect(search.rawQuery.contains("_kMDItemFinderLabel == 6"))
        #expect(search.rawQuery.contains(#"kMDItemContentType != "com.apple.mail.emlx""#))
        // macOS 27: any kMDItemFSInvisible comparison empties the whole raw query, and
        // kMDItemFSName == "*" or a positive kMDItemPath comparison match nothing; hidden items
        // are filtered after the query.
        for attribute in ["kMDItemFSInvisible", "kMDItemFSName", "kMDItemPath"] {
            #expect(!search.rawQuery.contains(attribute), "\(attribute)")
        }
        // A red tag named "Urgent" has no legacy label clause (SEARCH-G013 rule 1).
        #expect(!SavedSearch.tagView(TagRef(name: "Urgent", color: .red)).rawQuery.contains("_kMDItemFinderLabel"))
        let url = store.suggestedURL(for: search)
        try await store.write(search, to: url)
        let plist = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        let tag = try #require(plist["MacExplorerTag"] as? [String: Any])
        #expect(tag["name"] as? String == "Rot")
        #expect(tag["colorIndex"] as? Int == 6)
        guard case .macExplorer(let restored) = try await store.read(url) else {
            Issue.record("expected a MacExplorer search")
            return
        }
        #expect(restored.location == .tag(red))
        #expect(restored.tag?.color == .red)
    }

    @Test func quotesAndBackslashesAreEscapedAndWildcardNamesGetABestEffortQuery() {
        let quoted = SavedSearch.tagView(TagRef(name: #"Say "Hi" \o/"#))
        #expect(quoted.rawQuery.contains(#"kMDItemUserTags == "Say \"Hi\" \\o/"c"#))
        let wildcard = SavedSearch.tagView(TagRef(name: "Q*?"))
        #expect(wildcard.rawQuery.contains(#"kMDItemUserTags == "Q*?"c"#))
        #expect(wildcard.tag?.name == "Q*?")
    }

    @Test func finderSmartFoldersRunTheirRawQueryReadOnly() throws {
        let finder: [String: Any] = [
            "CompatibleVersion": 1,
            "RawQuery": "(kMDItemDisplayName == \"*invoice*\"cd)",
            "RawQueryDict": ["FinderFilesOnly": true, "RawQuery": "(kMDItemDisplayName == \"*invoice*\"cd)", "SearchScopes": ["kMDQueryScopeHome"], "UserFilesOnly": true],
            "SearchCriteria": ["FXScopeArrayOfPaths": ["kMDQueryScopeHome"]],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: finder, format: .binary, options: 0)
        guard case .finder(let folder) = try SavedSearchStore.decode(data, name: "Invoices") else {
            Issue.record("expected a Finder smart folder")
            return
        }
        #expect(folder.rawQuery == "(kMDItemDisplayName == \"*invoice*\"cd)")
        #expect(folder.searchScopes == ["kMDQueryScopeHome"])
        #expect(folder.name == "Invoices")
    }

    @Test func unreadableFilesThrowCorrupt() async throws {
        #expect(throws: ExplorerError.self) { try SavedSearchStore.decode(Data("nope".utf8), name: "x") }
        let empty = try PropertyListSerialization.data(fromPropertyList: ["CompatibleVersion": 1], format: .xml, options: 0)
        do {
            _ = try SavedSearchStore.decode(empty, name: "x")
            Issue.record("expected an error")
        } catch let error as ExplorerError {
            #expect(error.kind == .corrupt)
        }
        let fixture = try StoreFixture()
        await #expect(throws: ExplorerError.self) { try await store(fixture).read(fixture.url("missing.savedSearch")) }
    }

    @Test func spotlightScopesOfTheScopeKinds() throws {
        #expect(SavedSearch.spotlightScopes(for: .thisMac) == ["kMDQueryScopeComputer"])
        #expect(SavedSearch.spotlightScopes(for: SearchScope(location: .home)) == ["kMDQueryScopeHome"])
        #expect(SavedSearch.spotlightScopes(for: SearchScope(location: .folder(URL(fileURLWithPath: "/Users/alex/Documents")))) == ["/Users/alex/Documents"])
    }

    @Test func writesAreBroadcast() async throws {
        let fixture = try StoreFixture()
        let store = store(fixture)
        let recorder = StreamRecorder(store.changes())
        let url = store.suggestedURL(for: SavedSearch.tagView(TagRef(name: "Blau", color: .blue)))
        try await store.write(SavedSearch.tagView(TagRef(name: "Blau", color: .blue)), to: url)
        try await eventually { recorder.elements.last == [url] }
    }
}
