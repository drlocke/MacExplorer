import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

private typealias Sort = ExplorerCore.SortDescriptor

/// VIEW-040, VIEW-042, A11Y-G004: header sorting and header semantics.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DetailsHeaderViewTests {
    @Test func aPlainClickSortsByTheDefaultDirectionAndASecondClickReverses() {
        let byName = [Sort(key: .name, ascending: true)]
        #expect(DetailsViewController.sort(after: .dateModified, addingSortKey: false, current: byName) == [Sort(key: .dateModified, ascending: false)])
        #expect(DetailsViewController.sort(after: .size, addingSortKey: false, current: byName) == [Sort(key: .size, ascending: false)])
        #expect(DetailsViewController.sort(after: .name, addingSortKey: false, current: [Sort(key: .size, ascending: false)]) == byName)
        #expect(DetailsViewController.sort(after: .name, addingSortKey: false, current: byName) == [Sort(key: .name, ascending: false)])
        // Relevance-ordered results without an indicator: the first click sorts in the default direction.
        #expect(DetailsViewController.sort(after: .name, addingSortKey: false, current: byName, showsIndicator: false) == byName)
    }

    @Test func shiftClicksAddUpToThreeKeysAndAPlainClickResets() {
        let type = [Sort(key: .type, ascending: true)]
        let two = DetailsViewController.sort(after: .dateModified, addingSortKey: true, current: type)
        #expect(two == [Sort(key: .type, ascending: true), Sort(key: .dateModified, ascending: false)])
        let reversedSecond = DetailsViewController.sort(after: .dateModified, addingSortKey: true, current: two)
        #expect(reversedSecond == [Sort(key: .type, ascending: true), Sort(key: .dateModified, ascending: true)])
        let three = DetailsViewController.sort(after: .size, addingSortKey: true, current: two)
        #expect(three.count == 3)
        let replaced = DetailsViewController.sort(after: .name, addingSortKey: true, current: three)
        #expect(replaced.map(\.key) == [.type, .dateModified, .name])
        #expect(DetailsViewController.sort(after: .size, addingSortKey: false, current: replaced) == [Sort(key: .size, ascending: false)])
    }

    @Test func clickingAHeaderSortsTheTabAndTheIndicatorFollows() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        details.headerClicked(.size, addingSortKey: false)
        try await eventuallyOnMain { fixture.tab.viewSettings.sort.first?.key == .size }
        await fixture.settle()
        let sizeCell = try #require(details.tableColumn(for: .size)?.headerCell as? DetailsHeaderCell)
        #expect(sizeCell.sort?.level == 1)
        #expect(sizeCell.sort?.ascending == false)
        let nameCell = try #require(details.tableColumn(for: .name)?.headerCell as? DetailsHeaderCell)
        #expect(nameCell.sort == nil)
        details.headerClicked(.type, addingSortKey: true)
        try await eventuallyOnMain { fixture.tab.viewSettings.sort.count == 2 }
        await fixture.settle()
        #expect((details.tableColumn(for: .type)?.headerCell as? DetailsHeaderCell)?.sort?.level == 2)
    }

    @Test func theSortedHeaderReadsItsDirectionInEnglishAndGerman() {
        let cell = DetailsHeaderCell(textCell: "Name")
        cell.stringValue = "Name"
        cell.sort = (level: 1, ascending: true)
        LocalizationOverride.$language.withValue("en") {
            #expect(cell.accessibilityLabel() == "Name, sorted ascending")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(cell.accessibilityLabel() == "Name, aufsteigend sortiert")
            cell.sort = (level: 1, ascending: false)
            #expect(cell.accessibilityLabel() == "Name, absteigend sortiert")
        }
        #expect(cell.accessibilitySortDirection() == .descending)
        cell.sort = (level: 2, ascending: true)
        #expect(cell.accessibilitySortDirection() == .unknown)
        cell.sort = nil
        #expect(cell.accessibilityLabel() == "Name")
        #expect(cell.accessibilitySortDirection() == .unknown)
    }

    @Test func theFilterGlyphAppearsOnHoverFocusOrAnActiveFilterAndTheSizeIncludesIt() {
        let cell = DetailsHeaderCell(textCell: "Type")
        cell.stringValue = "Type"
        cell.isFilterable = true
        #expect(!cell.showsFilterGlyph)
        cell.isHovered = true
        #expect(cell.showsFilterGlyph)
        cell.isHovered = false
        cell.hasKeyboardFocus = true
        #expect(cell.showsFilterGlyph)
        cell.hasKeyboardFocus = false
        cell.isFilterActive = true
        #expect(cell.showsFilterGlyph)
        let frame = NSRect(x: 0, y: 0, width: 120, height: 24)
        #expect(cell.filterRect(forBounds: frame).maxX <= frame.maxX)
        cell.sort = (level: 1, ascending: true)
        #expect(cell.indicatorRect(forBounds: frame).maxX <= cell.filterRect(forBounds: frame).minX)
        let plain = DetailsHeaderCell(textCell: "Type")
        plain.stringValue = "Type"
        #expect(cell.cellSize.width > plain.cellSize.width)
        cell.isFilterable = false
        #expect(!cell.showsFilterGlyph)
        #expect(cell.filterRect(forBounds: frame) == .zero)
    }

    @Test func titlesLineUpWithTheValuesAndTheFilterGlyphNeverMovesThem() {
        let frame = NSRect(x: 100, y: 0, width: 120, height: 28)
        let date = DetailsHeaderCell(textCell: "Date modified")
        date.key = .dateModified
        date.alignment = .left
        date.isFilterable = true
        // Leading titles start 4 pt further in (with the value labels), Name 2 pt (with the icon).
        #expect(date.titleRect(forCellFrame: frame).minX == frame.minX + 4)
        let name = DetailsHeaderCell(textCell: "Name")
        name.key = .name
        name.alignment = .left
        #expect(name.titleRect(forCellFrame: frame).minX == frame.minX + 2)
        name.selectAllState = .off
        #expect(name.titleRect(forCellFrame: frame).minX == frame.minX + DetailsHeaderCell.checkBoxWidth)
        // A trailing title ends where the values end, whether or not the ▾ shows; the ▾ moves to
        // the leading edge.
        let size = DetailsHeaderCell(textCell: "Size")
        size.key = .size
        size.alignment = .right
        size.isFilterable = true
        let resting = size.titleRect(forCellFrame: frame)
        #expect(resting.maxX == frame.maxX - DetailsHeaderCell.trailingTitleInset)
        size.isHovered = true
        #expect(size.showsFilterGlyph)
        #expect(size.titleRect(forCellFrame: frame) == resting)
        #expect(size.filterRect(forBounds: frame).minX == frame.minX + 2)
        #expect(size.filterRect(forBounds: frame).maxX <= resting.minX)
        // Sorting by it reserves the indicator at the trailing edge (Finder).
        size.sort = (level: 1, ascending: false)
        #expect(size.titleRect(forCellFrame: frame).maxX == frame.maxX - DetailsHeaderCell.trailingTitleInset - DetailsHeaderCell.indicatorWidth)
        #expect(size.indicatorRect(forBounds: frame).maxX == frame.maxX - 2)
        #expect(!size.filterRect(forBounds: frame).intersects(size.indicatorRect(forBounds: frame)))
    }

    @Test func theMixedSelectAllBoxShowsItsMinus() throws {
        // A filled box drawn in one palette colour hides its mark; the mark is white on the accent.
        #expect(DetailsHeaderCell.checkBoxColors(.mixed) == [.white, .controlAccentColor])
        #expect(DetailsHeaderCell.checkBoxColors(.on) == [.white, .controlAccentColor])
        #expect(DetailsHeaderCell.checkBoxColors(.off) == [.secondaryLabelColor])
        let cell = DetailsHeaderCell(textCell: "Name")
        cell.key = .name
        cell.selectAllState = .mixed
        let frame = NSRect(x: 0, y: 0, width: 120, height: 28)
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 240, pixelsHigh: 56, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = frame.size
        let view = NSView(frame: frame)
        view.appearance = NSAppearance(named: .aqua)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            cell.drawInterior(withFrame: frame, in: view)
        }
        NSGraphicsContext.restoreGraphicsState()
        let box = cell.checkBoxRect(forBounds: frame)
        // The centre (the minus) is light, a point between the minus and the edge is not.
        let centre = try #require(rep.colorAt(x: Int(box.midX * 2), y: Int(box.midY * 2)))
        let beside = try #require(rep.colorAt(x: Int(box.midX * 2), y: Int((box.midY - 3.5) * 2)))
        #expect(centre.alphaComponent > 0.5 && centre.brightnessComponent > 0.8 && centre.saturationComponent < 0.2)
        #expect(beside.alphaComponent > 0.5 && (beside.saturationComponent > 0.3 || beside.brightnessComponent < 0.7))
    }

    @Test func theSizeHeaderOfAFolderPutsItsFilterGlyphAtTheLeadingEdge() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let column = try #require(details.outlineView.tableColumns.firstIndex { $0.identifier.rawValue == PropertyKey.size.rawValue })
        let cell = try #require(details.headerView.cell(ofColumn: column))
        #expect(cell.filterIsLeading)
        let rect = details.headerView.headerRect(ofColumn: column)
        let glyph = cell.filterRect(forBounds: rect)
        #expect(glyph.minX >= rect.minX && glyph.maxX < rect.midX)
    }

    @Test func pressingAHeaderThroughAccessibilitySortsAndShowMenuOpensTheHeaderMenu() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let cell = try #require(details.tableColumn(for: .dateModified)?.headerCell as? DetailsHeaderCell)
        #expect(cell.accessibilityPerformPress())
        try await eventuallyOnMain { fixture.tab.viewSettings.sort.first?.key == .dateModified }
        #expect(cell.accessibilityPerformShowMenu())
        let menu = try #require(fixture.popper.lastMenu)
        #expect(menu.items.contains { $0.title == CommandCatalog.title(of: .columnSizeToFit) })
    }

    @Test func theHeaderKeyboardMovesBetweenColumnsAndSorts() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let header = details.headerView
        header.setFocusedColumn(0)
        header.keyDown(with: fixture.key(0x7C, "\u{F703}"))
        #expect(header.focusedColumn == 1)
        header.keyDown(with: fixture.key(0x7B, "\u{F702}"))
        #expect(header.focusedColumn == 0)
        header.keyDown(with: fixture.key(0x7C, "\u{F703}"))
        let key = try #require(header.key(ofColumn: 1))
        header.keyDown(with: fixture.key(0x31, " "))
        try await eventuallyOnMain { fixture.tab.viewSettings.sort.first?.key == key }
        header.keyDown(with: fixture.key(0x2E, "m", modifiers: [.shift, .command]))
        #expect(fixture.popper.menus.count == 1)
        #expect(fixture.popper.keyboardLocations.count == 1)
    }
}
