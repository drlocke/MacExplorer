import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The drive commands (DEV-009 … DEV-040, DEVICES-G7, DEVICES-G12) against the recording drive
/// services.
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct DriveCommandsTests {
    /// A removable APFS volume on the physical disk `disk4`.
    private static func usb(_ name: String = "KINGSTON", disk: String = "disk4", fileSystem: String = "apfs") -> VolumeRecord {
        var volume = FakeVolumeEvents.volume(name: name, mountPoint: "/Volumes/" + name, uuid: name + "-UUID", fileSystemType: fileSystem)
        volume.wholeDiskBSDName = disk
        return volume
    }

    private func setup(volumes: [VolumeRecord] = [usb()]) async throws -> (CommandFixture, WindowModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["Installer.dmg", "Disc.iso", "notes.txt"], in: "Downloads")
        fixture.folder("Downloads/Photos")
        fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome() }
        try await fixture.setVolumes(volumes)
        let window = try await fixture.openWindow(at: "Downloads")
        return (fixture, window)
    }

    /// The context of a volume's item (This Mac tile or navigation node).
    private func context(_ fixture: CommandFixture, _ window: WindowModel, _ volume: VolumeRecord, surface: CommandSurface = .menuBar,
                         modifiers: CommandModifiers = []) -> CommandContext {
        let item = FileItem(url: volume.mountPoint, kind: .volume)
        return CommandContext(app: fixture.app, window: window, surface: surface, targetKind: surface == .contextMenu ? .removableVolume : nil,
                              clickedItem: item, items: [item], modifiers: modifiers)
    }

    // MARK: DEV-016, PANE-031

    /// Rename Volume… on a FAT stick: F2 starts the inline editor of the navigation row or the
    /// tile; the editor's commit ("usbstick") renames the volume, which stores "USBSTICK"; a
    /// 12-character name is refused with the balloon's message; Undo restores the old name.
    @Test func renameVolumeEditsInlineValidatesAndIsUndoable() async throws {
        let stick = Self.usb("STICK", fileSystem: "msdos")
        let (fixture, window) = try await setup(volumes: [stick])
        let item = FileItem(url: stick.mountPoint, kind: .volume)
        let node = CommandContext(app: fixture.app, window: window, surface: .contextMenu, targetKind: .navigationRemovableVolume, clickedItem: item,
                                  items: [item])
        let state = fixture.app.dispatcher.state(of: .fileRename, in: node)
        #expect(state.isEnabled)
        #expect(state.title == .selection(.variant(.renameVolume)))
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.fileRename, in: node) == "Rename Volume…") }
        LocalizationOverride.withLanguage("de") {
            #expect(fixture.title(.fileRename, in: node).replacingOccurrences(of: "\u{00A0}", with: " ") == "Volume umbenennen …")
        }
        let chrome = fixture.chrome(window)
        chrome.focusedArea = .navigationPane
        #expect(await fixture.app.dispatcher.perform(.fileRename, in: node) == .performed)
        #expect(chrome.calls.contains("renameSelectedNavigationNode"), "the tree edits the row")
        #expect(fixture.drives.calls.filter { $0.hasPrefix("renameVolume") }.isEmpty, "nothing is renamed before the commit")

        var commit = node
        commit.payload = .string("ABCDEFGHIJKL")
        #expect(await fixture.app.dispatcher.perform(.fileRename, in: commit) == .unavailable)
        let expected = NameValidator.VolumeNameValidation.tooLong.localizedDescription
        #expect(fixture.app.feedback.message(for: window.id)?.text == expected)
        #expect(fixture.drives.calls.filter { $0.hasPrefix("renameVolume") }.isEmpty)

        commit.payload = .string("usbstick")
        #expect(await fixture.app.dispatcher.perform(.fileRename, in: commit) == .performed)
        #expect(fixture.drives.calls.contains("renameVolume:STICK:usbstick"))
        #expect(fixture.app.undo.canUndo)
        var renamed = stick
        renamed.name = "USBSTICK"
        try await fixture.setVolumes([renamed])
        #expect(await fixture.perform(.editUndo) == .performed)
        #expect(fixture.drives.calls.last == "renameVolume:USBSTICK:STICK", "Undo renames it back")
        #expect(fixture.app.undo.canRedo)
    }

    /// The tile of This Mac starts the tab's inline editor; network and read-only volumes cannot
    /// be renamed (the item stays visible, disabled).
    @Test func renameVolumeIsDisabledOnNetworkAndReadOnlyVolumes() async throws {
        let share = FakeVolumeEvents.volume(name: "Projects", mountPoint: "/Volumes/Projects", uuid: "SHARE", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas/Projects"), volumeClass: .network)
        let locked = FakeVolumeEvents.volume(name: "Archive", mountPoint: "/Volumes/Archive", uuid: "RO", isReadOnly: true)
        let stick = Self.usb()
        let (fixture, window) = try await setup(volumes: [stick, share, locked])
        for volume in [share, locked] {
            let state = fixture.app.dispatcher.state(of: .fileRename, in: context(fixture, window, volume, surface: .contextMenu))
            #expect(!state.isEnabled, "\(volume.name)")
            #expect(state.title == .selection(.variant(.renameVolume)))
            var commit = context(fixture, window, volume, surface: .contextMenu)
            commit.payload = .string("Other")
            #expect(await fixture.app.dispatcher.perform(.fileRename, in: commit) == .unavailable)
        }
        #expect(fixture.app.dispatcher.state(of: .fileRename, in: context(fixture, window, stick, surface: .contextMenu)).isEnabled)
        #expect(fixture.drives.calls.filter { $0.hasPrefix("renameVolume") }.isEmpty)
    }

    /// The startup volume is renamed through the administrator path; a cancelled authentication
    /// changes nothing and reports nothing.
    @Test func theStartupVolumeIsRenamedThroughTheAdministrator() async throws {
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup)
        let (fixture, window) = try await setup(volumes: [startup])
        fixture.environment.administrator = RecordingAdministrator()
        var commit = context(fixture, window, startup, surface: .contextMenu)
        commit.payload = .string("Mac")
        fixture.drives.state.update { $0.renameError = ExplorerError(.cancelled) }
        #expect(await fixture.app.dispatcher.perform(.fileRename, in: commit) == .performed)
        #expect(fixture.drives.calls.contains("renameVolume:Macintosh HD:Mac:admin"))
        #expect(!fixture.app.undo.canUndo)
        #expect(fixture.app.feedback.message(for: window.id) == nil)
    }

    /// PANE-031: F2 with the navigation pane focused edits the selected node, even while the
    /// tab's selection is a volume tile; the tree's commit (a `.string` payload in the node's
    /// context) then renames the volume instead of starting another editor.
    @Test func f2InTheNavigationPaneEditsTheNodeNotTheTile() async throws {
        let stick = Self.usb("STICK", fileSystem: "msdos")
        let (fixture, window) = try await setup(volumes: [stick])
        let tab = try #require(window.activeTab)
        let tile = FileItem(url: stick.mountPoint, kind: .volume)
        let chrome = fixture.chrome(window)
        chrome.focusedArea = .navigationPane
        let key = CommandContext(app: fixture.app, window: window, tab: tab, surface: .keyboard, items: [tile])
        #expect(fixture.app.dispatcher.state(of: .fileRename, in: key).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.fileRename, in: key) == .performed)
        #expect(chrome.calls == ["renameSelectedNavigationNode"], "the tree edits its row")
        #expect(!tab.rename.isEditing, "the tile is not edited")
        let item = FileItem(url: stick.mountPoint, kind: .volume)
        var commit = CommandContext(app: fixture.app, window: window, surface: .contextMenu, targetKind: .navigationRemovableVolume, clickedItem: item,
                                    items: [item])
        commit.payload = .string("usbstick")
        #expect(await fixture.app.dispatcher.perform(.fileRename, in: commit) == .performed)
        #expect(chrome.calls == ["renameSelectedNavigationNode"], "the commit starts no second editor")
        #expect(fixture.drives.calls.contains("renameVolume:STICK:usbstick"))
    }

    // MARK: DEV-009, DEV-014

    @Test func ejectIsTitledWithTheVolumeAndEjectsTheWholeDisk() async throws {
        let (fixture, window) = try await setup()
        let volume = Self.usb()
        let context = context(fixture, window, volume)
        let state = fixture.app.dispatcher.state(of: .driveEject, in: context)
        #expect(state.isEnabled)
        #expect(state.title == .selection(.name("KINGSTON")))
        #expect(await fixture.app.dispatcher.perform(.driveEject, in: context) == .performed)
        #expect(fixture.drives.calls.contains("eject:KINGSTON:allVolumesOnDisk"))
    }

    @Test func theStartupVolumeHasNoEject() async throws {
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup)
        let (fixture, window) = try await setup(volumes: [startup])
        #expect(fixture.app.dispatcher.state(of: .driveEject, in: context(fixture, window, startup, surface: .contextMenu)).isHidden)
        #expect(!fixture.app.dispatcher.state(of: .driveEject, in: context(fixture, window, startup)).isEnabled)
        #expect(!fixture.state(.driveEjectAll).isEnabled, "only the startup volume is mounted")
    }

    @Test func aDiskWithSeveralVolumesAsksForTheScope() async throws {
        let first = Self.usb("Data")
        let second = Self.usb("Backup")
        let (fixture, window) = try await setup(volumes: [first, second])
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "one") }
        await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, first))
        guard case .showAlert(let request)? = fixture.dialogs.calls.first else {
            Issue.record("expected the scope question")
            return
        }
        #expect(request.message == EjectPlan(volume: first, otherVolumesOnDisk: [second], method: .disk(physicalWholeDisk: "disk4")).scopeQuestion)
        #expect(request.buttons.map(\.id) == ["all", "one", "cancel"])
        #expect(fixture.drives.calls.contains("eject:Data:volumeOnly"))
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, first)) == .cancelled)
    }

    @Test func aBusyVolumeOffersTryAgainAndForceEject() async throws {
        let (fixture, window) = try await setup()
        let busy = EjectFailure(volumeName: "KINGSTON", reason: .busy([BlockingProcess(pid: 42, name: "Preview")]), error: ExplorerError(.fileInUse))
        fixture.drives.state.update { $0.ejectFailures = [busy] }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "retry") }
        #expect(await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, Self.usb())) == .performed)
        #expect(fixture.drives.calls.filter { $0.hasPrefix("eject:") }.count == 2, "Try Again ejects once more")
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the busy alert")
            return
        }
        #expect(request.message == busy.message)
        #expect(request.informativeText?.contains("Preview") == true)

        fixture.drives.state.update { $0.ejectFailures = [busy] }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "force") }
        await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, Self.usb()))
        #expect(fixture.drives.state.current.forcedEjects == 1, "Force Eject… after the second confirmation")
        guard case .showAlert(let confirmation)? = fixture.dialogs.calls.last else {
            Issue.record("expected the force confirmation")
            return
        }
        #expect(confirmation.style == .critical)
        #expect(confirmation.buttons.first { $0.id == "force" }?.role == .destructive)
    }

    @Test func anotherFailureIsReportedOnce() async throws {
        let (fixture, window) = try await setup()
        let failure = EjectFailure(volumeName: "KINGSTON", reason: .failed, error: ExplorerError(.deviceError))
        fixture.drives.state.update { $0.ejectFailures = [failure] }
        await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, Self.usb()))
        #expect(fixture.dialogs.callNames == ["showAlert"])
        #expect(fixture.drives.calls.filter { $0.hasPrefix("eject:") }.count == 1)
    }

    // MARK: DEVICES-G10

    /// A copy into the drive keeps it in use: Eject first says “KINGSTON” is being used by
    /// MacExplorer (with the job's status) and offers [Stop and Eject]; that cancels the job,
    /// waits for it to end, then ejects. [Cancel] keeps both.
    @Test func ejectStopsMacExplorersJobsOnTheVolumeFirst() async throws {
        let (fixture, window) = try await setup()
        fixture.fakes.runner.setAutoOutcome(nil)
        let destination = URL(filePath: "/Volumes/KINGSTON/Backup", directoryHint: .isDirectory)
        let job = try #require(await fixture.app.operations.submit(.copy(sources: [fixture.url("Downloads/notes.txt")], destination: destination),
                                                                   checksDestination: false))
        let status = try #require(fixture.app.operations.job(job)?.statusText)

        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, Self.usb())) == .cancelled)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the in-use alert, got \(fixture.dialogs.callNames)")
            return
        }
        #expect(request.message == CommandTexts.volumeInUseByJobs("KINGSTON", status: status))
        #expect(request.buttons.map(\.id) == ["stop", "cancel"])
        #expect(request.buttons.first?.title == CommandTexts.stopAndEjectButton && request.buttons.first?.role == .default)
        #expect(!fixture.drives.calls.contains { $0.hasPrefix("eject:") }, "Cancel keeps the drive")
        #expect(!fixture.fakes.runner.controlCalls.contains { $0.0 == "cancel" }, "and the job")
        LocalizationOverride.withLanguage("en") {
            #expect(CommandTexts.volumeInUseByJobs("KINGSTON", status: "Copying") == "“KINGSTON” is being used by MacExplorer (Copying).")
            #expect(CommandTexts.stopAndEjectButton == "Stop and Eject")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.volumeInUseByJobs("KINGSTON", status: "Kopieren") == "„KINGSTON“ wird von MacExplorer verwendet (Kopieren).")
            #expect(CommandTexts.stopAndEjectButton == "Stoppen und auswerfen")
        }

        // Stop and Eject: the engine ends the cancelled job, then the drive is ejected.
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "stop") }
        let engine = Task { @MainActor in
            try await eventuallyOnMain("the job is cancelled") { fixture.fakes.runner.controlCalls.contains { $0.0 == "cancel" && $0.1 == job } }
            #expect(!fixture.drives.calls.contains { $0.hasPrefix("eject:") }, "the eject waits for the job")
            fixture.fakes.runner.finish(job, outcome: OperationOutcome(wasCancelled: true))
        }
        #expect(await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, Self.usb())) == .performed)
        try await engine.value
        #expect(fixture.drives.calls.contains("eject:KINGSTON:allVolumesOnDisk"))
        #expect(fixture.app.operations.activeJobs.isEmpty)
    }

    /// Jobs on other volumes do not hold the drive.
    @Test func jobsOnOtherVolumesDoNotBlockTheEject() async throws {
        let (fixture, window) = try await setup()
        fixture.fakes.runner.setAutoOutcome(nil)
        _ = await fixture.app.operations.submit(.copy(sources: [fixture.url("Downloads/notes.txt")], destination: fixture.folderURL("Documents")),
                                                checksDestination: false)
        #expect(await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, Self.usb())) == .performed)
        #expect(!fixture.dialogs.callNames.contains("showAlert"))
        #expect(fixture.drives.calls.contains("eject:KINGSTON:allVolumesOnDisk"))
    }

    // MARK: DEVICES-G7

    private func withTrash(_ fixture: CommandFixture, _ volume: VolumeRecord, count: Int = 3) {
        fixture.drives.state.update {
            $0.trashSummaries[volume.id] = VolumeTrashSummary(volumeID: volume.id, volumeName: volume.name, itemCount: count, allocatedSize: 1_288_490_189)
        }
    }

    @Test func ejectingADriveWithTrashedItemsAsksFirst() async throws {
        let (fixture, window) = try await setup()
        let volume = Self.usb()
        withTrash(fixture, volume)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "eject") }
        await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, volume))
        guard case .showAlert(let request)? = fixture.dialogs.calls.first else {
            Issue.record("expected the Trash sheet")
            return
        }
        let summary = VolumeTrashSummary(volumeID: volume.id, volumeName: "KINGSTON", itemCount: 3, allocatedSize: 1_288_490_189)
        #expect(request.message == VolumeTrashInspector.title(for: summary))
        #expect(LocalizationOverride.withLanguage("en") { VolumeTrashInspector.title(for: summary) } == "The Trash contains 3 items from “KINGSTON”.")
        #expect(request.buttons.map(\.id) == ["eject", "empty", "cancel"])
        #expect(request.buttons[1].role == .destructive)
        #expect(request.suppressionTitle != nil)
        #expect(fixture.drives.calls.contains("eject:KINGSTON:allVolumesOnDisk"))
        #expect(fixture.jobs.intents.isEmpty, "the Trash stays")
    }

    @Test func dontAskAgainKeepsTheItemsFromNowOn() async throws {
        let (fixture, window) = try await setup()
        let volume = Self.usb()
        withTrash(fixture, volume)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "eject", suppressesFutureAlerts: true) }
        await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, volume))
        try await fixture.waitForSetting(AppSettings.Keys.filesTrashEjectWithItems, .keep)
        fixture.dialogs.reset()
        await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, volume))
        #expect(fixture.dialogs.calls.isEmpty, "no sheet")
    }

    @Test func emptyAndEjectEmptiesTheVolumeTrashFirst() async throws {
        let (fixture, window) = try await setup()
        let volume = Self.usb()
        withTrash(fixture, volume)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "empty") }
        #expect(await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, volume)) == .performed)
        guard case .emptyTrash(let root)? = fixture.jobs.intents.first else {
            Issue.record("expected the volume's Empty Trash")
            return
        }
        #expect(root == volume.mountPoint)
        #expect(fixture.drives.calls.last == "eject:KINGSTON:allVolumesOnDisk")
    }

    @Test func aPartlyEmptiedTrashOffersEjectAnyway() async throws {
        let (fixture, window) = try await setup()
        let volume = Self.usb()
        withTrash(fixture, volume)
        fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome(failures: [OperationFailure(error: ExplorerError(.itemLocked))]) }
        var answers = ["empty", "cancel"]
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: answers.removeFirst()) }
        #expect(await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, volume)) == .cancelled)
        #expect(!fixture.drives.calls.contains { $0.hasPrefix("eject:") })
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected Eject Anyway")
            return
        }
        #expect(request.message == CommandTexts.trashNotEmptied("KINGSTON"))
    }

    @Test func diskImagesAndNetworkVolumesNeverShowTheTrashSheet() async throws {
        var image = FakeVolumeEvents.volume(name: "Installer", mountPoint: "/Volumes/Installer", uuid: "IMG", kind: .diskImage)
        image.wholeDiskBSDName = "disk9"
        let (fixture, window) = try await setup(volumes: [image])
        withTrash(fixture, image)
        await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, image))
        #expect(fixture.dialogs.calls.isEmpty)
        #expect(fixture.drives.calls.contains("eject:Installer:allVolumesOnDisk"))
    }

    // MARK: DEV-015

    @Test func ejectAllEjectsEveryVolumeAndAggregatesFailures() async throws {
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup)
        let first = Self.usb("KINGSTON", disk: "disk4")
        let second = Self.usb("SD CARD", disk: "disk5")
        let (fixture, _) = try await setup(volumes: [startup, first, second])
        fixture.drives.state.update { $0.ejectFailures = [EjectFailure(volumeName: "KINGSTON", reason: .failed, error: ExplorerError(.deviceError))] }
        #expect(fixture.state(.driveEjectAll).isEnabled)
        #expect(await fixture.perform(.driveEjectAll) == .performed)
        let ejects = fixture.drives.calls.filter { $0.hasPrefix("eject:") }
        #expect(!ejects.contains { $0.contains("Macintosh HD") })
        #expect(ejects.contains("eject:SD CARD:allVolumesOnDisk"))
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected one aggregated alert")
            return
        }
        #expect(request.message == CommandTexts.ejectAllFailed(1))
        #expect(fixture.dialogs.callNames.filter { $0 == "showAlert" }.count == 1)
    }

    @Test func ejectAllShowsOneAggregatedTrashSheet() async throws {
        let first = Self.usb("KINGSTON", disk: "disk4")
        let second = Self.usb("SD CARD", disk: "disk5")
        let (fixture, _) = try await setup(volumes: [first, second])
        withTrash(fixture, first)
        withTrash(fixture, second, count: 1)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.driveEjectAll) == .cancelled)
        #expect(fixture.dialogs.callNames == ["showAlert"])
        guard case .showAlert(let request)? = fixture.dialogs.calls.first else { return }
        #expect(request.message.contains("KINGSTON") && request.message.contains("SD CARD"))
    }

    // MARK: DEVICES-G12

    @Test func ejectForWindowsExistsOnlyForFATAndExFAT() async throws {
        let fat = Self.usb("NO NAME", fileSystem: "msdos")
        let apfs = Self.usb("KINGSTON", disk: "disk5")
        let (fixture, window) = try await setup(volumes: [fat, apfs])
        #expect(fixture.app.dispatcher.state(of: .driveEjectForWindows, in: context(fixture, window, fat, surface: .contextMenu)).isEnabled)
        #expect(fixture.app.dispatcher.state(of: .driveEjectForWindows, in: context(fixture, window, apfs, surface: .contextMenu)).isHidden)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "clean", suppressesFutureAlerts: true) }
        #expect(await fixture.app.dispatcher.perform(.driveEjectForWindows, in: context(fixture, window, fat)) == .performed)
        let job = try #require(fixture.submittedJobs.first as? CleanVolumeJob)
        #expect(job.volume == fat.mountPoint)
        #expect(job.preventsIndexing)
        #expect(fixture.drives.calls.contains("eject:NO NAME:allVolumesOnDisk"))
    }

    /// DEVICES-G12: with `files.ejectRemovesMacHelperFiles` on, a plain eject of a FAT drive
    /// runs the cleanup job before it ejects; an APFS drive is ejected without it.
    @Test func plainEjectCleansAFATDriveWhenTheSettingIsOn() async throws {
        let fat = Self.usb("NO NAME", fileSystem: "msdos")
        let apfs = Self.usb("KINGSTON", disk: "disk5")
        let (fixture, window) = try await setup(volumes: [fat, apfs])
        try await fixture.set(true, for: AppSettings.Keys.filesEjectRemovesMacHelperFiles)
        #expect(await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, fat)) == .performed)
        let job = try #require(fixture.submittedJobs.first as? CleanVolumeJob)
        #expect(job.volume == fat.mountPoint)
        #expect(!job.preventsIndexing)
        #expect(fixture.drives.calls.contains("eject:NO NAME:allVolumesOnDisk"))
        #expect(!fixture.dialogs.calls.contains { $0.name == "showAlert" }, "a plain eject asks nothing")
        await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, apfs))
        #expect(fixture.submittedJobs.count == 1, "no cleanup on APFS")
        #expect(fixture.drives.calls.contains("eject:KINGSTON:allVolumesOnDisk"))
    }

    @Test func plainEjectDoesNotCleanByDefault() async throws {
        let fat = Self.usb("NO NAME", fileSystem: "msdos")
        let (fixture, window) = try await setup(volumes: [fat])
        await fixture.app.dispatcher.perform(.driveEject, in: context(fixture, window, fat))
        #expect(fixture.submittedJobs.isEmpty)
        #expect(fixture.drives.calls.contains("eject:NO NAME:allVolumesOnDisk"))
    }

    // MARK: DEV-034

    /// A VHDX and a dynamic VHD show Mount disabled with "macOS cannot mount VHD images"; a fixed
    /// VHD mounts.
    @Test func mountIsDisabledForVHDXAndDynamicVHDs() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        fixture.files(["Windows.vhdx", "Dynamic.vhd", "Fixed.vhd"], in: "Downloads")
        fixture.drives.state.update { $0.support["Dynamic.vhd"] = .unsupportedVirtualDisk }
        tab.refresh()
        try await eventuallyOnMain("the disks are listed") { tab.contents.item(withID: fixture.id("Downloads/Fixed.vhd")) != nil }
        try await fixture.select(["Downloads/Windows.vhdx"], in: tab)
        let vhdx = fixture.state(.driveMount)
        #expect(!vhdx.isEnabled)
        #expect(vhdx.toolTip == DiskImageSupport.unsupportedTooltip)
        #expect(!fixture.state(.driveMount, surface: .contextMenu).isHidden, "shown, disabled")
        try await fixture.select(["Downloads/Dynamic.vhd"], in: tab)
        _ = fixture.state(.driveMount)
        try await eventuallyOnMain("the footer is read") { !fixture.state(.driveMount).isEnabled }
        #expect(fixture.state(.driveMount).toolTip == DiskImageSupport.unsupportedTooltip)
        #expect(await fixture.perform(.driveMount, surface: .keyboard) == .unavailable, "invoked by key it explains itself")
        try await fixture.select(["Downloads/Fixed.vhd"], in: tab)
        _ = fixture.state(.driveMount)
        await fixture.settle()
        #expect(fixture.state(.driveMount).isEnabled)
        #expect(await fixture.perform(.driveMount) == .performed)
        #expect(fixture.drives.calls.contains("attach:Fixed.vhd"))
        #expect(!fixture.drives.calls.contains("attach:Dynamic.vhd"))
        LocalizationOverride.withLanguage("en") { #expect(DiskImageSupport.unsupportedTooltip == "macOS cannot mount VHD images") }
        LocalizationOverride.withLanguage("de") { #expect(DiskImageSupport.unsupportedTooltip == "macOS kann keine VHD-Images aktivieren") }
    }

    // MARK: DEV-036

    /// Show Disk Image (⌥⌘R) on a mounted image reveals and selects the .dmg.
    @Test func showDiskImageRevealsTheImageFile() async throws {
        let image = FakeVolumeEvents.volume(name: "Installer", mountPoint: "/Volumes/Installer", uuid: "IMG", kind: .diskImage)
        let (fixture, window) = try await setup(volumes: [image])
        let tab = try #require(window.activeTab)
        fixture.drives.state.update { $0.sourceImage = fixture.url("Downloads/Installer.dmg") }
        await tab.navigate(to: .thisMac)
        let menu = context(fixture, window, image)
        let state = fixture.app.dispatcher.state(of: .fileOpenFileLocation, in: menu)
        #expect(state.isEnabled)
        #expect(state.title == .selection(.variant(.showDiskImage)))
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.fileOpenFileLocation, in: menu) == "Show Disk Image") }
        #expect(await fixture.app.dispatcher.perform(.fileOpenFileLocation, in: menu) == .performed)
        #expect(tab.location.folderURL?.commandPath == fixture.folderURL("Downloads").commandPath)
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("the image is selected") { tab.selection.selectedIDs == [fixture.id("Downloads/Installer.dmg")] }
    }

    @Test func showDiskImageWithoutASourceStays() async throws {
        let image = FakeVolumeEvents.volume(name: "Installer", mountPoint: "/Volumes/Installer", uuid: "IMG", kind: .diskImage)
        let (fixture, window) = try await setup(volumes: [image])
        let tab = try #require(window.activeTab)
        let before = tab.location
        #expect(await fixture.app.dispatcher.perform(.fileOpenFileLocation, in: context(fixture, window, image)) == .performed)
        #expect(tab.location == before)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.diskImageSourceMissing("Installer"))
    }

    // MARK: DEV-033, DEV-035

    @Test func mountAttachesADiskImageAndReportsIt() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        try await fixture.select(["Downloads/Installer.dmg"], in: tab)
        #expect(fixture.state(.driveMount).isEnabled)
        #expect(await fixture.perform(.driveMount) == .performed)
        #expect(fixture.drives.calls == ["attach:Installer.dmg"])
        #expect(tab.location == fixture.location("Downloads"), "Mount does not navigate")
    }

    @Test func aLicenseAgreementIsAskedBeforeMounting() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        let image = fixture.url("Downloads/Installer.dmg")
        let mounted = AttachedDiskImage(imageURL: image, entities: [.init(bsdName: "disk9s1", mountPoint: URL(filePath: "/Volumes/Installer", directoryHint: .isDirectory))])
        fixture.drives.state.update { $0.attachResults = [.needsLicenseAgreement(text: "EULA"), .attached(mounted, wasAlreadyAttached: false)] }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "agree") }
        try await fixture.select(["Downloads/Installer.dmg"], in: tab)
        await fixture.perform(.driveMount)
        #expect(fixture.drives.calls == ["attach:Installer.dmg", "attach:Installer.dmg"])
        #expect(fixture.drives.state.current.attachOptions.map(\.acceptsLicense) == [false, true])
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the license")
            return
        }
        #expect(request.informativeText == "EULA")
        #expect(request.buttons.map(\.id) == ["agree", "disagree"])
    }

    /// Only an app without the password sheet hands an encrypted image to the system's mounter.
    @Test func anEncryptedImageFallsBackToTheSystemMounter() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        fixture.drives.state.update { $0.attachResults = [.needsPassword] }
        try await fixture.select(["Downloads/Installer.dmg"], in: tab)
        await fixture.perform(.driveMount)
        #expect(fixture.panels.calls == ["diskImagePassword:Installer.dmg"], "the app was asked for its sheet first")
        try await eventuallyOnMain("the system mounter opens the image") {
            fixture.fakes.applications.opened.contains { $0.lastPathComponent == "Installer.dmg" }
        }
    }

    /// DEV-035: an encrypted image asks for its password in MacExplorer's sheet ("Enter a
    /// password to access “Installer.dmg”."); a wrong password asks again with "The password is
    /// incorrect." (`isRetry`), and "Remember password in my keychain" reaches the attach, which
    /// saves it after the mount. The password never appears in a call, title or log, and the
    /// system's DiskImageMounter is not involved.
    @Test func anEncryptedImageAsksForItsPasswordInTheSheet() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        fixture.drives.state.update { $0.imagePassword = "s3cret" }
        fixture.panels.sheets.diskImagePasswords = [.entered(DiskPassword("wrong"), remembersPassword: false),
                                                    .entered(DiskPassword("s3cret"), remembersPassword: true)]
        try await fixture.select(["Downloads/Installer.dmg"], in: tab)
        #expect(await fixture.perform(.driveMount) == .performed)
        #expect(fixture.panels.sheets.diskImagePasswordRequests.map(\.imageName) == ["Installer.dmg", "Installer.dmg"])
        #expect(fixture.panels.sheets.diskImagePasswordRequests.map(\.isRetry) == [false, true])
        #expect(fixture.drives.calls == ["attach:Installer.dmg", "attach:Installer.dmg", "attach:Installer.dmg"])
        let options = fixture.drives.state.current.attachOptions
        #expect(options.map { $0.password?.value } == [nil, "wrong", "s3cret"])
        #expect(options.last?.remembersPassword == true, "Remember password in my keychain")
        #expect(fixture.fakes.applications.opened.isEmpty, "no system mounter")
        #expect(!fixture.panels.calls.joined().contains("s3cret") && !"\(options)".contains("s3cret"), "passwords stay hidden")
        // Cancelling the sheet mounts nothing.
        fixture.panels.sheets.diskImagePasswords = [.cancelled]
        let attaches = fixture.drives.calls.count
        #expect(await fixture.perform(.driveMount) == .performed)
        #expect(fixture.drives.calls.count == attaches + 1, "only the attach that found the image encrypted")
        #expect(fixture.fakes.applications.opened.isEmpty)
    }

    @Test func theDiskImageOpenerMountsAndNavigates() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        let opener = try #require(fixture.app.openIntents.diskImageOpener)
        fixture.fileSystem.addFolder("/Volumes/Installer")
        await opener(fixture.url("Downloads/Installer.dmg"), fixture.context(window))
        #expect(fixture.drives.calls == ["attach:Installer.dmg"])
        try await eventuallyOnMain("the tab shows the volume") {
            tab.location.isSameLocation(as: .folder(at: URL(filePath: "/Volumes/Installer", directoryHint: .isDirectory)))
        }
    }

    @Test func verifyReportsTheResult() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        try await fixture.select(["Downloads/Installer.dmg"], in: tab)
        await fixture.perform(.driveVerifyImage)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.diskImageVerified("Installer.dmg"))
        fixture.drives.state.update { $0.verifyError = ExplorerError(.corrupt) }
        await fixture.perform(.driveVerifyImage)
        #expect(fixture.app.feedback.message(for: window.id)?.kind == .error)
        try await fixture.select(["Downloads/notes.txt"], in: tab)
        #expect(!fixture.state(.driveVerifyImage).isEnabled, "not a disk image")
    }

    // MARK: DEV-037, DEV-038, DEV-040

    @Test func burnCommandsNeedABurner() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        try await fixture.select(["Downloads/Disc.iso"], in: tab)
        fixture.app.dispatcher.environmentFacts = { [] }
        #expect(fixture.state(.driveBurnImage).isHidden)
        #expect(fixture.state(.driveBurnToDisc).isHidden)
        fixture.app.dispatcher.environmentFacts = { [.burnerPresent] }
        #expect(fixture.state(.driveBurnImage).isEnabled)
        #expect(fixture.state(.driveBurnToDisc).isEnabled)
    }

    /// CMD-282: the command set tells the app whether a burner is connected; the app merges the
    /// fact into the dispatcher's environment facts, which show Burn Disc Image….
    @Test func theBurnerFactFollowsTheConnectedDrives() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        try await fixture.select(["Downloads/Disc.iso"], in: tab)
        #expect(await fixture.handlers.environmentFacts().isEmpty, "no burner connected")
        fixture.drives.state.update { $0.hasBurner = true }
        let facts = await fixture.handlers.environmentFacts()
        #expect(facts == [.burnerPresent])
        fixture.app.dispatcher.environmentFacts = { facts }
        #expect(fixture.state(.driveBurnImage).isEnabled)
        #expect(!fixture.state(.driveBurnImage, surface: .contextMenu).isHidden)
    }

    /// DEV-037: the Burn Disc Image sheet lists the burners and returns the chosen options
    /// (here: no verification, eject when done); a cancelled sheet burns nothing.
    @Test func burnDiscImageUsesTheSheetsBurnerAndOptions() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        let burner = OpticalDrive(id: "IODVDServices/1", name: "HL-DT-ST DVDRW", canWriteCD: true, canWriteDVD: true)
        fixture.drives.state.update { $0.burners = [burner] }
        fixture.app.dispatcher.environmentFacts = { [.burnerPresent] }
        fixture.panels.sheets.burn = .burn(burner, BurnOptions(verifies: false, ejects: true))
        try await fixture.select(["Downloads/Disc.iso"], in: tab)
        #expect(await fixture.perform(.driveBurnImage) == .performed)
        let request = try #require(fixture.panels.sheets.burnRequests.last)
        #expect(request.imageName == "Disc.iso" && request.burners == [burner])
        #expect(!fixture.dialogs.callNames.contains("showAlert"), "the sheet replaces the confirmation")
        _ = try await fixture.runLastJob()
        #expect(fixture.drives.calls.last == "burnImage:Disc.iso:false:true")
        #expect(fixture.drives.state.current.burnDevices == ["IODVDServices/1"], "the image is burned on the burner of the sheet")
        fixture.panels.sheets.burn = .cancelled
        let jobs = fixture.submittedJobs.count
        #expect(await fixture.perform(.driveBurnImage) == .cancelled)
        #expect(fixture.submittedJobs.count == jobs)
    }

    /// DEV-040: ⌘E on an optical drive without a disc opens its tray (`drutil eject`); the item
    /// names the drive in the title.
    @Test func ejectOnAnEmptyOpticalDriveOpensTheTray() async throws {
        let (fixture, window) = try await setup()
        let drive = VirtualItems.item(id: VirtualItems.id("optical", "IODVDServices/1"), target: .opticalDrive(id: "IODVDServices/1"),
                                      name: "HL-DT-ST DVDRW", symbolName: "opticaldiscdrive")
        for surface in [CommandSurface.contextMenu, .keyboard] {
            let context = CommandContext(app: fixture.app, window: window, surface: surface, targetKind: surface == .contextMenu ? .removableVolume : nil,
                                         clickedItem: drive, items: [drive])
            let state = fixture.app.dispatcher.state(of: .driveEject, in: context)
            #expect(state.isEnabled, "\(surface)")
            #expect(await fixture.app.dispatcher.perform(.driveEject, in: context) == .performed)
        }
        #expect(fixture.drives.calls.filter { $0.hasPrefix("ejectOptical") } == ["ejectOptical:IODVDServices/1", "ejectOptical:IODVDServices/1"])
        let menu = CommandContext(app: fixture.app, window: window, surface: .menuBar, clickedItem: drive, items: [drive])
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.driveEject, in: menu) == "Eject “HL-DT-ST DVDRW”") }
        // A failure (no drive answered) is reported in the status bar.
        fixture.drives.state.update { $0.opticalEjectError = ExplorerError(.deviceError, itemName: "HL-DT-ST DVDRW") }
        #expect(await fixture.app.dispatcher.perform(.driveEject, in: menu) == .performed)
        #expect(fixture.app.feedback.message(for: window.id)?.kind == .error)
    }

    /// Two optical drives in DiscRecording's order (drutil numbers them from 1).
    nonisolated struct TwoOpticalDrives: OpticalDriveProviding {
        static let first = OpticalDrive(id: "IOService:/AppleARMPE/usb/first", name: "Reader", mediaState: .none)
        static let second = OpticalDrive(id: "IOService:/AppleARMPE/usb/second", name: "Burner", canWriteCD: true, canWriteDVD: true)
        func drives() -> [OpticalDrive] { [Self.first, Self.second] }
    }

    /// DEV-040: the live service opens the tray of the drive the item names (`drutil -drive <n>
    /// eject`, also with several drives); a drive that is gone runs nothing.
    @Test func theLiveServiceEjectsTheNamedOpticalDriveWithDrutil() async throws {
        let runner = RecordingCommandRunner()
        let services = LiveDriveServices(runner: runner, opticalDrives: TwoOpticalDrives())
        try await services.ejectOpticalDrive(id: TwoOpticalDrives.second.id)
        let request = try #require(runner.requests.first)
        #expect(request.executable.path == "/usr/bin/drutil")
        #expect(request.arguments == ["-drive", "2", "eject"])
        await #expect(throws: ExplorerError.self) { try await services.ejectOpticalDrive(id: "IOService:/gone") }
        #expect(runner.requests.count == 1, "nothing runs for a drive that is gone")
    }

    /// DEV-037: the live service burns on the burner of the sheet (`hdiutil burn -device <id>`).
    @Test func theLiveServiceBurnsOnTheChosenBurner() async throws {
        let runner = RecordingCommandRunner()
        let services = LiveDriveServices(runner: runner, opticalDrives: TwoOpticalDrives())
        let image = URL(filePath: "/tmp/does-not-matter/Disc.iso")
        try await services.burnImage(image, device: TwoOpticalDrives.second.id, options: BurnOptions(verifies: false, ejects: true), progress: { _ in })
        let request = try #require(runner.requests.first)
        #expect(request.executable.path == "/usr/bin/hdiutil")
        #expect(request.arguments == ["burn", image.path, "-device", TwoOpticalDrives.second.id, "-noverifyburn", "-eject", "-puppetstrings"])
        await #expect(throws: ExplorerError.self, "a drive that only reads is refused") {
            try await services.burnImage(image, device: TwoOpticalDrives.first.id, options: BurnOptions(), progress: { _ in })
        }
        #expect(runner.requests.count == 1)
    }

    @Test func burnDiscImageVerifiesAndEjectsByDefault() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        fixture.app.dispatcher.environmentFacts = { [.burnerPresent] }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "burn") }
        try await fixture.select(["Downloads/Disc.iso"], in: tab)
        #expect(await fixture.perform(.driveBurnImage) == .performed)
        let job = try #require(fixture.submittedJobs.last)
        #expect(job.initialProgress.destinationName == CommandTexts.discName)
        _ = try await fixture.runLastJob()
        #expect(fixture.drives.calls.last == "burnImage:Disc.iso:true:true")
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.driveBurnImage) == .cancelled)
    }

    /// DEV-038: Burn to Disc… asks first and writes the selection on the burner that holds a
    /// blank disc (a Mac with several optical drives); without a blank disc hdiutil takes the
    /// first burner.
    @Test func burnToDiscBurnsTheSelectionOnTheBurnerWithABlankDisc() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        fixture.app.dispatcher.environmentFacts = { [.burnerPresent] }
        let empty = OpticalDrive(id: "IOService:/usb/empty", name: "Empty Burner", canWriteCD: true, mediaState: .none)
        let blank = OpticalDrive(id: "IOService:/usb/blank", name: "Blank Burner", canWriteCD: true, canWriteDVD: true, mediaState: .present,
                                 isBlank: true, mediaBSDName: "disk7")
        fixture.drives.state.update { $0.burners = [empty, blank] }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "burn") }
        try await fixture.select(["Downloads/notes.txt", "Downloads/Disc.iso"], in: tab)
        await fixture.perform(.driveBurnToDisc)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the burn question")
            return
        }
        #expect(request.message == CommandTexts.burnFilesQuestion(2))
        _ = try await fixture.runLastJob()
        #expect(fixture.drives.calls.last == "burnFiles:2:")
        #expect(fixture.drives.state.current.burnFileDevices == [blank.id], "the burner with the blank disc")
        fixture.drives.state.update { $0.burners = [empty] }
        await fixture.perform(.driveBurnToDisc)
        _ = try await fixture.runLastJob()
        #expect(fixture.drives.state.current.burnFileDevices == [blank.id, nil], "no blank disc: hdiutil's first burner")
    }

    /// DEV-038: Finish Burning writes on the drive whose burn folder is open, also when another
    /// burner holds a blank disc too.
    @Test func finishBurningBurnsOnTheDriveOfTheBurnFolder() async throws {
        let fixture = try await CommandFixture.make()
        fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome() }
        let first = OpticalDrive(id: "IOService:/usb/first", name: "DVD Writer", canWriteDVD: true, mediaState: .present, isBlank: true)
        let second = OpticalDrive(id: "IOService:/usb/second", name: "CD Writer", canWriteCD: true, mediaState: .present, isBlank: true)
        fixture.drives.state.update { $0.burners = [first, second] }
        let folder = BurnFolders.folder(for: second, in: fixture.folderURL("Desktop"))
        #expect(folder != BurnFolders.folder(for: first, in: fixture.folderURL("Desktop")), "one burn folder per drive")
        fixture.files(["a.txt"], in: "Desktop/" + folder.lastPathComponent)
        fixture.app.dispatcher.environmentFacts = { [.burnerPresent] }
        try await fixture.openWindow(at: "Desktop/" + folder.lastPathComponent)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "burn") }
        #expect(await fixture.perform(.driveFinishBurning) == .performed)
        _ = try await fixture.runLastJob()
        #expect(fixture.drives.state.current.burnFileDevices == [second.id])
        #expect(DriveCommands.discBurner(for: folder, among: [first, second]) == second)
        #expect(DriveCommands.discBurner(for: nil, among: [first, second]) == first, "outside a burn folder: the first blank disc")
        #expect(DriveCommands.discBurner(for: nil, among: []) == nil)
    }

    /// DEV-040: Erase Disc… offers Quick and Full (destructive) and erases the disc in the drive
    /// that holds it; with several burners none of which holds the disc nothing is erased.
    @Test func eraseDiscOffersQuickAndFullAndErasesTheDriveThatHoldsTheDisc() async throws {
        var disc = FakeVolumeEvents.volume(name: "CDRW", mountPoint: "/Volumes/CDRW", uuid: "CD", kind: .optical)
        disc.bsdName = "disk4"
        disc.wholeDiskBSDName = "disk4"
        let (fixture, window) = try await setup(volumes: [disc])
        let other = OpticalDrive(id: "IOService:/usb/other", name: "Other Burner", canWriteCD: true, mediaState: .present, isErasable: true,
                                 mediaBSDName: "disk5")
        let holder = OpticalDrive(id: "IOService:/usb/holder", name: "CD-RW Burner", canWriteCD: true, mediaState: .present, isErasable: true,
                                  mediaBSDName: "disk4")
        fixture.drives.state.update { $0.burners = [other, holder] }
        fixture.app.dispatcher.environmentFacts = { [.burnerPresent] }
        let context = context(fixture, window, disc)
        #expect(fixture.app.dispatcher.state(of: .driveEraseDisc, in: context).isEnabled)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "full") }
        #expect(await fixture.app.dispatcher.perform(.driveEraseDisc, in: context) == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else { return }
        #expect(request.style == .critical)
        #expect(request.buttons.map(\.id) == ["quick", "full", "cancel"])
        #expect(request.buttons.first?.role == .destructive)
        _ = try await fixture.runLastJob()
        #expect(fixture.drives.calls.last == "erase:full")
        #expect(fixture.drives.state.current.eraseDrives == [holder.id], "the drive that holds the disc, not the first one")

        fixture.drives.state.update { $0.burners = [other, OpticalDrive(id: "IOService:/usb/third", name: "Third", canWriteCD: true)] }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "quick") }
        #expect(await fixture.app.dispatcher.perform(.driveEraseDisc, in: context) == .performed)
        let error = await #expect(throws: ExplorerError.self) { _ = try await fixture.runLastJob() }
        #expect(error?.kind == .deviceGone)
        #expect(fixture.drives.state.current.eraseDrives == [holder.id], "no disc in another drive is erased")
        let unknownMedium = OpticalDrive(id: "IOService:/usb/only", name: "Only Burner", canWriteCD: true, mediaState: .present, isErasable: true)
        #expect(try DriveCommands.drive(holding: disc, among: [unknownMedium]) == unknownMedium.id, "the only burner")
        #expect(throws: ExplorerError.self, "the only burner holds another disc: the disc is in a drive that only reads") {
            try DriveCommands.drive(holding: disc, among: [other])
        }
        #expect(try DriveCommands.drive(holding: disc, among: []) == nil, "without a list drutil picks the drive")

        let usb = Self.usb()
        try await fixture.setVolumes([disc, usb])
        #expect(fixture.app.dispatcher.state(of: .driveEraseDisc, in: self.context(fixture, window, usb)).isHidden, "not optical")
    }

    /// DEV-038, DEV-040: the live service erases the disc of the named drive (`drutil -drive <n>
    /// erase`) and burns collected files on the named burner (`hdiutil burn -device <id>`); a
    /// drive that is gone or only reads runs nothing.
    @Test func theLiveServiceErasesAndBurnsFilesOnTheNamedDrive() async throws {
        let temp = try TemporaryDirectory(prefix: "LiveBurn")
        let runner = RecordingCommandRunner()
        let services = LiveDriveServices(runner: runner, workDirectory: temp.url("Burn"), opticalDrives: TwoOpticalDrives())
        try await services.eraseDisc(quick: true, drive: TwoOpticalDrives.second.id)
        #expect(runner.requests.map(\.executable.path) == ["/usr/bin/drutil"])
        #expect(runner.requests.last?.arguments == ["-drive", "2", "erase", "quick"])
        await #expect(throws: ExplorerError.self) { try await services.eraseDisc(quick: false, drive: "IOService:/gone") }
        #expect(runner.requests.count == 1, "nothing runs for a drive that is gone")

        let item = try temp.createFile("Holiday/a.txt", contents: "a")
        try await services.burnFiles([item], title: "Holiday", device: TwoOpticalDrives.second.id, options: BurnOptions(verifies: true, ejects: false),
                                     progress: { _ in })
        let burn = try #require(runner.requests.last)
        #expect(burn.executable.path == "/usr/bin/hdiutil")
        #expect(Array(burn.arguments.prefix(1)) == ["burn"])
        #expect(Array(burn.arguments.dropFirst(2)) == ["-device", TwoOpticalDrives.second.id, "-verifyburn", "-noeject", "-puppetstrings"])
        let count = runner.requests.count
        await #expect(throws: ExplorerError.self, "a drive that only reads is refused") {
            try await services.burnFiles([item], title: "Holiday", device: TwoOpticalDrives.first.id, options: BurnOptions(), progress: { _ in })
        }
        #expect(runner.requests.count == count, "nothing is copied for a drive that cannot burn")
    }

    // MARK: DEV-039

    @Test func newDiskImageFromFolderCreatesTheImageNextToIt() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        try await fixture.select(["Downloads/Photos"], in: tab)
        let state = fixture.state(.driveNewDiskImageFromFolder)
        #expect(state.isEnabled && state.title == .selection(.name("Photos")))
        #expect(await fixture.perform(.driveNewDiskImageFromFolder) == .performed)
        let outcome = try await fixture.runLastJob()
        #expect(fixture.drives.calls.last == "createImage:Photos:Photos")
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["Photos.dmg"])
        try await fixture.select(["Downloads/notes.txt"], in: tab)
        #expect(!fixture.state(.driveNewDiskImageFromFolder).isEnabled)
    }

    @Test func newDiskImageTakesTheSheetsOptions() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        try await fixture.select(["Downloads/Photos"], in: tab)
        var chosen = DiskImageCreationOptions(name: "Holiday", format: .readOnly, encryption: .aes128, password: DiskPassword("secret"))
        chosen.destination = fixture.folderURL("Desktop")
        fixture.panels.diskImageChoice = .create(chosen)
        #expect(await fixture.perform(.driveNewDiskImageFromFolder) == .performed)
        let request = try #require(fixture.panels.diskImageRequests.last)
        #expect(request.folder.commandPath == fixture.url("Downloads/Photos").commandPath)
        #expect(request.options.name == "Photos" && request.options.encryption == .none && request.options.format == .compressed)
        _ = try await fixture.runLastJob()
        #expect(fixture.drives.state.current.createOptions.last == chosen)
        fixture.panels.diskImageChoice = .cancelled
        let jobs = fixture.submittedJobs.count
        #expect(await fixture.perform(.driveNewDiskImageFromFolder) == .cancelled)
        #expect(fixture.submittedJobs.count == jobs, "a cancelled sheet creates nothing")
    }

    @Test func theEncryptedPayloadPresetsAES256() async throws {
        let (fixture, window) = try await setup()
        let folder = FileItem(url: fixture.folderURL("Downloads/Photos"), kind: .folder)
        let context = CommandContext(app: fixture.app, window: window, surface: .dialog, targetKind: .folder, clickedItem: folder, items: [folder],
                                     payload: DriveCommands.encryptedImagePayload)
        fixture.panels.diskImageChoice = .create(DiskImageCreationOptions(name: "Photos", encryption: .aes256, password: DiskPassword("pw")))
        #expect(fixture.app.dispatcher.state(of: .driveNewDiskImageFromFolder, in: context).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.driveNewDiskImageFromFolder, in: context) == .performed)
        #expect(fixture.panels.diskImageRequests.last?.options.encryption == .aes256)
        _ = try await fixture.runLastJob()
        #expect(fixture.drives.state.current.createOptions.last?.encryption == .aes256)
        #expect(fixture.drives.state.current.createOptions.last?.password == DiskPassword("pw"))
    }

    @Test func anEncryptedImageWithoutTheSheetPointsToDiskUtility() async throws {
        let (fixture, window) = try await setup()
        let folder = FileItem(url: fixture.folderURL("Downloads/Photos"), kind: .folder)
        let context = CommandContext(app: fixture.app, window: window, surface: .dialog, targetKind: .folder, clickedItem: folder, items: [folder],
                                     payload: DriveCommands.encryptedImagePayload)
        fixture.panels.diskImageChoice = .unsupported
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "open") }
        #expect(await fixture.app.dispatcher.perform(.driveNewDiskImageFromFolder, in: context) == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the explanation")
            return
        }
        #expect(request.message == CommandTexts.encryptedImageNeedsPassword)
        #expect(fixture.submittedJobs.isEmpty, "no unencrypted image instead")
        #expect(fixture.systemLinks.opened.current == ["app:" + SystemApp.diskUtility.rawValue])
    }

    @Test func anUnencryptedImageWithoutTheSheetUsesTheDefaults() async throws {
        let (fixture, window) = try await setup()
        let tab = try #require(window.activeTab)
        try await fixture.select(["Downloads/Photos"], in: tab)
        fixture.panels.diskImageChoice = .unsupported
        #expect(await fixture.perform(.driveNewDiskImageFromFolder) == .performed)
        _ = try await fixture.runLastJob()
        let options = try #require(fixture.drives.state.current.createOptions.last)
        #expect(options.name == "Photos" && options.encryption == .none && options.format == .compressed)
    }

    // MARK: DEV-017, DEV-019, PANE-147

    /// Without the app's Format sheet the drive is formatted in Disk Utility.
    @Test func formatContinuesInDiskUtility() async throws {
        let (fixture, window) = try await setup()
        let context = context(fixture, window, Self.usb())
        #expect(fixture.app.dispatcher.state(of: .driveFormat, in: context).isEnabled)
        await fixture.app.dispatcher.perform(.driveFormat, in: context)
        #expect(fixture.panels.calls == ["format:KINGSTON"], "the app was asked for its sheet first")
        #expect(fixture.systemLinks.opened.current == ["app:" + SystemApp.diskUtility.rawValue])
    }

    /// DEV-017: Format… opens MacExplorer's Format sheet for the volume (the sheet asks the
    /// destructive confirmation and formats); Disk Utility is not involved. The startup volume
    /// cannot be formatted, and an unreadable disk is formatted as its partition.
    @Test func formatOpensTheAppsSheetForTheDrive() async throws {
        var stick = Self.usb()
        stick.bsdName = "disk4s1"
        stick.capacity = VolumeCapacity(total: 16_000_000_000, available: 8_000_000_000)
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup)
        let (fixture, window) = try await setup(volumes: [stick, startup])
        let context = context(fixture, window, stick)
        let target = try #require(DriveCommands.formatTarget(in: context))
        fixture.panels.sheets.format = .formatted(FormatRequest(target: target, fileSystem: .exfat, label: "STICK"))
        #expect(await fixture.app.dispatcher.perform(.driveFormat, in: context) == .performed)
        let shown = try #require(fixture.panels.sheets.formatTargets.last)
        #expect(shown.bsdName == "disk4s1" && shown.displayName == "KINGSTON" && !shown.isWholeDisk)
        #expect(shown.capacity == 16_000_000_000 && shown.isRemovable && !shown.isProtected)
        #expect(VolumeFormatter.defaultFileSystem(for: shown) == .fat32, "a 16 GB stick defaults to FAT32")
        #expect(fixture.systemLinks.opened.current.isEmpty, "no detour through Disk Utility")
        fixture.panels.sheets.format = .cancelled
        #expect(await fixture.app.dispatcher.perform(.driveFormat, in: context) == .cancelled)
        #expect(fixture.systemLinks.opened.current.isEmpty)
        // The startup volume offers no Format….
        #expect(fixture.app.dispatcher.state(of: .driveFormat, in: self.context(fixture, window, startup, surface: .contextMenu)).isHidden)
        #expect(!fixture.app.dispatcher.state(of: .driveFormat, in: self.context(fixture, window, startup)).isEnabled)
        // An unreadable disk (DEV-011) is formatted as its partition.
        let ntfs = UnmountedDisk(bsdName: "disk5s1", wholeDiskBSDName: "disk5", volumeName: "WINDATA", mediaSize: 64_000_000_000,
                                 mediaContent: UnreadableMediaFormat.microsoftBasicDataGUID, deviceProtocol: "USB")
        try await fixture.setVolumes([stick, startup], unmounted: [ntfs])
        try await fixture.set(false, for: AppSettings.Keys.viewHideEmptyDrives)
        let item = try #require(ThisMacContents.unmountedDiskItems(app: fixture.app).first)
        let disk = CommandContext(app: fixture.app, window: window, surface: .contextMenu, targetKind: .removableVolume, clickedItem: item, items: [item])
        #expect(fixture.app.dispatcher.state(of: .driveFormat, in: disk).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.driveFormat, in: disk) == .cancelled)
        let partition = try #require(fixture.panels.sheets.formatTargets.last)
        #expect(partition.bsdName == "disk5s1" && !partition.isWholeDisk && partition.isRemovable && partition.capacity == 64_000_000_000)
        #expect(VolumeFormatter.defaultFileSystem(for: partition) == .exfat, "larger than 32 GB: ExFAT")
    }

    @Test func checkForErrorsReportsAHealthyVolume() async throws {
        let (fixture, window) = try await setup()
        let context = context(fixture, window, Self.usb())
        #expect(fixture.app.dispatcher.state(of: .driveFirstAid, in: context).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.driveFirstAid, in: context) == .performed)
        #expect(fixture.drives.calls.last == "verifyVolume:KINGSTON")
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the result")
            return
        }
        LocalizationOverride.withLanguage("en") { #expect(CommandTexts.firstAidNoErrors == "No errors were found.") }
        LocalizationOverride.withLanguage("de") { #expect(CommandTexts.firstAidNoErrors == "Es wurden keine Fehler gefunden.") }
        #expect(request.message == CommandTexts.firstAidNoErrors)
        #expect(request.buttons.map(\.id) == ["ok", DriveCommands.detailsButtonID])
        #expect(fixture.systemLinks.opened.current.isEmpty, "the check runs in MacExplorer")
    }

    @Test func foundErrorsOfferRepairAndRepairRunsIt() async throws {
        let (fixture, window) = try await setup()
        fixture.drives.state.update { $0.checkReports = [VolumeCheckReport(foundProblems: true, isRepair: false, log: "error -69845"),
                                                         VolumeCheckReport(foundProblems: false, isRepair: true, log: "repaired")] }
        var answers = [DriveCommands.repairButtonID, "ok"]
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: answers.isEmpty ? "ok" : answers.removeFirst()) }
        #expect(await fixture.app.dispatcher.perform(.driveFirstAid, in: context(fixture, window, Self.usb())) == .performed)
        #expect(fixture.drives.calls.suffix(2) == ["verifyVolume:KINGSTON", "repairVolume:KINGSTON"])
        let alerts = fixture.dialogs.calls.compactMap { call -> AlertRequest? in
            if case .showAlert(let request) = call { return request }
            return nil
        }
        #expect(alerts.count == 2)
        #expect(alerts.first?.message == CommandTexts.firstAidErrorsFound("KINGSTON"))
        #expect(alerts.first?.buttons.first?.id == DriveCommands.repairButtonID)
        #expect(alerts.last?.message == CommandTexts.firstAidRepaired("KINGSTON"))
    }

    @Test func theStartupVolumeOffersNoRepairButTheRecoveryHint() {
        let report = VolumeCheckReport(foundProblems: true, isRepair: false, log: "error")
        let startup = DriveCommands.firstAidAlert(report, volumeName: "Macintosh HD", isStartupVolume: true)
        #expect(!startup.buttons.contains { $0.id == DriveCommands.repairButtonID })
        #expect(startup.informativeText == CommandTexts.firstAidStartupHint)
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.firstAidStartupHint == "Repariere das Startvolume in der macOS-Wiederherstellung.")
        }
        let failed = DriveCommands.firstAidAlert(VolumeCheckReport(foundProblems: true, isRepair: true, log: ""), volumeName: "USB", isStartupVolume: false)
        #expect(failed.buttons.first?.id == DriveCommands.diskUtilityButtonID)
        #expect(failed.buttons.contains { $0.id == DriveCommands.detailsButtonID })
    }

    @Test func showDetailsOpensTheRawOutput() async throws {
        let (fixture, window) = try await setup()
        fixture.drives.state.update { $0.checkReports = [VolumeCheckReport(foundProblems: false, isRepair: false, log: "Checking volume\nOK")] }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: DriveCommands.detailsButtonID) }
        #expect(await fixture.app.dispatcher.perform(.driveFirstAid, in: context(fixture, window, Self.usb())) == .performed)
        try await eventuallyOnMain("the log opens") { !fixture.fakes.applications.opened.isEmpty }
        let log = try #require(fixture.fakes.applications.opened.last)
        #expect(log.pathExtension == "log")
        #expect(try String(contentsOf: log, encoding: .utf8) == "Checking volume\nOK")
        try? FileManager.default.removeItem(at: log)
    }

    @Test func theCheckRequestRunsDiskutilOnTheMountPoint() {
        let request = LiveDriveServices.checkRequest(for: Self.usb(), repair: false)
        #expect(request.executable.path == "/usr/sbin/diskutil")
        #expect(request.arguments == ["verifyVolume", "/Volumes/KINGSTON"])
        #expect(LiveDriveServices.checkRequest(for: Self.usb(), repair: true).arguments.first == "repairVolume")
        let failed = LiveDriveServices.report(of: ProcessResult(exitStatus: 1, standardOutput: Data("Error: -69845".utf8)), repair: false)
        #expect(failed.foundProblems && failed.log == "Error: -69845")
        #expect(!LiveDriveServices.report(of: ProcessResult(exitStatus: 0, standardOutput: Data("OK".utf8)), repair: true).foundProblems)
    }

    /// DEV-024: Encrypt on an HFS+ volume explains "“NAME” must be erased as APFS (Encrypted)
    /// first." and its [Format…] performs Format… (`drive.format`): the app's Format sheet, which
    /// offers APFS (Encrypted). Only without the sheet does the drive continue in Disk Utility.
    @Test func encryptOnAnHFSVolumeOffersFormatWithTheFormatSheet() async throws {
        let hfs = Self.usb("Archive", fileSystem: "hfs")
        let apfs = Self.usb("KINGSTON", disk: "disk5")
        let (fixture, window) = try await setup(volumes: [hfs, apfs])
        let encrypt = fixture.app.dispatcher.state(of: .driveEncrypt, in: context(fixture, window, apfs, surface: .contextMenu))
        #expect(encrypt.isEnabled && encrypt.title == .selection(.name("KINGSTON")))
        #expect(fixture.app.dispatcher.state(of: .driveDecrypt, in: context(fixture, window, apfs, surface: .contextMenu)).isHidden)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "format") }
        fixture.panels.sheets.format = .cancelled
        #expect(await fixture.app.dispatcher.perform(.driveEncrypt, in: context(fixture, window, hfs)) == .cancelled)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the explanation")
            return
        }
        #expect(request.message == VolumeEncryptionService.requiresEraseMessage(volumeName: "Archive"))
        #expect(request.informativeText == CommandTexts.eraseFirstDetail("Archive"))
        #expect(request.buttons.first?.title == CommandCatalog.title(of: .driveFormat), "it offers Format…")
        #expect(fixture.panels.passwordRequests.isEmpty, "no password is asked for an HFS+ volume")
        #expect(fixture.panels.sheets.formatTargets.map(\.displayName) == ["Archive"], "[Format…] opens the app's Format sheet")
        #expect(fixture.systemLinks.opened.current.isEmpty, "no detour through Disk Utility")
        LocalizationOverride.withLanguage("en") {
            #expect(CommandTexts.eraseFirstDetail("Archive") == "Formatting erases everything on “Archive”. Choose APFS (Encrypted) as the file system.")
            #expect(VolumeEncryptionService.requiresEraseMessage(volumeName: "Archive") == "“Archive” must be erased as APFS (Encrypted) first.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.eraseFirstDetail("Archive") == "Beim Formatieren wird alles auf „Archive“ gelöscht. Wähle APFS (verschlüsselt) als Dateisystem.")
        }

        // Without the app's Format sheet the drive is formatted in Disk Utility.
        fixture.panels.sheets.format = .unsupported
        #expect(await fixture.app.dispatcher.perform(.driveEncrypt, in: context(fixture, window, hfs)) == .performed)
        #expect(fixture.systemLinks.opened.current == ["app:" + SystemApp.diskUtility.rawValue])
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.app.dispatcher.perform(.driveEncrypt, in: context(fixture, window, apfs)) == .cancelled)
    }

    /// DEV-024: Encrypt asks for the new password with verification and hint in the app's sheet
    /// and starts the conversion as a job; the password reaches `diskutil` only through the
    /// service (standard input), never a menu title, log or alert.
    @Test func encryptAsksForThePasswordAndRunsAsAJob() async throws {
        var apfs = Self.usb("KINGSTON", disk: "disk5")
        apfs.bsdName = "disk5s1"
        let (fixture, window) = try await setup(volumes: [apfs])
        fixture.panels.passwordChoices = [.entered(VolumePasswordAnswer(newPassword: DiskPassword("n3w-Secret"), hint: "the pet"))]
        #expect(await fixture.app.dispatcher.perform(.driveEncrypt, in: context(fixture, window, apfs)) == .performed)
        #expect(fixture.submittedJobs.count == 1, "the encryption runs as a job of the File Operations window")
        let request = try #require(fixture.panels.passwordRequests.first)
        #expect(request.purpose == .encrypt && request.asksForNewPassword && !request.asksForCurrentPassword)
        #expect(request.title == DriveCommands.withoutEllipsis(VolumeEncryptionService.encryptTitle(volumeName: "KINGSTON")))
        #expect(request.confirmTitle == CommandTexts.encryptButton)
        _ = try await fixture.runLastJob()
        #expect(fixture.drives.calls.contains("encrypt:disk5s1:the pet"))
        #expect(fixture.drives.state.current.passwordsGiven == ["n3w-Secret"])
        #expect(!fixture.drives.calls.joined().contains("n3w-Secret"))
        #expect(fixture.systemLinks.opened.current.isEmpty, "no detour through Disk Utility")
        #expect(!"\(VolumePasswordAnswer(newPassword: DiskPassword("n3w-Secret")))".contains("n3w-Secret"), "descriptions hide passwords")
    }

    /// DEV-024: a locked volume unlocks in the app: a wrong password asks again with "The password
    /// is incorrect.", the right one unlocks and "Remember this password in my keychain" stores it,
    /// so the next Unlock does not ask.
    @Test func unlockAsksAgainAfterAWrongPasswordAndRemembersIt() async throws {
        let (fixture, window) = try await setup()
        let locked = UnmountedDisk(bsdName: "disk6s1", wholeDiskBSDName: "disk6", volumeName: "Vault", volumeKind: "apfs", isLockedEncryptedVolume: true)
        try await fixture.setVolumes([Self.usb()], unmounted: [locked])
        // With the default view.hideEmptyDrives = true: a locked volume is no empty drive.
        #expect(fixture.app.settings[AppSettings.Keys.viewHideEmptyDrives])
        let item = try #require(ThisMacContents.unmountedDiskItems(app: fixture.app).first)
        let unlock = CommandContext(app: fixture.app, window: window, surface: .contextMenu, targetKind: .removableVolume, clickedItem: item, items: [item])
        fixture.panels.passwordChoices = [
            .entered(VolumePasswordAnswer(currentPassword: DiskPassword("wrong"))),
            .entered(VolumePasswordAnswer(currentPassword: DiskPassword("secret"), remembersInKeychain: true)),
        ]
        #expect(await fixture.app.dispatcher.perform(.driveUnlock, in: unlock) == .performed)
        #expect(fixture.panels.passwordRequests.map(\.problem) == [nil, CommandTexts.wrongVolumePassword])
        let request = try #require(fixture.panels.passwordRequests.first)
        #expect(request.purpose == .unlock && request.offersKeychain)
        #expect(request.message == VolumeEncryptionService.unlockPrompt(volumeName: "Vault"))
        LocalizationOverride.withLanguage("de") {
            #expect(VolumeEncryptionService.unlockPrompt(volumeName: "Vault") == "Gib das Passwort ein, um „Vault“ zu entsperren.")
            #expect(VolumeEncryptionService.rememberPasswordLabel == "Dieses Passwort im Schlüsselbund sichern")
        }
        #expect(fixture.drives.calls.filter { $0.hasPrefix("unlock") } == ["unlock:disk6s1", "unlock:disk6s1"])
        #expect(fixture.drives.calls.contains("remember:disk6s1"))
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.volumeUnlocked("Vault"))
        // The keychain's password unlocks without the sheet.
        #expect(await fixture.app.dispatcher.perform(.driveUnlock, in: unlock) == .performed)
        #expect(fixture.panels.passwordRequests.count == 2)
        #expect(fixture.drives.calls.filter { $0.hasPrefix("unlock") }.count == 3)
    }

    /// DEV-024: Decrypt and Change Password ask for the current password (Change Password also
    /// for the new one); a cancelled sheet changes nothing.
    @Test func decryptAndChangePasswordUseTheSheet() async throws {
        var encrypted = Self.usb("Secure", disk: "disk7")
        encrypted.isEncrypted = true
        encrypted.bsdName = "disk7s1"
        let (fixture, window) = try await setup(volumes: [encrypted])
        fixture.panels.passwordChoices = [.cancelled]
        #expect(await fixture.app.dispatcher.perform(.driveChangePassword, in: context(fixture, window, encrypted)) == .cancelled)
        #expect(fixture.drives.state.current.passwordsGiven.isEmpty)
        fixture.panels.passwordChoices = [.entered(VolumePasswordAnswer(currentPassword: DiskPassword("secret"), newPassword: DiskPassword("other"),
                                                                        hint: nil))]
        #expect(await fixture.app.dispatcher.perform(.driveChangePassword, in: context(fixture, window, encrypted)) == .performed)
        #expect(fixture.drives.calls.contains("changePassword:disk7s1:-"))
        #expect(fixture.panels.passwordRequests.last?.purpose == .changePassword)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.volumePasswordChanged("Secure"))
        LocalizationOverride.withLanguage("de") { #expect(CommandTexts.wrongVolumePassword == "Das Passwort ist falsch.") }
        let decrypt = context(fixture, window, encrypted, surface: .contextMenu)
        #expect(fixture.app.dispatcher.state(of: .driveDecrypt, in: decrypt).isEnabled)
        fixture.panels.passwordChoices = [.entered(VolumePasswordAnswer(currentPassword: DiskPassword("other")))]
        #expect(await fixture.app.dispatcher.perform(.driveDecrypt, in: decrypt) == .performed)
        #expect(fixture.drives.calls.contains("decrypt:disk7s1"))
        #expect(fixture.panels.passwordRequests.last?.purpose == .decrypt)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.decryptionStarted("Secure"))
    }

    /// Without the app's Clean Up sheet, System Settings ▸ Storage opens.
    @Test func cleanUpOpensStorageSettings() async throws {
        let (fixture, window) = try await setup()
        await fixture.app.dispatcher.perform(.driveCleanUp, in: context(fixture, window, Self.usb()))
        #expect(fixture.panels.calls == ["cleanUp:KINGSTON"], "the app was asked for its sheet first")
        #expect(fixture.panels.sheets.cleanUpVolumes.map(\.id) == [Self.usb().id])
        #expect(fixture.systemLinks.opened.current == ["pane:" + SystemSettingsPane.storage.rawValue])
    }

    /// DEV-021, PANE-145: Clean Up… of a local, writable volume shows MacExplorer's checklist
    /// sheet; a read-only volume goes to System Settings ▸ Storage without it, and network
    /// volumes have no Clean Up….
    @Test func cleanUpShowsTheAppsChecklistForLocalVolumes() async throws {
        let locked = FakeVolumeEvents.volume(name: "Archive", mountPoint: "/Volumes/Archive", uuid: "RO", isReadOnly: true)
        let share = FakeVolumeEvents.volume(name: "share", mountPoint: "/Volumes/share", uuid: "SHARE", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/share"), volumeClass: .network)
        let (fixture, window) = try await setup(volumes: [Self.usb(), locked, share])
        fixture.panels.sheets.cleanUp = .completed
        #expect(await fixture.app.dispatcher.perform(.driveCleanUp, in: context(fixture, window, Self.usb())) == .performed)
        #expect(fixture.panels.calls == ["cleanUp:KINGSTON"])
        #expect(fixture.systemLinks.opened.current.isEmpty, "the checklist runs in MacExplorer")
        fixture.panels.sheets.cleanUp = .cancelled
        #expect(await fixture.app.dispatcher.perform(.driveCleanUp, in: context(fixture, window, Self.usb())) == .cancelled)
        #expect(await fixture.app.dispatcher.perform(.driveCleanUp, in: context(fixture, window, locked)) == .performed)
        #expect(fixture.panels.calls.filter { $0.hasPrefix("cleanUp") }.count == 2, "a read-only volume gets no sheet")
        #expect(fixture.systemLinks.opened.current == ["pane:" + SystemSettingsPane.storage.rawValue])
        #expect(!fixture.app.dispatcher.state(of: .driveCleanUp, in: context(fixture, window, share)).isEnabled, "network volumes")
    }

    // MARK: DEV-027, DEV-031

    @Test func importPicturesIsOfferedForCameraCards() async throws {
        var card = FakeVolumeEvents.volume(name: "EOS_DIGITAL", mountPoint: "/Volumes/EOS_DIGITAL", uuid: "SD", kind: .memoryCard)
        card.hasDCIMFolder = true
        let (fixture, window) = try await setup(volumes: [card, Self.usb()])
        #expect(fixture.app.dispatcher.state(of: .driveImportPictures, in: context(fixture, window, card)).isEnabled)
        #expect(fixture.app.dispatcher.state(of: .driveImportPictures, in: context(fixture, window, Self.usb())).isHidden)
        #expect(await fixture.app.dispatcher.perform(.driveImportPictures, in: context(fixture, window, card)) == .performed)
        let job = try #require(fixture.submittedJobs.last as? ImportJob)
        #expect(job.destination.commandPath == fixture.folderURL("Pictures").commandPath)
    }

    /// DEV-031: when the import finished, the destination opens in a new tab of the window; the
    /// Import sheet's destination wins over the default.
    @Test func aSuccessfulImportOpensTheDestinationInANewTab() async throws {
        var card = FakeVolumeEvents.volume(name: "EOS_DIGITAL", mountPoint: "/Volumes/EOS_DIGITAL", uuid: "SD", kind: .memoryCard)
        card.hasDCIMFolder = true
        let (fixture, window) = try await setup(volumes: [card])
        let destination = fixture.folderURL("Pictures/Imported")
        fixture.folder("Pictures/Imported")
        fixture.panels.importChoice = .importItems(ImportPicturesOptions(destination: destination, subfolders: .yearMonth))
        #expect(await fixture.app.dispatcher.perform(.driveImportPictures, in: context(fixture, window, card)) == .performed)
        #expect(fixture.panels.importRequests.last?.sourceName == "EOS_DIGITAL")
        try await eventuallyOnMain("the destination opens in a new tab") {
            window.tabs.count == 2 && window.activeTab?.location.folderURL?.commandPath == destination.commandPath
        }
        // A failed import opens nothing.
        fixture.fakes.runner.setAutoOutcome(nil)
        #expect(await fixture.app.dispatcher.perform(.driveImportPictures, in: context(fixture, window, card)) == .performed)
        let id = try #require(fixture.fakes.runner.submittedJobs.last?.id)
        fixture.fakes.runner.fail(id, failure: OperationFailure(error: ExplorerError(.deviceGone, itemName: "EOS_DIGITAL")))
        try await eventuallyOnMain("the job ends") { fixture.app.operations.job(id)?.isFinished == true }
        await fixture.settle()
        #expect(window.tabs.count == 2)
    }

    @Test func menusWithoutAVolumeDisableTheVolumeCommands() async throws {
        let (fixture, _) = try await setup()
        for command: CommandID in [.driveEject, .driveFormat, .driveFirstAid, .driveCleanUp] {
            #expect(!fixture.state(command).isEnabled, "\(command)")
        }
        fixture.environment.drives = nil
        #expect(!fixture.state(.driveEjectAll).isEnabled, "no drive service")
    }

    // MARK: DEV-005, DEV-011 (disks without a mounted file system)

    @Test func openingAnUnreadableDiskOffersFormatEjectAndDiskUtility() async throws {
        let (fixture, window) = try await setup()
        let ntfs = UnmountedDisk(bsdName: "disk5s1", wholeDiskBSDName: "disk5", volumeName: "WINDATA",
                                 mediaContent: UnreadableMediaFormat.microsoftBasicDataGUID)
        try await fixture.setVolumes([Self.usb()], unmounted: [ntfs])
        try await fixture.set(false, for: AppSettings.Keys.viewHideEmptyDrives)
        let item = try #require(ThisMacContents.unmountedDiskItems(app: fixture.app).first)
        #expect(VirtualItems.target(of: item) == .disk(bsdName: "disk5s1"))
        let tab = try #require(window.activeTab)
        let before = tab.location

        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: UnreadableDiskTexts.formatButtonID) }
        await fixture.app.openIntents.open([item], in: tab)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the unreadable-disk alert, got \(fixture.dialogs.callNames)")
            return
        }
        #expect(request.message == UnreadableDiskTexts.title)
        let format = try #require(UnreadableDiskTexts.detail(for: ntfs))
        #expect(request.informativeText?.contains(format) == true, "the detected format")
        #expect(request.buttons.map(\.id) == [UnreadableDiskTexts.formatButtonID, UnreadableDiskTexts.ejectButtonID,
                                               UnreadableDiskTexts.diskUtilityButtonID, AlertButton.cancel.id])
        #expect(fixture.systemLinks.opened.current == ["app:" + SystemApp.diskUtility.rawValue], "Format… continues in Disk Utility")

        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: UnreadableDiskTexts.ejectButtonID) }
        await fixture.app.openIntents.open([item], in: tab)
        try await eventuallyOnMain("the whole disk is ejected") { fixture.drives.calls.contains("ejectDisk:disk5") }

        let links = fixture.systemLinks.opened.current.count
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: AlertButton.cancel.id) }
        await fixture.app.openIntents.open([item], in: tab)
        #expect(fixture.systemLinks.opened.current.count == links, "Cancel does nothing")
        #expect(tab.location == before, "an unreadable disk never navigates")
        LocalizationOverride.withLanguage("de") {
            #expect(UnreadableDiskTexts.title == "Dieses Volume kann von macOS nicht gelesen werden")
            #expect(UnreadableDiskTexts.detail(for: ntfs) == "Windows-Partition (NTFS, ReFS oder BitLocker)")
        }
    }

    @Test func openingAReadableUnmountedDiskMountsAndOpensIt() async throws {
        let (fixture, window) = try await setup()
        let card = UnmountedDisk(bsdName: "disk6s1", wholeDiskBSDName: "disk6", volumeName: "CARD", volumeKind: "msdos", isMountable: true)
        try await fixture.setVolumes([Self.usb()], unmounted: [card])
        try await fixture.set(false, for: AppSettings.Keys.viewHideEmptyDrives)
        let item = try #require(ThisMacContents.unmountedDiskItems(app: fixture.app).first)
        let tab = try #require(window.activeTab)
        let opening = Task { await fixture.app.openIntents.open([item], in: tab) }
        try await eventuallyOnMain("the disk mounts") { fixture.drives.calls.contains("mountDisk:disk6s1") }
        var mounted = FakeVolumeEvents.volume(name: "CARD", mountPoint: "/Volumes/CARD", uuid: "CARD-UUID", fileSystemType: "msdos")
        mounted.bsdName = "disk6s1"
        fixture.fileSystem.addFolder("/Volumes/CARD")
        try await fixture.setVolumes([Self.usb(), mounted])
        await opening.value
        #expect(tab.location.folderURL?.commandPath == "/Volumes/CARD", "the mounted volume opens")
    }

    // MARK: DEV-024, D-56 (Unlock, Change Password)

    @Test func unlockIsOfferedForLockedEncryptedVolumesAndContinuesInDiskUtility() async throws {
        let (fixture, window) = try await setup()
        let locked = UnmountedDisk(bsdName: "disk6s1", wholeDiskBSDName: "disk6", volumeName: "Vault", volumeKind: "apfs", isLockedEncryptedVolume: true)
        try await fixture.setVolumes([Self.usb()], unmounted: [locked])
        // With the default view.hideEmptyDrives = true: a locked volume is no empty drive.
        #expect(fixture.app.settings[AppSettings.Keys.viewHideEmptyDrives])
        let item = try #require(ThisMacContents.unmountedDiskItems(app: fixture.app).first)
        let context = CommandContext(app: fixture.app, window: window, surface: .contextMenu, targetKind: .removableVolume, clickedItem: item, items: [item])
        let state = fixture.app.dispatcher.state(of: .driveUnlock, in: context)
        #expect(state.isEnabled && state.title == .selection(.name("Vault")))
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "open") }
        #expect(await fixture.app.dispatcher.perform(.driveUnlock, in: context) == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the explanation")
            return
        }
        #expect(request.message == VolumeEncryptionService.unlockTitle(volumeName: "Vault"))
        #expect(fixture.systemLinks.opened.current == ["app:" + SystemApp.diskUtility.rawValue])
        #expect(fixture.app.dispatcher.state(of: .driveUnlock, in: self.context(fixture, window, Self.usb(), surface: .contextMenu)).isHidden,
                "a mounted volume has nothing to unlock")
    }

    @Test func changePasswordIsOfferedForEncryptedLocalVolumes() async throws {
        var encrypted = Self.usb("Secure", disk: "disk7")
        encrypted.isEncrypted = true
        let (fixture, window) = try await setup(volumes: [encrypted, Self.usb()])
        #expect(fixture.app.dispatcher.state(of: .driveChangePassword, in: context(fixture, window, encrypted, surface: .contextMenu)).isEnabled)
        #expect(fixture.app.dispatcher.state(of: .driveChangePassword, in: context(fixture, window, Self.usb(), surface: .contextMenu)).isHidden)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.app.dispatcher.perform(.driveChangePassword, in: context(fixture, window, encrypted)) == .cancelled)
        #expect(fixture.systemLinks.opened.current.isEmpty)
    }

    // MARK: DEV-020 (burn folders)

    /// DEV-038: the burn folder collects aliases; Finish Burning burns their originals (ditto
    /// would copy the alias files themselves). An alias whose original is gone ends the burn.
    @Test func finishBurningBurnsTheOriginalsOfTheBurnFoldersAliases() async throws {
        let fixture = try await CommandFixture.make()
        let report = try fixture.temp.createFile("root/Users/alex/Documents/Report.txt", contents: "report")
        _ = try fixture.temp.createFolder("root/Users/alex/Desktop/Holiday.fpbf")
        let alias = URL(filePath: fixture.home + "/Desktop/Holiday.fpbf/Report.txt")
        try URL.writeBookmarkData(try report.bookmarkData(options: .suitableForBookmarkFile), to: alias)
        let plain = try fixture.temp.createFile("root/Users/alex/Desktop/Holiday.fpbf/notes.txt", contents: "notes")
        fixture.fileSystem.addFile(alias.path, kind: .alias)
        fixture.fileSystem.addFile(plain.path)
        fixture.app.dispatcher.environmentFacts = { [.burnerPresent] }
        try await fixture.openWindow(at: "Desktop/Holiday.fpbf")
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "burn") }
        #expect(await fixture.perform(.driveFinishBurning) == .performed)
        _ = try await fixture.runLastJob()
        let burned = try #require(fixture.drives.state.current.burnedItems.last)
        #expect(Set(burned.map { $0.resolvingSymlinksInPath().path }) == [report.resolvingSymlinksInPath().path, plain.resolvingSymlinksInPath().path])

        try FileManager.default.removeItem(at: report)
        #expect(await fixture.perform(.driveFinishBurning) == .performed)
        let error = await #expect(throws: ExplorerError.self) { _ = try await fixture.runLastJob() }
        #expect(error?.kind == .notFound)
        #expect(error?.itemName == "Report.txt", "the message names the alias")
        #expect(fixture.drives.state.current.burnedItems.count == 1, "nothing more was burned")
    }

    @Test func finishBurningBurnsTheBurnFolder() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Desktop/Holiday.fpbf")
        fixture.files(["c.txt"], in: "Desktop/Plain")
        fixture.app.dispatcher.environmentFacts = { [.burnerPresent] }
        try await fixture.openWindow(at: "Desktop/Plain")
        #expect(fixture.state(.driveFinishBurning).isHidden, "not a burn folder")
        try await fixture.openWindow(at: "Desktop/Holiday.fpbf")
        #expect(fixture.state(.driveFinishBurning).isEnabled)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "burn") }
        await fixture.perform(.driveFinishBurning)
        _ = try await fixture.runLastJob()
        #expect(fixture.drives.calls.last == "burnFiles:2:Holiday")
        fixture.app.dispatcher.environmentFacts = { [] }
        #expect(fixture.state(.driveFinishBurning).isHidden, "no burner")
    }

    // MARK: DEV-025 (AutoPlay)

    @Test func openAutoPlayOffersTheChoicesOfTheDrive() async throws {
        var card = FakeVolumeEvents.volume(name: "EOS_DIGITAL", mountPoint: "/Volumes/EOS_DIGITAL", uuid: "SD", kind: .memoryCard)
        card.hasDCIMFolder = true
        let (fixture, window) = try await setup(volumes: [card])
        let prompt = try #require(AutoPlayService.prompt(for: card))
        let context = context(fixture, window, card, surface: .contextMenu)
        #expect(fixture.app.dispatcher.state(of: .driveOpenAutoPlay, in: context).isEnabled)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: AutoPlayAction.takeNoAction.rawValue) }
        #expect(await fixture.app.dispatcher.perform(.driveOpenAutoPlay, in: context) == .cancelled)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the AutoPlay choices")
            return
        }
        #expect(request.message == prompt.title)
        #expect(request.buttons.map(\.id) == prompt.actions.filter { $0 != .takeNoAction }.map(\.rawValue) + [AutoPlayAction.takeNoAction.rawValue])
        #expect(request.buttons.last?.role == .cancel)
        let windows = fixture.app.windows.count
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: AutoPlayAction.openFolder.rawValue) }
        #expect(await fixture.app.dispatcher.perform(.driveOpenAutoPlay, in: context) == .performed)
        #expect(fixture.app.windows.count == windows + 1)
        #expect(fixture.app.windows.first?.activeTab?.location.folderURL?.commandPath == card.mountPoint.commandPath)
    }
}
