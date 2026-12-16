import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Opening items (VIEW-195, NAV-102, TAB-027, TAB-032, DEV-184 … DEV-189, CMD-201, NAV-125,
/// SRCH-026, NAV-006, MAC-G005, DEV-203).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct OpenCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt", "c.png"], in: "Documents")
        for name in ["One", "Two", "Three"] { fixture.folder("Documents/" + name) }
        fixture.fileSystem.addFile(fixture.home + "/Documents/App.app", kind: .package)
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: VIEW-195, DEV-184

    @Test func openingFilesUsesTheirDefaultAppsAndFoldersNavigate() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.fileOpen).isEnabled)
        try await fixture.select(["Documents/a.txt", "Documents/c.png"], in: tab)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.fileOpen, in: fixture.context()) == "Open 2 Items") }
        #expect(await fixture.perform(.fileOpen) == .performed)
        #expect(Set(fixture.fakes.applications.opened) == [fixture.url("Documents/a.txt"), fixture.url("Documents/c.png")])
        try await fixture.select(["Documents/One"], in: tab)
        await fixture.perform(.fileOpen)
        #expect(tab.location.folderURL?.commandPath == fixture.folderURL("Documents/One").commandPath)
    }

    @Test func openingManyItemsAsksFirst() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.set(2, for: AppSettings.Keys.filesConfirmOpeningMoreThan)
        try await fixture.select(["Documents/a.txt", "Documents/b.txt", "Documents/c.png"], in: tab)
        fixture.dialogs.openManyConfirmed = false
        await fixture.perform(.fileOpen)
        #expect(fixture.dialogs.callNames.contains("confirmOpeningMany"))
        #expect(fixture.fakes.applications.opened.isEmpty)
    }

    @Test func aFileWithoutAppOffersChooseApplication() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.fakes.applications.setUnassociated(fixture.home + "/Documents/b.txt")
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "choose") }
        let textEdit = URL(filePath: "/Applications/TextEdit.app", directoryHint: .isDirectory)
        fixture.dialogs.chooseApplicationResult = ChooseApplicationResult(applicationURL: textEdit, always: false)
        await fixture.perform(.fileOpen)
        #expect(fixture.fakes.applications.opened == [fixture.url("Documents/a.txt")])
        guard let alert = fixture.dialogs.calls.compactMap({ call -> AlertRequest? in
            if case .showAlert(let request) = call { return request }
            return nil
        }).first else {
            Issue.record("expected the DEV-189 alert")
            return
        }
        #expect(alert.buttons.map(\.id) == ["choose", "appStore", "cancel"])
        LocalizationOverride.withLanguage("en") {
            #expect(CommandTexts.noApplicationMessage("b.txt") == "There is no application set to open the document “b.txt”.")
        }
        #expect(fixture.dialogs.callNames.contains("chooseApplication"))
        #expect(fixture.fakes.applications.openedWithApplication.first?.urls == [fixture.url("Documents/b.txt")])
    }

    @Test func trashItemsOpenTheirProperties() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: .trash)
        let item = FileItem(url: URL(filePath: fixture.home + "/.Trash/x.txt"), kind: .file)
        let context = CommandContext(app: fixture.app, window: window, items: [item])
        await fixture.app.dispatcher.perform(.fileOpen, in: context)
        #expect(fixture.dialogs.callNames.last == "showProperties")
    }

    @Test func openAndCloseWindowClosesTheWindow() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.fileOpenAndCloseWindow)
        #expect(fixture.app.window(withID: window.id) == nil)
        #expect(fixture.fakes.applications.opened == [fixture.url("Documents/a.txt")])
    }

    // MARK: TAB-027, TAB-032

    @Test func openInNewTabOpensOneActiveTabPerFolder() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/One", "Documents/Two", "Documents/Three"], in: tab)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.fileOpenInNewTab, in: fixture.context()) == "Open 3 Folders in New Tabs")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(fixture.title(.fileOpenInNewTab, in: fixture.context()) == "3 Ordner in neuen Tabs öffnen")
        }
        #expect(await fixture.perform(.fileOpenInNewTab) == .performed)
        #expect(window.tabs.count == 4)
        #expect(window.tabs.dropFirst().map { $0.location.folderURL?.lastPathComponent } == ["One", "Three", "Two"], "in selection (view) order")
        #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Two", "the last one is active")
        #expect(tab.location.folderURL?.lastPathComponent == "Documents", "the current tab stays")
    }

    @Test func openInNewTabIsDroppedForMixedSelectionsInContextMenus() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/One", "Documents/a.txt"], in: tab)
        let menu = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .multipleItems)
        #expect(fixture.app.dispatcher.state(of: .fileOpenInNewTab, in: menu).isHidden)
        #expect(!fixture.state(.fileOpenInNewTab).isEnabled)
    }

    @Test func openInNewTabAsksAboveTheLimit() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.set(2, for: AppSettings.Keys.filesConfirmOpeningMoreThan)
        try await fixture.select(["Documents/One", "Documents/Two", "Documents/Three"], in: tab)
        fixture.dialogs.openManyConfirmed = false
        #expect(await fixture.perform(.fileOpenInNewTab) == .cancelled)
        #expect(window.tabs.count == 1)
    }

    @Test func openInNewWindowOpensAWindowPerFolder() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/One", "Documents/Two"], in: tab)
        await fixture.perform(.fileOpenInNewWindow)
        #expect(fixture.app.windows.count == 3)
        #expect(window.tabs.count == 1)
        #expect(tab.location.folderURL?.lastPathComponent == "Documents")
    }

    @Test func openInNewTabOnAClickedNode() async throws {
        let (fixture, window, tab) = try await setup()
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationFolder,
                                                                clickedLocation: fixture.location("Documents/Two"))
        #expect(await fixture.app.dispatcher.perform(.fileOpenInNewTab, in: context) == .performed)
        #expect(window.tabs.last?.location.folderURL?.lastPathComponent == "Two")
    }

    // MARK: CMD-201, DEV-185, D-68

    @Test func openWithOpensWithTheChosenAppAndAlwaysMakesItTheDefault() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        let preview = URL(filePath: "/Applications/Preview.app", directoryHint: .isDirectory)
        #expect(fixture.state(.fileOpenWith).isEnabled)
        await fixture.perform(.fileOpenWith, payload: .url(preview))
        await fixture.perform(.fileAlwaysOpenWith, payload: .url(preview))
        let calls = fixture.fakes.applications.openedWithApplication
        #expect(calls.map(\.always) == [false, true])
        #expect(calls.first?.urls.count == 2, "one request for every file")
        #expect(calls.first?.application == preview)
    }

    @Test func foldersHaveNoOpenWith() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/One"], in: tab)
        let menu = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .folder,
                                                             clickedItem: tab.contents.item(withID: fixture.id("Documents/One")))
        #expect(fixture.app.dispatcher.state(of: .fileOpenWith, in: menu).isHidden)
    }

    @Test func chooseAnotherAppAndAppStore() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        let app = URL(filePath: "/Applications/BBEdit.app", directoryHint: .isDirectory)
        fixture.dialogs.chooseApplicationResult = ChooseApplicationResult(applicationURL: app, always: true)
        #expect(await fixture.perform(.fileChooseAnotherApp) == .performed)
        #expect(fixture.fakes.applications.openedWithApplication.last?.always == true)
        fixture.dialogs.chooseApplicationResult = nil
        #expect(await fixture.perform(.fileChooseAnotherApp) == .cancelled)
        await fixture.perform(.fileFindAppInAppStore)
        #expect(fixture.app.feedback.message(for: fixture.app.keyWindowID)?.kind == .error, "the fake has no App Store search")
    }

    // MARK: MAC-G005, MAC-G010

    @Test func quickLookTogglesThePanelWithTheSelectionsTitle() async throws {
        let (fixture, window, tab) = try await setup()
        #expect(!fixture.state(.fileQuickLook).isEnabled)
        try await fixture.select(["Documents/a.txt"], in: tab)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.fileQuickLook, in: fixture.context()) == "Quick Look “a.txt”") }
        #expect(await fixture.perform(.fileQuickLook) == .performed)
        #expect(fixture.preview(window).calls == ["toggle"])
        #expect(fixture.state(.fileQuickLook).isChecked)
        #expect(await fixture.perform(.fileQuickLook) == .performed)
        #expect(fixture.preview(window).calls == ["toggle", "close"])
        await fixture.perform(.fileQuickLookFullScreen)
        #expect(fixture.preview(window).calls.last == "open")
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.fileQuickLook, in: fixture.context()) == "Quick Look 2 Items") }
    }

    /// A11Y-G008: VoiceOver's custom actions of an item (`AXItemActions`, the context of the
    /// item without selecting it) list only enabled commands, so Quick Look must be enabled for
    /// an unselected item and preview that item.
    @Test func quickLookActsOnAnUnselectedItemOfAnAccessibilityAction() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/b.txt"], in: tab)
        let item = try #require(tab.contents.item(withID: fixture.id("Documents/a.txt")))
        tab.selection.selectNone()
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, targetKind: .file, clickedItem: item)
        let state = fixture.app.dispatcher.state(of: .fileQuickLook, in: context)
        #expect(state.isEnabled && !state.isHidden, "the item offers Quick Look although nothing is selected")
        #expect(OpenCommands.unselectedQuickLookTargets(in: context).map(\.id) == [item.id])
        #expect(fixture.app.dispatcher.state(of: .fileQuickLookFullScreen, in: context).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.fileQuickLook, in: context) == .performed)
        #expect(tab.selection.selectedItems.map(\.id) == [item.id], "the item acted on becomes the selection Quick Look shows")
        #expect(fixture.preview(window).calls == ["toggle"])

        // A selected clicked item keeps the selection's behaviour (the whole selection).
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        let selected = fixture.app.dispatcher.contextMenuContext(tab: tab, targetKind: .file, clickedItem: item)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.fileQuickLook, in: selected) == "Quick Look 2 Items") }
        #expect(OpenCommands.unselectedQuickLookTargets(in: selected).isEmpty)
    }

    @Test func previewAnywayAllowsAWebFile() async throws {
        let (fixture, window, _) = try await setup()
        let page = FileItem(url: fixture.url("Documents/page.html"), kind: .file)
        let context = CommandContext(app: fixture.app, window: window, items: [page])
        #expect(fixture.app.dispatcher.state(of: .filePreviewAnyway, in: context).isEnabled)
        await fixture.app.dispatcher.perform(.filePreviewAnyway, in: context)
        #expect(fixture.preview(window).calls.contains("refreshPreviewPane"))
        let text = FileItem(url: fixture.url("Documents/a.txt"), kind: .file)
        #expect(!fixture.app.dispatcher.state(of: .filePreviewAnyway, in: CommandContext(app: fixture.app, window: window, items: [text])).isEnabled)
    }

    // MARK: NAV-125, SRCH-026

    @Test func openFileLocationGroupsTheItemsByFolder() async throws {
        let (fixture, window, tab) = try await setup()
        fixture.files(["x.txt"], in: "Downloads")
        let items = [FileItem(url: fixture.url("Documents/a.txt"), kind: .file), FileItem(url: fixture.url("Documents/b.txt"), kind: .file),
                     FileItem(url: fixture.url("Downloads/x.txt"), kind: .file)]
        await tab.navigate(to: .home)
        let context = CommandContext(app: fixture.app, window: window, tab: tab, items: items)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.fileOpenFileLocation, in: context) == "Open File Location") }
        LocalizationOverride.withLanguage("de") { #expect(fixture.title(.fileOpenFileLocation, in: context) == "Dateipfad öffnen") }
        #expect(await fixture.app.dispatcher.perform(.fileOpenFileLocation, in: context) == .performed)
        #expect(tab.location.folderURL?.lastPathComponent == "Documents")
        #expect(tab.history.back.last?.location == .home, "Back returns to the results")
        #expect(window.tabs.count == 2)
        #expect(window.tabs.last?.location.folderURL?.lastPathComponent == "Downloads")
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("both items are selected") {
            tab.selection.selectedIDs == [fixture.id("Documents/a.txt"), fixture.id("Documents/b.txt")]
        }
    }

    @Test func openFileLocationTitlesFollowTheItemKind() async throws {
        let (fixture, window, tab) = try await setup()
        await tab.navigate(to: .home)
        let folder = FileItem(url: fixture.folderURL("Documents/One"), kind: .folder)
        let alias = FileItem(url: fixture.url("Desktop/One alias"), kind: .alias, linkTarget: fixture.folderURL("Documents/One"))
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.fileOpenFileLocation, in: CommandContext(app: fixture.app, window: window, tab: tab, items: [folder])) == "Open Folder Location")
            #expect(fixture.title(.fileOpenFileLocation, in: CommandContext(app: fixture.app, window: window, tab: tab, items: [alias])) == "Show Original")
        }
        await fixture.app.dispatcher.perform(.fileOpenFileLocation, in: CommandContext(app: fixture.app, window: window, tab: tab, items: [alias]))
        #expect(tab.location.folderURL?.lastPathComponent == "Documents", "Show Original reveals the original")
    }

    // MARK: PANE-155, CMD-277

    /// An alias whose original lies on an unmounted SMB share.
    private func shareAlias(in fixture: CommandFixture) -> FileItem {
        let original = URL(filePath: "/Volumes/Projects/Plans/plan.txt")
        let alias = fixture.fileSystem.addFile(fixture.home + "/Desktop/plan alias", kind: .alias)
        var item = alias
        item.linkTarget = original
        fixture.fileSystem.add(item)
        let info = LinkResolver.AliasTargetInfo(targetPath: original.path, volumeName: "Projects", serverURL: URL(string: "smb://nas.local/Projects"))
        fixture.fakes.links.setAction(.connect(server: "nas.local", info), for: item.url.path)
        return item
    }

    /// PANE-155: ⌥⌘R on an alias to a file on an unmounted share mounts the share first, then
    /// shows the original's folder with the original selected.
    @Test func showOriginalRemountsTheShareThenRevealsTheOriginal() async throws {
        let (fixture, window, tab) = try await setup()
        let alias = shareAlias(in: fixture)
        let mounted = URL(filePath: fixture.home + "/Mounted/Projects/Plans/plan.txt")
        fixture.fileSystem.addFile(mounted.path)
        fixture.fakes.links.setMountTarget(mounted, for: alias.url.path)
        let context = CommandContext(app: fixture.app, window: window, tab: tab, items: [alias])
        #expect(fixture.app.dispatcher.state(of: .fileOpenFileLocation, in: context).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.fileOpenFileLocation, in: context) == .performed)
        #expect(tab.location.folderURL?.commandPath == fixture.home + "/Mounted/Projects/Plans")
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("the original is selected") { tab.selection.selectedIDs == [ItemID(url: mounted)] }
    }

    /// PANE-155: when the mount fails or is cancelled, the tab does not navigate.
    @Test func showOriginalStaysWhenTheMountFails() async throws {
        let (fixture, window, tab) = try await setup()
        let alias = shareAlias(in: fixture)
        let before = tab.location
        let context = CommandContext(app: fixture.app, window: window, tab: tab, items: [alias])
        #expect(await fixture.app.dispatcher.perform(.fileOpenFileLocation, in: context) == .performed)
        #expect(tab.location == before, "no navigation without the share")
        #expect(window.tabs.count == 1)
    }

    /// CMD-277: Show Original is disabled for a broken alias; the title still reads Show Original.
    @Test func showOriginalIsDisabledForABrokenAlias() async throws {
        let (fixture, window, tab) = try await setup()
        let broken = FileItem(url: fixture.url("Desktop/gone alias"), kind: .alias)
        let context = CommandContext(app: fixture.app, window: window, tab: tab, surface: .contextMenu, targetKind: .alias, clickedItem: broken, items: [broken])
        let state = fixture.app.dispatcher.state(of: .fileOpenFileLocation, in: context)
        #expect(!state.isEnabled)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.fileOpenFileLocation, in: context) == "Show Original") }
        LocalizationOverride.withLanguage("de") { #expect(fixture.title(.fileOpenFileLocation, in: context) == "Original zeigen") }
    }

    /// CMD-277: Properties… from an alias's context menu opens on the Alias tab; a plain file opens on General.
    @Test func propertiesOfAnAliasOpenOnTheAliasTab() async throws {
        let (fixture, window, tab) = try await setup()
        let alias = FileItem(url: fixture.url("Desktop/One alias"), kind: .alias, linkTarget: fixture.folderURL("Documents/One"))
        let menu = CommandContext(app: fixture.app, window: window, tab: tab, surface: .contextMenu, targetKind: .alias, clickedItem: alias, items: [alias])
        #expect(await fixture.app.dispatcher.perform(.fileProperties, in: menu) == .performed)
        guard case .showProperties(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected Properties")
            return
        }
        #expect(request.items == [alias.url])
        #expect(request.tab == .alias)
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.fileProperties)
        guard case .showProperties(let plain)? = fixture.dialogs.calls.last else { return }
        #expect(plain.tab == nil, "a plain file opens on General")
    }

    @Test func openFileLocationIsDisabledForItemsOfTheCurrentFolder() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(!fixture.state(.fileOpenFileLocation).isEnabled)
    }

    @Test func commandClickOpensTheLocationInANewTab() async throws {
        let (fixture, window, tab) = try await setup()
        await tab.navigate(to: .home)
        let context = CommandContext(app: fixture.app, window: window, tab: tab, items: [FileItem(url: fixture.url("Documents/a.txt"), kind: .file)],
                                     modifiers: [.command])
        await fixture.app.dispatcher.perform(.fileOpenFileLocation, in: context)
        #expect(tab.location == .home)
        #expect(window.tabs.count == 2)
    }

    // MARK: NAV-G026

    /// The names of a list-only folder (r without x) cannot be opened, Quick Looked or previewed.
    @Test func itemsOfAListOnlyFolderCannotBeOpenedOrPreviewed() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["secret.txt", "page.html"], in: "Locked")
        fixture.fileSystem.setAccessClass(.listOnly, for: fixture.home + "/Locked")
        let window = try await fixture.openWindow(at: "Locked")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the listing is limited") { tab.directory?.isLimitedAccess == true }
        try await fixture.select(["Locked/secret.txt"], in: tab)
        for command in [CommandID.fileOpen, .fileOpenWith, .fileQuickLook, .fileQuickLookFullScreen] {
            #expect(!fixture.state(command).isEnabled, "\(command)")
        }
        #expect(await fixture.perform(.fileOpen, surface: .keyboard) == .unavailable)
        #expect(fixture.fakes.applications.opened.isEmpty)
        try await fixture.select(["Locked/page.html"], in: tab)
        #expect(!fixture.state(.filePreviewAnyway).isEnabled)
        #expect(fixture.state(.editCopyAsPath).isEnabled, "the names themselves stay usable")
    }

    @Test func itemsOfAReadableFolderOpen() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(tab.directory?.isLimitedAccess == false)
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(fixture.state(.fileOpen).isEnabled)
        #expect(fixture.state(.fileQuickLook).isEnabled)
    }

    // MARK: NAV-006, DEV-203

    @Test func showPackageContentsBrowsesThePackage() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/App.app"], in: tab)
        #expect(fixture.state(.fileShowPackageContents).isEnabled)
        await fixture.perform(.fileShowPackageContents)
        #expect(tab.location.folderURL?.lastPathComponent == "App.app")
    }

    /// MAC-G052: a Safari download in progress (a `.download` bundle, a package flagged as a
    /// partial download) opens with the app Launch Services assigns to it, like in Finder, and is
    /// not browsed into; Show Package Contents browses it and lists the partial file inside.
    @Test func aSafariDownloadBundleOpensWithItsAppAndShowPackageContentsBrowsesIt() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt"], in: "Downloads")
        let bundle = fixture.fileSystem.addFile(fixture.home + "/Downloads/Report.pdf.download", kind: .package, flags: .partialDownload)
        fixture.fileSystem.addFile(fixture.home + "/Downloads/Report.pdf.download/Report.pdf", size: 4_096)
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        try await fixture.select(["Downloads/Report.pdf.download"], in: tab)
        #expect(fixture.state(.fileOpen).isEnabled)
        #expect(await fixture.perform(.fileOpen) == .performed)
        #expect(fixture.fakes.applications.opened.map(\.commandPath) == [bundle.url.commandPath], "the app Launch Services assigns opens it")
        #expect(tab.location.folderURL?.commandPath == fixture.folderURL("Downloads").commandPath, "the bundle is not browsed into")

        #expect(fixture.state(.fileShowPackageContents).isEnabled)
        await fixture.perform(.fileShowPackageContents)
        #expect(tab.location.folderURL?.lastPathComponent == "Report.pdf.download")
        try await eventuallyOnMain("the bundle's contents are listed") {
            tab.contents.snapshot.items.map { $0.url.lastPathComponent } == ["Report.pdf"]
        }
        #expect(fixture.fakes.applications.opened.count == 1, "browsing the bundle opens nothing")
    }

    @Test func showInFinderRevealsTheSelectionOrTheFolder() async throws {
        let (fixture, _, tab) = try await setup()
        await fixture.perform(.fileShowInFinder)
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.fileShowInFinder)
        #expect(fixture.finder.revealed.map { $0.map(\.lastPathComponent) } == [["Documents"], ["a.txt"]])
    }
}
