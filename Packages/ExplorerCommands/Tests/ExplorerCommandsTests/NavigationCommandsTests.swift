import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The navigation pane commands (PANE-003, PANE-017, PANE-021, PANE-023, PANE-036, MAC-G020,
/// MAC-G030).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct NavigationCommandsTests {
    private func setup(at path: String = "Documents") async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: path)
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: PANE-017, PANE-036

    @Test func rootToggleCommandsFlipTheirPaneSettings() async throws {
        let (fixture, _, _) = try await setup()
        for (command, key) in NavigationPaneCommands.paneToggles {
            let before = fixture.app.settings[key]
            #expect(fixture.state(command).isChecked == before, "\(command)")
            #expect(await fixture.perform(command, surface: .contextMenu) == .performed)
            try await fixture.waitForSetting(key, !before)
            #expect(fixture.state(command).isChecked == !before, "\(command) shows the new check mark")
        }
    }

    @Test func showLibrariesTurnsTheLibrariesRootOnAndOff() async throws {
        let (fixture, _, _) = try await setup()
        #expect(!fixture.app.settings[AppSettings.Keys.navigationPaneShowLibraries], "absent by default (PANE-011)")
        await fixture.perform(.navShowLibraries)
        try await fixture.waitForSetting(AppSettings.Keys.navigationPaneShowLibraries, true)
        await fixture.perform(.navShowLibraries)
        try await fixture.waitForSetting(AppSettings.Keys.navigationPaneShowLibraries, false)
    }

    @Test func navigationPaneSettingsOpensTheNavigationTab() async throws {
        let (fixture, _, _) = try await setup()
        #expect(await fixture.perform(.navSettings) == .performed)
        guard case .showSettings(let tab)? = fixture.dialogs.calls.last else {
            Issue.record("expected Settings")
            return
        }
        #expect(tab == .navigation)
    }

    // MARK: PANE-021

    @Test func expandToCurrentFolderRevealsThePinnedFolderAndFocusesTheTree() async throws {
        let (fixture, window, _) = try await setup()
        let tree = window.navigationTree
        await tree.waitUntilReady()
        // A chrome without the row leaves the reveal to the model's tree (the chrome's own
        // reveal is covered by ChromeRoutingTests).
        fixture.chrome(window).navigationPaneRevealsLocations = false
        #expect(fixture.state(.navExpandToCurrentFolder).isEnabled)
        #expect(await fixture.perform(.navExpandToCurrentFolder, surface: .keyboard) == .performed)
        #expect(fixture.chrome(window).calls.last == "focus")
        #expect(fixture.chrome(window).focusedArea == .navigationPane)
        let pinRow = tree.visibleNodeID(for: fixture.location("Documents"))
        #expect(pinRow != nil, "the Documents pin shows the current folder")
    }

    @Test func expandToCurrentFolderShowsAHiddenPaneFirst() async throws {
        let (fixture, window, _) = try await setup(at: "")
        try await fixture.set(false, for: AppSettings.Keys.uiNavigationPaneVisible)
        try await fixture.openWindow(at: .home)
        let homeWindow = try #require(fixture.app.keyWindow)
        #expect(await fixture.perform(.navExpandToCurrentFolder) == .performed)
        try await fixture.waitForSetting(AppSettings.Keys.uiNavigationPaneVisible, true)
        #expect(fixture.chrome(homeWindow).focusedArea == .navigationPane)
        _ = window
    }

    @Test func expandToCurrentFolderOfASearchRevealsTheSearchedFolder() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.files(["report.pdf"], in: "Documents")
        await tab.search.search("report", commit: true)
        #expect(NavigationPaneCommands.revealTarget(of: tab) == fixture.location("Documents"))
    }

    // MARK: PANE-018, PANE-022, PANE-023

    @Test func expandAndCollapseActOnThePayloadNode() async throws {
        let (fixture, window, _) = try await setup()
        let tree = window.navigationTree
        await tree.waitUntilReady()
        let thisMac = NavigationTreeModel.RootID.thisMac
        let payload = CommandPayload.string(thisMac)
        #expect(fixture.state(.navExpand, surface: .keyboard, payload: payload).isEnabled)
        #expect(!fixture.state(.navCollapse, surface: .keyboard, payload: payload).isEnabled)
        #expect(await fixture.perform(.navExpand, surface: .keyboard, payload: payload) == .performed)
        #expect(tree.isExpanded(thisMac))
        #expect(!fixture.state(.navExpand, surface: .keyboard, payload: payload).isEnabled)
        #expect(await fixture.perform(.navCollapse, surface: .keyboard, payload: payload) == .performed)
        #expect(!tree.isExpanded(thisMac))
    }

    @Test func nodeCommandsAreDisabledWhileThePaneIsHidden() async throws {
        let (fixture, _, _) = try await setup()
        try await fixture.set(false, for: AppSettings.Keys.uiNavigationPaneVisible)
        #expect(!fixture.state(.navExpand, payload: .string(NavigationTreeModel.RootID.thisMac)).isEnabled)
    }

    @Test func expandAllBelowExpandsEveryDescendantOfAFolderNode() async throws {
        let (fixture, window, tab) = try await setup()
        fixture.folder("Documents/A")
        fixture.folder("Documents/A/B")
        fixture.folder("Documents/A/B/C")
        let tree = window.navigationTree
        await tree.waitUntilReady()
        let pin = try #require(tree.visibleNodeID(for: tab.location))
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationPin, clickedLocation: tab.location)
        #expect(fixture.app.dispatcher.state(of: .navExpandAll, in: context).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.navExpandAll, in: context) == .performed)
        #expect(tree.isExpanded(pin))
        let a = try #require(tree.children(of: pin).first { $0.item.name == "A" })
        #expect(tree.isExpanded(a.id), "recursive")
        #expect(fixture.app.dispatcher.state(of: .navCollapseAll, in: context).isEnabled)
        await fixture.app.dispatcher.perform(.navCollapseAll, in: context)
        #expect(!tree.isExpanded(pin))
        #expect(!tree.isExpanded(a.id))
    }

    // MARK: PANE-006

    @Test func restoreDefaultPinnedFoldersReaddsMissingDefaults() async throws {
        let (fixture, _, _) = try await setup()
        let store = fixture.app.stores.quickAccess
        let desktop = fixture.folderURL("Desktop")
        _ = store.unpin(desktop)
        #expect(!store.isPinned(desktop))
        #expect(await fixture.perform(.navResetDefaultPins) == .performed)
        #expect(store.isPinned(desktop))
    }

    // MARK: MAC-G030

    @Test func importFinderFavoritesPinsOnlyNewFoldersAfterAConfirmation() async throws {
        let (fixture, _, _) = try await setup()
        let projects = try fixture.realFolder("Projects")
        let documents = fixture.folderURL("Documents")
        fixture.tools.state.update {
            $0.favorites = [FinderFavorite(name: "Projects", url: projects.url, isAvailable: true), FinderFavorite(name: "Documents", url: documents, isAvailable: true)]
        }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "import") }
        #expect(await fixture.perform(.navImportFinderFavorites) == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        #expect(request.informativeText == "• Projects", "Documents is already pinned")
        #expect(fixture.app.stores.quickAccess.isPinned(projects.url))
        // A second run adds nothing and asks nothing.
        let calls = fixture.dialogs.calls.count
        #expect(await fixture.perform(.navImportFinderFavorites) == .performed)
        #expect(fixture.dialogs.calls.count == calls)
    }

    /// MAC-G030, MAC-G031: the checklist lists the new favourites (Finder order and names, all
    /// checked), the Locations rows preset to Finder's state and the server rows with their
    /// counts; unchecked rows change nothing, checked ones are pinned, shown and imported
    /// without duplicates or credentials.
    @Test func importFinderSidebarShowsTheChecklistAndAppliesTheCheckedRows() async throws {
        let (fixture, window, _) = try await setup()
        let projects = try fixture.realFolder("Projects")
        let invoices = try fixture.realFolder("Invoices")
        let knownServer = try #require(URL(string: "smb://known"))
        fixture.app.stores.networkLocations.addFavoriteServer(knownServer)
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneShowNetwork)
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneShowTrash)
        let media = try #require(URL(string: "smb://nas/media"))
        let known = try #require(URL(string: "smb://known"))
        let archive = try #require(URL(string: "nfs://archive/export"))
        let sidebar = FinderSidebarImport(
            favorites: [FinderFavorite(name: "Projekte", url: projects.url, isAvailable: true), FinderFavorite(name: "Invoices", url: invoices.url, isAvailable: true),
                        FinderFavorite(name: "Dokumente", url: fixture.folderURL("Documents"), isAvailable: true)],
            locations: [FinderLocationSetting(settingKey: "navigation.pane.showNetwork", title: "Network", isShownInFinder: true),
                        FinderLocationSetting(settingKey: "navigation.pane.showTrash", title: "Trash", isShownInFinder: false)],
            serverFavorites: [media, known], recentServers: [archive]
        )
        fixture.tools.state.update { $0.sidebarImport = sidebar }
        fixture.panels.checklistAnswer = .chosen([FinderImportOffer.favoriteID(0), FinderImportOffer.locationID("navigation.pane.showNetwork"),
                                                  FinderImportOffer.serverFavoritesID])
        #expect(await fixture.perform(.navImportFinderFavorites) == .performed)
        let request = try #require(fixture.panels.checklistRequests.first)
        #expect(request.title == CommandTexts.finderImportTitle)
        #expect(request.cancelTitle == AlertButton.cancel.title, "Cancel from the menus")
        #expect(request.groups.map(\.id) == ["favorites", "locations", "servers"])
        #expect(request.groups[0].rows.map(\.title) == ["Projekte", "Invoices"], "Documents is already pinned")
        #expect(request.groups[0].rows.allSatisfy { $0.isChecked })
        #expect(request.groups[1].rows.map(\.isChecked) == [true, false], "preset to Finder's state")
        #expect(request.groups[2].rows.map(\.id) == [FinderImportOffer.serverFavoritesID, FinderImportOffer.recentServersID])
        LocalizationOverride.withLanguage("en") {
            #expect(FinderSidebarImport(serverFavorites: [URL(filePath: "/a")]).serverFavoritesRowTitle == "Server favorites (1)")
            #expect(CommandTexts.finderImportTitle == "Bring your Finder favorites?")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.finderImportTitle == "Finder-Favoriten übernehmen?")
            #expect(CommandTexts.finderImportLocationsGroup == "Orte")
        }
        #expect(fixture.app.stores.quickAccess.isPinned(projects.url))
        #expect(!fixture.app.stores.quickAccess.isPinned(invoices.url), "unchecked")
        try await fixture.waitForSetting(AppSettings.Keys.navigationPaneShowNetwork, true)
        #expect(!fixture.app.settings[AppSettings.Keys.navigationPaneShowTrash], "an unchecked row leaves its setting unchanged")
        let store = fixture.app.stores.networkLocations
        #expect(store.favoriteServers.map(\.absoluteString) == ["smb://known", "smb://nas/media"], "no duplicates")
        #expect(store.recentServers.isEmpty, "the unchecked recent servers stay out")
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.finderFavoritesImported(1))
    }

    /// MAC-G030: from onboarding the checklist offers Skip, and a sidebar that cannot be read is
    /// skipped without any message.
    @Test func onboardingSkipsAnUnreadableSidebarSilently() async throws {
        let (fixture, window, _) = try await setup()
        let onboarding = CommandContext(app: fixture.app, surface: .dialog, items: [])
        fixture.tools.state.update { $0.favorites = nil }
        #expect(await fixture.app.dispatcher.perform(.navImportFinderFavorites, in: onboarding) == .performed)
        #expect(fixture.app.feedback.message(for: window.id) == nil)
        #expect(fixture.dialogs.calls.isEmpty)
        let projects = try fixture.realFolder("Projects")
        fixture.tools.state.update { $0.favorites = [FinderFavorite(name: "Projects", url: projects.url, isAvailable: true)] }
        fixture.panels.checklistAnswer = .cancelled
        #expect(await fixture.app.dispatcher.perform(.navImportFinderFavorites, in: onboarding) == .cancelled)
        #expect(fixture.panels.checklistRequests.last?.cancelTitle == CommandTexts.skipButton)
        #expect(!fixture.app.stores.quickAccess.isPinned(projects.url))
    }

    @Test func importFinderFavoritesReportsAnUnreadableSidebar() async throws {
        let (fixture, window, _) = try await setup()
        fixture.tools.state.update { $0.favorites = nil }
        #expect(await fixture.perform(.navImportFinderFavorites) == .performed)
        #expect(fixture.app.feedback.message(for: window.id)?.kind == .error)
    }

    // MARK: MAC-G020

    @Test func removeFromNavigationPaneHidesATagRow() async throws {
        let (fixture, window, tab) = try await setup()
        let store = fixture.app.stores.tags
        _ = store.add("Work", color: .blue, showInSidebar: true)
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationTag, clickedLocation: .tag(TagRef(name: "Work")))
        #expect(fixture.app.dispatcher.state(of: .navRemoveFromNavigationPane, in: context).isEnabled)
        await fixture.app.dispatcher.perform(.navRemoveFromNavigationPane, in: context)
        #expect(store.entry(named: "Work")?.showInSidebar == false)
        #expect(fixture.app.dispatcher.state(of: .navRemoveFromNavigationPane, in: context).isHidden)
    }

    @Test func removeFromNavigationPaneIsHiddenOnFolderNodes() async throws {
        let (fixture, window, tab) = try await setup()
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationFolder, clickedLocation: tab.location)
        #expect(fixture.app.dispatcher.state(of: .navRemoveFromNavigationPane, in: context).isHidden)
    }
}

/// Move Up / Move Down of Quick access pins (PANE-028, A11Y-G043).
extension ReorderCommandsTests {
    @Test func movePinUpAndDownReorderQuickAccessAndAnnounceThePosition() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let store = fixture.app.stores.quickAccess
        let documents = fixture.folderURL("Documents")
        let before = try #require(store.pin(for: documents).flatMap { store.index(of: $0.id) })
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationPin, clickedLocation: .folder(at: documents))
        #expect(fixture.app.dispatcher.state(of: .navMovePinUp, in: context).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.navMovePinUp, in: context) == .performed)
        let after = try #require(store.pin(for: documents).flatMap { store.index(of: $0.id) })
        #expect(after == before - 1)
        let name = fixture.app.displayName(ofFolder: documents)
        #expect(fixture.postedAnnouncements().contains(CommandTexts.itemMoved(name, position: after + 1, of: store.pins.count)))
        await fixture.app.dispatcher.perform(.navMovePinDown, in: context)
        #expect(store.pin(for: documents).flatMap { store.index(of: $0.id) } == before)
    }

    @Test func movePinIsDisabledAtTheEndsAndHiddenOffPins() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let store = fixture.app.stores.quickAccess
        let first = try #require(store.pins.first)
        let last = try #require(store.pins.last)
        func context(for pin: QuickAccessPin) -> CommandContext {
            let location: Location = if case .location(let target) = pin.target { target } else { .folder(at: URL(filePath: pin.target.bookmark?.path ?? "/")) }
            return fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationPin, clickedLocation: location)
        }
        #expect(!fixture.app.dispatcher.state(of: .navMovePinUp, in: context(for: first)).isEnabled)
        #expect(!fixture.app.dispatcher.state(of: .navMovePinDown, in: context(for: last)).isEnabled)
        let folder = fixture.folder("Documents/NotPinned")
        let other = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationFolder, clickedLocation: .folder(at: folder.url))
        #expect(fixture.app.dispatcher.state(of: .navMovePinUp, in: other).isHidden)
    }

    /// PANE-169: a heading's section moves past the listed ones; Restore Default Section Order undoes it.
    @Test func moveSectionUpAndDownReorderTheSectionsAndAnnounceThePosition() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tree = window.navigationTree, dispatcher = fixture.app.dispatcher
        func context(_ nodeID: String?) -> CommandContext {
            var context = dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .serversHeader)
            context.payload = nodeID.map(CommandPayload.string)
            return context
        }
        let servers = context(NavigationTreeModel.serversHeadingID)
        #expect(!dispatcher.state(of: .navMoveSectionDown, in: servers).isEnabled && !dispatcher.state(of: .navMoveSectionDown, in: servers).isHidden)
        #expect(!dispatcher.state(of: .navResetSectionOrder, in: servers).isEnabled)
        #expect(await dispatcher.perform(.navMoveSectionUp, in: servers) == .performed)
        #expect(tree.sectionSpans.map(\.section).suffix(2) == [.servers, .workspaces])
        let count = tree.sectionSpans.count
        #expect(fixture.postedAnnouncements().contains(CommandTexts.itemMoved(NavigationSection.servers.title, position: count - 1, of: count)))
        #expect(dispatcher.state(of: .navMoveSectionDown, in: servers).isEnabled)
        for other in [nil, NavigationTreeModel.RootID.thisMac] {
            #expect(dispatcher.state(of: .navMoveSectionUp, in: context(other)).isHidden, "no heading was clicked")
        }
        #expect(dispatcher.state(of: .navResetSectionOrder, in: servers).isEnabled)
        #expect(await dispatcher.perform(.navResetSectionOrder, in: servers) == .performed)
        #expect(fixture.app.navigationSectionOrder.isStandard)
    }

    @Test func movePinFromTheMenuBarMovesThePinOfTheCurrentFolder() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        let store = fixture.app.stores.quickAccess
        let documents = fixture.folderURL("Documents")
        let before = try #require(store.pin(for: documents).flatMap { store.index(of: $0.id) })
        #expect(await fixture.perform(.navMovePinDown) == .performed)
        #expect(store.pin(for: documents).flatMap { store.index(of: $0.id) } == before + 1)
    }
}
