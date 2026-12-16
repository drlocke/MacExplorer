import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The password sheet of encrypted disk images (DEV-035).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DiskImagePasswordSheetTests {
    @Test func thePasswordAndTheKeychainChoiceAreReturned() async throws {
        let fixture = try await CoordinatorFixture.make()
        let devices = fixture.coordinator.devices
        let anchor = fixture.anchor
        try await inLanguage("en") {
            let task = Task { await devices.askDiskImagePassword(imageName: "Secret.dmg", isRetry: false, anchor: anchor) }
            let presentation = try await fixture.base.waitForPresentation()
            #expect(presentation.placement == .sheet(parent: fixture.browser))
            let sheet = try #require(devices.currentPasswordSheet)
            #expect(sheet.messageLabel.stringValue == "Enter a password to access “Secret.dmg”.")
            #expect(sheet.rememberBox.title == "Remember password in my keychain")
            #expect(sheet.rememberBox.state == .off)
            #expect(sheet.problemLabel.isHidden)
            #expect(!sheet.okButton.isEnabled, "OK needs a password")
            sheet.passwordField.stringValue = "correct horse"
            sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.passwordField))
            #expect(sheet.okButton.isEnabled)
            sheet.rememberBox.state = .on
            sheet.okButton.performClick(nil)
            let answer = try #require(await task.value)
            #expect(answer.password.value == "correct horse")
            #expect(answer.remembersPassword)
            #expect(String(describing: answer.password) == "••••", "the password never reaches logs")
        }
    }

    @Test func aWrongPasswordAsksAgainAndCancelReturnsNothing() async throws {
        let fixture = try await CoordinatorFixture.make()
        let devices = fixture.coordinator.devices
        let anchor = fixture.anchor
        try await inLanguage("de") {
            let task = Task { await devices.askDiskImagePassword(imageName: "Geheim.dmg", isRetry: true, anchor: anchor) }
            _ = try await fixture.base.waitForPresentation()
            let sheet = try #require(devices.currentPasswordSheet)
            #expect(sheet.messageLabel.stringValue == "Gib ein Passwort ein, um auf „Geheim.dmg“ zuzugreifen.")
            #expect(sheet.rememberBox.title == "Passwort im Schlüsselbund sichern")
            #expect(sheet.problemLabel.stringValue == "Das Passwort ist falsch. Versuche es noch einmal.")
            #expect(!sheet.problemLabel.isHidden)
            #expect(fixture.base.announcements.contains { $0.1 == .high }, "the wrong password is announced")
            deliver(Keys.escape, to: sheet.window)
            #expect(await task.value == nil)
        }
    }
}

/// The New Disk Image sheet (DEV-039).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct NewDiskImageSheetTests {
    static let folder = URL(filePath: "/Users/alex/Projects", directoryHint: .isDirectory)

    private func start(_ fixture: CoordinatorFixture) async throws -> (Task<DiskImageCreationOptions?, Never>, NewDiskImageSheet) {
        let devices = fixture.coordinator.devices
        let anchor = fixture.anchor
        let task = Task {
            await devices.chooseDiskImageOptions(folder: Self.folder, options: DiskImageCreationOptions(name: "Projects"),
                                                 formats: DiskImageCreationFormat.allCases, encryptions: DiskImageEncryption.allCases, anchor: anchor)
        }
        _ = try await fixture.base.waitForPresentation()
        return (task, try #require(devices.currentNewDiskImageSheet))
    }

    @Test func theDefaultsAreTheFolderNameCompressedAndTheParentFolder() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await inLanguage("en") {
            let (task, sheet) = try await start(fixture)
            #expect(sheet.window.title == "New Disk Image from “Projects”")
            #expect(sheet.nameField.stringValue == "Projects")
            #expect(SheetBuilder.selectedIdentifier(of: sheet.formatPopUp) == "UDZO")
            #expect(sheet.formatPopUp.itemArray.first?.title == "Compressed")
            #expect(SheetBuilder.selectedIdentifier(of: sheet.encryptionPopUp) == "none")
            #expect(sheet.destinationControl.url?.dialogPath == "/Users/alex")
            #expect(!sheet.form.isShown("password"), "no password without encryption")
            sheet.createButton.performClick(nil)
            let options = try #require(await task.value)
            #expect(options.name == "Projects")
            #expect(options.format == .compressed)
            #expect(options.encryption == .none)
            #expect(options.password == nil)
            #expect(options.destination?.dialogPath == "/Users/alex")
        }
    }

    @Test func aes256AsksForAMatchingPassword() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await inLanguage("en") {
            let (task, sheet) = try await start(fixture)
            SheetBuilder.select("AES-256", in: sheet.encryptionPopUp)
            sheet.encryptionPopUp.sendAction(sheet.encryptionPopUp.action, to: sheet.encryptionPopUp.target)
            #expect(sheet.form.isShown("password"))
            #expect(sheet.form.isShown("verify"))
            #expect(!sheet.createButton.isEnabled, "an encrypted image needs a password")
            sheet.passwordField.stringValue = "s3cret"
            sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.passwordField))
            sheet.verifyField.stringValue = "s3cre"
            sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.verifyField))
            #expect(sheet.problemLabel.stringValue == "The passwords don’t match.")
            #expect(!sheet.createButton.isEnabled)
            sheet.verifyField.stringValue = "s3cret"
            sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.verifyField))
            #expect(sheet.createButton.isEnabled)
            fixture.chooser.answers = [URL(filePath: "/Users/alex/Desktop", directoryHint: .isDirectory)]
            await sheet.chooseDestination()
            sheet.createButton.performClick(nil)
            let options = try #require(await task.value)
            #expect(options.encryption == .aes256)
            #expect(options.password?.value == "s3cret")
            #expect(options.destination?.dialogPath == "/Users/alex/Desktop")
        }
    }

    @Test func germanLabels() {
        let model = NewDiskImageModel(folder: Self.folder, options: DiskImageCreationOptions(name: "Projects"))
        let sheet = withLanguage("de") { NewDiskImageSheet(model: model, chooser: RecordingFolderChooser()) }
        #expect(sheet.window.title == "Neues Image von „Projects“")
        #expect(sheet.form.rows["format"]?.labelField?.stringValue == "Image-Format:")
        #expect(sheet.form.rows["encryption"]?.labelField?.stringValue == "Verschlüsselung:")
        #expect(sheet.createButton.title == "Erstellen")
    }
}

/// The Import Pictures and Videos sheet (DEV-031).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ImportSheetTests {
    @Test func theSheetDefaultsToPicturesAndYearMonthAndReturnsTheChoices() async throws {
        let fixture = try await CoordinatorFixture.make()
        let devices = fixture.coordinator.devices
        let anchor = fixture.anchor
        let pictures = fixture.base.url("Pictures")
        try await inLanguage("en") {
            let task = Task {
                await devices.chooseImportOptions(sourceName: "NO NAME", options: ImportPicturesSheetOptions(destination: pictures), anchor: anchor)
            }
            _ = try await fixture.base.waitForPresentation()
            let sheet = try #require(devices.currentImportSheet)
            #expect(sheet.window.title == "Import Pictures and Videos from “NO NAME”")
            #expect(sheet.destinationControl.url?.dialogPath == pictures.dialogPath)
            #expect(SheetBuilder.selectedIdentifier(of: sheet.subfoldersPopUp) == "yearMonth")
            #expect(sheet.subfoldersPopUp.itemArray.map(\.title) == ["None", "Year", "Year-Month (group by month)", "Date taken"])
            #expect(sheet.deleteBox.title == "Delete from device after importing")
            #expect(sheet.deleteBox.state == .off)
            #expect(sheet.openPhotosButton.title == "Open Photos")
            #expect(sheet.openImageCaptureButton.title == "Open Image Capture")
            sheet.deleteBox.state = .on
            SheetBuilder.select("year", in: sheet.subfoldersPopUp)
            sheet.importButton.performClick(nil)
            #expect(await task.value == .importItems(ImportPicturesSheetOptions(destination: pictures, subfolders: .year, deletesAfterImport: true)))
        }
    }

    @Test func openPhotosAndOpenImageCaptureEndTheSheet() async throws {
        let fixture = try await CoordinatorFixture.make()
        let devices = fixture.coordinator.devices
        let anchor = fixture.anchor
        let pictures = fixture.base.url("Pictures")
        for (button, expected) in [("openPhotos", ImportPicturesSheetAnswer.openPhotos), ("openImageCapture", .openImageCapture)] {
            let task = Task {
                await devices.chooseImportOptions(sourceName: "iPhone", options: ImportPicturesSheetOptions(destination: pictures), anchor: anchor)
            }
            try await eventuallyOnMain { devices.currentImportSheet != nil && fixture.base.host.visible.count == 1 }
            let sheet = try #require(devices.currentImportSheet)
            (button == "openPhotos" ? sheet.openPhotosButton : sheet.openImageCaptureButton).performClick(nil)
            #expect(await task.value == expected)
        }
        #expect(withLanguage("de") { ImportPicturesSheet.title(of: .yearMonth) } == "Jahr-Monat (nach Monat gruppieren)")
    }
}

/// The Burn Disc Image sheet (DEV-037).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct BurnDiscSheetTests {
    @Test func theSheetListsTheBurnersWithBothOptionsChecked() async throws {
        let fixture = try await CoordinatorFixture.make()
        let devices = fixture.coordinator.devices
        let anchor = fixture.anchor
        let burners = [OpticalDrive(id: "drive1", name: "HL-DT-ST DVDRW GX50N", canWriteCD: true, canWriteDVD: true),
                       OpticalDrive(id: "drive2", name: "Pioneer BDR-XD08", canWriteBD: true)]
        try await inLanguage("en") {
            let task = Task { await devices.chooseBurnOptions(imageName: "Install.iso", burners: burners, anchor: anchor) }
            _ = try await fixture.base.waitForPresentation()
            let sheet = try #require(devices.currentBurnSheet)
            #expect(sheet.window.title == "Burn “Install.iso” to Disc")
            #expect(sheet.burnerPopUp.itemArray.map(\.title) == ["HL-DT-ST DVDRW GX50N", "Pioneer BDR-XD08"])
            #expect(sheet.verifyBox.title == "Verify disc after burning")
            #expect(sheet.ejectBox.title == "Eject when done")
            #expect(sheet.verifyBox.state == .on)
            #expect(sheet.ejectBox.state == .on)
            sheet.burnerPopUp.selectItem(at: 1)
            sheet.ejectBox.state = .off
            sheet.burnButton.performClick(nil)
            let answer = try #require(await task.value)
            #expect(answer.burner.id == "drive2")
            #expect(answer.options == BurnOptions(verifies: true, ejects: false))
        }
    }

    @Test func withoutABurnerBurnIsDisabled() {
        let sheet = BurnDiscSheet(imageName: "a.iso", burners: [])
        #expect(!sheet.burnButton.isEnabled)
    }
}

/// The Format sheet (DEV-017).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct FormatSheetTests {
    static func target(capacity: Int64, removable: Bool, onInternalDisk: Bool = false, solidState: Bool = true, wholeDisk: Bool = false,
                       isProtected: Bool = false) -> FormatTarget {
        FormatTarget(bsdName: wholeDisk ? "disk7" : "disk7s1", displayName: "USB STICK", isWholeDisk: wholeDisk, capacity: capacity,
                     isRemovable: removable, isInternal: onInternalDisk, isSolidState: solidState, isProtected: isProtected)
    }

    /// Records format requests instead of running `diskutil`.
    final class RecordingFormatter {
        var requests: [FormatRequest] = []
    }

    private func sheet(_ target: FormatTarget, recorder: RecordingFormatter = RecordingFormatter(), confirms: Bool = true) -> FormatSheet {
        FormatSheet(model: FormatModel(target: target), capacityText: "16 GB", confirm: { _ in confirms }, perform: { request, progress in
            recorder.requests.append(request)
            progress(0.5)
            progress(1)
        })
    }

    @Test func theFieldsAreInWindowsOrder() {
        let whole = withLanguage("en") { sheet(Self.target(capacity: 16_000_000_000, removable: true, wholeDisk: true)) }
        #expect(whole.visibleRows == ["capacity", "fileSystem", "allocation", "restoreDefaults", "label", "scheme", "quickFormat"])
        #expect(whole.form.rows["capacity"]?.labelField?.stringValue == "Capacity:")
        #expect(whole.form.rows["allocation"]?.labelField?.stringValue == "Allocation unit size:")
        #expect(whole.restoreButton.title == "Restore Device Defaults")
        #expect(whole.quickFormatBox.title == "Quick Format")
        #expect(whole.startButton.title == "Start")
        #expect(whole.window.title == "Format “USB STICK”")
        let volume = sheet(Self.target(capacity: 500_000_000_000, removable: false))
        #expect(volume.visibleRows == ["capacity", "fileSystem", "restoreDefaults", "label", "quickFormat"],
                "no allocation size for APFS, no scheme for a single volume")
        let german = withLanguage("de") { sheet(Self.target(capacity: 16_000_000_000, removable: true, wholeDisk: true)) }
        #expect(german.form.rows["allocation"]?.labelField?.stringValue == "Größe der Zuordnungseinheit:")
        #expect(german.form.rows["label"]?.labelField?.stringValue == "Volumebezeichnung:")
        #expect(german.restoreButton.title == "Gerätestandards wiederherstellen")
        #expect(german.quickFormatBox.title == "Schnellformatierung")
        #expect(german.startButton.title == "Starten")
    }

    @Test func theDefaultFileSystemFollowsTheDevice() {
        #expect(FormatModel(target: Self.target(capacity: 16_000_000_000, removable: true)).fileSystem == .fat32)
        #expect(FormatModel(target: Self.target(capacity: 64_000_000_000, removable: true)).fileSystem == .exfat)
        #expect(FormatModel(target: Self.target(capacity: 500_000_000_000, removable: false, onInternalDisk: true)).fileSystem == .apfs)
        let sheet = sheet(Self.target(capacity: 64_000_000_000, removable: true))
        #expect(SheetBuilder.selectedIdentifier(of: sheet.fileSystemPopUp) == "exfat")
        SheetBuilder.select("apfs", in: sheet.fileSystemPopUp)
        sheet.fileSystemPopUp.sendAction(sheet.fileSystemPopUp.action, to: sheet.fileSystemPopUp.target)
        #expect(!sheet.form.isShown("allocation"), "allocation sizes are FAT and ExFAT only")
        sheet.restoreButton.performClick(nil)
        #expect(SheetBuilder.selectedIdentifier(of: sheet.fileSystemPopUp) == "exfat", "Restore Device Defaults")
        #expect(sheet.form.isShown("allocation"))
        #expect(SheetBuilder.selectedIdentifier(of: sheet.allocationPopUp) == "default")
    }

    @Test func quickFormatCannotBeUncheckedOnSSDs() {
        let ssd = withLanguage("en") { sheet(Self.target(capacity: 64_000_000_000, removable: true, solidState: true)) }
        #expect(!ssd.quickFormatBox.isEnabled)
        #expect(ssd.quickFormatBox.state == .on)
        #expect(ssd.quickFormatBox.toolTip == "A full format isn’t useful on solid-state drives.")
        let hdd = sheet(Self.target(capacity: 1_000_000_000_000, removable: false, solidState: false))
        #expect(hdd.quickFormatBox.isEnabled)
    }

    @Test func startAsksWithADestructiveEraseAndFormatsAsExFATTest() async throws {
        let fixture = try await CoordinatorFixture.make()
        let devices = fixture.coordinator.devices
        let anchor = fixture.anchor
        let target = Self.target(capacity: 64_000_000_000, removable: true)
        let recorder = RecordingProcessRunner()
        let formatter = VolumeFormatter(runner: recorder)
        try await inLanguage("en") {
            let task = Task { await devices.formatDrive(target, formatter: formatter, anchor: anchor) }
            _ = try await fixture.base.waitForPresentation()
            let sheet = try #require(devices.currentFormatSheet)
            sheet.labelField.stringValue = "TEST"
            sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.labelField))
            let start = Task { await sheet.start() }
            let alertPresentation = try await fixture.base.waitForPresentation(count: 2)
            #expect(alertPresentation.placement == .sheet(parent: sheet.window), "the confirmation is a sheet on the Format sheet")
            let alert = try #require(devices.currentFormatAlert)
            #expect(alert.content.message == "Formatting will erase all data on “USB STICK”.")
            #expect(alert.content.buttons.first { $0.id == "erase" }?.role == .destructive)
            #expect(alert.content.buttons.first { $0.id == "erase" }?.title == "Erase")
            #expect(alert.content.buttons.first { $0.id == "cancel" }?.role == .default, "Cancel is the default button")
            alert.choose("erase")
            await start.value
            #expect(sheet.statusLabel.stringValue == "Format complete.")
            #expect(sheet.cancelButton.title == "Close")
            let arguments = recorder.requests.map(\.arguments)
            #expect(arguments.first == ["eraseVolume", "ExFAT", "TEST", "disk7s1"], "an ExFAT volume named TEST")
            sheet.cancelButton.performClick(nil)
            let outcome = await task.value
            guard case .formatted(let request) = outcome else {
                Issue.record("the drive was formatted")
                return
            }
            #expect(request.fileSystem == .exfat)
            #expect(request.label == "TEST")
        }
    }

    @Test func cancellingTheConfirmationFormatsNothing() async throws {
        let recorder = RecordingFormatter()
        let sheet = sheet(Self.target(capacity: 16_000_000_000, removable: true), recorder: recorder, confirms: false)
        await sheet.start()
        #expect(recorder.requests.isEmpty)
        #expect(sheet.startButton.isEnabled)
    }

    @Test func theStartupDiskCannotBeFormatted() async throws {
        let fixture = try await CoordinatorFixture.make()
        let target = Self.target(capacity: 500_000_000_000, removable: false, onInternalDisk: true, isProtected: true)
        let outcome = await fixture.coordinator.devices.formatDrive(target, formatter: VolumeFormatter(runner: RecordingProcessRunner()),
                                                                   anchor: fixture.anchor)
        #expect(outcome == .cancelled)
        #expect(fixture.base.host.presentations.isEmpty, "no sheet for the startup disk")
        #expect(fixture.base.refusals == [VolumeFormatter.startupDiskMessage])
    }

    @Test func anEncryptedFormatKeepsThePasswordOutOfTheArguments() throws {
        let sheet = sheet(Self.target(capacity: 500_000_000_000, removable: false))
        SheetBuilder.select("apfsEncrypted", in: sheet.fileSystemPopUp)
        sheet.fileSystemPopUp.sendAction(sheet.fileSystemPopUp.action, to: sheet.fileSystemPopUp.target)
        #expect(sheet.form.isShown("password"))
        #expect(!sheet.startButton.isEnabled)
        sheet.model.password = "pa55word"
        sheet.model.verification = "pa55word"
        sheet.update()
        let request = try #require(sheet.model.request)
        #expect(request.password?.value == "pa55word")
        let commands = try VolumeFormatter(runner: RecordingProcessRunner()).commands(for: request)
        #expect(!commands.flatMap(\.arguments).contains { $0.contains("pa55word") })
    }
}

/// A process runner that records the requests and reports success with diskutil-style
/// progress, without starting any process (argument capture).
nonisolated final class RecordingProcessRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [ProcessRequest] = []

    /// The requests in order.
    var requests: [ProcessRequest] { lock.withLock { recorded } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        lock.withLock { recorded.append(request) }
        return ProcessResult(exitStatus: 0)
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        lock.withLock { recorded.append(request) }
        return AsyncThrowingStream { continuation in
            continuation.yield(.standardOutput(Data("[ / 0%..50%..100% ]".utf8)))
            continuation.yield(.exited(status: 0, terminatedBySignal: false))
            continuation.finish()
        }
    }
}
