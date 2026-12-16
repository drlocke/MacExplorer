import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Tab strip criteria of the second acceptance round: the `+` and close tooltips with their
/// effective shortcuts (TAB-002, TAB-004), middle-button presses that end on another tab
/// (TAB-004), the cached icons of restored tabs (TABS-G14), Show Borders on the close button
/// (A11Y-G091), ⌃-click menus (A11Y-G113) and display changes during a drag (TABS-G4).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct TabStripRoundTwoTests {
    private func window(_ fixture: ChromeFixture, tabs names: [String]) async throws -> WindowModel {
        fixture.folders(names)
        return try await fixture.openWindow(at: names[0], tabs: Array(names.dropFirst()))
    }

    // MARK: TAB-002 · The + button

    @Test func theNewTabTooltipNamesItsShortcutInBothLanguagesAndFollowsARebinding() async throws {
        let fixture = try await ChromeFixture.make()
        let model = try await window(fixture, tabs: ["Plus"])
        let strip = fixture.makeStrip(model)
        LocalizationOverride.withLanguage("en") { strip.synchronize() }
        #expect(strip.newTabButton.toolTip == "New Tab (⌘T)")
        LocalizationOverride.withLanguage("de") { strip.synchronize() }
        #expect(strip.newTabButton.toolTip == "Neuer Tab (⌘T)")
        // Settings ▸ Keyboard rebinds New Tab: the tooltip shows the new chord.
        fixture.app.keyBindings.assign([KeyShortcut(KeyChord("y", [.command, .option]))], to: .tabNew)
        let display = try #require(fixture.app.keyBindings.effectiveShortcut(for: .tabNew)?.displayString)
        #expect(display != "⌘T")
        LocalizationOverride.withLanguage("en") { strip.synchronize() }
        #expect(strip.newTabButton.toolTip == "New Tab (\(display))")
        #expect(strip.newTabButton.toolTip?.contains("⌘T") == false)
    }

    // MARK: TAB-004 · Closing

    @Test func theCloseButtonTooltipNamesCloseTabWithItsShortcut() async throws {
        let fixture = try await ChromeFixture.make()
        let model = try await window(fixture, tabs: ["Close1", "Close2"])
        let strip = fixture.makeStrip(model)
        let view = try #require(strip.view(for: model.tabs[0].id))
        LocalizationOverride.withLanguage("en") { strip.synchronize() }
        #expect(view.closeButton.toolTip == "Close Tab (⌘W)")
        LocalizationOverride.withLanguage("de") { strip.synchronize() }
        #expect(view.closeButton.toolTip == "Tab schließen (⌘W)")
    }

    @Test func aMiddlePressReleasedOnAnotherTabClosesNothing() async throws {
        let fixture = try await ChromeFixture.make()
        let model = try await window(fixture, tabs: ["MidA", "MidB", "MidC"])
        let strip = fixture.makeStrip(model)
        let host = try #require(strip.window)
        let first = try #require(strip.view(for: model.tabs[0].id))
        let second = try #require(strip.view(for: model.tabs[1].id))
        // Pressed on A, released over B: whichever tab view AppKit hands the release to, no tab
        // closes.
        first.otherMouseDown(with: Events.middle(.otherMouseDown, at: Events.center(of: first), in: host))
        first.otherMouseUp(with: Events.middle(.otherMouseUp, at: Events.center(of: second), in: host))
        first.otherMouseDown(with: Events.middle(.otherMouseDown, at: Events.center(of: first), in: host))
        second.otherMouseUp(with: Events.middle(.otherMouseUp, at: Events.center(of: second), in: host))
        await fixture.settle()
        #expect(model.tabs.count == 3)
        // A release without a press on a tab closes nothing either.
        second.otherMouseUp(with: Events.middle(.otherMouseUp, at: Events.center(of: second), in: host))
        await fixture.settle()
        #expect(model.tabs.count == 3)
        // Pressed and released on the same tab: it closes.
        let closing = model.tabs[1].id
        second.otherMouseDown(with: Events.middle(.otherMouseDown, at: Events.center(of: second), in: host))
        second.otherMouseUp(with: Events.middle(.otherMouseUp, at: Events.center(of: second), in: host))
        try await eventuallyOnMain("the pressed tab closes") { model.tabs.count == 2 }
        #expect(!model.tabs.contains { $0.id == closing })
        #expect(fixture.log.last(.tabClose)?.clickedTabID == closing)
    }

    // MARK: TABS-G14 · Restored background tabs

    @Test func restoredBackgroundTabsShowTheirCachedIconWithoutFileAccess() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Shown", "Background"])
        // Restore validates the folders on disk (a missing one falls back to its ancestor).
        for name in ["Shown", "Background"] {
            try FileManager.default.createDirectory(atPath: fixture.home + "/" + name, withIntermediateDirectories: true)
        }
        // A session with a shown tab and a background tab (cached title and icon).
        let shown = TabState(location: fixture.location("Shown"))
        var background = TabState(location: fixture.location("Background"))
        background.cachedTitle = "Background"
        background.cachedIcon = TabStripView.cachedPathIconPrefix + fixture.home + "/Background"
        fixture.app.stores.session.setWindows([WindowState(tabs: [shown, background], selectedTabID: shown.id, zOrder: 0)])
        fixture.app.stores.session.flushSynchronously()
        let restored = await ModelTestHarness.makeApp(fakes: fixture.fakes, storeDirectory: fixture.temp.url("store"))
        defer { restored.tearDown() }
        _ = await restored.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1.0")
        let model = try #require(restored.windows.first)
        let backgroundTab = try #require(model.tabs.first { $0.id == background.id })
        #expect(!backgroundTab.hasStarted, "a restored background tab waits until it is activated")
        let strip = TabStripView(windowModel: model, dependencies: fixture.dependencies)
        strip.leadingInset = 80
        fixture.host(strip, size: NSSize(width: 900, height: 40))
        strip.synchronize()
        await fixture.settle()
        let requested = Set(fixture.icons.folderRequests.map(\.chromePath))
        #expect(!requested.contains(fixture.home + "/Background"), "no icon I/O for a tab that has not started")
        #expect(strip.view(for: backgroundTab.id)?.icon === FakeLocationIcons.placeholderImage, "the cached icon shows in the first frame")
        #expect(fixture.icons.placeholderRequests.contains { $0.badges.isEmpty })
        #expect(strip.view(for: backgroundTab.id)?.presentation.title.name == "Background", "the cached title")
        try await eventuallyOnMain("the shown tab loads its own icon") {
            fixture.icons.folderRequests.contains { $0.chromePath == fixture.home + "/Shown" }
        }
        // Activating the background tab starts it; then its own icon loads.
        model.select(backgroundTab)
        try await eventuallyOnMain("the activated tab starts and loads its own icon") {
            strip.synchronize()
            return backgroundTab.hasStarted && fixture.icons.folderRequests.contains { $0.chromePath == fixture.home + "/Background" }
        }
    }

    // MARK: A11Y-G091 · Show Borders

    @Test func theTabCloseButtonDrawsABorderWithShowBorders() async throws {
        let fixture = try await ChromeFixture.make()
        let model = try await window(fixture, tabs: ["Border1", "Border2"])
        let strip = fixture.makeStrip(model)
        let view = try #require(strip.view(for: model.tabs[0].id))
        #expect(!view.closeButton.showsBorder)
        fixture.accessibility.change { $0.showBorders = true }
        try await eventuallyOnMain("the close button follows Show Borders") { view.closeButton.showsBorder }
        #expect(strip.newTabButton.showsBorder)
        // A tab created later gets the border too.
        fixture.folders(["Border3"])
        let added = model.openTab(at: fixture.location("Border3"), activate: false)
        strip.synchronize()
        try await eventuallyOnMain("a new tab's close button has the border") { strip.view(for: added.id)?.closeButton.showsBorder == true }
        fixture.accessibility.change { $0.showBorders = false }
        try await eventuallyOnMain("the border goes away") { !view.closeButton.showsBorder }
    }

    // MARK: A11Y-G113 · ⌃-click

    @Test func controlClickOnATabOpensItsMenuWithoutSelectingIt() async throws {
        let fixture = try await ChromeFixture.make()
        let model = try await window(fixture, tabs: ["Ctrl1", "Ctrl2"])
        model.select(model.tabs[0])
        let strip = fixture.makeStrip(model)
        let host = try #require(strip.window)
        let second = try #require(strip.view(for: model.tabs[1].id))
        let menus = fixture.popper.menus.count
        #expect(second.menu(for: Events.mouse(.leftMouseDown, at: Events.center(of: second), in: host, modifiers: .control)) == nil,
                "no AppKit menu: the ⌃-click arrives as a mouse-down")
        second.mouseDown(with: Events.mouse(.leftMouseDown, at: Events.center(of: second), in: host, modifiers: .control))
        #expect(fixture.popper.menus.count == menus + 1, "the tab's context menu opens")
        let menu = try #require(fixture.popper.lastMenu)
        #expect(!menu.items.isEmpty)
        #expect(model.activeTabID == model.tabs[0].id, "⌃-click does not activate the tab")
    }

    // MARK: TABS-G4 · Display changes

    @Test func aDisplayChangeEndsAReorderAndRecomputesFrozenWidths() async throws {
        let fixture = try await ChromeFixture.make()
        let model = try await window(fixture, tabs: ["D1", "D2", "D3"])
        let controller = fixture.makeController(model)
        let strip = controller.tabStrip
        // The strip keeps the width the window's own layout gives it (setting another width
        // would be undone by the next layout pass, which also ends a freeze).
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let width = strip.frame.width
        try #require(width > 0)
        // A pointer close series froze the widths.
        strip.isPointerInside = true
        strip.closeByPointer(model.tabs[2].id, closesOthers: false)
        try await eventuallyOnMain { model.tabs.count == 2 }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        #expect(strip.frame.width == width, "the window layout kept the strip's width")
        #expect(strip.frozenTabWidth != nil)
        // A reorder is in progress.
        let first = model.tabs[0].id
        let view = try #require(strip.view(for: first))
        let host = try #require(strip.window)
        let start = host.convertPoint(toScreen: Events.center(of: view))
        strip.dragController.begin(tabID: first, screenPoint: start, pointInTab: NSPoint(x: 20, y: 10), onIcon: false, time: 0)
        strip.dragController.move(to: NSPoint(x: start.x + 60, y: start.y), time: 0.1)
        #expect(strip.dragController.session?.phase == .reordering)
        #expect(strip.reorderState != nil)
        controller.displayConfigurationChanged()
        #expect(strip.dragController.session == nil, "the drag ended")
        #expect(strip.reorderState == nil)
        #expect(model.tabs.count == 2, "the tab stays in its window")
        #expect(strip.frozenTabWidth == nil, "widths are recomputed without a resize")
    }

    /// A tab torn out over another window's strip (the merge gap open, the floating window
    /// hidden) whose display disappears: the drag ends where it is — the floating window is
    /// opaque again, clamped onto the remaining display and made key, the gap closes and the
    /// tab is not merged into the strip it hovered.
    @Test func aDisplayChangeEndsATearOutOnARemainingScreen() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.screens.screens = FakeScreens.sideBySide
        let source = try await window(fixture, tabs: ["S1", "S2", "S3"])
        let controller = fixture.makeController(source)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let strip = controller.tabStrip
        fixture.folders(["G1", "G2"])
        let target = try await fixture.openWindow(at: "G1", tabs: ["G2"])
        let targetStrip = fixture.makeStrip(target, width: 1000)
        targetStrip.window?.setFrameOrigin(NSPoint(x: 100, y: 600))
        let floating = RecordingFloatingWindow()
        strip.dragController.windowForModel = { model in
            if model === source { return controller.window }
            if model === target { return targetStrip.window }
            return floating
        }
        strip.dragController.mergeCandidates = { _ in [targetStrip] }
        let moved = source.tabs[1]
        let view = try #require(strip.view(for: moved.id))
        let host = try #require(strip.window)
        let start = host.convertPoint(toScreen: Events.center(of: view))
        let drag = strip.dragController
        drag.begin(tabID: moved.id, screenPoint: start, pointInTab: NSPoint(x: 40, y: 16), onIcon: false, time: 0)
        drag.move(to: NSPoint(x: start.x + 10, y: start.y - 120), time: 0.1)
        #expect(drag.session?.phase == .detached)
        #expect(drag.session?.floatingWindow === floating)
        // Over the other window's strip: the gap opens and the floating window hides.
        let targetTab = try #require(targetStrip.view(for: target.tabs[1].id))
        let targetHost = try #require(targetStrip.window)
        let over = targetHost.convertPoint(toScreen: Events.center(of: targetTab))
        drag.move(to: over, time: 0.2)
        #expect(targetStrip.externalGapIndex != nil)
        #expect(floating.alphaValue == 0)
        // The floating window is on display B when B is unplugged.
        floating.setFrame(NSRect(x: 2_000, y: 300, width: 600, height: 400), display: false)
        fixture.screens.screens = [FakeScreens.sideBySide[0]]
        let keyRequests = floating.makeKeyCount
        controller.displayConfigurationChanged()
        #expect(drag.session == nil, "the drag ended")
        #expect(floating.alphaValue == 1, "the floating window shows again")
        #expect(targetStrip.externalGapIndex == nil, "the merge gap closed")
        #expect(!target.tabs.contains { $0 === moved }, "the tab was not merged")
        #expect(!source.tabs.contains { $0 === moved }, "the tab stays torn out")
        #expect(moved.window !== nil && moved.window !== target && moved.window !== source)
        let minSize = WindowPlacer.Size(width: floating.minSize.width, height: floating.minSize.height)
        #expect(WindowPlacer.satisfiesInvariant(WindowPlacer.Rect(floating.frame), screens: fixture.screens.screens, minSize: minSize),
                "clamped onto the remaining display: \(floating.frame)")
        #expect(floating.frame.minX < 1_440, "moved back from display B")
        #expect(floating.makeKeyCount == keyRequests + 1, "the floating window is made key")
        // A later display change does nothing more.
        controller.displayConfigurationChanged()
        #expect(floating.makeKeyCount == keyRequests + 1)
        floating.close()
    }

    // MARK: TABS-G8 · Displays sharing one Space

    /// The release clamp of a tear-out follows "Displays have separate Spaces": with shared
    /// Spaces a floating window that straddles the displays stays where it was dropped when its
    /// title band is on screen across them; with separate Spaces it is pulled onto one display.
    @Test(arguments: [false, true])
    func aTornOutWindowReleasedAcrossDisplaysFollowsTheSpacesSetting(separateSpaces: Bool) async throws {
        let fixture = try await ChromeFixture.make()
        fixture.screens.screens = FakeScreens.sideBySide
        fixture.screens.screensHaveSeparateSpaces = separateSpaces
        let source = try await window(fixture, tabs: ["W1", "W2"])
        let strip = fixture.makeStrip(source)
        let floating = RecordingFloatingWindow()
        strip.dragController.windowForModel = { model in model === source ? strip.window : floating }
        strip.dragController.mergeCandidates = { _ in [] }
        let moved = source.tabs[1]
        let view = try #require(strip.view(for: moved.id))
        let host = try #require(strip.window)
        let start = host.convertPoint(toScreen: Events.center(of: view))
        let drag = strip.dragController
        drag.begin(tabID: moved.id, screenPoint: start, pointInTab: NSPoint(x: 40, y: 16), onIcon: false, time: 0)
        drag.move(to: NSPoint(x: start.x + 10, y: start.y - 120), time: 0.1)
        #expect(drag.session?.phase == .detached)
        // A 4 400-pt window across both displays: 1 440 pt of its band on each, less than the
        // third one display needs, 2 880 pt across both.
        let straddling = NSRect(x: -760, y: 200, width: 4_400, height: 600)
        floating.setFrame(straddling, display: false)
        drag.finish(at: NSPoint(x: 1_440, y: 750))
        #expect(drag.session == nil)
        #expect(floating.alphaValue == 1)
        let minSize = WindowPlacer.Size(width: floating.minSize.width, height: floating.minSize.height)
        if separateSpaces {
            #expect(floating.frame != straddling, "pulled onto one display")
            #expect(WindowPlacer.satisfiesInvariant(WindowPlacer.Rect(floating.frame), screens: fixture.screens.screens, minSize: minSize))
        } else {
            #expect(floating.frame == straddling, "kept across the displays")
            #expect(WindowPlacer.satisfiesInvariant(WindowPlacer.Rect(floating.frame), screens: fixture.screens.screens, minSize: minSize,
                                                    screensHaveSeparateSpaces: false))
        }
        floating.close()
    }
}
