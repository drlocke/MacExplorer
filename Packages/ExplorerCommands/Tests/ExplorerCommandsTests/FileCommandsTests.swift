import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// New Window (TAB-030, NAV-121), Quick access pins (PANE-043), Favorites (PANE-045), Recent
/// (PANE-047) and node targets (PANE-025, PANE-029).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct FileCommandsTests {
    // MARK: TAB-030, NAV-121

    @Test func newWindowShowsTheCurrentFolderWithAnEmptyHistory() async throws {
        let fixture = try await CommandFixture.make()
        fixture.folder("Projects")
        let window = try await fixture.openWindow(at: "Projects")
        await window.activeTab?.navigate(to: fixture.location("Documents"))
        #expect(await fixture.perform(.fileNewWindow) == .performed)
        #expect(fixture.app.windows.count == 2)
        let newWindow = try #require(fixture.app.windows.first, "new windows are registered frontmost")
        #expect(newWindow.activeTab?.location.folderURL?.lastPathComponent == "Documents")
        #expect(newWindow.activeTab?.history.back.isEmpty == true)
    }

    @Test func newWindowFromASearchShowsTheScopeFolder() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        await window.activeTab?.search.search("report", commit: true)
        await fixture.perform(.fileNewWindow)
        #expect(fixture.app.windows.first?.activeTab?.location.folderURL?.lastPathComponent == "Documents")
    }

    @Test func newWindowWithTheStartLocationSetting() async throws {
        let fixture = try await CommandFixture.make(settings: [AppSettings.Keys.generalNewWindowOpens.name: .string("startLocation"),
                                                              AppSettings.Keys.generalStartLocation.name: .string("downloads")])
        try await fixture.openWindow(at: "Documents")
        await fixture.perform(.fileNewWindow)
        #expect(fixture.app.windows.first?.activeTab?.location.folderURL?.lastPathComponent == "Downloads")
    }

    @Test func newWindowWithoutAnyWindowOpensTheStartLocation() async throws {
        let fixture = try await CommandFixture.make()
        #expect(await fixture.perform(.fileNewWindow, surface: .dockMenu) == .performed)
        #expect(fixture.app.windows.count == 1)
    }

    // MARK: PANE-043

    @Test func pinAndUnpinFoldersFromTheSelection() async throws {
        let fixture = try await CommandFixture.make()
        try fixture.realFolder("Projects")
        try fixture.realFolder("Work")
        fixture.fileSystem.addFile(fixture.home + "/a.txt")
        let window = try await fixture.openWindow(at: "")
        let tab = try #require(window.activeTab)
        let pinsBefore = fixture.app.stores.quickAccess.pins.count
        try await fixture.select(["a.txt"], in: tab)
        #expect(!fixture.state(.filePinToQuickAccess).isEnabled, "files cannot be pinned")
        try await fixture.select(["Projects", "Work"], in: tab)
        let state = fixture.state(.filePinToQuickAccess)
        #expect(state.isEnabled && !state.isChecked)
        #expect(await fixture.perform(.filePinToQuickAccess) == .performed)
        #expect(fixture.app.stores.quickAccess.pins.count == pinsBefore + 2)
        #expect(fixture.app.stores.quickAccess.isPinned(fixture.folderURL("Projects")))
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.filePinToQuickAccess, in: fixture.context()) == "Unpin from Quick Access")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(fixture.title(.filePinToQuickAccess, in: fixture.context()) == "Von Schnellzugriff lösen")
        }
        await fixture.perform(.filePinToQuickAccess)
        #expect(fixture.app.stores.quickAccess.pins.count == pinsBefore)
    }

    @Test func pinningAndUnpinningAreOneUndoStepEach() async throws {
        let fixture = try await CommandFixture.make()
        try fixture.realFolder("Projects")
        try fixture.realFolder("Work")
        let window = try await fixture.openWindow(at: "")
        let tab = try #require(window.activeTab)
        let store = fixture.app.stores.quickAccess
        let before = store.pins.map(\.id)
        try await fixture.select(["Projects", "Work"], in: tab)
        await fixture.perform(.filePinToQuickAccess)
        #expect(store.pins.count == before.count + 2)
        #expect(fixture.app.undo.undoActionName == CommandTexts.actionName(of: .filePinToQuickAccess), "PANE-043: Edit ▸ Undo Pin to Quick Access")
        _ = await fixture.app.undo.undo()
        #expect(store.pins.map(\.id) == before, "the undo removes both pins")
        _ = await fixture.app.undo.redo()
        #expect(store.pins.count == before.count + 2, "the redo pins them again")
        let pinned = store.pins.map(\.id)
        await fixture.perform(.filePinToQuickAccess)
        #expect(store.pins.map(\.id) == before)
        #expect(fixture.app.undo.undoActionName == CommandTexts.actionName(of: .filePinToQuickAccess, variant: .alternate))
        _ = await fixture.app.undo.undo()
        #expect(store.pins.map(\.id) == pinned, "the pins return to their positions")
    }

    @Test func pinTheCurrentFolderOrAClickedTabButNotHome() async throws {
        let fixture = try await CommandFixture.make()
        try fixture.realFolder("Projects")
        let window = try await fixture.openWindow(at: "Projects")
        #expect(await fixture.perform(.filePinToQuickAccess) == .performed)
        #expect(fixture.app.stores.quickAccess.isPinned(fixture.folderURL("Projects")))
        let home = window.openTab(at: .home, activate: false)
        let menu = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .tab, clickedTabID: home.id)
        #expect(!fixture.app.dispatcher.state(of: .filePinToQuickAccess, in: menu).isEnabled, "Home is not pinnable")
        let trash = window.openTab(at: .trash, activate: false)
        let trashMenu = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .tab, clickedTabID: trash.id)
        #expect(await fixture.app.dispatcher.perform(.filePinToQuickAccess, in: trashMenu) == .performed)
        #expect(fixture.app.stores.quickAccess.isPinned(Location.trash))
    }

    // MARK: MAC-G032

    /// Requests of the first-pin tip among the dialog calls.
    private func pinTips(_ fixture: CommandFixture) -> [AlertRequest] {
        fixture.dialogs.calls.compactMap { call in
            if case .showAlert(let request) = call, request.message == FinderSidebarWriter.firstPinTip { return request }
            return nil
        }
    }

    /// With default settings pinning never changes Finder's sidebar; the first pin of the session
    /// shows the tip with [Show in Finder] and [OK] and "Don't show again"; Show in Finder reveals
    /// the folder; the next pin shows nothing.
    @Test func theFirstPinShowsTheFinderSidebarTipOnce() async throws {
        let fixture = try await CommandFixture.make()
        let sidebar = RecordingFinderSidebar(passes: true)
        fixture.environment.finderSidebar = sidebar
        try fixture.realFolder("Projects")
        try fixture.realFolder("Work")
        let window = try await fixture.openWindow(at: "")
        let tab = try #require(window.activeTab)
        fixture.dialogs.alertResponse = { request in
            AlertResponse(buttonID: request.message == FinderSidebarWriter.firstPinTip ? "showInFinder" : (request.buttons.first?.id ?? "ok"))
        }
        try await fixture.select(["Projects"], in: tab)
        #expect(await fixture.perform(.filePinToQuickAccess) == .performed)
        let tip = try #require(pinTips(fixture).first)
        #expect(Set(tip.buttons.map(\.id)) == ["ok", "showInFinder"])
        #expect(tip.buttons.first { $0.id == "showInFinder" }?.title == CommandCatalog.title(of: .fileShowInFinder))
        #expect(tip.suppressionTitle == CommandTexts.dontShowAgain)
        #expect(fixture.finder.revealed.last?.map(\.lastPathComponent) == ["Projects"])
        #expect(sidebar.state.current.added.isEmpty && sidebar.state.current.selfTests == 0, "Finder's sidebar stays unchanged")
        try await fixture.select(["Work"], in: tab)
        #expect(await fixture.perform(.filePinToQuickAccess) == .performed)
        #expect(pinTips(fixture).count == 1, "once")
        LocalizationOverride.withLanguage("en") {
            #expect(FinderSidebarWriter.firstPinTip.hasPrefix("Folders pinned in MacExplorer don’t appear in Open and Save dialogs.")
                || FinderSidebarWriter.firstPinTip.hasPrefix("Folders pinned in MacExplorer don't appear in Open and Save dialogs."))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FinderSidebarWriter.firstPinTip.hasPrefix("In MacExplorer angeheftete Ordner erscheinen nicht"))
            #expect(CommandTexts.dontShowAgain == "Nicht mehr anzeigen")
        }
    }

    /// "Don't show again" is stored in `ui.dismissedTips`; the tip never reappears.
    @Test func dontShowAgainKeepsTheTipAway() async throws {
        let fixture = try await CommandFixture.make()
        try fixture.realFolder("Projects")
        let window = try await fixture.openWindow(at: "")
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "ok", suppressesFutureAlerts: true) }
        try await fixture.select(["Projects"], in: window.activeTab)
        await fixture.perform(.filePinToQuickAccess)
        try await eventuallyOnMain("the tip is dismissed") {
            fixture.app.settings[AppSettings.Keys.uiDismissedTips].contains(FileCommands.firstPinTipID)
        }
        let later = try await CommandFixture.make(settings: [AppSettings.Keys.uiDismissedTips.name: .array([.string(FileCommands.firstPinTipID)])])
        try later.realFolder("Work")
        let laterWindow = try await later.openWindow(at: "")
        try await later.select(["Work"], in: laterWindow.activeTab)
        await later.perform(.filePinToQuickAccess)
        #expect(pinTips(later).isEmpty)
    }

    /// Turning on `integrations.finder.addPinsToFinderSidebar` runs the self-test: a failing test
    /// turns the setting off again with "Finder's sidebar can't be changed on this Mac."; a
    /// passing one keeps it, and new folder pins are inserted into Finder's Favorites (no tip).
    @Test func turningOnFinderSidebarPinsRunsTheSelfTest() async throws {
        let fixture = try await CommandFixture.make()
        let sidebar = RecordingFinderSidebar(passes: false)
        fixture.environment.finderSidebar = sidebar
        try fixture.realFolder("Projects")
        let window = try await fixture.openWindow(at: "")
        let key = AppSettings.Keys.integrationsFinderAddPinsToFinderSidebar
        // The failing self-test turns the setting off again, possibly before a poll sees it on,
        // so the test writes it without waiting for `true` (that wait could never end).
        _ = fixture.app.stores.settings.set(true, for: key)
        try await eventuallyOnMain(timeout: .seconds(30), "the self-test ran") { sidebar.state.current.selfTests == 1 }
        try await eventuallyOnMain(timeout: .seconds(30), "the setting turns itself off") { !fixture.app.settings[key] }
        #expect(sidebar.state.current.selfTests == 1)
        try await eventuallyOnMain("the failure is shown") {
            fixture.dialogs.calls.contains { call in
                if case .showAlert(let request) = call { return request.message == FinderSidebarWriter.selfTestFailedMessage }
                return false
            }
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FinderSidebarWriter.selfTestFailedMessage == "Die Finder-Seitenleiste kann auf diesem Mac nicht geändert werden.")
        }
        sidebar.state.update { $0.passes = true }
        _ = fixture.app.stores.settings.set(true, for: key)
        try await eventuallyOnMain(timeout: .seconds(30), "the second self-test ran") { sidebar.state.current.selfTests == 2 }
        try await eventuallyOnMain(timeout: .seconds(30), "the setting stays on") { fixture.app.settings[key] }
        #expect(fixture.app.settings[key])
        try await fixture.select(["Projects"], in: window.activeTab)
        #expect(await fixture.perform(.filePinToQuickAccess) == .performed)
        #expect(sidebar.state.current.added.map(\.lastPathComponent) == ["Projects"])
        #expect(pinTips(fixture).isEmpty, "no tip while pins are mirrored")
    }

    /// SEARCH-G016: Pin to Quick Access in a tag view creates a Quick access tag item.
    @Test func pinningATagViewCreatesAQuickAccessTagItem() async throws {
        let fixture = try await CommandFixture.make()
        let red = Location.tag(TagRef(name: "Rot", color: .red))
        let window = await fixture.app.openWindow(at: red)
        fixture.attach(window)
        fixture.app.keyWindowID = window.id
        let state = fixture.state(.filePinToQuickAccess)
        #expect(state.isEnabled && !state.isChecked)
        #expect(await fixture.perform(.filePinToQuickAccess) == .performed)
        let store = fixture.app.stores.quickAccess
        #expect(store.isPinned(red))
        #expect(store.pins.contains { $0.target == .location(red) }, "a tag item, not a folder bookmark")
        #expect(fixture.state(.filePinToQuickAccess).isChecked)
    }

    @Test func removeFromQuickAccessHidesAFrequentFolder() async throws {
        let fixture = try await CommandFixture.make()
        try fixture.realFolder("Projects")
        let window = try await fixture.openWindow(at: .home)
        let folder = FileItem(url: fixture.folderURL("Projects"), kind: .folder)
        let context = CommandContext(app: fixture.app, window: window, items: [folder])
        #expect(fixture.app.dispatcher.state(of: .fileRemoveFromQuickAccess, in: context).isEnabled)
        await fixture.app.dispatcher.perform(.fileRemoveFromQuickAccess, in: context)
        #expect(fixture.app.stores.recentItems.isFrequentHidden(fixture.folderURL("Projects")))
        await fixture.perform(.fileRemoveFromQuickAccess, payload: .url(fixture.folderURL("Documents")))
        #expect(fixture.app.stores.recentItems.isFrequentHidden(fixture.folderURL("Documents")), "the ⌥ alternate of Go ▸ Frequent Folders")
    }

    // MARK: PANE-045, PANE-047

    @Test func favoritesToggleForFiles() async throws {
        let fixture = try await CommandFixture.make()
        _ = try fixture.temp.createFile("root/Users/alex/Documents/a.txt", contents: "a")
        fixture.files(["a.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/a.txt"], in: window.activeTab)
        #expect(await fixture.perform(.fileAddToFavorites) == .performed)
        #expect(fixture.app.stores.favorites.isFavorite(fixture.url("Documents/a.txt")))
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.fileAddToFavorites, in: fixture.context()) == "Remove from Favorites")
        }
        await fixture.perform(.fileAddToFavorites)
        #expect(!fixture.app.stores.favorites.isFavorite(fixture.url("Documents/a.txt")))
        try await fixture.select([], in: window.activeTab)
        #expect(!fixture.state(.fileAddToFavorites).isEnabled)
    }

    /// PANE-045: with `navigation.home.tagFavoriteFiles` on, adding a favorite applies the tag
    /// "Favorite" / „Favorit“ through a property job; off (the default) no tag is written.
    @Test func addingAFavoriteAppliesTheFavoriteTagWhenTheSettingIsOn() async throws {
        let fixture = try await CommandFixture.make(settings: [AppSettings.Keys.navigationHomeTagFavoriteFiles.name: .bool(true)])
        _ = try fixture.temp.createFile("root/Users/alex/Documents/a.txt", contents: "a")
        _ = try fixture.temp.createFile("root/Users/alex/Documents/b.txt", contents: "b")
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: window.activeTab)
        #expect(await fixture.perform(.fileAddToFavorites) == .performed)
        guard case .writeProperties(let targets, let changes)? = fixture.lastIntent else {
            Issue.record("expected a tag job")
            return
        }
        #expect(Set(targets.map(\.commandPath)) == [fixture.url("Documents/a.txt").commandPath, fixture.url("Documents/b.txt").commandPath])
        #expect(changes == [.addTags([FinderTag(name: FavoritesStore.favoriteTagName)])])
        #expect(LocalizationOverride.withLanguage("en") { FavoritesStore.favoriteTagName } == "Favorite")
        #expect(LocalizationOverride.withLanguage("de") { FavoritesStore.favoriteTagName } == "Favorit")
        let intents = fixture.jobs.intents.count
        await fixture.perform(.fileAddToFavorites)
        #expect(fixture.jobs.intents.count == intents, "removing a favorite writes no tag")
    }

    @Test func addingAFavoriteWritesNoTagByDefault() async throws {
        let fixture = try await CommandFixture.make()
        _ = try fixture.temp.createFile("root/Users/alex/Documents/a.txt", contents: "a")
        fixture.files(["a.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/a.txt"], in: window.activeTab)
        #expect(await fixture.perform(.fileAddToFavorites) == .performed)
        #expect(fixture.app.stores.favorites.isFavorite(fixture.url("Documents/a.txt")))
        #expect(fixture.jobs.intents.isEmpty)
    }

    @Test func removeFromRecentHidesTheFilesOnHome() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: .home)
        let file = FileItem(url: fixture.url("Documents/a.txt"), kind: .file)
        let context = CommandContext(app: fixture.app, window: window, items: [file])
        #expect(fixture.app.dispatcher.state(of: .fileRemoveFromRecent, in: context).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.fileRemoveFromRecent, in: context) == .performed)
        let folderWindow = try await fixture.openWindow(at: "Documents")
        let elsewhere = CommandContext(app: fixture.app, window: folderWindow, items: [file])
        #expect(!fixture.app.dispatcher.state(of: .fileRemoveFromRecent, in: elsewhere).isEnabled)
    }

    // MARK: PANE-025, PANE-029

    @Test func nodeCommandsActOnTheClickedNode() async throws {
        let fixture = try await CommandFixture.make()
        fixture.folder("Documents/Node")
        fixture.files(["a.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let node = try #require(tab.contents.item(withID: fixture.id("Documents/Node")))
        let menu = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationFolder, clickedItem: node)
        await fixture.app.dispatcher.perform(.editCopyAsPath, in: menu)
        #expect(fixture.testPasteboard.pasteboard.string(forType: .string) == "\"" + fixture.home + "/Documents/Node\"")
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.editCopy)
        await fixture.app.dispatcher.perform(.editPaste, in: menu)
        guard case .copy(_, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy into the node")
            return
        }
        #expect(destination.commandPath == fixture.folderURL("Documents/Node").commandPath)
    }
}
