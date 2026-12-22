import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-025: the arithmetic of the columns that fill the empty space.
struct ColumnFillTests {
    private let columns: [(key: PropertyKey, width: CGFloat)] = [(.name, 300), (.dateModified, 140), (.type, 120), (.size, 90)]

    @Test func nameTakesAllTheEmptySpaceByDefault() {
        let widths = ColumnFill(availableWidth: 1_000, weights: [.name: 1]).widths(of: columns)
        #expect(widths == [.name: 650, .dateModified: 140, .type: 120, .size: 90])
    }

    @Test func theWeightsShareTheEmptySpaceInWholePoints() {
        let widths = ColumnFill(availableWidth: 1_000, weights: [.name: 2, .type: 1]).widths(of: columns)
        #expect(widths == [.name: 533, .dateModified: 140, .type: 237, .size: 90])
        #expect(widths.values.reduce(0, +) == 1_000)
    }

    @Test(arguments: [CGFloat(650), 649, 300, 0, -20])
    func columnsNeverGetNarrower(availableWidth: CGFloat) {
        let widths = ColumnFill(availableWidth: availableWidth, weights: [.name: 1, .size: 3]).widths(of: columns)
        #expect(widths == [.name: 300, .dateModified: 140, .type: 120, .size: 90])
    }

    @Test func nameFillsWhenNoWeightedColumnIsShown() {
        #expect(ColumnFill(availableWidth: 700, weights: [.authors: 4]).widths(of: columns)[.name] == 350)
        #expect(ColumnFill(availableWidth: 700, weights: [:]).widths(of: columns)[.name] == 350)
    }

    @Test func aDraggedDividerNeverStoresTheFilledRoom() {
        // Not moved, narrower within the filled room, narrower than its own width, wider.
        #expect(ColumnFill.ownWidth(300, displayedWidth: 650, draggedWidth: 650) == 300)
        #expect(ColumnFill.ownWidth(300, displayedWidth: 650, draggedWidth: 500) == 300)
        #expect(ColumnFill.ownWidth(300, displayedWidth: 650, draggedWidth: 200) == 200)
        #expect(ColumnFill.ownWidth(300, displayedWidth: 650, draggedWidth: 700) == 700)
        #expect(ColumnFill.ownWidth(140, displayedWidth: 140, draggedWidth: 100) == 100)
    }
}

/// VIEW-025: the Details table fills its width and follows every change of it.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DetailsColumnFillTests {
    private func open(settings: [String: SettingValue] = [:], width: CGFloat = 1_100) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make(settings: settings)
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents", size: NSSize(width: width, height: 600))
        return fixture
    }

    private func width(_ key: PropertyKey, in fixture: BrowserFixture) throws -> CGFloat {
        try #require(fixture.details?.tableColumn(for: key)).width
    }

    private func storedWidth(_ key: PropertyKey, in fixture: BrowserFixture) throws -> CGFloat {
        CGFloat(try #require(fixture.tab.viewSettings.columns.first { $0.key == key }).width)
    }

    /// The trailing edge of the last column as drawn: with the margins the table's style adds
    /// around the columns, which no column width contains.
    private func total(_ fixture: BrowserFixture) -> CGFloat { fixture.outline.rect(ofColumn: fixture.outline.numberOfColumns - 1).maxX }

    private func fillable(_ fixture: BrowserFixture) throws -> CGFloat {
        try #require(fixture.details?.scrollView as? BrowserScrollView).fillableWidth
    }

    private func resize(_ fixture: BrowserFixture, to width: CGFloat) async {
        fixture.hostWindow?.setContentSize(NSSize(width: width, height: 600))
        await fixture.settle()
    }

    @Test func nameFollowsTheWindowAndTheStoredWidthsStay() async throws {
        let fixture = try await open()
        let stored = fixture.tab.viewSettings.columns
        let date = try width(.dateModified, in: fixture)
        #expect(try abs(total(fixture) - fillable(fixture)) < 1)
        // Nothing to scroll sideways.
        #expect(fixture.outline.frame.width <= fixture.details?.scrollView.contentView.bounds.width ?? 0)
        let before = try width(.name, in: fixture)
        await resize(fixture, to: 1_400)
        #expect(try abs(width(.name, in: fixture) - before - 300) < 1)
        #expect(try abs(total(fixture) - fillable(fixture)) < 1)
        await resize(fixture, to: 1_000)
        #expect(try abs(width(.name, in: fixture) - before + 100) < 1)
        #expect(try width(.dateModified, in: fixture) == date)
        // Narrower than the columns: every column keeps its own width and the list scrolls.
        await resize(fixture, to: 400)
        #expect(try width(.name, in: fixture) == storedWidth(.name, in: fixture))
        #expect(try width(.dateModified, in: fixture) == date)
        #expect(try total(fixture) > fillable(fixture))
        await resize(fixture, to: 1_100)
        #expect(try abs(width(.name, in: fixture) - before) < 1)
        #expect(fixture.tab.viewSettings.columns == stored)
    }

    @Test func aFilledColumnMayExceedTheLargestChosenWidth() async throws {
        let fixture = try await open(width: 3_200)
        #expect(try width(.name, in: fixture) > 2_000)
        #expect(try abs(total(fixture) - fillable(fixture)) < 1)
    }

    @Test func turningTheSettingOffRestoresTheOwnWidths() async throws {
        let fixture = try await open()
        #expect(try width(.name, in: fixture) > storedWidth(.name, in: fixture))
        try await fixture.set(false, for: AppSettings.Keys.viewDetailsFillEmptySpace)
        #expect(try width(.name, in: fixture) == storedWidth(.name, in: fixture))
        await resize(fixture, to: 1_400)
        #expect(try width(.name, in: fixture) == storedWidth(.name, in: fixture))
        try await fixture.set(true, for: AppSettings.Keys.viewDetailsFillEmptySpace)
        #expect(try abs(total(fixture) - fillable(fixture)) < 1)
    }

    @Test func theWeightsApplyAtOnce() async throws {
        let fixture = try await open()
        let typeBefore = try width(.type, in: fixture)
        let empty = try width(.name, in: fixture) - storedWidth(.name, in: fixture)
        try await fixture.set(["name": 3, "type": 1], for: AppSettings.Keys.viewDetailsFillWeights)
        #expect(try abs(width(.type, in: fixture) - typeBefore - empty / 4) <= 1)
        #expect(try abs(width(.name, in: fixture) - storedWidth(.name, in: fixture) - empty * 3 / 4) <= 1)
        #expect(try abs(total(fixture) - fillable(fixture)) < 1)
    }

    @Test func draggingADividerStoresOnlyThatColumnAndFillsAgain() async throws {
        let fixture = try await open()
        let details = try #require(fixture.details)
        let ownName = try storedWidth(.name, in: fixture)
        let nameBefore = try width(.name, in: fixture)
        let typeBefore = try width(.type, in: fixture)
        // Another column 50 pt wider: Name gives the room back.
        try #require(details.tableColumn(for: .type)).width = typeBefore + 50
        details.persistColumnWidths(fixture.context)
        await fixture.settle()
        #expect(try storedWidth(.type, in: fixture) == typeBefore + 50)
        #expect(try storedWidth(.name, in: fixture) == ownName)
        #expect(try abs(width(.name, in: fixture) - nameBefore + 50) < 1)
        // Name a little narrower: it fills the room again.
        try #require(details.tableColumn(for: .name)).width -= 30
        details.persistColumnWidths(fixture.context)
        await fixture.settle()
        #expect(try storedWidth(.name, in: fixture) == ownName)
        #expect(try abs(total(fixture) - fillable(fixture)) < 1)
        // Name wider than the list: the width the user chose is kept.
        let wide = try width(.name, in: fixture) + 200
        try #require(details.tableColumn(for: .name)).width = wide
        details.persistColumnWidths(fixture.context)
        await fixture.settle()
        #expect(try storedWidth(.name, in: fixture) == wide)
        #expect(try width(.name, in: fixture) == wide)
    }

    /// The real header tracking: the width is stored and the space filled as soon as the mouse
    /// button is released, without waiting for the coalesced save.
    @Test func releasingTheDividerFillsAtOnce() async throws {
        let fixture = try await open()
        let details = try #require(fixture.details)
        let window = try #require(fixture.hostWindow)
        let header = details.headerView
        let column = try #require(fixture.outline.tableColumns.firstIndex { $0.identifier.rawValue == PropertyKey.type.rawValue })
        let typeBefore = try width(.type, in: fixture)
        let edge = header.headerRect(ofColumn: column)
        func event(_ type: NSEvent.EventType, offset: CGFloat) throws -> NSEvent {
            let point = header.convert(NSPoint(x: edge.maxX - 1 + offset, y: edge.midY), to: nil)
            return try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                                   pressure: type == .leftMouseUp ? 0 : 1))
        }
        // Mouse events other tests of the process left in the shared queue would end the tracking early.
        let mouse: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        while NSApplication.shared.nextEvent(matching: mouse, until: .distantPast, inMode: .eventTracking, dequeue: true) != nil {}
        for offset in [CGFloat(10), 25, 40] { NSApplication.shared.postEvent(try event(.leftMouseDragged, offset: offset), atStart: false) }
        NSApplication.shared.postEvent(try event(.leftMouseUp, offset: 40), atStart: false)
        header.mouseDown(with: try event(.leftMouseDown, offset: 0))
        #expect(try abs(width(.type, in: fixture) - typeBefore - 40) <= 1)
        #expect(try abs(total(fixture) - fillable(fixture)) < 1)
        await fixture.settle()
        #expect(try abs(storedWidth(.type, in: fixture) - typeBefore - 40) <= 1)
    }

    @Test func aDoubleClickedDividerStoresTheFittingWidth() async throws {
        let fixture = try await open(settings: ["view.details.fillWeights": .object(["name": .int(1), "type": .int(1)])])
        let details = try #require(fixture.details)
        let column = try #require(fixture.outline.tableColumns.firstIndex { $0.identifier.rawValue == PropertyKey.type.rawValue })
        let tableColumn = fixture.outline.tableColumns[column]
        let fitting = details.sizer.fittingWidth(of: tableColumn)
        tableColumn.width = details.outlineView(fixture.outline, sizeToFitWidthOfColumn: column)
        #expect(tableColumn.width > fitting)
        details.persistColumnWidths(fixture.context)
        await fixture.settle()
        #expect(try storedWidth(.type, in: fixture) == fitting)
        #expect(try abs(total(fixture) - fillable(fixture)) < 1)
    }

    @Test func fittingTheColumnsToTheWindowTakesPrecedence() async throws {
        let fixture = try await open(settings: ["view.details.fitColumnsToWindow": .bool(true)])
        try await fixture.set(["type": 5], for: AppSettings.Keys.viewDetailsFillWeights)
        #expect(try abs(width(.type, in: fixture) - storedWidth(.type, in: fixture)) < 1)
    }

    @Test func theRoomOfAnOverlayScrollerStaysFree() async throws {
        let fixture = try await open()
        let scrollView = try #require(fixture.details?.scrollView as? BrowserScrollView)
        scrollView.scrollerStyle = .overlay
        await fixture.settle()
        let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay)
        #expect(abs(total(fixture) - (scrollView.contentView.bounds.width - scroller)) < 1)
        scrollView.scrollerStyle = .legacy
        await fixture.settle()
        #expect(abs(total(fixture) - scrollView.contentView.bounds.width) < 1)
    }
}
