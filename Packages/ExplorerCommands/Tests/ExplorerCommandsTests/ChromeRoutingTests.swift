import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The commands that reach the window chrome through the Model's `ChromeControlling`
/// (CMD-336, MENUS-G20, NAV-063, PANE-021, PANE-025), Recents (NAV-076, D-33) and ⌘R in the
/// tree (PANE-037).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ChromeRoutingTests {
    private func setup(at path: String = "Documents") async throws -> (CommandFixture, WindowModel, RecordingChromeController) {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: path)
        return (fixture, window, fixture.chrome(window))
    }

    // MARK: CMD-336, MENUS-G20

    @Test(arguments: [ChromeArea.navigationPane, .commandBar, .statusBar, .tabStrip])
    func showContextMenuOpensTheFocusedChromeElementsMenu(_ area: ChromeArea) async throws {
        let (fixture, window, chrome) = try await setup()
        chrome.focus(area)
        #expect(fixture.state(.windowShowContextMenu).isEnabled)
        #expect(await fixture.perform(.windowShowContextMenu) == .performed)
        #expect(chrome.calls.last == "showContextMenuForFocusedElement")
        #expect(fixture.browser(window.activeTab)?.calls.contains("showContextMenu") != true)
    }

    @Test func showContextMenuInTheContentOpensTheItemsMenu() async throws {
        let (fixture, window, chrome) = try await setup()
        chrome.focus(.content)
        #expect(await fixture.perform(.windowShowContextMenu) == .performed)
        #expect(!chrome.calls.contains("showContextMenuForFocusedElement"))
        #expect(fixture.browser(window.activeTab)?.calls.last == "showContextMenu")
    }

    @Test func aChromeAreaWithoutAMenuFallsBackToTheTabOrTheItems() async throws {
        let (fixture, window, chrome) = try await setup()
        chrome.focusedElementHasContextMenu = false
        chrome.focus(.tabStrip)
        await fixture.perform(.windowShowContextMenu)
        #expect(chrome.calls.suffix(2) == ["showContextMenuForFocusedElement", "showTabContextMenu"])
        chrome.focus(.statusBar)
        await fixture.perform(.windowShowContextMenu)
        #expect(fixture.browser(window.activeTab)?.calls.last == "showContextMenu")
    }

    // MARK: NAV-063

    @Test func showAddressHistoryOpensTheDropDown() async throws {
        let (fixture, _, chrome) = try await setup()
        #expect(fixture.state(.addressShowHistory).isEnabled)
        #expect(await fixture.perform(.addressShowHistory, surface: .keyboard) == .performed)
        #expect(chrome.calls.last == "showAddressHistory")
        await fixture.perform(.addressEdit)
        #expect(chrome.calls.last == "focusAddressBar")
        #expect(chrome.addressBarRequests.last?.editing == true)
    }

    // MARK: PANE-021

    @Test func expandToCurrentFolderRevealsTheRowThroughTheChrome() async throws {
        let (fixture, _, chrome) = try await setup()
        #expect(await fixture.perform(.navExpandToCurrentFolder, surface: .keyboard) == .performed)
        let reveal = try #require(chrome.revealedInNavigationPane.last)
        #expect(reveal.location == fixture.location("Documents") && reveal.expandsTarget && reveal.focuses)
        #expect(chrome.focusedArea == .navigationPane)
        #expect(!chrome.calls.contains("focus"), "the chrome focused the row itself")
    }

    @Test func expandToCurrentFolderFallsBackToTheModelsTree() async throws {
        let (fixture, window, chrome) = try await setup()
        chrome.navigationPaneRevealsLocations = false
        await fixture.perform(.navExpandToCurrentFolder)
        #expect(chrome.calls.suffix(2) == ["revealInNavigationPane", "focus"])
        #expect(chrome.focusedArea == .navigationPane)
        #expect(window.navigationTree.visibleNodeID(for: fixture.location("Documents")) != nil, "the model's tree shows the row for the pane")
    }

    @Test func expandToCurrentFolderShowsTheHiddenPaneBeforeRevealing() async throws {
        let (fixture, _, chrome) = try await setup()
        try await fixture.set(false, for: AppSettings.Keys.uiNavigationPaneVisible)
        await fixture.perform(.navExpandToCurrentFolder)
        #expect(fixture.app.settings[AppSettings.Keys.uiNavigationPaneVisible], "the model mirrors the setting before the reveal")
        #expect(chrome.revealedInNavigationPane.last?.location == fixture.location("Documents"))
    }

    // MARK: PANE-025

    @Test func renameWithTheTreeFocusedRenamesTheSelectedNode() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let chrome = fixture.chrome(window)
        try await fixture.select(["Documents/a.txt"], in: window.activeTab)
        chrome.focus(.navigationPane)
        #expect(fixture.state(.fileRename).isEnabled)
        #expect(await fixture.perform(.fileRename, surface: .keyboard) == .performed)
        #expect(chrome.calls.last == "renameSelectedNavigationNode")
        #expect(window.activeTab?.rename.isEditing != true, "the item list does not rename")
        chrome.canRenameSelectedNavigationNode = false
        #expect(await fixture.perform(.fileRename) == .unavailable)
        chrome.focus(.content)
        #expect(await fixture.perform(.fileRename) == .performed)
        #expect(chrome.calls.last != "renameSelectedNavigationNode", "with the focus in the content the item is renamed")
    }

    // MARK: NAV-076, D-33

    @Test func recentsOpensHomeWithTheRecentSectionFocused() async throws {
        let (fixture, window, _) = try await setup()
        let tab = try #require(window.activeTab)
        #expect(fixture.state(.goRecents).isEnabled)
        #expect(await fixture.perform(.goRecents) == .performed)
        #expect(tab.location == .home)
        #expect(tab.requestedHomeSection == .recent)
        #expect(fixture.app.home.isExpanded(.recent))
    }

    @Test func recentsWithCommandOpensANewTab() async throws {
        let (fixture, window, _) = try await setup()
        let first = try #require(window.activeTab)
        await fixture.perform(.goRecents, modifiers: .command)
        #expect(window.tabs.count == 2)
        #expect(first.location == fixture.location("Documents"))
        #expect(window.activeTab?.location == .home)
        #expect(window.activeTab?.requestedHomeSection == .recent)
    }

    @Test func recentsIsDisabledWhileTheRecentSectionCannotBeShown() async throws {
        let (fixture, window, _) = try await setup()
        try await fixture.set(false, for: AppSettings.Keys.privacyShowRecentFiles)
        #expect(!fixture.state(.goRecents).isEnabled)
        #expect(await fixture.perform(.goRecents) == .unavailable)
        #expect(window.activeTab?.location == fixture.location("Documents"))
    }

    @Test func recentsWithoutAWindowOpensOne() async throws {
        let fixture = try await CommandFixture.make()
        #expect(await fixture.perform(.goRecents) == .performed)
        let window = try #require(fixture.app.windows.first)
        #expect(window.activeTab?.location == .home)
        #expect(window.activeTab?.requestedHomeSection == .recent)
    }

    // MARK: PANE-037

    @Test func refreshAlsoRelistsTheExpandedTreeNodes() async throws {
        let (fixture, window, _) = try await setup()
        fixture.folder("Documents/Projects")
        let tree = window.navigationTree
        await tree.waitUntilReady()
        let documents = try #require(tree.visibleNodeID(for: fixture.location("Documents")))
        await tree.expandAndWait(documents)
        fixture.fileSystem.resetCounters()
        #expect(await fixture.perform(.viewRefresh) == .performed)
        let path = fixture.url("Documents").commandPath
        try await eventuallyOnMain("the tree lists Documents again") {
            fixture.fileSystem.listedFolderPaths.filter { $0 == path }.count >= 2
        }
    }
}
