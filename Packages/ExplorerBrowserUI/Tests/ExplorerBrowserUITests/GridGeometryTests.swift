import CoreGraphics
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-002 … VIEW-006, VIEW-057, VIEW-184, VIEW-205: the pure geometry of the collection layouts.
@Suite(.timeLimit(.minutes(2)))
struct GridGeometryTests {
    private let rowsMetrics = GridMetrics(flow: .rows, itemSize: CGSize(width: 100, height: 120), interitemSpacing: 10, lineSpacing: 10,
                                          insets: GridInsets(all: 10), headerHeight: 24, headerSpacing: 4, sectionSpacing: 12)

    private func grid(_ counts: [Int], grouped: Bool = false, width: CGFloat = 560) -> GridGeometry {
        GridGeometry(sections: counts.map { GridSectionSpec(hasHeader: grouped, itemCount: $0) }, metrics: rowsMetrics,
                     viewport: CGSize(width: width, height: 400))
    }

    private func position(_ section: Int, _ item: Int) -> GridStop { .item(GridPosition(section: section, item: item)) }

    @Test func rowsWrapToTheAvailableWidth() throws {
        let geometry = grid([12])
        #expect(geometry.itemsPerRow == 5)
        #expect(geometry.rowCount(ofSection: 0) == 3)
        let frame = try #require(geometry.frame(of: GridPosition(section: 0, item: 7)))
        #expect(frame == CGRect(x: 230, y: 140, width: 100, height: 120))
        let expectedHeight: CGFloat = 10 + 3 * 120 + 2 * 10 + 10
        #expect(geometry.contentSize.height == expectedHeight)
        #expect(geometry.frame(of: GridPosition(section: 0, item: 12)) == nil)
        // A narrower window puts fewer items in a row, never fewer than one.
        #expect(grid([12], width: 340).itemsPerRow == 3)
        #expect(grid([12], width: 50).itemsPerRow == 1)
    }

    @Test func rectanglesAndPointsHitExactlyTheItems() {
        let geometry = grid([12])
        let band = CGRect(x: 50, y: 50, width: 200, height: 150)
        let hit = geometry.positions(intersecting: band).map(\.item)
        #expect(hit == [0, 1, 2, 5, 6, 7])
        // The spacing between items hits nothing.
        #expect(geometry.position(at: CGPoint(x: 115, y: 60)) == nil)
        #expect(geometry.position(at: CGPoint(x: 125, y: 60)) == GridPosition(section: 0, item: 1))
        #expect(geometry.positions(intersecting: CGRect(x: 0, y: 1_000, width: 10, height: 10)).isEmpty)
    }

    @Test func arrowsFollowTheGridInReadingOrder() {
        let geometry = grid([12])
        // → from the last item of row 1 continues on row 2; ↓ from item 2 reaches item 7.
        #expect(geometry.stop(from: position(0, 4), move: .right, pageSize: 1) == position(0, 5))
        #expect(geometry.stop(from: position(0, 1), move: .down, pageSize: 1) == position(0, 6))
        #expect(geometry.stop(from: position(0, 5), move: .left, pageSize: 1) == position(0, 4))
        // ↓ onto a shorter last row goes to its last item.
        #expect(geometry.stop(from: position(0, 9), move: .down, pageSize: 1) == position(0, 11))
        #expect(geometry.stop(from: position(0, 11), move: .down, pageSize: 1) == nil)
        #expect(geometry.stop(from: position(0, 2), move: .up, pageSize: 1) == nil)
        #expect(geometry.stop(from: position(0, 7), move: .up, pageSize: 1) == position(0, 2))
        #expect(geometry.stop(from: position(0, 7), move: .home, pageSize: 1) == position(0, 0))
        #expect(geometry.stop(from: position(0, 7), move: .end, pageSize: 1) == position(0, 11))
        #expect(geometry.stop(from: nil, move: .down, pageSize: 1) == position(0, 0))
        // PgDn/PgUp move by the rows of a page in the same column.
        #expect(geometry.stop(from: position(0, 1), move: .pageDown, pageSize: 2) == position(0, 11))
        #expect(geometry.stop(from: position(0, 11), move: .pageUp, pageSize: 1) == position(0, 6))
        #expect(geometry.stop(from: position(0, 6), move: .pageUp, pageSize: 5) == position(0, 0))
        #expect(geometry.pageSize(visibleRect: CGRect(x: 0, y: 0, width: 560, height: 300)) == 2)
    }

    @Test func groupsAreSectionsWithHeaderStops() throws {
        let geometry = grid([3, 7, 0, 4], grouped: true)
        let header = try #require(geometry.headerFrame(ofSection: 1))
        let first = try #require(geometry.frame(of: GridPosition(section: 1, item: 0)))
        #expect(first.minY == header.maxY + 4)
        #expect(header.minX == 10)
        // ↓ from the last row of a group goes to the next group's first row, same column.
        #expect(geometry.stop(from: position(0, 2), move: .down, pageSize: 1) == position(1, 2))
        // ↑ from a group's first row focuses its header; ↓ from the header returns.
        #expect(geometry.stop(from: position(1, 3), move: .up, pageSize: 1) == .header(1))
        #expect(geometry.stop(from: .header(1), move: .down, pageSize: 1) == position(1, 0))
        #expect(geometry.stop(from: .header(1), move: .up, pageSize: 1) == position(0, 2))
        // → crosses groups in reading order; the collapsed (empty) group is skipped by ↓ and →.
        #expect(geometry.stop(from: position(0, 2), move: .right, pageSize: 1) == position(1, 0))
        #expect(geometry.stop(from: position(1, 6), move: .right, pageSize: 1) == position(3, 0))
        #expect(geometry.stop(from: position(1, 5), move: .down, pageSize: 1) == position(3, 0))
        // Its header is still a stop for ↑.
        #expect(geometry.stop(from: position(3, 0), move: .up, pageSize: 1) == .header(3))
        #expect(geometry.stop(from: .header(3), move: .up, pageSize: 1) == .header(2))
        #expect(geometry.headers(intersecting: CGRect(x: 0, y: 0, width: 560, height: 1_000)) == [0, 1, 2, 3])
    }

    @Test func columnsFlowFillsColumnsTopToBottom() throws {
        let metrics = GridMetrics(flow: .columns, itemSize: CGSize(width: 80, height: 20), interitemSpacing: 16, lineSpacing: 0,
                                  insets: GridInsets(top: 10, left: 10, bottom: 20, right: 10), headerHeight: 24, headerSpacing: 4,
                                  sectionSpacing: 24, maximumColumnWidth: 360)
        let widths: [CGFloat] = (0..<20).map { $0 == 1 ? 500 : ($0 == 9 ? 150 : 60) }
        let geometry = GridGeometry(sections: [GridSectionSpec(hasHeader: false, itemCount: 20)], metrics: metrics,
                                    viewport: CGSize(width: 300, height: 200), itemWidths: { _ in widths })
        #expect(geometry.rowsPerColumn(ofSection: 0) == 8)
        #expect(geometry.columnCount(ofSection: 0) == 3)
        let column0 = try #require(geometry.frame(of: GridPosition(section: 0, item: 3)))
        let column1 = try #require(geometry.frame(of: GridPosition(section: 0, item: 8)))
        let column2 = try #require(geometry.frame(of: GridPosition(section: 0, item: 16)))
        // Each column is as wide as its widest item, capped at 360 pt and at least the item width.
        #expect(column0.width == 360)
        #expect(column1.width == 150)
        #expect(column2.width == 80)
        #expect(column1.minX == column0.maxX + 16)
        #expect(geometry.contentSize.width == column2.maxX + 10)
        #expect(geometry.contentSize.height == 200)
        // ↓ stays in the column; → goes to the same row of the next column (a shorter column's
        // last item); ← back.
        #expect(geometry.stop(from: position(0, 7), move: .down, pageSize: 1) == nil)
        #expect(geometry.stop(from: position(0, 2), move: .right, pageSize: 1) == position(0, 10))
        #expect(geometry.stop(from: position(0, 13), move: .right, pageSize: 1) == position(0, 19))
        #expect(geometry.stop(from: position(0, 17), move: .left, pageSize: 1) == position(0, 9))
        #expect(geometry.stop(from: position(0, 0), move: .up, pageSize: 1) == nil)
        #expect(geometry.stop(from: position(0, 1), move: .pageDown, pageSize: 2) == position(0, 17))
        #expect(geometry.stop(from: position(0, 17), move: .pageDown, pageSize: 1) == position(0, 19))
    }

    @Test func eachGroupStartsANewColumnWithItsHeaderOnTop() throws {
        let metrics = GridMetrics(flow: .columns, itemSize: CGSize(width: 80, height: 20), interitemSpacing: 16, lineSpacing: 0,
                                  insets: GridInsets(top: 10, left: 10, bottom: 20, right: 10), headerHeight: 24, headerSpacing: 4,
                                  sectionSpacing: 24, maximumColumnWidth: 360)
        let geometry = GridGeometry(sections: [GridSectionSpec(hasHeader: true, itemCount: 3, headerWidth: 200), GridSectionSpec(hasHeader: true, itemCount: 9)],
                                    metrics: metrics, viewport: CGSize(width: 300, height: 200))
        let header0 = try #require(geometry.headerFrame(ofSection: 0))
        let header1 = try #require(geometry.headerFrame(ofSection: 1))
        let first1 = try #require(geometry.frame(of: GridPosition(section: 1, item: 0)))
        #expect(header0.minY == 10)
        // The first group is as wide as its header; the next group starts a new column after it.
        #expect(header0.width == 200)
        #expect(header1.minX == header0.maxX + 24)
        #expect(first1.minX == header1.minX)
        #expect(first1.minY == header1.maxY + 4)
        #expect(geometry.rowsPerColumn(ofSection: 1) == 7)
        #expect(geometry.stop(from: position(1, 0), move: .up, pageSize: 1) == .header(1))
        #expect(geometry.stop(from: position(0, 1), move: .right, pageSize: 1) == position(1, 1))
        #expect(geometry.stop(from: position(1, 2), move: .left, pageSize: 1) == position(0, 2))
    }

    @Test func contentRowsSpanTheWidth() throws {
        var metrics = rowsMetrics
        metrics.fillsWidth = true
        metrics.insets = GridInsets(top: 0, left: 0, bottom: 0, right: 16)
        let geometry = GridGeometry(sections: [GridSectionSpec(hasHeader: false, itemCount: 4)], metrics: metrics, viewport: CGSize(width: 600, height: 300))
        #expect(geometry.itemsPerRow == 1)
        #expect(try #require(geometry.frame(of: GridPosition(section: 0, item: 2))).width == 584)
    }

    @Test func largeFoldersOnlyCostTheirVisibleItems() {
        let geometry = grid([100_000])
        let start = ContinuousClock.now
        var total = 0
        for offset in stride(from: 0, to: 1_000_000, by: 50_000) {
            total += geometry.positions(intersecting: CGRect(x: 0, y: CGFloat(offset), width: 560, height: 600)).count
        }
        let elapsed = ContinuousClock.now - start
        #expect(total > 0)
        #expect(elapsed < .milliseconds(200))
        #expect(geometry.stop(from: .item(GridPosition(section: 0, item: 50_000)), move: .pageDown, pageSize: 10)
            == .item(GridPosition(section: 0, item: 50_050)))
    }

    @Test func dragAutoscrollSpeedsUpNearTheEdges() {
        let visible = CGRect(x: 0, y: 100, width: 400, height: 300)
        #expect(DragAutoscroll.delta(for: CGPoint(x: 200, y: 250), in: visible, horizontal: false) == .zero)
        let near = DragAutoscroll.delta(for: CGPoint(x: 200, y: 390), in: visible, horizontal: false)
        let nearer = DragAutoscroll.delta(for: CGPoint(x: 200, y: 399), in: visible, horizontal: false)
        #expect(near.dy > 0)
        #expect(nearer.dy > near.dy)
        #expect(DragAutoscroll.delta(for: CGPoint(x: 200, y: 105), in: visible, horizontal: false).dy < 0)
        #expect(DragAutoscroll.delta(for: CGPoint(x: 395, y: 250), in: visible, horizontal: true).dx > 0)
        #expect(DragAutoscroll.delta(for: CGPoint(x: 5, y: 250), in: visible, horizontal: true).dx < 0)
    }
}
