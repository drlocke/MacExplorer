import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Back, Forward, Up and Refresh (NAV-070 … NAV-075, NAV-022, NAV-G013) and the navigation bar
/// layout with the address/search splitter (NAV-010, SRCH-001).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationButtonsTests {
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

    @Test func tooltipsNameTheDestinationAndTheShortcut() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _) = try await history(fixture, ["Downloads2", "Documents2"])
        let controller = LocalizationOverride.withLanguage("en") {
            let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
            controller.update()
            return controller
        }
        #expect(controller.back.isEnabled)
        #expect(!controller.forward.isEnabled)
        #expect(controller.back.toolTip == "Back to “Downloads2” (⌘[)")
        #expect(controller.back.accessibilityLabel() == "Back")
        #expect(controller.back.accessibilityHelp() == "Downloads2")
        #expect(controller.forward.toolTip == "Forward (⌘])")
        #expect(controller.up.toolTip == "Up to “alex” (⌘↑)")
        #expect(controller.refresh.toolTip == "Refresh “Documents2” (⌘R)")
        LocalizationOverride.withLanguage("de") { controller.update() }
        #expect(controller.back.toolTip?.hasPrefix("Zurück zu „Downloads2“") == true)
        #expect(controller.refresh.toolTip?.hasPrefix("„Documents2“ aktualisieren") == true)
    }

    @Test func buttonsPerformTheirCommandsFromTheNavigationBar() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, tab) = try await history(fixture, ["P1", "P2"])
        let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
        controller.back.primaryAction?()
        try await eventuallyOnMain { tab.location.folderURL?.chromePath == fixture.home + "/P1" }
        #expect(fixture.log.last(.goBack)?.surface == .navigationBar)
        try await fixture.waitUntilLoaded(tab)
        controller.update()
        #expect(controller.forward.isEnabled)
        #expect(controller.forward.accessibilityPerformPress())
        try await eventuallyOnMain { tab.location.folderURL?.chromePath == fixture.home + "/P2" }
    }

    @Test func historyMenusListRecentLocationsAndJump() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, tab) = try await history(fixture, ["HA", "HB", "HC", "HD"])
        let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
        let back = try #require(controller.historyMenu(.back))
        #expect(back.itemTitles == ["HC", "HB", "HA"])
        #expect(back.items.first?.toolTip == fixture.home + "/HC")
        let choice = try #require(back.items[1].representedObject as? HistoryMenuTarget.Choice)
        HistoryMenuTarget.shared.perform(choice, modifiers: [])
        try await eventuallyOnMain { tab.location.folderURL?.chromePath == fixture.home + "/HB" }
        try await fixture.waitUntilLoaded(tab)
        let forward = try #require(controller.historyMenu(.forward))
        #expect(forward.itemTitles == ["HC", "HD"])
        let again = try #require(controller.historyMenu(.back))
        #expect(again.itemTitles == ["HA"])
        let forwardChoice = try #require(forward.items[1].representedObject as? HistoryMenuTarget.Choice)
        HistoryMenuTarget.shared.perform(forwardChoice, modifiers: [.command])
        #expect(window.tabs.count == 2)
        #expect(window.activeTab?.location.folderURL?.chromePath == fixture.home + "/HD")
    }

    @Test func secondaryClickAndShowMenuOpenTheHistory() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _) = try await history(fixture, ["SA", "SB"])
        let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
        controller.update()
        #expect(controller.back.accessibilityPerformShowMenu())
        #expect(fixture.popper.lastMenu?.itemTitles == ["SA"])
        controller.showHistoryMenu(.forward)
        #expect(fixture.popper.menus.count == 1)
    }

    @Test func refreshTurnsIntoStopWhileALocationLoads() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, tab) = try await history(fixture, ["Quick"])
        fixture.folders(["Stuck"])
        let gate = fixture.fileSystem.holdListing(of: fixture.home + "/Stuck")
        let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
        let navigation = Task { await tab.navigate(to: fixture.location("Stuck")) }
        try await eventuallyOnMain { tab.isNavigating }
        controller.update()
        #expect(!controller.showsStop)
        fixture.scheduler.advance(by: 0.31)
        #expect(controller.showsStop)
        #expect(controller.refresh.controlLabel.label == CommandCatalog.title(of: .viewStop))
        controller.refresh.primaryAction?()
        try await eventuallyOnMain { fixture.log.last(.viewStop) != nil }
        gate.open()
        _ = await navigation.value
        try await eventuallyOnMain { !tab.isNavigating }
        controller.update()
        #expect(!controller.showsStop)
    }

    @Test func buttonsSpringOnlyWithSpringLoadedFolders() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _) = try await history(fixture, ["Spring1", "Spring2"])
        window.spring.system = { SystemSpringLoading(isEnabled: true, delay: 0.5) }
        let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
        #expect(controller.springOptions(for: .back) == [])
        try await fixture.set(true, for: AppSettings.Keys.filesDragSpringLoadedFolders)
        #expect(controller.springOptions(for: .back).contains(.enabled))
        #expect(controller.springOptions(for: .forward) == [])
    }

    @Test func identifiersForUITests() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _) = try await history(fixture, ["I1"])
        let controller = NavigationButtonsController(window: window, dependencies: fixture.dependencies)
        #expect(controller.buttons.map { $0.accessibilityIdentifier() } ==
                ["navigationBar.back", "navigationBar.forward", "navigationBar.up", "navigationBar.refresh"])
    }

    // MARK: Navigation bar layout (NAV-010, SRCH-001)

    @Test func splitterKeepsTheSearchFieldBetween140And600AndTheAddressBarAt200() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _) = try await history(fixture, ["Bar"])
        let bar = NavigationBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 1100, height: 36))
        bar.layoutSubtreeIfNeeded()
        #expect(bar.displayedSearchWidth == 240)
        bar.setSearchWidth(1000)
        bar.layoutSubtreeIfNeeded()
        #expect(bar.displayedSearchWidth == 600)
        #expect(bar.addressBar.frame.width >= 200)
        bar.setSearchWidth(10)
        bar.layoutSubtreeIfNeeded()
        #expect(bar.displayedSearchWidth == 140)
        #expect(bar.accessibilityRole() == .toolbar)
    }

    @Test func narrowWindowsCollapseTheSearchFieldToAMagnifier() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _) = try await history(fixture, ["Narrow"])
        let bar = NavigationBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 480, height: 36))
        bar.layoutSubtreeIfNeeded()
        #expect(bar.search.isCollapsed)
        #expect(!bar.search.collapsedButton.isHidden)
        #expect(bar.search.field.isHidden)
        #expect(bar.addressBar.frame.width >= 200)
        bar.search.focus()
        bar.layoutSubtreeIfNeeded()
        #expect(!bar.search.field.isHidden)
    }
}
