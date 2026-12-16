import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-205, A11Y-G005, VIEWS-G286: 100 000 items in the collection layouts — only visible items
/// cost layout and views, Select All touches only visible views, and the accessibility children
/// are built once and then served from the cache.
///
/// The budgets of §4.9 apply to Release builds on the reference machine; these tests run in
/// Debug under parallel load, so they assert generous multiples (`debugFactor`) that still catch
/// accidental O(n) work per frame.
///
/// Loading 100 000 fake items keeps the Model busy on the main actor for several seconds in
/// Debug (up to 0.7 s at a time), which starves the other suites running in parallel. By default
/// the fixture has 10 000 items and the budgets scale linearly; set
/// `MACEXPLORER_LARGE_UI_FIXTURES=1` to run the full 100 000-item fixture (pure geometry is
/// always checked at 100 000 in `GridGeometryTests`).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2)), .tags(.performance))
struct AccessibilityPerformanceTests {
    private static let count = ProcessInfo.processInfo.environment["MACEXPLORER_LARGE_UI_FIXTURES"] == nil ? 10_000 : 100_000
    /// The share of the 100 000-item budgets that applies to the fixture.
    private static let scale = Double(count) / 100_000
    private let debugFactor = 5.0

    private func fixture(layout: ViewLayout) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        // Pictures opens in Large icons (its template), so no Details view is built first.
        for index in 0..<Self.count {
            fixture.fileSystem.addFile(fixture.home + "/Pictures/" + String(format: "file-%06d.dat", index))
            if index % 2_000 == 0 { await Task.yield() }
        }
        try await fixture.openGrid("Pictures", layout: layout, size: NSSize(width: 1_000, height: 700), loadTimeout: .seconds(180))
        await fixture.tab.contents.waitForArrangement()
        await fixture.settleGrid()
        return fixture
    }

    private func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    @Test func aHundredThousandItemsLayOutOnlyTheVisibleOnes() async throws {
        let fixture = try await fixture(layout: .mediumIcons)
        let grid = try #require(fixture.grid)
        #expect(grid.displayedCount(ofSection: 0) == Self.count)
        let visible = fixture.collection.visibleRect
        let attributes = grid.gridLayout.layoutAttributesForElements(in: visible)
        #expect(attributes.count < 500)
        #expect(fixture.collection.visibleItems().count < 500)
        // Scrolling to the end costs a constant amount of work.
        let clock = ContinuousClock()
        let start = clock.now
        fixture.pressGrid(GridKey.end)
        await fixture.settleGrid()
        #expect(fixture.selectedNames == [String(format: "file-%06d.dat", Self.count - 1)])
        #expect(milliseconds(clock.now - start) < 1_000 * debugFactor)
        // Select All updates the model and the visible views only.
        let selectStart = clock.now
        fixture.tab.selection.selectAll()
        grid.selectionDidChange()
        #expect(milliseconds(clock.now - selectStart) < 400 * debugFactor)
        #expect(fixture.collection.visibleItems().allSatisfy { ($0 as? GridItem)?.itemView.configuration?.state.isSelected == true })
        #expect(grid.gridLayout.geometryBuildCount < 10)
    }

    @Test func theFirstAccessibilityChildrenCallIsBoundedAndLaterCallsAreCached() async throws {
        let fixture = try await fixture(layout: .largeIcons)
        let clock = ContinuousClock()
        let start = clock.now
        let children = try #require(fixture.collection.accessibilityChildren())
        let first = milliseconds(clock.now - start)
        #expect(children.count == Self.count)
        #expect(first < max(20, 200 * Self.scale) * debugFactor)
        let again = clock.now
        _ = fixture.collection.accessibilityChildren()
        #expect(milliseconds(clock.now - again) < 5 * debugFactor)
        let visible = try #require(fixture.collection.accessibilityVisibleChildren())
        #expect(visible.count < 200)
    }
}
