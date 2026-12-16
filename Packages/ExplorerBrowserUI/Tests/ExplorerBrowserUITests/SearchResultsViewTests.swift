import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// SRCH-021 (the empty result state and what its buttons do), SRCH-025 (a header click in
/// relevance order) and SRCH-108 (results behind every layout, grouping, filters and Quick
/// Look).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct SearchResultsViewTests {
    /// Searches "invoice" in Documents ("Fixture") and returns once the search runs.
    @discardableResult
    private func search(_ fixture: BrowserFixture, _ query: String = "invoice") async throws -> BrowserViewController {
        let controller = try await fixture.open("Documents")
        await fixture.tab.search.search(query, commit: true)
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        return controller
    }

    private func settle(_ fixture: BrowserFixture, _ summary: SettledSearch) async throws {
        switch summary {
        case .crawled: fixture.fakes.search.send(.finished(.init(sourcesUsed: [.crawler], nonIndexedRoots: [URL(filePath: fixture.home + "/Documents")])))
        case .indexed: fixture.fakes.search.send(.finished(.init(sourcesUsed: [.spotlight])))
        }
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain { fixture.tab.search.run?.summary != nil && !fixture.tab.search.isRunning }
        await fixture.settle()
    }

    private enum SettledSearch { case crawled, indexed }

    private func noMatchesActions(_ controller: BrowserViewController) -> [ContentStateAction]? {
        if case .noMatches(let actions) = controller.stateView.state { return actions }
        return nil
    }

    private var currentRequest: (BrowserFixture) -> SearchRequest? {
        { fixture in
            if case .search(let request) = fixture.tab.location { return request }
            return nil
        }
    }

    // MARK: SRCH-021

    @Test func anEmptyCrawledSearchOffersTheFourButtonsInOrder() async throws {
        let fixture = try await BrowserFixture.make(settings: ["search.bypassIndex": .bool(true)])
        let controller = try await search(fixture)
        try await settle(fixture, .crawled)
        try await eventuallyOnMain { self.noMatchesActions(controller) != nil }
        #expect(noMatchesActions(controller) == [.searchThisMac, .searchFileContents, .includeSystemFiles, .searchWeb])
        LocalizationOverride.$language.withValue("de") {
            #expect(ContentStateAction.searchThisMac.title() == "Erneut auf diesem Mac suchen")
            #expect(ContentStateAction.searchFileContents.title() == "Dateiinhalte durchsuchen")
            #expect(ContentStateAction.includeSystemFiles.title() == "Systemdateien einbeziehen")
            #expect(ContentStateAction.searchWeb.title() == "Im Web suchen")
        }
    }

    @Test func anIndexedScopeDoesNotOfferSearchFileContents() async throws {
        let fixture = try await BrowserFixture.make()
        let controller = try await search(fixture)
        try await settle(fixture, .indexed)
        try await eventuallyOnMain { self.noMatchesActions(controller) != nil }
        #expect(noMatchesActions(controller) == [.searchThisMac, .includeSystemFiles, .searchWeb])
        let request = SearchRequest(query: "invoice", scope: fixture.location("Documents"))
        #expect(!BrowserContentState.searchActions(request: request, isFiltered: false, searchedIndex: true).contains(.searchFileContents))
        #expect(BrowserContentState.searchActions(request: request, isFiltered: false, searchedIndex: false).contains(.searchFileContents))
    }

    @Test func searchFileContentsKeepsQueryAndScopeAndShowsTheContentHit() async throws {
        let fixture = try await BrowserFixture.make(settings: ["search.bypassIndex": .bool(true)])
        let notes = fixture.files(["notes.txt"], in: "Documents")[0]
        let controller = try await search(fixture)
        try await settle(fixture, .crawled)
        let started = fixture.fakes.search.startedRequests.count
        controller.perform(.searchFileContents)
        try await eventuallyOnMain { fixture.fakes.search.startedRequests.count > started }
        let request = try #require(fixture.fakes.search.startedRequests.last)
        #expect(request.query == "invoice")
        #expect(request.options.includesFileContents)
        #expect(request.scope == fixture.location("Documents"))
        fixture.fakes.search.send(.added([.init(item: notes, sources: [.crawler])]))
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.crawler], hitCount: 1)))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain { fixture.rowNames == ["notes.txt"] }
        #expect(controller.contentState.showsItems)
    }

    @Test func includeSystemFilesKeepsQueryAndScopeAndShowsThePackageHit() async throws {
        let fixture = try await BrowserFixture.make(settings: ["search.bypassIndex": .bool(true)])
        let inside = fixture.fileSystem.addFile(fixture.home + "/Documents/Tool.app/Contents/Resources/invoice.txt")
        let controller = try await search(fixture)
        try await settle(fixture, .crawled)
        let started = fixture.fakes.search.startedRequests.count
        controller.perform(.includeSystemFiles)
        try await eventuallyOnMain { fixture.fakes.search.startedRequests.count > started }
        let request = try #require(fixture.fakes.search.startedRequests.last)
        #expect(request.query == "invoice")
        #expect(request.options.includesSystemFiles)
        #expect(request.scope == fixture.location("Documents"))
        fixture.fakes.search.send(.added([.init(item: inside, sources: [.crawler])]))
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.crawler], hitCount: 1)))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain { fixture.rowNames == ["invoice.txt"] }
    }

    @Test func searchAgainInThisMacKeepsTheQuery() async throws {
        let fixture = try await BrowserFixture.make(settings: ["search.bypassIndex": .bool(true)])
        let controller = try await search(fixture)
        try await settle(fixture, .crawled)
        controller.perform(.searchThisMac)
        try await eventuallyOnMain { self.currentRequest(fixture)?.scope == .thisMac }
        #expect(currentRequest(fixture)?.query == "invoice")
        // A This Mac search does not offer it again.
        let thisMac = SearchRequest(query: "invoice", scope: .thisMac)
        #expect(!BrowserContentState.searchActions(request: thisMac, isFiltered: false).contains(.searchThisMac))
    }

    @Test func searchTheWebHandsTheQueryURLToTheOpenerAndKeepsTheEmptyState() async throws {
        let fixture = try await BrowserFixture.make(settings: ["search.bypassIndex": .bool(true)])
        let controller = try await search(fixture)
        try await settle(fixture, .crawled)
        let location = fixture.tab.location
        controller.perform(.searchWeb)
        try await eventuallyOnMain { !fixture.fakes.applications.openedAddresses.isEmpty }
        #expect(fixture.fakes.applications.openedAddresses.last?.absoluteString == "https://www.google.com/search?q=invoice")
        #expect(fixture.tab.location == location)
        #expect(noMatchesActions(controller) != nil)
    }

    // MARK: SRCH-025

    @Test func clickingNameInResultsSortsByNameAndShowsTheIndicator() async throws {
        let fixture = try await BrowserFixture.make()
        let items = fixture.files(["b report.txt", "a report.txt"], in: "Documents")
        try await search(fixture, "report")
        fixture.fakes.search.send(.added(items.map { .init(item: $0, sources: [.spotlight]) }))
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.spotlight], hitCount: 2)))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain { fixture.tab.contents.snapshot.count == 2 }
        await fixture.settle()
        let nameCell = try #require(fixture.outline.tableColumns.first?.headerCell as? DetailsHeaderCell)
        #expect(!nameCell.showsSortIndicator)
        #expect(!fixture.tab.viewSettings.preset.showsSortIndicator)
        fixture.details?.headerClicked(.name, addingSortKey: false)
        try await eventuallyOnMain { fixture.tab.viewSettings.preset.showsSortIndicator }
        await fixture.settle()
        #expect(fixture.tab.viewSettings.sort.first?.key == .name)
        #expect(fixture.tab.viewSettings.sort.first?.ascending == true)
        let updated = try #require(fixture.outline.tableColumns.first?.headerCell as? DetailsHeaderCell)
        #expect(updated.showsSortIndicator)
        #expect(updated.sort?.level == 1)
        try await eventuallyOnMain { fixture.rowNames == ["a report.txt", "b report.txt"] }
    }

    // MARK: SRCH-108

    /// A settled search with three results of two types.
    private func results(_ fixture: BrowserFixture) async throws -> [FileItem] {
        let items = [fixture.fileSystem.addFile(fixture.home + "/Documents/invoice 1.pdf", typeDescription: "PDF document"),
                     fixture.fileSystem.addFile(fixture.home + "/Documents/invoice 2.pdf", typeDescription: "PDF document"),
                     fixture.fileSystem.addFile(fixture.home + "/Downloads/invoice.txt", typeDescription: "Text Document")]
        try await search(fixture)
        fixture.fakes.search.send(.added(items.map { .init(item: $0, sources: [.spotlight]) }))
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.spotlight], hitCount: items.count)))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain { fixture.tab.contents.snapshot.count == items.count }
        await fixture.settle()
        return items
    }

    @Test func everyLayoutShowsTheSameResults() async throws {
        let fixture = try await BrowserFixture.make()
        let items = try await results(fixture)
        let expected = Set(items.map(\.id))
        #expect(Set(fixture.details?.tree.rows.compactMap(\.itemID) ?? []) == expected)
        for layout in ViewLayout.allCases where layout != .details {
            try await fixture.switchLayout(layout)
            let grid = try #require(fixture.grid, "\(layout)")
            let shown = Set(items.filter { grid.position(of: $0.id) != nil }.map(\.id))
            #expect(shown == expected, "\(layout)")
        }
        try await fixture.switchLayout(.details)
        #expect(Set(fixture.details?.tree.rows.compactMap(\.itemID) ?? []) == expected)
    }

    @Test func groupingByTypeAndColumnFiltersWorkInResults() async throws {
        let fixture = try await BrowserFixture.make()
        _ = try await results(fixture)
        fixture.tab.updateView { $0.groupBy = .type }
        try await eventuallyOnMain { fixture.details?.tree.isGrouped == true }
        await fixture.settle()
        let groups = fixture.details?.tree.roots.compactMap(\.group?.label) ?? []
        #expect(groups.count == 2)
        fixture.tab.updateView { $0.groupBy = nil }
        try await eventuallyOnMain { fixture.details?.tree.isGrouped == false }
        fixture.tab.columnFilters = [ColumnFilterSelection(key: .type, selectedBuckets: ["type:pdf document"])]
        try await eventuallyOnMain { fixture.tab.contents.snapshot.count == 2 }
        await fixture.settle()
        #expect(Set(fixture.rowNames) == ["invoice 1.pdf", "invoice 2.pdf"])
    }

    @Test func spaceOpensQuickLookForTheSelectedResult() async throws {
        let fixture = try await BrowserFixture.make()
        let items = try await results(fixture)
        let controller = try #require(fixture.controller)
        fixture.focusList()
        fixture.tab.selection.select(items[2].id)
        await fixture.settle()
        let recorder = fixture.record([.fileQuickLook])
        fixture.press(0x31, " ")
        try await eventuallyOnMain { recorder.commands == [.fileQuickLook] }
        #expect(recorder.performed.first?.1.items.map(\.id) == [items[2].id])
        // The tab's panel host shows the result.
        let resolved = await fixture.app.quickLook.snapshot(for: fixture.tab)
        let snapshot = try #require(resolved)
        #expect(controller.toggleQuickLook(snapshot))
        #expect(controller.isQuickLookVisible)
        #expect(controller.quickLook.currentItem?.itemID == items[2].id)
        controller.closeQuickLook()
    }
}
