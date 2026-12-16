import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Clear MacExplorer History… and the Dock menu (NAV-064, CMD-044, TAB-051): after the
    /// history is cleared — confirmed in the sheet, or with ⌥ held, which skips it — the Dock menu
    /// that `applicationDockMenu(_:)` returns lists no frequent folders any more, while the pinned
    /// folders stay; cancelling the sheet keeps everything.
    @Suite(.timeLimit(.minutes(2))) struct HistoryE2ETests {
        /// The titles of the folders the Dock menu's Frequent Folders submenu lists.
        static func frequentTitles(_ menu: NSMenu) -> [String] {
            menu.items.first { ($0.representedObject as? MenuItemCommand)?.command == .goFrequentFolders }?.submenu?.items.map(\.title) ?? []
        }

        /// The titles of the folders the Dock menu's Pinned Folders submenu lists.
        static func pinnedTitles(_ menu: NSMenu) -> [String] {
            menu.items.first { ($0.representedObject as? MenuItemCommand)?.command == .goPinnedFolders }?.submenu?.items.map(\.title) ?? []
        }

        /// The Dock menu the app delegate hands to the Dock, after its folder lists were refreshed
        /// until `condition` holds (bounded).
        static func dockMenu(_ fixture: AppTestFixture, until condition: (NSMenu) -> Bool) async throws -> NSMenu {
            let delegate = try #require(NSApp.delegate as? AppDelegate)
            let dock = try #require(fixture.environment.dockMenu)
            let deadline = ContinuousClock.now.advanced(by: .seconds(10))
            var menu = try #require(delegate.applicationDockMenu(NSApp))
            while !condition(menu), ContinuousClock.now < deadline {
                await dock.refresh()?.value
                menu = try #require(delegate.applicationDockMenu(NSApp))
            }
            return menu
        }

        /// A fixture served by the app delegate (its Dock menu), with two frequently visited
        /// folders that the Dock menu lists.
        static func fixtureWithFrequentFolders() async throws -> AppTestFixture {
            let fixture = try await AppTestFixture.make()
            try fixture.adoptInDelegate()
            let folders = [try fixture.folder("Documents/Projects"), try fixture.folder("Documents/Invoices")]
            for folder in folders {
                for _ in 0..<3 { _ = await fixture.app.stores.recentItems.recordFolderVisit(folder, origin: .user) }
            }
            try await fixture.openWindow(at: fixture.home)
            let menu = try await dockMenu(fixture) { Set(frequentTitles($0)).isSuperset(of: ["Projects", "Invoices"]) }
            #expect(Set(frequentTitles(menu)).isSuperset(of: ["Projects", "Invoices"]), "the Dock menu lists the frequent folders first: \(frequentTitles(menu))")
            return fixture
        }

        /// NAV-064: confirming the sheet clears the history, and the Dock menu then lists no
        /// frequent folders; the pins stay.
        @Test func confirmingTheSheetEmptiesTheDockMenusFrequentFolders() async throws {
            let fixture = try await Self.fixtureWithFrequentFolders()
            defer { fixture.tearDown() }
            let pinsBefore = Self.pinnedTitles(try await Self.dockMenu(fixture) { !Self.pinnedTitles($0).isEmpty })
            fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
            #expect(await fixture.app.dispatcher.perform(.toolsClearHistory) == .cancelled)
            let kept = try await Self.dockMenu(fixture) { _ in true }
            #expect(Set(Self.frequentTitles(kept)).isSuperset(of: ["Projects", "Invoices"]), "Cancel changes nothing")

            fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "clear") }
            #expect(await fixture.app.dispatcher.perform(.toolsClearHistory) == .performed)
            let cleared = try await Self.dockMenu(fixture) { Self.frequentTitles($0).isEmpty }
            #expect(Self.frequentTitles(cleared).isEmpty, "the Dock menu lists no frequent folders after Clear History: \(Self.frequentTitles(cleared))")
            let frequentItem = cleared.items.first { ($0.representedObject as? MenuItemCommand)?.command == .goFrequentFolders }
            #expect(frequentItem?.isEnabled == false, "an empty Frequent Folders submenu is disabled")
            #expect(Self.pinnedTitles(cleared) == pinsBefore, "pinned folders are kept")
        }

        /// NAV-064: ⌥ skips the sheet; the Dock menu is emptied all the same.
        @Test func optionClickClearsWithoutTheSheetAndEmptiesTheDockMenu() async throws {
            let fixture = try await Self.fixtureWithFrequentFolders()
            defer { fixture.tearDown() }
            let alertsBefore = fixture.dialogs.calls.filter { if case .showAlert = $0 { true } else { false } }.count
            #expect(await fixture.app.dispatcher.perform(.toolsClearHistory, modifiers: [.option]) == .performed)
            let alertsAfter = fixture.dialogs.calls.filter { if case .showAlert = $0 { true } else { false } }.count
            #expect(alertsAfter == alertsBefore, "⌥ clears without asking")
            let cleared = try await Self.dockMenu(fixture) { Self.frequentTitles($0).isEmpty }
            #expect(Self.frequentTitles(cleared).isEmpty, "the Dock menu lists no frequent folders after ⌥-Clear History: \(Self.frequentTitles(cleared))")
        }

        /// Settings ▸ Privacy ▸ Clear MacExplorer History… goes through the same model call.
        @Test func clearingFromSettingsEmptiesTheDockMenuToo() async throws {
            let fixture = try await Self.fixtureWithFrequentFolders()
            defer { fixture.tearDown() }
            fixture.app.clearHistory()
            let cleared = try await Self.dockMenu(fixture) { Self.frequentTitles($0).isEmpty }
            #expect(Self.frequentTitles(cleared).isEmpty)
        }
    }
}
