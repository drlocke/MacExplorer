import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Acceptance criteria of the tab strip: the tab menu from the keyboard (TAB-008), tearing tabs
/// out (TAB-017), merging (TAB-018) and the tab icon (TAB-020).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct TabStripAcceptanceTests {
    private func window(_ fixture: ChromeFixture, tabs names: [String]) async throws -> WindowModel {
        fixture.folders(names)
        return try await fixture.openWindow(at: names[0], tabs: Array(names.dropFirst()))
    }

    /// The screen point at the centre of a tab plus an offset.
    private func point(of tabID: UUID, in strip: TabStripView, dx: CGFloat = 0, dy: CGFloat = 0) throws -> NSPoint {
        let view = try #require(strip.view(for: tabID))
        let window = try #require(strip.window)
        let screen = window.convertPoint(toScreen: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
        return NSPoint(x: screen.x + dx, y: screen.y + dy)
    }

    // MARK: TAB-008 · The tab menu from the keyboard

    @Test func shiftF10TheMenuKeyAndShiftCommandMOpenTheMenuAtTheFocusedTab() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["K1", "K2", "K3"])
        window.select(window.tabs[0])
        let strip = fixture.makeStrip(window)
        let host = try #require(strip.window)
        let focused = try #require(strip.view(for: window.tabs[1].id))
        #expect(host.makeFirstResponder(focused))
        let anchor = ContextMenuPresenter.keyboardAnchor(for: strip.convert(focused.bounds, from: focused), in: strip)
        let expected = try #require(LocalizationOverride.withLanguage("en") { strip.showContextMenu(for: window.tabs[1].id) }).visibleTitles
        let chords: [(name: String, send: () -> Void)] = [
            ("⇧F10", { focused.keyDown(with: Events.key(ChromeKeyCode.f10, characters: "\u{F70D}", modifiers: [.shift], window: host)) }),
            ("Menu key", { focused.keyDown(with: Events.key(ChromeKeyCode.menu, window: host)) }),
            ("⌃↩", { focused.keyDown(with: Events.key(ChromeKeyCode.returnKey, characters: "\r", modifiers: [.control], window: host)) }),
            ("⇧⌘M", { _ = focused.performKeyEquivalent(with: Events.key(0x2E, characters: "m", modifiers: [.shift, .command], window: host)) }),
            ("VoiceOver Show Menu", { _ = focused.accessibilityPerformShowMenu() }),
        ]
        for chord in chords {
            let before = fixture.popper.menus.count
            LocalizationOverride.withLanguage("en") { chord.send() }
            #expect(fixture.popper.menus.count == before + 1, "\(chord.name) opens the menu")
            #expect(fixture.popper.lastMenu?.visibleTitles == expected, "\(chord.name): the same menu as a secondary click")
            #expect(fixture.popper.highlightedFirstItem.last == true, "\(chord.name): the first item is highlighted")
            let placement = try #require(fixture.popper.placements.last ?? nil, "\(chord.name) opens at the tab, not at the pointer")
            #expect(placement.view === strip)
            #expect(placement.location == anchor)
        }
        // The menu acts on the focused tab, not on the active one.
        let source = try #require(strip.menus.lastSource)
        #expect(source.perform(.tabCloseOthers, payload: nil))
        try await eventuallyOnMain { window.tabs.count == 1 }
        #expect(window.tabs.first?.location.folderURL?.lastPathComponent == "K2")
        // ⇧⌘M on a tab without keyboard focus is the menu bar's.
        let other = try #require(strip.view(for: window.tabs[0].id))
        host.makeFirstResponder(nil)
        #expect(!other.performKeyEquivalent(with: Events.key(0x2E, characters: "m", modifiers: [.shift, .command], window: host)))
    }

    // MARK: TAB-017 · Tearing a tab out

    @Test func releasingATornOutTabKeepsItsWindowKeyAndOnScreen() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/T1/keep.txt")
        let window = try await window(fixture, tabs: ["T1", "T2", "T3"])
        let moved = window.tabs[1]
        await moved.navigate(to: fixture.location("T1"))
        try await fixture.waitUntilLoaded(moved)
        try await eventuallyOnMain("listed") { moved.contents.counts.visible == 1 }
        try fixture.select(["keep.txt"], in: moved)
        let history = moved.history.back.map(\.location)
        let source = FullScreenStandInWindow(contentRect: NSRect(x: 0, y: 0, width: 1_440, height: 875), styleMask: [.titled, .resizable],
                                             backing: .buffered, defer: false)
        source.isReleasedWhenClosed = false
        source.pretendsFullScreen = true
        defer { source.close() }
        let strip = TabStripView(windowModel: window, dependencies: fixture.dependencies)
        strip.leadingInset = 80
        let container = FlippedView(frame: NSRect(x: 0, y: 0, width: 1_440, height: 875))
        source.contentView = container
        strip.frame = NSRect(x: 0, y: 0, width: 1_440, height: 40)
        container.addSubview(strip)
        strip.synchronize()
        strip.layoutSubtreeIfNeeded()
        let floating = RecordingKeyWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled, .resizable],
                                          backing: .buffered, defer: false)
        floating.isReleasedWhenClosed = false
        floating.minSize = NSSize(width: 480, height: 320)
        defer { floating.close() }
        strip.dragController.windowForModel = { model in model === window ? source : floating }
        strip.dragController.mergeCandidates = { _ in [] }
        let controller = strip.dragController
        let start = try point(of: moved.id, in: strip)
        controller.begin(tabID: moved.id, screenPoint: start, pointInTab: NSPoint(x: 40, y: 16), onIcon: false, time: 0)
        controller.move(to: NSPoint(x: start.x + 10, y: start.y - 80), time: 0.1)
        #expect(controller.session?.phase == .detached)
        #expect(controller.session?.floatingWindow === floating, "a new window, not the full-screen one")
        #expect(!floating.styleMask.contains(.fullScreen), "torn out of a full-screen window it is a normal window")
        // Released far outside every screen: the window is moved back so it satisfies TABS-G2.
        controller.move(to: NSPoint(x: 5_000, y: -3_000), time: 0.2)
        controller.finish(at: NSPoint(x: 5_000, y: -3_000))
        let screens = fixture.dependencies.screens.screens
        #expect(WindowPlacer.satisfiesInvariant(WindowPlacer.Rect(floating.frame), screens: screens,
                                                minSize: WindowPlacer.Size(width: floating.minSize.width, height: floating.minSize.height)))
        #expect(floating.alphaValue == 1)
        #expect(floating.keyRequests == 1, "the new window becomes key")
        // The tab lives on in the new window with its history.
        let newWindow = try #require(moved.window)
        #expect(newWindow !== window)
        #expect(newWindow.tabs.count == 1 && newWindow.activeTab === moved)
        #expect(moved.history.back.map(\.location) == history)
        #expect(moved.selection.selectedItems.map(\.name) == ["keep.txt"], "and its selection")
        #expect(window.tabs.count == 2)
        // A full-screen window's only tab does not move its window.
        let single = try await fixture.openWindow(at: "T3")
        let singleStrip = TabStripView(windowModel: single, dependencies: fixture.dependencies)
        singleStrip.leadingInset = 80
        let singleWindow = FullScreenStandInWindow(contentRect: NSRect(x: 0, y: 0, width: 1_000, height: 600), styleMask: [.titled],
                                                   backing: .buffered, defer: false)
        singleWindow.isReleasedWhenClosed = false
        singleWindow.pretendsFullScreen = true
        defer { singleWindow.close() }
        let singleContainer = FlippedView(frame: NSRect(x: 0, y: 0, width: 1_000, height: 600))
        singleWindow.contentView = singleContainer
        singleStrip.frame = NSRect(x: 0, y: 0, width: 1_000, height: 40)
        singleContainer.addSubview(singleStrip)
        singleStrip.synchronize()
        singleStrip.layoutSubtreeIfNeeded()
        singleStrip.dragController.windowForModel = { _ in singleWindow }
        singleStrip.dragController.mergeCandidates = { _ in [] }
        let frame = singleWindow.frame
        let singleStart = try point(of: single.tabs[0].id, in: singleStrip)
        singleStrip.dragController.begin(tabID: single.tabs[0].id, screenPoint: singleStart, pointInTab: NSPoint(x: 40, y: 16), onIcon: false, time: 0)
        singleStrip.dragController.move(to: NSPoint(x: singleStart.x + 60, y: singleStart.y - 60), time: 0.1)
        #expect(singleStrip.dragController.session?.floatingWindow == nil)
        singleStrip.dragController.finish(at: NSPoint(x: singleStart.x + 60, y: singleStart.y - 60))
        #expect(singleWindow.frame == frame)
    }

    // MARK: TAB-018 · Merging

    @Test func mergeCandidatesAreTheVisibleStripsFrontToBack() async throws {
        let fixture = try await ChromeFixture.make()
        let first = try await window(fixture, tabs: ["C1"])
        let second = try await window(fixture, tabs: ["C2"])
        let third = try await window(fixture, tabs: ["C3"])
        let source = try await window(fixture, tabs: ["C4"])
        let firstStrip = fixture.makeStrip(first)
        let secondStrip = fixture.makeStrip(second)
        let thirdStrip = fixture.makeStrip(third)
        let sourceStrip = fixture.makeStrip(source)
        let windows = try [firstStrip, secondStrip, thirdStrip, sourceStrip].map { try #require($0.window) }
        defer { for window in windows { window.orderOut(nil) } }
        windows[0].orderFront(nil)
        windows[1].orderFront(nil)
        windows[3].orderFront(nil)
        // The third window is not visible; a hidden strip (tab bar hidden) is no target either.
        windows[2].orderOut(nil)
        let ours: Set<ObjectIdentifier> = [ObjectIdentifier(firstStrip), ObjectIdentifier(secondStrip), ObjectIdentifier(thirdStrip), ObjectIdentifier(sourceStrip)]
        func candidates() -> [TabStripView] {
            TabStripRegistry.mergeCandidates(excluding: windows[3]).filter { ours.contains(ObjectIdentifier($0)) }
        }
        #expect(candidates().map { ObjectIdentifier($0) } == [ObjectIdentifier(secondStrip), ObjectIdentifier(firstStrip)], "front to back, never the dragged window")
        windows[0].orderFront(nil)
        #expect(candidates().first === firstStrip, "the order follows the window order")
        firstStrip.isHidden = true
        #expect(candidates().map { ObjectIdentifier($0) } == [ObjectIdentifier(secondStrip)])
    }

    @Test func draggingASingleTabWindowByItsTabMergesItAndClosesTheWindow() async throws {
        let fixture = try await ChromeFixture.make()
        let target = try await window(fixture, tabs: ["D1", "D2"])
        let source = try await window(fixture, tabs: ["Lone"])
        let moved = try #require(source.activeTab)
        let targetStrip = fixture.makeStrip(target, width: 1_000)
        targetStrip.window?.setFrameOrigin(NSPoint(x: 100, y: 600))
        let sourceStrip = fixture.makeStrip(source, width: 1_000)
        let sourceWindow = try #require(sourceStrip.window)
        sourceStrip.dragController.windowForModel = { model in model === source ? sourceWindow : targetStrip.window }
        sourceStrip.dragController.mergeCandidates = { excluded in
            // The real candidates without the dragged window (it follows the pointer).
            [targetStrip].filter { $0.window !== excluded }
        }
        var reasons: [CloseReason?] = []
        fixture.app.onWindowClosed = { reasons.append($0.closeReason) }
        let controller = sourceStrip.dragController
        let start = try point(of: moved.id, in: sourceStrip)
        controller.begin(tabID: moved.id, screenPoint: start, pointInTab: NSPoint(x: 40, y: 16), onIcon: false, time: 0)
        controller.move(to: NSPoint(x: start.x + 20, y: start.y - 40), time: 0.1)
        #expect(controller.session?.movesSourceWindow == true)
        let over = try point(of: target.tabs[1].id, in: targetStrip)
        controller.move(to: over, time: 0.2)
        #expect(targetStrip.externalGapIndex != nil)
        #expect(sourceWindow.alphaValue == 0, "the dragged window hides over the strip")
        let gap = try #require(targetStrip.externalGapIndex)
        controller.finish(at: over)
        #expect(target.tabs.firstIndex { $0 === moved } == gap)
        #expect(target.activeTab === moved)
        try await eventuallyOnMain("the empty window closes") { !fixture.app.windows.contains { $0 === source } }
        #expect(reasons == [.tabsMovedOut])
        #expect(fixture.app.closedItems.isEmpty, "no reopen-stack entry")
        sourceWindow.alphaValue = 1
    }

    // MARK: TAB-020 · The tab icon

    @Test func theTrashTabShowsAnEmptyOrFullTrash() async throws {
        let fixture = try await ChromeFixture.make()
        let trash = TrashState()
        fixture.dependencies.trashIsEmpty = { _ in trash.isEmpty }
        let window = try await fixture.openWindow(at: .trash)
        for location in [Location.home, .gallery, .thisMac, .network, .libraries] { window.openTab(at: location, activate: false) }
        await fixture.settle()
        let strip = fixture.makeStrip(window)
        let symbols = window.tabs.map { strip.view(for: $0.id)?.iconSymbolName }
        #expect(symbols == ["trash", "house", "photo.on.rectangle", "desktopcomputer", "network", "books.vertical"])
        trash.isEmpty = false
        strip.synchronize()
        #expect(strip.view(for: window.tabs[0].id)?.iconSymbolName == "trash.fill")
        trash.isEmpty = true
        strip.synchronize()
        #expect(strip.view(for: window.tabs[0].id)?.iconSymbolName == "trash")
        #expect(LocationSymbols.symbolOverride(for: .trash, trashIsEmpty: false) == "trash.fill")
        #expect(LocationSymbols.symbolOverride(for: .home, trashIsEmpty: false) == nil)
        // A tag and a search tab show `tag` and `magnifyingglass`; a coloured tag shows its dot.
        let plainTag = window.openTab(at: .tag(TagRef(name: "Plain")), activate: false)
        let redTag = window.openTab(at: .tag(TagRef(name: "Red", color: .red)), activate: false)
        fixture.folders(["Searchable"])
        let search = window.openTab(at: fixture.location("Searchable"), activate: true)
        try await fixture.waitUntilLoaded(search)
        await search.search.search("report", commit: true)
        try await eventuallyOnMain("the search tab") {
            if case .search = search.location { return true }
            return false
        }
        strip.synchronize()
        #expect(strip.view(for: plainTag.id)?.iconSymbolName == "tag")
        #expect(strip.view(for: redTag.id)?.iconSymbolName == nil)
        #expect(strip.view(for: redTag.id)?.icon?.isTemplate == false, "the tag's colour dot")
        #expect(strip.view(for: search.id)?.iconSymbolName == "magnifyingglass")
    }

    @Test func aNotConnectedRestoredTabShowsItsIconWithABadge() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await window(fixture, tabs: ["Local"])
        fixture.folders(["Share"])
        // A restored tab whose volume is not mounted waits as "Not connected" (TAB-070).
        let restored = TabModel(state: TabState(location: fixture.location("Share")), app: fixture.app)
        restored.start(notConnected: ("Share", URL(string: "smb://nas.local/Share")))
        fixture.app.move(restored, to: window, at: 1)
        window.select(window.tabs[0])
        let strip = fixture.makeStrip(window)
        // The badged generic folder icon is drawn without touching the share (TABS-G14).
        try await eventuallyOnMain("the badged icon is drawn") { fixture.icons.placeholderRequests.contains { $0.badges == [.disconnected] } }
        #expect(strip.view(for: restored.id)?.icon === FakeLocationIcons.placeholderImage)
        #expect(!fixture.icons.folderRequests.contains { $0.chromePath == fixture.home + "/Share" }, "no icon I/O on the share")
        #expect(strip.view(for: restored.id)?.presentation.isNotConnected == true)
        try await eventuallyOnMain("the local tab loads its own icon") {
            fixture.icons.folderBadges.contains { $0.url.chromePath == fixture.home + "/Local" && $0.badges.isEmpty }
        }
    }
}

/// The ◀ ▶ buttons and the thin track of an overflowing tab strip follow System Settings ▸
/// Appearance ▸ Show scroll bars (A11Y-G102).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct TabStripOverflowTests {
    private func strip(_ fixture: ChromeFixture, style: NSScroller.Style, center: NotificationCenter) async throws -> (WindowModel, TabStripView, FakeScrollerSource) {
        let source = FakeScrollerSource(style: style)
        fixture.dependencies.scrollerStyle = ScrollerStyleObserver(source: source, notificationCenter: center)
        let names = (1...30).map { "S\($0)" }
        fixture.folders(names)
        let window = try await fixture.openWindow(at: names[0], tabs: Array(names.dropFirst()))
        window.select(window.tabs[0])
        return (window, fixture.makeStrip(window, width: 800), source)
    }

    @Test func alwaysShowsTheButtonsAndATrackWhileOverflowing() async throws {
        let fixture = try await ChromeFixture.make()
        let center = NotificationCenter()
        let (_, strip, _) = try await strip(fixture, style: .legacy, center: center)
        strip.layoutSubtreeIfNeeded()
        #expect(strip.currentLayout?.overflows == true)
        #expect(!strip.scrollBackButton.isHidden && !strip.scrollForwardButton.isHidden)
        #expect(!strip.scrollTrack.isHidden, "a thin track shows the visible part")
        #expect(strip.scrollTrack.thumbFraction < 1)
        let before = strip.scrollTrack.thumbRect.minX
        strip.scrollForwardButton.performClick(nil)
        strip.layoutSubtreeIfNeeded()
        try await eventuallyOnMain("the thumb follows the scroll position") { strip.scrollTrack.thumbRect.minX > before }
    }

    @Test func automaticallyShowsTheButtonsOnOverflowWithoutATrackAndFollowsChanges() async throws {
        let fixture = try await ChromeFixture.make()
        let center = NotificationCenter()
        let (window, strip, source) = try await strip(fixture, style: .overlay, center: center)
        strip.layoutSubtreeIfNeeded()
        #expect(!strip.scrollBackButton.isHidden && !strip.scrollForwardButton.isHidden, "the chevrons show while the tabs overflow (TAB-024)")
        #expect(strip.scrollTrack.isHidden)
        // The system setting changes while the app runs: the strip re-tiles without a relaunch.
        source.style = .legacy
        center.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        try await eventuallyOnMain("the track appears") {
            strip.layoutSubtreeIfNeeded()
            return !strip.scrollTrack.isHidden
        }
        source.style = .overlay
        center.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        try await eventuallyOnMain("the track goes again") {
            strip.layoutSubtreeIfNeeded()
            return strip.scrollTrack.isHidden
        }
        // Without overflow nothing shows, whatever the setting.
        source.style = .legacy
        center.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        for tab in window.tabs.dropFirst(2) { window.closeTab(tab) }
        try await eventuallyOnMain("no overflow") {
            strip.synchronize()
            strip.layoutSubtreeIfNeeded()
            return strip.currentLayout?.overflows == false
        }
        #expect(strip.scrollBackButton.isHidden && strip.scrollForwardButton.isHidden && strip.scrollTrack.isHidden)
    }
}

/// A scripted Trash state.
@MainActor
final class TrashState {
    var isEmpty = true
}

/// A scroller preference that tests change.
@MainActor
final class FakeScrollerSource: ScrollerStyleObserver.Source {
    var style: NSScroller.Style
    var jumps = false

    init(style: NSScroller.Style) {
        self.style = style
    }

    func preferredStyle() -> NSScroller.Style { style }
    func jumpsToClickedSpot() -> Bool { jumps }
}

/// A window that reports the full-screen style without entering full screen.
final class FullScreenStandInWindow: NSWindow {
    var pretendsFullScreen = false

    override var styleMask: NSWindow.StyleMask {
        get { pretendsFullScreen ? super.styleMask.union(.fullScreen) : super.styleMask }
        set { super.styleMask = newValue }
    }
}

/// A window that counts requests to become key.
final class RecordingKeyWindow: NSWindow {
    private(set) var keyRequests = 0

    override func makeKeyAndOrderFront(_ sender: Any?) {
        keyRequests += 1
        super.makeKeyAndOrderFront(sender)
    }
}
