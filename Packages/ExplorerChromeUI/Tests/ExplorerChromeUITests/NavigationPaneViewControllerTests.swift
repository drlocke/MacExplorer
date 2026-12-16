import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Node operations of the navigation pane: New Folder in a node (OPS-099), drops on the Trash
/// and on volumes (OPS-033), keypad keys by key code (MENUS-G13), eject buttons (DEV-009) and
/// the Trash icon (DEV-103).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneViewControllerTests {
    private func pane(_ fixture: ChromeFixture, at path: String = "Documents") async throws -> (WindowModel, NavigationPaneViewController) {
        try await fixture.navigationPane(at: path)
    }

    private func node(_ pane: NavigationPaneViewController, kind: NavigationNodeKind, title: String? = nil) throws -> NavigationNode {
        try pane.visibleNode(kind: kind, title: title)
    }

    private func row(_ pane: NavigationPaneViewController, _ node: NavigationNode) throws -> Int {
        try pane.visibleRow(of: node)
    }

    private func key(_ pane: NavigationPaneViewController, _ code: UInt16, characters: String = "", modifiers: NSEvent.ModifierFlags = []) -> Bool {
        pane.press(code, characters: characters, modifiers: modifiers)
    }

    // MARK: New Folder (OPS-099)

    @Test func newFolderInANodeExpandsItAndRenamesTheNewRow() async throws {
        let fixture = try await ChromeFixture.make()
        let created = fixture.url("Downloads/New folder")
        fixture.fakes.runner.setAutoOutcome { _ in .init(createdItems: [created]) }
        let (window, pane) = try await pane(fixture)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        let location = window.activeTab?.location
        fixture.fileSystem.addFolder(created.path(percentEncoded: false))
        pane.newFolder(in: downloads)
        try await eventuallyOnMain("rename starts in the tree") { pane.activeRenameField != nil }
        #expect(pane.tree.isExpanded(downloads.id))
        #expect(pane.renamingNodeID?.hasPrefix(downloads.id) == true)
        #expect(window.activeTab?.location == location)
        #expect(fixture.fakes.jobs.intents.contains { if case .newFolder(let folder, nil) = $0 { folder.lastPathComponent == "Downloads" } else { false } })
    }

    @Test func folderNodeMenusOfferNewFolderForTheNode() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Downloads/Inbox"])
        let (window, pane) = try await pane(fixture)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        await pane.tree.expandAndWait(downloads.id)
        let inbox = try await pane.waitForVisibleNode(kind: .folder, title: "Inbox")
        pane.showContextMenu(for: inbox, invocation: nil)
        let menu = try #require(pane.lastContextMenu)
        let item = try #require(menu.item(forCommand: .fileNewFolder))
        #expect(item.isEnabled)
        let location = window.activeTab?.location
        #expect(pane.perform(.fileNewFolder, on: inbox, surface: .contextMenu))
        try await eventuallyOnMain("creates in the node") {
            fixture.fakes.jobs.intents.contains { if case .newFolder(let folder, _) = $0 { folder.lastPathComponent == "Inbox" } else { false } }
        }
        #expect(window.activeTab?.location == location)
    }

    // MARK: Keypad (MENUS-G13, PANE-023)

    @Test func keypadKeysExpandRecursivelyButMainRowKeysTypeAhead() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents/A", "Documents/A/B", "Documents/A/B/C"])
        let (_, pane) = try await pane(fixture)
        let documents = try node(pane, kind: .pin, title: "Documents")
        pane.outlineView.selectRowIndexes(IndexSet(integer: try row(pane, documents)), byExtendingSelection: false)
        // Main-row "*" is type-ahead (not handled here), keypad "*" (0x43) expands all below.
        #expect(!key(pane, 0x1C, characters: "*"))
        #expect(key(pane, 0x43, characters: "*"))
        await pane.waitForExpansion()
        try await eventuallyOnMain("recursive expansion") {
            pane.tree.isExpanded(documents.id) && pane.tree.children(of: documents.id).contains { pane.tree.isExpanded($0.id) }
        }
        // Keypad "−" collapses, ⌥← collapses everything below.
        #expect(key(pane, 0x4E, characters: "-"))
        #expect(!pane.tree.isExpanded(documents.id))
        #expect(KeyChord.namedKey(forVirtualKeyCode: 0x45) == .keypad(.plus))
        #expect(KeyChord.namedKey(forVirtualKeyCode: 0x7B) == .leftArrow)
    }

    @Test func keypadPlusAndMinusExpandAndCollapseAndArrowsAreNeverKeypadKeys() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents/A"])
        let (_, pane) = try await pane(fixture)
        let documents = try node(pane, kind: .pin, title: "Documents")
        pane.select(nodeID: documents.id)
        #expect(key(pane, 0x45, characters: "+"))
        try await eventuallyOnMain("keypad + expands") { pane.tree.isExpanded(documents.id) }
        #expect(key(pane, 0x4E, characters: "-"))
        #expect(!pane.tree.isExpanded(documents.id))
        // Main-row "+" and "-" are type-ahead (an item named "-draft.txt").
        #expect(!key(pane, 0x18, characters: "+"))
        #expect(!key(pane, 0x1B, characters: "-"))
        // Arrow keys carry the numeric-pad flag but are recognised by key code.
        let arrow = Events.key(ChromeKeyCode.rightArrow, characters: String(UnicodeScalar(NSRightArrowFunctionKey).map(Character.init) ?? " "),
                               modifiers: [.numericPad, .function])
        #expect(KeyChord(keyEvent: arrow)?.key == .rightArrow)
        #expect(KeyChord.namedKey(forVirtualKeyCode: 0x43) == .keypad(.multiply))
        #expect(KeyChord.namedKey(forVirtualKeyCode: 0x4E) == .keypad(.minus))
    }

    // MARK: Drops on the Trash and volumes (OPS-033)

    @Test func droppingOnTheTrashMovesThereAndOptionDeletesPermanently() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt"])
        let (_, pane) = try await pane(fixture)
        let trash = try node(pane, kind: .trash)
        let info = FakeDraggingInfo.files([fixture.url("Documents/a.txt")], pasteboard: fixture.testPasteboard.pasteboard)
        guard case .onto(_, let decision) = pane.dropPlan(for: info, item: pane.rowObject(trash.id), childIndex: NSOutlineViewDropOnItemIndex) else {
            Issue.record("the Trash takes drops")
            return
        }
        #expect(decision.operation == .moveToTrash)
        fixture.events.modifierFlags = [.option]
        guard case .onto(_, let permanent) = pane.dropPlan(for: info, item: pane.rowObject(trash.id), childIndex: NSOutlineViewDropOnItemIndex) else {
            Issue.record("⌥ keeps the Trash a target")
            return
        }
        #expect(permanent.operation == .deletePermanently)
        fixture.events.modifierFlags = []
        #expect(pane.outlineView(pane.outlineView, acceptDrop: info, item: pane.rowObject(trash.id), childIndex: NSOutlineViewDropOnItemIndex))
        await pane.dropTask?.value
        #expect(fixture.fakes.jobs.deleteRequests.contains { $0.items.map(\.lastPathComponent) == ["a.txt"] && !$0.permanently })
    }

    @Test func droppingOnAnotherVolumeCopies() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["a.txt"])
        try await fixture.mountVolume(name: "USB", mountPoint: "/Volumes/USB", uuid: "USB")
        let (_, pane) = try await pane(fixture)
        try await fixture.advance(until: "the drive root") { pane.tree.rootNodes.contains { $0.kind == .volume } }
        let drive = try await pane.waitForVisibleNode(kind: .volume)
        let info = FakeDraggingInfo.files([fixture.url("Documents/a.txt")], pasteboard: fixture.testPasteboard.pasteboard)
        let operation = pane.outlineView(pane.outlineView, validateDrop: info, proposedItem: pane.rowObject(drive.id), proposedChildIndex: NSOutlineViewDropOnItemIndex)
        #expect(operation == .copy)
        pane.dragEnded()
    }

    // MARK: Eject (DEV-009)

    @Test func ejectDispatchesTheDriveCommandWithASpinner() async throws {
        let fixture = try await ChromeFixture.make()
        let usb = FakeVolumeEvents.volume(name: "USB", mountPoint: "/Volumes/USB", uuid: "USB", kind: .usbDrive)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [usb])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        let (_, pane) = try await pane(fixture)
        try await fixture.advance(until: "the drive root") { pane.tree.rootNodes.contains { $0.kind == .volume } }
        try await eventuallyOnMain { pane.visibleNodeIDs.contains { pane.tree.node($0)?.kind == .volume } }
        let drive = try node(pane, kind: .volume)
        pane.eject(drive)
        #expect(pane.isEjecting(drive.id))
        try await eventuallyOnMain { fixture.log.commands.contains(.driveEject) }
        #expect(fixture.log.last(.driveEject)?.surface == .pane)
        try await eventuallyOnMain { !pane.isEjecting(drive.id) }
    }

    @Test func ejectButtonsShowOnHoverAndSelectionAndNeverOnTheStartupVolume() async throws {
        let fixture = try await ChromeFixture.make()
        try await fixture.mountVolume(name: "USB", mountPoint: "/Volumes/USB", uuid: "USB")
        try await fixture.mountVolume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", isStartup: true)
        let (_, pane) = try await pane(fixture)
        try await fixture.advance(until: "the drive root") { pane.tree.rootNodes.contains { $0.kind == .volume } }
        let drive = try await pane.waitForVisibleNode(kind: .volume, title: "USB")
        let index = try row(pane, drive)
        let cell = try pane.cell(of: drive)
        pane.hoveredRowChanged(from: -1, to: -1)
        #expect(cell.ejectButton.alphaValue < 0.01)
        #expect(!cell.ejectButton.isHidden)
        pane.outlineView.setHover(row: index, inside: true)
        #expect(cell.ejectButton.alphaValue == 1)
        pane.outlineView.setHover(row: -1, inside: false)
        pane.select(nodeID: drive.id)
        pane.hoveredRowChanged(from: -1, to: -1)
        #expect(cell.ejectButton.alphaValue == 1)
        let english = LocalizationOverride.withLanguage("en") { () -> String? in
            pane.hoveredRowChanged(from: -1, to: index)
            return cell.ejectButton.accessibilityLabel()
        }
        #expect(english == "Eject “USB”")
        // The startup volume under This Mac has no eject button.
        let thisMac = try node(pane, kind: .thisMac)
        await pane.tree.expandAndWait(thisMac.id)
        try await eventuallyOnMain("This Mac lists the volumes") {
            pane.tree.children(of: thisMac.id).contains { $0.kind == .volume && $0.title == "Macintosh HD" }
                && pane.visibleNodeIDs.contains { pane.tree.node($0)?.title == "Macintosh HD" }
        }
        let startup = try node(pane, kind: .volume, title: "Macintosh HD")
        #expect(!startup.isEjectable)
        #expect(try pane.cell(of: startup).ejectButton.isHidden)
    }

    // MARK: Trash icon (DEV-103)

    @Test func theTrashRowFollowsTheModelsEmptyAndFullSymbol() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let trash = try node(pane, kind: .trash)
        #expect(trash.symbolName == (fixture.app.trash.isEmpty ? "trash" : "trash.fill"))
        let index = try row(pane, trash)
        let cell = try pane.cell(of: trash)
        let empty = cell.iconView.image?.tiffRepresentation
        var full = trash
        full.symbolName = trash.symbolName == "trash" ? "trash.fill" : "trash"
        cell.configure(full, context: pane.cellContext(for: full, row: index), icons: fixture.icons)
        #expect(cell.iconView.image?.tiffRepresentation != empty)
        #expect(cell.node?.symbolName == full.symbolName)
    }
}
