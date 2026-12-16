import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-192, CMD-366, A11Y-G113, MAC-G092: context menus, secondary clicks and Services.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ContextMenuControllerTests {
    private func fixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.files(["item-1.txt", "item-2.txt", "item-3.txt", "item-4.txt", "item-5.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        return fixture
    }

    @Test func aSecondaryClickOnAnUnselectedItemSelectsOnlyIt() async throws {
        let fixture = try await fixture()
        fixture.tab.selection.setSelection([fixture.rowID("item-1.txt"), fixture.rowID("item-2.txt"), fixture.rowID("item-3.txt")])
        try fixture.rightClick(onNameOf: "item-5.txt")
        #expect(fixture.selectedNames == ["item-5.txt"])
        #expect(fixture.context.menus.lastTarget?.kind == .file)
        #expect(fixture.popper.menus.count == 1)
    }

    @Test func aSecondaryClickInsideTheSelectionKeepsItAndUsesTheCountTitles() async throws {
        let fixture = try await fixture()
        fixture.tab.selection.setSelection([fixture.rowID("item-1.txt"), fixture.rowID("item-2.txt"), fixture.rowID("item-3.txt")])
        try fixture.rightClick(onNameOf: "item-2.txt")
        #expect(fixture.selectedNames == ["item-1.txt", "item-2.txt", "item-3.txt"])
        #expect(fixture.context.menus.lastTarget?.kind == .multipleItems)
        #expect(fixture.context.menus.lastTarget?.itemCount == 3)
        #expect(fixture.context.menus.lastCommands?.context.items.count == 3)
    }

    @Test func aSecondaryClickOnEmptySpaceClearsTheSelectionAndShowsTheBackgroundMenu() async throws {
        let fixture = try await fixture()
        fixture.tab.selection.select(fixture.rowID("item-1.txt"))
        let below = NSPoint(x: 30, y: fixture.outline.rect(ofRow: fixture.outline.numberOfRows - 1).maxY + 60)
        fixture.outline.rightMouseDown(with: fixture.mouse(.rightMouseDown, at: below))
        #expect(fixture.selectedNames.isEmpty)
        #expect(fixture.context.menus.lastTarget?.kind == .folderBackground)
    }

    /// CMD-273 (VIEW-183 rule): in Details the empty part of a row beyond the name is empty
    /// space; a secondary click there clears the selection and opens the background menu, whose
    /// Properties… is the current folder's.
    @Test func aSecondaryClickOnTheEmptyPartOfARowOpensTheBackgroundMenu() async throws {
        let fixture = try await fixture()
        let recorder = fixture.record([.fileProperties])
        fixture.tab.selection.setSelection([fixture.rowID("item-1.txt"), fixture.rowID("item-2.txt"), fixture.rowID("item-3.txt")])
        let details = try #require(fixture.details)
        let point = try #require(fixture.emptyRowPoint(of: "item-2.txt"))
        #expect(details.hit(at: point) == .item(fixture.rowID("item-2.txt"), .background))
        fixture.outline.rightMouseDown(with: fixture.mouse(.rightMouseDown, at: point))
        #expect(fixture.selectedNames.isEmpty)
        #expect(fixture.context.menus.lastTarget?.kind == .folderBackground)
        #expect(fixture.popper.menus.count == 1)
        let source = try #require(fixture.context.menus.lastCommands)
        #expect(source.context.clickedItem == nil)
        #expect(source.context.items.isEmpty)
        #expect(source.context.location == fixture.tab.location)
        // The menu lists Properties…, and it acts on the current folder (no items).
        let menu = try #require(fixture.popper.lastMenu)
        #expect(menu.items.contains { $0.identifier?.rawValue == CommandID.fileProperties.rawValue })
        #expect(source.state(for: .fileProperties).isEnabled)
        #expect(source.perform(.fileProperties, payload: nil))
        try await eventuallyOnMain { recorder.commands == [.fileProperties] }
        let performed = try #require(recorder.performed.first?.1)
        #expect(performed.items.isEmpty && performed.clickedItem == nil)
        #expect(performed.targetKind == .folderBackground)
        #expect(performed.location == fixture.tab.location)
        // The name of the same row is still the item (VIEW-192).
        try fixture.rightClick(onNameOf: "item-2.txt")
        #expect(fixture.selectedNames == ["item-2.txt"])
        #expect(fixture.context.menus.lastTarget?.kind == .file)
    }

    @Test func controlClickIsTheSecondaryClick() async throws {
        let fixture = try await fixture()
        let point = try #require(fixture.namePoint(of: "item-4.txt"))
        fixture.outline.mouseDown(with: fixture.mouse(.leftMouseDown, at: point, modifiers: .control))
        #expect(fixture.selectedNames == ["item-4.txt"])
        #expect(fixture.popper.menus.count == 1)
    }

    @Test func keyboardInvocationsOpenTheFocusedItemsMenuAtItsRectangle() async throws {
        let fixture = try await fixture()
        fixture.tab.selection.select(fixture.rowID("item-3.txt"))
        fixture.press(0x6E, "\u{F735}")
        #expect(fixture.popper.keyboardLocations.count == 1)
        let details = try #require(fixture.details)
        let frame = try #require(details.frame(of: .item(fixture.rowID("item-3.txt"))))
        let location = try #require(fixture.popper.keyboardLocations.first)
        #expect(location.x == frame.minX)
        fixture.press(0x6D, "\u{F70D}", modifiers: [.shift, .function])
        #expect(fixture.popper.keyboardLocations.count == 2)
        #expect(fixture.outline.accessibilityPerformShowMenu())
        #expect(fixture.popper.keyboardLocations.count == 3)
        fixture.controller?.showContextMenuForFocusedItem()
        #expect(fixture.popper.keyboardLocations.count == 4)
    }

    @Test func targetKindsFollowTheItems() {
        let app = FileItem(url: URL(filePath: "/Applications/TextEdit.app"), kind: .package)
        let image = FileItem(url: URL(filePath: "/tmp/a.png"), kind: .file)
        let zip = FileItem(url: URL(filePath: "/tmp/a.zip"), kind: .file)
        let dmg = FileItem(url: URL(filePath: "/tmp/a.dmg"), kind: .file)
        let alias = FileItem(url: URL(filePath: "/tmp/a alias"), kind: .alias)
        let folder = FileItem(url: URL(filePath: "/tmp/f", directoryHint: .isDirectory), kind: .folder)
        let folderLocation = Location.folder(URL(filePath: "/tmp", directoryHint: .isDirectory))
        #expect(ItemFacts.targetKind(for: [app], in: folderLocation) == .application)
        #expect(ItemFacts.targetKind(for: [image], in: folderLocation) == .image)
        #expect(ItemFacts.targetKind(for: [zip], in: folderLocation) == .archive)
        #expect(ItemFacts.targetKind(for: [dmg], in: folderLocation) == .diskImage)
        #expect(ItemFacts.targetKind(for: [alias], in: folderLocation) == .alias)
        #expect(ItemFacts.targetKind(for: [folder], in: folderLocation) == .folder)
        #expect(ItemFacts.targetKind(for: [image, zip], in: folderLocation) == .multipleItems)
        #expect(ItemFacts.targetKind(for: [image], in: .trash) == .trashItem)
        #expect(ItemFacts.targetKind(for: [], in: .trash) == .trashBackground)
        #expect(ItemFacts.backgroundKind(for: .search(SearchRequest(query: "a", scope: folderLocation))) == .searchResultsBackground)
    }

    @Test func menuItemsPerformTheirCommandsThroughTheDispatcher() async throws {
        let fixture = try await fixture()
        let recorder = fixture.record([.fileOpen, .editCopy, .fileProperties])
        // On the name a right-button drag could start: the release opens the menu.
        let point = try #require(fixture.namePoint(of: "item-2.txt"))
        NSApplication.shared.postEvent(fixture.mouse(.rightMouseUp, at: point), atStart: false)
        fixture.outline.rightMouseDown(with: fixture.mouse(.rightMouseDown, at: point))
        let source = try #require(fixture.context.menus.lastCommands)
        #expect(source.state(for: .editCopy).isEnabled)
        #expect(source.perform(.editCopy, payload: nil))
        try await eventuallyOnMain { recorder.commands == [.editCopy] }
        #expect(recorder.performed.first?.1.surface == .contextMenu)
        #expect(recorder.performed.first?.1.clickedItem?.name == "item-2.txt")
    }

    @Test func theViewsAreServicesRequestorsForTheSelectionOrTheFolder() async throws {
        let fixture = try await fixture()
        #expect(fixture.outline.validRequestor(forSendType: .fileURL, returnType: nil) as? NSView === fixture.outline)
        #expect(fixture.outline.validRequestor(forSendType: .fileURL, returnType: .string) as? NSView !== fixture.outline)
        let pasteboard = TestPasteboard()
        #expect(fixture.outline.writeSelection(to: pasteboard.pasteboard, types: [.fileURL]))
        #expect(pasteboard.pasteboard.readObjects(forClasses: [NSURL.self], options: nil)?.count == 1)
        fixture.tab.selection.setSelection([fixture.rowID("item-1.txt"), fixture.rowID("item-2.txt")])
        #expect(fixture.outline.writeSelection(to: pasteboard.pasteboard, types: [.fileURL, ServicesRequestor.filenamesType, .string]))
        let urls = pasteboard.pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]
        #expect(urls?.map(\.lastPathComponent) == ["item-1.txt", "item-2.txt"])
        #expect((pasteboard.pasteboard.propertyList(forType: ServicesRequestor.filenamesType) as? [String])?.count == 2)
    }

    @Test func groupHeaderMenusCollapseAndSelectTheClickedGroup() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.txt", typeDescription: "Text Document")
        fixture.fileSystem.addFile(fixture.home + "/Documents/c.pdf", typeDescription: "PDF document")
        try await fixture.open("Documents")
        fixture.tab.updateView { $0.groupBy = .type }
        try await eventuallyOnMain { fixture.details?.tree.isGrouped == true }
        await fixture.settle()
        let details = try #require(fixture.details)
        let header = try #require(details.tree.roots.first)
        let groupID = try #require(header.groupID)
        let rect = fixture.outline.rect(ofRow: 0)
        fixture.outline.rightMouseDown(with: fixture.mouse(.rightMouseDown, at: NSPoint(x: rect.maxX - 20, y: rect.midY)))
        #expect(fixture.context.menus.lastTarget?.kind == .groupHeader)
        let source = try #require(fixture.context.menus.lastCommands)
        #expect(source.perform(.groupSelectAll, payload: nil))
        #expect(Set(fixture.tab.selection.selectedIDs) == Set(header.children.compactMap(\.itemID)))
        #expect(source.perform(.groupCollapse, payload: nil))
        #expect(fixture.tab.contents.collapsedGroups.contains(groupID))
        #expect(source.perform(.groupExpandAll, payload: nil))
        #expect(fixture.tab.contents.collapsedGroups.isEmpty)
    }
}
