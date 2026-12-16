import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-005, VIEW-014, D-65: Small icons (row-major, label to the right, type icons only).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct SmallIconsLayoutTests {
    @Test func smallIconsShowTypeIconsWithSingleLineLabelsFlowingRowMajor() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files((1...30).map { String(format: "photo-%02d.png", $0) }, in: "Documents")
        let grid = try await fixture.openGrid("Documents", layout: .smallIcons)
        #expect(grid.presentation.style == .smallIcons)
        #expect(grid.presentation.iconSize == 16)
        #expect(grid.presentation.nameLines == 1)
        #expect(!grid.presentation.requestsThumbnails)
        let first = try #require(fixture.gridFrame("photo-01.png"))
        let second = try #require(fixture.gridFrame("photo-02.png"))
        // Row-major: the second item is to the right of the first (List would put it below).
        #expect(second.minY == first.minY)
        #expect(second.minX > first.maxX)
        let view = try #require(fixture.gridView("photo-01.png"))
        #expect(view.iconView.content?.requestsThumbnail == false)
        #expect(view.nameLabel.frame.minX > view.iconFrame.maxX)
        #expect(!view.nameLabel.centersLines)
        #expect(view.configuration?.presentation.style.shape == .tile)
        // Arrows follow the rows.
        fixture.focusGrid()
        fixture.tab.selection.select(fixture.rowID("photo-01.png"))
        fixture.pressGrid(GridKey.right)
        #expect(fixture.selectedNames == ["photo-02.png"])
    }

    @Test func zoomStepsInTheSmallBandDrawAtTheActualSize() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let grid = try await fixture.openGrid("Documents", layout: .smallIcons)
        fixture.tab.updateView { $0.preset.iconSize = 24 }
        try await eventuallyOnMain { grid.presentation.iconSize == 24 }
        await fixture.settleGrid()
        #expect(grid.presentation.style == .smallIcons)
        #expect(fixture.gridView("a.txt")?.iconFrame.width == 24)
        #expect(fixture.tab.viewSettings.checkedLayout == .smallIcons)
    }

    @Test func checkBoxesSitBeforeTheIconInRows() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewItemCheckBoxes.name: .bool(true)])
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try await fixture.openGrid("Documents", layout: .smallIcons)
        let view = try #require(fixture.gridView("a.txt"))
        let box = try #require(view.checkBox)
        #expect(box.frame.maxX <= view.iconFrame.minX + 4)
        #expect(view.iconView.content?.checkbox == nil)
        #expect(box.accessibilityLabel() == CheckboxOverlay.Kind.item.label)
        box.performClick(nil)
        #expect(fixture.selectedNames == ["a.txt"])
    }
}
