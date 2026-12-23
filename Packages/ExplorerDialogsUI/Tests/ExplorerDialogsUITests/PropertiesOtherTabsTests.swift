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
@testable import ExplorerDialogsUI

/// Properties ▸ Previous Versions (PANE-130, DEV-156).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct PreviousVersionsTabTests {
    @Test func versionsAreListedAndRestoreAsksFirst() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/report.pages")
        let version = FileVersion(id: "v1", itemURL: url, name: "report.pages", modificationDate: Date(timeIntervalSinceReferenceDate: 800_000_000),
                                  size: 10, source: .document(identifier: Data([1])), contentURL: URL(filePath: "/tmp/v1.pages"))
        fixture.dataSource.setVersions(FileVersionList(itemURL: url, versions: [version], notes: ["Time Machine needs Full Disk Access."]), for: url)
        let controller = try await fixture.open([url], tab: .previousVersions)
        let tab = try #require(controller.tab(.previousVersions) as? PreviousVersionsTab)
        await tab.pendingLoad?.value
        #expect(tab.tableView.numberOfRows == 2, "the date bucket heading and the version (DEV-152)")
        #expect(tab.selectedVersion == version)
        #expect(tab.emptyLabel.isHidden)
        #expect(!tab.notesLabel.isHidden)
        #expect(tab.restoreButton.isEnabled)
        let restore = Task { await tab.restore(version) }
        try await fixture.answerAlert("restore", of: controller.model)
        await restore.value
        #expect(fixture.dataSource.restoredVersions.count == 1)
        #expect(fixture.dataSource.restoredVersions.first?.1 == nil)
    }

    @Test func cancellingTheRestoreQuestionChangesNothing() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/report.pages")
        let version = FileVersion(id: "v1", itemURL: url, name: "report.pages", modificationDate: Date(), size: nil, source: .document(identifier: Data()),
                                  contentURL: url)
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.previousVersions) as? PreviousVersionsTab)
        let restore = Task { await tab.restore(version) }
        try await fixture.answerAlert("cancel", of: controller.model)
        await restore.value
        #expect(fixture.dataSource.restoredVersions.isEmpty)
    }

    @Test func withoutVersionsTheEmptyStateIsShown() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/plain.txt")
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.previousVersions) as? PreviousVersionsTab)
        await tab.pendingLoad?.value
        #expect(!tab.emptyLabel.isHidden)
        #expect(!tab.restoreButton.isEnabled)
        #expect(!tab.openButton.isEnabled)
        #expect(withLanguage("de") { loc("properties.versions.restoreQuestion \("a.txt")") } == "Möchtest du die Vorgängerversion von „a.txt“ wirklich wiederherstellen?")
    }

    @Test func openUsesAReadOnlyCopyAndTimeMachineSettingsOpensTheSettings() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/report.pages")
        let copy = URL(filePath: "/tmp/copy.pages")
        let version = FileVersion(id: "v1", itemURL: url, name: "report.pages", modificationDate: Date(), size: nil, source: .document(identifier: Data()),
                                  contentURL: copy)
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.previousVersions) as? PreviousVersionsTab)
        await tab.open(version)
        #expect(fixture.dataSource.callLog.contains("openReadOnlyCopy"))
        #expect(fixture.openedURLs == [copy])
        tab.timeMachineButton.performClick(nil)
        #expect(fixture.openedURLs.last == AdvancedAttributesSheet.timeMachineSettingsURL)
    }
}

/// Properties ▸ Customize and the icon sheet (PANE-138, PANE-139, PANE-140, PANE-156).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct CustomizeTabTests {
    @Test func choosingATemplateRecordsTheChangeAndItsColumns() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder("Holiday")
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(controller.tab(.customize) as? CustomizeTab)
        await tab.pendingLoad?.value
        #expect(tab.templatePopUp.itemTitles.count == FolderType.userSelectable.count)
        inLanguageSync("en") { tab.choose(.pictures, subfolders: true) }
        #expect(controller.model.changes.folderTemplate == FolderTemplateChange(folderType: .pictures, appliesToSubfolders: true))
        #expect(tab.columnsNote.stringValue.hasPrefix("Columns: "))
        tab.choose(tab.currentType, subfolders: false)
        #expect(controller.model.changes.folderTemplate == nil)
        #expect(withLanguage("de") { FolderType.userSelectable.map(\.title) } == ["Allgemeine Objekte", "Dokumente", "Bilder", "Musik", "Videos"])
    }

    @Test func folderPicturesAndIconsAreRecordedAndRestored() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder("Holiday")
        let picture = fixture.file("Pictures/beach.png")
        fixture.panels.answers = [picture]
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.customize) as? CustomizeTab)
        tab.chooseFileButton.performClick(nil)
        try await eventuallyOnMain("picture chosen") { controller.model.changes.folderPicture == .set(picture) }
        #expect(fixture.panels.requests == [.image])
        #expect(tab.restorePictureButton.isEnabled)
        tab.restorePictureButton.performClick(nil)
        #expect(controller.model.changes.folderPicture == nil)
        fixture.dataSource.setCustomIcon(true, for: url)
        await controller.model.load()
        tab.restoreIconButton.performClick(nil)
        #expect(controller.model.changes.customIcon == .remove)
        #expect(await controller.apply() == .applied)
        guard case .job(let job)? = fixture.intents.last, let icon = job as? CustomIconJob else {
            Issue.record("a CustomIconJob")
            return
        }
        #expect(icon.image == nil)
        #expect(icon.target.dialogPath == url.dialogPath)
    }

    /// The preview is read off the main thread, from the file the user picked.
    @Test func theChosenPictureIsPreviewed() async throws {
        let fixture = try await PropertiesFixture.make()
        let picture = fixture.file("Pictures/beach.png")
        try FileManager.default.createDirectory(at: picture.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 6, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: picture)
        let controller = try await fixture.open([fixture.folder("Holiday")])
        let tab = try #require(controller.tab(.customize) as? CustomizeTab)
        await tab.pendingLoad?.value
        #expect(tab.pictureView.image == nil)
        controller.model.changes.folderPicture = .set(picture)
        try await eventuallyOnMain("the preview is shown") { tab.pictureView.image != nil }
        controller.model.changes.folderPicture = nil
        #expect(tab.pictureView.image == nil)
    }

    @Test func withoutWriteAccessTheIconButtonIsDisabled() async throws {
        let fixture = try await PropertiesFixture.make()
        fixture.dataSource.setAccess(EffectiveAccess(canRead: true, canWrite: false, canExecute: true, canDelete: false))
        let url = fixture.folder("System")
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.customize) as? CustomizeTab)
        #expect(!tab.changeIconButton.isEnabled)
        #expect(!tab.writeAccessNote.isHidden)
    }

    @Test func theIconSheetCompositesSymbolsAndEmojiAndReturnsPNG() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder("Holiday")
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.customize) as? CustomizeTab)
        let base = NSWorkspace.shared.icon(for: .folder)
        let sheet = IconPickerSheet(context: tab.context, baseIcon: base, isFolder: true)
        #expect(!sheet.okButton.isEnabled)
        sheet.show(.symbols)
        #expect(sheet.image != nil)
        #expect(sheet.okButton.isEnabled)
        sheet.show(.emoji)
        #expect(sheet.image == nil)
        sheet.emojiField.stringValue = "🏖️"
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.emojiField))
        let image = try #require(sheet.image)
        let data = try #require(IconPickerSheet.pngData(of: image))
        #expect(NSImage(data: data) != nil)
        #expect(sheet.sourceControl.segmentCount == 5)
        let run = Task { await sheet.run() }
        try await eventuallyOnMain("sheet shown") { fixture.host.visible.contains { $0.window === sheet.window } }
        sheet.okButton.performClick(nil)
        #expect(await run.value != nil)
    }
}

/// The Alias, Link and Windows Shortcut tab (PANE-154, PANE-156, PANE-158, DEV-177).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct AliasTabTests {
    @Test func aliasesShowTheOriginalAndOfferShowOriginal() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Desktop/Report alias", kind: .alias)
        let original = URL(filePath: "/Users/alex/Documents/Report.pdf")
        fixture.dataSource.setAlias(AliasFacts(original: original, info: LinkResolver.AliasTargetInfo(targetPath: original.path), needsMount: false), for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        #expect(controller.tabIDs == [.general, .alias, .security, .details, .previousVersions])
        let tab = try #require(controller.tab(.alias) as? AliasTab)
        #expect(tab.title == loc("properties.tab.alias"))
        #expect(tab.kindValue.stringValue == "Alias")
        #expect(tab.originalValue.stringValue == original.path)
        #expect(!tab.selectOriginalButton.isHidden)
        #expect(!tab.showOriginalButton.isHidden)
        #expect(tab.showOriginalButton.isEnabled)
        #expect(!tab.form.isShown("arguments"))
    }

    /// CMD-277: Properties… of an alias opens on its Alias tab; asking again brings the window
    /// back on that tab.
    @Test func aRequestForTheAliasTabOpensOnIt() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Desktop/Report alias", kind: .alias)
        let original = URL(filePath: "/Users/alex/Documents/Report.pdf")
        fixture.dataSource.setAlias(AliasFacts(original: original, info: LinkResolver.AliasTargetInfo(targetPath: original.path), needsMount: false), for: url)
        let controller = try await fixture.open([url], tab: .alias)
        #expect(controller.selectedTab == .alias)
        controller.select(PropertiesTabID.general)
        #expect(controller.selectedTab == .general)
        let again = try await fixture.open([url], tab: .alias)
        #expect(again === controller, "one window per item set")
        #expect(again.selectedTab == .alias)
        let plain = try await fixture.open([fixture.file("Desktop/Other alias", kind: .alias)])
        #expect(plain.selectedTab == .general, "without a requested tab the window opens on General")
    }

    @Test func aDriveTabRequestWinsOverItsFallback() async throws {
        let fixture = try await PropertiesFixture.make()
        let volume = VolumePropertiesTests.volume()
        try await fixture.setVolumes([volume])
        fixture.fileSystem.addFolder("/Volumes/Photos")
        var request = PropertiesRequest(items: [volume.mountPoint], tab: .volume)
        request.volumeTab = .tools
        let controller = try #require(await fixture.windows.open(request))
        #expect(controller.selectedTab == .tools)
    }

    @Test func brokenAliasesSayNotFound() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Desktop/Old alias", kind: .alias)
        fixture.dataSource.setAlias(AliasFacts(original: nil, info: LinkResolver.AliasTargetInfo(targetPath: "/Volumes/Gone/a.txt"), needsMount: false), for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(controller.tab(.alias) as? AliasTab)
        #expect(tab.originalValue.stringValue == "Not found (was “/Volumes/Gone/a.txt”)")
        #expect(!tab.showOriginalButton.isEnabled)
    }

    /// DEV-067: an alias file that is only in the cloud was not read, so it is not called broken.
    @Test func cloudOnlyAliasesSayThatTheyAreInTheCloud() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Desktop/Cloud alias", flags: [.dataless], kind: .alias)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(controller.tab(.alias) as? AliasTab)
        #expect(tab.originalValue.stringValue == withLanguage("en") { ExplorerError(.notDownloaded).message })
    }

    /// DEV-067: an original below a folder that is only in the cloud cannot be resolved without
    /// loading the folder; it is not missing.
    @Test func anOriginalBelowACloudOnlyFolderIsNotMissing() async throws {
        let temp = try TemporaryDirectory(prefix: "AliasTabTests")
        let original = try temp.createFile("Cloud/Report.pdf", contents: "pdf")
        let alias = temp.url("Report alias")
        try URL.writeBookmarkData(try original.bookmarkData(options: .suitableForBookmarkFile), to: alias)
        let recorded = try #require(LinkResolver.targetInfo(ofAliasAt: alias).targetPath)
        try FileManager.default.removeItem(at: original)
        let fileSystem = FakeFileSystem()
        let source = LivePropertiesDataSource(fileSystem: fileSystem, computerName: "Test Mac")
        #expect(await source.aliasFacts(of: alias).original == nil, "deleted")
        fileSystem.setItemError(ExplorerError(.notDownloaded), for: recorded)
        #expect(await source.aliasFacts(of: alias).original?.dialogPath == URL(filePath: recorded).dialogPath)
    }

    @Test func symbolicLinksShowTheStoredTarget() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/latest", kind: .symlink)
        fixture.dataSource.setSymbolicLinkDestination("../Archive/2026", for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(controller.tab(.alias) as? AliasTab)
        #expect(tab.kindValue.stringValue == "Symbolic link")
        #expect(tab.targetField.stringValue == "../Archive/2026")
        #expect(tab.targetField.isEditable)
        #expect(tab.changeIconButton.isHidden)
    }

    @Test func internetShortcutsShowTheURLAndOpenIt() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Desktop/Site.webloc")
        let link = try #require(URL(string: "https://example.com/docs"))
        fixture.dataSource.setInternetShortcut(InternetShortcutReader.Shortcut(url: link), for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        let tab = try #require(controller.tab(.alias) as? AliasTab)
        #expect(controller.model.kind == .internetShortcut)
        #expect(tab.urlValue.stringValue == "https://example.com/docs")
        tab.openButton.performClick(nil)
        #expect(fixture.openedURLs == [link])
    }
}

/// Properties ▸ Signature (PANE-132).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SignatureTabTests {
    @Test func signedAppsShowSignerTeamAndValidity() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Applications/Tool.app", kind: .package)
        let details = CodeSignatureDetails(url: url, signature: .signed(signer: "Developer ID Application: Example (ABCDE12345)", teamIdentifier: "ABCDE12345",
                                                                        identifier: "com.example.tool", isApple: false),
                                           validity: .valid, timestamp: Date(timeIntervalSinceReferenceDate: 800_000_000), isTimestampTrusted: true,
                                           isHardenedRuntime: true, certificateSummaries: ["Developer ID Application", "Developer ID CA", "Apple Root CA"],
                                           certificateData: [], isNotarized: true, gatekeeper: .accepted(source: "Notarized Developer ID"))
        fixture.dataSource.setSignature(details, for: url)
        let controller = try await inLanguage("en") { try await fixture.open([url]) }
        #expect(controller.tabIDs.contains(.signature))
        let tab = try #require(controller.tab(.signature) as? SignatureTab)
        await inLanguage("en") { await tab.pendingLoad?.value }
        inLanguageSync("en") { tab.show(details) }
        #expect(tab.signerValue.stringValue == "Developer ID Application: Example (ABCDE12345)")
        #expect(tab.teamValue.stringValue == "ABCDE12345")
        #expect(tab.flagsValue.stringValue == "Hardened Runtime")
        #expect(tab.validityValue.stringValue == withLanguage("en") { details.validityText })
        #expect(tab.notarizationValue.stringValue == "Notarized by Apple")
        #expect(tab.gatekeeperValue.stringValue == "Accepted (Notarized Developer ID)")
        #expect(!tab.certificateButton.isEnabled)
    }

    @Test func plainFilesHaveNoSignatureTab() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await fixture.open([fixture.file("Documents/a.txt")])
        #expect(!controller.tabIDs.contains(.signature))
    }

    /// DEV-067: looking for a signature would download the file.
    @Test func cloudOnlyItemsHaveNoSignatureTab() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Downloads/Setup.pkg", flags: [.dataless])
        fixture.dataSource.setSignature(CodeSignatureDetails(url: url, signature: .adHoc(identifier: "setup"), validity: .valid), for: url)
        let controller = try await fixture.open([url])
        #expect(!controller.tabIDs.contains(.signature))
    }

    @Test func adHocSignaturesShowTheFlag() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Applications/Local.app", kind: .package)
        let details = CodeSignatureDetails(url: url, signature: .adHoc(identifier: "local"), validity: .valid)
        fixture.dataSource.setSignature(details, for: url)
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.signature) as? SignatureTab)
        inLanguageSync("en") { tab.show(details) }
        #expect(tab.flagsValue.stringValue == "Ad hoc")
        #expect(tab.signerValue.stringValue == "Signed locally (ad hoc)")
    }
}

/// Properties of volumes (PANE-144, PANE-146, PANE-152, DEV-018).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct VolumePropertiesTests {
    static func volume() -> VolumeRecord {
        var record = FakeVolumeEvents.volume(name: "Photos", mountPoint: "/Volumes/Photos", uuid: "A1B2", kind: .diskImage)
        record.capacity = VolumeCapacity(total: 500_000_000_000, available: 200_000_000_000, availableForImportantUsage: 250_000_000_000)
        record.bsdName = "disk5s1"
        record.isJournaled = true
        return record
    }

    private func volumeTab(_ fixture: PropertiesFixture) async throws -> (PropertiesWindowController, VolumeGeneralTab) {
        try await fixture.setVolumes([Self.volume()])
        fixture.fileSystem.addFolder("/Volumes/Photos")
        let controller = try await inLanguage("en") { try await fixture.open([Self.volume().mountPoint]) }
        let tab = try #require(controller.tab(.general) as? VolumeGeneralTab)
        return (controller, tab)
    }

    // MARK: DEV-036, DEV-024

    @Test func aDiskImageVolumeShowsItsSourceAndRevealsIt() async throws {
        let fixture = try await PropertiesFixture.make()
        let image = URL(filePath: "/Users/alex/Downloads/Photos.dmg")
        fixture.dataSource.setDiskImageSource(image, for: Self.volume())
        var revealed: [URL] = []
        fixture.windows.revealItem = { revealed.append($0) }
        let (_, tab) = try await volumeTab(fixture)
        await tab.pendingVolumeFactsLoad?.value
        #expect(tab.form.isShown("diskImage"))
        #expect(tab.diskImageValue.stringValue == "Disk image: /Users/alex/Downloads/Photos.dmg")
        #expect(tab.form.isShown("showDiskImage"))
        #expect(tab.showDiskImageButton.title == "Show Disk Image")
        #expect(!tab.form.isShown("fileVault"), "only the startup volume shows FileVault")
        #expect(!tab.form.isShown("fileVaultSettings"))
        tab.showDiskImageButton.performClick(nil)
        #expect(revealed == [image], "Show Disk Image reveals and selects the image file")
        await inLanguage("de") {
            tab.reload()
            #expect(tab.diskImageValue.stringValue == "Festplattenimage: /Users/alex/Downloads/Photos.dmg")
        }
    }

    @Test func otherVolumesHaveNoDiskImageRow() async throws {
        let fixture = try await PropertiesFixture.make()
        var usb = FakeVolumeEvents.volume(name: "USB", mountPoint: "/Volumes/USB", uuid: "U1", kind: .usbDrive)
        usb.capacity = VolumeCapacity(total: 1_000_000, available: 500_000, availableForImportantUsage: 500_000)
        try await fixture.setVolumes([usb])
        fixture.fileSystem.addFolder("/Volumes/USB")
        fixture.dataSource.setDiskImageSource(URL(filePath: "/tmp/never.dmg"), for: usb)
        let controller = try await fixture.open([usb.mountPoint])
        let tab = try #require(controller.tab(.general) as? VolumeGeneralTab)
        await tab.pendingVolumeFactsLoad?.value
        #expect(!tab.form.isShown("diskImage"))
        #expect(!tab.form.isShown("showDiskImage"))
        #expect(!fixture.dataSource.callLog.contains("diskImageSource"), "only disk images are asked")
        #expect(!fixture.dataSource.callLog.contains("fileVaultStatus"))
    }

    @Test func theStartupVolumeShowsFileVaultAndItsSettings() async throws {
        let fixture = try await PropertiesFixture.make()
        var startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup)
        startup.capacity = VolumeCapacity(total: 1_000_000_000, available: 400_000_000, availableForImportantUsage: 400_000_000)
        try await fixture.setVolumes([startup])
        fixture.fileSystem.addFolder("/")
        fixture.dataSource.setFileVaultStatus(.on)
        let controller = try await inLanguage("en") { try await fixture.open([startup.mountPoint]) }
        let tab = try #require(controller.tab(.general) as? VolumeGeneralTab)
        await tab.pendingVolumeFactsLoad?.value
        #expect(tab.form.isShown("fileVault"))
        #expect(tab.fileVaultValue.stringValue == "FileVault: On")
        #expect(tab.form.isShown("fileVaultSettings"))
        #expect(tab.fileVaultButton.title == "FileVault Settings…")
        #expect(tab.fileVaultButton.accessibilityHelp()?.isEmpty == false)
        tab.fileVaultButton.performClick(nil)
        #expect(fixture.openedURLs == [SystemSettingsPane.fileVault.url], "the button opens Privacy & Security ▸ FileVault")
        #expect(!tab.form.isShown("diskImage"))
        await inLanguage("de") {
            tab.reload()
            #expect(tab.fileVaultValue.stringValue == "FileVault: Ein")
            #expect(loc("properties.volume.fileVaultSettings") == "FileVault-Einstellungen\u{00A0}…")
        }
        fixture.dataSource.setFileVaultStatus(.encrypting(percent: 45))
        controller.cancel()
        let again = try await inLanguage("en") { try await fixture.open([startup.mountPoint]) }
        let againTab = try #require(again.tab(.general) as? VolumeGeneralTab)
        await againTab.pendingVolumeFactsLoad?.value
        #expect(againTab.fileVaultValue.stringValue == withLanguage("en") { FileVaultStatus.encrypting(percent: 45).localizedDescription })
    }

    @Test func capacityRowsAddUpAndTheDonutIsDescribed() async throws {
        let fixture = try await PropertiesFixture.make()
        let (_, tab) = try await volumeTab(fixture)
        let sizes = SizeFormatter(units: .binary, locale: Locale(identifier: "en"))
        func bytes(_ count: Int64) -> String { withLanguage("en") { sizes.byteCountString(count) } }
        #expect(tab.usedValue.stringValue == "\(bytes(250_000_000_000))  \(sizes.string(fromByteCount: 250_000_000_000))")
        #expect(tab.usedValue.stringValue == "250,000,000,000 bytes  232 GB")
        #expect(tab.freeValue.stringValue.hasPrefix(bytes(200_000_000_000)))
        #expect(tab.form.isShown("purgeable"))
        #expect(tab.purgeableValue.stringValue.hasPrefix(bytes(50_000_000_000)))
        #expect(tab.capacityValue.stringValue.hasPrefix(bytes(500_000_000_000)))
        let fractions = tab.donut.fractions
        #expect(abs(fractions.used - 0.5) < 0.001)
        #expect(abs(fractions.purgeable - 0.1) < 0.001)
        #expect(abs(fractions.used + fractions.purgeable + fractions.free - 1) < 0.001)
        let label = try #require(tab.donut.accessibilityLabel())
        #expect(label.hasPrefix("Used ") || label.contains("belegt"))
        #expect(label.hasSuffix("60 percent") || label.hasSuffix("60 Prozent"), "the percentage is spoken as a word (A11Y-G015)")
        #expect(label.contains("gigabytes") || label.contains("Gigabyte"), "the unit is spelled out")
        #expect(tab.donut.accessibilityRole() == .image)
    }

    @Test func factsRowsShowTheVolumeDetails() async throws {
        let fixture = try await PropertiesFixture.make()
        let (_, tab) = try await volumeTab(fixture)
        #expect(tab.mountPointValue.stringValue == "/Volumes/Photos")
        #expect(tab.deviceValue.stringValue == "disk5s1")
        #expect(tab.journaledValue.stringValue == "Yes")
        #expect(tab.uuidValue.stringValue == "A1B2")
        #expect(!tab.form.isShown("server"))
        tab.detailsButton.performClick(nil)
        #expect(fixture.base.systemActions.actions == [.storageSettings])
    }

    @Test func editingTheLabelRenamesTheVolume() async throws {
        let fixture = try await PropertiesFixture.make()
        let (controller, tab) = try await volumeTab(fixture)
        #expect(tab.nameField.stringValue == "Photos")
        tab.nameField.stringValue = "Archive"
        tab.commitEditing()
        #expect(controller.model.changes.name == "Archive")
        #expect(await controller.apply() == .applied)
        #expect(fixture.dataSource.volumeRenames.map(\.1) == ["Archive"])
        #expect(fixture.intents.isEmpty)
    }

    @Test func donutTextsAreLocalized() {
        let decimal = { (language: String) in SizeFormatter(units: .decimal, locale: Locale(identifier: language)) }
        #expect(withLanguage("en") { VolumeGeneralTab.spokenUsage(used: 114_000_000_000, total: 494_000_000_000, sizes: decimal("en")) }
            == "Used 114 gigabytes of 494 gigabytes, 23 percent")
        #expect(withLanguage("de") { VolumeGeneralTab.spokenUsage(used: 114_000_000_000, total: 494_000_000_000, sizes: decimal("de")) }
            == "114 Gigabyte von 494 Gigabyte belegt, 23 Prozent")
        #expect(withLanguage("en") { loc("properties.volume.used") } == "Used space:")
    }
}

/// This Mac's Properties (PANE-162).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct AboutThisMacWindowTests {
    @Test func theSerialNumberIsHiddenUntilRevealedAndCopyFollowsIt() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = AboutThisMacWindowController(app: fixture.app, environment: fixture.base.environment, dataSource: fixture.dataSource,
                                                      host: fixture.host, openURL: { fixture.openedURLs.append($0) })
        await inLanguage("en") { await controller.load() }
        #expect(!controller.shownTexts.contains("C02TEST123"))
        #expect(controller.shownTexts.contains("Apple M4"))
        controller.copyPressed(nil)
        let hidden = fixture.base.testPasteboard.pasteboard.string(forType: .string) ?? ""
        #expect(!hidden.contains("C02TEST123"))
        #expect(hidden.contains("Apple M4"))
        controller.serialButton.performClick(nil)
        #expect(controller.revealsSerialNumber)
        #expect(controller.shownTexts.contains("C02TEST123"))
        controller.copyPressed(nil)
        #expect(fixture.base.testPasteboard.pasteboard.string(forType: .string)?.contains("C02TEST123") == true)
        controller.moreInfoButton.performClick(nil)
        #expect(fixture.openedURLs.last == AboutThisMacWindowController.aboutSettingsURL)
    }

    @Test func groupTitlesAreLocalized() {
        withLanguage("en") {
            #expect(loc("aboutMac.deviceHeading") == "Device specifications")
            #expect(loc("aboutMac.systemHeading") == "macOS specifications")
        }
        withLanguage("de") {
            #expect(loc("aboutMac.deviceHeading") == "Gerätespezifikationen")
            #expect(loc("aboutMac.systemHeading") == "macOS-Spezifikationen")
            #expect(loc("aboutMac.title") == "Über diesen Mac")
        }
    }

    @Test func contentFormatsMemoryAndUptime() {
        let facts = MacSystemFacts(computerName: "Mac", modelIdentifier: "Mac16,10", modelName: nil, chip: "Apple M4", memory: 16 << 30, serialNumber: nil,
                                   startupDisk: nil, uptime: 3_700, systemVersion: "26.1", systemBuild: nil)
        let content = withLanguage("en") {
            AboutThisMacContent(facts: facts, startupDisk: "Macintosh HD", formatter: DialogFormatter(settings: AppSettings(), locale: Locale(identifier: "en")))
        }
        #expect(content.device.map(\.id) == ["name", "model", "chip", "memory", "startupDisk", "uptime"])
        #expect(content.device.first { $0.id == "model" }?.value == "Mac16,10")
        #expect(content.system.map(\.value) == ["macOS 26.1"])
        #expect(content.device.first { $0.id == "uptime" }?.value.isEmpty == false)
    }
}
