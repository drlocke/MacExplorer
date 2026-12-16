import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Acceptance criteria of the navigation buttons and the window: press-and-hold history menus
/// (NAV-074), spring-loaded Back (NAV-G013), mouse buttons over sheets (NAV-100), Stop during a
/// search (SRCH-020), closing windows (TAB-045) and ⇧⇥ back into the search field (SRCH-005).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct WindowAcceptanceTests {
    private func history(_ fixture: ChromeFixture, _ names: [String]) async throws -> (WindowModel, TabModel) {
        fixture.folders(names)
        let window = try await fixture.openWindow(at: names[0])
        let tab = try #require(window.activeTab)
        for name in names.dropFirst() {
            await tab.navigate(to: fixture.location(name))
            try await fixture.waitUntilLoaded(tab)
        }
        return (window, tab)
    }

    // MARK: NAV-074 · Press and hold

    @Test func pressingAndHoldingBackListsTheRecentLocations() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, tab) = try await history(fixture, ["HoldA", "HoldB", "HoldC", "HoldD"])
        let bar = NavigationBarView(windowModel: window, dependencies: fixture.dependencies)
        let host = fixture.host(bar, size: NSSize(width: 1000, height: 36))
        bar.layoutSubtreeIfNeeded()
        let back = bar.buttons.back
        back.holdDelay = 0.05
        // No mouse-up before the delay: the menu opens instead of going back.
        back.mouseDown(with: Events.mouse(.leftMouseDown, at: back.convert(NSPoint(x: 5, y: 5), to: nil), in: host))
        #expect(back.lastMenu?.itemTitles == ["HoldC", "HoldB", "HoldA"])
        #expect(fixture.popper.lastMenu === back.lastMenu)
        #expect(tab.location.folderURL?.chromePath == fixture.home + "/HoldD", "holding does not navigate")
        #expect(fixture.log.last(.goBack) == nil)
        // A release before the delay is a click.
        back.holdDelay = 5
        let center = back.convert(NSPoint(x: back.bounds.midX, y: back.bounds.midY), to: nil)
        NSApp.postEvent(Events.mouse(.leftMouseUp, at: center, in: host), atStart: false)
        back.mouseDown(with: Events.mouse(.leftMouseDown, at: center, in: host))
        try await eventuallyOnMain("the click goes back") { tab.location.folderURL?.chromePath == fixture.home + "/HoldC" }
        #expect(NavigationButton(kind: .back, label: .back, symbolName: "chevron.backward").holdDelay == 0.5, "the system's 0.5 s")
    }

    // MARK: NAV-G013 · Spring-loaded Back

    @Test func springingBackIsProvisionalAndCancellingRevertsIt() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.filesDragSpringLoadedFolders.name: .bool(true)])
        let (window, tab) = try await history(fixture, ["SpringFrom", "SpringTo"])
        window.spring.system = { SystemSpringLoading(isEnabled: true, delay: 0.5) }
        let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
        controller.update()
        #expect(controller.springOptions(for: .back).contains(.enabled))
        controller.springActivate(.back)
        try await eventuallyOnMain("a provisional Back") { tab.location.folderURL?.chromePath == fixture.home + "/SpringFrom" }
        #expect(window.spring.isActive)
        window.spring.cancel()
        try await eventuallyOnMain("cancelling reverts it") { tab.location.folderURL?.chromePath == fixture.home + "/SpringTo" }
        #expect(!window.spring.isActive)
    }

    @Test func backDoesNotSpringToTheTrashOrWhenDisabled() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.filesDragSpringLoadedFolders.name: .bool(true)])
        fixture.folders(["AfterTrash"])
        let window = try await fixture.openWindow(at: .trash)
        let tab = try #require(window.activeTab)
        await tab.navigate(to: fixture.location("AfterTrash"))
        try await fixture.waitUntilLoaded(tab)
        window.spring.system = { SystemSpringLoading(isEnabled: true, delay: 0.5) }
        let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
        controller.update()
        #expect(tab.history.back.last?.location == .trash)
        #expect(controller.springOptions(for: .back) == [], "the Trash is no spring target")
        #expect(!window.spring.isSpringTarget(.home))
        controller.springActivate(.back)
        await fixture.settle()
        #expect(tab.location.folderURL?.chromePath == fixture.home + "/AfterTrash")
        // A disabled button never springs.
        controller.back.isEnabled = false
        let info = FakeDraggingInfo(pasteboard: fixture.testPasteboard.pasteboard)
        #expect(controller.back.springLoadingEntered(info) == [])
    }

    @Test func backDoesNotSpringToASearch() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.filesDragSpringLoadedFolders.name: .bool(true)])
        let (window, tab) = try await history(fixture, ["Searched"])
        fixture.folders(["AfterSearch"])
        await tab.search.search("report", commit: true)
        try await eventuallyOnMain("the search page") {
            if case .search = tab.location { return true }
            return false
        }
        await tab.navigate(to: fixture.location("AfterSearch"))
        try await fixture.waitUntilLoaded(tab)
        guard case .search? = tab.history.back.last?.location else {
            Issue.record("the back entry is the search, got \(String(describing: tab.history.back.last?.location))")
            return
        }
        window.spring.system = { SystemSpringLoading(isEnabled: true, delay: 0.5) }
        let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
        controller.update()
        #expect(controller.back.isEnabled, "Back itself is available")
        #expect(controller.springOptions(for: .back) == [], "a search is no spring target")
        controller.springActivate(.back)
        await fixture.settle()
        #expect(tab.location.folderURL?.chromePath == fixture.home + "/AfterSearch", "hovering Back does not go back to the search")
        #expect(!window.spring.isActive)
    }

    // MARK: NAV-100 · Mouse buttons over a sheet

    @Test func mouseButtonsDoNothingWhileASheetIsAttached() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, tab) = try await history(fixture, ["SheetA", "SheetB"])
        let controller = fixture.makeController(window)
        let explorerWindow = try #require(controller.explorerWindow)
        var gestures: [Bool] = []
        explorerWindow.onNavigationGesture = { gestures.append($0) }
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        explorerWindow.orderBack(nil)
        explorerWindow.beginSheet(sheet) { _ in }
        try await eventuallyOnMain("the sheet is attached") { explorerWindow.attachedSheet != nil }
        let back = try #require(Events.otherMouse(.otherMouseUp, button: 3))
        explorerWindow.sendEvent(back)
        #expect(gestures.isEmpty, "over an attached sheet the button does nothing")
        explorerWindow.endSheet(sheet)
        try await eventuallyOnMain("the sheet is gone") { explorerWindow.attachedSheet == nil }
        explorerWindow.sendEvent(back)
        #expect(gestures == [false])
        explorerWindow.orderOut(nil)
        _ = tab
    }

    // MARK: SRCH-020 · Stop during a search

    @Test func refreshShowsStopWhileASearchRuns() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, tab) = try await history(fixture, ["Searched"])
        let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
        await tab.search.search("report", commit: true)
        try await eventuallyOnMain("the search runs") { tab.search.isRunning && !tab.isNavigating }
        controller.update()
        fixture.scheduler.advance(by: NavigationButtonsController.stopDelay + 0.01)
        #expect(controller.showsStop, "Refresh shows as Stop although the navigation ended")
        #expect(controller.refresh.controlLabel.label == CommandCatalog.title(of: .viewStop))
        fixture.fakes.search.finishStream(query: "report")
        try await eventuallyOnMain("the search ends") { !tab.search.isRunning }
        controller.update()
        #expect(!controller.showsStop)
    }

    // MARK: TAB-045 · The red button

    @Test func theCloseButtonAsksBeforeClosingSeveralTabs() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.generalTabsConfirmClosingMultipleTabs.name: .bool(true)])
        fixture.folders(["CloseA", "CloseB"])
        var closes: [UUID] = []
        fixture.app.commands.register(BlockCommandHandler([.windowCloseWindow], perform: { _, context in
            if let window = context.window { closes.append(window.id) }
            return .performed
        }))
        let window = try await fixture.openWindow(at: "CloseA", tabs: ["CloseB"])
        let controller = fixture.makeController(window)
        let nsWindow = try #require(controller.window)
        #expect(window.tabs.count == 2)
        #expect(!controller.windowShouldClose(nsWindow), "the window stays until the question is answered")
        try await eventuallyOnMain("Close Window asks") { closes == [window.id] }
        #expect(fixture.app.windows.contains { $0 === window })
        // With one tab the red button closes at once.
        let single = try await fixture.openWindow(at: "CloseA")
        let singleController = fixture.makeController(single)
        #expect(singleController.windowShouldClose(try #require(singleController.window)))
        #expect(!fixture.app.windows.contains { $0 === single })
        // Without the setting, several tabs close at once too.
        try await fixture.set(false, for: AppSettings.Keys.generalTabsConfirmClosingMultipleTabs)
        #expect(controller.windowShouldClose(nsWindow))
        #expect(!fixture.app.windows.contains { $0 === window })
        #expect(closes == [window.id])
    }

    // MARK: SRCH-005 · ⇥ and ⇧⇥ between the search field and the list

    @Test func shiftTabFromTheListReturnsToTheSearchField() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _) = try await history(fixture, ["TabbedFrom"])
        let controller = fixture.makeController(window)
        let explorerWindow = try #require(controller.explorerWindow)
        let list = ListStandInViewController()
        controller.setContentViewController(list)
        let tab = try #require(window.activeTab)
        // SRCH-005 applies while search results are shown.
        await tab.search.search("TabbedFrom", commit: true)
        try await eventuallyOnMain("the search is shown") { tab.search.isActive }
        tab.browserView = list
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let search = controller.navigationBar.search
        search.focus()
        let editor = try #require(search.field.currentEditor() as? NSTextView)
        #expect(search.control(search.field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
        #expect(explorerWindow.firstResponder === list.view, "⇥ focuses the item list")
        #expect(explorerWindow.pendingBacktabTarget === search.field)
        explorerWindow.selectPreviousKeyView(nil)
        #expect(controller.currentFocusStop == .searchField, "⇧⇥ returns to the search field")
        // Any other focus change forgets the shortcut: ⇧⇥ then follows the key-view loop.
        _ = search.control(search.field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:)))
        #expect(explorerWindow.pendingBacktabTarget != nil)
        _ = explorerWindow.makeFirstResponder(controller.navigationBar.addressBar.field)
        _ = explorerWindow.makeFirstResponder(list.view)
        #expect(explorerWindow.pendingBacktabTarget == nil)
    }
}

/// A content view controller that takes keyboard focus like the item list.
@MainActor
final class ListStandInViewController: NSViewController, BrowserViewControlling {
    final class FocusView: NSView {
        override var acceptsFirstResponder: Bool { true }
    }

    override func loadView() {
        view = FocusView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    }

    func focusItemList() {
        view.window?.makeFirstResponder(view)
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
