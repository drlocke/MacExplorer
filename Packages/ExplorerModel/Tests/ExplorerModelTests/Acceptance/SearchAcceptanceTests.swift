import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Acceptance criteria of searching (CHECK §6) that the model owns.
@MainActor
@Suite("Search acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct SearchAcceptanceTests {
    private func setup(settings: [String: SettingValue] = [:]) async throws -> (ModelFixture, TabModel) {
        let fixture = try await ModelFixture.make(settings: settings)
        fixture.files(["report.pdf", "report-final.pdf", "notes.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        fixture.app.keyWindowID = window.id
        return (fixture, try #require(window.activeTab))
    }

    private func hits(_ fixture: ModelFixture, _ names: [String], folder: String = "Documents") -> [SearchHit] {
        names.map { SearchHit(item: FileItem.file(fixture.home + "/" + folder + "/" + $0), sources: [.crawler]) }
    }

    private func settle(_ fixture: ModelFixture, _ tab: TabModel, query: String, _ names: [String]) async throws {
        fixture.fakes.search.send(.added(hits(fixture, names)), query: query)
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: names.count)), query: query)
        try await eventuallyOnMain("results of \(query)") { tab.search.run?.isSettled == true && tab.contents.snapshot.count == names.count }
    }

    // MARK: SRCH-031

    @Test func showingHiddenItemsRerunsTheShownSearchWithoutRetyping() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        try await settle(fixture, tab, query: "report", ["report.pdf"])
        #expect(fixture.fakes.search.startedSettings.last?.showsHiddenItems == false)
        let runs = fixture.fakes.search.startedRequests.count

        try await fixture.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        try await eventuallyOnMain("the search runs again") { fixture.fakes.search.startedRequests.count == runs + 1 }
        #expect(fixture.fakes.search.startedRequests.last?.query == "report", "the same query, not retyped")
        #expect(fixture.fakes.search.startedSettings.last?.showsHiddenItems == true)
        let hidden = SearchHit(item: FileItem.file(fixture.home + "/Documents/.hidden-report.txt", flags: [.hidden]), sources: [.crawler])
        fixture.fakes.search.send(.added(hits(fixture, ["report.pdf"]) + [hidden]), query: "report")
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 2)), query: "report")
        try await eventuallyOnMain("the hidden match appears") { tab.contents.snapshot.items.contains { $0.name == ".hidden-report.txt" } }
        #expect(tab.history.back.count == 1, "no new history entry")

        // Turning them off again re-runs once more; a folder tab is not re-run.
        try await fixture.set(false, for: AppSettings.Keys.viewShowHiddenItems)
        try await eventuallyOnMain("the search runs again") { fixture.fakes.search.startedRequests.count == runs + 2 }
        #expect(fixture.fakes.search.startedSettings.last?.showsHiddenItems == false)
    }

    // MARK: SEARCH-G002

    @Test func trashTagCustomRestoredAndLinkedScopesLeaveTheRememberedScope() async throws {
        let (fixture, tab) = try await setup(settings: [AppSettings.Keys.searchDefaultScope.name: .string("previous")])
        let memory = fixture.app.searchScopeMemory
        memory.remember(.thisMac)
        try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.uiSearchPreviousScope] == .thisMac }
        func unchanged(_ message: String) async {
            await fixture.settle()
            #expect(memory.kind == .thisMac, "\(message)")
            #expect(fixture.app.settings[AppSettings.Keys.uiSearchPreviousScope] == .thisMac, "\(message)")
        }

        // A search inside the Trash.
        _ = await tab.navigate(to: .trash)
        await tab.search.search("old", commit: true)
        #expect(tab.search.scope?.location == .trash)
        await unchanged("Trash search")

        // A search inside a tag view.
        _ = await tab.navigate(to: .tag(TagRef(name: "Red")))
        await tab.search.search("invoice", commit: true)
        await unchanged("tag view search")

        // Search Again In ▸ Custom… picks folders without remembering them.
        let custom = SearchScope(location: fixture.location("Pictures"))
        await tab.search.changeScope(custom, remember: nil, pushesHistoryEntry: true)
        #expect(tab.search.scope == custom)
        await unchanged("Search Again In ▸ Custom…")

        // A restored search and one opened from a macexplorer:// link.
        let restored = SearchScope(location: fixture.location("Downloads")).request(query: "restored", options: SearchOptions(includesSubfolders: false))
        tab.search.restore(request: restored)
        await unchanged("restored scope")
        _ = await fixture.app.openRouter.route(.locations([.search(restored)]))
        await unchanged("linked scope")
    }

    // MARK: SEARCH-G010

    @Test func typingInATagViewFiltersItsItemsBeforeTheQueryArrives() async throws {
        let fixture = try await ModelFixture.make()
        let red = TagRef(name: "Rot")
        let tab = try await fixture.open(.tag(red), untilFinal: false)
        let tagged = ["Rechnung März.pdf", "Rechnung April.pdf", "Urlaub.jpg"].map { name in
            FileItem(url: URL(filePath: fixture.home + "/Documents/" + name), kind: .file, tags: [FinderTag(name: "Rot")])
        }
        fixture.fakes.search.send(.added(tagged.map { SearchHit(item: $0, sources: [.spotlight]) }))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 3)))
        try await fixture.waitForItems(of: tab) { $0.count == 3 }
        LocalizationOverride.withLanguage("en") { #expect(tab.search.placeholder == "Search “Rot”") }
        LocalizationOverride.withLanguage("de") { #expect(tab.search.placeholder == "„Rot“ durchsuchen") }

        await tab.search.search("rechnung", commit: false)
        guard case .search(let request) = tab.location else {
            Issue.record("a search inside the tag")
            return
        }
        #expect(request.scope == .tag(red))
        // The two matching tagged items are shown from memory; the query has not answered yet.
        try await eventuallyOnMain("filtered before the re-query") {
            Set(tab.contents.snapshot.items.map(\.name)) == ["Rechnung März.pdf", "Rechnung April.pdf"]
        }
        #expect(fixture.fakes.search.startedRequests.last?.query == "rechnung", "the query runs behind them")
        // ⎋ (Close Search) returns to the full tag list.
        await tab.search.close()
        #expect(tab.location == .tag(red))
    }

    /// SEARCH-G010: This Mac in the scope bar of a refined tag view drops the tag condition:
    /// matches without the tag appear and the breadcrumb is a This Mac search.
    @Test func choosingThisMacInARefinedTagViewDropsTheTag() async throws {
        let fixture = try await ModelFixture.make()
        let red = TagRef(name: "Rot")
        let tab = try await fixture.open(.tag(red), untilFinal: false)
        let tagged = FileItem(url: URL(filePath: fixture.home + "/Documents/Rechnung März.pdf"), kind: .file, tags: [FinderTag(name: "Rot")])
        fixture.fakes.search.send(.added([SearchHit(item: tagged, sources: [.spotlight])]))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 1)))
        try await fixture.waitForItems(of: tab) { $0.count == 1 }
        await tab.search.search("rechnung", commit: true)
        guard case .search(let refined) = tab.location, refined.scope == .tag(red) else {
            Issue.record("a search inside the tag: \(tab.location)")
            return
        }
        let crumbsBefore = BreadcrumbModel(location: tab.location, context: fixture.app.breadcrumbContext).segments
        #expect(crumbsBefore.contains { $0.kind == .tag }, "the refined tag view's breadcrumb names the tag")

        await tab.search.changeScope(SearchScope(location: .thisMac), remember: .thisMac)
        guard case .search(let request) = tab.location else {
            Issue.record("a This Mac search: \(tab.location)")
            return
        }
        #expect(request.scope == .thisMac)
        #expect(request.query == "rechnung")
        let started = try #require(fixture.fakes.search.startedRequests.last)
        #expect(started.scope == .thisMac, "the query runs without the tag condition")
        let untagged = FileItem(url: URL(filePath: fixture.home + "/Downloads/Rechnung Mai.pdf"), kind: .file)
        fixture.fakes.search.send(.added([SearchHit(item: tagged, sources: [.spotlight]), SearchHit(item: untagged, sources: [.spotlight])]))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 2)))
        try await eventuallyOnMain("untagged matches appear") {
            Set(tab.contents.snapshot.items.map(\.name)) == ["Rechnung März.pdf", "Rechnung Mai.pdf"] && !tab.contents.isArranging
        }
        let crumbs = BreadcrumbModel(location: tab.location, context: fixture.app.breadcrumbContext).segments
        #expect(!crumbs.contains { $0.kind == .tag }, "no tag crumb any more")
        #expect(crumbs.first?.location == .thisMac, "\(crumbs.map(\.title))")
        #expect(crumbs.last?.kind == .searchResults)
    }

    /// SEARCH-G010: ⎋ (Close Search) in a refined tag view restores the full tag list with the
    /// selection it had.
    @Test func closingTheSearchRestoresTheTagListWithItsSelection() async throws {
        let fixture = try await ModelFixture.make()
        let red = TagRef(name: "Rot")
        let tab = try await fixture.open(.tag(red), untilFinal: false)
        let tagged = ["Rechnung März.pdf", "Rechnung April.pdf", "Urlaub.jpg"].map { name in
            FileItem(url: URL(filePath: fixture.home + "/Documents/" + name), kind: .file, tags: [FinderTag(name: "Rot")])
        }
        fixture.fakes.search.send(.added(tagged.map { SearchHit(item: $0, sources: [.spotlight]) }))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 3)))
        try await fixture.waitForItems(of: tab) { $0.count == 3 }
        tab.selection.select(tagged[2].id)

        await tab.search.search("rechnung", commit: true)
        try await eventuallyOnMain("filtered") { Set(tab.contents.snapshot.items.map(\.name)) == ["Rechnung März.pdf", "Rechnung April.pdf"] }
        await tab.search.close()
        #expect(tab.location == .tag(red))
        // The tag view runs again behind its remembered state.
        fixture.fakes.search.send(.added(tagged.map { SearchHit(item: $0, sources: [.spotlight]) }))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 3)))
        try await eventuallyOnMain("the full tag list is back") { tab.contents.snapshot.count == 3 && !tab.contents.isArranging }
        try await eventuallyOnMain("with its selection") { tab.selection.selectedIDs == [tagged[2].id] }
        #expect(!tab.search.isActive)
    }

    // MARK: SRCH-007

    @Test func forwardShowsTheResultsAtOnceAndTabsKeepTheirOwnSearch() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("report", commit: true)
        try await settle(fixture, tab, query: "report", ["report.pdf", "report-final.pdf"])
        tab.selection.select(fixture.id("Documents/report-final.pdf"))

        _ = await tab.goBack()
        #expect(tab.location == fixture.location("Documents"))
        #expect(tab.search.rememberedResultCount == 1)
        let runs = fixture.fakes.search.startedRequests.count
        _ = await tab.goForward()
        // The results are there before the search (re-run behind them) answers.
        try await eventuallyOnMain("results from the snapshot") { tab.contents.snapshot.count == 2 }
        #expect(fixture.fakes.search.startedRequests.count == runs + 1, "the search runs again behind the snapshot")
        try await eventuallyOnMain("the selection is restored") { tab.selection.selectedIDs == [fixture.id("Documents/report-final.pdf")] }

        // A second tab keeps its own query, results and selection across switches.
        let window = try #require(tab.window)
        let other = window.openTab(at: fixture.location("Documents"), activate: true)
        try await fixture.waitUntilLoaded(other)
        await other.search.search("notes", commit: true)
        fixture.fakes.search.send(.added(hits(fixture, ["notes.txt"])), query: "notes")
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 1)), query: "notes")
        try await eventuallyOnMain { other.contents.snapshot.count == 1 }
        other.selection.select(fixture.id("Documents/notes.txt"))
        for _ in 0..<2 {
            window.select(tab)
            window.select(other)
        }
        window.select(tab)
        #expect(tab.search.queryText == "report" && other.search.queryText == "notes")
        #expect(Set(tab.contents.snapshot.items.map(\.name)) == ["report.pdf", "report-final.pdf"])
        #expect(other.contents.snapshot.items.map(\.name) == ["notes.txt"])
        #expect(tab.selection.selectedIDs == [fixture.id("Documents/report-final.pdf")])
        #expect(other.selection.selectedIDs == [fixture.id("Documents/notes.txt")])
    }

    // MARK: SRCH-017

    @Test func openingAnArchiveResultShowsTheArchiveFolderWithTheEntrySelected() async throws {
        var archive: URL?
        let fixture = try await ModelFixture.make { fakes, root in
            let url = URL(filePath: root + "/Users/alex/Downloads/archive.zip")
            archive = url
            fakes.fileSystem.addFile(url.modelPath, size: 4_096)
            fakes.archiveListing.setEntries([
                ArchiveEntry(path: "sub/invoice.pdf", size: 2_000, compressedSize: 1_500),
                ArchiveEntry(path: "sub/other.txt", size: 10, compressedSize: 10),
            ], of: url)
        }
        let zip = try #require(archive)
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        await tab.search.search("invoice", commit: true)
        let entryID = ItemID(rawValue: "archive:" + zip.standardizedFileURL.path(percentEncoded: false) + "#sub/invoice.pdf")
        let result = FileItem(id: entryID, url: zip, name: "invoice.pdf", kind: .archiveEntry, archivePath: "sub/invoice.pdf")
        fixture.fakes.search.send(.added([SearchHit(item: result, sources: [.archive])]), query: "invoice")
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 1)), query: "invoice")
        try await eventuallyOnMain { tab.contents.snapshot.count == 1 }

        await fixture.app.openIntents.open([result], in: tab)
        #expect(tab.location == .archive(archiveURL: zip, innerPath: "sub"))
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("the entry is selected") { tab.selection.selectedIDs == [entryID] }
        #expect(!fixture.fakes.quickLook.recordedCalls.contains { $0.hasPrefix("extract:") }, "nothing is extracted")
        // In the archive's own view the entry still opens as a copy (DEV-080).
        #expect(fixture.app.openIntents.intent(for: result, gesture: .primary) == .openArchiveEntry(archive: zip, entry: "sub/invoice.pdf"))
    }

    // MARK: SRCH-094

    @Test func openingAnOpenSearchDescriptionAddsAConnector() async throws {
        let fixture = try await ModelFixture.make()
        let tab = try #require(try await fixture.openWindow(at: "Downloads").activeTab)
        let description = """
        <?xml version="1.0" encoding="UTF-8"?>
        <OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
          <ShortName>Example Docs</ShortName>
          <Description>Searches the example documentation.</Description>
          <Url type="application/rss+xml" template="https://docs.example.com/search?q={searchTerms}&amp;format=rss"/>
        </OpenSearchDescription>
        """
        let path = fixture.home + "/Downloads/Example Docs.osdx"
        let file = fixture.fileSystem.addFile(path)
        fixture.fileSystem.setContents(Data(description.utf8), of: path)
        #expect(fixture.app.openIntents.intent(for: file, gesture: .primary) == .addSearchConnector(file.url))

        await fixture.app.openIntents.open([file], in: tab)
        let connector = try #require(fixture.app.stores.searchConnectors.connectors.first)
        #expect(connector.shortName == "Example Docs")
        #expect(connector.template == "https://docs.example.com/search?q={searchTerms}&format=rss")
        #expect(fixture.fakes.searchConnectors.queries.isEmpty, "no network request until the user runs it")
        #expect(fixture.fakes.applications.opened.isEmpty, "the description is not opened in another app")
        LocalizationOverride.withLanguage("en") {
            #expect(OpenIntentResolver.searchConnectorAddedText(name: "Example Docs")
                == "Added the search connector “Example Docs”. It’s under Search Again In.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(OpenIntentResolver.searchConnectorAddedText(name: "Example Docs")
                == "Der Suchconnector „Example Docs“ wurde hinzugefügt. Du findest ihn unter „Erneut suchen in“.")
        }

        // A file that is not a description adds nothing.
        let broken = fixture.home + "/Downloads/Broken.osdx"
        let brokenFile = fixture.fileSystem.addFile(broken)
        fixture.fileSystem.setContents(Data("<html></html>".utf8), of: broken)
        await fixture.app.openIntents.open([brokenFile], in: tab)
        #expect(fixture.app.stores.searchConnectors.connectors.count == 1)
    }

    // MARK: SRCH-099

    @Test func resultsSayWhatMatchedAndWhichBackendsSearched() async throws {
        let (fixture, tab) = try await setup()
        await tab.search.search("budget", commit: true)
        let byContents = SearchHit(item: FileItem.file(fixture.home + "/Documents/report.pdf"), sources: [.spotlight], matchedIn: [.contents])
        let byName = SearchHit(item: FileItem.file(fixture.home + "/Documents/budget.xlsx"), sources: [.crawler], matchedIn: [.name, .contents])
        fixture.fakes.search.send(.added([byContents, byName]), query: "budget")
        fixture.fakes.search.send(.finished(SearchSummary(sourcesUsed: [.spotlight, .crawler], hitCount: 2)), query: "budget")
        try await eventuallyOnMain { tab.search.run?.isSettled == true && tab.contents.snapshot.count == 2 }
        LocalizationOverride.withLanguage("en") {
            #expect(tab.search.matchedInText(for: byContents.item) == "Matched in: Contents")
            #expect(tab.search.matchedInText(for: byName.item) == "Matched in: Name, Contents")
            #expect(tab.search.sourceStatusText == SearchSummary(sourcesUsed: [.spotlight, .crawler], hitCount: 2).sourceStatusText)
            #expect(tab.search.sourceStatusText != nil)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(tab.search.matchedInText(for: byContents.item) == "Übereinstimmung in: Inhalt")
        }
        // Items outside the results and folder tabs have no line.
        #expect(tab.search.matchedInText(for: FileItem.file(fixture.home + "/Documents/notes.txt")) == nil)
        _ = await tab.goBack()
        #expect(tab.search.sourceStatusText == nil)
    }

    // MARK: SRCH-014

    @Test func homeResultsShowTheLocationColumnInsteadOfFolder() async throws {
        let (fixture, folderTab) = try await setup()
        await folderTab.search.search("report", commit: true)
        try await eventuallyOnMain("folder searches keep the Folder column") { folderTab.resolvedView.settings.columns.map(\.key).contains(.folder) }
        #expect(!folderTab.resolvedView.settings.columns.map(\.key).contains(.location))

        let home = try await fixture.open(.home, untilFinal: false)
        await home.search.search("report", commit: true)
        guard case .search(let request) = home.location else {
            Issue.record("a Home search")
            return
        }
        #expect(request.scope == .home)
        try await eventuallyOnMain("the results view resolves") { home.resolvedView.settings.columns.map(\.key).contains(.location) }
        let keys = home.resolvedView.settings.columns.map(\.key)
        #expect(!keys.contains(.folder))
        #expect(keys.first == .name)
        let item = FileItem.file(fixture.home + "/Documents/Invoices/report.pdf")
        let context = PropertyValueContext(homeDirectory: URL(filePath: fixture.home, directoryHint: .isDirectory))
        #expect(item.propertyValue(for: .location, context: context) == .string("~/Documents/Invoices"))
    }

    // MARK: SRCH-018

    @Test func trashSearchesMatchTheOriginalNames() async throws {
        let temp = try TemporaryDirectory(prefix: "TrashSearch")
        let volume = try temp.createFolder("Volume")
        let trash = try temp.createFolder("Volume/.Trash")
        // The Trash renamed the item when it was moved there; the ledger knows its original name.
        let stored = try temp.createFile("Volume/.Trash/Report 10.31.22.pdf", contents: "report")
        _ = try temp.createFile("Volume/.Trash/Holiday.jpg", contents: "photo")
        let record = TrashRecord(trashedPath: ".Trash/Report 10.31.22.pdf", trashVolumeUUID: "BOOT", originalPath: "Documents/Quarterly Report.pdf",
                                 originalVolumeUUID: "BOOT", dateDeleted: Date(timeIntervalSinceReferenceDate: 780_000_000))
        let root = TrashRoot(url: trash, kind: .home, volumeRoot: volume, volumeName: "Macintosh HD", volumeUUID: "BOOT")
        let inventory = TrashInventory(locator: FixedTrashRootLocator(ownRoots: [root]), ledger: { [record] }, volumeRootForUUID: { _ in nil })
        let fixture = try await ModelFixture.make { fakes, _ in fakes.trash = inventory }
        let tab = try await fixture.open(.trash)
        try await fixture.waitForItems(of: tab) { $0.count == 2 }
        LocalizationOverride.withLanguage("en") { #expect(tab.search.placeholder == "Search Trash") }

        await tab.search.search("quarterly", commit: true)
        guard case .search(let request) = tab.location else {
            Issue.record("a Trash search")
            return
        }
        #expect(request.scope == .trash)
        try await eventuallyOnMain("the original name matches before the crawl answers") {
            tab.contents.snapshot.items.map(\.displayName) == ["Quarterly Report.pdf"]
        }
        // The crawl reports the stored item by its trash name: it is not listed twice and never by
        // the name the Trash gave it.
        let crawled = FileItem(id: tab.contents.snapshot.items[0].id, url: stored, kind: .file)
        fixture.fakes.search.send(.added([SearchHit(item: crawled, sources: [.crawler])]), query: "quarterly")
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 1)), query: "quarterly")
        try await eventuallyOnMain { tab.search.run?.isSettled == true }
        #expect(tab.contents.snapshot.items.map(\.displayName) == ["Quarterly Report.pdf"])

        // The name the Trash gave the item does not find it.
        await tab.search.search("10.31", commit: true)
        fixture.fakes.search.send(.added([SearchHit(item: crawled, sources: [.crawler])]), query: "10.31")
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 1)), query: "10.31")
        try await eventuallyOnMain { tab.search.run?.isSettled == true && tab.search.queryText == "10.31" }
        #expect(tab.contents.snapshot.items.isEmpty)

        // A This Mac search gets no trashed items from the model.
        await tab.search.changeScope(.thisMac)
        #expect(fixture.fakes.search.startedRequests.last?.scope == .thisMac)
        await fixture.settle()
        #expect(tab.contents.snapshot.items.isEmpty)
    }

    // MARK: SRCH-001

    @Test func theNetworkPageFiltersItsHostsByNameWithoutRecursion() async throws {
        let fixture = try await ModelFixture.make()
        func host(_ name: String, _ hostName: String) -> DiscoveredHost {
            DiscoveredHost(id: name.lowercased(), name: name, category: .computer, symbolName: "desktopcomputer", hostNames: [hostName],
                           services: [BonjourServiceRecord(id: BonjourServiceID(name: name, type: "_smb._tcp"))], discoveryMethods: [.bonjour])
        }
        fixture.fakes.networkBrowser.setHosts([host("Office NAS", "nas.local"), host("Studio Mac", "studio.local"), host("Office Printer", "printer.local")])
        let tab = try await fixture.open(.network)
        try await fixture.advance(until: "hosts") { fixture.items(of: tab).count == 3 }
        LocalizationOverride.withLanguage("en") { #expect(tab.search.placeholder == "Search Network") }
        let started = fixture.fakes.search.startedRequests.count

        await tab.search.search("office", commit: true)
        guard case .search(let request) = tab.location else {
            Issue.record("a search of the Network page")
            return
        }
        #expect(request.scope == .network)
        #expect(!request.options.includesSubfolders, "no recursion into the hosts")
        try await eventuallyOnMain("the hosts are filtered") {
            Set(tab.contents.snapshot.items.map(\.displayName)) == ["Office NAS", "Office Printer"]
        }
        #expect(fixture.fakes.search.startedRequests.count == started + 1)
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 0)), query: "office")
        try await eventuallyOnMain { tab.search.run?.isSettled == true }
        #expect(Set(tab.contents.snapshot.items.map(\.displayName)) == ["Office NAS", "Office Printer"], "the listing stays when the engine finds nothing")
    }

    // MARK: SEARCH-G009

    @Test func removingTheTagRemovesTheRowAtOnceAndUndoBringsItBack() async throws {
        let fixture = try await ModelFixture.make()
        let red = TagRef(name: "Rot")
        let tab = try await fixture.open(.tag(red), untilFinal: false)
        let items = ["a.pdf", "b.pdf", "c.pdf"].map { name in
            FileItem(url: URL(filePath: fixture.home + "/Documents/" + name), kind: .file, tags: [FinderTag(name: "Rot")])
        }
        fixture.fakes.search.send(.added(items.map { SearchHit(item: $0, sources: [.spotlight]) }))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 3)))
        try await eventuallyOnMain { tab.contents.snapshot.count == 3 }
        tab.selection.select(items[1].id)
        let origin = OperationOrigin(windowID: tab.window?.id, tabID: tab.id)

        // Removing "Rot" from b removes its row before Spotlight reports anything; c is selected.
        let id = try #require(await fixture.app.operations.submit(.writeProperties(targets: [items[1].url], changes: [.removeTags(["rot"])]),
                                                                   origin: origin))
        try await eventuallyOnMain("the row leaves at once") { tab.contents.snapshot.items.map(\.name) == ["a.pdf", "c.pdf"] }
        #expect(tab.selection.selectedIDs == [items[2].id], "the next row is selected")
        // Spotlight's later report of the same removal changes nothing.
        fixture.fakes.search.send(.removed([items[1].id]))
        await fixture.settle()
        #expect(tab.contents.snapshot.items.map(\.name) == ["a.pdf", "c.pdf"])

        // The edit finished with its undo record; ⌘Z brings tag and row back.
        let record = UndoRecord(kind: .setTags, items: [UndoRecord.Item(before: .path(.init(path: items[1].url.modelPath)),
                                                                             after: .path(.init(path: items[1].url.modelPath)))],
                                date: Date(timeIntervalSinceReferenceDate: 810_000_000))
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(affectedItems: [items[1].url], undo: record))
        _ = await fixture.app.operations.completion(of: id)
        #expect(fixture.app.undo.canUndo)
        fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome() }
        _ = await fixture.app.undo.undo()
        try await eventuallyOnMain("the row is back") { tab.contents.snapshot.items.map(\.name).sorted() == ["a.pdf", "b.pdf", "c.pdf"] }

        // A failed tag edit gives the row back as well.
        fixture.fakes.runner.setAutoOutcome(nil)
        let failing = try #require(await fixture.app.operations.submit(.writeProperties(targets: [items[0].url], changes: [.tags([])]), origin: origin))
        try await eventuallyOnMain { !tab.contents.snapshot.items.contains { $0.id == items[0].id } }
        fixture.fakes.runner.fail(failing, failure: OperationFailure(error: ExplorerError(.accessDenied, url: items[0].url), item: items[0].url))
        try await eventuallyOnMain("the row returns") { tab.contents.snapshot.items.contains { $0.id == items[0].id } }

        // Editing other tags leaves the view alone.
        _ = await fixture.app.operations.submit(.writeProperties(targets: [items[2].url], changes: [.removeTags(["Blau"])]), origin: origin)
        await fixture.settle()
        #expect(tab.contents.snapshot.items.contains { $0.id == items[2].id })
    }

    /// SEARCH-G009: dropping files on a tag view's background adds the tag; nothing is moved or
    /// copied, the hover hint reads "Add Tag “Red”" and ⌘Z removes the tag again.
    @Test func droppingFilesOnATagViewAddsTheTagAndUndoRemovesIt() async throws {
        let fixture = try await ModelFixture.make()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        let red = TagRef(name: "Red", color: .red)
        let tab = try await fixture.open(.tag(red), untilFinal: false)
        let files = fixture.files(["plan.pdf", "notes.txt"], in: "Downloads").map(\.url)
        let drag = fixture.app.dragPasteboard
        let target = drag.dropTarget(for: tab.location)
        #expect(target == .tag(red))
        let sources = drag.dropSources(for: files, target: target)
        for modifiers: DropModifiers in [[], .option, .command, .shift] {
            let decision = DropPolicy.decide(sources: sources, target: target, modifiers: modifiers)
            #expect(decision.operation == .addTag(red), "every modifier adds the tag: \(modifiers)")
            #expect(decision.cursorOperation == .generic, "no + badge: the items stay where they are")
        }
        let decision = DropPolicy.decide(sources: sources, target: target, modifiers: [])
        #expect(LocalizationOverride.withLanguage("en") { decision.operation.hoverHint } == "Add Tag “Red”")
        #expect(LocalizationOverride.withLanguage("de") { DropOperation.addTag(TagRef(name: "Rot", color: .red)).hoverHint } == "Tag „Rot“ hinzufügen")

        let before = fixture.fakes.jobs.intents.count
        let origin = OperationOrigin(windowID: tab.window?.id, tabID: tab.id)
        let id = try #require(await drag.perform(.files(files), operation: decision.operation, into: tab.pasteDestination ?? fixture.app.homeDirectory,
                                                 origin: origin))
        let intents = fixture.fakes.jobs.intents.dropFirst(before)
        #expect(intents.count == 1, "one job, no move or copy")
        guard case .writeProperties(let targets, let changes)? = intents.first else {
            Issue.record("expected a tag write, got \(Array(intents))")
            return
        }
        #expect(targets == files)
        #expect(changes == [.addTags([FinderTag(name: "Red", color: .red)])])

        // ⌘Z removes the tag again.
        let record = UndoRecord(action: .addTag("Red"), kind: .setTags,
                                items: files.map { UndoRecord.Item(before: .path(.init(path: $0.modelPath)), after: .path(.init(path: $0.modelPath))) },
                                date: Date(timeIntervalSinceReferenceDate: 810_000_000))
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(affectedItems: files, undo: record))
        _ = await fixture.app.operations.completion(of: id)
        #expect(fixture.app.undo.canUndo)
        #expect(LocalizationOverride.withLanguage("en") { fixture.app.undo.undoMenuTitle }.contains("Red"))
        fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome() }
        _ = await fixture.app.undo.undo()
        #expect(fixture.fakes.undo.builtJobs.last?.record.id == record.id, "the inverse tag edit runs")
        #expect(Set(fixture.fileSystem.children(of: fixture.home + "/Downloads").map(\.name)).isSuperset(of: ["plan.pdf", "notes.txt"]),
                "the files stay in Downloads")
    }

    /// SEARCH-G009: Cut and Paste of a tagged file into another folder keeps its row in the tag
    /// view; the Folder cell shows the new folder at once.
    @Test func cutAndPasteOfATaggedFileKeepsItsRowAndUpdatesItsFolder() async throws {
        let fixture = try await ModelFixture.make()
        let red = TagRef(name: "Rot")
        let tab = try await fixture.open(.tag(red), untilFinal: false)
        let names = ["a.pdf", "b.pdf", "c.pdf"]
        let items = names.map { name in
            fixture.fileSystem.addFile(fixture.home + "/Documents/" + name)
            return FileItem(url: URL(filePath: fixture.home + "/Documents/" + name), kind: .file, tags: [FinderTag(name: "Rot")])
        }
        fixture.fakes.search.send(.added(items.map { SearchHit(item: $0, sources: [.spotlight]) }))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 3)))
        try await eventuallyOnMain { tab.contents.snapshot.count == 3 && !tab.contents.isArranging }
        let row = try #require(tab.directory?.table.index(of: items[1].id))
        let context = PropertyValueContext(homeDirectory: fixture.app.homeDirectory)
        #expect(tab.contents.snapshot.item(withID: items[1].id)?.propertyValue(for: .folderPath, context: context) == .string(fixture.home + "/Documents"))

        let window = try #require(tab.window)
        #expect(fixture.app.clipboard.cut([items[1]], windowID: window.id))
        let pasted = await fixture.app.clipboard.paste(into: fixture.url("Downloads"), origin: OperationOrigin(windowID: window.id))
        guard case .submitted(let id, let isMove) = pasted else {
            Issue.record("the paste runs: \(pasted)")
            return
        }
        #expect(isMove)
        let newPath = fixture.home + "/Downloads/b.pdf"
        let record = UndoRecord(kind: .move, items: [UndoRecord.Item(before: .path(.init(path: items[1].url.modelPath)), after: .path(.init(path: newPath)))],
                                date: Date(timeIntervalSinceReferenceDate: 810_000_000))
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(affectedItems: [URL(filePath: newPath)], undo: record))
        _ = await fixture.app.operations.completion(of: id)
        let moved = ItemID(url: URL(filePath: newPath))
        try await eventuallyOnMain("the row follows the move") { tab.contents.snapshot.contains(moved) && !tab.contents.isArranging }
        #expect(tab.contents.snapshot.count == 3, "the tagged file keeps its row")
        #expect(tab.directory?.table.index(of: moved) == row)
        #expect(tab.contents.snapshot.item(withID: moved)?.propertyValue(for: .folderPath, context: context) == .string(fixture.home + "/Downloads"))
        #expect(tab.contents.snapshot.item(withID: moved)?.tags == [FinderTag(name: "Rot")])
        // Spotlight's later report of the move (removed + added) changes nothing.
        let movedItem = FileItem(url: URL(filePath: newPath), kind: .file, tags: [FinderTag(name: "Rot")])
        fixture.fakes.search.send(.removed([items[1].id]))
        fixture.fakes.search.send(.added([SearchHit(item: movedItem, sources: [.spotlight])]))
        await fixture.settle()
        #expect(tab.contents.snapshot.count == 3)
    }

    // MARK: SEARCH-G014

    @Test func aTagDeletedElsewhereSaysItIsNoLongerUsed() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.tagUsage.set([TagRegistryStore.TagUsage(name: "Rot", itemCount: 1)])
        let red = TagRef(name: "Rot")
        let tab = try await fixture.open(.tag(red), untilFinal: false)
        let item = FileItem(url: URL(filePath: fixture.home + "/Documents/a.pdf"), kind: .file, tags: [FinderTag(name: "Rot")])
        fixture.fakes.search.send(.added([SearchHit(item: item, sources: [.spotlight])]))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 1)))
        try await eventuallyOnMain { tab.contents.snapshot.count == 1 }
        #expect(tab.tagNoLongerUsedMessage == nil)

        // The tag is removed in Finder from its last item: the view says so instead of "empty".
        fixture.fakes.tagUsage.set([])
        fixture.fakes.search.send(.removed([item.id]))
        try await eventuallyOnMain("the no-longer-used state") { tab.tagNoLongerUsedMessage != nil }
        #expect(tab.tagNoLongerUsedMessage == TagLocationProvider.noLongerUsedMessage(tagName: "Rot"))
        LocalizationOverride.withLanguage("en") {
            #expect(TagLocationProvider.noLongerUsedMessage(tagName: "Red") == "The tag “Red” is no longer used on this Mac.")
            #expect(TagLocationProvider.showAllTagsTitle == "Show All Tags")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(TagLocationProvider.noLongerUsedMessage(tagName: "Rot") == "Das Tag „Rot“ wird auf diesem Mac nicht mehr verwendet.")
        }
        await tab.showAllTags()
        #expect(tab.location == .allTags)
        #expect(tab.tagNoLongerUsedMessage == nil)

        // An empty view of a tag that is still in use elsewhere (a favourite) keeps the ordinary empty state.
        fixture.fakes.tagUsage.set([TagRegistryStore.TagUsage(name: "Blau", itemCount: 3)])
        _ = await tab.navigate(to: .tag(TagRef(name: "Blau")))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 0)))
        try await eventuallyOnMain { tab.directory?.loadState == .loaded }
        await fixture.settle()
        #expect(tab.tagNoLongerUsedMessage == nil)
    }

    // MARK: SRCH-065

    @Test func naturalLanguageQueriesAreTranslatedToEditableAQSBeforeTheyRun() async throws {
        let interpreter = ScriptedInterpreter()
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.searchNaturalLanguage.name: .bool(true)]) { fakes, _ in
            fakes.naturalLanguage = NaturalLanguageQueryTranslator(interpreter: interpreter)
        }
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        #expect(tab.search.isNaturalLanguageAvailable && tab.search.readsNaturalLanguage)
        let started = fixture.fakes.search.startedRequests.count

        // Typing does not search the literal words.
        await tab.search.search("pdfs from last week", commit: false)
        #expect(fixture.fakes.search.startedRequests.count == started)
        #expect(!tab.search.isActive)
        // ↩ translates first: the AQS replaces the field text and then runs.
        interpreter.outcome = .success(NaturalLanguageInterpretation(fileExtensions: ["pdf"], modifiedPeriod: .lastWeek))
        await tab.search.search("pdfs from last week", commit: true)
        let aqs = tab.search.queryText
        // The keywords follow the UI language (English or German AQS).
        #expect(aqs.contains("ext:pdf") || aqs.contains("erweiterung:pdf"), "\(aqs)")
        #expect(aqs.lowercased().contains("last week") || aqs.lowercased().contains("letzte woche"), "\(aqs)")
        #expect(tab.search.naturalLanguageQuery == "pdfs from last week")
        #expect(fixture.fakes.search.startedRequests.last?.query == aqs, "the AQS runs as a normal search")
        #expect(tab.search.isQueryEditable)

        // The user edits the AQS: ↩ runs the edited AQS without translating it again.
        let calls = interpreter.callCount
        await tab.search.search(aqs + " budget", commit: false)
        await tab.search.search(aqs + " budget", commit: true)
        #expect(interpreter.callCount == calls)
        #expect(fixture.fakes.search.startedRequests.last?.query == aqs + " budget")

        // A failed translation runs the literal text.
        await tab.search.close()
        interpreter.outcome = .failure(ExplorerError(.unsupported))
        await tab.search.search("invoices from acme", commit: true)
        #expect(tab.search.queryText == "invoices from acme")
        #expect(tab.search.naturalLanguageQuery == nil)
        #expect(fixture.fakes.search.startedRequests.last?.query == "invoices from acme")

        // Without Apple Intelligence the toggle does nothing: the literal text searches as typed.
        interpreter.available = false
        await tab.search.close()
        #expect(!tab.search.isNaturalLanguageAvailable && !tab.search.readsNaturalLanguage)
        await tab.search.search("report", commit: false)
        #expect(fixture.fakes.search.startedRequests.last?.query == "report")
    }
}

/// A language model with a scripted answer (SRCH-065).
private nonisolated final class ScriptedInterpreter: NaturalLanguageInterpreting, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var storedOutcome: Result<NaturalLanguageInterpretation, ExplorerError> = .success(NaturalLanguageInterpretation())
    private var storedAvailable = true
    private var calls = 0

    var outcome: Result<NaturalLanguageInterpretation, ExplorerError> {
        get { lock.withLock { storedOutcome } }
        set { lock.withLock { storedOutcome = newValue } }
    }

    var available: Bool {
        get { lock.withLock { storedAvailable } }
        set { lock.withLock { storedAvailable = newValue } }
    }

    var callCount: Int { lock.withLock { calls } }

    var isAvailable: Bool { available }

    func interpret(_ text: String) async throws -> NaturalLanguageInterpretation {
        let outcome = lock.withLock {
            calls += 1
            return storedOutcome
        }
        return try outcome.get()
    }
}

/// Time budgets of tag views; each test runs alone among the gated tests.
@MainActor
@Suite("Search time budgets", .timeLimit(.minutes(3)), .exclusive) struct SearchBudgetTests {
    // MARK: SEARCH-G014

    @Test func tenThousandTaggedItemsArriveInBatchesWithoutBlockingTheMainThread() async throws {
        let fixture = try await ModelFixture.make()
        let tab = try await fixture.open(.tag(TagRef(name: "Work")), untilFinal: false)
        let items = (0..<10_000).map { index in
            FileItem(url: URL(filePath: fixture.home + "/Projects/File \(index).pdf"), kind: .file, contentType: .pdf, size: 1_000,
                     dateModified: Date(timeIntervalSinceReferenceDate: 780_000_000 + Double(index)), tags: [FinderTag(name: "Work")])
        }
        let hits = items.map { SearchHit(item: $0, sources: [.spotlight]) }
        // The longest main-actor stall while the batches arrive: no batch may cost more than 8 ms.
        let monitor = MainActorStallMonitor()
        monitor.start(pause: nil)
        let clock = ContinuousClock()
        let start = clock.now
        var firstBatch: Duration?
        for batch in stride(from: 0, to: hits.count, by: 500) {
            fixture.fakes.search.send(.added(Array(hits[batch..<min(hits.count, batch + 500)])))
            if firstBatch == nil {
                try await eventuallyOnMain("the first batch is shown") { tab.contents.snapshot.count >= 500 }
                firstBatch = clock.now - start
            }
            await Task.yield()
        }
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: hits.count)))
        try await eventuallyOnMain(timeout: .seconds(10), "every item is shown") { tab.contents.snapshot.count == 10_000 }
        let gathering = clock.now - start
        let longest = await monitor.stop()
        #expect(try #require(firstBatch) <= TestBudget.scaled(.milliseconds(300)), "first batch after \(firstBatch ?? .zero)")
        #expect(gathering <= TestBudget.scaled(.seconds(2)), "gathering took \(gathering)")
        #expect(longest <= TestBudget.scaled(.milliseconds(8)), "the main thread was blocked for \(longest)")
    }

    // MARK: SRCH-020

    @Test func aHundredThousandStreamedHitsAreListedWithoutBlockingTheMainThread() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Archive")
        let window = try await fixture.openWindow(at: "Documents/Archive")
        let tab = try #require(window.activeTab)
        let runner = fixture.fakes.search
        await tab.search.search("report", commit: true)
        try await eventuallyOnMain("the search started") { runner.openStreamCount >= 1 }
        let root = URL(filePath: fixture.home + "/Documents/Archive", directoryHint: .isDirectory)
        let total = 100_000
        // Hits of 40 folders, each with a rank (an extra value of every row).
        let batches: [[SearchHit]] = await Task.detached(priority: .userInitiated) {
            stride(from: 0, to: total, by: 500).map { start in
                (start..<min(start + 500, total)).map { index in
                    let url = root.appending(components: "Year \(index % 40)", String(format: "report %06d.txt", index))
                    return SearchHit(item: FileItem(url: url, kind: .file, contentType: .plainText, size: Int64(index % 9_000),
                                                    dateModified: Date(timeIntervalSinceReferenceDate: 700_000_000 + Double(index))),
                                     sources: [.crawler], matchedIn: [.name])
                }
            }
        }.value
        let monitor = MainActorStallMonitor()
        monitor.start(pause: nil)
        let clock = ContinuousClock()
        let feeder = Task.detached(priority: .userInitiated) {
            for batch in batches {
                runner.send(.added(batch))
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        // The first rows appear while the search runs.
        try await eventuallyOnMain(timeout: .seconds(30), "the first rows") { tab.contents.snapshot.count > 0 }
        #expect(tab.contents.snapshot.count < total, "rows appear before the search finishes")
        await feeder.value
        let fed = clock.now
        runner.send(.finished(SearchSummary(sourcesUsed: [.crawler], hitCount: total)))
        // Appending stays proportional to the new hits: every hit is listed soon after the last.
        try await eventuallyOnMain(timeout: .seconds(60), "every hit is listed") {
            tab.contents.snapshot.count == total && !tab.contents.isArranging
        }
        let listing = clock.now - fed
        let longest = await monitor.stop()
        #expect(tab.directory?.table.count == total)
        #expect(listing <= TestBudget.scaled(.seconds(5)), "the last hits were listed \(listing) after they arrived")
        #expect(longest <= TestBudget.scaled(.milliseconds(50)), "the main thread was blocked for \(longest)")
    }
}
