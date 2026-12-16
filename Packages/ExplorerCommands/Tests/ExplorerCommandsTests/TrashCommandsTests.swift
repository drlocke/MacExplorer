import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The Trash commands (DEV-099 … DEV-106, DEVICES-G7, PANE-034) over temporary trash roots.
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct TrashCommandsTests {
    /// Two trash roots: the home trash (`Report.pdf`) and a volume trash (`Photo.jpg`).
    private struct TrashSetup {
        let temp: TemporaryDirectory
        let fixture: CommandFixture
        let window: WindowModel
        let tab: TabModel
        let volume: VolumeRecord
    }

    private func setup(records: (URL) -> [TrashRecord] = { _ in [] }, empty: Bool = false) async throws -> TrashSetup {
        let temp = try TemporaryDirectory(prefix: "TrashCommandsTests")
        let homeTrash = try temp.createFolder("HomeTrash")
        let volumeTrash = try temp.createFolder("Volume/.Trashes/501")
        if !empty {
            _ = try temp.createFile("HomeTrash/Report.pdf", contents: "report")
            _ = try temp.createFile("Volume/.Trashes/501/Photo.jpg", contents: "photo")
        }
        let homeRoot = TrashRoot(url: homeTrash, kind: .home, volumeRoot: URL(filePath: "/"), volumeName: "Macintosh HD", volumeUUID: "BOOT")
        let volumeRoot = TrashRoot(url: volumeTrash, kind: .volume, volumeRoot: temp.url("Volume"), volumeName: "KINGSTON", volumeUUID: "KINGSTON")
        let ledger = records(homeTrash)
        let inventory = TrashInventory(locator: FixedTrashRootLocator(ownRoots: [homeRoot, volumeRoot]), ledger: { ledger },
                                       volumeRootForUUID: { $0 == "BOOT" ? "/" : nil })
        let fixture = try await CommandFixture.make { fakes, _ in fakes.trash = inventory }
        let volume = FakeVolumeEvents.volume(name: "KINGSTON", mountPoint: temp.url("Volume").commandPath, uuid: "KINGSTON")
        try await fixture.setVolumes([volume])
        let window = try await fixture.openWindow(at: .trash)
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the Trash lists") { tab.contents.snapshot.table.items.count == (empty ? 0 : 2) }
        return TrashSetup(temp: temp, fixture: fixture, window: window, tab: tab, volume: volume)
    }

    private func select(_ names: [String], in setup: TrashSetup) throws {
        let items = setup.tab.contents.snapshot.table.items.filter { names.contains($0.displayName) }
        try #require(items.count == names.count)
        setup.tab.selection.setSelection(items.map(\.id), focus: items.first?.id)
    }

    // MARK: OPS-001

    /// Items copied in the Trash view put their real file URLs on the pasteboard.
    @Test func copyInTheTrashWritesTheRealFiles() async throws {
        let setup = try await setup()
        let fixture = setup.fixture
        try select(["Report.pdf"], in: setup)
        #expect(fixture.state(.editCopy).isEnabled)
        #expect(await fixture.perform(.editCopy) == .performed)
        let urls = fixture.testPasteboard.pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        #expect(urls.map(\.commandPath) == [setup.temp.url("HomeTrash/Report.pdf").commandPath])
    }

    // MARK: DEV-100, PANE-034

    @Test func emptyTrashConfirmsWithTheItemCountAndEmptiesEveryRoot() async throws {
        let setup = try await setup()
        let fixture = setup.fixture
        #expect(fixture.state(.trashEmpty).isEnabled)
        #expect(await fixture.perform(.trashEmpty) == .performed)
        guard case .confirmDelete(let confirmation, _)? = fixture.dialogs.calls.first(where: { $0.name == "confirmDelete" }) else {
            Issue.record("expected the confirmation")
            return
        }
        #expect(confirmation.kind == .emptyTrash)
        #expect(confirmation.count == 2)
        guard case .emptyTrash(let volume)? = fixture.lastIntent else {
            Issue.record("expected Empty Trash")
            return
        }
        #expect(volume == nil)
    }

    @Test func emptyTrashCanBeCancelledAndIsDisabledWhenEmpty() async throws {
        let setup = try await setup()
        setup.fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: false)
        await setup.fixture.perform(.trashEmpty)
        #expect(setup.fixture.jobs.intents.isEmpty)
        let empty = try await self.setup(empty: true)
        #expect(!empty.fixture.state(.trashEmpty).isEnabled)
    }

    // MARK: CMD-001

    /// In the Trash nothing new can be created; Delete (the command bar's button runs
    /// `file.deletePermanently` there) is enabled with a selection and always asks first.
    @Test func inTheTrashNewIsDisabledAndDeleteDeletesPermanentlyAfterAConfirmation() async throws {
        let setup = try await setup()
        let fixture = setup.fixture
        for command in [CommandID.fileNewMenu, .fileNewFolder, .fileNewTextDocument] {
            #expect(!fixture.state(command).isEnabled, "\(command)")
            #expect(!fixture.state(command, surface: .commandBar).isEnabled, "\(command) on the command bar")
        }
        #expect(!fixture.state(.fileDeletePermanently, surface: .commandBar).isEnabled, "nothing selected")
        try select(["Report.pdf"], in: setup)
        #expect(fixture.state(.fileDeletePermanently, surface: .commandBar).isEnabled)
        fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: false)
        #expect(await fixture.perform(.fileDeletePermanently, surface: .commandBar) == .cancelled)
        #expect(fixture.dialogs.callNames.contains("confirmDelete"), "Delete in the Trash always confirms")
        #expect(fixture.jobs.deleteRequests.last?.permanently == true)
        #expect(fixture.jobs.deleteRequests.last?.items.map(\.commandPath) == [setup.temp.url("HomeTrash/Report.pdf").commandPath])
        fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: true)
        #expect(await fixture.perform(.fileDeletePermanently, surface: .commandBar) == .performed)
    }

    @Test func trashSettingsOpensFilesSettings() async throws {
        let setup = try await setup()
        await setup.fixture.perform(.trashSettings)
        guard case .showSettings(let tab)? = setup.fixture.dialogs.calls.last else {
            Issue.record("expected Settings")
            return
        }
        #expect(tab == .files)
    }

    // MARK: DEVICES-G7

    @Test func emptyTrashOnThisVolumeEmptiesOnlyThatVolume() async throws {
        let setup = try await setup()
        let fixture = setup.fixture
        try select(["Photo.jpg"], in: setup)
        let state = fixture.state(.trashEmptyVolume)
        #expect(state.isEnabled)
        #expect(state.title == .selection(.name("KINGSTON")))
        #expect(await fixture.perform(.trashEmptyVolume) == .performed)
        guard case .emptyTrash(let volume)? = fixture.lastIntent else {
            Issue.record("expected the volume's Empty Trash")
            return
        }
        #expect(volume?.commandPath == setup.volume.mountPoint.commandPath)
    }

    @Test func emptyTrashOnThisVolumeNeedsItemsOfOneVolume() async throws {
        let setup = try await setup()
        try select(["Photo.jpg", "Report.pdf"], in: setup)
        #expect(!setup.fixture.state(.trashEmptyVolume).isEnabled, "two volumes")
        let context = setup.fixture.app.dispatcher.contextMenuContext(tab: setup.tab, window: setup.window, targetKind: .trashBackground)
        #expect(setup.fixture.app.dispatcher.state(of: .trashEmptyVolume, in: context).isHidden)
    }

    // MARK: DEV-099

    @Test func restoreUsesTheRecordedOriginalLocation() async throws {
        let setup = try await setup(records: { homeTrash in
            [TrashRecord(trashedAbsolutePath: homeTrash.appending(component: "Report.pdf").commandPath, trashVolumeRoot: "/", trashVolumeUUID: "BOOT",
                         originalAbsolutePath: "/Projects/Report.pdf", originalVolumeRoot: "/", originalVolumeUUID: "BOOT",
                         dateDeleted: Date(timeIntervalSinceReferenceDate: 700_000_000))]
        })
        let fixture = setup.fixture
        try select(["Report.pdf"], in: setup)
        #expect(fixture.state(.trashRestore, surface: .commandBar).title == .selection(.variant(.restoreSelected)))
        #expect(await fixture.perform(.trashRestore) == .performed)
        guard case .restore(let items, let destination)? = fixture.lastIntent else {
            Issue.record("expected a restore")
            return
        }
        #expect(destination == nil)
        #expect(items.map(\.originalURL?.commandPath) == ["/Projects/Report.pdf"])
        #expect(!fixture.dialogs.callNames.contains("showAlert"))
    }

    @Test func restoreOfAnItemWithoutOriginOffersRestoreTo() async throws {
        let setup = try await setup()
        let fixture = setup.fixture
        let target = fixture.folderURL("Documents")
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "restoreTo") }
        fixture.dialogs.chosenFolder = target
        try select(["Report.pdf"], in: setup)
        #expect(await fixture.perform(.trashRestore) == .performed)
        #expect(fixture.dialogs.callNames.suffix(2) == ["showAlert", "chooseFolder"])
        guard case .restore(_, let destination)? = fixture.lastIntent else {
            Issue.record("expected a restore into the chosen folder")
            return
        }
        #expect(destination == target)
    }

    @Test func restoreOfAnItemWithoutOriginCanBeCancelled() async throws {
        let setup = try await setup()
        setup.fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        try select(["Report.pdf"], in: setup)
        #expect(await setup.fixture.perform(.trashRestore) == .cancelled)
        #expect(setup.fixture.jobs.intents.isEmpty)
    }

    @Test func restoreTitlesCountTheSelectionAndNeedTrashItems() async throws {
        let setup = try await setup()
        let fixture = setup.fixture
        #expect(!fixture.state(.trashRestore).isEnabled, "nothing selected")
        try select(["Report.pdf", "Photo.jpg"], in: setup)
        #expect(fixture.state(.trashRestore, surface: .commandBar).title == .selection(.count(2)))
        #expect(fixture.state(.trashRestoreAll).isEnabled)
        try await fixture.openWindow(at: "Documents")
        #expect(!fixture.state(.trashRestoreAll).isEnabled, "outside the Trash")
        #expect(!fixture.state(.trashRestore).isEnabled)
    }

    @Test func restoreAllRestoresEveryItem() async throws {
        let setup = try await setup()
        let fixture = setup.fixture
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "restoreTo") }
        fixture.dialogs.chosenFolder = fixture.folderURL("Documents")
        #expect(await fixture.perform(.trashRestoreAll) == .performed)
        guard case .restore(let items, _)? = fixture.lastIntent else {
            Issue.record("expected a restore")
            return
        }
        #expect(items.count == 2)
    }

    @Test func restoreToMovesTheSelectionIntoTheChosenFolder() async throws {
        let setup = try await setup()
        let fixture = setup.fixture
        try select(["Photo.jpg"], in: setup)
        fixture.dialogs.chosenFolder = nil
        #expect(await fixture.perform(.trashRestoreTo) == .cancelled)
        fixture.dialogs.chosenFolder = fixture.folderURL("Pictures")
        #expect(await fixture.perform(.trashRestoreTo) == .performed)
        guard case .restore(let items, let destination)? = fixture.lastIntent else {
            Issue.record("expected a restore")
            return
        }
        #expect(items.count == 1 && destination == fixture.folderURL("Pictures"))
    }

    // MARK: DEVICES-G11

    /// Restoring a Windows Recycle Bin item passes its `$I…` file and the other-computer flag to
    /// the restore: the job asks once, moves the `$R…` file to `<volume>/Photos/x.jpg` for
    /// `E:\Photos\x.jpg` and removes both files.
    @Test func restoringAWindowsItemAsksOnceAndRemovesBothFiles() async throws {
        let temp = try TemporaryDirectory(prefix: "TrashCommandsTests")
        let homeTrash = try temp.createFolder("HomeTrash")
        let volumeRoot = try temp.createFolder("USB")
        let sid = "S-1-5-21-111-222-333-1001"
        let bin = "USB/$RECYCLE.BIN/\(sid)"
        let item = try temp.createFile("\(bin)/$RABC123.jpg", contents: "photo")
        let info = RecycleBinInfo(version: 2, size: 5, dateDeleted: Date(timeIntervalSince1970: 1_700_000_000), originalPath: "E:\\Photos\\x.jpg")
        let infoFile = try temp.createFile("\(bin)/$IABC123.jpg", data: info.encodedVersion2())
        let homeRoot = TrashRoot(url: homeTrash, kind: .home, volumeRoot: URL(filePath: "/"), volumeName: "Macintosh HD", volumeUUID: "BOOT")
        let others = SystemTrashRootLocator.otherComputerRoots(volumeRoot: volumeRoot, volumeName: "USB", volumeUUID: "USB-UUID", userID: getuid())
        try #require(!others.isEmpty)
        let inventory = TrashInventory(locator: FixedTrashRootLocator(ownRoots: [homeRoot], otherComputerRoots: others), ledger: { [] },
                                       volumeRootForUUID: { _ in nil })
        let fixture = try await CommandFixture.make(settings: [AppSettings.Keys.filesTrashShowOtherComputersItems.name: .bool(true)]) { fakes, _ in
            fakes.trash = inventory
        }
        let window = try await fixture.openWindow(at: .trash)
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the Windows item is listed") { tab.contents.snapshot.table.items.contains { $0.displayName == "x.jpg" } }
        let listed = try #require(tab.contents.snapshot.table.items.first { $0.displayName == "x.jpg" })
        tab.selection.setSelection([listed.id], focus: listed.id)
        #expect(await fixture.perform(.trashRestore) == .performed)
        guard case .restore(let items, let destination)? = fixture.lastIntent else {
            Issue.record("expected a restore")
            return
        }
        #expect(destination == nil)
        let restored = try #require(items.first)
        #expect(items.count == 1)
        #expect(restored.windowsInfoURL?.commandPath == infoFile.commandPath, "the $I file goes with the item")
        #expect(restored.isFromOtherComputer, "the restore asks for confirmation")
        #expect(restored.originalURL?.commandPath == volumeRoot.appending(path: "Photos/x.jpg").commandPath)
        // The submitted restore, run outside the engine with "Restore" answered.
        let context = RecordingOperationContext(answer: .restore)
        let outcome = try await RestoreJob(items: items, services: fixture.operationServices).run(in: context)
        #expect(!outcome.wasCancelled)
        #expect(context.questions.count == 1, "asked once")
        guard case .restoreOtherUsersItems(let names, let count)? = context.questions.first?.kind else {
            Issue.record("expected the other-computer question")
            return
        }
        #expect(names == ["x.jpg"] && count == 1)
        #expect(FileManager.default.fileExists(atPath: volumeRoot.appending(path: "Photos/x.jpg").path))
        #expect(!FileManager.default.fileExists(atPath: item.path), "the $R file moved out")
        #expect(!FileManager.default.fileExists(atPath: infoFile.path), "the $I file is removed")
    }
}
