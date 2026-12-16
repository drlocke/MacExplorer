import CoreGraphics
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// PANE-040, PANE-041: the geometry of the Home page (sections, tiles, chips, lists, hints,
/// keyboard stops and pin insertion).
@Suite(.timeLimit(.minutes(2)))
struct HomePageLayoutTests {
    private let metrics: HomePageMetrics = {
        var metrics = HomePageMetrics()
        metrics.tileSize = CGSize(width: 200, height: 50)
        metrics.tileSpacing = 10
        return metrics
    }()

    private func layout(width: CGFloat = 660) -> HomePageLayout {
        HomePageLayout(specs: [
            HomeSectionSpec(id: "quickAccess", style: .tiles, itemCount: 5, isCollapsed: false, showsHint: false),
            HomeSectionSpec(id: "tags", style: .chips, itemCount: 3, isCollapsed: false, showsHint: false, chipWidths: [200, 300, 200]),
            HomeSectionSpec(id: "favorites", style: .list, itemCount: 0, isCollapsed: false, showsHint: true),
            HomeSectionSpec(id: "recent", style: .list, itemCount: 3, isCollapsed: false, showsHint: false),
        ], width: width, metrics: metrics)
    }

    @Test func sectionsStackWithTheirContents() {
        let page = layout()
        #expect(page.sections.count == 4)
        let quick = page.sections[0]
        // 620 pt of room: three 200-pt tiles per row.
        #expect(quick.columns == 3)
        #expect(quick.itemFrames.count == 5)
        #expect(quick.itemFrames[3].minY == quick.itemFrames[0].maxY + 10)
        #expect(quick.itemFrames[3].minX == quick.itemFrames[0].minX)
        // Chips wrap when the row is full.
        let chips = page.sections[1]
        #expect(chips.itemFrames[1].minY == chips.itemFrames[0].minY)
        #expect(chips.itemFrames[2].minY > chips.itemFrames[0].minY)
        // An empty list shows its header and the hint.
        let favorites = page.sections[2]
        #expect(favorites.listHeaderFrame != nil)
        #expect(favorites.hintFrame != nil)
        #expect(favorites.itemFrames.isEmpty)
        let recent = page.sections[3]
        #expect(recent.itemFrames.count == 3)
        #expect(recent.itemFrames[0].minY == recent.listHeaderFrame?.maxY)
        #expect(page.contentHeight == recent.frame.maxY + metrics.bottomMargin)
        for index in 1..<page.sections.count {
            #expect(page.sections[index].frame.minY == page.sections[index - 1].frame.maxY + metrics.sectionSpacing)
        }
    }

    @Test func aCollapsedSectionShowsOnlyItsHeader() {
        let page = HomePageLayout(specs: [HomeSectionSpec(id: "recent", style: .list, itemCount: 0, isCollapsed: true, showsHint: false)], width: 500,
                                  metrics: metrics)
        #expect(page.sections[0].contentFrame.height == 0)
        #expect(page.sections[0].listHeaderFrame == nil)
        #expect(page.sections[0].frame.height == metrics.headerHeight + metrics.headerSpacing)
    }

    @Test func pointsHitEntriesAndHeaders() {
        let page = layout()
        let tile = page.sections[0].itemFrames[4]
        #expect(page.position(at: CGPoint(x: tile.midX, y: tile.midY)) == HomePageLayout.Position(section: 0, item: 4))
        #expect(page.header(at: CGPoint(x: 30, y: page.sections[3].headerFrame.midY)) == 3)
        #expect(page.position(at: CGPoint(x: 5, y: 5)) == nil)
        let rect = page.sections[3].itemFrames[1].union(page.sections[3].itemFrames[2])
        #expect(page.positions(intersecting: rect).map(\.item) == [1, 2])
    }

    @Test func arrowsMoveInsideSectionsAndHeadersJoinTheStops() {
        let page = layout()
        typealias Stop = HomePageLayout.Stop
        let first = Stop.item(HomePageLayout.Position(section: 0, item: 0))
        #expect(page.stop(from: first, move: .right, pageRows: 3) == .item(HomePageLayout.Position(section: 0, item: 1)))
        #expect(page.stop(from: first, move: .down, pageRows: 3) == .item(HomePageLayout.Position(section: 0, item: 3)))
        #expect(page.stop(from: first, move: .up, pageRows: 3) == .header(0))
        // The last tile row goes down to the next section.
        #expect(page.stop(from: .item(HomePageLayout.Position(section: 0, item: 4)), move: .down, pageRows: 3)
            == .item(HomePageLayout.Position(section: 1, item: 0)))
        // An empty section's header is a stop; ↓ from it reaches the next section.
        #expect(page.stop(from: .header(2), move: .down, pageRows: 3) == .header(3))
        #expect(page.stop(from: .header(3), move: .down, pageRows: 3) == .item(HomePageLayout.Position(section: 3, item: 0)))
        // Lists do not move sideways.
        #expect(page.stop(from: .item(HomePageLayout.Position(section: 3, item: 0)), move: .right, pageRows: 3) == nil)
        #expect(page.stop(from: nil, move: .end, pageRows: 3) == .item(HomePageLayout.Position(section: 3, item: 2)))
        #expect(page.stop(from: first, move: .home, pageRows: 3) == first)
        #expect(page.allPositions.count == 11)
    }

    @Test func dropsOnQuickAccessFindTheirPinInsertionIndex() {
        let page = layout()
        let tiles = page.sections[0].itemFrames
        #expect(page.pinInsertionIndex(at: CGPoint(x: tiles[1].minX + 5, y: tiles[1].midY), section: 0, pinCount: 5) == 1)
        #expect(page.pinInsertionIndex(at: CGPoint(x: tiles[1].maxX - 5, y: tiles[1].midY), section: 0, pinCount: 5) == 2)
        // After the last tile of a row the index follows it.
        #expect(page.pinInsertionIndex(at: CGPoint(x: tiles[2].maxX - 5, y: tiles[2].midY), section: 0, pinCount: 5) == 3)
        // Only pins count: frequent tiles after them are not insertion points.
        #expect(page.pinInsertionIndex(at: CGPoint(x: tiles[4].maxX - 2, y: tiles[4].midY), section: 0, pinCount: 3) == 3)
        #expect(page.pinInsertionIndex(at: CGPoint(x: 10, y: 10), section: 3, pinCount: 5) == nil)
    }
}
