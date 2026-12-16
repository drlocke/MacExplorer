import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// MAC-G001 (control follows tabs and focus, file changes refresh), MAC-G003 (keys and clicks
/// while the panel is key), MAC-G004 (the zoom source and transition image) and MAC-G007 (the
/// panel's lifecycle) at the browser view. The system panel is replaced by
/// ``FakeQuickLookPanel``; the tests hand it to a surface as `beginPreviewPanelControl` does.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct QuickLookKeyForwardingTests {
    /// Records the commands of a menu bar the panel's ⌘ keys go through.
    final class MenuRecorder: NSObject {
        var commands: [CommandID] = []
        @objc func recordCommand(_ sender: NSMenuItem) {
            if let raw = sender.representedObject as? String { commands.append(CommandID(raw)) }
        }
    }

    /// A menu with the app's key equivalents of `commands`, performing into a recorder.
    private func menu(_ fixture: BrowserFixture, _ commands: [CommandID]) -> (NSMenu, MenuRecorder) {
        let recorder = MenuRecorder()
        let menu = NSMenu(title: "Test")
        for command in commands {
            let item = NSMenuItem(title: command.rawValue, action: #selector(MenuRecorder.recordCommand(_:)), keyEquivalent: "")
            item.target = recorder
            item.representedObject = command.rawValue
            KeyEquivalentFormatter.apply(fixture.app.keyBindings.displayedShortcut(for: command), to: item)
            menu.addItem(item)
        }
        return (menu, recorder)
    }

    /// Opens Documents with `names`, selects `selected`, opens the panel on the selection and
    /// hands it to the list.
    private func openPanel(_ fixture: BrowserFixture, names: [String] = ["a.txt", "b.txt", "c.txt", "d.txt"], selected: [String] = ["a.txt"]) async throws
        -> BrowserViewController {
        fixture.files(names, in: "Documents")
        let controller = try await fixture.open("Documents")
        fixture.focusList()
        fixture.tab.selection.setSelection(selected.map(fixture.rowID), focus: selected.first.map(fixture.rowID))
        let snapshot = try #require(await fixture.tab.app.quickLook.snapshot(for: fixture.tab))
        #expect(controller.toggleQuickLook(snapshot))
        controller.quickLook.begin(fixture.panel)
        controller.quickLookControlDidBegin()
        await fixture.settle()
        return controller
    }

    private func shownNames(_ controller: BrowserViewController) -> [String] {
        controller.quickLook.dataSource.snapshot?.items.compactMap { $0.url?.lastPathComponent } ?? []
    }

    // MARK: MAC-G003

    @Test func commandKeysReachTheMenuBarThroughThePanel() async throws {
        let fixture = try await BrowserFixture.make()
        let controller = try await openPanel(fixture)
        let (menuBar, recorder) = menu(fixture, [.fileMoveToTrash, .fileOpen, .editCopy])
        fixture.environment.performMenuKeyEquivalent = { menuBar.performKeyEquivalent(with: $0) }
        let keys: [(UInt16, String)] = [(0x33, "\u{8}"), (0x1F, "o"), (0x08, "c")]
        for (code, characters) in keys {
            #expect(controller.quickLookPanel(controller.quickLook, handle: fixture.key(code, characters, modifiers: .command)))
        }
        #expect(recorder.commands == [.fileMoveToTrash, .fileOpen, .editCopy])
        // The panel stays on the item.
        #expect(fixture.panel.isVisible)
    }

    @Test func typingSelectsByTypeAheadWhileThePanelIsKey() async throws {
        let fixture = try await BrowserFixture.make()
        let controller = try await openPanel(fixture, names: ["alpha.txt", "beta.txt", "gamma.txt"], selected: ["alpha.txt"])
        #expect(controller.quickLookPanel(controller.quickLook, handle: fixture.key(0x05, "g")))
        try await eventuallyOnMain { fixture.selectedNames == ["gamma.txt"] }
        try await eventuallyOnMain("the panel follows the selection") { shownNames(controller) == ["gamma.txt"] }
    }

    @Test func downCollapsesAThreeItemPreviewToOneItem() async throws {
        let fixture = try await BrowserFixture.make()
        let controller = try await openPanel(fixture, selected: ["a.txt", "b.txt", "c.txt"])
        #expect(shownNames(controller) == ["a.txt", "b.txt", "c.txt"])
        // → in the panel moves among the three; only the view's focus follows.
        controller.quickLookPanel(controller.quickLook, didShow: try #require(controller.quickLook.dataSource.snapshot?.items[1]), at: 1)
        #expect(fixture.selectedNames == ["a.txt", "b.txt", "c.txt"])
        #expect(fixture.tab.selection.focusedID == fixture.rowID("b.txt"))
        // ↓ selects the next row alone and the panel shows it alone.
        #expect(controller.quickLookPanel(controller.quickLook, handle: fixture.key(0x7D, "\u{F701}", modifiers: .function)))
        try await eventuallyOnMain { fixture.selectedNames.count == 1 }
        let selected = try #require(fixture.selectedNames.first)
        try await eventuallyOnMain("the panel shows one item") { shownNames(controller) == [selected] }
        #expect(fixture.panel.isVisible)
    }

    @Test func clickingAnItemBehindThePanelReloadsIt() async throws {
        let fixture = try await BrowserFixture.make()
        let controller = try await openPanel(fixture)
        let reloads = fixture.panel.reloads
        let point = try #require(fixture.namePoint(of: "c.txt"))
        fixture.click(at: point)
        try await eventuallyOnMain { fixture.selectedNames == ["c.txt"] }
        try await eventuallyOnMain("the panel shows the clicked item") { shownNames(controller) == ["c.txt"] }
        // The coalesced reload runs on the next run-loop turn.
        try await eventuallyOnMain("the panel reloads") { fixture.panel.reloads > reloads }
        #expect(controller.quickLook.reloadCount >= 1)
    }

    // MARK: MAC-G007

    @Test func deselectingEverythingClosesThePanelInTheSelectionModel() async throws {
        let fixture = try await BrowserFixture.make()
        _ = try await openPanel(fixture)
        fixture.tab.selection.selectNone()
        try await eventuallyOnMain("the panel closes") { !fixture.panel.isVisible }
    }

    @Test func inTheFolderModelThePanelStaysOpenWithoutASelection() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewQuickLookScope.name: .string("folder")])
        let controller = try await openPanel(fixture)
        #expect(controller.quickLook.dataSource.snapshot?.model == .folder)
        fixture.tab.selection.selectNone()
        await fixture.settle()
        try await Task.sleep(for: .milliseconds(100))
        #expect(fixture.panel.isVisible)
    }

    @Test func navigatingTheTabClosesThePanel() async throws {
        let fixture = try await BrowserFixture.make()
        _ = try await openPanel(fixture)
        _ = await fixture.tab.navigate(to: fixture.location("Downloads"))
        try await eventuallyOnMain("the panel closes") { !fixture.panel.isVisible }
    }

    @Test func aRenameKeepsThePanelOnTheItemAndADeletionClosesIt() async throws {
        let fixture = try await BrowserFixture.make()
        let controller = try await openPanel(fixture)
        let folder = fixture.home + "/Documents"
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: folder) > 0 }
        // a.txt becomes notes.txt: the rename operation selects its result (OPS-011), then the
        // watcher reports the old name gone and the new one added.
        fixture.fileSystem.remove(folder + "/a.txt")
        let renamed = fixture.fileSystem.addFile(folder + "/notes.txt")
        fixture.tab.expectResults([renamed.id], renaming: false)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [renamed.url], removed: [URL(filePath: folder + "/a.txt")]), in: folder)
        try await eventuallyOnMain("the panel shows the new name") { controller.quickLook.dataSource.snapshot?.items.first?.title == "notes.txt" }
        #expect(fixture.panel.isVisible)
        #expect(controller.quickLook.currentItem?.itemID == renamed.id)
        // Deleting the only previewed item closes the panel.
        fixture.fileSystem.remove(folder + "/notes.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [renamed.url]), in: folder)
        try await eventuallyOnMain("the panel closes") { !fixture.panel.isVisible }
    }

    @Test func aVolumeAboutToUnmountClosesThePanelFirst() async throws {
        let fixture = try await BrowserFixture.make()
        let mountPoint = fixture.root + "/Volumes/USB"
        fixture.fileSystem.addFolder(mountPoint)
        fixture.fileSystem.addFile(mountPoint + "/photo.jpg")
        let record = FakeVolumeEvents.volume(name: "USB", mountPoint: mountPoint)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [record])))
        try await eventuallyOnMain { fixture.app.volumes.volume(mountedAt: URL(filePath: mountPoint, directoryHint: .isDirectory)) != nil }
        let controller = try await fixture.open(location: .folder(URL(filePath: mountPoint, directoryHint: .isDirectory)))
        fixture.tab.selection.select(ItemID(url: URL(filePath: mountPoint + "/photo.jpg")))
        let snapshot = try #require(await fixture.tab.app.quickLook.snapshot(for: fixture.tab))
        #expect(controller.toggleQuickLook(snapshot))
        controller.quickLook.begin(fixture.panel)
        // The panel closes while the Model handles the event, before the volume is released.
        fixture.app.handle(.willUnmount(record))
        #expect(!fixture.panel.isVisible)
        #expect(!controller.quickLook.hasControl)
    }

    // MARK: MAC-G001

    @Test func editingTheShownFileRefreshesThePanel() async throws {
        let fixture = try await BrowserFixture.make()
        _ = try await openPanel(fixture)
        let folder = fixture.home + "/Documents"
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: folder) > 0 }
        let refreshes = fixture.panel.refreshes
        let url = URL(filePath: folder + "/a.txt")
        fixture.fileSystem.addFile(folder + "/a.txt", size: 9_000, modified: Date(timeIntervalSince1970: 1_800_000_000))
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(modified: [url]), in: folder)
        try await eventuallyOnMain(timeout: .seconds(1), "the preview refreshes within 1 s") { fixture.panel.refreshes > refreshes }
    }

    @Test func switchingTabsHandsThePanelToTheNewTab() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["x.txt", "y.txt"], in: "Downloads")
        let first = try await openPanel(fixture)
        let firstTab = fixture.tab
        let window = try #require(fixture.window)
        let second = window.openTab(at: fixture.location("Downloads"), policy: .end, activate: true)
        try await fixture.waitUntilLoaded(second)
        let updates = fixture.panel.controllerUpdates
        let secondController = fixture.environment.viewCache.controller(for: second, environment: fixture.environment)
        fixture.hostWindow?.contentViewController = secondController
        secondController.view.layoutSubtreeIfNeeded()
        if let responder = secondController.activeLayout?.initialFirstResponder { fixture.hostWindow?.makeFirstResponder(responder) }
        // The panel asks the responder chain for its controller again.
        try await eventuallyOnMain("the panel looks for its controller") { fixture.panel.controllerUpdates > updates }
        // The system moves control from the first tab's list to the second's.
        first.quickLook.end()
        second.selection.select(ItemID(url: URL(filePath: fixture.home + "/Downloads/y.txt")))
        secondController.quickLook.begin(fixture.panel)
        secondController.quickLookControlDidBegin()
        try await eventuallyOnMain("the panel shows the new tab's selection") {
            secondController.quickLook.dataSource.snapshot?.items.map { $0.url?.lastPathComponent } == ["y.txt"]
        }
        // The first tab's selection no longer reaches the panel.
        firstTab.selection.select(ItemID(url: URL(filePath: fixture.home + "/Documents/d.txt")))
        await fixture.settle()
        #expect(secondController.quickLook.dataSource.snapshot?.items.map { $0.url?.lastPathComponent } == ["y.txt"])
        // A tab with an empty selection closes the panel when it takes control.
        secondController.quickLook.end()
        second.selection.selectNone()
        first.quickLook.begin(fixture.panel)
        firstTab.selection.selectNone()
        first.refreshQuickLookSnapshot()
        try await eventuallyOnMain("the panel closes") { !fixture.panel.isVisible }
    }

    // MARK: MAC-G004

    /// The zoom source equals the item's icon frame on screen in each layout.
    private func expectSourceFrameIsTheIcon(_ fixture: BrowserFixture, _ controller: BrowserViewController, _ name: String, _ layout: String) throws {
        let id = fixture.rowID(name)
        let surface = try #require(controller.activeSurface)
        let icon = try #require(surface.iconFrame(of: id), "\(layout)")
        let window = try #require(fixture.hostWindow)
        let expected = window.convertToScreen(surface.itemView.convert(icon, to: nil))
        let frame = controller.sourceFrame(for: id)
        #expect(abs(frame.minX - expected.minX) <= 1 && abs(frame.minY - expected.minY) <= 1, "\(layout)")
        #expect(abs(frame.width - expected.width) <= 1 && abs(frame.height - expected.height) <= 1, "\(layout)")
        #expect(frame.width > 0, "\(layout)")
    }

    @Test func theZoomStartsAtTheIconInEveryLayout() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        try expectSourceFrameIsTheIcon(fixture, controller, "a.txt", "details")
        for layout in [ViewLayout.list, .tiles, .content, .largeIcons] {
            try await fixture.switchLayout(layout)
            try expectSourceFrameIsTheIcon(fixture, controller, "a.txt", "\(layout)")
        }
    }

    @Test func itemsInCollapsedGroupsOrScrolledAwayFade() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files((0..<80).map { String(format: "f%02d.txt", $0) } + ["a.pdf"], in: "Documents")
        let controller = try await fixture.open("Documents", size: NSSize(width: 700, height: 300))
        // Scrolled out of view.
        #expect(controller.sourceFrame(for: fixture.rowID("f79.txt")) == .zero)
        #expect(controller.sourceFrame(for: fixture.rowID("a.pdf")).width > 0)
        // Inside a collapsed group.
        fixture.tab.updateView { $0.groupBy = .type }
        try await eventuallyOnMain { fixture.details?.tree.isGrouped == true }
        let group = try #require(fixture.details?.tree.roots.first { $0.children.contains { $0.itemID == fixture.rowID("a.pdf") } }?.groupID)
        fixture.context.selection.setGroup(group, collapsed: true)
        await fixture.settle()
        #expect(controller.sourceFrame(for: fixture.rowID("a.pdf")) == .zero)
    }

    @Test func theTransitionRectIsTheIconsAlphaBoundingBox() {
        // A 32 × 32 icon whose shape covers x 8…24, y 4…28.
        let image = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { _ in
            NSColor.black.setFill()
            NSRect(x: 8, y: 4, width: 16, height: 24).fill()
            return true
        }
        let rect = QuickLookTransition.contentRect(of: image)
        #expect(abs(rect.minX - 8) <= 1 && abs(rect.minY - 4) <= 1)
        #expect(abs(rect.width - 16) <= 1 && abs(rect.height - 24) <= 1)
        // An opaque thumbnail covers its whole image.
        let thumbnail = NSImage(size: NSSize(width: 40, height: 30), flipped: false) { bounds in
            NSColor.gray.setFill()
            bounds.fill()
            return true
        }
        #expect(QuickLookTransition.contentRect(of: thumbnail) == NSRect(x: 0, y: 0, width: 40, height: 30))
    }

    @Test func transitionImagesComeWithTheirContentRect() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.environment.imageProvider = ShapedIconProvider()
        fixture.files(["a.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        try await fixture.switchLayout(.largeIcons)
        let id = fixture.rowID("a.txt")
        try await eventuallyOnMain("the icon is displayed") { fixture.gridView("a.txt")?.iconView.displayedImage != nil }
        var rect = NSRect.zero
        let image = try #require(controller.quickLookPanel(controller.quickLook, transitionImageFor: QuickLookItem(itemID: id, url: nil, title: "a.txt"),
                                                           contentRect: &rect))
        #expect(rect == QuickLookTransition.contentRect(of: image))
        #expect(NSRect(origin: .zero, size: image.size).contains(rect))
        // The shape covers the middle half of the icon: the rectangle is that box, not the image.
        #expect(rect.width < image.size.width * 0.75 && rect.width > image.size.width * 0.25)
        #expect(rect.height < image.size.height * 0.75 && rect.height > image.size.height * 0.25)
    }
}
