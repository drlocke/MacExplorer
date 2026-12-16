import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// OPS-026, OPS-034 … OPS-037, VIEW-145, OPS-083 … OPS-085, VIEW-170, VIEW-192, VIEW-187:
/// drag and drop, inline rename, info tips, context menus and type-ahead in the collection layouts.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct GridInteractionTests {
    private func fixture(layout: ViewLayout = .largeIcons, extra: [String] = []) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Invoices"], in: "Documents")
        fixture.files(["notes.txt", "Report.final.docx"] + extra, in: "Documents")
        fixture.files(["dragged.txt"], in: "Downloads")
        try await fixture.openGrid("Documents", layout: layout)
        fixture.focusGrid()
        return fixture
    }

    private func dragInfo(_ fixture: BrowserFixture, at point: NSPoint) -> FakeDraggingInfo {
        FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")], location: fixture.collection.convert(point, to: nil),
                         window: fixture.hostWindow)
    }

    @Test func dropsHighlightFoldersOrTheWholeViewAndPerform() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        let folderPoint = try #require(fixture.gridIconPoint("Invoices"))
        let info = dragInfo(fixture, at: folderPoint)
        defer { info.release() }
        #expect(fixture.collection.draggingEntered(info) == .move)
        #expect(grid.dropTarget == .item(fixture.rowID("Invoices")))
        #expect(fixture.gridView("Invoices")?.configuration?.state.isDropTarget == true)
        #expect(!fixture.collection.showsBackgroundDropHighlight)
        // Over a file the folder itself is the target: the whole view is highlighted.
        info.location = fixture.collection.convert(try #require(fixture.gridIconPoint("notes.txt")), to: nil)
        _ = fixture.collection.draggingUpdated(info)
        #expect(grid.dropTarget == .background)
        #expect(fixture.collection.showsBackgroundDropHighlight)
        #expect(fixture.gridView("Invoices")?.configuration?.state.isDropTarget == false)
        fixture.collection.draggingExited(info)
        #expect(grid.dropTarget == nil)
        #expect(!fixture.collection.showsBackgroundDropHighlight)
        info.location = fixture.collection.convert(folderPoint, to: nil)
        _ = fixture.collection.draggingEntered(info)
        #expect(fixture.collection.performDragOperation(info))
        #expect(fixture.context.dropTarget.performedDrops == 1)
        #expect(grid.dropTarget == nil)
    }

    @Test func dragsAutoscrollNearTheEdges() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files((1...300).map { String(format: "file-%03d.txt", $0) }, in: "Documents")
        fixture.files(["dragged.txt"], in: "Downloads")
        try await fixture.openGrid("Documents", layout: .mediumIcons, size: NSSize(width: 600, height: 300))
        let clip = try #require(fixture.collection.enclosingScrollView?.contentView)
        let visible = clip.documentVisibleRect
        let info = dragInfo(fixture, at: NSPoint(x: visible.midX, y: visible.maxY - 3))
        defer { info.release() }
        _ = fixture.collection.draggingEntered(info)
        _ = fixture.collection.draggingUpdated(info)
        _ = fixture.collection.draggingUpdated(info)
        #expect(fixture.collection.dragAutoscrollCount >= 2)
        #expect(clip.bounds.minY > 0)
        info.location = fixture.collection.convert(NSPoint(x: visible.midX, y: clip.documentVisibleRect.midY), to: nil)
        let count = fixture.collection.dragAutoscrollCount
        _ = fixture.collection.draggingUpdated(info)
        #expect(fixture.collection.dragAutoscrollCount == count)
        fixture.collection.draggingExited(info)
    }

    @Test func dragsStartFromTheIconOrNameWithOneImagePerItem() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        let name = try #require(fixture.gridNamePoint("notes.txt"))
        #expect(grid.hit(at: name) == .item(fixture.rowID("notes.txt"), .name))
        let plan = fixture.context.selection.mouseDown(hit: grid.hit(at: name), modifiers: [], clickCount: 1, timestamp: 1)
        #expect(plan == .dragCandidate(fixture.rowID("notes.txt")))
        let items = fixture.tab.contents.snapshot.items
        let draggingItems = fixture.context.dragSource.draggingItems(for: items, in: fixture.collection, iconFrame: { grid.iconFrame(of: $0) },
                                                                      image: { grid.iconImage(of: $0.id) })
        #expect(draggingItems.count == items.count)
        let iconFrame = try #require(grid.iconFrame(of: fixture.rowID("notes.txt")))
        let index = try #require(items.firstIndex { $0.name == "notes.txt" })
        #expect(abs(draggingItems[index].draggingFrame.midX - iconFrame.midX) < 1)
    }

    @Test func renameShowsAWrappingEditorUnderTheIconAndGrowsTheCell() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        let id = fixture.rowID("Report.final.docx")
        fixture.tab.selection.select(id)
        #expect(fixture.tab.rename.begin(item: id))
        await fixture.settleGrid()
        let field = try #require(fixture.context.rename.field)
        let view = try #require(field.superview as? GridItemView)
        #expect(view.configuration?.item.id == id)
        #expect(view.nameLabel.isHidden)
        #expect(field.cell?.wraps == true)
        #expect(field.alignment == .center)
        #expect(field.frame.minY >= view.iconFrame.maxY)
        let editor = try #require(field.currentEditor())
        #expect(editor.selectedRange == NSRange(location: 0, length: ("Report.final" as NSString).length))
        // A name that fits keeps the cell; the editor grows it only when the name needs more lines.
        #expect(grid.gridLayout.expandedItem == nil)
        // The field takes its own clicks; the rest of the item goes to the collection view.
        let fieldCentre = view.convert(NSPoint(x: field.frame.midX, y: field.frame.midY), to: view.superview)
        #expect(view.hitTest(fieldCentre) != nil)
        fixture.tab.rename.cancel()
        await fixture.settleGrid()
        #expect(!fixture.context.rename.isEditing)
        #expect(fixture.gridView("Report.final.docx")?.nameLabel.isHidden == false)
    }

    @Test func rowLayoutsRenameInASingleLineField() async throws {
        let fixture = try await fixture(layout: .list)
        let id = fixture.rowID("notes.txt")
        fixture.tab.selection.select(id)
        #expect(fixture.tab.rename.begin(item: id))
        let field = try #require(fixture.context.rename.field)
        #expect(field.superview is GridItemView)
        #expect(field.cell?.wraps == false)
        #expect(field.usesSingleLineMode)
        fixture.tab.rename.cancel()
    }

    @Test func secondaryClicksSelectTheClickedItemAndShowItsMenu() async throws {
        let fixture = try await fixture()
        fixture.tab.selection.select(fixture.rowID("Invoices"))
        let point = try #require(fixture.gridIconPoint("notes.txt"))
        let event = fixture.gridMouse(.rightMouseDown, at: point)
        NSApplication.shared.postEvent(fixture.gridMouse(.rightMouseUp, at: point), atStart: false)
        fixture.collection.rightMouseDown(with: event)
        #expect(fixture.selectedNames == ["notes.txt"])
        #expect(fixture.popper.lastMenu != nil)
        #expect(fixture.context.menus.lastTarget?.kind == .file)
        // On empty space the selection clears and the background menu opens.
        let empty = NSPoint(x: fixture.collection.bounds.maxX - 4, y: fixture.collection.bounds.maxY - 4)
        NSApplication.shared.postEvent(fixture.gridMouse(.rightMouseUp, at: empty), atStart: false)
        fixture.collection.rightMouseDown(with: fixture.gridMouse(.rightMouseDown, at: empty))
        #expect(fixture.selectedNames.isEmpty)
        #expect(fixture.context.menus.lastTarget?.kind == .folderBackground)
        // ⇧⌘M opens the focused item's menu at its frame.
        fixture.tab.selection.select(fixture.rowID("Invoices"))
        fixture.controller?.showContextMenuForFocusedItem()
        #expect(fixture.context.menus.lastTarget?.kind == .folder)
    }

    @Test func infoTipsFollowThePointerAndTheirAnchorIsTheItem() async throws {
        let fixture = try await fixture()
        let grid = try #require(fixture.grid)
        let point = try #require(fixture.gridIconPoint("notes.txt"))
        fixture.collection.updateHover(at: point, modifiers: [])
        #expect(grid.hoveredItem == fixture.rowID("notes.txt"))
        try await eventuallyOnMain { fixture.context.infoTips.isShown }
        #expect(fixture.context.infoTips.itemID == fixture.rowID("notes.txt"))
        let empty = NSPoint(x: fixture.collection.bounds.maxX - 4, y: fixture.collection.bounds.maxY - 4)
        fixture.collection.updateHover(at: empty, modifiers: [])
        #expect(!fixture.context.infoTips.isShown)
        #expect(grid.hoveredItem == nil)
    }

    @Test func doubleClicksOpenAndASlowSecondClickOnTheNameRenames() async throws {
        let fixture = try await fixture()
        let recorder = fixture.record([.fileOpen])
        let icon = try #require(fixture.gridIconPoint("notes.txt"))
        let start = ProcessInfo.processInfo.systemUptime
        fixture.clickGrid(at: icon, timestamp: start)
        fixture.clickGrid(at: icon, clickCount: 2, timestamp: start + 0.02)
        try await eventuallyOnMain { recorder.commands == [.fileOpen] }
        // A slow second click on the name of the only selected item renames it.
        let name = try #require(fixture.gridNamePoint("notes.txt"))
        fixture.clickGrid(at: name, timestamp: start + 5)
        fixture.clickGrid(at: name, timestamp: start + 5.3)
        #expect(fixture.context.selection.hasPendingRename)
        try await eventuallyOnMain { fixture.tab.rename.isEditing }
        #expect(fixture.tab.rename.session?.itemID == fixture.rowID("notes.txt"))
        #expect(fixture.context.rename.field?.superview is GridItemView)
        fixture.tab.rename.cancel()
    }

    @Test func clickingAGroupHeaderLabelSelectsItsItemsAndTheChevronCollapses() async throws {
        let fixture = try await BrowserFixture.make()
        for index in 1...3 { fixture.fileSystem.addFile(fixture.home + "/Documents/a\(index).txt", typeDescription: "Text Document") }
        for index in 1...2 { fixture.fileSystem.addFile(fixture.home + "/Documents/b\(index).pdf", typeDescription: "PDF document") }
        try await fixture.openGrid("Documents", layout: .largeIcons) { $0.preset.groupBy = .type }
        try await eventuallyOnMain { fixture.grid?.isGrouped == true }
        await fixture.settleGrid()
        let grid = try #require(fixture.grid)
        let header = try #require(grid.headerFrame(ofSection: 0))
        let groupID = try #require(grid.groupID(ofSection: 0))
        let label = NSPoint(x: header.minX + Metrics.minimumHitTarget + 12, y: header.midY)
        #expect(grid.hit(at: label) == .groupHeader(groupID, .label))
        fixture.clickGrid(at: label)
        #expect(fixture.tab.selection.count == grid.displayedCount(ofSection: 0))
        fixture.clickGrid(at: NSPoint(x: header.minX + 6, y: header.midY))
        try await eventuallyOnMain { fixture.tab.contents.collapsedGroups.contains(groupID) }
        await fixture.settleGrid()
        #expect(grid.displayedCount(ofSection: 0) == 0)
        // Items of collapsed groups are skipped by the arrows but still selected by Select All.
        fixture.tab.selection.selectAll()
        #expect(fixture.tab.selection.count == 5)
    }

    @Test func foldersSpringOpenOnlyWithTheSetting() async throws {
        let fixture = try await fixture()
        fixture.collection.hoveredDropItem = fixture.rowID("Invoices")
        let info = dragInfo(fixture, at: try #require(fixture.gridIconPoint("Invoices")))
        defer { info.release() }
        #expect(fixture.collection.springLoadingEntered(info) == [])
        try await fixture.set(true, for: AppSettings.Keys.filesDragSpringLoadedFolders)
        #expect(fixture.collection.springLoadingEntered(info).contains(.enabled))
        fixture.collection.springLoadingExited(info)
        fixture.collection.hoveredDropItem = nil
    }

    @Test func typeAheadSelectsAndRevealsTheMatch() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files((1...200).map { String(format: "file-%03d.txt", $0) } + ["zebra.txt"], in: "Documents")
        try await fixture.openGrid("Documents", layout: .mediumIcons, size: NSSize(width: 600, height: 300))
        fixture.focusGrid()
        fixture.collection.insertText("zeb", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(fixture.selectedNames == ["zebra.txt"])
        #expect(fixture.controller?.visibleItemIDs.contains(fixture.rowID("zebra.txt")) == true)
    }
}
