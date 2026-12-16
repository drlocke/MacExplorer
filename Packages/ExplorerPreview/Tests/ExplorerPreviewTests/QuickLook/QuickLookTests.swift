import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Quartz
import Testing
@testable import ExplorerPreview

/// MAC-G002: the data source and its snapshots.
@Suite(.timeLimit(.minutes(3)))
struct QuickLookDataSourceTests {
    static func items(_ count: Int) -> [QuickLookItem] {
        (0..<count).map { QuickLookItem(url: URL(fileURLWithPath: "/tmp/ql/\($0).txt"), title: "file \($0)") }
    }

    @Test func selectionModelUsesTheSelectedItemsInViewOrder() throws {
        let visible = Self.items(12)
        let selection = [visible[2], visible[5], visible[9]]
        let snapshot = try #require(QuickLookSnapshot.make(selection: selection, focused: visible[5].itemID, visibleItems: visible, scope: .selection))
        #expect(snapshot.model == .selection)
        #expect(snapshot.items == selection)
        #expect(snapshot.startIndex == 1)
        let single = try #require(QuickLookSnapshot.make(selection: [visible[4]], focused: nil, visibleItems: visible, scope: .selection))
        #expect(single.items.count == 1)
    }

    @Test func folderModelUsesEveryVisibleItemAndStartsAtTheSelection() throws {
        let visible = Self.items(12)
        let snapshot = try #require(QuickLookSnapshot.make(selection: [visible[7]], focused: visible[7].itemID, visibleItems: visible, scope: .folder))
        #expect(snapshot.model == .folder)
        #expect(snapshot.items == visible)
        #expect(snapshot.startIndex == 7)
        // Several selected items fall back to the selection model.
        let several = try #require(QuickLookSnapshot.make(selection: [visible[1], visible[2]], focused: nil, visibleItems: visible, scope: .folder))
        #expect(several.model == .selection)
        #expect(several.items.count == 2)
    }

    @Test func collectionsUseTheWholeCollection() throws {
        let visible = Self.items(5)
        let snapshot = try #require(QuickLookSnapshot.make(selection: [visible[3]], focused: nil, visibleItems: visible, scope: .selection, isCollection: true))
        #expect(snapshot.model == .collection)
        #expect(snapshot.items.count == 5)
        #expect(snapshot.startIndex == 3)
    }

    @Test func virtualItemsAreSkippedAndNothingLeftMeansBeep() {
        let virtual = [QuickLookItem(itemID: ItemID(rawValue: "thisMac"), url: nil, title: "This Mac"),
                       QuickLookItem(itemID: ItemID(rawValue: "host:nas"), url: nil, title: "nas")]
        #expect(QuickLookSnapshot.make(selection: virtual, focused: nil, visibleItems: virtual, scope: .selection) == nil)
        let mixed = virtual + Self.items(1)
        #expect(QuickLookSnapshot.make(selection: mixed, focused: nil, visibleItems: mixed, scope: .selection)?.items.count == 1)
    }

    @Test func linksPreviewTheirTargetAndBrokenOnesThemselves() async throws {
        let folder = try TemporaryDirectory()
        let target = try folder.createFile("target.txt", contents: "x")
        let alias = try folder.createAlias("alias", to: target)
        let symlink = try folder.createSymlink("link", to: "target.txt")
        let broken = try folder.createSymlink("broken", to: "missing.txt")
        #expect(await QuickLookItem(url: alias, title: "alias").resolvingLinks().url?.lastPathComponent == "target.txt")
        #expect(await QuickLookItem(url: symlink, title: "link").resolvingLinks().url?.lastPathComponent == "target.txt")
        let brokenItem = await QuickLookItem(url: broken, title: "broken").resolvingLinks()
        #expect(brokenItem.url == broken)
        // The title stays the name the view shows.
        #expect(await QuickLookItem(url: alias, title: "alias").resolvingLinks().title == "alias")
    }

    @MainActor
    @Test func entriesCarryTitleAndDisplayState() throws {
        let source = QuickLookDataSource()
        let visible = Self.items(3)
        source.setSnapshot(QuickLookSnapshot(items: visible, startIndex: 0, model: .selection))
        #expect(source.numberOfPreviewItems(in: nil) == 3)
        let entry = try #require(source.previewPanel(nil, previewItemAt: 1) as? PreviewEntry)
        #expect(entry.previewItemTitle == "file 1")
        #expect(entry.previewItemURL == visible[1].url)
        #expect(entry.previewItemDisplayState == nil)
        source.storeDisplayState(NSString(string: "page 3"), for: visible[1].url)
        #expect(source.entry(at: 1)?.previewItemDisplayState as? NSString == "page 3")
        #expect(source.entry(at: 7) == nil)
        source.resetDisplayStates()
        #expect(source.entry(at: 1)?.previewItemDisplayState == nil)
    }

    @MainActor
    @Test func refreshesDoNotChangeTheSnapshotUnderTheOpenPanel() {
        let source = QuickLookDataSource()
        var visible = Self.items(3)
        source.setSnapshot(QuickLookSnapshot(items: visible, startIndex: 1, model: .folder))
        visible.insert(QuickLookItem(url: URL(fileURLWithPath: "/tmp/ql/new.txt")), at: 0)
        #expect(source.entry(at: 1)?.previewItemTitle == "file 1")
    }
}

/// MAC-G001, MAC-G006, MAC-G007, A11Y-G017: the panel controller.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct QuickLookPanelControllerTests {
    static func controller(reduceMotion: Bool = false) -> (QuickLookPanelController, FakeQuickLookPanel, RecordingQuickLookHost) {
        let panel = FakeQuickLookPanel()
        let controller = QuickLookPanelController(conditions: .testing(reduceMotion: reduceMotion), panelProvider: { panel })
        let host = RecordingQuickLookHost()
        controller.host = host
        return (controller, panel, host)
    }

    static func snapshot(_ count: Int = 3, start: Int = 0, model: QuickLookModel = .selection) -> QuickLookSnapshot {
        QuickLookSnapshot(items: QuickLookDataSourceTests.items(count), startIndex: start, model: model)
    }

    @Test func toggleOpensThenCloses() {
        let (controller, panel, _) = Self.controller()
        #expect(controller.toggle(snapshot: Self.snapshot(1)))
        #expect(panel.isVisible)
        // The surface takes control when the panel asks.
        controller.begin(panel)
        #expect(panel.dataSource === controller.dataSource)
        #expect(panel.delegate === controller)
        #expect(panel.itemCount == 1)
        #expect(controller.toggle(snapshot: Self.snapshot(1)))
        #expect(!panel.isVisible)
    }

    @Test func nothingPreviewableDoesNotOpen() {
        let (controller, panel, _) = Self.controller()
        #expect(!controller.toggle(snapshot: nil))
        #expect(!panel.isVisible)
    }

    @Test func controlIsHandedOverBetweenSurfaces() {
        // MAC-G001: after a tab switch the new tab's surface controls the panel.
        let panel = FakeQuickLookPanel()
        let first = QuickLookPanelController(conditions: .testing(), panelProvider: { panel })
        let second = QuickLookPanelController(conditions: .testing(), panelProvider: { panel })
        first.open(snapshot: Self.snapshot(2), fullScreen: false)
        first.begin(panel)
        second.selectionDidChange(Self.snapshot(5))
        #expect(panel.itemCount == 2) // the second surface does not change the panel
        first.end()
        #expect(panel.dataSource == nil)
        second.begin(panel)
        #expect(panel.itemCount == 5)
        first.selectionDidChange(Self.snapshot(1))
        #expect(panel.itemCount == 5)
    }

    @Test func endingControlRestoresTheSurface() {
        let (controller, panel, host) = Self.controller()
        controller.open(snapshot: Self.snapshot(3, start: 2), fullScreen: false)
        controller.begin(panel)
        controller.end()
        #expect(host.closed.count == 1)
        #expect(host.closed.first??.title == "file 2")
        #expect(!controller.hasControl)
    }

    @Test func emptySelectionClosesInTheSelectionModelOnly() {
        // MAC-G007 rule 1.
        let (controller, panel, _) = Self.controller()
        controller.open(snapshot: Self.snapshot(2), fullScreen: false)
        controller.begin(panel)
        controller.selectionDidChange(nil)
        #expect(!panel.isVisible)

        let (folderController, folderPanel, _) = Self.controller()
        folderController.open(snapshot: Self.snapshot(5, model: .folder), fullScreen: false)
        folderController.begin(folderPanel)
        folderController.selectionDidChange(Self.snapshot(4, model: .folder))
        folderController.flushPendingReload()
        #expect(folderPanel.isVisible)
        #expect(folderPanel.itemCount == 4)
    }

    @Test func reloadsAreCoalescedPerRunLoopTurn() async throws {
        // MAC-G003: a held arrow key does not flood Quick Look.
        let (controller, panel, _) = Self.controller()
        controller.open(snapshot: Self.snapshot(3), fullScreen: false)
        controller.begin(panel)
        let reloadsBefore = panel.reloads
        for index in 0..<20 { controller.selectionDidChange(Self.snapshot(3, start: index % 3)) }
        try await eventuallyOnMain { controller.reloadCount == 1 }
        #expect(panel.reloads == reloadsBefore + 1)
    }

    @Test func navigatingOrClosingTheTabClosesThePanel() {
        // MAC-G007 rules 4 and 7.
        let (controller, panel, _) = Self.controller()
        controller.open(snapshot: Self.snapshot(), fullScreen: false)
        controller.begin(panel)
        controller.controllingSurfaceDidNavigate()
        #expect(!panel.isVisible)

        let (closing, closingPanel, _) = Self.controller()
        closing.open(snapshot: Self.snapshot(), fullScreen: false)
        closing.begin(closingPanel)
        closing.surfaceWillClose()
        #expect(closingPanel.controllerUpdates == 1)
        #expect(!closingPanel.isVisible)
    }

    @Test func anotherSurfaceMayTakeOverWhenATabCloses() {
        let panel = FakeQuickLookPanel()
        let closing = QuickLookPanelController(conditions: .testing(), panelProvider: { panel })
        let other = QuickLookPanelController(conditions: .testing(), panelProvider: { panel })
        other.selectionDidChange(Self.snapshot(2))
        closing.open(snapshot: Self.snapshot(), fullScreen: false)
        closing.begin(panel)
        panel.onUpdateController = { other.begin(panel) }
        closing.surfaceWillClose()
        #expect(panel.isVisible)
        #expect(panel.itemCount == 2)
    }

    @Test func renameKeepsTheItemAndDeletionOfTheLastCloses() {
        // MAC-G007 rule 6.
        let (controller, panel, _) = Self.controller()
        controller.open(snapshot: Self.snapshot(2, start: 1), fullScreen: false)
        controller.begin(panel)
        let renamed = QuickLookItem(url: URL(fileURLWithPath: "/tmp/ql/renamed.txt"), title: "renamed")
        controller.itemRenamed(QuickLookDataSourceTests.items(2)[1].itemID, to: renamed)
        #expect(panel.currentPreviewItemIndex == 1)
        #expect(panel.entry(at: 1)?.previewItemTitle == "renamed")
        controller.itemsDeleted([QuickLookDataSourceTests.items(2)[0].itemID])
        #expect(panel.isVisible)
        #expect(panel.itemCount == 1)
        controller.itemsDeleted([renamed.itemID])
        #expect(!panel.isVisible)
    }

    @Test func contentChangesRefreshTheCurrentItem() {
        let (controller, panel, _) = Self.controller()
        controller.open(snapshot: Self.snapshot(2), fullScreen: false)
        controller.begin(panel)
        controller.itemContentChanged(URL(fileURLWithPath: "/tmp/ql/1.txt"))
        #expect(panel.refreshes == 0)
        controller.itemContentChanged(URL(fileURLWithPath: "/tmp/ql/0.txt"))
        #expect(panel.refreshes == 1)
    }

    @Test func unmountClosesThePanelBeforeReturning() {
        let (controller, panel, _) = Self.controller()
        let items = [QuickLookItem(url: URL(fileURLWithPath: "/Volumes/Stick/photo.jpg"))]
        controller.open(snapshot: QuickLookSnapshot(items: items, startIndex: 0, model: .selection), fullScreen: false)
        controller.begin(panel)
        controller.volumeWillUnmount(URL(fileURLWithPath: "/Volumes/Other"))
        #expect(panel.isVisible)
        controller.volumeWillUnmount(URL(fileURLWithPath: "/Volumes/Stick"))
        #expect(!panel.isVisible)
        #expect(panel.dataSource == nil)
    }

    @Test func fullScreenOpensDirectlyOrSwitches() {
        // MAC-G006.
        let (controller, panel, _) = Self.controller()
        controller.open(snapshot: Self.snapshot(5), fullScreen: true)
        #expect(panel.isInFullScreenMode)
        controller.begin(panel)
        controller.close()
        #expect(!panel.isVisible)
        controller.open(snapshot: Self.snapshot(5), fullScreen: false)
        #expect(!panel.isInFullScreenMode)
        controller.open(snapshot: Self.snapshot(5), fullScreen: true)
        #expect(panel.isInFullScreenMode)
        // ⎋ leaves full screen and closes the panel.
        #expect(controller.handle(ViewTesting.key(53, characters: "\u{1B}")))
        #expect(!panel.isVisible)
        #expect(!panel.isInFullScreenMode)
    }

    @Test func spaceClosesAndOtherKeysGoToTheView() {
        let (controller, panel, host) = Self.controller()
        controller.open(snapshot: Self.snapshot(2), fullScreen: false)
        controller.begin(panel)
        #expect(controller.handle(ViewTesting.key(125, characters: String(UnicodeScalar(NSDownArrowFunctionKey)!))))
        #expect(host.handledKeys == [125])
        #expect(controller.handle(ViewTesting.key(49, characters: " ")))
        #expect(!panel.isVisible)
    }

    /// ⌘W as the key window would send it.
    static func commandW(in window: NSWindow?) -> NSEvent {
        ViewTesting.key(13, characters: "w", modifiers: .command, window: window)
    }

    @Test func commandWClosesThePanelButNoOtherKeyChord() {
        // MAC-G005: with the panel key, ⎋, Space and ⌘W close the panel.
        let (controller, panel, host) = Self.controller()
        let panelWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 150), styleMask: [.titled], backing: .buffered, defer: false)
        panelWindow.isReleasedWhenClosed = false
        panel.window = panelWindow
        controller.open(snapshot: Self.snapshot(2), fullScreen: false)
        controller.begin(panel)
        #expect(controller.isInterceptingKeys)
        // Other ⌘ chords and ⌘W of another window are not the panel's.
        let browserWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 150), styleMask: [.titled], backing: .buffered, defer: false)
        browserWindow.isReleasedWhenClosed = false
        #expect(!controller.handleKeyEquivalent(Self.commandW(in: browserWindow)))
        #expect(!controller.handleKeyEquivalent(ViewTesting.key(1, characters: "s", modifiers: .command, window: panelWindow)))
        #expect(!controller.handleKeyEquivalent(ViewTesting.key(13, characters: "w", modifiers: [.command, .shift], window: panelWindow)))
        #expect(panel.isVisible)
        #expect(controller.handleKeyEquivalent(Self.commandW(in: panelWindow)))
        #expect(!panel.isVisible)
        #expect(host.handledKeys.isEmpty, "the chord never reaches the view (and through it the menu)")
        // A ⌘W the panel hands to its delegate closes it as well instead of going to the view.
        controller.open(snapshot: Self.snapshot(2), fullScreen: false)
        #expect(controller.handle(Self.commandW(in: panelWindow)))
        #expect(!panel.isVisible)
        #expect(host.handledKeys.isEmpty)
        controller.end()
        #expect(!controller.isInterceptingKeys)
    }

    @Test func commandWInThePanelNeverReachesTheMenusCloseTab() {
        // MAC-G005: the key monitor consumes ⌘W in NSApp.sendEvent before the main menu's
        // Close Tab (⌘W) is matched, so the tab behind the panel stays open.
        let application = NSApplication.shared
        let closeTab = MenuActionRecorder()
        let menu = NSMenu(title: "Main")
        let fileItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        let fileMenu = NSMenu(title: "File")
        let closeTabItem = NSMenuItem(title: "Close Tab", action: #selector(MenuActionRecorder.record(_:)), keyEquivalent: "w")
        closeTabItem.target = closeTab
        fileMenu.addItem(closeTabItem)
        fileItem.submenu = fileMenu
        menu.addItem(fileItem)
        let previousMenu = application.mainMenu
        application.mainMenu = menu
        defer { application.mainMenu = previousMenu }

        let (controller, panel, _) = Self.controller()
        let panelWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 150), styleMask: [.titled], backing: .buffered, defer: false)
        panelWindow.isReleasedWhenClosed = false
        panel.window = panelWindow
        controller.open(snapshot: Self.snapshot(2), fullScreen: false)
        controller.begin(panel)
        application.sendEvent(Self.commandW(in: panelWindow))
        #expect(!panel.isVisible)
        #expect(closeTab.count == 0, "Close Tab must not run while the panel is key")
        // Without control (panel closed) ⌘W is the menu's again.
        controller.end()
        application.sendEvent(Self.commandW(in: panelWindow))
        #expect(closeTab.count == 1)
    }

    @Test func indexChangesSyncTheSelectionAnnounceAndPauseThePane() {
        // MAC-G003, MAC-G011, MAC-G012.
        let (controller, panel, host) = Self.controller()
        controller.open(snapshot: Self.snapshot(3), fullScreen: false)
        controller.begin(panel)
        let seen = Counter()
        let observer = NotificationCenter.default.addObserver(forName: QuickLookPanelController.willShowItemNotification, object: controller, queue: nil) { _ in
            seen.increment()
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        panel.displayState = NSString(string: "zoomed")
        LocalizationOverride.withLanguage("en") { panel.currentPreviewItemIndex = 2 }
        #expect(host.shown.map(\.1) == [2])
        #expect(controller.currentItem?.title == "file 2")
        #expect(seen.count == 1)
        #expect(controller.lastAnnouncement == "file 2, 3 of 3")
        // The display state of the previous item was stored.
        #expect(controller.dataSource.displayState(for: URL(fileURLWithPath: "/tmp/ql/0.txt")) as? NSString == "zoomed")
        LocalizationOverride.withLanguage("de") { panel.currentPreviewItemIndex = 0 }
        #expect(controller.lastAnnouncement == "file 0, 1 von 3")
    }

    @Test func reduceMotionFadesInsteadOfZooming() {
        // A11Y-G017, MAC-G004.
        // The controller holds its host weakly, so the hosts stay referenced here.
        let (normal, _, normalHost) = Self.controller()
        normal.dataSource.setSnapshot(Self.snapshot(1))
        let itemID = Self.snapshot(1).items[0].itemID
        #expect(normal.sourceFrame(for: itemID) == NSRect(x: 10, y: 20, width: 32, height: 32))
        let (reduced, _, reducedHost) = Self.controller(reduceMotion: true)
        reduced.dataSource.setSnapshot(Self.snapshot(1))
        #expect(reduced.sourceFrame(for: itemID) == .zero)
        #expect(normal.sourceFrame(for: nil) == .zero)
        withExtendedLifetime((normalHost, reducedHost)) {}
    }

    @Test func menuTitlesInBothLanguages() {
        // MAC-G001: "Quick Look “report.pdf”", „Übersicht von „report.pdf““, "Quick Look 3 Items".
        #expect(LocalizationOverride.withLanguage("en") { QuickLookPanelController.menuTitle(selectionCount: 1, singleName: "report.pdf") } == "Quick Look “report.pdf”")
        #expect(LocalizationOverride.withLanguage("de") { QuickLookPanelController.menuTitle(selectionCount: 1, singleName: "report.pdf") } == "Übersicht von „report.pdf“")
        #expect(LocalizationOverride.withLanguage("en") { QuickLookPanelController.menuTitle(selectionCount: 3, singleName: nil) } == "Quick Look 3 Items")
        #expect(LocalizationOverride.withLanguage("de") { QuickLookPanelController.menuTitle(selectionCount: 3, singleName: nil) } == "Übersicht von 3 Objekten")
        #expect(LocalizationOverride.withLanguage("en") { QuickLookPanelController.menuTitle(selectionCount: 0, singleName: nil) } == "Quick Look")
    }

    @Test func realPanelWrapperForwardsProperties() throws {
        guard let panel = SystemQuickLookPanel.shared() else { return }
        let controller = QuickLookPanelController(conditions: .testing(), panelProvider: { panel })
        controller.dataSource.setSnapshot(Self.snapshot(2))
        controller.takeControl(of: panel.panel)
        #expect(panel.panel.dataSource === controller.dataSource)
        #expect(panel.panel.delegate as AnyObject? === controller)
        controller.releaseControl(of: panel.panel)
        #expect(panel.panel.dataSource == nil)
        #expect(SystemQuickLookPanel.exists)
    }
}
