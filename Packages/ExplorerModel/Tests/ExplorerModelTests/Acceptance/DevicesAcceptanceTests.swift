import ExplorerCore
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerFileSystem
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Acceptance criteria of drives, devices, network and the Trash (CHECK §8) that the model owns.
@MainActor
@Suite("Devices acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct DevicesAcceptanceTests {
    // MARK: DEVICES-G10

    @Test func pastingACutFromADisconnectedVolumeSaysWhereTheItemsAre() async throws {
        let fixture = try await ModelFixture.make()
        let stick = FakeVolumeEvents.volume(name: "KINGSTON", mountPoint: "/Volumes/KINGSTON", uuid: "K-UUID")
        try await fixture.setVolumes([stick])
        let report = fixture.fileSystem.addFile("/Volumes/KINGSTON/Report.pdf")
        let photo = fixture.fileSystem.addFile("/Volumes/KINGSTON/Photo.jpg")
        let window = try await fixture.openWindow(at: "Documents")
        #expect(fixture.app.clipboard.cut([report, photo], windowID: window.id))
        let submitted = fixture.fakes.jobs.intents.count

        // The stick is pulled: the cut stays, Paste says where the items are and does nothing.
        try await fixture.setVolumes([])
        fixture.fileSystem.remove("/Volumes/KINGSTON/Report.pdf")
        fixture.fileSystem.remove("/Volumes/KINGSTON/Photo.jpg")
        let result = await fixture.app.clipboard.paste(into: fixture.url("Documents"), origin: OperationOrigin(windowID: window.id))
        #expect(result == .cancelled)
        #expect(fixture.fakes.jobs.intents.count == submitted, "no job")
        #expect(fixture.app.feedback.message(for: window.id)?.text == FileClipboard.cutItemsNotConnectedText(volumeName: "KINGSTON"))
        #expect(fixture.app.clipboard.canPaste, "the cut stays on the pasteboard")
        LocalizationOverride.withLanguage("en") {
            #expect(FileClipboard.cutItemsNotConnectedText(volumeName: "KINGSTON") == "The items you cut are on “KINGSTON”, which isn’t connected.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FileClipboard.cutItemsNotConnectedText(volumeName: "KINGSTON")
                == "Die ausgeschnittenen Objekte befinden sich auf „KINGSTON“, das nicht verbunden ist.")
        }

        // Plugged in again, Paste moves them.
        try await fixture.setVolumes([stick])
        fixture.fileSystem.addFile("/Volumes/KINGSTON/Report.pdf")
        fixture.fileSystem.addFile("/Volumes/KINGSTON/Photo.jpg")
        let moved = await fixture.app.clipboard.paste(into: fixture.url("Documents"), origin: OperationOrigin(windowID: window.id))
        guard case .submitted(_, let isMove) = moved else {
            Issue.record("the paste runs: \(moved)")
            return
        }
        #expect(isMove)
        guard case .move(let sources, _)? = fixture.fakes.jobs.intents.last else {
            Issue.record("a move")
            return
        }
        #expect(sources.map(\.lastPathComponent) == ["Report.pdf", "Photo.jpg"])
    }

    // MARK: DEV-101

    @Test func aTrashOverItsLimitOffersToDeleteTheOldestItems() async throws {
        let gigabyte: Int64 = 1 << 30
        let root = TrashRoot(url: URL(filePath: "/Volumes/Data/.Trashes/501", directoryHint: .isDirectory), kind: .volume,
                             volumeRoot: URL(filePath: "/Volumes/Data", directoryHint: .isDirectory), volumeName: "Data", volumeUUID: "DATA")
        func trashed(_ name: String, size: Int64, day: Double) -> TrashItem {
            let item = FileItem(url: root.url.appending(component: name), kind: .file, size: size)
            return TrashItem(item: item, root: root, originalName: name, dateDeleted: Date(timeIntervalSinceReferenceDate: 780_000_000 + day * 86_400),
                             originSource: .ledger)
        }
        // 1.5 GB in the Trash: oldest first "Old.mov" (0.4 GB), "Older.zip" is older still (0.3 GB).
        let items = [trashed("New.dmg", size: gigabyte / 2, day: 3), trashed("Old.mov", size: gigabyte * 2 / 5, day: 2),
                     trashed("Older.zip", size: gigabyte * 3 / 10, day: 1), trashed("Mid.iso", size: gigabyte * 3 / 10, day: 2.5)]
        let inventory = StaticTrashInventory(snapshot: TrashSnapshot(items: items, roots: [root]))
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.filesTrashMaxSizeGB.name: .int(1)]) { fakes, _ in fakes.trash = inventory }
        let trash = fixture.app.trash
        await trash.waitForScan()
        #expect(trash.totalSize == items.reduce(0) { $0 + ($1.item.size ?? 0) })

        try await eventuallyOnMain("the notification") { fixture.notifications.posted.count == 1 }
        let notification = try #require(fixture.notifications.posted.first)
        #expect(notification.body == TrashModel.sizeLimitMessage(gigabytes: 1))
        #expect(notification.buttons.map(\.id) == ["deleteOldest", "notNow"])
        LocalizationOverride.withLanguage("en") {
            #expect(TrashModel.sizeLimitMessage(gigabytes: 20) == "The Trash is larger than 20 GB. The oldest items will be deleted.")
            #expect(TrashModel.deleteOldestItemsTitle == "Delete Oldest Items")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(TrashModel.sizeLimitMessage(gigabytes: 20) == "Der Papierkorb ist größer als 20 GB. Die ältesten Objekte werden gelöscht.")
            #expect(TrashModel.notNowTitle == "Nicht jetzt")
        }

        // Delete Oldest Items deletes the oldest items until the total is below 1 GB.
        fixture.app.notificationButtonChosen("deleteOldest", requestID: notification.id)
        try await eventuallyOnMain("the oldest items are deleted") { !fixture.fakes.jobs.deleteRequests.isEmpty }
        let deleted = try #require(fixture.fakes.jobs.deleteRequests.last)
        #expect(deleted.permanently)
        #expect(deleted.items.map(\.lastPathComponent) == ["Older.zip", "Old.mov"], "1.5 GB − 0.7 GB is below 1 GB")

        // Not Now: no new notification until the Trash grows.
        trash.rescan()
        await trash.waitForScan()
        try await eventuallyOnMain { fixture.notifications.posted.count == 2 }
        fixture.app.notificationButtonChosen("notNow", requestID: notification.id)
        trash.rescan()
        await trash.waitForScan()
        await fixture.settle()
        #expect(fixture.notifications.posted.count == 2)
    }

    // MARK: DEV-061

    @Test func aReadOnlyFileProviderRootOffersNoNewOrPaste() async throws {
        let fixture = try await ModelFixture.make()
        // A File Provider domain root is dr-x------: listable, not writable.
        let root = fixture.home + "/Library/CloudStorage/Dropbox"
        fixture.fileSystem.addFolder(root)
        fixture.fileSystem.addFile(root + "/Notes.txt")
        fixture.fileSystem.setAccessClass(.readOnly, for: root)
        let tab = try #require(try await fixture.openWindow(at: "Library/CloudStorage/Dropbox").activeTab)
        try await eventuallyOnMain("the access class arrives") { !tab.capabilities.canCreateItems }
        #expect(!tab.capabilities.canPaste && tab.capabilities.pasteDestination == nil)
        #expect(!tab.capabilities.canRenameItems && !tab.capabilities.canMoveItemsToTrash && !tab.capabilities.canCutItems)
        #expect(tab.capabilities.dropBehavior == .refuse)
        let context = CommandContext(app: fixture.app, tab: tab, surface: .menuBar)
        #expect(context.destinationFolder == nil, "New and Paste have no destination")

        // A writable subfolder offers them again; a write-only drop box accepts pastes.
        fixture.fileSystem.addFolder(root + "/Shared")
        _ = await tab.navigate(to: fixture.location("Library/CloudStorage/Dropbox/Shared"))
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.capabilities.canCreateItems && tab.capabilities.canPaste)
        fixture.fileSystem.addFolder(root + "/Inbox")
        fixture.fileSystem.setAccessClass(.writeOnly, for: root + "/Inbox")
        _ = await tab.navigate(to: fixture.location("Library/CloudStorage/Dropbox/Inbox"))
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.capabilities.canPaste, "drop boxes accept pastes (with the warning)")
        #expect(!tab.capabilities.isSpringTarget)
    }

    // MARK: DEV-030

    @Test func aPhoneInMTPModeIsListedAndExplainsHowToSwitchToPTP() async throws {
        let fixture = try await ModelFixture.make { _, root in
            for name in NavigationTreeModelTests.standardFolders {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + name, withIntermediateDirectories: true)
            }
        }
        let window = try await fixture.openWindow(at: "Documents")
        let tree = window.navigationTree
        tree.activate()
        await tree.waitUntilReady()
        let thisMac = try await fixture.open(.thisMac)
        let pixel = MTPDevice(id: "0x14200000", name: "Pixel 9", vendorID: 0x18D1, productID: 0x4EE1)
        fixture.fakes.deviceBrowser.setMTPDevices([pixel])
        let id = DevicesModel.deviceID(of: pixel)
        try await fixture.advance(until: "the phone is a This Mac tile") { fixture.items(of: thisMac).contains { $0.displayName == "Pixel 9" } }
        try await fixture.advance(until: "the phone is a tree root") { tree.rootNodes.contains { $0.title == "Pixel 9" && $0.kind == .device } }
        let node = try #require(tree.rootNodes.first { $0.title == "Pixel 9" })
        #expect(node.location == .device(id, innerPath: ""))
        #expect(node.symbolName == DevicesModel.phoneSymbol)

        // Its page lists nothing and explains what to do instead.
        let tab = try #require(window.activeTab)
        _ = await tab.navigate(to: .device(id, innerPath: ""))
        try await fixture.waitUntilLoaded(tab)
        #expect(tab.contents.snapshot.count == 0)
        #expect(tab.deviceEmptyStateMessage == MTPDevice.emptyStateText)
        #expect(tab.titleInfo.baseTitle == "Pixel 9")
        LocalizationOverride.withLanguage("en") {
            #expect(MTPDevice.emptyStateText == "Switch your phone to “Transfer photos (PTP)” to see its photos here, or use a file transfer app.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(MTPDevice.emptyStateText
                == "Stelle dein Telefon auf „Fotos übertragen (PTP)“ um, um seine Fotos hier zu sehen, oder verwende eine App zur Dateiübertragung.")
        }

        // Switched to PTP (unplugged as MTP), the page goes to This Mac and the tile leaves.
        fixture.fakes.deviceBrowser.setMTPDevices([])
        try await eventuallyOnMain("the page leaves the phone") { tab.location == .thisMac }
        #expect(tab.deviceEmptyStateMessage == nil)
        try await fixture.advance(until: "the node leaves") { !tree.rootNodes.contains { $0.title == "Pixel 9" } }
    }

    // MARK: DEV-028

    // MARK: DEV-028, DEV-029

    /// Cameras, iPhones and iPads get the device menu (Open, Import Pictures and Videos…,
    /// Properties); iPhones and iPads add Show in Finder for their app documents.
    @Test func devicesGetTheDeviceMenuAndPhonesShowInFinder() async throws {
        let fixture = try await ModelFixture.make()
        let camera = CaptureDevice(id: DeviceID(rawValue: "CAM"), name: "EOS R6", kind: .camera)
        let phone = CaptureDevice(id: DeviceID(rawValue: "PHONE"), name: "Alex’s iPhone", kind: .iPhone)
        fixture.fakes.deviceBrowser.setDevices([camera, phone])
        fixture.app.devices.activate()
        try await eventuallyOnMain("the devices are known") { fixture.app.devices.devices.count == 2 }
        let cameraItem = DevicesModel.item(for: camera), phoneItem = DevicesModel.item(for: phone)
        #expect(MenuTargets.kind(for: [cameraItem], in: .thisMac) == .device)
        #expect(MenuTargets.kind(for: [phoneItem], in: .thisMac) == .device)
        let facts = fixture.app.itemFacts
        #expect(facts.facts(for: [phoneItem]).contains(.mobileDevice))
        #expect(!facts.facts(for: [cameraItem]).contains(.mobileDevice), "a camera has no app documents")
        // A folder or file on the device keeps its own menu.
        let folder = DevicesModel.item(for: CaptureItem(path: "DCIM", name: "DCIM", isFolder: true), on: camera.id)
        #expect(MenuTargets.kind(for: [folder], in: .device(camera.id, innerPath: "")) == .folder)
    }

    @Test func deviceFilesHaveThumbnails() async throws {
        let fixture = try await ModelFixture.make()
        let camera = CaptureDevice(id: DeviceID(rawValue: "CAM"), name: "EOS R6", kind: .camera)
        fixture.fakes.deviceBrowser.setDevices([camera])
        let photo = CaptureItem(path: "DCIM/100CANON/IMG_0001.JPG", name: "IMG_0001.JPG", isFolder: false, size: 4_000_000)
        fixture.fakes.deviceBrowser.setContents([photo], of: camera.id, innerPath: "DCIM/100CANON")
        let thumbnail = Data([0xFF, 0xD8, 0xFF, 0xE0])
        fixture.fakes.deviceBrowser.setThumbnail(thumbnail, of: camera.id, path: photo.path)
        let tab = try await fixture.open(.device(camera.id, innerPath: "DCIM/100CANON"))
        let item = try #require(fixture.items(of: tab).first)
        #expect(await fixture.app.devices.thumbnail(of: item) == thumbnail)
        #expect(await fixture.app.devices.thumbnail(of: FileItem.file(fixture.home + "/Documents/a.jpg")) == nil, "only device files")
        #expect(tab.deviceEmptyStateMessage == nil, "cameras list their files")
    }

    @Test func deviceFilesAreCopiedOutAsTheirOriginals() async throws {
        let fixture = try await ModelFixture.make()
        let camera = CaptureDevice(id: DeviceID(rawValue: "CAM"), name: "EOS R6", kind: .camera)
        fixture.fakes.deviceBrowser.setDevices([camera])
        let photo = CaptureItem(path: "DCIM/100CANON/IMG_0001.JPG", name: "IMG_0001.JPG", isFolder: false, size: 4_000_000)
        fixture.fakes.deviceBrowser.setContents([photo], of: camera.id, innerPath: "DCIM/100CANON")
        let tab = try await fixture.open(.device(camera.id, innerPath: "DCIM/100CANON"))
        let item = try #require(fixture.items(of: tab).first)
        #expect(tab.capabilities.canPaste == false && tab.capabilities.canCreateItems == false && tab.capabilities.canRenameItems == false,
                "New Folder, Rename and Paste are disabled on the device")

        // ⌘C downloads the original file; the pasteboard then carries it like any file.
        #expect(await fixture.app.clipboard.copyDeviceFiles([item]))
        #expect(fixture.fakes.deviceBrowser.requestedDownloads.map(\.path) == [photo.path])
        let copied = fixture.fakes.pasteboard.readFileURLs()
        #expect(copied.map(\.lastPathComponent) == ["IMG_0001.JPG"])
        let result = await fixture.app.clipboard.paste(into: fixture.url("Pictures"), origin: .none)
        guard case .submitted = result, case .copy(let sources, let destination)? = fixture.fakes.jobs.intents.last else {
            Issue.record("a copy of the downloaded original: \(result) \(fixture.fakes.jobs.intents)")
            return
        }
        #expect(sources.map(\.lastPathComponent) == ["IMG_0001.JPG"])
        #expect(destination == fixture.url("Pictures"))

        // Drag-out: a file promise that downloads the original when the receiver asks.
        let provider = try #require(fixture.app.dragPasteboard.promiseProvider(forDeviceFile: item))
        #expect(provider.delegate?.filePromiseProvider(provider, fileNameForType: provider.fileType) == "IMG_0001.JPG")
        #expect(fixture.app.dragPasteboard.promiseProvider(forDeviceFile: FileItem.file(fixture.home + "/Documents/a.jpg")) == nil)

        // A device that went away reports it instead of copying.
        fixture.fakes.deviceBrowser.setDevices([])
        #expect(await fixture.app.clipboard.copyDeviceFiles([item]) == false)
    }

    // MARK: DEV-038

    @Test func aBlankDiscOpensItsBurnFolderWhichCollectsAliases() async throws {
        let blank = OpticalDrive(id: "IODVDServices/2", name: "HL-DT-ST DVDRW", canWriteCD: true, canWriteDVD: true, mediaState: .present,
                                 isBlank: true, isErasable: true)
        var root = URL(filePath: "/")
        let fixture = try await ModelFixture.make { fakes, base in
            fakes.opticalDrives = FixedOpticalDrives(fixed: [blank])
            root = URL(filePath: base + "/Users/alex/Library/Application Support/MacExplorer/Burn Folders", directoryHint: .isDirectory)
            fakes.burnFolderRoot = root
            fakes.fileSystem.addFolder(root.modelPath)
        }
        let burnFolder = BurnFolders.folder(for: blank, in: root)
        #expect(burnFolder.pathExtension == "fpbf")
        // The engine creates the folder when it is first opened.
        let fileSystem = fixture.fileSystem
        fixture.fakes.runner.setAutoOutcome { _ in
            fileSystem.addFolder(burnFolder.modelPath)
            return OperationOutcome(createdItems: [burnFolder])
        }

        // A blank disc is listed even with empty drives hidden.
        let thisMac = try await fixture.open(.thisMac)
        try await fixture.advance(until: "the blank disc is listed") { fixture.items(of: thisMac).contains { $0.displayName == "HL-DT-ST DVDRW" } }
        let drive = try #require(fixture.items(of: thisMac).first { $0.displayName == "HL-DT-ST DVDRW" })
        #expect(drive.typeDescription == loc("location.thisMac.blankOpticalDisc.type"))
        LocalizationOverride.withLanguage("en") { #expect(loc("location.thisMac.blankOpticalDisc.type") == "Blank disc") }
        LocalizationOverride.withLanguage("de") { #expect(loc("location.thisMac.blankOpticalDisc.type") == "Leerer Datenträger") }

        // Opening it shows its burn folder under the Finder name, created on first use.
        await fixture.app.openIntents.open([drive], in: thisMac)
        try await eventuallyOnMain("the burn folder opens") { thisMac.location == .folderLocation(burnFolder) }
        guard case .newFolder(let parent, let name)? = fixture.fakes.jobs.intents.last else {
            Issue.record("the burn folder is created: \(fixture.fakes.jobs.intents)")
            return
        }
        #expect(parent.modelPath == root.modelPath && name == burnFolder.lastPathComponent)
        try await fixture.waitUntilLoaded(thisMac)
        #expect(thisMac.titleInfo.baseTitle == BurnService.stagingFolderName)
        LocalizationOverride.withLanguage("en") { #expect(BurnService.stagingFolderName == "Files Ready to Be Written to the Disc") }

        // Dropped items are collected as aliases, also with ⌥; nothing is copied or moved.
        let source = DropSource(url: fixture.url("Documents/report.pdf"), isFolder: false, volumeID: "/")
        let target = fixture.app.dragPasteboard.dropTarget(forFolder: burnFolder)
        for modifiers: DropModifiers in [[], [.option], [.command]] {
            #expect(DropPolicy.decide(sources: [source], target: target, modifiers: modifiers).operation == .alias, "\(modifiers)")
        }
        // Pasted items too.
        fixture.files(["report.pdf"], in: "Documents")
        _ = fixture.app.clipboard.copy([FileItem.file(fixture.home + "/Documents/report.pdf")])
        _ = await fixture.app.clipboard.paste(into: burnFolder, origin: .none)
        guard case .createAliases(let targets, let folder, _)? = fixture.fakes.jobs.intents.last else {
            Issue.record("aliases: \(fixture.fakes.jobs.intents)")
            return
        }
        #expect(targets.map(\.lastPathComponent) == ["report.pdf"] && folder == burnFolder)

        // A drive without blank media has no burn folder.
        let opened = await fixture.app.burnFolders.open(driveID: "IODVDServices/9", in: nil, window: nil)
        #expect(!opened)
    }

    // MARK: DEV-040

    @Test func emptyOpticalDrivesAppearOnlyWithHideEmptyDrivesOff() async throws {
        let empty = OpticalDrive(id: "IODVDServices/0", name: "HL-DT-ST DVDRW", canWriteCD: true, canWriteDVD: true)
        let loaded = OpticalDrive(id: "IODVDServices/1", name: "SuperDrive", canWriteCD: true, mediaState: .present, mediaBSDName: "disk9")
        let fixture = try await ModelFixture.make { fakes, _ in fakes.opticalDrives = FixedOpticalDrives(fixed: [empty, loaded]) }
        let thisMac = try await fixture.open(.thisMac)
        #expect(!fixture.items(of: thisMac).contains { $0.displayName == "HL-DT-ST DVDRW" }, "hidden by default")

        try await fixture.set(false, for: AppSettings.Keys.viewHideEmptyDrives)
        try await fixture.advance(until: "the empty drive is listed") { fixture.items(of: thisMac).contains { $0.displayName == "HL-DT-ST DVDRW" } }
        let drive = try #require(fixture.items(of: thisMac).first { $0.displayName == "HL-DT-ST DVDRW" })
        #expect(VirtualItems.target(of: drive) == .opticalDrive(id: empty.id))
        #expect(!fixture.items(of: thisMac).contains { $0.displayName == "SuperDrive" }, "a drive with a disc shows its volume instead")
        #expect(drive.extra[.thisMacGroup] == .string("devicesAndDrives"))

        // Opening it says there is no disc; nothing navigates.
        await fixture.app.openIntents.open([drive], in: thisMac)
        #expect(thisMac.location == .thisMac)
        #expect(fixture.app.feedback.message(for: thisMac.window?.id)?.text == OpenIntentResolver.emptyOpticalDriveText(name: "HL-DT-ST DVDRW"))
        LocalizationOverride.withLanguage("en") {
            #expect(OpenIntentResolver.emptyOpticalDriveText(name: "HL-DT-ST DVDRW") == "There’s no disc in “HL-DT-ST DVDRW”.")
        }
    }
}

/// Time budgets of devices and network folders; each test runs alone among the gated tests.
@MainActor
@Suite("Devices time budgets", .timeLimit(.minutes(3)), .exclusive) struct DevicesBudgetTests {
    // MARK: DEV-052

    @Test func aNetworkFolderWhoseListingNeverReturnsSaysTheServerIsNotResponding() async throws {
        let fixture = try await ModelFixture.make()
        let share = FakeVolumeEvents.volume(name: "Projects", mountPoint: "/Volumes/Projects", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/Projects"), volumeClass: .network)
        try await fixture.setVolumes([share])
        fixture.fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: "/Volumes/Projects", directoryHint: .isDirectory), name: "Projects",
                                                fileSystemType: "smbfs", isLocal: false, volumeClass: .network))
        fixture.fileSystem.addFolder("/Volumes/Projects/Plans")
        fixture.fileSystem.holdListing(of: "/Volumes/Projects/Plans")
        defer { fixture.fileSystem.releaseHold(of: "/Volumes/Projects/Plans") }

        // The longest main-actor stall while the tab waits for the listing (§4.9: none over 50 ms).
        let monitor = MainActorStallMonitor()
        monitor.start()
        let window = await fixture.app.openWindow(at: .folderLocation(URL(filePath: "/Volumes/Projects/Plans", directoryHint: .isDirectory)))
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the folder answers its stat") { fixture.fileSystem.callCount("volumeInfo") > 0 }
        await fixture.settle()
        fixture.scheduler.advance(by: LocationLoadConfiguration().networkTimeout + 1)
        await fixture.settle()
        #expect(tab.placeholder == nil, "no timeout before 15 s")
        fixture.scheduler.advance(by: LocationLoadConfiguration().listingTimeout)
        try await eventuallyOnMain("the not-responding state") { tab.placeholder != nil }
        let longest = await monitor.stop()
        guard case .unavailable(let title, _, _)? = tab.placeholder else {
            Issue.record("the unavailable placeholder: \(String(describing: tab.placeholder))")
            return
        }
        #expect(title == ServerResponsiveness.message(host: "nas.local"))
        LocalizationOverride.withLanguage("en") { #expect(ServerResponsiveness.message(host: "nas.local") == "The server “nas.local” isn’t responding.") }
        LocalizationOverride.withLanguage("de") { #expect(ServerResponsiveness.message(host: "nas.local") == "Der Server „nas.local“ antwortet nicht.") }
        #expect(tab.unresponsiveServerVolume?.mountPoint.modelPath == "/Volumes/Projects", "[Disconnect] ejects the share")
        #expect(tab.location == .folderLocation(URL(filePath: "/Volumes/Projects/Plans", directoryHint: .isDirectory)), "the tab stays")
        #expect(longest < TestBudget.scaled(.milliseconds(50)), "the main thread was blocked for \(longest)")
    }
}

/// A Trash with a fixed snapshot.
private nonisolated final class StaticTrashInventory: TrashInventoryReading, @unchecked Sendable {
    // @unchecked: immutable after init.
    let snapshot: TrashSnapshot

    init(snapshot: TrashSnapshot) {
        self.snapshot = snapshot
    }

    func scan(includesOtherComputers: Bool) async -> TrashSnapshot { snapshot }

    func changes() async -> AsyncStream<Void> { AsyncStream { _ in } }
}

/// Optical drives with fixed states ("fake DRDevice").
private nonisolated struct FixedOpticalDrives: OpticalDriveProviding {
    let fixed: [OpticalDrive]

    func drives() -> [OpticalDrive] { fixed }
}
