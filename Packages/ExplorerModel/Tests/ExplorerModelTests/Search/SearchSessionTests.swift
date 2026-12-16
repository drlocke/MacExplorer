import ExplorerCore
import ExplorerOperations
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct SearchSessionTests {
    private func setup(settings: [String: SettingValue] = [:]) async throws -> (ModelFixture, TabModel) {
        let fixture = try await ModelFixture.make(settings: settings)
        fixture.files(["report.pdf", "report-final.pdf", "notes.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        fixture.app.keyWindowID = window.id
        return (fixture, try #require(window.activeTab))
    }

    private func hits(_ fixture: ModelFixture, _ names: [String]) -> [SearchHit] {
        names.map { SearchHit(item: FileItem.file(fixture.home + "/Documents/" + $0), sources: [.crawler]) }
    }

    private func query(of tab: TabModel) -> String? {
        if case .search(let request) = tab.location { return request.query }
        return nil
    }

    // MARK: GATE-R7

    @Test func aSearchWhoseScopeIsRefusedFailsInsteadOfFindingNothing() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("invoice", commit: true)
        let scope = fixture.url("Documents")
        fixture.fakes.search.send(.finished(SearchSummary(skippedFolders: [SkippedFolder(url: scope, reason: .permissionDenied)], hitCount: 0)))
        try await eventuallyOnMain("the search fails") { tab.placeholder != nil }
        guard case .failed(let message)? = tab.placeholder else {
            Issue.record("a failure placeholder, got \(String(describing: tab.placeholder))")
            return
        }
        #expect(message == NavigationTexts.searchRefused(name: "Documents"))
        LocalizationOverride.withLanguage("en") {
            #expect(NavigationTexts.searchRefused(name: "Sealed") == "“Sealed” can’t be searched because you don’t have permission to see its contents.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(NavigationTexts.searchRefused(name: "Sealed") == "„Sealed“ kann nicht durchsucht werden, weil du keine Berechtigung hast, den Inhalt zu sehen.")
        }
        #expect(tab.placeholder?.isFailure == true, "the view presents it as a failure (glyph, high-priority announcement)")
        #expect(tab.search.run?.failure?.kind == .accessDenied)
        #expect(!tab.search.isRunning, "no “Searching…” after the search ended")
        // Privacy protection of the scope offers the privacy placeholder.
        #expect(SearchResultsSession.refusal(of: SearchRequest(query: "x", scope: .folderLocation(scope)),
                                              summary: SearchSummary(skippedFolders: [SkippedFolder(url: scope, reason: .privacyDenied)]))?.kind == .privacyDenied)
    }

    @Test func aRefusedSubfolderOrResultsFromElsewhereAreNoFailure() async throws {
        let scope = URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory)
        let request = SearchRequest(query: "invoice", scope: .folderLocation(scope))
        let sealed = SkippedFolder(url: scope.appending(component: "Sealed", directoryHint: .isDirectory), reason: .permissionDenied)
        #expect(SearchResultsSession.refusal(of: request, summary: SearchSummary(skippedFolders: [sealed])) == nil, "only the scope itself fails the search")
        let refusedRoot = SkippedFolder(url: scope, reason: .permissionDenied)
        #expect(SearchResultsSession.refusal(of: request, summary: SearchSummary(skippedFolders: [refusedRoot], hitCount: 2)) == nil,
                "results found elsewhere (Spotlight) are shown")
        #expect(SearchResultsSession.refusal(of: request, summary: SearchSummary(skippedFolders: [SkippedFolder(url: scope, reason: .unreachable)])) == nil)
    }

    @Test func aSettledLiveSearchIsNoLongerRunning() async throws {
        let (fixture, tab) = try await setup(settings: [AppSettings.Keys.searchLiveResults.name: .bool(true)])
        await tab.search.search("report", commit: true)
        try await eventuallyOnMain("the search runs") { tab.search.isRunning }
        fixture.fakes.search.send(.added(hits(fixture, ["report.pdf"])))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 1)))
        try await eventuallyOnMain("the search settles") { tab.search.run?.isSettled == true }
        #expect(tab.search.run?.isRunning == true, "live updates continue")
        #expect(!tab.search.isRunning, "but nothing is gathered any more: no “Searching…”, Refresh instead of Stop")
        #expect(tab.placeholder == nil)
    }

    // MARK: SEARCH-G010, SEARCH-G001

    @Test func placeholderNamesTheScope() async throws {
        let (_, tab) = try await setup()
        LocalizationOverride.withLanguage("en") { #expect(tab.search.placeholder == "Search Documents") }
        LocalizationOverride.withLanguage("de") { #expect(tab.search.placeholder.hasSuffix(" durchsuchen")) }
        #expect(!tab.search.isActive)
    }

    /// TABS-G16: the placeholder is read on every tab switch; for the tab's own location it
    /// reuses the tab's title instead of building a breadcrumb each time.
    @Test func thePlaceholderOfTheTabsOwnLocationReusesItsTitle() async throws {
        let (fixture, tab) = try await setup()
        let expected = tab.search.placeholder
        let before = fixture.app.titles.computedCount
        for _ in 0..<20 { #expect(tab.search.placeholder == expected) }
        #expect(fixture.app.titles.computedCount == before, "no title is computed for the tab's own location")
        #expect(expected.contains(tab.titleInfo.baseTitle))
    }

    // MARK: SRCH-007

    @Test func typingPushesOneHistoryEntryAndCommitsAfterTwoSeconds() async throws {
        let (fixture, tab) = try await setup()
        let session = tab.search
        await session.search("rep", commit: false)
        #expect(session.isActive)
        #expect(query(of: tab) == "rep")
        #expect(tab.history.back.count == 1)
        await session.search("repo", commit: false)
        #expect(query(of: tab) == "repo")
        #expect(tab.history.back.count == 1, "keystrokes replace the entry")
        #expect(fixture.fakes.search.startedRequests.map(\.query).suffix(2) == ["rep", "repo"])
        #expect(!session.isCommitted)
        #expect(session.scope == SearchScope(location: fixture.location("Documents")))

        fixture.scheduler.advance(by: SearchSession.liveCommitDelay)
        #expect(session.isCommitted)
        #expect(fixture.app.stores.searchHistory.storedEntries.map(\.query) == ["repo"])
    }

    @Test func clearingAnUncommittedSearchLeavesNoEntry() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("rep", commit: false)
        await tab.search.search("  ", commit: false)
        #expect(!tab.search.isActive)
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")))
        #expect(tab.history.back.isEmpty)
        #expect(tab.history.forward.isEmpty)
        fixture.scheduler.advance(by: 5)
        #expect(fixture.app.stores.searchHistory.storedEntries.isEmpty)
    }

    // MARK: SRCH-027

    /// With live results off, MacExplorer's own rename (F2) renames the result row in place and
    /// keeps it selected; Move to Trash removes the row and selects the next result.
    @Test func ownRenamesAndTrashingUpdateTheResultRowsWithLiveResultsOff() async throws {
        let (fixture, tab) = try await setup(settings: [AppSettings.Keys.searchLiveResults.name: .bool(false)])
        _ = fixture.files(["report-old.pdf"], in: "Documents")
        await tab.search.search("report", commit: true)
        fixture.fakes.search.send(.added(hits(fixture, ["report.pdf", "report-final.pdf", "report-old.pdf"])))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 3)))
        try await eventuallyOnMain("the results settle") { tab.contents.snapshot.count == 3 && !tab.contents.isArranging }
        let report = fixture.id("Documents/report.pdf")
        let row = try #require(tab.directory?.table.index(of: report))
        tab.selection.select(report)

        // F2 on a result.
        #expect(tab.rename.begin(item: report))
        #expect(await tab.rename.commit("report 2026.pdf") == .done)
        let renameJob = try #require(fixture.fakes.runner.submittedJobs.last?.id)
        let newPath = fixture.home + "/Documents/report 2026.pdf"
        fixture.fakes.runner.finish(renameJob, outcome: OperationOutcome(affectedItems: [URL(filePath: newPath)],
                                                                         undo: undoRecord(.rename, from: fixture.home + "/Documents/report.pdf", to: newPath)))
        _ = await fixture.app.operations.completion(of: renameJob)
        let renamed = ItemID(url: URL(filePath: newPath))
        try await eventuallyOnMain("the row follows the rename") {
            tab.contents.snapshot.contains(renamed) && !tab.contents.snapshot.contains(report) && !tab.contents.isArranging
        }
        #expect(tab.directory?.table.index(of: renamed) == row, "the result keeps its row")
        #expect(tab.contents.snapshot.item(withID: renamed)?.displayName == "report 2026.pdf")
        #expect(tab.contents.snapshot.count == 3)
        try await eventuallyOnMain("the renamed result stays selected") { tab.selection.selectedIDs == [renamed] }

        // Move to Trash.
        let final = fixture.id("Documents/report-final.pdf")
        tab.selection.select(final)
        let order = tab.contents.snapshot.itemIDs
        let position = try #require(order.firstIndex(of: final))
        let expectedNext = position + 1 < order.count ? order[position + 1] : order[position - 1]
        let trashJob = try #require(await fixture.app.operations.moveToTrash([fixture.url("Documents/report-final.pdf")]))
        let trashed = UndoRecord(kind: .moveToTrash, items: [UndoRecord.Item(before: .path(.init(path: fixture.home + "/Documents/report-final.pdf")),
                                                                               after: .trash(.init(path: fixture.home + "/.Trash/report-final.pdf")))],
                                 date: Date(timeIntervalSinceReferenceDate: 800_000_000))
        fixture.fakes.runner.finish(trashJob, outcome: OperationOutcome(affectedItems: [URL(filePath: fixture.home + "/.Trash/report-final.pdf")], undo: trashed))
        _ = await fixture.app.operations.completion(of: trashJob)
        try await eventuallyOnMain("the trashed row goes") { !tab.contents.snapshot.contains(final) && !tab.contents.isArranging }
        #expect(tab.contents.snapshot.count == 2)
        try await eventuallyOnMain("the next result is selected") { tab.selection.selectedIDs == [expectedNext] }
        #expect(fixture.fakes.search.startedRequests.count == 1, "nothing searched again")
    }

    // MARK: SRCH-028

    /// Live results after the search settled (Spotlight's live query and a crawled scope's
    /// watcher): additions and updates keep the selection and focus; removing the selected
    /// result moves the selection to the next row, as in folders.
    @Test(arguments: [SearchSource.spotlight, .crawler])
    func liveUpdatesAfterTheSearchSettledKeepTheSelection(source: SearchSource) async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        func hit(_ name: String, size: Int64 = 1_024) -> SearchHit {
            SearchHit(item: FileItem.file(fixture.home + "/Documents/" + name, size: size), sources: [source])
        }
        fixture.fakes.search.send(.added(["report.pdf", "report-final.pdf", "report-old.pdf"].map { hit($0) }))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 3)))
        try await eventuallyOnMain("the results settle") { tab.contents.snapshot.count == 3 && !tab.contents.isArranging }
        let selected = fixture.id("Documents/report-final.pdf")
        tab.selection.select(selected)
        #expect(tab.selection.focusedID == selected)

        fixture.fakes.search.send(.added([hit("report-new.pdf")]))
        try await eventuallyOnMain("a live addition") { tab.contents.snapshot.count == 4 && !tab.contents.isArranging }
        #expect(tab.selection.selectedIDs == [selected] && tab.selection.focusedID == selected)
        fixture.fakes.search.send(.updated([hit("report-final.pdf", size: 9_999)]))
        try await eventuallyOnMain("a live update") { tab.contents.snapshot.item(withID: selected)?.size == 9_999 && !tab.contents.isArranging }
        #expect(tab.selection.selectedIDs == [selected] && tab.selection.focusedID == selected)

        let order = tab.contents.snapshot.itemIDs
        let position = try #require(order.firstIndex(of: selected))
        let expectedNext = position + 1 < order.count ? order[position + 1] : order[position - 1]
        fixture.fakes.search.send(.removed([selected]))
        try await eventuallyOnMain("a live removal") { !tab.contents.snapshot.contains(selected) && !tab.contents.isArranging }
        try await eventuallyOnMain("the next row is selected") { tab.selection.selectedIDs == [expectedNext] }
        #expect(tab.selection.focusedID == expectedNext)
    }

    // MARK: SRCH-030

    @Test func closeSearchGoesBackAndForwardShowsTheResultsAgain() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        #expect(tab.search.isCommitted)
        #expect(fixture.app.stores.searchHistory.storedEntries.map(\.query) == ["report"])
        await tab.search.close()
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")))
        #expect(tab.search.request == nil)
        #expect(tab.history.forward.count == 1)
        _ = await tab.goForward()
        #expect(query(of: tab) == "report")
    }

    @Test func theSessionFollowsBackAndForwardToEarlierSearches() async throws {
        // Search Again In pushes an entry per scope; Back and Forward bring each scope back.
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        let documents = SearchScope(location: fixture.location("Documents"))
        #expect(tab.search.scope == documents)
        await tab.search.changeScope(.thisMac, pushesHistoryEntry: true)
        #expect(tab.search.scope == .thisMac)
        _ = await tab.goBack()
        #expect(query(of: tab) == "report")
        #expect(tab.search.scope == documents, "Back returns to the Documents search with its scope")
        #expect(tab.search.request?.scope == fixture.location("Documents"))
        #expect(tab.search.queryText == "report" && tab.search.isCommitted)
        _ = await tab.goForward()
        #expect(tab.search.scope == .thisMac)
        // A later refinement starts from the scope shown now.
        await tab.search.search("report final", commit: true)
        #expect(fixture.fakes.search.startedRequests.last?.scope == .thisMac)
    }

    @Test func searchConnectorsShowTheirWebResultsAsLinks() async throws {
        // SRCH-094: Search Again In ▸ <connector> runs the query through the connector.
        let (fixture, tab) = try await setup()
        let connector = SearchConnector(shortName: "Contoso Docs", template: "https://docs.example.com/rss?q={searchTerms}")
        let page = try #require(URL(string: "https://docs.example.com/report"))
        fixture.fakes.searchConnectors.set([OpenSearchResult(title: "Quarterly report", url: page, date: fixture.scheduler.date)], for: connector)
        await tab.search.search("report", commit: true)
        #expect(fixture.fakes.searchConnectors.queries.isEmpty, "no network request before the connector runs")
        await tab.search.runConnector(connector)
        #expect(tab.search.connector == connector)
        guard case .search(let request) = tab.location else {
            Issue.record("expected the connector search")
            return
        }
        #expect(request.connector == connector && request.query == "report")
        try await eventuallyOnMain("the results arrive") { tab.contents.snapshot.count == 1 }
        let link = try #require(tab.contents.snapshot.items.first)
        #expect(link.name == "Quarterly report")
        #expect(link.extra[.location] == .string("docs.example.com"))
        #expect(VirtualItems.target(of: link) == .openURL(page), "opening a result opens the page in the browser")
        #expect(fixture.fakes.searchConnectors.queries.map(\.query) == ["report"])
        #expect(tab.search.run?.isSettled == true && tab.search.run?.hitCount == 1)
        #expect(LocalizationOverride.withLanguage("en") { fixture.app.titles.info(for: tab.location, cachedTitle: nil).baseTitle }
            == "report – Search Results in Contoso Docs")
        #expect(!tab.location.isSameLocation(as: .search(SearchRequest(query: "report", scope: .network))), "a connector search is its own location")
        // A new query asks the same connector; Back returns to the file results.
        await tab.search.search("budget", commit: true)
        try await eventuallyOnMain("the connector runs again") { fixture.fakes.searchConnectors.queries.map(\.query) == ["report", "budget"] }
        #expect(tab.search.connector == connector)
        _ = await tab.goBack()
        #expect(tab.search.connector == nil && query(of: tab) == "report")
    }

    @Test func aConnectorThatDoesNotAnswerFailsTheSearch() async throws {
        let (fixture, tab) = try await setup()
        let connector = SearchConnector(shortName: "Offline", template: "https://offline.example.com/rss?q={searchTerms}")
        fixture.fakes.searchConnectors.setFailure(ExplorerError(.network(.unreachable)), for: connector)
        await tab.search.search("report", commit: true)
        await tab.search.runConnector(connector)
        try await eventuallyOnMain("the failure is shown") { tab.search.run?.failure != nil || tab.placeholder != nil }
        #expect(tab.search.isRunning == false)
    }

    @Test func homeSearchesListFavoritesAndRecentFilesFirst() async throws {
        // SRCH-014: Favorites, then Recent, then everything else by relevance.
        let fixture = try await ModelFixture.make()
        let favorite = try fixture.realFile("Documents/report-favorite.pdf")
        let recent = try fixture.realFile("Desktop/report-recent.txt")
        _ = try fixture.realFile("Desktop/notes.txt")
        _ = await fixture.app.stores.favorites.add(favorite)
        _ = await fixture.app.stores.recentItems.recordFileOpened(recent)
        fixture.app.home.activate()
        await fixture.app.home.waitUntilLoaded()
        let window = await fixture.app.openWindow(at: .home)
        let tab = try #require(window.activeTab)
        try await fixture.waitUntilLoaded(tab)
        await tab.search.search("report", commit: true)
        #expect(tab.search.request?.scope == .home)
        try await eventuallyOnMain("Home's matches show at once") { tab.contents.snapshot.count == 2 }
        let other = SearchHit(item: FileItem.file(fixture.home + "/Pictures/report-other.png"), sources: [.spotlight], rank: 900)
        let duplicate = SearchHit(item: FileItem.file(favorite.modelPath), sources: [.spotlight], rank: 10)
        fixture.fakes.search.send(.added([other, duplicate]))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 3)))
        try await eventuallyOnMain("the results are ranked") {
            tab.contents.snapshot.items.map(\.name) == ["report-favorite.pdf", "report-recent.txt", "report-other.png"]
        }
    }

    @Test func goingBackToTheFolderClearsTheSearchBox() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        _ = await tab.goBack()
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")))
        #expect(tab.search.request == nil && tab.search.queryText.isEmpty && tab.search.scope == nil)
        // A new search starts in the folder shown, not in the previous search's scope.
        await tab.search.search("notes", commit: true)
        #expect(fixture.fakes.search.startedRequests.last?.scope == fixture.location("Documents"))
        _ = await tab.goBack()
        _ = await tab.goForward()
        #expect(tab.search.queryText == "notes")
    }

    // MARK: SRCH-107

    @Test func refinementsFilterTheSettledResultsAtOnce() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        fixture.fakes.search.send(.added(hits(fixture, ["report.pdf", "report-final.pdf"])), query: "report")
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 2)), query: "report")
        try await eventuallyOnMain { tab.search.run?.isSettled == true && tab.contents.snapshot.count == 2 }

        await tab.search.search("report final", commit: false)
        #expect(query(of: tab) == "report final")
        try await eventuallyOnMain { tab.contents.snapshot.items.map(\.name) == ["report-final.pdf"] }
        #expect(fixture.fakes.search.startedRequests.last?.query == "report final", "the refinement re-runs in the background")
    }

    @Test func changingTheScopeRerunsAndRemembersExplicitChoices() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        await tab.search.changeScope(.thisMac, remember: .thisMac)
        #expect(tab.search.scope == .thisMac)
        #expect(fixture.fakes.search.startedRequests.last?.scope == .thisMac)
        try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.uiSearchPreviousScope] == .thisMac }
        #expect(fixture.app.searchScopeMemory.kind == .thisMac)

        let started = fixture.fakes.search.startedRequests.count
        await tab.search.changeOptions { $0.includesSubfolders = false }
        #expect(tab.search.request?.options.includesSubfolders == false)
        try await eventuallyOnMain { fixture.fakes.search.startedRequests.count == started + 1 }
    }

    @Test func stopKeepsTheResultsAndRerunStartsAgain() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        fixture.fakes.search.send(.added(hits(fixture, ["report.pdf"])), query: "report")
        try await eventuallyOnMain { tab.contents.snapshot.count == 1 }
        #expect(tab.search.isRunning)
        tab.search.stop()
        #expect(!tab.search.isRunning)
        #expect(tab.contents.snapshot.count == 1)
        let started = fixture.fakes.search.startedRequests.count
        tab.refresh()
        #expect(fixture.fakes.search.startedRequests.count == started + 1)
    }

    // MARK: SEARCH-G002

    @Test func scopeMemoryAppliesOnlyWithThePreviousSetting() async throws {
        let (fixture, tab) = try await setup(settings: [AppSettings.Keys.searchDefaultScope.name: .string("previous")])
        let memory = fixture.app.searchScopeMemory
        #expect(memory.kind == nil)
        let folder = fixture.location("Documents")
        #expect(memory.initialScope(at: folder, locationName: "Documents", hasSharedVolumes: false).scope == SearchScope(location: folder))
        memory.remember(.currentFolderOnly)
        try await eventuallyOnMain { memory.kind == .currentFolderOnly }
        #expect(memory.initialScope(at: folder, locationName: "Documents", hasSharedVolumes: false).scope == SearchScope(location: folder, includesSubfolders: false))
        memory.remember(.shared)
        try await eventuallyOnMain { memory.kind == .shared }
        #expect(memory.initialScope(at: folder, locationName: "Documents", hasSharedVolumes: false).scope == SearchScope(location: folder),
                "Shared falls back to the folder without shared volumes")
        #expect(memory.initialScope(at: folder, locationName: "Documents", hasSharedVolumes: true).scope == .shared)
        #expect(memory.initialScope(at: .thisMac, locationName: "This Mac", hasSharedVolumes: false).scope == .thisMac, "fixed scopes win")

        memory.remember(.thisMac)
        try await eventuallyOnMain { memory.kind == .thisMac }
        await tab.search.search("report", commit: true)
        #expect(tab.search.scope == .thisMac)
    }

    // MARK: A11Y-G023

    @Test func announcementTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(SearchAnnouncements.resultsText(count: 23) == "23 results")
            #expect(SearchAnnouncements.resultsText(count: 1) == "1 result")
            #expect(SearchAnnouncements.resultsText(count: 0) == "No items match your search.")
            #expect(SearchAnnouncements.moreResultsText(count: 2) == "2 more results")
            #expect(SearchAnnouncements.searchingText(scopeName: "Documents") == "Searching Documents")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(SearchAnnouncements.resultsText(count: 23) == "23 Ergebnisse")
            #expect(SearchAnnouncements.moreResultsText(count: 1) == "1 weiteres Ergebnis")
            #expect(SearchAnnouncements.searchingText(scopeName: "Dokumente") == "„Dokumente“ wird durchsucht")
        }
    }

    @Test func searchesAnnounceProgressResultsAndLateAdditions() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let (fixture, tab) = try await setup()
            fixture.scheduler.advance(by: 1)
            await tab.search.search("report", commit: true)
            fixture.scheduler.advance(by: SearchAnnouncements.progressDelay + 0.1)
            #expect(fixture.fakes.announcements.texts.last == "Searching Documents")
            fixture.fakes.search.send(.added(hits(fixture, ["report.pdf", "report-final.pdf"])), query: "report")
            fixture.fakes.search.send(.finished(SearchSummary(hitCount: 2)), query: "report")
            try await eventuallyOnMain("results announced") {
                fixture.scheduler.advance(by: 0.1)
                return fixture.fakes.announcements.texts.contains("2 results")
            }
            let late = FileItem.file(fixture.home + "/Documents/report-old.pdf")
            fixture.fakes.search.send(.added([SearchHit(item: late, sources: [.spotlight])]), query: "report")
            try await eventuallyOnMain("late results announced") {
                fixture.scheduler.advance(by: 0.1)
                return fixture.fakes.announcements.texts.contains("1 more result")
            }
        }
    }
}
