import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Two folders side by side in one tab (TAB-083).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct TabSplitTests {
    private func splitWindow(_ fixture: ModelFixture) async throws -> (window: WindowModel, host: TabModel, companion: TabModel) {
        for name in ["A", "B", "C"] { fixture.fileSystem.addFolder(fixture.home + "/" + name) }
        let window = try await fixture.openWindow(at: "A")
        let host = try #require(window.activeTab)
        let companion = try #require(window.openSplit(at: fixture.location("B")))
        try await eventuallyOnMain { companion.directory != nil }
        return (window, host, companion)
    }

    @Test func aSecondFolderOpensBesideTheActiveOne() async throws {
        let fixture = try await ModelFixture.make()
        let (window, host, companion) = try await splitWindow(fixture)
        #expect(window.tabs.count == 1)
        #expect(window.allTabs.map(\.id) == [host.id, companion.id])
        #expect(window.activeTab === host)
        #expect(window.inactiveSide === companion)
        #expect(window.displayedTitle(of: host).title == "A | B")
        #expect(host.activityTier == .foreground)
        #expect(companion.activityTier == .foreground)
        #expect(window.tab(withID: companion.id) === companion)
    }

    @Test func withoutALocationTheSecondSideShowsTheSameFolder() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/A")
        let window = try await fixture.openWindow(at: "A")
        window.toggleSplit()
        #expect(window.inactiveSide?.location == window.activeTab?.location)
        #expect(window.inactiveSide?.canGoBack == false)
    }

    @Test func theActiveSideReceivesNavigationAndNamesTheWindow() async throws {
        let fixture = try await ModelFixture.make()
        let (window, host, companion) = try await splitWindow(fixture)
        window.focusSide(companion)
        #expect(window.activeTab === companion)
        #expect(window.activeTabID == host.id)
        #expect(window.title == "B")
        #expect(fixture.app.announcements.activeTabs[window.id] == companion.id)
        _ = await companion.navigate(to: fixture.location("C"))
        #expect(host.location == fixture.location("A"))
        #expect(window.displayedTitle(of: host).title == "A | C")
    }

    @Test func swappingKeepsTheActiveFolder() async throws {
        let fixture = try await ModelFixture.make()
        let (window, host, companion) = try await splitWindow(fixture)
        window.setSplitFraction(0.3)
        window.swapSides()
        #expect(host.sides.map(\.id) == [companion.id, host.id])
        #expect(window.activeTab === host)
        #expect(!host.isLeadingSide)
        #expect(abs((host.split?.fraction ?? 0) - 0.7) < 0.001)
        #expect(window.displayedTitle(of: host).title == "B | A")
    }

    @Test func switchingOffKeepsTheActiveSideAndRemembersTheOther() async throws {
        let fixture = try await ModelFixture.make()
        let (window, host, companion) = try await splitWindow(fixture)
        window.focusSide(companion)
        window.toggleSplit()
        #expect(window.tabs.count == 1)
        #expect(window.tabs.first === companion)
        #expect(window.activeTab === companion)
        #expect(companion.isActiveInWindow)
        #expect(companion.stripTab === companion)
        #expect(host.closeReason == .user)
        // Switching it on again brings the closed folder back on its side.
        window.toggleSplit()
        #expect(window.inactiveSide?.location == fixture.location("A"))
        #expect(companion.sides.map(\.location) == [fixture.location("A"), fixture.location("B")])
        #expect(window.inactiveSide?.id != host.id)
    }

    @Test func aSplitTabClosesReopensAndDuplicatesAsOne() async throws {
        let fixture = try await ModelFixture.make()
        let (window, host, companion) = try await splitWindow(fixture)
        let copy = window.duplicateTab(companion)
        #expect(window.tabs.count == 2)
        #expect(copy.sides.map(\.location) == host.sides.map(\.location))
        window.closeTab(companion)
        #expect(window.tabs.count == 1)
        #expect(companion.closeReason == .user)
        #expect(fixture.app.reopenClosedItem())
        let reopened = try #require(window.tab(withID: host.id))
        #expect(reopened.split?.companion.location == fixture.location("B"))
    }

    @Test func anotherTabMakesBothSidesBackgroundTabs() async throws {
        let fixture = try await ModelFixture.make()
        let (window, host, companion) = try await splitWindow(fixture)
        window.openTab(at: fixture.location("C"))
        #expect(!host.isActiveInWindow)
        #expect(!companion.isActiveInWindow)
        #expect(!window.isSplit)
        window.select(companion)
        #expect(window.activeTab === companion)
        #expect(host.isActiveInWindow)
    }

    @Test func aSplitTabMovesToAnotherWindowWithBothSides() async throws {
        let fixture = try await ModelFixture.make()
        let (window, host, companion) = try await splitWindow(fixture)
        window.openTab(at: fixture.location("C"))
        let moved = try #require(window.moveTabToNewWindow(host))
        #expect(moved.allTabs.map(\.id) == [host.id, companion.id])
        #expect(companion.window === moved)
        #expect(companion.isActiveInWindow)
    }

    @Test func theSessionKeepsBothSides() async throws {
        let fixture = try await ModelFixture.make()
        let (window, _, companion) = try await splitWindow(fixture)
        window.focusSide(companion)
        let state = window.makeState()
        let restored = WindowModel(state: state, app: fixture.app)
        #expect(restored.activeTab?.location == fixture.location("B"))
        #expect(restored.activeStripTab?.location == fixture.location("A"))
        #expect(restored.makeState() == state)
    }
}
