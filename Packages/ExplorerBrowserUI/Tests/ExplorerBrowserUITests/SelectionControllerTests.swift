import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-180 … VIEW-182, VIEW-092, VIEW-144, VIEW-191, A11Y-G112: clicks and the focus ring.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct SelectionControllerTests {
    private func fixture(files: [String] = (1...12).map { String(format: "item-%02d.txt", $0) }, settings: [String: SettingValue] = [:]) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make(settings: settings)
        fixture.files(files, in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        return fixture
    }

    @Test func aClickSelectsOnlyTheItemAndEmptySpaceClearsTheSelection() async throws {
        let fixture = try await fixture()
        let point = try #require(fixture.namePoint(of: "item-03.txt"))
        fixture.click(at: point)
        #expect(fixture.selectedNames == ["item-03.txt"])
        #expect(fixture.tab.selection.anchorID == fixture.rowID("item-03.txt"))
        let below = NSPoint(x: 40, y: fixture.outline.rect(ofRow: fixture.outline.numberOfRows - 1).maxY + 40)
        fixture.click(at: below)
        #expect(fixture.selectedNames.isEmpty)
        #expect(fixture.tab.selection.focusedID == fixture.rowID("item-03.txt"))
    }

    @Test func clickingTheEmptyPartOfARowSelectsTheWholeRow() async throws {
        let fixture = try await fixture()
        let point = try #require(fixture.emptyRowPoint(of: "item-05.txt"))
        fixture.click(at: point)
        #expect(fixture.selectedNames == ["item-05.txt"])
    }

    @Test func commandClickTogglesAndShiftClickRangesFollowTheAnchor() async throws {
        let fixture = try await fixture()
        fixture.click(at: try #require(fixture.namePoint(of: "item-03.txt")))
        fixture.click(at: try #require(fixture.namePoint(of: "item-07.txt")), modifiers: .shift)
        #expect(fixture.selectedNames == ["item-03.txt", "item-04.txt", "item-05.txt", "item-06.txt", "item-07.txt"])
        fixture.click(at: try #require(fixture.namePoint(of: "item-10.txt")), modifiers: .command)
        fixture.click(at: try #require(fixture.namePoint(of: "item-12.txt")), modifiers: [.command, .shift])
        #expect(fixture.selectedNames == ["item-03.txt", "item-04.txt", "item-05.txt", "item-06.txt", "item-07.txt", "item-10.txt", "item-11.txt", "item-12.txt"])
        fixture.click(at: try #require(fixture.namePoint(of: "item-04.txt")), modifiers: .command)
        #expect(!fixture.selectedNames.contains("item-04.txt"))
        #expect(fixture.selectedNames.count == 7)
    }

    @Test func commandClickMovesTheAnchorForTheNextShiftClick() async throws {
        let fixture = try await fixture()
        fixture.click(at: try #require(fixture.namePoint(of: "item-01.txt")))
        fixture.click(at: try #require(fixture.namePoint(of: "item-04.txt")), modifiers: .command)
        fixture.click(at: try #require(fixture.namePoint(of: "item-06.txt")), modifiers: .shift)
        #expect(fixture.selectedNames == ["item-04.txt", "item-05.txt", "item-06.txt"])
    }

    @Test func aPlainClickInsideAMultiSelectionCollapsesItOnRelease() async throws {
        let fixture = try await fixture()
        fixture.tab.selection.setSelection([fixture.rowID("item-02.txt"), fixture.rowID("item-03.txt")])
        fixture.click(at: try #require(fixture.namePoint(of: "item-03.txt")))
        #expect(fixture.selectedNames == ["item-03.txt"])
    }

    @Test func aDoubleClickOpensThroughTheOpenCommand() async throws {
        let fixture = try await fixture()
        let recorder = fixture.record([.fileOpen])
        let point = try #require(fixture.namePoint(of: "item-02.txt"))
        fixture.click(at: point)
        fixture.click(at: point, clickCount: 2)
        try await eventuallyOnMain { recorder.commands == [.fileOpen] }
        #expect(recorder.performed.first?.1.items.map(\.name) == ["item-02.txt"])
    }

    @Test func aSlowSecondClickOnTheNameRenamesAndADoubleClickDoesNot() async throws {
        let fixture = try await fixture()
        let point = try #require(fixture.namePoint(of: "item-02.txt"))
        let start = ProcessInfo.processInfo.systemUptime
        fixture.click(at: point, timestamp: start)
        fixture.click(at: point, timestamp: start + 0.3)
        #expect(fixture.context.selection.hasPendingRename)
        try await eventuallyOnMain { fixture.tab.rename.isEditing }
        #expect(fixture.tab.rename.session?.itemID == fixture.rowID("item-02.txt"))
        fixture.tab.rename.cancel()
        // Too late (beyond the double-click interval + 1.5 s): no rename.
        fixture.click(at: point, timestamp: start + 10)
        fixture.click(at: point, timestamp: start + 12)
        #expect(!fixture.context.selection.hasPendingRename)
    }

    @Test func slowClickRenameRespectsTheSettingAndSwitchControl() async throws {
        let fixture = try await fixture(settings: [AppSettings.Keys.accessibilityRenameByClickingName.name: .bool(false)])
        let point = try #require(fixture.namePoint(of: "item-02.txt"))
        let start = ProcessInfo.processInfo.systemUptime
        fixture.click(at: point, timestamp: start)
        fixture.click(at: point, timestamp: start + 0.3)
        #expect(!fixture.context.selection.hasPendingRename)
        try await fixture.set(true, for: AppSettings.Keys.accessibilityRenameByClickingName)
        fixture.accessibilitySource.change { $0.switchControlEnabled = true }
        fixture.click(at: point, timestamp: start + 1)
        fixture.click(at: point, timestamp: start + 1.3)
        #expect(!fixture.context.selection.hasPendingRename)
    }

    @Test func singleClickModeOpensOnClickAndSelectsOnHover() async throws {
        let fixture = try await fixture(settings: [AppSettings.Keys.generalClickItems.name: .string("singleClick")])
        let recorder = fixture.record([.fileOpen])
        let point = try #require(fixture.namePoint(of: "item-04.txt"))
        fixture.click(at: point)
        try await eventuallyOnMain { recorder.commands == [.fileOpen] }
        fixture.click(at: point, clickCount: 2)
        await fixture.settle()
        #expect(recorder.commands.count == 1)
        fixture.context.selection.hoverSelect(fixture.rowID("item-06.txt"), modifiers: [])
        #expect(fixture.selectedNames == ["item-06.txt"])
        fixture.context.selection.hoverSelect(fixture.rowID("item-08.txt"), modifiers: .command)
        #expect(fixture.selectedNames == ["item-06.txt", "item-08.txt"])
        fixture.context.selection.pointerEntered(fixture.rowID("item-09.txt"), modifiers: [])
        try await eventuallyOnMain(timeout: .seconds(2)) { fixture.selectedNames == ["item-09.txt"] }
    }

    @Test func theFocusRingShowsForAFocusOnlyMoveAndNotAfterAClick() async throws {
        let fixture = try await fixture()
        let details = try #require(fixture.details)
        fixture.click(at: try #require(fixture.namePoint(of: "item-01.txt")))
        await fixture.settle()
        #expect(!details.showsKeyboardFocus)
        let rowView = fixture.outline.rowView(atRow: 0, makeIfNecessary: false) as? DetailsRowView
        #expect(rowView?.showsFocusRing == false)
        fixture.press(0x7D, "\u{F701}", modifiers: [.option, .function])
        fixture.press(0x7D, "\u{F701}", modifiers: [.option, .function])
        await fixture.settle()
        #expect(fixture.selectedNames == ["item-01.txt"])
        #expect(fixture.tab.selection.focusedID == fixture.rowID("item-03.txt"))
        let focusedRow = fixture.outline.rowView(atRow: 2, makeIfNecessary: false) as? DetailsRowView
        #expect(focusedRow?.showsFocusRing == true)
    }

    @Test func checkBoxesToggleLikeCommandClickAndTheHeaderSelectsAll() async throws {
        let fixture = try await fixture(settings: [AppSettings.Keys.viewItemCheckBoxes.name: .bool(true)])
        let details = try #require(fixture.details)
        let first = try #require(fixture.outline.view(atColumn: 0, row: 1, makeIfNecessary: true) as? NameCellView)
        let second = try #require(fixture.outline.view(atColumn: 0, row: 4, makeIfNecessary: true) as? NameCellView)
        first.checkBox?.onToggle?()
        second.checkBox?.onToggle?()
        #expect(fixture.selectedNames == ["item-02.txt", "item-05.txt"])
        await fixture.settle()
        #expect(first.checkBox?.accessibilityLabel() == CheckboxOverlay.Kind.item.label)
        let nameHeader = try #require(details.tableColumn(for: .name)?.headerCell as? DetailsHeaderCell)
        #expect(nameHeader.selectAllState == .mixed)
        details.headerSelectAllClicked()
        #expect(fixture.selectedNames.count == 12)
        await fixture.settle()
        #expect(nameHeader.selectAllState == .on)
        details.headerSelectAllClicked()
        #expect(fixture.selectedNames.isEmpty)
        await fixture.settle()
        #expect(nameHeader.selectAllState == .off)
    }

    @Test func theCellOrderIsCheckBoxIconNameTagDots() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewItemCheckBoxes.name: .bool(true)])
        // The file-system layer shows ":" of on-disk names as "/" (NAV-G001).
        fixture.fileSystem.add(FileItem(url: URL(filePath: fixture.home + "/Documents/a:b.txt"), displayName: "a/b.txt", kind: .file,
                                        typeDescription: "Text", size: 10, tags: [FinderTag(name: "Red", color: .red)]))
        try await fixture.open("Documents")
        let cell = try #require(fixture.outline.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NameCellView)
        cell.checkBoxVisible = true
        cell.layoutSubtreeIfNeeded()
        let box = try #require(cell.checkBox)
        #expect(box.frame.midX < cell.iconView.frame.minX)
        #expect(cell.iconView.frame.maxX <= cell.nameLabel.frame.minX)
        #expect(!cell.tagDots.isHidden)
        #expect(cell.tagDots.frame.minX >= cell.nameLabel.frame.minX)
        #expect(cell.nameLabel.stringValue == "a/b.txt")
    }
}
