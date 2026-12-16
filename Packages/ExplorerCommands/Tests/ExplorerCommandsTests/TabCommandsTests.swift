import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Tab commands (TAB-002 … TAB-081, NAV-121, D-67).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct TabCommandsTests {
    /// A window with `count` tabs on the standard folders, the last one active.
    private func setup(tabs count: Int) async throws -> (CommandFixture, WindowModel) {
        let fixture = try await CommandFixture.make()
        let folders = ["Documents", "Downloads", "Desktop", "Pictures", "Music", "Movies"]
        let window = try await fixture.openWindow(at: folders[0])
        for index in 1..<count { window.openTab(at: fixture.location(folders[index % folders.count])) }
        fixture.attach(window)
        return (fixture, window)
    }

    private func names(_ window: WindowModel) -> [String] { window.tabs.map { $0.location.folderURL?.lastPathComponent ?? "?" } }

    // MARK: TAB-002, NAV-121

    @Test func newTabOpensTheStartLocationOrTheCurrentFolder() async throws {
        let (fixture, window) = try await setup(tabs: 1)
        await fixture.perform(.tabNew)
        #expect(window.tabs.count == 2)
        #expect(window.activeTab?.location == .home, "Home is the default start location")
        #expect(window.activeTab?.history.back.isEmpty == true)
        try await fixture.set(AppSettings.NewTabOpens.currentFolder, for: AppSettings.Keys.generalNewTabOpens)
        window.select(window.tabs[0])
        await fixture.perform(.tabNew)
        #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Documents")
    }

    /// TAB-002: the new tab gets the keyboard focus in its item list once the window controller
    /// has created its view (a later main-queue turn).
    @Test func newTabFocusesItsItemListOnceTheViewExists() async throws {
        let (fixture, window) = try await setup(tabs: 1)
        let before = Set(window.tabs.map(\.id))
        #expect(await fixture.perform(.tabNew, surface: .keyboard) == .performed)
        let tab = try #require(window.tabs.first { !before.contains($0.id) })
        #expect(tab.browserView == nil, "the view does not exist yet")
        let browser = fixture.attach(tab)
        try await eventuallyOnMain("the item list gets the focus") { browser.calls.contains("focusItemList") }
    }

    @Test func aNewTabThatIsNoLongerActiveTakesNoFocus() async throws {
        let (fixture, window) = try await setup(tabs: 1)
        let first = try #require(window.activeTab)
        await fixture.perform(.tabNew)
        let tab = try #require(window.activeTab)
        window.select(first)
        let browser = fixture.attach(tab)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!browser.calls.contains("focusItemList"))
    }

    @Test func newTabFromTheDockMenuWithoutWindowsOpensAWindow() async throws {
        let fixture = try await CommandFixture.make()
        await fixture.perform(.tabNew, surface: .dockMenu)
        #expect(fixture.app.windows.count == 1)
    }

    // MARK: TAB-004, TAB-010, TAB-011, TAB-080

    @Test func closeTabClosesOneTabAndTheLastClosesTheWindow() async throws {
        let (fixture, window) = try await setup(tabs: 2)
        await fixture.perform(.tabClose)
        #expect(window.tabs.count == 1)
        await fixture.perform(.tabClose)
        #expect(fixture.app.window(withID: window.id) == nil, "⌘W on the last tab closes the window (D-67)")
    }

    @Test func closeOtherTabsKeepsTheClickedTabAndReopensTheBatch() async throws {
        let (fixture, window) = try await setup(tabs: 6)
        let third = window.tabs[2]
        let menu = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .tab, clickedTabID: third.id)
        #expect(await fixture.app.dispatcher.perform(.tabCloseOthers, in: menu) == .performed)
        #expect(window.tabs.count == 1)
        #expect(window.activeTab === third)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.tabReopenClosed, in: fixture.context()) == "Reopen Closed Tab") }
        await fixture.perform(.tabReopenClosed)
        #expect(window.tabs.count == 6, "one ⇧⌘T restores all five")
    }

    @Test func closeTabsToTheRightKeepsTheLeftTabs() async throws {
        let (fixture, window) = try await setup(tabs: 6)
        window.select(window.tabs[4])
        let second = window.tabs[1]
        let menu = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .tab, clickedTabID: second.id)
        await fixture.app.dispatcher.perform(.tabCloseToRight, in: menu)
        #expect(window.tabs.count == 2)
        #expect(window.activeTab === second)
        #expect(!fixture.state(.tabCloseToRight).isEnabled, "disabled on the last tab")
        LocalizationOverride.withLanguage("de") { #expect(CommandCatalog.title(of: .tabCloseToRight) == "Tabs rechts schließen") }
    }

    @Test func closeTabsToTheRightReadsToTheLeftUnderARightToLeftLayout() async throws {
        let (fixture, window) = try await setup(tabs: 3)
        window.select(window.tabs[0])
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.tabCloseToRight, in: fixture.context()) == "Close Tabs to the Right")
        }
        fixture.environment.isRightToLeft = { true }
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.tabCloseToRight, in: fixture.context()) == "Close Tabs to the Left")
        }
        #expect(fixture.state(.tabCloseToRight).isEnabled)
    }

    @Test func disabledStatesOfTheTabMenu() async throws {
        let (fixture, window) = try await setup(tabs: 1)
        #expect(!fixture.state(.tabCloseOthers).isEnabled)
        #expect(!fixture.state(.tabMoveToNewWindow).isEnabled)
        #expect(!fixture.state(.tabNext).isEnabled)
        #expect(!fixture.state(.tabMoveLeft).isEnabled)
        #expect(!fixture.state(.tabMoveRight).isEnabled)
        #expect(!fixture.state(.tabReopenClosed).isEnabled)
        #expect(!fixture.state(.tabMergeAllWindows).isEnabled)
        #expect(fixture.state(.tabDuplicate).isEnabled)
        _ = window
    }

    @Test func reopenClosedReadsWindowWhenAWindowWasClosedLast() async throws {
        let (fixture, window) = try await setup(tabs: 2)
        let second = try await fixture.openWindow(at: "Music")
        fixture.app.closeWindow(second)
        fixture.app.keyWindowID = window.id
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.tabReopenClosed, in: fixture.context()) == "Reopen Closed Window") }
        await fixture.perform(.tabReopenClosed)
        #expect(fixture.app.windows.count == 2)
    }

    // MARK: TAB-009

    @Test func duplicateTabCopiesTheHistoryNextToTheSource() async throws {
        let (fixture, window) = try await setup(tabs: 2)
        let source = window.tabs[0]
        await source.navigate(to: fixture.location("Desktop"))
        let menu = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .tab, clickedTabID: source.id)
        await fixture.app.dispatcher.perform(.tabDuplicate, in: menu)
        #expect(window.tabs.count == 3)
        #expect(window.tabs[1].location == source.location)
        #expect(window.tabs[1].history.back.count == source.history.back.count)
        #expect(window.activeTab === window.tabs[1])
    }

    // MARK: TAB-013, TAB-014

    @Test func nextAndPreviousWrapAround() async throws {
        let (fixture, window) = try await setup(tabs: 4)
        #expect(window.activeIndex == 3)
        await fixture.perform(.tabNext)
        #expect(window.activeIndex == 0)
        await fixture.perform(.tabPrevious)
        #expect(window.activeIndex == 3)
    }

    /// TAB-013: an active inline rename is committed (the item list takes the focus, which ends
    /// the field's editing) before the next or previous tab is shown.
    @Test func switchingTabsCommitsAnActiveRenameFirst() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["Report.txt"], in: "Downloads")
        let window = try await fixture.openWindow(at: "Documents")
        window.openTab(at: fixture.location("Downloads"))
        fixture.attach(window)
        let renaming = try #require(window.activeTab)
        try await fixture.waitUntilLoaded(renaming)
        let browser = try #require(fixture.browser(renaming))
        #expect(renaming.rename.begin(item: fixture.id("Downloads/Report.txt")))
        #expect(renaming.rename.isEditing)
        #expect(await fixture.perform(.tabNext, surface: .keyboard) == .performed)
        #expect(window.activeIndex == 0)
        let focus = try #require(browser.calls.lastIndex(of: "focusItemList"), "the rename field lost the focus to the list")
        #expect(focus > (browser.calls.lastIndex(of: "beginRename") ?? -1))
        // Without a rename nothing is focused in the tab that is left.
        let other = try #require(fixture.browser(window.activeTab))
        let before = other.calls.count
        await fixture.perform(.tabPrevious, surface: .keyboard)
        #expect(!other.calls.dropFirst(before).contains("focusItemList"))
    }

    @Test func tabNumbersSelectAndNineSelectsTheLastTab() async throws {
        let (fixture, window) = try await setup(tabs: 12)
        await fixture.perform(.tabSelect1)
        #expect(window.activeIndex == 0)
        await fixture.perform(.tabSelect9)
        #expect(window.activeIndex == 8)
        try await fixture.set(true, for: AppSettings.Keys.keyboardCommandNineSelectsLastTab)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.tabSelect9, in: fixture.context()) == "Last Tab") }
        LocalizationOverride.withLanguage("de") { #expect(fixture.title(.tabSelect9, in: fixture.context()) == "Letzter Tab") }
        await fixture.perform(.tabSelect9)
        #expect(window.activeIndex == 11)
    }

    /// TAB-014: ⌘ plus a keypad digit selects no tab.
    @Test func keypadDigitsSelectNoTab() async throws {
        let (fixture, window) = try await setup(tabs: 3)
        fixture.environment.isNumericKeypadKeyEvent = { true }
        #expect(!fixture.state(.tabSelect1).isEnabled)
        #expect(await fixture.perform(.tabSelect1, surface: .keyboard) == .unavailable)
        #expect(window.activeIndex == 2)
        #expect(!fixture.fakes.sounds.sounds.contains("beep"), "no alert sound")
        #expect(fixture.app.dispatcher.state(of: .tabSelect1, in: fixture.context(surface: .tabStrip)).isEnabled, "other surfaces are not key presses")
        fixture.environment.isNumericKeypadKeyEvent = { false }
        #expect(await fixture.perform(.tabSelect1, surface: .keyboard) == .performed)
        #expect(window.activeIndex == 0)
    }

    @Test func tabNumbersBeyondTheCountAreDisabled() async throws {
        let (fixture, window) = try await setup(tabs: 3)
        #expect(!fixture.state(.tabSelect5).isEnabled)
        #expect(fixture.state(.tabSelect3).isEnabled)
        await fixture.perform(.tabSelect5)
        #expect(window.activeIndex == 2)
    }

    // MARK: TAB-081

    @Test func moveTabToNewWindowAndMergeAllWindows() async throws {
        let (fixture, window) = try await setup(tabs: 3)
        let moved = window.tabs[1]
        let menu = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .tab, clickedTabID: moved.id)
        await fixture.app.dispatcher.perform(.tabMoveToNewWindow, in: menu)
        #expect(window.tabs.count == 2)
        #expect(fixture.app.windows.count == 2)
        #expect(moved.window !== window, "the same tab object keeps its history")
        let third = try await fixture.openWindow(at: "Music")
        #expect(fixture.app.windows.count == 3)
        fixture.app.keyWindowID = window.id
        #expect(fixture.state(.tabMergeAllWindows).isEnabled)
        await fixture.perform(.tabMergeAllWindows)
        #expect(fixture.app.windows.count == 1)
        #expect(window.tabs.count == 4)
        #expect(Array(names(window).prefix(2)) == ["Documents", "Desktop"], "the key window's tabs first")
        _ = third
    }

    /// TAB-081: the new window of Move Tab to New Window is cascaded 20 pt from the source once
    /// both `NSWindow`s exist; it is disabled with one tab.
    @Test func moveTabToNewWindowCascadesFromTheSource() async throws {
        let (fixture, window) = try await setup(tabs: 3)
        fixture.actions.existingWindows = [window.id]
        let moved = window.tabs[1]
        let menu = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .tab, clickedTabID: moved.id)
        #expect(await fixture.app.dispatcher.perform(.tabMoveToNewWindow, in: menu) == .performed)
        let newWindow = try #require(moved.window)
        #expect(newWindow !== window)
        #expect(fixture.actions.cascades.isEmpty, "the new NSWindow does not exist yet")
        fixture.actions.existingWindows = [window.id, newWindow.id]
        try await eventuallyOnMain("the window is cascaded") { !fixture.actions.cascades.isEmpty }
        #expect(fixture.actions.cascades.first?.window == newWindow.id)
        #expect(fixture.actions.cascades.first?.source == window.id)
        let single = try await fixture.openWindow(at: "Music")
        #expect(!fixture.app.dispatcher.state(of: .tabMoveToNewWindow, in: fixture.context(single)).isEnabled)
    }

    /// The cascaded frame: 20 pt right and down, the source's size, kept on the screen.
    @Test func theCascadedFrameStaysOnTheScreen() {
        let visible = CGRect(x: 0, y: 0, width: 1_000, height: 800)
        let frame = AppKitApplicationActions.cascadedFrame(from: CGRect(x: 100, y: 300, width: 600, height: 400), in: visible)
        #expect(frame == CGRect(x: 120, y: 280, width: 600, height: 400))
        let atEdge = AppKitApplicationActions.cascadedFrame(from: CGRect(x: 390, y: 10, width: 600, height: 400), in: visible)
        #expect(atEdge.minX == 0, "wraps to the left edge")
        #expect(atEdge.maxY == 800, "wraps to the top")
        #expect(AppKitApplicationActions.framesMatch(frame, frame.offsetBy(dx: 0.4, dy: -0.4)), "backing alignment")
        #expect(!AppKitApplicationActions.framesMatch(frame, frame.offsetBy(dx: 20, dy: 0)))
    }

    /// TAB-081: the production cascade waits for both `NSWindow`s, places the moved window 20 pt
    /// from the source once, and leaves a window alone that the window controller already
    /// cascaded (no second frame change, which would be recorded as a user move).
    @Test func theAppKitCascadePlacesTheMovedWindowOnce() throws {
        _ = NSApplication.shared
        let sourceID = UUID()
        let movedID = UUID()
        let source = CountingWindow(contentRect: CGRect(x: 100, y: 300, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        source.isReleasedWhenClosed = false
        source.identifier = AppKitApplicationActions.windowIdentifier(for: sourceID)
        defer { source.close() }
        let actions = AppKitApplicationActions()
        #expect(!actions.cascade(windowID: movedID, from: sourceID), "the moved window does not exist yet")
        let moved = CountingWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        moved.isReleasedWhenClosed = false
        moved.identifier = AppKitApplicationActions.windowIdentifier(for: movedID)
        defer { moved.close() }
        let calls = moved.setFrameCalls
        #expect(actions.cascade(windowID: movedID, from: sourceID))
        let visible = (source.screen ?? NSScreen.screens.first)?.visibleFrame ?? source.frame
        let expected = AppKitApplicationActions.cascadedFrame(from: source.frame, in: visible)
        #expect(AppKitApplicationActions.framesMatch(moved.frame, expected))
        #expect(moved.setFrameCalls == calls + 1)
        #expect(actions.cascade(windowID: movedID, from: sourceID))
        #expect(moved.setFrameCalls == calls + 1, "an already cascaded window is not placed again")
    }

    /// TAB-081: the window order helper an app with its own window registry uses lists the
    /// windows front to back and leaves out ids without a window.
    @Test func frontToBackFollowsTheWindowOrder() throws {
        _ = NSApplication.shared
        func offscreenWindow() -> NSWindow {
            let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 120, height: 80), styleMask: [.borderless], backing: .buffered,
                                  defer: false)
            window.isReleasedWhenClosed = false
            return window
        }
        let back = offscreenWindow()
        let front = offscreenWindow()
        defer {
            for window in [back, front] {
                window.orderOut(nil)
                window.close()
            }
        }
        back.orderFront(nil)
        front.orderFront(nil)
        let backID = UUID()
        let frontID = UUID()
        let missingID = UUID()
        let windows = [backID: back, frontID: front]
        #expect(AppKitApplicationActions.frontToBackWindowIDs(of: [backID, missingID, frontID]) { windows[$0] } == [frontID, backID])
        back.orderFront(nil)
        #expect(AppKitApplicationActions.frontToBackWindowIDs(of: [backID, frontID]) { windows[$0] } == [backID, frontID])
    }

    /// TAB-081: with windows of 2, 3 and 1 tabs, Merge All Windows keeps the key window's tabs
    /// first, then the other windows' tabs in front-to-back order.
    @Test func mergeAllWindowsFollowsTheWindowOrder() async throws {
        let (fixture, key) = try await setup(tabs: 2)
        let back = try await fixture.openWindow(at: "Pictures")
        back.openTab(at: fixture.location("Music"))
        back.openTab(at: fixture.location("Movies"))
        let front = try await fixture.openWindow(at: "Library")
        fixture.app.keyWindowID = key.id
        fixture.actions.frontToBack = [key.id, front.id, back.id]
        #expect(await fixture.perform(.tabMergeAllWindows) == .performed)
        #expect(fixture.app.windows.count == 1)
        #expect(names(key) == ["Documents", "Downloads", "Library", "Pictures", "Music", "Movies"])
        LocalizationOverride.withLanguage("en") { #expect(CommandCatalog.title(of: .tabMergeAllWindows) == "Merge All Windows") }
        LocalizationOverride.withLanguage("de") { #expect(CommandCatalog.title(of: .tabMergeAllWindows) == "Alle Fenster zusammenführen") }
    }
}

/// A window that counts its frame changes.
final class CountingWindow: NSWindow {
    private(set) var setFrameCalls = 0

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        setFrameCalls += 1
        super.setFrame(frameRect, display: flag)
    }
}
