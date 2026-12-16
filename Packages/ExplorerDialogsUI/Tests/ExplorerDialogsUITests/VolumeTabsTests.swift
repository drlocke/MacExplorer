import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The Tools and Hardware tabs of volumes and the volume extras of General and Security
/// (PANE-145, PANE-146, PANE-147, PANE-148, PANE-149, PANE-152, PANE-153, DEV-019, DEV-022,
/// DEV-023, DEV-171).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct VolumeTabsTests {
    static func imageVolume() -> VolumeRecord {
        var record = FakeVolumeEvents.volume(name: "Photos", mountPoint: "/Volumes/Photos", uuid: "IMG-1", kind: .diskImage)
        record.bsdName = "disk5s1"
        record.capacity = VolumeCapacity(total: 1_000_000_000, available: 400_000_000, availableForImportantUsage: 400_000_000)
        return record
    }

    static let imageDisk = VolumeDiskFacts(bsdName: "disk5", mediaType: .diskImage, vendor: "Apple", model: "Disk Image", connection: "Disk Image",
                                           mediaName: "Apple Disk Image", mediaSize: 1_073_741_824, isRemovable: true, isInternal: false,
                                           smartStatus: .notSupported, partitionScheme: "GUID_partition_scheme")

    static let ssd = VolumeDiskFacts(bsdName: "disk0", mediaType: .solidState, model: "APPLE SSD AP2048Z", connection: "Apple Fabric",
                                     bus: "AppleANS3CGv2Controller", mediaName: "APPLE SSD AP2048Z", mediaSize: 2_001_111_162_880, isInternal: true,
                                     smartStatus: .verified, partitionScheme: "GUID_partition_scheme", supportsTRIM: true)

    private func open(_ fixture: PropertiesFixture, _ volume: VolumeRecord, disks: [VolumeDiskFacts], language: String = "en") async throws
        -> PropertiesWindowController {
        fixture.dataSource.setDisks(disks, for: volume)
        try await fixture.setVolumes([volume])
        fixture.fileSystem.addFolder(volume.mountPoint.path(percentEncoded: false))
        return try await inLanguage(language) { try await fixture.open([volume.mountPoint]) }
    }

    /// Registers a handler that enables `commands` and records the item each one ran for.
    private func registerHandler(_ fixture: PropertiesFixture, for commands: [CommandID]) -> CommandLog {
        let log = CommandLog()
        fixture.app.commands.register(BlockCommandHandler(commands) { command, context in
            log.entries.append((command, context.clickedItem?.url, context.targetKind))
            return .performed
        })
        return log
    }

    // MARK: Tools

    @Test func toolsShowTheMediaTypeAndTRIM() async throws {
        let fixture = try await PropertiesFixture.make()
        var volume = Self.imageVolume()
        volume.kind = .internalDisk
        let controller = try await open(fixture, volume, disks: [Self.ssd])
        let tab = try #require(controller.tab(.tools) as? VolumeToolsTab)
        await inLanguage("en") { await tab.pendingLoad?.value }
        inLanguageSync("en") { tab.refresh() }
        #expect(tab.mediaTypeValue.stringValue == "Solid-state drive (SSD)")
        #expect(tab.form.isShown("trim"))
        #expect(tab.trimValue.stringValue == "Yes")
        #expect(tab.startupNote.isHidden)
        withLanguage("en") { #expect(loc("properties.tools.optimizeText") == "macOS optimizes drives automatically.") }
        withLanguage("de") { #expect(loc("properties.tools.optimizeText") == "macOS optimiert Laufwerke automatisch.") }
    }

    @Test func diskImagesHaveNoTRIMRow() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await open(fixture, Self.imageVolume(), disks: [Self.imageDisk])
        let tab = try #require(controller.tab(.tools) as? VolumeToolsTab)
        await tab.pendingLoad?.value
        inLanguageSync("de") { tab.refresh() }
        #expect(tab.mediaTypeValue.stringValue == "Festplattenimage")
        #expect(!tab.form.isShown("trim"))
    }

    @Test func checkRunsFirstAidOnlyWithAHandler() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await open(fixture, Self.imageVolume(), disks: [Self.imageDisk])
        let tab = try #require(controller.tab(.tools) as? VolumeToolsTab)
        #expect(!tab.checkButton.isEnabled)
        let log = registerHandler(fixture, for: [.driveFirstAid])
        tab.refresh()
        #expect(tab.checkButton.isEnabled)
        tab.checkPressed(nil)
        try await eventuallyOnMain("First Aid ran") { !log.entries.isEmpty }
        #expect(log.entries.first?.0 == .driveFirstAid)
        #expect(log.entries.first?.1?.dialogPath == "/Volumes/Photos")
        #expect(log.entries.first?.2 == .diskImage)
        tab.diskUtilityButton.performClick(nil)
        #expect(fixture.base.systemActions.actions == [.diskUtility])
    }

    @Test func theStartupVolumeExplainsRepair() async throws {
        let fixture = try await PropertiesFixture.make()
        var volume = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/Volumes/StartupTest", uuid: "BOOT", kind: .startup)
        volume.bsdName = "disk3s1"
        let controller = try await open(fixture, volume, disks: [Self.ssd])
        let tab = try #require(controller.tab(.tools) as? VolumeToolsTab)
        #expect(!tab.startupNote.isHidden)
        #expect(withLanguage("de") { loc("properties.tools.startupNote") }.contains("macOS-Wiederherstellung"))
    }

    // MARK: Hardware

    @Test func hardwareListsTheDiskImage() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await open(fixture, Self.imageVolume(), disks: [Self.imageDisk])
        let tab = try #require(controller.tab(.hardware) as? VolumeHardwareTab)
        await tab.pendingLoad?.value
        inLanguageSync("en") { tab.refresh() }
        #expect(tab.tableView.numberOfRows == 1)
        #expect(tab.vendorValue.stringValue == "Apple")
        #expect(tab.modelValue.stringValue == "Disk Image")
        #expect(tab.connectionValue.stringValue == "Disk Image")
        #expect(tab.mediaSizeValue.stringValue.contains("1,073,741,824"))
        #expect(tab.smartValue.stringValue == "Not supported")
        #expect(tab.schemeValue.stringValue == "GUID Partition Map")
        #expect(!tab.form.isShown("bus"))
        #expect(!tab.form.isShown("solidState"))
        #expect(tab.emptyNote.isHidden)
        tab.systemInformationButton.performClick(nil)
        #expect(fixture.openedURLs.last == AboutThisMacWindowController.systemInformationURL)
    }

    @Test func hardwareShowsTheInternalSSD() async throws {
        let fixture = try await PropertiesFixture.make()
        var volume = Self.imageVolume()
        volume.kind = .internalDisk
        let controller = try await open(fixture, volume, disks: [Self.ssd])
        let tab = try #require(controller.tab(.hardware) as? VolumeHardwareTab)
        await tab.pendingLoad?.value
        inLanguageSync("de") { tab.refresh() }
        #expect(tab.busValue.stringValue == "AppleANS3CGv2Controller")
        #expect(tab.solidStateValue.stringValue == "Ja")
        #expect(tab.internalValue.stringValue == "Ja")
        #expect(tab.smartValue.stringValue == "Überprüft")
        #expect(tab.schemeValue.stringValue == "GUID-Partitionstabelle")
        #expect(tab.vendorValue.accessibilityTitleUIElement() != nil)
        #expect(tab.tableView.accessibilityIdentifier() == "properties.hardware.disks")
    }

    @Test func hardwareWithoutDisksExplainsIt() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await open(fixture, Self.imageVolume(), disks: [])
        let tab = try #require(controller.tab(.hardware) as? VolumeHardwareTab)
        await tab.pendingLoad?.value
        #expect(!tab.emptyNote.isHidden)
        #expect(tab.form.isHidden)
    }

    @Test func toolsAndHardwareShareOneDiskRead() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await open(fixture, Self.imageVolume(), disks: [Self.imageDisk])
        let first = await controller.context.volumeDisks()
        let second = await controller.context.volumeDisks()
        #expect(first == second)
        #expect(first == [Self.imageDisk])
    }

    // MARK: Text size (A11Y-G083)

    /// The width `text` needs at the system font scaled to `factor` (a label cell's padding included).
    private func neededWidth(_ text: String, factor: Double) -> CGFloat {
        let font = NSFont.systemFont(ofSize: DialogTextScaling.scaledSize(NSFont.systemFontSize, factor: factor))
        return ceil((text as NSString).size(withAttributes: [.font: font]).width) + 4
    }

    /// The disk list of the startup disk grows with the app text size and nothing in the tab is
    /// cut off: the Type column holds "Solid-State-Laufwerk (SSD)" at 100 % and at 225 % in
    /// German, the names keep their minimum width, the rows and the list grow; back at 100 % the
    /// list has its design size again. The scale is set on this task, so the column widths are
    /// measured in German whatever the test machine's language is.
    @Test func theHardwareListGrowsWithTheTextSizeAndComesBack() async throws {
        let fixture = try await PropertiesFixture.make()
        let startup = DialogAccessibilityAuditTests.startupVolume()
        try await inLanguage("de") {
            let controller = try await open(fixture, startup, disks: [Self.ssd, DialogAccessibilityAuditTests.externalDisk], language: "de")
            let window = try #require(controller.window)
            let tab = try #require(controller.tab(.hardware) as? VolumeHardwareTab)
            _ = controller.select(PropertiesTabID.hardware)
            await tab.pendingLoad?.value
            await fixture.base.settle()
            let ssdType = loc("properties.disk.type.solidState")
            #expect(ssdType == "Solid-State-Laufwerk (SSD)")
            #expect(tab.tableView.numberOfRows == 2)
            #expect(tab.typeColumn.width >= neededWidth(ssdType, factor: 1), "the Type column holds the longest type at 100 %")
            DialogAccessibilityAudit.prepare(window)
            #expect(DialogAccessibilityAudit.clippedTexts(in: window).isEmpty, "\(DialogAccessibilityAudit.clippedTexts(in: window))")
            let design = (type: tab.typeColumn.width, list: tab.scroll.frame.size, row: tab.tableView.rowHeight)

            let scaler = fixture.base.environment.textScaling
            scaler.setFactor(2.25)
            try await eventuallyOnMain("the list grows") {
                window.contentView?.layoutSubtreeIfNeeded()
                return tab.scroll.frame.height >= (VolumeHardwareTab.listHeight * 2.25).rounded(.down)
            }
            await fixture.base.settle()
            #expect(tab.typeColumn.width >= neededWidth(ssdType, factor: 2.25), "the Type column holds the longest type at 225 %")
            #expect(tab.nameColumn.width >= VolumeHardwareTab.minimumNameWidth * 2.25, "the names keep room")
            #expect(tab.tableView.rowHeight >= (design.row * 2.25).rounded(.down), "the rows grow with their text")
            #expect(tab.scroll.frame.width > design.list.width)
            DialogAccessibilityAudit.prepare(window)
            let clipped = DialogAccessibilityAudit.clippedTexts(in: window)
            let overlaps = DialogAccessibilityAudit.overlaps(in: window)
            #expect(clipped.isEmpty && overlaps.isEmpty, "\(clipped + overlaps)")
            let cell = try #require(tab.tableView.view(atColumn: 1, row: 0, makeIfNecessary: true) as? NSTextField)
            #expect(cell.toolTip == cell.stringValue)
            #expect((cell.font?.pointSize ?? 0) >= NSFont.systemFontSize * 2.25 - 0.5, "the cells take the app text size")

            scaler.setFactor(1)
            try await eventuallyOnMain("the list is back at its design size") {
                window.contentView?.layoutSubtreeIfNeeded()
                return abs(tab.scroll.frame.height - design.list.height) < 1
            }
            #expect(tab.typeColumn.width == design.type)
            #expect(abs(tab.scroll.frame.width - design.list.width) < 1)
            #expect(tab.tableView.rowHeight == design.row)
            controller.cancel()
        }
    }

    /// With "Show scroll bars: Always" the legacy scroller takes its width from the rows: the
    /// list widens for it so the Name column keeps its scaled minimum, and a live switch of the
    /// scroller style fits the columns again. The style is set on the scroll view, so the test
    /// does not depend on the Mac's setting or on an attached mouse.
    @Test func theNamesKeepTheirMinimumBesideEitherScrollerStyle() async throws {
        let fixture = try await PropertiesFixture.make()
        let startup = DialogAccessibilityAuditTests.startupVolume()
        try await inLanguage("de") {
            let controller = try await open(fixture, startup, disks: [Self.ssd, DialogAccessibilityAuditTests.externalDisk], language: "de")
            let window = try #require(controller.window)
            let tab = try #require(controller.tab(.hardware) as? VolumeHardwareTab)
            _ = controller.select(PropertiesTabID.hardware)
            await tab.pendingLoad?.value
            fixture.base.environment.textScaling.setFactor(2.25)
            try await eventuallyOnMain("the list grows") {
                window.contentView?.layoutSubtreeIfNeeded()
                return tab.scroll.frame.height >= (VolumeHardwareTab.listHeight * 2.25).rounded(.down)
            }
            var listWidths: [NSScroller.Style: CGFloat] = [:]
            for style in [NSScroller.Style.legacy, .overlay, .legacy] {
                tab.scroll.scrollerStyle = style
                await fixture.base.settle()
                window.contentView?.layoutSubtreeIfNeeded()
                #expect(tab.nameColumn.width >= VolumeHardwareTab.minimumNameWidth * 2.25,
                        "style \(style.rawValue): name \(tab.nameColumn.width), rows \(tab.scroll.contentView.frame.width)")
                listWidths[style] = tab.scroll.frame.width
            }
            #expect((listWidths[.legacy] ?? 0) > (listWidths[.overlay] ?? 0), "the list widens for the legacy scroller")
            controller.cancel()
        }
    }

    /// A disk name or type that does not fit truncates with an ellipsis and shows itself whole
    /// as tooltip.
    @Test func longDiskNamesAndTypesTruncateWithTheirTextAsTooltip() async throws {
        let fixture = try await PropertiesFixture.make()
        var disk = DialogAccessibilityAuditTests.externalDisk
        disk.mediaName = "Western Digital Elements Portable 25A3 USB 3.0 Media with a very long name"
        let controller = try await open(fixture, DialogAccessibilityAuditTests.startupVolume(), disks: [disk], language: "de")
        let tab = try #require(controller.tab(.hardware) as? VolumeHardwareTab)
        _ = controller.select(PropertiesTabID.hardware)
        await tab.pendingLoad?.value
        await fixture.base.settle()
        let nameCell = try #require(tab.tableView.view(atColumn: 0, row: 0, makeIfNecessary: true))
        let name = try #require(nameCell.subviews.compactMap { $0 as? NSTextField }.first)
        #expect(name.stringValue == disk.mediaName)
        #expect(name.lineBreakMode == .byTruncatingTail)
        #expect(name.toolTip == disk.mediaName)
        #expect(name.frame.width < name.intrinsicContentSize.width, "the name is longer than its column")
        let type = try #require(tab.tableView.view(atColumn: 1, row: 0, makeIfNecessary: true) as? NSTextField)
        #expect(type.lineBreakMode == .byTruncatingTail)
        #expect(type.toolTip == type.stringValue)
        controller.cancel()
    }

    /// Rows that arrive after the window sized itself (the FileVault state of the startup disk,
    /// its disks) get their room: the window grows instead of squeezing the tab (A11Y-G083).
    @Test func rowsThatArriveAfterTheWindowSizedItselfGetTheirRoom() async throws {
        let fixture = try await PropertiesFixture.make()
        fixture.dataSource.holdVolumeReads()
        defer { fixture.dataSource.releaseVolumeReads() }
        fixture.dataSource.setFileVaultStatus(.on)
        let startup = DialogAccessibilityAuditTests.startupVolume()
        try await inLanguage("de") {
            let controller = try await open(fixture, startup, disks: [Self.ssd], language: "de")
            let window = try #require(controller.window)
            let general = try #require(controller.tab(.general) as? VolumeGeneralTab)
            await fixture.base.settle()
            #expect(general.fileVaultStatus == nil, "the FileVault state is still being read")
            #expect(!general.form.isShown("fileVault"))
            let before = window.frame.height
            fixture.dataSource.releaseVolumeReads()
            await general.pendingVolumeFactsLoad?.value
            #expect(general.form.isShown("fileVault"))
            try await eventuallyOnMain("the window takes the FileVault row") { window.frame.height > before }
            DialogAccessibilityAudit.prepare(window)
            #expect(DialogAccessibilityAudit.clippedTexts(in: window).isEmpty, "\(DialogAccessibilityAudit.clippedTexts(in: window))")
            let content = general.contentView
            #expect(content.frame.height >= content.fittingSize.height - 0.5, "the tab has the height it needs")
            controller.cancel()
        }
    }

    // MARK: The hardware reader

    @Test func diskutilOutputIsParsed() throws {
        let plist: [String: Any] = ["SMARTStatus": "Verified", "SolidState": true, "BusProtocol": "Apple Fabric", "Content": "GUID_partition_scheme",
                                    "MediaName": "APPLE SSD"]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let info = try #require(VolumeHardwareReader.diskutilInfo(from: data))
        #expect(info == DiskutilInfo(smartStatus: "Verified", isSolidState: true, busProtocol: "Apple Fabric", content: "GUID_partition_scheme",
                                     mediaName: "APPLE SSD"))
        #expect(VolumeHardwareReader.diskutilInfo(from: Data("not a plist".utf8)) == nil)
    }

    @Test func systemProfilerTRIMIsParsed() {
        let json = """
        {"SPNVMeDataType":[{"_items":[{"_name":"APPLE SSD","bsd_name":"disk0","spnvme_trim_support":"Yes"}],"_name":"Apple SSD Controller"}],
         "SPSerialATADataType":[{"_items":[{"bsd_name":"disk2","spsata_trim_support":"No"}]}]}
        """
        let trim = VolumeHardwareReader.trimSupport(fromSystemProfilerJSON: Data(json.utf8))
        #expect(trim == ["disk0": true, "disk2": false])
        #expect(VolumeHardwareReader.trimSupport(fromSystemProfilerJSON: Data("[]".utf8)).isEmpty)
    }

    @Test func factsCombineTheSources() {
        let image = DiskDescription(bsdName: "disk7", isWholeDisk: true, deviceProtocol: "Virtual Interface", deviceModel: "Disk Image",
                                    mediaName: "Apple UDIF read-write Media", mediaContent: "GUID_partition_scheme", mediaSize: 104_857_600)
        let facts = VolumeHardwareReader.facts(bsdName: "disk7", description: image, info: DiskutilInfo(smartStatus: "Not Supported", busProtocol: "Disk Image"),
                                               mediumType: .unknown, trim: true)
        #expect(facts.mediaType == .diskImage)
        #expect(facts.vendor == "Apple")
        #expect(facts.connection == "Disk Image")
        #expect(facts.smartStatus == .notSupported)
        #expect(facts.supportsTRIM == nil)
        #expect(facts.partitionScheme == "GUID_partition_scheme")
        let usb = DiskDescription(bsdName: "disk8", isWholeDisk: true, deviceProtocol: "USB", deviceModel: "Cruzer Blade", deviceVendor: "SanDisk",
                                  mediaContent: "FDisk_partition_scheme", isRemovable: true)
        let stick = VolumeHardwareReader.facts(bsdName: "disk8", description: usb, info: DiskutilInfo(isSolidState: false), mediumType: .unknown, trim: nil)
        #expect(stick.mediaType == .hardDisk)
        #expect(stick.connection == "USB")
        #expect(stick.isRemovable)
        #expect(stick.displayName == "Cruzer Blade")
        let ssd = VolumeHardwareReader.facts(bsdName: "disk0", description: nil, info: nil, mediumType: .solidState, trim: true)
        #expect(ssd.mediaType == .solidState)
        #expect(ssd.supportsTRIM == true)
        #expect(ssd.displayName == "disk0")
        #expect(VolumeHardwareReader.wholeDiskName(of: "disk12s3") == "disk12")
        #expect(VolumeHardwareReader.wholeDiskName(of: "Macintosh") == nil)
        #expect(VolumeDiskFacts.SMARTStatus(diskutilValue: "Failing") == .failing)
        #expect(VolumeDiskFacts.SMARTStatus(diskutilValue: "Odd") == .other("Odd"))
    }

    // MARK: General extras

    @Test func indexingCanBeTurnedOffAndShowsTheNextMountNote() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await open(fixture, Self.imageVolume(), disks: [Self.imageDisk])
        let tab = try #require(controller.tab(.general) as? VolumeGeneralTab)
        await inLanguage("en") { await tab.pendingIndexingLoad?.value }
        inLanguageSync("en") { tab.reload() }
        #expect(tab.indexingValue.stringValue == "Indexing enabled")
        #expect(tab.form.isShown("indexingBox"))
        #expect(tab.indexingBox.state == .on)
        #expect(!tab.form.isShown("indexingNote"))
        tab.indexingBox.performClick(nil)
        #expect(controller.model.changes.spotlightIndexing == false)
        #expect(tab.form.isShown("indexingNote"))
        #expect(await controller.apply() == .applied)
        #expect(fixture.intents.map(\.summary) == ["write attributes.spotlightIndexing"])
        #expect(!tab.contentView.descendants.contains { ($0 as? NSButton)?.title.localizedCaseInsensitiveContains("compress") == true })
    }

    @Test func theStartupVolumeOnlyShowsTheIndexingState() async throws {
        let fixture = try await PropertiesFixture.make()
        var volume = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/Volumes/StartupIndex", uuid: "BOOT-2", kind: .startup)
        volume.bsdName = "disk3s1"
        fixture.dataSource.setIndexingStatus(.enabled)
        let controller = try await open(fixture, volume, disks: [])
        let tab = try #require(controller.tab(.general) as? VolumeGeneralTab)
        await tab.pendingIndexingLoad?.value
        #expect(tab.form.isShown("indexing"))
        #expect(!tab.form.isShown("indexingBox"))
    }

    @Test func cleanUpAndDisconnectUseTheCommands() async throws {
        let fixture = try await PropertiesFixture.make()
        var server = FakeVolumeEvents.volume(name: "Team", mountPoint: "/Volumes/TeamShare", uuid: "SMB-3", kind: .network, fileSystemType: "smbfs",
                                             remountURL: URL(string: "smb://nas.local/Team"), volumeClass: .network)
        server.isLocal = false
        let log = registerHandler(fixture, for: [.networkDisconnect, .driveCleanUp])
        let controller = try await open(fixture, server, disks: [])
        let tab = try #require(controller.tab(.general) as? VolumeGeneralTab)
        #expect(tab.form.isShown("disconnect"))
        #expect(tab.cleanUpButton.isHidden)
        #expect(tab.disconnectButton.isEnabled)
        #expect(!tab.form.isShown("indexing"))
        tab.disconnectButton.performClick(nil)
        try await eventuallyOnMain("disconnected and closed") { controller.isClosed }
        #expect(log.entries.map(\.0) == [.networkDisconnect])
        #expect(log.entries.first?.2 == .networkVolume)
        let local = try await open(fixture, Self.imageVolume(), disks: [])
        let general = try #require(local.tab(.general) as? VolumeGeneralTab)
        #expect(!general.cleanUpButton.isHidden)
        #expect(general.cleanUpButton.isEnabled)
        #expect(!general.form.isShown("disconnect"))
        general.cleanUpButton.performClick(nil)
        try await eventuallyOnMain("clean up ran") { log.entries.count == 2 }
        #expect(log.entries.last?.0 == .driveCleanUp)
    }

    // MARK: Security extras

    @Test func externalVolumesOfferIgnoreOwnership() async throws {
        let fixture = try await PropertiesFixture.make()
        var volume = FakeVolumeEvents.volume(name: "Backup", mountPoint: "/Volumes/OwnershipTest", uuid: "EXT-1", kind: .externalDisk, fileSystemType: "hfs")
        volume.bsdName = "disk9s2"
        let controller = try await open(fixture, volume, disks: [])
        let tab = try #require(controller.tab(.security) as? SecurityTab)
        await tab.pendingLoad?.value
        #expect(!tab.ignoreOwnershipBox.isHidden)
        #expect(tab.ignoreOwnershipBox.state == .off)
        tab.ignoreOwnershipBox.performClick(nil)
        #expect(controller.model.changes.ignoresOwnership == true)
        #expect(await controller.apply() == .applied)
        #expect(fixture.dataSource.ownershipRequests.map(\.1) == [true])
        #expect(withLanguage("de") { loc("properties.security.ignoreOwnership") } == "Eigentümer auf diesem Volume ignorieren")
    }

    @Test func foldersAndInternalVolumesHaveNoOwnershipBox() async throws {
        let fixture = try await PropertiesFixture.make()
        let controller = try await fixture.open([fixture.folder("Projects")])
        let tab = try #require(controller.tab(.security) as? SecurityTab)
        await tab.pendingLoad?.value
        #expect(tab.ignoreOwnershipBox.isHidden)
    }

    @Test func exFATVolumesKeepTheirOtherTabs() async throws {
        let fixture = try await PropertiesFixture.make()
        var volume = FakeVolumeEvents.volume(name: "Stick", mountPoint: "/Volumes/StickTabs", uuid: "FAT-1", fileSystemType: "exfat")
        volume.bsdName = "disk4s1"
        let controller = try await open(fixture, volume, disks: [])
        #expect(controller.tabIDs == [.general, .tools, .hardware, .sharing, .previousVersions, .customize])
    }
}

/// The commands a test handler ran.
@MainActor
final class CommandLog {
    var entries: [(CommandID, URL?, ContextMenuLayout.TargetKind?)] = []
}
