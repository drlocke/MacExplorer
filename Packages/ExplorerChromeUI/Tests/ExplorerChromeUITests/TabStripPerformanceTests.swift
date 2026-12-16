import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// TABS-G16, TAB-023: the tab strip's share of a warm tab switch with many tabs, and what a cold
/// (restored, never shown) tab costs the strip.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(3))) struct TabStripPerformanceTests {
    /// The main thread's CPU time (independent of other work the machine does meanwhile).
    static func threadCPUTime() -> Duration { .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID))) }

    /// A restored window with `count` tabs: the first is shown, every other one is cold.
    private func restoredWindow(_ fixture: ChromeFixture, count: Int) async throws -> (AppModel, WindowModel) {
        var states: [TabState] = []
        for index in 0..<count {
            let name = "Tab \(index)"
            try FileManager.default.createDirectory(atPath: fixture.home + "/" + name, withIntermediateDirectories: true)
            fixture.folders([name])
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

    /// The strip's share of the 16 ms warm switch, scaled like the other package budgets
    /// (Debug × 2, `MACEXPLORER_PERF_TOLERANCE`): 4 ms on the reference machine in Release.
    static var stripSwitchBudget: Duration {
        #if DEBUG
        let debugFactor = 2.0
        #else
        let debugFactor = 1.0
        #endif
        return .milliseconds(4) * (debugFactor * PerformanceSignposts.tolerance())
    }

    @Test(arguments: [200, 1_000])
    func aWarmSwitchCostsTheStripLittleWithManyTabs(tabCount: Int) async throws {
        let fixture = try await ChromeFixture.make()
        let (restored, window) = try await restoredWindow(fixture, count: tabCount)
        defer { restored.tearDown() }
        let strip = TabStripView(windowModel: window, dependencies: fixture.dependencies)
        strip.leadingInset = 80
        fixture.host(strip, size: NSSize(width: 1_200, height: 40))
        strip.synchronize()
        let first = window.tabs[0]
        let other = window.tabs[tabCount * 3 / 4]
        window.select(other)
        strip.synchronize()
        await fixture.settle()
        // Main-thread CPU time of the strip's pass after the Model switched the tab (the Model's
        // own share is TabSwitchBudgetTests' budget): other suites running meanwhile do not count.
        var times: [Duration] = []
        for tab in [first, other, first, other, first, other, first] {
            window.select(tab)
            let start = Self.threadCPUTime()
            strip.synchronize()
            times.append(Self.threadCPUTime() - start)
            await fixture.settle()
        }
        #expect(window.activeTab === first)
        let median = times.sorted()[times.count / 2]
        // On a busy machine the main thread also runs on efficiency cores: an overrun is then a
        // known issue; ten times the budget means the strip did work per tab (TimeBudget).
        expectWithinBudget(median, budget: Self.stripSwitchBudget, hardLimit: Self.stripSwitchBudget * 10,
                           "the strip's part of a warm switch of \(tabCount) tabs (\(times))")
        // Only the tabs near the visible part have views; the switch did not build the others.
        let layout = try #require(strip.currentLayout)
        #expect(layout.overflows)
        let perScreen = Int((layout.visibleWidth / max(layout.tabWidth, 1)).rounded(.up))
        // At most two screens around the visible part, the active tab and each of the two
        // recently active tabs.
        #expect(strip.realizedTabCount <= 6 * perScreen + 6, "\(strip.realizedTabCount) tab views for \(tabCount) tabs (\(perScreen) per screen)")
        #expect(strip.realizedTabCount < tabCount / 3)
        #expect(strip.realizedView(for: other.id) != nil, "the recently active tab keeps its neighbourhood")
        #expect(strip.realizedView(for: window.tabs[tabCount / 2].id) == nil, "a tab far off-screen has no view")
    }

    /// Cold tabs of a restored window cost the strip no view and no icon request until they come
    /// into view; scrolling and the keyboard realize them, and VoiceOver still sees every tab.
    @Test func coldTabsGetViewsWhenTheyComeIntoViewAndTheTreeListsEveryTab() async throws {
        let fixture = try await ChromeFixture.make()
        let (restored, window) = try await restoredWindow(fixture, count: 300)
        defer { restored.tearDown() }
        let strip = TabStripView(windowModel: window, dependencies: fixture.dependencies)
        strip.leadingInset = 80
        fixture.host(strip, size: NSSize(width: 1_200, height: 40))
        strip.synchronize()
        await fixture.settle()
        let realized = strip.realizedTabCount
        #expect(realized < 100, "\(realized) views for 300 tabs")
        let last = try #require(window.tabs.last)
        #expect(strip.realizedView(for: last.id) == nil)
        #expect(fixture.icons.placeholderRequests.count < 100, "no icon is drawn for a tab without a view: \(fixture.icons.placeholderRequests.count)")
        // Scrolling to the middle and to the end realizes the tabs there and releases them again.
        let middle = window.tabs[150]
        strip.revealTab(middle.id, animated: false)
        #expect(strip.realizedView(for: middle.id) != nil, "a tab scrolled into view gets its view")
        strip.scrollTabs(by: 1_000_000, animated: false)
        let lastView = try #require(strip.realizedView(for: last.id), "the last tab got its view")
        #expect(lastView.superview === strip.container)
        #expect(lastView.presentation.title.name == last.titleInfo.baseTitle)
        #expect(strip.realizedView(for: window.tabs[0].id) != nil, "the active tab keeps its view")
        #expect(strip.realizedView(for: window.tabs[150].id) == nil, "a tab neither in view nor near the active tab has no view")
        #expect(strip.realizedTabCount < 100)
        // End on the focused active tab moves to the last tab (its view exists on demand).
        let first = try #require(strip.view(for: window.tabs[0].id))
        strip.scrollTabs(by: -1_000_000, animated: false)
        let host = try #require(strip.window)
        host.makeFirstResponder(first)
        _ = strip.tabViewKeyDown(first, event: Events.key(ChromeKeyCode.end, window: host))
        #expect((host.firstResponder as? TabView)?.tabID == last.id)
        // The accessibility tree lists all 300 tabs.
        let tabs = strip.accessibilityTabs() ?? []
        #expect(tabs.count == 300)
        #expect((tabs.last as? TabView)?.tabID == last.id)
    }
}
