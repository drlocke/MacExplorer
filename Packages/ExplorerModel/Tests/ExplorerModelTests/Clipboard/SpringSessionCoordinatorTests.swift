import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct SpringSessionCoordinatorTests {
    private func prepare(_ fixture: ModelFixture, springLoads: Bool = true) async throws -> (WindowModel, TabModel, SpringSessionCoordinator) {
        fixture.files(["dragged.txt"], in: "A")
        fixture.fileSystem.addFolder(fixture.home + "/A/B/C")
        if springLoads { try await fixture.set(true, for: AppSettings.Keys.filesDragSpringLoadedFolders) }
        let window = try await fixture.openWindow(at: "A")
        let tab = try #require(window.activeTab)
        tab.selection.select(fixture.id("A/dragged.txt"))
        let spring = window.spring
        spring.system = { SystemSpringLoading(isEnabled: true, delay: 0.5) }
        spring.pressedMouseButtons = { 1 }
        return (window, tab, spring)
    }

    // MARK: NAV-G010

    @Test func cancelRevertsToTheOriginWithTheSelection() async throws {
        let fixture = try await ModelFixture.make()
        let (_, tab, spring) = try await prepare(fixture)
        await spring.activate(.navigate(fixture.location("A/B")), in: tab)
        await spring.activate(.navigate(fixture.location("A/B/C")), in: tab)
        #expect(tab.location.isSameLocation(as: fixture.location("A/B/C")))
        #expect(spring.isActive)
        spring.cancel()
        #expect(!spring.isActive)
        #expect(tab.location.isSameLocation(as: fixture.location("A")))
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain { tab.selection.selectedIDs == [fixture.id("A/dragged.txt")] }
        #expect(tab.history.back.isEmpty)
        #expect(tab.history.forward.isEmpty)
    }

    @Test func dropKeepsTheSprungLocationAsOneHistoryEntry() async throws {
        let fixture = try await ModelFixture.make()
        let (_, tab, spring) = try await prepare(fixture)
        await spring.activate(.navigate(fixture.location("A/B")), in: tab)
        await spring.activate(.navigate(fixture.location("A/B/C")), in: tab)
        spring.dragEnded(acceptedIn: tab)
        #expect(tab.location.isSameLocation(as: fixture.location("A/B/C")))
        #expect(tab.history.back.count == 1)
        #expect(tab.history.back.first?.location.isSameLocation(as: fixture.location("A")) == true)
    }

    @Test func dragsFromOtherAppsRevertWhenTheButtonIsReleased() async throws {
        let fixture = try await ModelFixture.make()
        let (_, tab, spring) = try await prepare(fixture)
        var buttons = 1
        spring.pressedMouseButtons = { buttons }
        await spring.activate(.navigate(fixture.location("A/B")), in: tab)
        fixture.scheduler.advance(by: 0.1)
        #expect(spring.isActive)
        buttons = 0
        fixture.scheduler.advance(by: 0.11)
        #expect(!spring.isActive)
        #expect(tab.location.isSameLocation(as: fixture.location("A")))
    }

    // MARK: NAV-G012

    @Test func leavingTheWindowBrieflyContinuesTheSession() async throws {
        let fixture = try await ModelFixture.make()
        let (_, tab, spring) = try await prepare(fixture)
        await spring.activate(.navigate(fixture.location("A/B")), in: tab)
        spring.dragExitedWindow()
        fixture.scheduler.advance(by: 0.3)
        spring.dragEnteredWindow()
        fixture.scheduler.advance(by: 1)
        #expect(spring.isActive)
        spring.dragExitedWindow()
        fixture.scheduler.advance(by: 0.6)
        #expect(!spring.isActive)
        #expect(tab.location.isSameLocation(as: fixture.location("A")))
    }

    @Test func hoveredTabsRevertAndOnlyTheDropTabStays() async throws {
        let fixture = try await ModelFixture.make()
        let (window, first, spring) = try await prepare(fixture)
        let second = window.openTab(at: fixture.location("A/B"))
        try await fixture.waitUntilLoaded(second)
        window.select(first)
        await spring.activate(.selectTab(second.id), in: nil)
        #expect(window.activeTab === second)
        spring.cancel()
        #expect(window.activeTab === first)

        await spring.activate(.selectTab(second.id), in: nil)
        await spring.activate(.navigate(fixture.location("A/B/C")), in: second)
        spring.dragEnded(acceptedIn: second)
        #expect(window.activeTab === second)
        #expect(second.location.isSameLocation(as: fixture.location("A/B/C")))
        #expect(window.tabs.count == 2)
    }

    @Test func autoExpandedNodesCollapseAfterTheDrag() async throws {
        let fixture = try await ModelFixture.make()
        let (_, tab, spring) = try await prepare(fixture, springLoads: false)
        await spring.activate(spring.action(for: .navigationNode(fixture.location("A/B"), nodeID: "node-b")), in: tab)
        #expect(spring.autoExpandedNodes == ["node-b"])
        #expect(tab.location.isSameLocation(as: fixture.location("A")))
        spring.dragEnded(acceptedIn: tab)
        #expect(spring.nodesToCollapse == ["node-b"])
        spring.didCollapseAutoExpandedNodes()
        #expect(spring.nodesToCollapse.isEmpty)
    }

    // MARK: NAV-G014

    @Test func defaultsSwitchTabsAndExpandNodesButDoNotNavigate() async throws {
        let fixture = try await ModelFixture.make()
        let (_, _, spring) = try await prepare(fixture, springLoads: false)
        let folder = FileItem.folder(fixture.home + "/A/B")
        #expect(spring.action(for: .item(folder)) == .none)
        #expect(spring.action(for: .breadcrumbSegment(fixture.location("A/B"))) == .none)
        let tabID = UUID()
        #expect(spring.action(for: .tab(tabID)) == .selectTab(tabID))
        #expect(spring.action(for: .navigationNode(fixture.location("A/B"), nodeID: "n")) == .expand(nodeID: "n"))
    }

    @Test func triggerSettingAndTargets() async throws {
        let fixture = try await ModelFixture.make()
        let (_, _, spring) = try await prepare(fixture)
        let folder = FileItem.folder(fixture.home + "/A/B")
        #expect(spring.action(for: .item(folder)) == .navigate(fixture.location("A/B")))
        #expect(spring.action(for: .item(FileItem.file(fixture.home + "/A/App.app", kind: .package))) == .none)
        #expect(!spring.isSpringTarget(.trash))
        #expect(!spring.isSpringTarget(.home))
        #expect(spring.isSpringTarget(.thisMac))
        try await fixture.set(.off, for: AppSettings.Keys.accessibilitySpringLoading)
        #expect(spring.action(for: .item(folder)) == .none)
        #expect(spring.action(for: .item(folder), isForceClick: true) != .none)
        try await fixture.set(.spaceBarOnly, for: AppSettings.Keys.accessibilitySpringLoading)
        #expect(spring.action(for: .item(folder)) == .none)
        #expect(spring.action(for: .item(folder), isSpaceBar: true) == .navigate(fixture.location("A/B")))
        try await fixture.set(.followSystem, for: AppSettings.Keys.accessibilitySpringLoading)
        spring.system = { SystemSpringLoading(isEnabled: false, delay: 0.5) }
        #expect(spring.action(for: .item(folder)) == .none)
    }

    @Test func springingNeverOpensTabsOrWindows() async throws {
        let fixture = try await ModelFixture.make()
        let (window, tab, spring) = try await prepare(fixture)
        await spring.activate(.navigate(fixture.location("A/B")), in: tab)
        await spring.activate(.history(.up), in: tab)
        await spring.activate(.history(.back), in: tab)
        spring.cancel()
        #expect(window.tabs.count == 1)
        #expect(fixture.app.windows.count == 1)
    }
}
