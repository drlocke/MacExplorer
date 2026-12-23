import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The navigation pane (PANE-001, PANE-019, PANE-022 … PANE-028, PANE-039) over the window's real
/// tree model. NavigationPaneViewControllerTests, NavigationPaneTagsTests,
/// NavigationPaneAccessibilityTests and NavigationPaneRowSizeTests cover the other IDs.
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneTests {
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

    // MARK: Structure (PANE-001, PANE-002)

    @Test func rowsFollowTheTreeWithSeparatorsThatCannotBeSelected() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let separator = try #require(pane.tree.rootNodes.first { $0.kind == .separator })
        let index = try row(pane, separator)
        #expect(pane.outlineView.rect(ofRow: index).height == NavigationPaneViewController.separatorHeight)
        let item: Any = try #require(pane.outlineView.item(atRow: index))
        #expect(!pane.outlineView(pane.outlineView, shouldSelectItem: item))
        #expect(pane.outlineView.style == .sourceList)
        #expect(pane.outlineView.accessibilityRole() == .outline)
        #expect(pane.view.accessibilityLabel() != nil)
        // Pins show their dimmed pin glyph.
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        let downloadsRow = try row(pane, downloads)
        let cell = try #require(pane.outlineView.view(atColumn: 0, row: downloadsRow, makeIfNecessary: true) as? NavigationCellView)
        #expect(!cell.pinGlyph.isHidden)
        #expect(cell.titleField.stringValue == "Downloads")
    }

    // MARK: Clicks and keys (PANE-022, PANE-024)

    @Test func aClickNavigatesTheTabAtOnce() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, pane) = try await pane(fixture)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        pane.notePointerSelection()
        pane.outlineView.selectRowIndexes(IndexSet(integer: try row(pane, downloads)), byExtendingSelection: false)
        try await eventuallyOnMain("navigates") { window.activeTab?.location.folderURL?.lastPathComponent == "Downloads" }
    }

    @Test func fastArrowingNavigatesOnceAfter150ms() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, pane) = try await pane(fixture)
        let pins = pane.pinNodes
        try #require(pins.count >= 5)
        for pin in pins.prefix(5) {
            pane.outlineView.selectRowIndexes(IndexSet(integer: try row(pane, pin)), byExtendingSelection: false)
        }
        fixture.scheduler.advance(by: 0.1)
        #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Documents")
        fixture.scheduler.advance(by: NavigationPaneViewController.keyboardNavigationDelay)
        let last = pins[4].folderURL?.lastPathComponent
        try await eventuallyOnMain("navigates to the last node") { window.activeTab?.location.folderURL?.lastPathComponent == last }
    }

    @Test func commandClickMiddleClickAndOptionCommandClickOpenTabsAndWindows() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, pane) = try await pane(fixture)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        let index = try row(pane, downloads)
        pane.openRow(index, gesture: .commandClick, modifiers: [])
        try await eventuallyOnMain("new tab") { window.tabs.count == 2 }
        #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Downloads")
        let home = try node(pane, kind: .home)
        pane.openRow(try row(pane, home), gesture: .middleClick, modifiers: [])
        try await eventuallyOnMain("Home in a new tab") { window.tabs.count == 3 }
        #expect(window.tabs.contains { $0.location == .home })
        let windows = fixture.app.windows.count
        pane.openRow(index, gesture: .openInNewWindow, modifiers: [])
        try await eventuallyOnMain("new window") { fixture.app.windows.count == windows + 1 }
    }

    @Test func backgroundTabsFollowTheSettingAndShiftInverts() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.generalTabsOpenInBackground.name: .bool(true)])
        let (window, pane) = try await pane(fixture)
        let active = try #require(window.activeTabID)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        pane.openRow(try row(pane, downloads), gesture: .commandClick, modifiers: [])
        try await eventuallyOnMain { window.tabs.count == 2 }
        #expect(window.activeTabID == active)
        pane.openRow(try row(pane, downloads), gesture: .commandClick, modifiers: [.shift])
        try await eventuallyOnMain { window.tabs.count == 3 }
        #expect(window.activeTabID != active)
    }

    @Test func rightAndLeftExpandCollapseAndMoveBetweenLevels() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let thisMac = try node(pane, kind: .thisMac)
        let index = try row(pane, thisMac)
        pane.outlineView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        #expect(key(pane, ChromeKeyCode.rightArrow))
        try await eventuallyOnMain("This Mac expands") { pane.tree.isExpanded(thisMac.id) && !pane.tree.children(of: thisMac.id).isEmpty }
        try await eventuallyOnMain("children shown") { pane.outlineView.isItemExpanded(pane.rowObject(thisMac.id)) }
        #expect(key(pane, ChromeKeyCode.rightArrow))
        #expect(pane.selectedNode?.id == pane.tree.children(of: thisMac.id).first?.id)
        #expect(key(pane, ChromeKeyCode.leftArrow))
        #expect(pane.selectedNode?.id == thisMac.id)
        #expect(key(pane, ChromeKeyCode.leftArrow))
        #expect(!pane.tree.isExpanded(thisMac.id))
    }

    @Test func expansionStopsAtTheLimitAndAsksToContinue() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents/A", "Documents/B", "Documents/C", "Documents/A/D"])
        let (_, pane) = try await pane(fixture)
        let documents = try node(pane, kind: .pin, title: "Documents")
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        pane.expandAll(documents, rowLimit: 2)
        #expect(pane.activities.isRunning(.treeExpansion))
        await pane.waitForExpansion()
        try await eventuallyOnMain("asks") { fixture.dialogs.calls.contains { $0.name == "showAlert" } }
        #expect(LocalizationOverride.withLanguage("de") { loc("navigationPane.expand.continue") } == "Weiter erweitern?")
        #expect(!pane.activities.isRunning(.treeExpansion))
        #expect(!pane.cancelRunningExpansion())
    }

    @Test func returnOpensAndF2RenamesInPlace() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Downloads/Inbox"])
        let (window, pane) = try await pane(fixture)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        pane.select(nodeID: downloads.id)
        #expect(key(pane, ChromeKeyCode.returnKey, characters: "\r"))
        try await eventuallyOnMain("↩ opens") { window.activeTab?.location.folderURL?.lastPathComponent == "Downloads" }
        #expect(key(pane, 0x78))
        let field = try #require(pane.activeRenameField)
        #expect(pane.renamingNodeID == downloads.id)
        #expect(field.stringValue == "Downloads")
        pane.fileNameTextField(field, didEndEditing: "Incoming", with: .commit)
        #expect(pane.activeRenameField == nil)
        try await eventuallyOnMain("rename submitted") {
            fixture.fakes.jobs.intents.contains { intent in
                if case .rename(let url, let name) = intent { return url.lastPathComponent == "Downloads" && name == "Incoming" }
                return false
            }
        }
    }

    @Test func deleteKeysActOnTheNode() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        pane.select(nodeID: downloads.id)
        #expect(key(pane, ChromeKeyCode.forwardDelete))
        try await eventuallyOnMain { fixture.log.last(.fileMoveToTrash) != nil }
        #expect(fixture.log.last(.fileMoveToTrash)?.clickedLocation == downloads.location)
        #expect(fixture.log.last(.fileMoveToTrash)?.surface == .keyboard)
        // ⌘⌫ reaches the tree before the menu bar.
        pane.view.window?.makeFirstResponder(pane.outlineView)
        let commandDelete = Events.key(ChromeKeyCode.delete, modifiers: [.command], window: pane.view.window)
        #expect(pane.handleKeyEquivalent(commandDelete))
        // ⌫ alone goes back (a window command).
        fixture.log.states[.goBack] = .enabled
        #expect(key(pane, ChromeKeyCode.delete))
        try await eventuallyOnMain { fixture.log.commands.contains(.goBack) }
    }

    // MARK: Context menus (§5.19, PANE-029 … PANE-036)

    @Test func contextMenusFollowTheNodeKind() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let pins = pane.pinNodes
        let first = try #require(pins.first)
        pane.showContextMenu(for: first, invocation: nil)
        let menu = try #require(pane.lastContextMenu)
        #expect(pane.lastContextMenuSource?.context.targetKind == .navigationPin)
        #expect(menu.item(forCommand: .navMovePinUp)?.isEnabled == false)
        #expect(menu.item(forCommand: .navMovePinDown)?.isEnabled == true)
        #expect(menu.item(forCommand: .fileOpenInNewTab)?.isEnabled == true)
        let home = try node(pane, kind: .home)
        pane.showContextMenu(for: home, invocation: nil)
        #expect(pane.lastContextMenuSource?.context.targetKind == .navigationHome)
        pane.showContextMenu(forRow: -1, invocation: .keyboard(anchorRect: .zero, modifierFlags: []))
        #expect(pane.lastContextMenuSource?.context.targetKind == .navigationBackground)
        let trash = try node(pane, kind: .trash)
        pane.showContextMenu(for: trash, invocation: nil)
        #expect(pane.lastContextMenuSource?.context.targetKind == .navigationTrash)
    }

    @Test func movePinUpAndDownReorderThePins() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let before = pane.pinNodes.map(\.title)
        let first = try #require(pane.pinNodes.first)
        #expect(pane.perform(.navMovePinDown, on: first, surface: .contextMenu))
        try await fixture.advance(until: "pins reorder") { pane.pinNodes.map(\.title) != before }
        let after = pane.pinNodes.map(\.title)
        #expect(after[0] == before[1] && after[1] == before[0])
        #expect(fixture.log.last(.navMovePinDown)?.payload == .string(first.id), "the command names the row")
    }

    @Test func treeCommandsFromTheMenuNameTheirRow() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let thisMac = try node(pane, kind: .thisMac)
        pane.showContextMenu(for: thisMac, invocation: nil)
        let menu = try #require(pane.lastContextMenu)
        let source = try #require(pane.lastContextMenuSource)
        #expect(menu.item(forCommand: .navExpand)?.isEnabled == true)
        #expect(source.perform(.navExpand, commandPayload: nil))
        try await eventuallyOnMain("expanded") { pane.tree.isExpanded(thisMac.id) }
        #expect(fixture.log.last(.navExpand)?.payload == .string(thisMac.id))
        #expect(fixture.log.last(.navExpand)?.surface == .contextMenu)
    }

    @Test func treeCommandsAreDisabledWithoutAHandler() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        fixture.log.states[.navMovePinDown] = .disabled
        let first = try #require(pane.pinNodes.first)
        #expect(!pane.perform(.navMovePinDown, on: first, surface: .contextMenu), "the pane follows the handler's state")
    }

    @Test func accessibilityPinMovesGoThroughTheCommands() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let first = try #require(pane.pinNodes.first)
        let index = try row(pane, first)
        let cell = try pane.cell(of: first)
        let name = LocalizationOverride.withLanguage("en") { AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .navMovePinDown)) }
        let action = LocalizationOverride.withLanguage("en") { () -> NSAccessibilityCustomAction? in
            pane.hoveredRowChanged(from: -1, to: index)
            return cell.accessibilityCustomActions()?.first { $0.name == name }
        }
        _ = try #require(action).handler?()
        try await eventuallyOnMain("dispatched") { fixture.log.last(.navMovePinDown) != nil }
        #expect(fixture.log.last(.navMovePinDown)?.payload == .string(first.id))
        #expect(fixture.log.last(.navMovePinDown)?.surface == .pane)
    }

    @Test func openFromTheMenuNavigatesTheCurrentTab() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.generalBrowseFolders.name: .string("newWindow")])
        let (window, pane) = try await pane(fixture)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        #expect(pane.perform(.fileOpen, on: downloads, surface: .contextMenu))
        try await eventuallyOnMain { window.activeTab?.location.folderURL?.lastPathComponent == "Downloads" }
        #expect(fixture.app.windows.count == 1)
    }

    // MARK: Drops (PANE-026, PANE-028, OPS-033)

    @Test func dropsOnFoldersMoveAndOnVirtualRootsAreRefused() async throws {
        let fixture = try await ChromeFixture.make()
        let file = fixture.url("Documents/a.txt")
        fixture.files(["a.txt"])
        let (_, pane) = try await pane(fixture)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        let info = FakeDraggingInfo.files([file], pasteboard: fixture.testPasteboard.pasteboard)
        let operation = pane.outlineView(pane.outlineView, validateDrop: info, proposedItem: pane.rowObject(downloads.id), proposedChildIndex: NSOutlineViewDropOnItemIndex)
        #expect(operation == .move)
        fixture.events.modifierFlags = [.option]
        let copy = pane.outlineView(pane.outlineView, validateDrop: info, proposedItem: pane.rowObject(downloads.id), proposedChildIndex: NSOutlineViewDropOnItemIndex)
        #expect(copy == .copy)
        fixture.events.modifierFlags = []
        let home = try node(pane, kind: .home)
        #expect(pane.dropPlan(for: info, item: pane.rowObject(home.id), childIndex: NSOutlineViewDropOnItemIndex) == .refused)
        let trash = try node(pane, kind: .trash)
        if case .onto(_, let decision) = pane.dropPlan(for: info, item: pane.rowObject(trash.id), childIndex: NSOutlineViewDropOnItemIndex) {
            #expect(decision.operation == .moveToTrash)
        } else {
            Issue.record("the Trash takes drops")
        }
        pane.dragEnded()
        #expect(!pane.isDragging)
    }

    @Test func droppingMovesThroughTheOperationsEngine() async throws {
        let fixture = try await ChromeFixture.make()
        let file = fixture.url("Documents/a.txt")
        fixture.files(["a.txt"])
        let (_, pane) = try await pane(fixture)
        let downloads = try node(pane, kind: .pin, title: "Downloads")
        let info = FakeDraggingInfo.files([file], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(pane.outlineView(pane.outlineView, acceptDrop: info, item: pane.rowObject(downloads.id), childIndex: NSOutlineViewDropOnItemIndex))
        await pane.dropTask?.value
        #expect(fixture.fakes.jobs.intents.contains { intent in
            if case .move(let sources, let destination) = intent { return sources.map(\.lastPathComponent) == ["a.txt"] && destination.lastPathComponent == "Downloads" }
            return false
        })
    }

    @Test func foldersDroppedBetweenPinsArePinnedAndFilesAreRefused() async throws {
        let fixture = try await ChromeFixture.make()
        let folder = try fixture.temp.createFolder("root/Users/alex/Projects")
        fixture.fileSystem.addFolder(folder.path(percentEncoded: false))
        fixture.files(["a.txt"])
        let (_, pane) = try await pane(fixture)
        let pins = pane.pinNodes
        let firstPin = try #require(pins.first)
        // A drop between root rows names the position among the root rows.
        let firstPinRow = try #require(pane.tree.rootNodes.firstIndex { $0.id == firstPin.id })
        let folderInfo = FakeDraggingInfo.files([URL(filePath: folder.path(percentEncoded: false), directoryHint: .isDirectory)], pasteboard: fixture.testPasteboard.pasteboard)
        let plan = pane.dropPlan(for: folderInfo, item: nil, childIndex: firstPinRow + 1)
        guard case .pin(let index, _) = plan else {
            Issue.record("a folder between pins pins it (\(plan))")
            return
        }
        #expect(index == 1)
        let fileInfo = FakeDraggingInfo.files([fixture.url("Documents/a.txt")], pasteboard: NSPasteboard(name: NSPasteboard.Name("chrome.test.\(UUID().uuidString)")))
        #expect(pane.dropPlan(for: fileInfo, item: nil, childIndex: firstPinRow + 1) == .refused)
        #expect(pane.outlineView(pane.outlineView, acceptDrop: folderInfo, item: nil, childIndex: firstPinRow + 1))
        await pane.dropTask?.value
        try await fixture.advance(until: "pinned") { pane.pinNodes.contains { $0.title == "Projects" } }
        #expect(pane.pinNodes.map(\.title).firstIndex(of: "Projects") == 1)
    }

    @Test func draggedPinsReorder() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let pins = pane.pinNodes
        let first = try #require(pins.first)
        let board = NSPasteboard(name: NSPasteboard.Name("chrome.test.\(UUID().uuidString)"))
        board.clearContents()
        let firstRow = try #require(pane.rowObject(first.id))
        let writer = try #require(pane.outlineView(pane.outlineView, pasteboardWriterForItem: firstRow))
        board.writeObjects([writer])
        let info = FakeDraggingInfo(pasteboard: board)
        let lastPin = try #require(pins.last)
        let lastRow = try #require(pane.tree.rootNodes.firstIndex { $0.id == lastPin.id })
        let pinID = try #require(first.pinID)
        #expect(pane.dropPlan(for: info, item: nil, childIndex: lastRow + 1) == .movePin(pinID, index: pins.count - 1))
        #expect(pane.outlineView(pane.outlineView, acceptDrop: info, item: nil, childIndex: lastRow + 1))
        try await fixture.advance(until: "reordered") { pane.pinNodes.last?.id == first.id }
    }

    @Test func virtualNodesAreNotDragSources() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let home = try #require(pane.rowObject(try node(pane, kind: .home).id))
        #expect(pane.outlineView(pane.outlineView, pasteboardWriterForItem: home) == nil)
        let downloads = try #require(pane.rowObject(try node(pane, kind: .pin, title: "Downloads").id))
        #expect(pane.outlineView(pane.outlineView, pasteboardWriterForItem: downloads) != nil)
    }

    // MARK: Spring-loading (PANE-027, D-34)

    @Test func springLoadingExpandsAndTheDropCollapsesAgain() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let thisMac = try node(pane, kind: .thisMac)
        let index = try row(pane, thisMac)
        let info = FakeDraggingInfo.files([fixture.url("Documents")], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(pane.springOptions(forRow: index, info: info).contains(.enabled))
        pane.springActivate(row: index)
        #expect(pane.tree.isExpanded(thisMac.id))
        pane.dragEnded()
        try await eventuallyOnMain("collapses after the drag") { !pane.tree.isExpanded(thisMac.id) }
        try await fixture.set(AppSettings.SpringLoading.off, for: AppSettings.Keys.accessibilitySpringLoading)
        pane.springActivate(row: try row(pane, thisMac))
        #expect(!pane.tree.isExpanded(thisMac.id))
    }

    // MARK: Disclosure triangles (PANE-019)

    @Test func hoverTrianglesFadeWithTheSetting() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationPaneDisclosureTriangles.name: .string("onHover")])
        let (_, pane) = try await pane(fixture)
        pane.hoverOrFocusChanged()
        #expect(!pane.showsDisclosureTriangles)
        pane.outlineView.setHover(row: 0, inside: true)
        #expect(pane.showsDisclosureTriangles)
        pane.outlineView.setHover(row: -1, inside: false)
        #expect(!pane.showsDisclosureTriangles)
        try await fixture.set(AppSettings.DisclosureTriangleVisibility.always, for: AppSettings.Keys.navigationPaneDisclosureTriangles)
        #expect(pane.showsDisclosureTriangles)
    }

}

