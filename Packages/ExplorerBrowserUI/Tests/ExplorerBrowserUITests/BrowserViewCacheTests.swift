import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEWS-G283, VIEWS-G284, MAC-G003, MAC-G004: the view cache, memory pressure and Quick Look.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct BrowserViewCacheTests {
    @Test func atMostEightTabViewsStayAliveAndReleasedTabsKeepTheirAnchor() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files((0..<60).map { "f\($0).txt" }, in: "Documents")
        try await fixture.open("Documents", size: NSSize(width: 600, height: 200))
        let window = try #require(fixture.window)
        var tabs = [fixture.tab]
        for _ in 1..<12 {
            let tab = window.openTab(at: fixture.location("Documents"), policy: .end, activate: true)
            tabs.append(tab)
        }
        let cache = fixture.environment.viewCache
        for tab in tabs {
            try await fixture.waitUntilLoaded(tab)
            window.select(tab)
            _ = cache.controller(for: tab, environment: fixture.environment)
            cache.activate(tab)
        }
        #expect(cache.liveTabIDs.count <= 8)
        #expect(cache.liveTabIDs.contains(tabs[11].id))
        #expect(!cache.liveTabIDs.contains(tabs[0].id))
        #expect(tabs[0].browserView == nil || !(cache.liveTabIDs.contains(tabs[0].id)))
        #expect(cache.releaseCount >= 4)
        let rebuilt = cache.controller(for: tabs[0], environment: fixture.environment)
        rebuilt.loadViewIfNeeded()
        #expect(tabs[0].browserView === rebuilt)
        cache.tabClosed(tabs[5].id)
        #expect(!cache.liveTabIDs.contains(tabs[5].id))
    }

    @Test func memoryPressureKeepsAtMostTwoBackgroundViewsAtWarningAndOnlyVisibleOnesAtCritical() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files((0..<20).map { "f\($0).txt" }, in: "Documents")
        try await fixture.open("Documents", size: NSSize(width: 600, height: 200))
        let window = try #require(fixture.window)
        var tabs = [fixture.tab]
        for _ in 1..<10 {
            tabs.append(window.openTab(at: fixture.location("Documents"), policy: .end, activate: true))
        }
        let cache = fixture.environment.viewCache
        for tab in tabs {
            try await fixture.waitUntilLoaded(tab)
            window.select(tab)
            _ = cache.controller(for: tab, environment: fixture.environment)
            cache.activate(tab)
        }
        let active = tabs[9]
        #expect(cache.liveTabIDs.count == 1 + BrowserViewCache.backgroundLimit)
        // Selections survive the release of their views.
        tabs[8].selection.select(ItemID(url: URL(filePath: fixture.home + "/Documents/f3.txt")))
        // Warning: the 2 most recently used background views stay.
        fixture.app.resources.handle(memoryLevel: .warning)
        #expect(cache.memoryLevel == .warning)
        #expect(cache.liveTabIDs == [active.id, tabs[8].id, tabs[7].id])
        // Critical: only the visible (active) tab keeps its view; every tab model survives.
        fixture.app.resources.handle(memoryLevel: .critical)
        #expect(cache.liveTabIDs == [active.id])
        #expect(window.tabs.count == 10)
        #expect(tabs[8].selection.selectedIDs == [ItemID(url: URL(filePath: fixture.home + "/Documents/f3.txt"))])
        // Back to normal: nothing is rebuilt until a tab is activated.
        let builds = cache.buildCount
        fixture.app.resources.handle(memoryLevel: .normal)
        #expect(cache.buildCount == builds)
        #expect(cache.liveTabIDs == [active.id])
        window.select(tabs[8])
        let rebuilt = cache.controller(for: tabs[8], environment: fixture.environment)
        rebuilt.loadViewIfNeeded()
        #expect(cache.buildCount == builds + 1)
        #expect(cache.currentBackgroundLimit == BrowserViewCache.backgroundLimit)
    }

    @Test func quickLookZoomsFromTheVisibleIconAndFadesOtherwise() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.png", "b.png"], in: "Pictures")
        let controller = try await fixture.open("Pictures")
        let id = fixture.rowID("a.png")
        fixture.tab.selection.select(id)
        // The tab must be the active tab of its window.
        #expect(fixture.tab.isActiveInWindow)
        let frame = controller.sourceFrame(for: id)
        // Pictures opens in Large icons (its template): the grid's icon is the zoom source.
        #expect(controller.layoutFamily == .icons)
        let icon = try #require(controller.activeSurface?.iconFrame(of: id))
        #expect(frame.width == icon.width)
        fixture.accessibilitySource.change { $0.reduceMotion = true }
        #expect(controller.sourceFrame(for: id) == .zero)
        fixture.accessibilitySource.change { $0.reduceMotion = false }
        #expect(controller.sourceFrame(for: ItemID(rawValue: "/nowhere")) == .zero)
    }

    @Test func thePanelTogglesThroughTheControllerAndKeysReachTheList() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        fixture.tab.selection.select(fixture.rowID("a.txt"))
        let snapshot = QuickLookSnapshot(items: [QuickLookItem(url: URL(filePath: fixture.home + "/Documents/a.txt"))], startIndex: 0, model: .selection)
        #expect(controller.toggleQuickLook(snapshot))
        #expect(fixture.panel.isVisible)
        #expect(controller.isQuickLookVisible)
        let down = fixture.key(0x7D, "\u{F701}", modifiers: .function)
        #expect(controller.quickLookPanel(controller.quickLook, handle: down))
        #expect(fixture.selectedNames == ["b.txt"])
        // Several items: the panel moved; only the focus follows.
        controller.quickLookPanel(controller.quickLook, didShow: QuickLookItem(url: URL(filePath: fixture.home + "/Documents/c.txt")), at: 1)
        #expect(fixture.selectedNames == ["b.txt"])
        #expect(fixture.tab.selection.focusedID == fixture.rowID("c.txt"))
        controller.closeQuickLook()
        #expect(!fixture.panel.isVisible)
    }
}
