import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct WindowModelTests {
    private func windowWithFiveTabs(_ fixture: ModelFixture) async throws -> WindowModel {
        for name in ["A", "B", "C", "D", "E", "F"] { fixture.fileSystem.addFolder(fixture.home + "/" + name) }
        let window = try await fixture.openWindow(at: "A")
        for name in ["B", "C", "D", "E"] { window.openTab(at: fixture.location(name)) }
        #expect(window.tabs.count == 5)
        return window
    }

    // MARK: TAB-003

    @Test func newTabsGoToTheEndByDefault() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await windowWithFiveTabs(fixture)
        window.select(window.tabs[1])
        let tab = window.openTab(at: fixture.location("F"))
        #expect(window.tabs.firstIndex { $0 === tab } == 5)
        #expect(window.activeTab === tab)
    }

    @Test func afterCurrentKeepsTheOpeningOrderOfSeveralTabs() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.generalTabsNewTabPosition.name: .string("afterCurrent")])
        let window = try await windowWithFiveTabs(fixture)
        window.select(window.tabs[1])
        let source = window.tabs[1]
        let tabs = (0..<3).map { _ in window.openTab(at: fixture.location("F"), policy: .afterCurrent, activate: false) }
        #expect(window.activeTab === source)
        #expect(tabs.map { tab in window.tabs.firstIndex { $0 === tab } } == [2, 3, 4])
    }

    @Test func duplicateAndReopenUseTheirOwnPositions() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await windowWithFiveTabs(fixture)
        let copy = window.duplicateTab(window.tabs[1])
        #expect(window.tabs.firstIndex { $0 === copy } == 2)

        let third = window.tabs[3]
        window.closeTab(third)
        #expect(window.tabs.count == 5)
        #expect(fixture.app.reopenClosedItem())
        try await eventuallyOnMain { window.tabs.count == 6 }
        #expect(window.tabs[3].id == third.id)
        #expect(window.activeTab?.id == third.id)
    }

    @Test func backgroundGestureRespectsTheSettingAndShift() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.generalTabsOpenInBackground.name: .bool(true)])
        let resolver = fixture.app.openIntents
        #expect(!resolver.activatesBackgroundGesture([]))
        #expect(resolver.activatesBackgroundGesture([.shift]))
        let intent = resolver.intent(for: .folder(fixture.home + "/Documents"), gesture: .middleClick)
        guard case .newTab(_, let activate, _) = intent else {
            Issue.record("expected a new tab")
            return
        }
        #expect(!activate)
        guard case .newTab(_, let menuActivate, _) = resolver.intent(for: .folder(fixture.home + "/Documents"), gesture: .openInNewTab) else {
            Issue.record("expected a new tab")
            return
        }
        #expect(menuActivate)
    }

    // MARK: TAB-005

    @Test func closingTheLastTabClosesTheWindowAndReopenBringsItBack() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        var closed: [UUID] = []
        fixture.app.onWindowClosed = { closed.append($0.id) }
        var terminated = false
        fixture.app.onTerminationRequested = { terminated = true }
        window.closeTab(try #require(window.activeTab))
        #expect(fixture.app.windows.isEmpty)
        #expect(closed == [window.id])
        #expect(!terminated)
        #expect(fixture.app.closedItems.nextIsWindow)
        #expect(fixture.app.reopenClosedItem())
        #expect(fixture.app.windows.count == 1)
        #expect(fixture.app.windows[0].id == window.id)
    }

    @Test func closingTheLastWindowQuitsWhenTheSettingIsOff() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.generalKeepRunningWithoutWindows.name: .bool(false)])
        let window = try await fixture.openWindow(at: "Documents")
        var terminated = false
        fixture.app.onTerminationRequested = { terminated = true }
        fixture.app.closeWindow(window)
        #expect(terminated)
    }

    // MARK: Closing batches, moving, selecting

    @Test func closeOtherTabsIsOneReopenEntry() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await windowWithFiveTabs(fixture)
        let keep = window.tabs[2]
        window.closeOtherTabs(except: keep)
        #expect(window.tabs.count == 1)
        #expect(window.activeTab === keep)
        #expect(fixture.app.reopenClosedItem())
        #expect(window.tabs.count == 5)
        #expect(fixture.app.closedItems.isEmpty)
    }

    @Test func closeTabsToTheRight() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await windowWithFiveTabs(fixture)
        window.closeTabsToRight(of: window.tabs[1])
        #expect(window.tabs.count == 2)
    }

    @Test func movingTabsAndAdjacentSelection() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await windowWithFiveTabs(fixture)
        let first = window.tabs[0]
        window.moveTab(first, to: 3)
        #expect(window.tabs[3] === first)
        window.select(window.tabs[4])
        window.selectAdjacentTab(forward: true)
        #expect(window.activeIndex == 0)
        window.selectAdjacentTab(forward: false)
        #expect(window.activeIndex == 4)
        window.selectTab(number: 2)
        #expect(window.activeIndex == 1)
    }

    @Test func moveTabToNewWindowKeepsTheTabObjectAndItsHistory() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await windowWithFiveTabs(fixture)
        let tab = window.tabs[2]
        _ = await tab.navigate(to: fixture.location("F"))
        let newWindow = try #require(window.moveTabToNewWindow(tab))
        #expect(newWindow.tabs.first === tab)
        #expect(tab.window === newWindow)
        #expect(tab.history.back.count == 1)
        #expect(window.tabs.count == 4)
        #expect(fixture.app.windows.count == 2)
    }

    @Test func newTabOpensTheStartLocationOrTheCurrentFolder() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = await window.newTab()
        #expect(tab.location == .home)
        try await fixture.set(AppSettings.NewTabOpens.currentFolder, for: AppSettings.Keys.generalNewTabOpens)
        window.select(window.tabs[0])
        let second = await window.newTab()
        #expect(second.location.isSameLocation(as: fixture.location("Documents")))
    }

    @Test func stateRoundTripsTabsAndPaneWidths() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await windowWithFiveTabs(fixture)
        window.navigationPaneWidth = 250
        window.select(window.tabs[3])
        let state = window.makeState()
        #expect(state.tabs.count == 5)
        #expect(state.selectedTabID == window.tabs[3].id)
        #expect(state.navigationPaneWidth == 250)
    }
}
