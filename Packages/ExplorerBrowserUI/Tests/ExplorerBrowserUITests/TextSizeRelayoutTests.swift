import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G081: a change of the app's text size while the window is open lays the item views out
/// again (Details rows, collection items) without reopening the folder.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct TextSizeRelayoutTests {
    @Test func detailsRowsGrowWithTheTextSize() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try await fixture.open("Documents")
        let before = fixture.outline.rowHeight
        let cell = try #require(fixture.outline.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NameCellView)
        let fontBefore = try #require(cell.nameLabel.font?.pointSize)

        fixture.environment.textScale.customFactor = 1.5
        try await eventuallyOnMain("the rows grow") { fixture.outline.rowHeight > before }
        let grown = try #require(fixture.outline.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NameCellView)
        #expect((grown.nameLabel.font?.pointSize ?? 0) > fontBefore)
        #expect(fixture.window?.activeTab === fixture.tab, "the same tab, nothing reopened")

        fixture.environment.textScale.customFactor = nil
        try await eventuallyOnMain("back to the system size") { fixture.outline.rowHeight == before }
    }

    /// A11Y-G081 (2): the column header titles take the text size live, and the header grows so
    /// the scaled titles are not clipped; the overlays start below the taller header.
    @Test func detailsColumnHeadersGrowWithTheTextSize() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        func headerCell(_ key: PropertyKey) -> DetailsHeaderCell? {
            fixture.outline.tableColumns.first { $0.identifier.rawValue == key.rawValue }?.headerCell as? DetailsHeaderCell
        }
        let name = try #require(headerCell(.name))
        #expect(name.font?.pointSize == Typography().pointSize(.secondary))
        #expect(details.headerView.frame.height == DetailsViewController.defaultHeaderHeight)

        fixture.environment.textScale.customFactor = 2.25
        try await eventuallyOnMain("the header grows") { details.headerView.frame.height > DetailsViewController.defaultHeaderHeight }
        let scaled = Typography(scale: 2.25).pointSize(.secondary)
        for column in fixture.outline.tableColumns {
            let cell = try #require(column.headerCell as? DetailsHeaderCell)
            #expect(cell.font?.pointSize == scaled, "\(cell.key.rawValue)")
            #expect(cell.cellSize.height <= details.headerView.frame.height, "the title of \(cell.key.rawValue) fits the header")
        }
        #expect(details.contentInsetsForOverlays.top == details.headerView.frame.height)
        // The first row is not hidden under the taller header.
        fixture.controller?.view.layoutSubtreeIfNeeded()
        let clip = details.scrollView.contentView
        #expect(clip.contentInsets.top >= details.headerView.frame.height - 0.5 || clip.bounds.minY <= -details.headerView.frame.height + 0.5)

        fixture.environment.textScale.customFactor = nil
        try await eventuallyOnMain("back to the system size") { details.headerView.frame.height == DetailsViewController.defaultHeaderHeight }
        #expect(headerCell(.name)?.font?.pointSize == Typography().pointSize(.secondary))
    }

    @Test func collectionItemsGrowWithTheTextSize() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let grid = try await fixture.openGrid("Documents", layout: .tiles)
        let before = grid.presentation.nameFont.pointSize
        let frameBefore = try #require(fixture.gridFrame("a.txt"))
        fixture.environment.textScale.customFactor = 1.5
        try await eventuallyOnMain("the items lay out again") { grid.presentation.nameFont.pointSize > before }
        await fixture.settleGrid()
        let frameAfter = try #require(fixture.gridFrame("a.txt"))
        #expect(frameAfter.height >= frameBefore.height)
        #expect((fixture.gridView("a.txt")?.configuration?.presentation.nameFont.pointSize ?? 0) > before)
        fixture.environment.textScale.customFactor = nil
    }
}
