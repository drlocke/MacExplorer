import AppKit
import CoreGraphics
import CoreText
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-006, VIEW-057, VIEW-184, A11Y-G103: List (column-major, horizontal scrolling).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ListLayoutTests {
    private let names = (1...60).map { String(format: "item-%02d.txt", $0) }

    private func fixture(size: NSSize = NSSize(width: 700, height: 300)) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.files(names, in: "Documents")
        try await fixture.openGrid("Documents", layout: .list, size: size)
        fixture.focusGrid()
        return fixture
    }

    @Test func itemsFlowTopToBottomInColumnsWithOnlyAHorizontalScroller() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        #expect(grid.presentation.style == .list)
        #expect(grid.scrollsHorizontally)
        let scrollView = try #require(fixture.collection.enclosingScrollView)
        #expect(scrollView.hasHorizontalScroller)
        #expect(!scrollView.hasVerticalScroller)
        let first = try #require(fixture.gridFrame("item-01.txt"))
        let second = try #require(fixture.gridFrame("item-02.txt"))
        #expect(second.minX == first.minX)
        #expect(second.minY == first.maxY)
        let rows = grid.gridLayout.geometry.rowsPerColumn(ofSection: 0)
        #expect(rows > 3)
        let nextColumn = try #require(fixture.gridFrame(names[rows]))
        #expect(nextColumn.minY == first.minY)
        #expect(nextColumn.minX > first.maxX)
        #expect(fixture.collection.frame.width > scrollView.contentView.bounds.width)
        #expect(fixture.collection.frame.height == scrollView.contentView.bounds.height)
        // The last row stays above the horizontal overlay scroller (A11Y-G103).
        let lastRow = try #require(fixture.gridFrame(names[rows - 1]))
        #expect(lastRow.maxY <= scrollView.contentView.bounds.height - NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay))
    }

    @Test func upAndDownStayInTheColumnAndLeftRightKeepTheRow() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        let rows = grid.gridLayout.geometry.rowsPerColumn(ofSection: 0)
        fixture.tab.selection.select(fixture.rowID(names[rows - 1]))
        fixture.pressGrid(GridKey.down)
        #expect(fixture.selectedNames == [names[rows - 1]])
        fixture.tab.selection.select(fixture.rowID(names[2]))
        fixture.pressGrid(GridKey.right)
        #expect(fixture.selectedNames == [names[2 + rows]])
        fixture.pressGrid(GridKey.left)
        #expect(fixture.selectedNames == [names[2]])
        fixture.pressGrid(GridKey.down)
        #expect(fixture.selectedNames == [names[3]])
        fixture.pressGrid(GridKey.end)
        #expect(fixture.selectedNames == [names.last ?? ""])
        #expect(fixture.controller?.visibleItemIDs.contains(fixture.rowID(names.last ?? "")) == true)
        let clip = try #require(fixture.collection.enclosingScrollView?.contentView)
        #expect(clip.bounds.minX > 0)
        fixture.pressGrid(GridKey.home)
        #expect(clip.bounds.minX == 0)
    }

    @Test func aVerticalWheelScrollsHorizontally() async throws {
        let fixture = try await fixture()
        let clip = try #require(fixture.collection.enclosingScrollView?.contentView)
        let before = clip.bounds.minX
        let cgEvent = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: -40, wheel2: 0, wheel3: 0))
        let event = try #require(NSEvent(cgEvent: cgEvent))
        fixture.collection.scrollWheel(with: event)
        #expect(clip.bounds.minX > before)
        #expect(clip.bounds.minY == 0)
    }

    @Test func columnsAreAtMost360PointsWideAndLongNamesTruncate() async throws {
        let fixture = try await BrowserFixture.make()
        let long = String(repeating: "Very long name ", count: 12) + "end.txt"
        fixture.files(["a.txt", long, "b.txt"], in: "Documents")
        try await fixture.openGrid("Documents", layout: .list)
        let frame = try #require(fixture.gridFrame(long))
        #expect(frame.width <= GridPresentation.maximumListColumnWidth)
        #expect(fixture.gridView(long)?.isNameTruncated == true)
        #expect(fixture.gridView(long)?.nameLabel.layout.lines.count == 1)
        // The column of short names is narrower than the cap.
        let short = try #require(fixture.gridFrame("a.txt"))
        #expect(short.width == frame.width)
    }

    @Test func everyGroupStartsANewColumnHeadedByItsHeader() async throws {
        let fixture = try await BrowserFixture.make()
        for index in 1...5 { fixture.fileSystem.addFile(fixture.home + "/Documents/a\(index).txt", typeDescription: "Text Document") }
        for index in 1...3 { fixture.fileSystem.addFile(fixture.home + "/Documents/b\(index).pdf", typeDescription: "PDF document") }
        try await fixture.openGrid("Documents", layout: .list) { $0.preset.groupBy = .type }
        try await eventuallyOnMain { fixture.grid?.isGrouped == true }
        await fixture.settleGrid()
        let grid = try #require(fixture.grid)
        let firstHeader = try #require(grid.headerFrame(ofSection: 0))
        let secondHeader = try #require(grid.headerFrame(ofSection: 1))
        let firstOfSecond = try #require(grid.frame(atPosition: GridPosition(section: 1, item: 0)))
        let lastOfFirst = try #require(grid.frame(atPosition: GridPosition(section: 0, item: grid.displayedCount(ofSection: 0) - 1)))
        #expect(secondHeader.minY == firstHeader.minY)
        #expect(secondHeader.minX > lastOfFirst.maxX)
        #expect(firstOfSecond.minX == secondHeader.minX)
        #expect(firstOfSecond.minY > secondHeader.maxY)
    }

    @Test func largeListsEstimateWidthsFirstAndMeasureInTheBackground() async throws {
        let fixture = try await BrowserFixture.make()
        let many = (0..<(IconGridViewController.synchronousMeasureLimit + 500)).map { String(format: "entry-%05d.txt", $0) }
        fixture.files(many, in: "Pictures")
        // Pictures opens in Large icons (no Details view first); the Model's load may take a
        // while under parallel load.
        try await fixture.openGrid("Pictures", layout: .list, loadTimeout: .seconds(60))
        let grid = try #require(fixture.grid)
        try await eventuallyOnMain("exact widths arrive") { grid.listWidthsAreExact }
        await fixture.settleGrid()
        let frame = try #require(fixture.gridFrame("entry-00000.txt"))
        let exact = NameLabelLayout.measure("entry-00000.txt", font: grid.presentation.nameFont as CTFont)
        let needed = grid.presentation.listItemWidth(textWidth: exact, hasTags: false)
        #expect(frame.width >= needed.rounded(.down))
        #expect(frame.width < needed + 12)
    }
}
