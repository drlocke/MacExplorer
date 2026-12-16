import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G049: the popovers of the file views (the column-header filter, the info tip, the
/// invalid-character balloon of the rename field) close with ⎋, and the keyboard focus returns
/// to the control that opened them.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct PopoverEscapeTests {
    private func makeFixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        for (name, type) in [("a.txt", "Text Document"), ("b.txt", "Text Document"), ("c.pdf", "PDF document")] {
            fixture.fileSystem.addFile(fixture.home + "/Documents/" + name, typeDescription: type)
        }
        try await fixture.open("Documents")
        return fixture
    }

    @Test func escapeClosesTheHeaderFilterAndTheFocusReturnsToTheHeader() async throws {
        let fixture = try await makeFixture()
        let details = try #require(fixture.details)
        let header = details.headerView
        let typeColumn = try #require(fixture.outline.tableColumns.firstIndex { $0.identifier.rawValue == PropertyKey.type.rawValue })
        fixture.hostWindow?.makeFirstResponder(header)
        header.setFocusedColumn(typeColumn)
        // ⌥↓ opens the focused column's filter.
        header.keyDown(with: fixture.key(0x7D, "\u{F701}", modifiers: [.option, .function]))
        let popover = try #require(details.filterPopover)
        #expect(popover.key == .type)
        // Something inside the popover took the keyboard (its check boxes are in its own window).
        fixture.hostWindow?.makeFirstResponder(nil)
        popover.contentView.cancelOperation(nil)
        #expect(!popover.popover.isShown)
        #expect(fixture.hostWindow?.firstResponder === header)
        #expect(header.focusedColumn == typeColumn, "the same header cell has the focus again")

        // Opened with the mouse from the list, it gives the focus back to the list.
        fixture.focusList()
        details.headerFilterClicked(.type, relativeTo: header.headerRect(ofColumn: typeColumn), in: header)
        let clicked = try #require(details.filterPopover)
        fixture.hostWindow?.makeFirstResponder(nil)
        clicked.contentView.cancelOperation(nil)
        #expect(fixture.hostWindow?.firstResponder === fixture.outline)
    }

    @Test func escapeClosesTheInfoTipAndTheListKeepsTheFocus() async throws {
        let fixture = try await makeFixture()
        fixture.focusList()
        let tips = fixture.context.infoTips
        let id = fixture.rowID("a.txt")
        fixture.tab.selection.select(id)
        tips.pointerMoved(over: id, frame: NSRect(x: 100, y: 100, width: 200, height: 20), nameIsTruncated: false)
        try await eventuallyOnMain("the tip opens") { tips.isShown }
        fixture.press(0x35, "\u{1B}")
        #expect(!tips.isShown)
        #expect(fixture.hostWindow?.firstResponder === fixture.outline)
        #expect(fixture.tab.selection.selectedIDs == [id], "⎋ only closed the tip")
    }

    @Test func escapeClosesTheInvalidCharacterBalloonAndTheRenameGoesOn() async throws {
        let fixture = try await makeFixture()
        let id = fixture.rowID("a.txt")
        fixture.tab.selection.select(id)
        fixture.tab.rename.begin(item: id)
        let field = try #require(fixture.context.rename.field)
        let editor = try #require(field.currentEditor() as? FileNameFieldEditor)
        editor.feedback = {}
        field.balloon.announce = { _ in }
        editor.insertText(":", replacementRange: editor.selectedRange())
        try await eventuallyOnMain("the balloon explains the colon") { field.balloon.isShown }
        // The first ⎋ closes the balloon; the field keeps the focus and the edit goes on.
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(!field.balloon.isShown)
        #expect(fixture.tab.rename.isEditing)
        #expect(fixture.hostWindow?.firstResponder === field.currentEditor())
        // The next ⎋ cancels the rename and the list has the focus again.
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        try await eventuallyOnMain("the rename is cancelled") { !fixture.tab.rename.isEditing }
        #expect(fixture.hostWindow?.firstResponder === fixture.outline)
    }
}
