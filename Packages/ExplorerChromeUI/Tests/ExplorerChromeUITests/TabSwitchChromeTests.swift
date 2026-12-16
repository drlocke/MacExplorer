import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The window chrome's share of a warm tab switch (TABS-G16, TAB-023): the content is swapped
/// inside the body's stable content item, the address bar reconfigures its breadcrumb views in
/// place, and the whole chrome's work for a switch with 200 tabs stays within its budget.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct TabSwitchChromeTests {
    /// Per-tab stand-ins for the browser views (the app's view cache keeps them warm).
    final class ContentCache {
        private(set) var lists: [UUID: ListStandInViewController] = [:]

        func controller(for tab: TabModel) -> ListStandInViewController {
            if let list = lists[tab.id] { return list }
            let list = ListStandInViewController()
            lists[tab.id] = list
            tab.browserView = list
            return list
        }
    }

    @Test func aTabSwitchSwapsTheContentInsideTheStableContentItem() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
        let (window, controller) = try await fixture.paneWindow(at: "Documents", tabs: ["Music"])
        let cache = ContentCache()
        controller.contentProvider = { cache.controller(for: $0) }
        let first = try #require(window.tabs.first)
        let second = window.tabs[1]
        let firstList = try #require(cache.lists[first.id])
        #expect(controller.currentContentViewController === firstList)
        let items = controller.bodySplitViewController.splitViewItems.map(ObjectIdentifier.init)
        #expect(items.contains(ObjectIdentifier(controller.contentItem)))
        controller.bodySplitViewController.view.layoutSubtreeIfNeeded()
        let navigationFrame = controller.panes.navigationPane.view.frame
        let rightFrame = controller.panes.rightPane.view.frame
        let host = controller.contentHost

        window.select(second)
        try await eventuallyOnMain("the second tab's content is shown") { controller.currentContentViewController === cache.lists[second.id] }
        let secondList = try #require(cache.lists[second.id])
        #expect(controller.bodySplitViewController.splitViewItems.map(ObjectIdentifier.init) == items, "no split item is removed or inserted")
        #expect(secondList.parent === host)
        #expect(secondList.view.superview === host.view)
        #expect(firstList.parent == nil, "the hidden tab's controller leaves the host")
        #expect(firstList.view.superview == nil)
        host.view.layoutSubtreeIfNeeded()
        #expect(secondList.view.frame == host.view.bounds, "the content fills the content item")
        controller.bodySplitViewController.view.layoutSubtreeIfNeeded()
        #expect(controller.panes.navigationPane.view.frame == navigationFrame, "the navigation pane keeps its place")
        #expect(controller.panes.rightPane.view.frame == rightFrame, "the details pane keeps its place")
        // The ⇥ order and F6 reach the new content.
        controller.focus(.content)
        #expect(controller.window?.firstResponder === secondList.view)
        #expect(controller.currentTabStopName == "content")
        #expect(controller.keyViewOrder.contains { $0 === secondList.view })

        // Back: the first tab's (warm) controller returns to the same item.
        window.select(first)
        try await eventuallyOnMain("the first tab is shown again") { controller.currentContentViewController === firstList }
        #expect(firstList.view.superview === host.view)
        #expect(secondList.view.superview == nil)
        #expect(controller.bodySplitViewController.splitViewItems.map(ObjectIdentifier.init) == items)
    }

    /// A tab moved to another window takes its view controller along (the app hands the old
    /// window a placeholder): the controller ends up in the new window's host and stays there
    /// when the old window shows something else.
    @Test func aControllerThatAnotherWindowTookStaysThere() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Music"])
        let one = try await fixture.openWindow(at: "Documents")
        let two = try await fixture.openWindow(at: "Music")
        let first = fixture.makeController(one)
        let second = fixture.makeController(two)
        let moved = ListStandInViewController()
        first.setContentViewController(moved)
        #expect(moved.view.window === first.window)
        second.setContentViewController(moved)
        #expect(moved.parent === second.contentHost)
        #expect(moved.view.window === second.window)
        // The old window shows a placeholder: the moved controller is not taken away again.
        first.setContentViewController(ListStandInViewController())
        #expect(moved.parent === second.contentHost)
        #expect(moved.view.superview === second.contentHost.view)
        #expect(second.currentContentViewController === moved)
    }

    @Test func aTabSwitchReconfiguresTheBreadcrumbsViewsInPlace() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents/Alpha", "Documents/Beta", "Documents/Beta/Gamma"])
        let window = try await fixture.openWindow(at: "Documents/Alpha", tabs: ["Documents/Beta", "Documents/Beta/Gamma"])
        let controller = fixture.makeController(window)
        let bar = controller.navigationBar.addressBar.breadcrumb
        func shows(_ title: String) -> Bool { bar.model?.segments.last?.title == title && bar.segmentViews.last?.segment.title == title }
        window.select(window.tabs[0])
        try await eventuallyOnMain("Alpha is shown") { shows("Alpha") }
        let views = bar.segmentViews.map(ObjectIdentifier.init)
        let chevrons = bar.chevronViews.map(ObjectIdentifier.init)
        #expect(views.count >= 2)

        // The same depth: the same views show the new segments.
        window.select(window.tabs[1])
        try await eventuallyOnMain("Beta is shown") { shows("Beta") }
        #expect(bar.segmentViews.map(ObjectIdentifier.init) == views, "no segment view is built for a location of the same depth")
        #expect(bar.chevronViews.map(ObjectIdentifier.init) == chevrons)
        #expect(bar.segmentViews.map(\.segment) == bar.model?.segments)
        #expect(bar.segmentViews.last?.accessibilityLabel() == "Beta")
        #expect(bar.segmentViews.last?.toolTip?.hasPrefix(fixture.home + "/Documents/Beta") == true, "\(bar.segmentViews.last?.toolTip ?? "")")

        // One level deeper: one segment and one chevron are added after the reused ones.
        window.select(window.tabs[2])
        try await eventuallyOnMain("Gamma is shown") { shows("Gamma") }
        #expect(bar.segmentViews.count == views.count + 1)
        #expect(Array(bar.segmentViews.map(ObjectIdentifier.init).prefix(views.count)) == views)
        #expect(bar.chevronViews.count == bar.segmentViews.count)
        let deepest = try #require(bar.segmentViews.last)

        // Back to a shallower location: the extra segment and chevron leave the bar.
        window.select(window.tabs[0])
        try await eventuallyOnMain("Alpha is shown again") { shows("Alpha") }
        #expect(bar.segmentViews.map(ObjectIdentifier.init) == views)
        #expect(deepest.superview == nil)
        #expect(bar.chevronViews.count == bar.segmentViews.count)
        for (index, view) in bar.segmentViews.enumerated() {
            #expect(view.index == index && view.count == bar.segmentViews.count)
            #expect(view.superview === bar)
            #expect(view.accessibilityIdentifier() == AccessibilityIdentifier.breadcrumbSegment(index))
            #expect(view.accessibilityLabel() == view.segment.title)
        }
    }
}

/// TABS-G16, TAB-023: the main thread's work of the whole chrome (the Model's switch, the tab
/// strip, the bars, the panes and the window's layout and drawing until the next frame) for a
/// warm switch with 200 tabs. It runs alone among the gated tests, because every test of the
/// process shares the main thread.
@MainActor
@Suite(.exclusive, .timeLimit(.minutes(3))) struct TabSwitchChromeBudgetTests {
    /// The main thread's CPU time (independent of other processes' work meanwhile).
    static func threadCPUTime() -> Duration { .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID))) }

    /// The chrome's share of TAB-023's 16-ms warm switch: half of it, 8 ms on the reference
    /// machine in Release (the browser view's swap, layout and drawing take the other half),
    /// scaled like the other package budgets (Debug × 2, `MACEXPLORER_PERF_TOLERANCE`).
    static var chromeSwitchBudget: Duration {
        #if DEBUG
        let debugFactor = 2.0
        #else
        let debugFactor = 1.0
        #endif
        return .milliseconds(8) * (debugFactor * PerformanceSignposts.tolerance())
    }

    /// A restored window with `count` tabs: the first is shown, every other one is cold.
    private func restoredWindow(_ fixture: ChromeFixture, count: Int) async throws -> (AppModel, WindowModel) {
        var states: [TabState] = []
        for index in 0..<count {
            let name = "Tab \(index)"
            try FileManager.default.createDirectory(atPath: fixture.home + "/" + name, withIntermediateDirectories: true)
            fixture.folders([name])
            for file in 0..<3 { fixture.fileSystem.addFile(fixture.home + "/" + name + "/Item \(file).txt", size: 10) }
            var state = TabState(location: fixture.location(name))
            state.cachedTitle = name
            state.cachedIcon = TabStripView.cachedPathIconPrefix + fixture.home + "/" + name
            states.append(state)
        }
        fixture.app.stores.session.setWindows([WindowState(tabs: states, selectedTabID: states[0].id, zOrder: 0)])
        fixture.app.stores.session.flushSynchronously()
        let restored = await ModelTestHarness.makeApp(fakes: fixture.fakes, storeDirectory: fixture.temp.url("store"))
        _ = await restored.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1.0")
        let window = try #require(restored.windows.first)
        try #require(window.tabs.count == count)
        return (restored, window)
    }

    /// Lets the main queue run everything enqueued so far (the chrome's observers of the switch).
    private func drainMainQueue() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    @Test func aWarmSwitchWithTwoHundredTabsStaysWithinTheChromesShare() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
        let (restored, window) = try await restoredWindow(fixture, count: 200)
        defer { restored.tearDown() }
        let cache = TabSwitchChromeTests.ContentCache()
        let controller = ExplorerWindowController(windowModel: window, dependencies: fixture.dependencies)
        controller.contentProvider = { cache.controller(for: $0) }
        let nsWindow = try #require(controller.window)
        defer { nsWindow.orderOut(nil) }
        nsWindow.setContentSize(NSSize(width: 1_200, height: 800))
        controller.showWindow(nil)
        nsWindow.contentView?.layoutSubtreeIfNeeded()
        controller.layoutChrome()
        controller.panes.visibilityChanged()
        let first = window.tabs[0]
        let other = window.tabs[150]
        try await fixture.waitUntilLoaded(first)
        window.select(other)
        try await fixture.waitUntilLoaded(other)
        await fixture.settle()
        window.select(first)
        await fixture.settle()
        // Main-thread CPU time from the switch to the drawn frame: the Model's switch, every
        // observer of the chrome, then layout and drawing of the window.
        var times: [Duration] = []
        for index in 0..<9 {
            let tab = index % 2 == 0 ? other : first
            let start = Self.threadCPUTime()
            window.select(tab)
            await drainMainQueue()
            nsWindow.layoutIfNeeded()
            nsWindow.displayIfNeeded()
            times.append(Self.threadCPUTime() - start)
            #expect(controller.currentContentViewController === cache.lists[tab.id])
            await fixture.settle()
        }
        #expect(window.activeTab === other)
        let median = times.sorted()[times.count / 2]
        // On a busy machine the main thread also runs on efficiency cores: an overrun is then a
        // known issue; ten times the budget means the chrome did work per tab (TimeBudget).
        expectWithinBudget(median, budget: Self.chromeSwitchBudget, hardLimit: Self.chromeSwitchBudget * 10,
                           "the chrome's part of a warm switch of 200 tabs (all \(times))")
        #expect(cache.lists.count == 2, "only the two tabs shown have content views")
    }
}
