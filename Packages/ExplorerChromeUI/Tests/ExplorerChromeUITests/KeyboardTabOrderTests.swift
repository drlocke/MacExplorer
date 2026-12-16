import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The ⇥ order of a browser window (A11Y-G047, A11Y-G133): only ⇥ / ⇧⇥ key events reach the
/// window, in both Keyboard navigation modes. 30 × ⇥ from the item list visit the regions in the
/// specified order and come back, ⇧⇥ goes back exactly, no region keeps the focus (the command
/// bar is one stop), and a hidden pane leaves the loop without breaking it.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct KeyboardTabOrderTests {
    /// A window with two tabs, its panes, the status bar and an item-list stand-in, focus in the
    /// list.
    private func window(_ fixture: ChromeFixture, keyboardNavigation: Bool, rightPane: AppSettings.RightPane = .none,
                        content: (any NSViewController & BrowserViewControlling)? = nil)
        async throws -> (WindowModel, ExplorerWindowController, NSWindow) {
        fixture.installPaneHandlers()
        fixture.accessibility.change { $0.fullKeyboardAccessEnabled = keyboardNavigation }
        if !fixture.app.settings[AppSettings.Keys.viewShowStatusBar] { try await fixture.set(true, for: AppSettings.Keys.viewShowStatusBar) }
        try await fixture.set(rightPane, for: AppSettings.Keys.uiRightPane)
        let (window, controller) = try await fixture.paneWindow(at: "Documents", tabs: ["Music"])
        let list = content ?? ListStandInViewController()
        controller.contentProvider = { _ in list }
        window.activeTab?.browserView = list
        controller.panes.visibilityChanged()
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.layoutChrome()
        let nsWindow = try #require(controller.window)
        list.focusItemList()
        try #require(controller.currentTabStopName == "content")
        return (window, controller, nsWindow)
    }

    /// Delivers a ⇥ (or ⇧⇥) key-down the way the window's `sendEvent` does: the window's ⇥
    /// order takes it while a browser view has the focus, else the first responder gets it
    /// (field editors end editing and move on). The test windows are never key, so AppKit's own
    /// keyboard-interface handling of key windows does not run.
    private func pressTab(in window: NSWindow, backwards: Bool = false) {
        let event = Events.key(ChromeKeyCode.tab, characters: backwards ? "\u{19}" : "\t", modifiers: backwards ? .shift : [], window: window)
        if let explorerWindow = window as? ExplorerWindow, explorerWindow.handlesTabKey(event) { return }
        if window.performKeyEquivalent(with: event) { return }
        window.firstResponder?.keyDown(with: event)
    }

    /// Presses ⇥ (or ⇧⇥) through the window until the focus is back where it started (at most
    /// `limit` presses); returns the visited stops, the start first.
    private func cycle(_ controller: ExplorerWindowController, in window: NSWindow, backwards: Bool, limit: Int = 30) -> [String] {
        let start = controller.currentTabStopName ?? "none"
        var visited = [start]
        for _ in 0..<limit {
            pressTab(in: window, backwards: backwards)
            let current = controller.currentTabStopName ?? "none"
            visited.append(current)
            if current == start { break }
        }
        return visited
    }

    @Test func withoutKeyboardNavigationTabVisitsTheAddressTheSearchTheNavigationPaneAndTheContent() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, nsWindow) = try await window(fixture, keyboardNavigation: false)
        let forward = cycle(controller, in: nsWindow, backwards: false)
        #expect(forward == ["content", "addressBar", "searchField", "navigationPane", "content"], "\(forward)")
        let backward = cycle(controller, in: nsWindow, backwards: true)
        #expect(backward == Array(forward.reversed()), "⇧⇥ goes back exactly: \(backward)")
        // The address bar is its edit field in this mode.
        pressTab(in: nsWindow)
        #expect(controller.navigationBar.addressBar.isEditing)
    }

    @Test func withKeyboardNavigationTabVisitsEveryRegionInTheSpecifiedOrder() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, nsWindow) = try await window(fixture, keyboardNavigation: true, rightPane: .details)
        let forward = cycle(controller, in: nsWindow, backwards: false)
        #expect(forward.first == "content" && forward.last == "content", "30 × ⇥ come back to the item list: \(forward)")
        // Every region is reached, each the number of times it has stops.
        let visited = Array(forward.dropFirst().dropLast())
        for stop in ["rightPane", "statusBar.layout", "tab", "newTab", "up", "refresh", "addressBar", "searchField", "commandBar", "navigationPane"] {
            #expect(visited.filter { $0 == stop }.count == 1, "\(stop) is one stop: \(forward)")
        }
        #expect(!visited.contains("back"), "a disabled button is no stop")
        // In the order of A11Y-G047, starting after the content view.
        let order = ["rightPane", "statusBar", "tab", "newTab", "back", "forward", "up", "refresh", "addressBar", "naturalLanguage", "searchField",
                     "commandBar", "scopeBar", "navigationPane"]
        let ranks = visited.map { name in order.firstIndex { name == $0 || name.hasPrefix($0 + ".") } ?? -1 }
        #expect(!ranks.contains(-1), "\(visited)")
        #expect(ranks == ranks.sorted(), "the specified order: \(visited)")
        let backward = cycle(controller, in: nsWindow, backwards: true)
        #expect(backward == Array(forward.reversed()), "⇧⇥ goes back exactly: \(backward) vs \(forward)")
    }

    /// The item list's key bindings give ⇥ the browser-scope binding of Move Focus to Next Pane
    /// (Appendix A): the window takes plain ⇥ first, so ⇥ visits the stops instead of jumping by
    /// areas like F6; a user binding of ⇥ to another command still wins.
    @Test func theWindowTakesTabBeforeTheBrowserViewsBindings() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, nsWindow) = try await window(fixture, keyboardNavigation: false)
        let explorerWindow = try #require(controller.explorerWindow)
        let tab = Events.key(ChromeKeyCode.tab, characters: "\t", window: nsWindow)
        #expect(fixture.app.keyBindings.command(for: try #require(KeyChord(keyEvent: tab)), focus: .itemList) == .windowFocusNextArea,
                "the catalog binds ⇥ to Move Focus to Next Pane in the browser views")
        #expect(explorerWindow.handlesTabKey(tab))
        #expect(controller.currentTabStopName == "addressBar", "the next ⇥ stop, not the next F6 area")
        // A text field keeps ⇥.
        #expect(!explorerWindow.handlesTabKey(tab))
        // Another binding of ⇥ wins.
        controller.focus(stop: .content)
        let chord = try #require(KeyChord(keyEvent: tab))
        fixture.app.keyBindings.assign([KeyShortcut(chord, scope: .browser)], to: .viewRefresh, replacing: [.windowFocusNextArea])
        try await eventuallyOnMain("the rebinding applies") { fixture.app.keyBindings.command(for: chord, focus: .itemList) == .viewRefresh }
        #expect(!explorerWindow.handlesTabKey(tab), "⇥ goes to the user's command")
        #expect(controller.currentTabStopName == "content")
    }

    @Test func theCommandBarIsOneStopAndNeverKeepsTheFocus() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, nsWindow) = try await window(fixture, keyboardNavigation: true)
        controller.focus(stop: .commandBar)
        #expect(controller.currentTabStopName == "commandBar")
        pressTab(in: nsWindow)
        #expect(controller.currentTabStopName == "navigationPane", "⇥ leaves the bar after one stop")
        controller.focus(stop: .commandBar)
        pressTab(in: nsWindow, backwards: true)
        #expect(controller.currentTabStopName == "searchField", "⇧⇥ leaves the bar backwards")
        // Without Keyboard navigation the bar is an F6 stop only: ⇥ and ⇧⇥ leave it too.
        fixture.accessibility.change { $0.fullKeyboardAccessEnabled = false }
        controller.focus(stop: .commandBar)
        #expect(controller.currentFocusStop == .commandBar, "F6 reaches it in every mode")
        pressTab(in: nsWindow, backwards: true)
        #expect(controller.currentTabStopName == "searchField")
        controller.focus(stop: .commandBar)
        pressTab(in: nsWindow)
        #expect(controller.currentTabStopName == "navigationPane")
    }

    @Test func aHiddenNavigationPaneLeavesTheLoopWithoutBreakingIt() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, nsWindow) = try await window(fixture, keyboardNavigation: false)
        try await fixture.set(false, for: AppSettings.Keys.uiNavigationPaneVisible)
        controller.panes.visibilityChanged()
        controller.currentContentViewController.view.window?.makeFirstResponder(controller.currentContentViewController.view)
        let forward = cycle(controller, in: nsWindow, backwards: false)
        #expect(forward == ["content", "addressBar", "searchField", "content"], "\(forward)")
        let backward = cycle(controller, in: nsWindow, backwards: true)
        #expect(backward == Array(forward.reversed()))
    }

    @Test func tabFromTheNavigationPaneAndTheStatusBarFollowsTheOrder() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, nsWindow) = try await window(fixture, keyboardNavigation: false)
        // The tree forwards ⇥ to the window's order (it used to jump like F6).
        #expect(controller.panes.navigationPane.focusTree())
        #expect(controller.panes.navigationPane.handleKeyDown(Events.key(ChromeKeyCode.tab, characters: "\t", window: nsWindow)))
        #expect(controller.currentTabStopName == "content")
        #expect(controller.panes.navigationPane.focusTree())
        #expect(controller.panes.navigationPane.handleKeyDown(Events.key(ChromeKeyCode.tab, characters: "\u{19}", modifiers: .shift, window: nsWindow)))
        #expect(controller.currentTabStopName == "searchField")
        // The status bar (an F6 stop) hands ⇥ on to the next stop after it.
        controller.focus(stop: .statusBar)
        #expect(controller.currentFocusStop == .statusBar)
        controller.panes.statusBar.keyDown(with: Events.key(ChromeKeyCode.tab, characters: "\t", window: nsWindow))
        #expect(controller.currentTabStopName == "addressBar", "⇥ wraps around to the first stop")
        controller.focus(stop: .statusBar)
        controller.panes.statusBar.keyDown(with: Events.key(ChromeKeyCode.tab, characters: "\u{19}", modifiers: .shift, window: nsWindow))
        #expect(controller.currentTabStopName == "content")
    }
    // MARK: The content area's own key views (A11Y-G133, help rows K13 and K15)

    /// A Details layout stand-in: an info bar button, the column headers and the rows, chained
    /// like the browser view chains them.
    private func detailsWindow(_ fixture: ChromeFixture, keyboardNavigation: Bool) async throws
        -> (ExplorerWindowController, NSWindow, DetailsStandInViewController) {
        let details = DetailsStandInViewController(environment: fixture.environment)
        let (_, controller, nsWindow) = try await window(fixture, keyboardNavigation: keyboardNavigation, rightPane: .details, content: details)
        controller.updateKeyViewLoop()
        return (controller, nsWindow, details)
    }

    /// The content area's view that has the focus: "info", "header", "rows" or the stop's name.
    private func focusedPart(_ controller: ExplorerWindowController, _ details: DetailsStandInViewController, in window: NSWindow) -> String {
        switch window.firstResponder {
        case let view as NSView where view === details.infoButton: "info"
        case let view as NSView where view === details.header: "header"
        case let view as NSView where view === details.rows: "rows"
        default: controller.currentTabStopName ?? "none"
        }
    }

    @Test func withKeyboardNavigationShiftTabFromTheRowsReachesTheColumnHeadersAndTabReturns() async throws {
        let fixture = try await ChromeFixture.make()
        let (controller, nsWindow, details) = try await detailsWindow(fixture, keyboardNavigation: true)
        #expect(controller.contentKeyViews.map { $0 === details.infoButton ? "info" : $0 === details.header ? "header" : $0 === details.rows ? "rows" : "other" }
                == ["info", "header", "rows"])
        details.focusItemList()
        #expect(focusedPart(controller, details, in: nsWindow) == "rows")
        // ⇧⇥ from the rows: the column headers, then the info bar's button, then the area before.
        pressTab(in: nsWindow, backwards: true)
        #expect(focusedPart(controller, details, in: nsWindow) == "header", "⇧⇥ from the rows focuses the column headers (K13, K15)")
        pressTab(in: nsWindow)
        #expect(focusedPart(controller, details, in: nsWindow) == "rows", "⇥ from the headers returns to the rows")
        #expect(details.focusItemListCount >= 2, "the rows are focused like F6 focuses them (with their keyboard focus shown)")
        pressTab(in: nsWindow, backwards: true)
        pressTab(in: nsWindow, backwards: true)
        #expect(focusedPart(controller, details, in: nsWindow) == "info")
        pressTab(in: nsWindow, backwards: true)
        #expect(controller.currentTabStopName == "navigationPane", "⇧⇥ leaves the content area backwards")
        // ⇥ enters the content area at its first key view and leaves it after the rows.
        pressTab(in: nsWindow)
        #expect(focusedPart(controller, details, in: nsWindow) == "info")
        pressTab(in: nsWindow)
        #expect(focusedPart(controller, details, in: nsWindow) == "header")
        pressTab(in: nsWindow)
        #expect(focusedPart(controller, details, in: nsWindow) == "rows")
        pressTab(in: nsWindow)
        #expect(controller.currentTabStopName == "rightPane", "⇥ from the rows leaves for the details pane")
        // ⇧⇥ from the next area enters the content area at the rows.
        pressTab(in: nsWindow, backwards: true)
        #expect(focusedPart(controller, details, in: nsWindow) == "rows")
    }

    @Test func withKeyboardNavigationTheWholeLoopVisitsTheHeadersAndShiftTabReversesIt() async throws {
        let fixture = try await ChromeFixture.make()
        let (controller, nsWindow, details) = try await detailsWindow(fixture, keyboardNavigation: true)
        details.focusItemList()
        func cycleParts(backwards: Bool) -> [String] {
            let start = focusedPart(controller, details, in: nsWindow)
            var visited = [start]
            for _ in 0..<40 {
                pressTab(in: nsWindow, backwards: backwards)
                let current = focusedPart(controller, details, in: nsWindow)
                visited.append(current)
                if current == start { break }
            }
            return visited
        }
        let forward = cycleParts(backwards: false)
        #expect(forward.first == "rows" && forward.last == "rows", "the loop comes back to the rows: \(forward)")
        for part in ["info", "header", "rightPane", "addressBar", "searchField", "commandBar", "navigationPane"] {
            #expect(forward.filter { $0 == part }.count == 1, "\(part) is visited once: \(forward)")
        }
        let header = try #require(forward.firstIndex(of: "header"))
        let info = try #require(forward.firstIndex(of: "info"))
        let pane = try #require(forward.firstIndex(of: "navigationPane"))
        #expect(pane < info && info < header, "navigation pane, info bar, headers, rows: \(forward)")
        let backward = cycleParts(backwards: true)
        #expect(backward == Array(forward.reversed()), "⇧⇥ goes back exactly: \(backward) vs \(forward)")
    }

    @Test func withoutKeyboardNavigationTheContentAreaStaysOneStop() async throws {
        let fixture = try await ChromeFixture.make()
        let (controller, nsWindow, details) = try await detailsWindow(fixture, keyboardNavigation: false)
        details.focusItemList()
        let forward = cycle(controller, in: nsWindow, backwards: false)
        #expect(forward == ["content", "addressBar", "searchField", "navigationPane", "content"], "\(forward)")
        #expect(nsWindow.firstResponder === details.rows, "the content area is entered at the rows")
        let backward = cycle(controller, in: nsWindow, backwards: true)
        #expect(backward == Array(forward.reversed()), "⇧⇥ goes back exactly: \(backward)")
        pressTab(in: nsWindow, backwards: true)
        #expect(controller.currentTabStopName == "navigationPane", "⇧⇥ from the rows skips the headers in this mode")
        #expect(details.header.window != nil && nsWindow.firstResponder !== details.header)
    }

    @Test func hiddenAndDisabledKeyViewsOfTheContentAreaAreSkipped() async throws {
        let fixture = try await ChromeFixture.make()
        let (controller, nsWindow, details) = try await detailsWindow(fixture, keyboardNavigation: true)
        details.infoButton.isHidden = true
        details.focusItemList()
        pressTab(in: nsWindow, backwards: true)
        #expect(focusedPart(controller, details, in: nsWindow) == "header")
        pressTab(in: nsWindow, backwards: true)
        #expect(controller.currentTabStopName == "navigationPane", "the hidden info bar button is skipped")
        details.infoButton.isHidden = false
        details.infoButton.isEnabled = false
        pressTab(in: nsWindow)
        #expect(focusedPart(controller, details, in: nsWindow) == "header", "the disabled button is skipped")
        #expect(controller.contentKeyViews.count == 2, "only the headers and the rows are left")
    }
}

/// A Details layout stand-in for the window's ⇥ order: the content view chains an info bar
/// button, the column headers and the rows between the window's areas, like the browser view's
/// container does.
@MainActor
final class DetailsStandInViewController: NSViewController, BrowserViewControlling {
    /// A column header that is a ⇥ stop only with Keyboard navigation on, like the Details one.
    final class HeaderStandIn: NSTableHeaderView {
        let environment: AccessibilityEnvironment
        init(environment: AccessibilityEnvironment) {
            self.environment = environment
            super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 24))
        }

        required init?(coder: NSCoder) { nil }

        override var acceptsFirstResponder: Bool { true }
        override var canBecomeKeyView: Bool { environment.snapshot.fullKeyboardAccessEnabled }
    }

    /// A button of a bar above the items.
    final class BarButton: NSButton {
        override var acceptsFirstResponder: Bool { isEnabled }
        override var canBecomeKeyView: Bool { isEnabled }
    }

    /// The rows.
    final class RowsView: NSView {
        override var acceptsFirstResponder: Bool { true }
    }

    /// The container: links the inner key views and hands the chain back to the next area.
    final class ContainerView: NSView {
        weak var owner: DetailsStandInViewController?
        private weak var exitKeyView: NSView?

        override var nextKeyView: NSView? {
            get { super.nextKeyView }
            set {
                exitKeyView = newValue
                rebuild()
            }
        }

        func rebuild() {
            guard let owner else { return }
            super.nextKeyView = owner.infoButton
            owner.infoButton.nextKeyView = owner.header
            owner.header.nextKeyView = owner.rows
            owner.rows.nextKeyView = exitKeyView
        }
    }

    let header: HeaderStandIn
    let infoButton = BarButton(title: "Open Settings", target: nil, action: nil)
    let rows = RowsView(frame: NSRect(x: 0, y: 60, width: 400, height: 240))
    private(set) var focusItemListCount = 0

    init(environment: AccessibilityEnvironment) {
        header = HeaderStandIn(environment: environment)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let container = ContainerView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        container.owner = self
        infoButton.frame = NSRect(x: 0, y: 0, width: 120, height: 24)
        header.frame = NSRect(x: 0, y: 30, width: 400, height: 24)
        container.addSubview(infoButton)
        container.addSubview(header)
        container.addSubview(rows)
        view = container
        container.rebuild()
    }

    func focusItemList() {
        focusItemListCount += 1
        view.window?.makeFirstResponder(rows)
    }

    func beginRename(of item: ItemID) {}
    func endRename() {}
    func reveal(_ items: [ItemID], selects: Bool, position: ScrollPosition) {}
    func sizeColumnsToFit() {}
    var visibleItemIDs: [ItemID] { [] }
    var scrollAnchor: NavigationHistory.ScrollAnchor? { nil }
    func restore(_ state: NavigationHistory.ViewState) {}
    func zoom(_ direction: ZoomDirection) {}
    func showContextMenuForFocusedItem() {}
    func invalidateAppearance(of items: Set<ItemID>) {}
}
