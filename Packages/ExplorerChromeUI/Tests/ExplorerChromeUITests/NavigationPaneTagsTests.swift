import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The Tags group of the navigation pane (MAC-G020) and dropping items on tags (MAC-G021).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneTagsTests {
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

    @Test func tagRowsShowColourDotsAndTakeTagDrops() async throws {
        let fixture = try await ChromeFixture.make()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        let (_, pane) = try await pane(fixture)
        let tags = try node(pane, kind: .tags)
        await pane.tree.expandAndWait(tags.id)
        try await eventuallyOnMain("tag rows") { pane.visibleNodeIDs.contains { pane.tree.node($0)?.kind == .tag } }
        let red = try node(pane, kind: .tag, title: "Red")
        let redRow = try row(pane, red)
        let cell = try #require(pane.outlineView.view(atColumn: 0, row: redRow, makeIfNecessary: true) as? NavigationCellView)
        #expect(cell.iconView.image?.isTemplate == false)
        fixture.files(["a.txt"])
        let info = FakeDraggingInfo.files([fixture.url("Documents/a.txt")], pasteboard: fixture.testPasteboard.pasteboard)
        if case .onto(_, let decision) = pane.dropPlan(for: info, item: pane.rowObject(red.id), childIndex: NSOutlineViewDropOnItemIndex) {
            guard case .addTag(let tag) = decision.operation else {
                Issue.record("dropping on a tag adds it (\(decision.operation))")
                return
            }
            #expect(tag.name == "Red")
        } else {
            Issue.record("tag rows take drops")
        }
    }
    @Test func theGroupListsSidebarTagsThenRecentTagsThenAllTags() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationPaneShowRecentTags.name: .bool(true)])
        _ = fixture.app.stores.tags.add("Red", color: .red)
        _ = fixture.app.stores.tags.add("Work", color: .blue)
        _ = fixture.app.stores.tags.add("Draft", color: .none, showInSidebar: false)
        fixture.app.stores.tags.recordUsage(of: ["Draft"])
        let (_, pane) = try await pane(fixture)
        let group = try node(pane, kind: .tags)
        let trash = try node(pane, kind: .trash)
        #expect(try row(pane, group) < row(pane, trash))
        await pane.tree.expandAndWait(group.id)
        try await eventuallyOnMain("tag rows") {
            let titles = pane.tree.children(of: group.id).map(\.title)
            return titles.count == 4 && titles.prefix(3) == ["Red", "Work", "Draft"]
        }
        #expect(pane.tree.children(of: group.id).last?.kind == .allTags)
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneShowTags)
        try await fixture.advance(until: "hidden") { !pane.tree.rootNodes.contains { $0.kind == .tags } }
        #expect(!pane.visibleNodeIDs.contains(group.id))
    }

    @Test func renameTagRenamesTheRowInPlaceAndSendsTheNewName() async throws {
        let fixture = try await ChromeFixture.make()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        let (_, pane) = try await pane(fixture)
        await pane.tree.expandAndWait(try node(pane, kind: .tags).id)
        let red = try await pane.waitForVisibleNode(kind: .tag, title: "Red")
        #expect(pane.perform(.navRenameTag, on: red, surface: .contextMenu))
        let field = try #require(pane.activeRenameField)
        #expect(pane.renamingNodeID == red.id)
        #expect(field.stringValue == "Red")
        pane.fileNameTextField(field, didEndEditing: "Urgent", with: .commit)
        try await eventuallyOnMain("nav.renameTag") { fixture.log.last(.navRenameTag) != nil }
        #expect(fixture.log.last(.navRenameTag)?.payload == .string("Urgent"))
        #expect(fixture.log.last(.navRenameTag)?.clickedLocation == red.location)
        #expect(fixture.fakes.jobs.intents.isEmpty, "a tag is not a folder rename")
    }

    @Test func f2OnATagRowRenamesTheTag() async throws {
        let fixture = try await ChromeFixture.make()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        let (_, pane) = try await pane(fixture)
        await pane.tree.expandAndWait(try node(pane, kind: .tags).id)
        let red = try await pane.waitForVisibleNode(kind: .tag, title: "Red")
        pane.select(nodeID: red.id)
        #expect(key(pane, 0x78))
        #expect(pane.renamingNodeID == red.id)
    }

    @Test func tagRowsWithoutARegistryEntryCannotBeRenamed() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await pane(fixture)
        let group = try node(pane, kind: .tags)
        await pane.tree.expandAndWait(group.id)
        let allTags = try await pane.waitForVisibleNode(kind: .allTags)
        #expect(!pane.perform(.navRenameTag, on: allTags, surface: .contextMenu))
        #expect(pane.activeRenameField == nil)
    }

    @Test func tagRowsHaveTheTagMenuAndTheColourSubmenu() async throws {
        let fixture = try await ChromeFixture.make()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        let (_, pane) = try await pane(fixture)
        let group = try node(pane, kind: .tags)
        await pane.tree.expandAndWait(group.id)
        let red = try await pane.waitForVisibleNode(kind: .tag, title: "Red")
        LocalizationOverride.withLanguage("en") { pane.showContextMenu(for: red, invocation: nil) }
        let menu = try #require(pane.lastContextMenu)
        #expect(pane.lastContextMenuSource?.context.targetKind == .navigationTag)
        for command in [CommandID.fileOpen, .fileOpenInNewTab, .fileOpenInNewWindow, .navRenameTag, .navDeleteTag, .navRemoveFromNavigationPane, .searchSave] {
            #expect(menu.item(forCommand: command) != nil, "\(command.rawValue)")
        }
        let colours = try #require(menu.item(forCommand: .navTagColor)?.submenu)
        // Dynamic submenus fill when they open.
        LocalizationOverride.withLanguage("en") { colours.delegate?.menuNeedsUpdate?(colours) }
        #expect(colours.items.count == 8)
        #expect(colours.items.first?.title == "None")
        #expect(colours.items.first { $0.state == .on }?.title == "Red")
        let german = NavigationPaneViewController.tagColorEntries(checked: .none)
        #expect(LocalizationOverride.withLanguage("de") { NavigationPaneViewController.tagColorEntries(checked: .none) }.count == german.count)
        let noneTitle = LocalizationOverride.withLanguage("de") { () -> String? in
            if case .item(let item) = NavigationPaneViewController.tagColorEntries(checked: .none).first { return item.title }
            return nil
        }
        #expect(noneTitle == "Keine")
    }

    @Test func clicksOpenTheTagViewAndOptionClickOpensANewWindow() async throws {
        let fixture = try await ChromeFixture.make()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        let (window, pane) = try await pane(fixture)
        let group = try node(pane, kind: .tags)
        await pane.tree.expandAndWait(group.id)
        let red = try await pane.waitForVisibleNode(kind: .tag, title: "Red")
        let index = try row(pane, red)
        #expect(pane.opensNewWindowOnOptionClick(row: index))
        #expect(!pane.opensNewWindowOnOptionClick(row: try row(pane, try node(pane, kind: .pin, title: "Downloads"))))
        pane.navigate(to: red)
        try await eventuallyOnMain("the tag view") { if case .tag? = window.activeTab?.location { true } else { false } }
        let windows = fixture.app.windows.count
        pane.openRow(index, gesture: .openInNewWindow, modifiers: [.option])
        try await eventuallyOnMain("a new window") { fixture.app.windows.count == windows + 1 }
    }

    @Test func tagDropsShowTheGenericBadgeAndRefuseFilePromises() async throws {
        let fixture = try await ChromeFixture.make()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        fixture.files(["a.txt", "b.txt"])
        let (_, pane) = try await pane(fixture)
        let group = try node(pane, kind: .tags)
        await pane.tree.expandAndWait(group.id)
        let red = try await pane.waitForVisibleNode(kind: .tag, title: "Red")
        let info = FakeDraggingInfo.files([fixture.url("Documents/a.txt"), fixture.url("Documents/b.txt")], pasteboard: fixture.testPasteboard.pasteboard)
        let operation = pane.outlineView(pane.outlineView, validateDrop: info, proposedItem: pane.rowObject(red.id), proposedChildIndex: NSOutlineViewDropOnItemIndex)
        #expect(operation == .generic)
        #expect(pane.outlineView(pane.outlineView, acceptDrop: info, item: pane.rowObject(red.id), childIndex: NSOutlineViewDropOnItemIndex))
        await pane.dropTask?.value
        #expect(fixture.fakes.jobs.intents.contains { intent in
            if case .writeProperties(let targets, let changes) = intent {
                return targets.map(\.lastPathComponent).sorted() == ["a.txt", "b.txt"] && changes.contains { if case .addTags = $0 { true } else { false } }
            }
            return false
        })
        // A drag of file promises only (an archive entry) does not highlight the row.
        let board = NSPasteboard(name: NSPasteboard.Name("chrome.test.\(UUID().uuidString)"))
        board.clearContents()
        board.setPropertyList(["public.data"], forType: NSPasteboard.PasteboardType("com.apple.NSFilePromiseItemMetaData"))
        let promise = FakeDraggingInfo(pasteboard: board)
        #expect(pane.dropPlan(for: promise, item: pane.rowObject(red.id), childIndex: NSOutlineViewDropOnItemIndex) == .refused)
    }
}
