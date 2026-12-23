import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Find Command or Folder… (PAL-001, PAL-005): the panel, and what its entries open.
@MainActor
@Suite(.timeLimit(.minutes(5)), .limitedConcurrency) struct CommandFinderCommandsTests {
    @Test func theCommandShowsThePanelOfTheActiveWindow() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        #expect(fixture.state(.goFindCommandOrFolder).isEnabled)
        #expect(await fixture.perform(.goFindCommandOrFolder, surface: .keyboard) == .performed)
        #expect(fixture.chrome(window).commandFinderTexts == [""])
    }

    @Test func aFolderOpensInTheTabOrInANewOne() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        #expect(await fixture.perform(.goFindCommandOrFolder, payload: .location(fixture.location("Downloads"))) == .performed)
        #expect(window.tabs.count == 1 && tab.location == fixture.location("Downloads"))
        #expect(await fixture.perform(.goFindCommandOrFolder, modifiers: .command, payload: .location(fixture.location("Music"))) == .performed)
        #expect(window.tabs.count == 2)
        #expect(window.activeTab?.location == fixture.location("Music"), "the new tab is shown")
        #expect(fixture.chrome(window).commandFinderTexts.isEmpty)
    }

    @Test func anOpenTabIsShownInItsWindow() async throws {
        let fixture = try await CommandFixture.make()
        let first = try await fixture.openWindow(at: "Documents")
        let hidden = first.openTab(at: fixture.location("Pictures"), activate: false)
        try await fixture.openWindow(at: "Downloads")
        var activated: [UUID] = []
        fixture.app.onWindowActivationRequested = { activated.append($0.id) }
        #expect(await fixture.perform(.goFindCommandOrFolder, payload: .tab(hidden.id)) == .performed)
        #expect(first.activeTab === hidden)
        #expect(activated == [first.id])
        #expect(await fixture.perform(.goFindCommandOrFolder, payload: .tab(UUID())) == .unavailable, "closed in the meantime")
    }

    @Test func aFavoriteOpensWithItsApp() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["Report.txt"], in: "Documents")
        try await fixture.openWindow(at: "Documents")
        #expect(await fixture.perform(.goFindCommandOrFolder, payload: .url(fixture.url("Documents/Report.txt"))) == .performed)
        #expect(!fixture.fakes.applications.opened.isEmpty)
    }

    /// PAL-004: the lists of the menus that are filled when they open have entries the finder can run.
    @Test func theFilledMenusHaveEntriesWithPayloads() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        // Sort By lists only the visible columns that have no menu item of their own.
        await fixture.perform(.viewLayoutDetails)
        await fixture.perform(.columnToggle, payload: .property(.title))
        let context = fixture.context()
        let lists = CommandFinderCatalog.menuBar(preset: .windows).lists
        for source in [MenuLayout.DynamicSource.templates, .sortColumns, .columns] {
            let list = try #require(lists.first { $0.source == source }, "\(source)")
            let entries = await fixture.handlers.menus.entries(for: source, parent: list.command, in: context).filter { $0.kind == .item && $0.isEnabled }
            #expect(entries.contains { $0.command != nil && $0.payload != nil && !$0.title.isEmpty }, "\(source)")
        }
    }
}
