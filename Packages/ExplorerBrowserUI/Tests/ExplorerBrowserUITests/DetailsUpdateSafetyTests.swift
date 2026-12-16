import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// The Details outline survives structural changes that arrive before its window was ever drawn:
/// the first update block switches the header to view-based and asks for the rows AppKit knows,
/// which must still exist then (a rename onto an existing name removed a row and trapped with
/// "Index out of range").
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DetailsUpdateSafetyTests {
    @Test func aRowRemovedBeforeTheWindowWasDrawnLeavesTheOutlineConsistent() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        #expect(fixture.hostWindow?.isVisible == false, "the window was never shown")
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents") > 0 }
        let reloads = details.reloadCount
        let removed = URL(filePath: fixture.home + "/Documents/b.txt")
        fixture.fileSystem.remove(removed.path)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [removed]), in: fixture.home + "/Documents")
        try await eventuallyOnMain("the row is removed") { fixture.rowNames == ["a.txt", "c.txt"] }
        #expect(details.reloadCount == reloads, "removed in place")
        #expect(fixture.outline.numberOfRows == 2)
        for row in 0..<fixture.outline.numberOfRows {
            let node = try #require(fixture.outline.item(atRow: row) as? DetailsNode)
            #expect(node !== DetailsNode.vacant)
            #expect(details.tree.item(of: node) != nil)
        }
        // Several removals and additions in a row keep it consistent too.
        let added = fixture.fileSystem.addFile(fixture.home + "/Documents/b2.txt")
        fixture.fileSystem.remove(fixture.home + "/Documents/a.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [added.url], removed: [URL(filePath: fixture.home + "/Documents/a.txt")]),
                                          in: fixture.home + "/Documents")
        try await eventuallyOnMain("the rows follow") { fixture.rowNames == ["b2.txt", "c.txt"] }
        #expect(fixture.outline.numberOfRows == 2)
    }

    @Test func theDataSourceAnswersRowsItNoLongerHasWithAnEmptyStandIn() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let stale = details.outlineView(fixture.outline, child: 5, ofItem: nil)
        #expect((stale as? DetailsNode) === DetailsNode.vacant)
        #expect(details.tree.item(of: DetailsNode.vacant) == nil)
        #expect(details.outlineView(fixture.outline, viewFor: fixture.outline.tableColumns.first, item: DetailsNode.vacant) == nil)
        #expect(details.outlineView(fixture.outline, numberOfChildrenOfItem: DetailsNode.vacant) == 0)
        let real = details.outlineView(fixture.outline, child: 0, ofItem: nil)
        #expect((real as? DetailsNode)?.itemID == fixture.rowID("a.txt"))
    }
}

/// A Details tab that shows items navigates to a search in place and back (the hosted
/// accessibility audit walks its search states in the same tab): the outline swaps its rows
/// without asking for rows it no longer has, keeps the column headers and shows the results.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DetailsSearchInPlaceTests {
    @Test func aDetailsTabWithItemsSearchesInPlaceAndComesBack() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt", "invoice 1.pdf"], in: "Documents")
        let controller = try await fixture.open("Documents")
        let details = try #require(fixture.details)
        #expect(fixture.outline.numberOfRows == 4)
        fixture.tab.selection.select(fixture.rowID("b.txt"))

        await fixture.tab.search.search("invoice", commit: true)
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        let hit = FileItem(url: URL(filePath: fixture.home + "/Documents/invoice 1.pdf"), kind: .file)
        let other = FileItem(url: URL(filePath: fixture.home + "/Downloads/invoice 2.pdf"), kind: .file)
        fixture.fakes.search.send(.added([.init(item: hit, sources: [.crawler]), .init(item: other, sources: [.crawler])]))
        fixture.fakes.search.send(.finished(.init(sourcesUsed: [.crawler], hitCount: 2)))
        fixture.fakes.search.finishStream()
        try await eventuallyOnMain("the results replace the folder's rows") {
            Set(fixture.rowNames) == ["invoice 1.pdf", "invoice 2.pdf"] && !fixture.tab.search.isRunning
        }
        #expect(fixture.tab.browserView as? BrowserViewController === controller, "the same view shows the search")
        let searchDetails = try #require(fixture.details)
        #expect(fixture.outline.numberOfRows == 2)
        for row in 0..<fixture.outline.numberOfRows {
            let node = try #require(fixture.outline.item(atRow: row) as? DetailsNode)
            #expect(searchDetails.tree.item(of: node) != nil)
        }
        #expect(fixture.outline.headerView != nil)
        _ = details

        // Back returns to the folder's rows.
        _ = await fixture.tab.goBack()
        try await eventuallyOnMain("the folder's rows are back") { Set(fixture.rowNames) == ["a.txt", "b.txt", "c.txt", "invoice 1.pdf"] }
        #expect(fixture.outline.numberOfRows == 4)
    }
}

/// VIEW-193: the model's selection is the truth. When the model moves the selection (for
/// example to the next item after Move to Trash) and AppKit adjusts the outline's selection for
/// removed rows before the outline mirrors the model again, nothing is written back.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DetailsSelectionFeedbackTests {
    @Test func appKitsAdjustmentOfRemovedRowsNeverOverwritesTheModelsSelection() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let outline = fixture.outline
        let b = fixture.rowID("b.txt"), c = fixture.rowID("c.txt")
        fixture.tab.selection.select(b)
        try await eventuallyOnMain("the outline mirrors the selection") { outline.selectedRowIndexes == details.tree.rows(of: [b]) }

        // The model moves on; before the outline mirrors it, AppKit reports a selection it
        // adjusted itself (the removed row dropped: nothing selected).
        fixture.tab.selection.select(c)
        outline.deselectAll(nil)
        #expect(fixture.tab.selection.selectedIDs == [c], "AppKit's adjustment is not written back")
        #expect(outline.selectedRowIndexes == details.tree.rows(of: [c]), "the outline takes the model's selection")

        // A selection change of the outline that starts from the model's current selection
        // (VoiceOver selecting a row, A11Y-G041) still reaches the model.
        let rowA = try #require(details.tree.firstRow(of: fixture.rowID("a.txt")))
        outline.selectRowIndexes(IndexSet(integer: rowA), byExtendingSelection: false)
        #expect(fixture.tab.selection.selectedIDs == [fixture.rowID("a.txt")])
    }

    @Test func movingTheSelectionToTheNextItemSurvivesTheRowRemoval() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let outline = fixture.outline
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents") > 0 }
        let b = fixture.rowID("b.txt")
        fixture.tab.selection.select(b)
        try await eventuallyOnMain("the outline mirrors the selection") { outline.selectedRowIndexes == details.tree.rows(of: [b]) }

        // b.txt goes to the Trash elsewhere: the row is removed and the model selects the next one.
        let removed = URL(filePath: fixture.home + "/Documents/b.txt")
        fixture.fileSystem.remove(removed.path)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [removed]), in: fixture.home + "/Documents")
        try await eventuallyOnMain("the row is removed") { fixture.rowNames == ["a.txt", "c.txt"] }
        // Whatever the model chose, a late notification of AppKit keeps it.
        let chosen = fixture.tab.selection.selectedIDs
        NotificationCenter.default.post(name: NSOutlineView.selectionDidChangeNotification, object: outline)
        #expect(fixture.tab.selection.selectedIDs == chosen)
        await fixture.settle()
        #expect(outline.selectedRowIndexes == details.tree.rows(of: fixture.tab.selection.selectedIDs))
    }
}
