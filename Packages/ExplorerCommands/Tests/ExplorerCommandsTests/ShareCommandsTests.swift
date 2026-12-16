import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Send To ▸ (CMD-209 … CMD-220): the targets, the volume entries and the Send To folder.
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ShareCommandHandlerTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt", "Report.pdf"], in: "Documents/Work")
        let window = try await fixture.openWindow(at: "Documents/Work")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: CMD-210

    @Test func compressedFolderIsNamedAfterTheClickedItem() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/Work/a.txt", "Documents/Work/b.txt"], in: tab)
        let clicked = try #require(tab.contents.item(withID: fixture.id("Documents/Work/b.txt")))
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .multipleItems, clickedItem: clicked)
        #expect(await fixture.app.dispatcher.perform(.shareSendToCompressedFolder, in: context) == .performed)
        guard case .compress(let items, let clickedURL, let destination, let baseName, _)? = fixture.lastIntent else {
            Issue.record("expected a compress intent")
            return
        }
        #expect(items.map(\.lastPathComponent) == ["a.txt", "b.txt"])
        #expect(clickedURL?.lastPathComponent == "b.txt")
        #expect(destination == nil && baseName == nil, "next to the items, named by the engine")
        LocalizationOverride.withLanguage("de") {
            #expect(CommandCatalog.title(of: .shareSendToCompressedFolder) == "ZIP-komprimierter Ordner")
        }
    }

    // MARK: CMD-211

    @Test func desktopCreatesAliasesOnTheDesktopWithoutRenaming() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Work/Report.pdf"], in: tab)
        #expect(await fixture.perform(.shareSendToDesktop) == .performed)
        guard case .createAliases(let targets, let folder, .createAlias)? = fixture.lastIntent else {
            Issue.record("expected aliases")
            return
        }
        #expect(targets == [fixture.url("Documents/Work/Report.pdf")])
        #expect(folder?.commandPath == fixture.folderURL("Desktop").commandPath)
    }

    // MARK: CMD-213

    @Test func documentsCopiesIntoDocuments() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Work/a.txt"], in: tab)
        #expect(await fixture.perform(.shareSendToDocuments) == .performed)
        guard case .copy(let sources, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy")
            return
        }
        #expect(sources == [fixture.url("Documents/Work/a.txt")])
        #expect(destination.commandPath == fixture.folderURL("Documents").commandPath)
        LocalizationOverride.withLanguage("de") {
            #expect(CommandCatalog.title(of: .shareSendToDocuments) == "Dokumente")
        }
    }

    @Test func sendToIsDisabledInTheTrashWithoutASelectionAndForArchiveEntries() async throws {
        let (fixture, window, tab) = try await setup()
        #expect(!fixture.state(.shareSendToMenu).isEnabled, "nothing selected")
        try await fixture.select(["Documents/Work/a.txt"], in: tab)
        #expect(fixture.state(.shareSendToMenu).isEnabled)
        let trash = try await fixture.openWindow(at: .trash)
        for command: CommandID in [.shareSendToMenu, .shareSendToDocuments, .shareShare, .shareAirDrop] {
            #expect(!fixture.app.dispatcher.state(of: command, in: fixture.context(trash)).isEnabled, "\(command)")
        }
        // Entries of a browsed archive (Location.archive) cannot be sent anywhere.
        let zip = fixture.url("Documents/Work/Photos.zip")
        let entries = ["2025/beach.jpg", "notes.txt"].map { path in
            FileItem(id: ItemID(rawValue: zip.path + "#" + path), url: zip, name: (path as NSString).lastPathComponent, kind: .file, archivePath: path)
        }
        for surface: CommandSurface in [.contextMenu, .menuBar] {
            let archive = CommandContext(app: fixture.app, window: window, tab: tab, surface: surface, targetKind: surface == .contextMenu ? .file : nil,
                                         clickedItem: entries.first, items: entries)
            for command: CommandID in [.shareSendToMenu, .shareSendToCompressedFolder, .shareSendToDesktop, .shareSendToDocuments, .shareSendToCustom,
                                       .shareSendToVolume, .shareEmail, .shareAirDrop] {
                #expect(!fixture.app.dispatcher.state(of: command, in: archive).isEnabled, "\(command) on archive entries (\(surface))")
            }
        }
    }

    // MARK: CMD-216, CMD-217, CMD-218

    @Test func mailRecipientAndAirDropUseTheirSharingServices() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/Work/a.txt", "Documents/Work/b.txt"], in: tab)
        #expect(await fixture.perform(.shareEmail) == .performed)
        #expect(await fixture.perform(.shareAirDrop) == .performed)
        let shares = fixture.sharing.shares
        #expect(shares.map(\.service) == [ShareCommands.mailService, ShareCommands.airDropService])
        #expect(shares.allSatisfy { $0.items.count == 2 && $0.anchor.windowID == window.id })
        fixture.app.sharing = nil
        #expect(!fixture.state(.shareEmail).isEnabled, "no sharing service")
    }

    @Test func thereIsNoFaxEntry() {
        let titles = CommandCatalog.descriptors.map(\.id.rawValue)
        #expect(!titles.contains { $0.lowercased().contains("fax") })
    }

    @Test func bluetoothDeviceNeedsBluetoothFileExchange() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Work/a.txt"], in: tab)
        fixture.app.dispatcher.environmentFacts = { [] }
        #expect(!fixture.state(.shareSendToBluetooth).isEnabled)
        fixture.app.dispatcher.environmentFacts = { [.bluetoothFileExchangeInstalled] }
        #expect(fixture.state(.shareSendToBluetooth).isEnabled)
    }

    // MARK: CMD-220

    @Test func volumeEntriesListRemovableAndNetworkVolumesAndCopyToTheirRoot() async throws {
        let (fixture, _, tab) = try await setup()
        let usb = FakeVolumeEvents.volume(name: "KINGSTON", mountPoint: "/Volumes/KINGSTON", uuid: "K")
        let locked = FakeVolumeEvents.volume(name: "Locked", mountPoint: "/Volumes/Locked", uuid: "L", isReadOnly: true)
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup)
        let disc = FakeVolumeEvents.volume(name: "AUDIO_CD", mountPoint: "/Volumes/AUDIO_CD", uuid: "CD", kind: .optical)
        try await fixture.setVolumes([startup, usb, locked, disc])
        try await fixture.select(["Documents/Work/a.txt"], in: tab)
        let entries = await fixture.handlers.menus.entries(for: .sendToVolumes, parent: .shareSendToMenu, in: fixture.context())
        #expect(entries.map(\.title) == ["KINGSTON", "Locked"])
        #expect(entries.map(\.isEnabled) == [true, false], "read-only volumes are disabled")
        #expect(!fixture.state(.shareSendToVolume, payload: .url(locked.mountPoint)).isEnabled)
        #expect(await fixture.perform(.shareSendToVolume, payload: .url(usb.mountPoint)) == .performed)
        guard case .copy(_, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy")
            return
        }
        #expect(destination == usb.mountPoint)
        try await fixture.setVolumes([startup])
        #expect(await fixture.handlers.menus.entries(for: .sendToVolumes, parent: .shareSendToMenu, in: fixture.context()).isEmpty)
    }
}

/// Share, AirDrop, the Send To folder and Give Access To (DEV-120, DEV-138, DEV-139, DEV-141,
/// DEV-142).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ShareCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "photo.jpg"], in: "Documents")
        fixture.folder("Documents/Shared")
        fixture.folder("Documents/Remote")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: DEV-138, DEV-139

    @Test func shareOpensThePickerAnchoredToTheSurface() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(await fixture.perform(.shareShare, surface: .commandBar) == .performed)
        let share = try #require(fixture.sharing.shares.last)
        #expect(share.service == nil)
        #expect(share.items == [fixture.url("Documents/a.txt")])
        #expect(share.anchor.surface == .commandBar && share.anchor.windowID == window.id)
        #expect(await fixture.perform(.shareShareMenu, payload: .string("com.apple.share.Messages.window")) == .performed)
        #expect(fixture.sharing.shares.last?.service == "com.apple.share.Messages.window")
    }

    /// CMD-019: Share is enabled with a folder selected (menu bar, command bar and the folder's
    /// context menu) and shares the folder itself.
    @Test func shareWithAFolderSelectedSharesTheFolder() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt"], in: "Documents/Work")
        let folder = fixture.folder("Documents/Work/Drafts")
        let window = try await fixture.openWindow(at: "Documents/Work")
        let tab = try #require(window.activeTab)
        try await fixture.select(["Documents/Work/Drafts"], in: tab)
        for surface: CommandSurface in [.menuBar, .commandBar] {
            #expect(fixture.state(.shareShare, surface: surface).isEnabled, "\(surface)")
        }
        let clicked = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .folder, clickedItem: folder)
        #expect(fixture.app.dispatcher.state(of: .shareShare, in: clicked).isEnabled)
        #expect(await fixture.perform(.shareShare, surface: .commandBar) == .performed)
        #expect(fixture.sharing.shares.last?.items.map(\.commandPath) == [fixture.url("Documents/Work/Drafts").commandPath])
        #expect(fixture.sharing.shares.last?.service == nil, "the share picker")
    }

    @Test func airDropSendsTheSelectedItems() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt", "Documents/photo.jpg"], in: tab)
        await fixture.perform(.shareAirDrop)
        #expect(fixture.sharing.shares.last?.service == ShareCommands.airDropService)
        #expect(fixture.sharing.shares.last?.items.count == 2)
    }

    // MARK: DEV-120, DEV-142

    @Test func sendToFolderEntriesAreSortedAndBrokenAliasesLeftOut() async throws {
        let (fixture, _, tab) = try await setup()
        let folder = ShareCommands.sendToFolder(in: fixture.app).commandPath
        fixture.fileSystem.addFolder(folder + "/Zeta")
        fixture.fileSystem.addFolder(folder + "/alpha")
        var alias = fixture.fileSystem.addFile(folder + "/Projects", kind: .alias)
        alias.linkTarget = fixture.folderURL("Projects")
        fixture.fileSystem.add(alias)
        fixture.fileSystem.addFile(folder + "/Broken", kind: .alias)
        fixture.fileSystem.addFile(folder + "/.hidden")
        try await fixture.select(["Documents/a.txt"], in: tab)
        let entries = await fixture.handlers.menus.entries(for: .sendToEntries, parent: .shareSendToMenu, in: fixture.context())
        #expect(entries.map(\.title) == ["alpha", "Projects", "Zeta"])
        #expect(entries.allSatisfy { $0.command == .shareSendToCustom && $0.isEnabled })
        let withOption = await fixture.handlers.menus.entries(for: .sendToEntries, parent: .shareSendToMenu, in: fixture.context(modifiers: .option))
        #expect(withOption.count == entries.count + 7, "⌥ adds the home subfolders")
    }

    @Test func aFolderAliasCopiesIntoItsOriginal() async throws {
        let (fixture, _, tab) = try await setup()
        let entry = ShareCommands.sendToFolder(in: fixture.app).appending(component: "Projects")
        fixture.fakes.links.setMountTarget(fixture.folderURL("Projects"), for: entry.commandPath)
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(await fixture.perform(.shareSendToCustom, payload: .url(entry)) == .performed)
        guard case .copy(let sources, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy")
            return
        }
        #expect(sources == [fixture.url("Documents/a.txt")])
        #expect(destination.commandPath == fixture.folderURL("Projects").commandPath)
    }

    @Test func anAppAliasOpensTheItemsWithTheApp() async throws {
        let (fixture, _, tab) = try await setup()
        let entry = ShareCommands.sendToFolder(in: fixture.app).appending(component: "Preview")
        let app = URL(filePath: "/System/Applications/Preview.app", directoryHint: .isDirectory)
        fixture.fakes.links.setMountTarget(app, for: entry.commandPath)
        try await fixture.select(["Documents/photo.jpg"], in: tab)
        await fixture.perform(.shareSendToCustom, payload: .url(entry))
        try await eventuallyOnMain("the app opens the item") { !fixture.fakes.applications.openedWithApplication.isEmpty }
        let opened = try #require(fixture.fakes.applications.openedWithApplication.last)
        #expect(opened.urls == [fixture.url("Documents/photo.jpg")])
        #expect(opened.application.lastPathComponent == "Preview.app")
        #expect(fixture.jobs.intents.isEmpty, "nothing is copied")
    }

    @Test func aBrokenEntryReportsTheError() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        let entry = ShareCommands.sendToFolder(in: fixture.app).appending(component: "Gone")
        #expect(await fixture.perform(.shareSendToCustom, payload: .url(entry)) == .performed)
        #expect(fixture.jobs.intents.isEmpty)
        #expect(fixture.app.feedback.message(for: window.id) != nil || fixture.dialogs.callNames.contains("showAlert"))
    }

    @Test func customizeSendToCreatesTheFolderAndOpensItInANewTab() async throws {
        let (fixture, window, _) = try await setup()
        let folder = ShareCommands.sendToFolder(in: fixture.app)
        #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
        #expect(folder.commandPath.hasPrefix(fixture.temp.url.commandPath), "inside the injected store directory")
        #expect(await fixture.perform(.shareCustomizeSendTo) == .performed)
        #expect(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
        #expect(window.tabs.count == 2)
        #expect(window.activeTab?.location.isSameLocation(as: .folder(at: folder)) == true)
    }

    // MARK: Give Access To (DEV-143)

    @Test func removeAccessStopsSharingASharedFolder() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/Shared"], in: tab)
        #expect(fixture.state(.shareGiveAccessMenu).isEnabled)
        await fixture.perform(.shareRemoveAccess)
        #expect(fixture.network.calls.isEmpty, "not shared: nothing to stop")
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.folderNotShared("Shared"))
        fixture.network.state.update { $0.sharedFolders.insert(fixture.folderURL("Documents/Shared").commandPath) }
        await fixture.perform(.shareRemoveAccess)
        #expect(fixture.network.calls == ["stopSharing:Shared"])
    }

    @Test(arguments: [CommandID.shareSpecificPeople, .shareAdvancedSharing])
    func specificPeopleAndAdvancedSharingOpenTheSharingTab(_ command: CommandID) async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Shared"], in: tab)
        #expect(fixture.state(command).isEnabled)
        await fixture.perform(command)
        guard case .showProperties(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected Properties")
            return
        }
        #expect(request.tab == .sharing)
        #expect(request.items.map(\.commandPath) == [fixture.url("Documents/Shared").commandPath])
        #expect(fixture.systemLinks.opened.current.isEmpty, "the Sharing tab edits the people, not System Settings")
    }

    @Test func giveAccessToNeedsOneLocalFolder() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(!fixture.state(.shareGiveAccessMenu).isEnabled, "a file")
        let share = FakeVolumeEvents.volume(name: "share", mountPoint: fixture.home + "/Documents", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/share"), volumeClass: .network)
        try await fixture.setVolumes([share])
        try await fixture.select(["Documents/Remote"], in: tab)
        #expect(!fixture.state(.shareGiveAccessMenu).isEnabled, "a folder on a network volume")
    }
}
