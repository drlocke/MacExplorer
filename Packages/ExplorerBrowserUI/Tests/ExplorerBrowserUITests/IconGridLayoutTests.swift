import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-001 … VIEW-004, VIEW-057, VIEW-142, VIEW-182 … VIEW-185, VIEW-191, VIEWS-G244 … VIEWS-G246:
/// the icon layouts on the collection view.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct IconGridLayoutTests {
    private let names = (1...23).map { String(format: "item-%02d.txt", $0) }

    private func fixture(layout: ViewLayout = .largeIcons, size: NSSize = NSSize(width: 900, height: 600),
                         configure: (inout ViewSettings) -> Void = { _ in }) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.files(names, in: "Documents")
        try await fixture.openGrid("Documents", layout: layout, size: size, configure: configure)
        fixture.focusGrid()
        return fixture
    }

    @Test func largeIconsShowA96PointGridWithLabelsBelowInReadingOrder() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        #expect(fixture.controller?.layoutFamily == .icons)
        #expect(grid.presentation.style == .icons(labelOnRight: false))
        #expect(grid.presentation.iconSize == 96)
        #expect(grid.presentation.nameLines == 2)
        let first = try #require(fixture.gridFrame("item-01.txt"))
        let second = try #require(fixture.gridFrame("item-02.txt"))
        #expect(second.minY == first.minY)
        #expect(second.minX > first.maxX)
        let perRow = grid.gridLayout.geometry.itemsPerRow
        #expect(perRow > 2)
        let nextRow = try #require(fixture.gridFrame(names[perRow]))
        #expect(nextRow.minY > first.maxY)
        #expect(nextRow.minX == first.minX)
        let view = try #require(fixture.gridView("item-01.txt"))
        #expect(view.iconFrame.width == 96)
        #expect(view.nameLabel.frame.minY >= view.iconFrame.maxY)
        #expect(view.iconView.content?.iconSize == 96)
        #expect(fixture.collection.accessibilityRole() == .list)
        #expect(fixture.controller?.visibleItemIDs.first == fixture.rowID("item-01.txt"))
    }

    @Test func theMenuLayoutsSetTheirPresetSizes() async throws {
        let fixture = try await fixture(layout: .extraLargeIcons)
        #expect(fixture.grid?.presentation.iconSize == 256)
        try await fixture.switchLayout(.mediumIcons)
        #expect(fixture.grid?.presentation.iconSize == 48)
        #expect(fixture.tab.viewSettings.checkedLayout == .mediumIcons)
        try await fixture.switchLayout(.smallIcons)
        #expect(fixture.grid?.presentation.style == .smallIcons)
        #expect(fixture.grid?.presentation.iconSize == 16)
    }

    @Test func arrowsMoveThroughTheGridAndShiftExtendsInReadingOrder() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        let perRow = grid.gridLayout.geometry.itemsPerRow
        fixture.tab.selection.select(fixture.rowID(names[perRow - 1]))
        fixture.pressGrid(GridKey.right)
        #expect(fixture.selectedNames == [names[perRow]])
        fixture.tab.selection.select(fixture.rowID(names[1]))
        fixture.pressGrid(GridKey.down)
        #expect(fixture.selectedNames == [names[1 + perRow]])
        fixture.pressGrid(GridKey.up)
        #expect(fixture.selectedNames == [names[1]])
        // ⇧→ from the last item of a row extends to the first item of the next row.
        fixture.tab.selection.select(fixture.rowID(names[perRow - 1]))
        fixture.pressGrid(GridKey.right, .shift)
        #expect(fixture.selectedNames == [names[perRow - 1], names[perRow]])
        fixture.pressGrid(GridKey.end)
        #expect(fixture.selectedNames == [names.last ?? ""])
        #expect(fixture.controller?.visibleItemIDs.contains(fixture.rowID(names.last ?? "")) == true)
        fixture.pressGrid(GridKey.home)
        #expect(fixture.selectedNames == [names[0]])
        // ⌥→ moves only the focus ring (VIEW-186).
        fixture.pressGrid(GridKey.right, .option)
        #expect(fixture.selectedNames == [names[0]])
        #expect(fixture.tab.selection.focusedID == fixture.rowID(names[1]))
        #expect(fixture.gridView(names[1])?.configuration?.showsFocusRing == true)
    }

    @Test func pageKeysMoveByOneVisiblePageInTheSameColumn() async throws {
        let fixture = try await fixture(layout: .mediumIcons, size: NSSize(width: 700, height: 260))
        let grid = try #require(fixture.grid)
        let geometry = grid.gridLayout.geometry
        let perRow = geometry.itemsPerRow
        let page = geometry.pageSize(visibleRect: fixture.collection.visibleRect)
        #expect(perRow > 1 && page >= 1)
        #expect(names.count > (page + 1) * perRow)
        fixture.tab.selection.select(fixture.rowID(names[1]))
        fixture.pressGrid(GridKey.pageDown)
        #expect(fixture.selectedNames == [names[1 + page * perRow]])
        #expect(fixture.controller?.visibleItemIDs.contains(fixture.rowID(names[1 + page * perRow])) == true)
        fixture.pressGrid(GridKey.pageUp)
        #expect(fixture.selectedNames == [names[1]])
        // ⇧PgDn extends the range from the anchor in reading order.
        fixture.pressGrid(GridKey.pageDown, .shift)
        #expect(fixture.selectedNames == Array(names[1...(1 + page * perRow)]))
        // Past the end a page stops at the last row.
        fixture.tab.selection.select(fixture.rowID(names[names.count - 2]))
        fixture.pressGrid(GridKey.pageDown)
        #expect(fixture.selectedNames.count == 1)
        let last = try #require(fixture.selectedNames.first.flatMap { names.firstIndex(of: $0) })
        #expect(last >= names.count - perRow)
    }

    @Test func clicksSelectToggleAndExtendInReadingOrder() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        let perRow = grid.gridLayout.geometry.itemsPerRow
        fixture.clickGrid(at: try #require(fixture.gridIconPoint(names[2])))
        #expect(fixture.selectedNames == [names[2]])
        // ⇧-click on the second row selects the range in reading order.
        fixture.clickGrid(at: try #require(fixture.gridIconPoint(names[perRow + 1])), modifiers: .shift)
        #expect(fixture.selectedNames == Array(names[2...(perRow + 1)]))
        fixture.clickGrid(at: try #require(fixture.gridIconPoint(names[0])), modifiers: .command)
        #expect(fixture.selectedNames.first == names[0])
        #expect(fixture.selectedNames.count == perRow + 1)
        // A click on empty space clears the selection; the focus stays.
        let empty = NSPoint(x: fixture.collection.bounds.maxX - 4, y: fixture.collection.bounds.maxY - 4)
        #expect(grid.hit(at: empty) == .background)
        fixture.clickGrid(at: empty)
        #expect(fixture.selectedNames.isEmpty)
        #expect(fixture.tab.selection.focusedID == fixture.rowID(names[0]))
    }

    @Test func theSelectionDrawsTheIconShapeAndFollowsTheModel() async throws {
        let fixture = try await fixture()
        fixture.tab.selection.setSelection([fixture.rowID("item-03.txt")])
        await fixture.settleGrid()
        let view = try #require(fixture.gridView("item-03.txt"))
        #expect(view.configuration?.state.isSelected == true)
        #expect(view.configuration?.presentation.style.shape == .icon)
        #expect(fixture.gridView("item-04.txt")?.configuration?.state.isSelected == false)
        // Select All touches only the model and the visible views.
        fixture.tab.selection.selectAll()
        await fixture.settleGrid()
        #expect(fixture.gridView("item-04.txt")?.configuration?.state.isSelected == true)
    }

    @Test func aRubberBandSelectsTheIntersectedItemsLive() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        let first = try #require(fixture.gridIconPoint("item-01.txt"))
        let second = try #require(fixture.gridIconPoint("item-02.txt"))
        let band = RubberBandController(surface: grid, selection: fixture.tab.selection, hostView: fixture.collection)
        band.begin(at: NSPoint(x: first.x - 10, y: first.y - 10), modifiers: [])
        band.update(to: NSPoint(x: second.x + 5, y: second.y + 5))
        #expect(fixture.selectedNames == ["item-01.txt", "item-02.txt"])
        band.end()
        // The band from empty space: a mouse-down there plans a rubber band.
        let empty = NSPoint(x: fixture.collection.bounds.maxX - 4, y: fixture.collection.bounds.maxY - 4)
        #expect(fixture.context.selection.mouseDown(hit: grid.hit(at: empty), modifiers: [], clickCount: 1, timestamp: 1) == .rubberBandCandidate)
        #expect(fixture.context.selection.mouseDown(hit: grid.hit(at: first), modifiers: [], clickCount: 1, timestamp: 2) == .dragCandidate(fixture.rowID("item-01.txt")))
    }

    @Test func groupsHaveHeadersAndDownMovesToTheNextGroupsFirstRow() async throws {
        let fixture = try await BrowserFixture.make()
        for index in 1...7 { fixture.fileSystem.addFile(fixture.home + "/Documents/a\(index).txt", typeDescription: "Text Document") }
        for index in 1...3 { fixture.fileSystem.addFile(fixture.home + "/Documents/b\(index).pdf", typeDescription: "PDF document") }
        try await fixture.openGrid("Documents", layout: .largeIcons) { $0.preset.groupBy = .type }
        fixture.focusGrid()
        try await eventuallyOnMain { fixture.grid?.isGrouped == true }
        await fixture.settleGrid()
        let grid = try #require(fixture.grid)
        #expect(grid.sections.count == 2)
        let groups = grid.groupIDs
        let secondHeader = try #require(grid.headerFrame(ofSection: 1))
        let lastOfFirst = try #require(grid.itemID(at: GridPosition(section: 0, item: grid.displayedCount(ofSection: 0) - 1)))
        let firstOfSecond = try #require(grid.frame(atPosition: GridPosition(section: 1, item: 0)))
        #expect(firstOfSecond.minY > secondHeader.maxY)
        // ↓ from the last item of a group reaches the next group's first row.
        fixture.tab.selection.select(lastOfFirst)
        fixture.pressGrid(GridKey.down)
        let reached = try #require(fixture.tab.selection.focusedID)
        #expect(grid.position(of: reached)?.section == 1)
        #expect(grid.position(of: reached)?.item ?? 99 < grid.gridLayout.geometry.itemsPerRow)
        // ↑ from the first row focuses the header; Space selects its items; ← collapses.
        fixture.tab.selection.select(try #require(grid.itemID(at: GridPosition(section: 1, item: 0))))
        fixture.pressGrid(GridKey.up)
        #expect(grid.focusedGroupID == groups[1])
        fixture.pressGrid(0x31, " ")
        #expect(fixture.tab.selection.count == grid.displayedCount(ofSection: 1))
        fixture.pressGrid(GridKey.left)
        try await eventuallyOnMain { fixture.tab.contents.collapsedGroups.contains(groups[1]) }
        await fixture.settleGrid()
        #expect(grid.displayedCount(ofSection: 1) == 0)
        #expect(grid.hit(at: NSPoint(x: secondHeader.minX + 4, y: secondHeader.midY)) == .groupHeader(groups[1], .chevron))
    }

    @Test func labelPositionRightPutsLabelsBesideTheIconsAndArrowsStillFollowTheGrid() async throws {
        let fixture = try await fixture(layout: .mediumIcons) { $0.preset.labelPosition = .right }
        let grid = try #require(fixture.grid)
        #expect(grid.presentation.style == .icons(labelOnRight: true))
        #expect(grid.presentation.nameLines == 3)
        #expect(grid.presentation.labelWidth == 2 * grid.presentation.iconSize)
        let view = try #require(fixture.gridView("item-01.txt"))
        #expect(view.nameLabel.frame.minX >= view.iconFrame.maxX)
        #expect(!view.nameLabel.centersLines)
        fixture.tab.selection.select(fixture.rowID("item-01.txt"))
        fixture.pressGrid(GridKey.right)
        #expect(fixture.selectedNames == ["item-02.txt"])
        let first = try #require(fixture.gridFrame("item-01.txt"))
        let second = try #require(fixture.gridFrame("item-02.txt"))
        #expect(second.minY == first.minY)
    }

    @Test func gridSpacingScalesTheSpacingAndCompactViewShrinksTheBase() async throws {
        let fixture = try await fixture(layout: .mediumIcons)
        let normal = try #require(fixture.grid?.presentation.metrics.interitemSpacing)
        fixture.tab.updateView { $0.preset.gridSpacing = 2 }
        try await eventuallyOnMain { fixture.grid?.presentation.metrics.interitemSpacing == normal * 2 }
        try await fixture.set(true, for: AppSettings.Keys.viewCompactView)
        try await eventuallyOnMain { fixture.grid?.presentation.metrics.interitemSpacing == Metrics.compactGridSpacing * 2 }
        #expect(normal == Metrics.gridSpacing)
    }

    @Test func aColourBackgroundAppliesToIconLayoutsOnlyAndLabelsGetPlatesWhenNeeded() async throws {
        let fixture = try await fixture(layout: .largeIcons) {
            $0.preset.background = .color(ViewSettings.Color(red: 0.1, green: 0.1, blue: 0.1))
        }
        let grid = try #require(fixture.grid)
        let color = try #require(fixture.collection.backgroundColors.first?.usingColorSpace(.sRGB))
        #expect(abs(color.redComponent - 0.1) < 0.01)
        // Dark text on a dark background falls below 4.5 : 1 in light mode: labels get plates.
        if Theme.AppearanceKind(fixture.collection.effectiveAppearance) == .light {
            #expect(grid.labelPlate != nil)
            #expect(fixture.gridView("item-01.txt")?.nameLabel.plateColor != nil)
        }
        try await fixture.switchLayout(.tiles)
        #expect(fixture.collection.backgroundColors.first == Theme.contentBackground)
        try await fixture.switchLayout(.details)
        #expect(fixture.details != nil)
    }

    @Test func aPictureBackgroundIsLoadedThroughTheFileSystemLayer() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(names, in: "Documents")
        let picture = fixture.temp.url("wallpaper.png")
        let image = NSImage(size: NSSize(width: 40, height: 30), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            return true
        }
        let data = try #require(image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) })
        try data.write(to: picture)
        try await fixture.openGrid("Documents", layout: .largeIcons) {
            $0.preset.background = .picture(StoredBookmark(path: picture.path(percentEncoded: false)))
        }
        let grid = try #require(fixture.grid)
        #expect(grid.backgroundView != nil)
        #expect(fixture.collection.backgroundView === grid.backgroundView)
        #expect(fixture.collection.backgroundViewScrollsWithContent)
    }

    @Test func checkBoxesSitOnTheIconAndToggleLikeCommandClick() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewItemCheckBoxes.name: .bool(true)])
        fixture.files(names, in: "Documents")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let view = try #require(fixture.gridView("item-02.txt"))
        #expect(view.iconView.content?.checkbox == .off)
        #expect(view.iconView.checkbox?.isHidden == true)
        fixture.tab.selection.select(fixture.rowID("item-01.txt"))
        await fixture.settleGrid()
        // With a selection every box is visible; clicking one toggles that item only.
        #expect(fixture.gridView("item-02.txt")?.iconView.checkbox?.isHidden == false)
        let box = try #require(fixture.gridView("item-02.txt")?.iconView.checkbox)
        box.performClick(nil)
        #expect(Set(fixture.selectedNames) == ["item-01.txt", "item-02.txt"])
        let point = fixture.collection.convert(NSPoint(x: box.frame.midX, y: box.frame.midY), from: box.superview)
        #expect(fixture.grid?.hit(at: point) == .item(fixture.rowID("item-02.txt"), .checkBox))
    }

    @Test func switchingLayoutsKeepsTheSelectionAndRevealsTheFirstSelectedItem() async throws {
        let fixture = try await BrowserFixture.make()
        let many = (1...300).map { String(format: "file-%03d.txt", $0) }
        fixture.files(many, in: "Documents")
        try await fixture.open("Documents", size: NSSize(width: 700, height: 300))
        fixture.tab.selection.setSelection([fixture.rowID("file-250.txt"), fixture.rowID("file-251.txt")])
        let listings = fixture.fileSystem.listedFolderPaths.count
        try await fixture.switchLayout(.mediumIcons)
        #expect(Set(fixture.selectedNames) == ["file-250.txt", "file-251.txt"])
        #expect(fixture.controller?.visibleItemIDs.contains(fixture.rowID("file-250.txt")) == true)
        try await fixture.switchLayout(.list)
        #expect(fixture.controller?.visibleItemIDs.contains(fixture.rowID("file-250.txt")) == true)
        try await fixture.switchLayout(.content)
        #expect(fixture.controller?.visibleItemIDs.contains(fixture.rowID("file-250.txt")) == true)
        #expect(fixture.fileSystem.listedFolderPaths.count == listings)
    }
}
