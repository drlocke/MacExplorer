import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// TABS-G16, TAB-023: the model's part of a warm tab switch stays a small, constant share of the
/// 16 ms budget however many tabs are open (the tiers of every tab are recomputed in one linear
/// pass), and a restored background tab holds nothing but its state and one identity watch.
@MainActor
@Suite("Tab switch budgets", .timeLimit(.minutes(3)), .exclusive) struct TabSwitchBudgetTests {
    @Test(arguments: [200, 1_000])
    func aWarmSwitchCostsTheModelLittleWithManyTabs(tabCount: Int) async throws {
        let fixture = try await ModelFixture.make()
        for index in 0..<tabCount { fixture.fileSystem.addFolder(fixture.home + "/Projects/T\(index)") }
        fixture.files((0..<300).map { "f\($0).txt" }, in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let first = try #require(window.activeTab)
        for index in 0..<tabCount {
            window.insert(state: TabState(location: fixture.location("Projects/T\(index)")), policy: .end, activate: false)
        }
        let other = window.tabs[tabCount / 2]
        window.select(other)
        try await fixture.waitUntilLoaded(other)
        await fixture.settle()

        // Restored background tabs hold no directory model and follow their folder only.
        let background = window.tabs.filter { $0 !== first && $0 !== other }
        #expect(background.allSatisfy { $0.directory == nil && !$0.hasStarted }, "cold tabs list nothing")
        #expect(background.allSatisfy { $0.isWatchingDormantIdentity }, "each follows its folder with one identity watch")

        let clock = ContinuousClock()
        var times: [Duration] = []
        for tab in [first, other, first, other, first, other, first] {
            let start = clock.now
            window.select(tab)
            times.append(clock.now - start)
            await fixture.settle()
        }
        #expect(window.activeTab === first)
        let median = times.sorted()[times.count / 2]
        #expect(median <= TestBudget.scaled(.milliseconds(4)), "the model's part of a warm switch of \(tabCount + 1) tabs: \(times)")
    }

    /// TABS-G16: what the chrome reads from the Model on every switch — the search field's
    /// placeholder, the Back, Forward and Up names and the breadcrumb of the new location — is a
    /// small share of the 16 ms budget (0.85 ms median in Debug on 2026-10-25, so memoizing the
    /// titles per location would save little).
    @Test func theTitlesTheChromeReadsOnASwitchAreCheap() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files((0..<30).map { "f\($0).txt" }, in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await fixture.waitUntilLoaded(tab)
        await fixture.settle()
        let app = fixture.app
        let clock = ContinuousClock()
        var times: [Duration] = []
        for _ in 0..<41 {
            let start = clock.now
            let context = app.breadcrumbContext
            _ = tab.search.placeholder
            _ = BreadcrumbModel(location: tab.location, context: context)
            for entry in tab.history.back.suffix(1) + tab.history.forward.prefix(1) {
                _ = NavigationHistory.defaultMenuText(for: entry, context: context).title
            }
            let up = NavigationHistory.upTarget(from: tab.location, in: app.volumeSnapshot, serversUnderNetwork: app.serversUnderNetwork)
            if let up { _ = app.titles.info(for: up.location, cachedTitle: nil).baseTitle }
            times.append(clock.now - start)
        }
        let median = times.sorted()[times.count / 2]
        #expect(median <= TestBudget.scaled(.milliseconds(1)), "the titles the chrome reads on a switch: median \(median)")
    }
}
