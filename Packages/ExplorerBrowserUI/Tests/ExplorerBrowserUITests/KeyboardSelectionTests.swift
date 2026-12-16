import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-184, VIEW-185, VIEW-186, VIEW-051, A11Y-G041: keyboard navigation and selection.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct KeyboardSelectionTests {
    private let names = (1...20).map { String(format: "item-%02d.txt", $0) }

    private func fixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.files(names, in: "Documents")
        try await fixture.open("Documents", size: NSSize(width: 800, height: 260))
        fixture.focusList()
        return fixture
    }

    private enum Key {
        static let up: (UInt16, String) = (0x7E, "\u{F700}")
        static let down: (UInt16, String) = (0x7D, "\u{F701}")
        static let home: (UInt16, String) = (0x73, "\u{F729}")
        static let end: (UInt16, String) = (0x77, "\u{F72B}")
        static let pageDown: (UInt16, String) = (0x79, "\u{F72D}")
    }

    private func press(_ fixture: BrowserFixture, _ key: (UInt16, String), _ modifiers: NSEvent.ModifierFlags = []) {
        fixture.press(key.0, key.1, modifiers: modifiers.union(.function))
    }

    @Test func arrowsMoveTheSelectionAndShiftExtendsFromTheAnchor() async throws {
        let fixture = try await fixture()
        fixture.tab.selection.select(fixture.rowID("item-05.txt"))
        press(fixture, Key.down)
        #expect(fixture.selectedNames == ["item-06.txt"])
        press(fixture, Key.up)
        #expect(fixture.selectedNames == ["item-05.txt"])
        press(fixture, Key.down, .shift)
        press(fixture, Key.down, .shift)
        press(fixture, Key.down, .shift)
        #expect(fixture.selectedNames == ["item-05.txt", "item-06.txt", "item-07.txt", "item-08.txt"])
        press(fixture, Key.up, .shift)
        #expect(fixture.selectedNames == ["item-05.txt", "item-06.txt", "item-07.txt"])
        press(fixture, Key.end, .shift)
        #expect(fixture.selectedNames == Array(names[4...]))
    }

    @Test func homeEndAndPageDownSelectAndScroll() async throws {
        let fixture = try await fixture()
        fixture.tab.selection.select(fixture.rowID("item-03.txt"))
        press(fixture, Key.end)
        #expect(fixture.selectedNames == ["item-20.txt"])
        #expect(fixture.controller?.visibleItemIDs.contains(fixture.rowID("item-20.txt")) == true)
        press(fixture, Key.home)
        #expect(fixture.selectedNames == ["item-01.txt"])
        press(fixture, Key.pageDown)
        let selected = try #require(fixture.selectedNames.first)
        #expect(selected > "item-03.txt")
        #expect(fixture.selectedNames.count == 1)
    }

    @Test func optionArrowsMoveOnlyTheFocusAndOptionSpaceToggles() async throws {
        let fixture = try await fixture()
        _ = fixture.record([.selectToggleFocused], result: .unhandled)
        fixture.tab.selection.select(fixture.rowID("item-01.txt"))
        press(fixture, Key.down, .option)
        press(fixture, Key.down, .option)
        #expect(fixture.selectedNames == ["item-01.txt"])
        #expect(fixture.tab.selection.focusedID == fixture.rowID("item-03.txt"))
        fixture.press(0x31, " ", modifiers: .option)
        try await eventuallyOnMain { fixture.selectedNames == ["item-01.txt", "item-03.txt"] }
        fixture.press(0x31, " ", modifiers: .option)
        try await eventuallyOnMain { fixture.selectedNames == ["item-01.txt"] }
    }

    @Test func plainSpaceOpensQuickLookAndNeverTogglesTheSelection() async throws {
        let fixture = try await fixture()
        let recorder = fixture.record([.fileQuickLook])
        fixture.tab.selection.select(fixture.rowID("item-02.txt"))
        fixture.press(0x31, " ")
        try await eventuallyOnMain { recorder.commands == [.fileQuickLook] }
        #expect(fixture.selectedNames == ["item-02.txt"])
    }

    @Test func accessibilitySelectionUpdatesTheModel() async throws {
        let fixture = try await fixture()
        fixture.outline.setAccessibilitySelectedRows([])
        fixture.outline.selectRowIndexes(IndexSet([1, 3]), byExtendingSelection: false)
        #expect(fixture.selectedNames == ["item-02.txt", "item-04.txt"])
    }

    @Test func upFromTheFirstItemOfAGroupFocusesItsHeaderAndSpaceSelectsTheGroup() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.txt", typeDescription: "Text Document")
        fixture.fileSystem.addFile(fixture.home + "/Documents/b.txt", typeDescription: "Text Document")
        fixture.fileSystem.addFile(fixture.home + "/Documents/c.pdf", typeDescription: "PDF document")
        try await fixture.open("Documents")
        fixture.focusList()
        fixture.tab.updateView { $0.groupBy = .type }
        try await eventuallyOnMain { fixture.details?.tree.isGrouped == true }
        await fixture.settle()
        let details = try #require(fixture.details)
        let second = try #require(details.tree.roots.dropFirst().first)
        let firstInSecond = try #require(second.children.first?.itemID)
        fixture.tab.selection.select(firstInSecond)
        press(fixture, Key.up)
        #expect(details.focusedGroupID == second.groupID)
        let groupCell = try #require(fixture.outline.view(atColumn: 0, row: details.tree.row(of: .groupHeader(second.groupID ?? "")) ?? 0, makeIfNecessary: true) as? GroupHeaderView)
        #expect(groupCell.hasKeyboardFocus)
        fixture.press(0x31, " ")
        #expect(Set(fixture.tab.selection.selectedIDs) == Set(second.children.compactMap(\.itemID)))
        fixture.press(0x7B, "\u{F702}", modifiers: .function)
        try await eventuallyOnMain { fixture.tab.contents.collapsedGroups.contains(second.groupID ?? "") }
        fixture.press(0x7C, "\u{F703}", modifiers: .function)
        try await eventuallyOnMain { !fixture.tab.contents.collapsedGroups.contains(second.groupID ?? "") }
        press(fixture, Key.down)
        #expect(details.focusedGroupID == nil)
        #expect(fixture.tab.selection.focusedID == firstInSecond)
    }
}
