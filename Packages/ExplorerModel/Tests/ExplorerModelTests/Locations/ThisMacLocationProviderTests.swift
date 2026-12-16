import ExplorerCore
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// DEV-001, DEV-005, DEV-052: This Mac.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct ThisMacLocationProviderTests {
    private func volumes() -> [VolumeRecord] {
        [
            FakeVolumeEvents.volume(name: "Zeta", mountPoint: "/Volumes/Zeta", uuid: "Z", kind: .externalDisk),
            FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup),
            FakeVolumeEvents.volume(name: "Alpha", mountPoint: "/Volumes/Alpha", uuid: "A", kind: .usbDrive),
            FakeVolumeEvents.volume(name: "Share", mountPoint: "/Volumes/Share", uuid: nil, kind: .network, remountURL: URL(string: "smb://nas.local/Share")),
        ]
    }

    @Test func thisMacShowsItsThreeGroupsInOrder() async throws {
        let fixture = try await ModelFixture.make()
        try await fixture.setVolumes(volumes())
        let tab = try await fixture.open(.thisMac)
        let sections = try #require(tab.directory?.sections)
        #expect(sections.map(\.id) == ["folders", "devicesAndDrives", "networkLocations"])
        #expect(LocalizationOverride.withLanguage("en") { ThisMacContents.Group.allCases.map(\.title) } == ["Folders", "Devices and drives", "Network locations"])
        #expect(LocalizationOverride.withLanguage("de") { ThisMacContents.Group.allCases.map(\.title) } == ["Ordner", "Geräte und Laufwerke", "Netzwerkadressen"])
        let byID = Dictionary(uniqueKeysWithValues: fixture.items(of: tab).map { ($0.id, $0) })
        let folders = sections[0].itemIDs.compactMap { byID[$0]?.name }
        #expect(folders == ["Desktop", "Documents", "Downloads", "Music", "Pictures", "Movies"])
        let drives = sections[1].itemIDs.compactMap { byID[$0]?.displayName }
        #expect(drives == ["Macintosh HD", "Alpha", "Zeta"], "the startup volume first, then by name")
        let startup = try #require(fixture.items(of: tab).first { $0.displayName == "Macintosh HD" })
        #expect(startup.kind == .volume && startup.url.modelPath == "/")
        #expect(startup.extra[.thisMacGroup] == .string("devicesAndDrives"))
        let network = sections[2].itemIDs.compactMap { byID[$0] }
        #expect(network.count == 1 && network[0].kind == .volume)
        #expect(tab.capabilities.viewTemplate == .thisMac && tab.capabilities.hasSections && tab.capabilities.canRenameItems)
        #expect(!tab.capabilities.canPaste && !tab.capabilities.canMoveItemsToTrash && tab.capabilities.dropBehavior == .refuse)
    }

    /// DEV-016: F2 on a volume tile edits its label inline; the label follows the format's rules
    /// and is written by `file.rename` with the name as `.string` payload, never by renaming the
    /// mount point.
    @Test func aVolumeTileIsRenamedInlineThroughTheRenameCommand() async throws {
        let fixture = try await ModelFixture.make()
        let stick = FakeVolumeEvents.volume(name: "STICK", mountPoint: "/Volumes/STICK", uuid: "S", kind: .usbDrive, fileSystemType: "msdos")
        try await fixture.setVolumes(volumes() + [stick])
        let tab = try await fixture.open(.thisMac)
        var performed: [CommandPayload?] = []
        fixture.app.commands.register(BlockCommandHandler([.fileRename]) { _, context in
            performed.append(context.payload)
            return .performed
        })
        let tile = try #require(fixture.items(of: tab).first { $0.displayName == "STICK" })
        #expect(tab.rename.begin(item: tile.id))
        let session = try #require(tab.rename.session)
        #expect(session.isVolume && session.initialText == "STICK")
        #expect(session.selectedRange == NSRange(location: 0, length: 5), "the whole label is selected")

        // FAT labels have at most 11 characters: the editor stays with the balloon's message.
        guard case .invalid(let message) = await tab.rename.commit("Holiday Photos 2026") else {
            Issue.record("a too long FAT label is refused")
            return
        }
        #expect(!message.isEmpty)
        #expect(performed.isEmpty)
        #expect(await tab.rename.commit("Backup") == .done)
        #expect(performed == [.string("BACKUP")], "FAT labels are written in upper case through file.rename")
        #expect(fixture.fakes.jobs.intents.isEmpty, "no rename job on the mount point")
        #expect(tab.rename.session == nil)

        // Network shares and other volumes whose label cannot be written get no editor.
        let share = try #require(fixture.items(of: tab).first { $0.kind == .volume && $0.url.modelPath == "/Volumes/Share" })
        #expect(!tab.rename.begin(item: share.id))
    }

    @Test func theSnapshotKeepsTheProvidersOrderWhileSortedByName() async throws {
        // DEV-001: Desktop … Movies and the startup volume first for every consumer of the
        // snapshot (layouts, status bar, Quick Look order, commands), not only the views.
        let fixture = try await ModelFixture.make()
        try await fixture.setVolumes(volumes())
        let tab = try await fixture.open(.thisMac)
        #expect(tab.contents.settings.keepsProviderOrder && tab.contents.settings.appliesProviderOrder)
        func names(in group: ThisMacContents.Group) -> [String] {
            tab.contents.snapshot.items.filter { $0.extra[.thisMacGroup] == .string(group.rawValue) }.map(\.displayName)
        }
        try await eventuallyOnMain("the provider's order") {
            names(in: .folders) == ["Desktop", "Documents", "Downloads", "Music", "Pictures", "Movies"]
        }
        #expect(names(in: .devicesAndDrives) == ["Macintosh HD", "Alpha", "Zeta"])
        tab.contents.settings.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: false)]
        #expect(!tab.contents.settings.appliesProviderOrder)
        try await eventuallyOnMain("another sort applies as chosen") {
            names(in: .folders) == ["Pictures", "Music", "Movies", "Downloads", "Documents", "Desktop"]
        }
        let folderSettings = fixture.app.arrangementSettings(for: fixture.location("Documents"), filters: [])
        #expect(!folderSettings.keepsProviderOrder, "folders sort by name")
    }

    @Test func offlineSharesShowTheirLastCachedCapacity() async throws {
        // D-71, DEV-001: a mapped drive that is not mounted keeps its last measured capacity.
        let temp = try TemporaryDirectory(prefix: "CapacityCache")
        let cacheFile = temp.url("volume-capacity.json")
        let json = #"{"version":1,"volumes":{"//alex@nas.local/Media%20Files|smbfs":{"total":4000000000000,"available":1000000000000,"updated":"2026-09-30T08:00:00Z"}}}"#
        try Data(json.utf8).write(to: cacheFile)
        let fixture = try await ModelFixture.make { fakes, _ in
            fakes.capacityCache = VolumeCapacityCache(fileURL: cacheFile)
        }
        _ = fixture.app.stores.networkLocations.saveMapping(NetworkLocationStore.MappedDrive(url: URL(string: "smb://nas.local/Media%20Files")!, label: "M:"))
        _ = fixture.app.stores.networkLocations.saveMapping(NetworkLocationStore.MappedDrive(url: URL(string: "smb://nas.local/Other")!, label: "O:"))
        let tab = try await fixture.open(.thisMac)
        try await fixture.advance(until: "the cached capacity arrives") {
            fixture.items(of: tab).contains { $0.extra[.totalSize] == .size(4_000_000_000_000) }
        }
        let media = try #require(fixture.items(of: tab).first { $0.extra[.totalSize] != nil })
        #expect(VirtualItems.status(of: media) == .disconnected)
        #expect(media.extra[.freeSpace] == .size(1_000_000_000_000))
        #expect(media.extra[.percentFull] == .number(0.75))
        let other = try #require(fixture.items(of: tab).first { VirtualItems.target(of: $0) == .mount(URL(string: "smb://nas.local/Other")!) })
        #expect(other.extra[.totalSize] == nil, "never measured")
        let share = try #require(URL(string: "smb://nas.local/Media%20Files"))
        #expect(fixture.app.capacities.cachedCapacity(ofShare: share)?.total == 4_000_000_000_000)
        let hourLater = try #require(ISO8601DateFormatter().date(from: "2026-09-30T09:00:00Z"))
        #expect(fixture.app.capacities.updatedText(ofShare: share, now: hourLater) != nil, "an hour-old value says when it was updated")
    }

    @Test func cacheKeysOfNetworkVolumesNameTheirShare() {
        #expect(VolumeCapacities.shareKey(ofCacheKey: "//alex@nas.local/Media%20Files|smbfs") == "nas.local/media files")
        #expect(VolumeCapacities.shareKey(ofCacheKey: "//nas.local/Share|smbfs") == "nas.local/share")
        #expect(VolumeCapacities.shareKey(ofCacheKey: "server.example.com:/export/home|nfs") == "server.example.com/export/home")
        #expect(VolumeCapacities.shareKey(ofCacheKey: "8A2F-UUID") == nil)
        #expect(VolumeCapacities.shareKey(ofCacheKey: "/dev/disk4s1|apfs") == nil)
        #expect(VolumeCapacities.shareKey(host: "NAS.local", path: "/Media Files/") == "nas.local/media files")
    }

    @Test func theFoldersGroupFollowsItsSetting() async throws {
        let fixture = try await ModelFixture.make()
        let tab = try await fixture.open(.thisMac)
        #expect(tab.directory?.sections.first?.id == "folders")
        try await fixture.set(false, for: AppSettings.Keys.navigationThisMacShowFolders)
        try await fixture.advance(until: "the group leaves") { tab.directory?.sections.first?.id == "devicesAndDrives" }
        #expect(!fixture.items(of: tab).contains { $0.name == "Desktop" })
    }

    @Test func mountsAndUnmountsUpdateThisMacLive() async throws {
        let fixture = try await ModelFixture.make()
        try await fixture.setVolumes([volumes()[1]])
        let tab = try await fixture.open(.thisMac)
        try await fixture.setVolumes([volumes()[1], volumes()[2]])
        try await fixture.advance(until: "Alpha appears") { fixture.items(of: tab).contains { $0.displayName == "Alpha" } }
        try await fixture.setVolumes([volumes()[1]])
        try await fixture.advance(until: "Alpha leaves") { !fixture.items(of: tab).contains { $0.displayName == "Alpha" } }
    }

    @Test func disconnectedMappingsStayListedAndMountWhenOpened() async throws {
        let fixture = try await ModelFixture.make()
        let drive = fixture.app.stores.networkLocations.saveMapping(NetworkLocationStore.MappedDrive(
            url: URL(string: "smb://nas.local/Media")!, label: "M:", reconnectAtLogin: true))
        let tab = try await fixture.open(.thisMac)
        let mapping = try #require(fixture.items(of: tab).first { VirtualItems.status(of: $0) == .disconnected })
        #expect(mapping.extra[.thisMacGroup] == .string("networkLocations"))
        #expect(VirtualItems.target(of: mapping) == .mount(drive.url))
        #expect(LocalizationOverride.withLanguage("de") { VirtualItems.status(of: mapping)?.text } == "Getrennt")
        let mountPoint = URL(filePath: "/Volumes/Media", directoryHint: .isDirectory)
        fixture.fakes.mounter.setMountPoint(mountPoint, for: drive.url)
        fixture.fileSystem.addFolder("/Volumes/Media")
        await fixture.app.openIntents.open([mapping], in: tab)
        try await eventuallyOnMain("navigated into the mount") { tab.location == .folderLocation(mountPoint) }
    }

    @Test func emptyDrivesAppearWhenTheSettingIsOff() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.viewHideEmptyDrives.name: .bool(false)])
        try await fixture.setVolumes([volumes()[1]], unmounted: [UnmountedDisk(bsdName: "disk4s1", volumeName: "CARD")])
        let tab = try await fixture.open(.thisMac)
        let disk = try #require(fixture.items(of: tab).first { $0.displayName == "CARD" })
        #expect(VirtualItems.status(of: disk) == .notMounted)
        #expect(disk.extra[.thisMacGroup] == .string("devicesAndDrives"))
    }

    /// DEV-024: a locked encrypted APFS volume shows a padlock and says it is locked.
    @Test func lockedEncryptedVolumesShowAPadlock() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.viewHideEmptyDrives.name: .bool(false)])
        try await fixture.setVolumes([volumes()[1]], unmounted: [
            UnmountedDisk(bsdName: "disk5s1", volumeName: "Vault", volumeKind: "apfs", isLockedEncryptedVolume: true),
            UnmountedDisk(bsdName: "disk4s1", volumeName: "CARD", volumeKind: "msdos", isMountable: true),
        ])
        let tab = try await fixture.open(.thisMac)
        let vault = try #require(fixture.items(of: tab).first { $0.displayName == "Vault" })
        let card = try #require(fixture.items(of: tab).first { $0.displayName == "CARD" })
        #expect(VirtualItems.symbolName(of: vault) == "lock.fill")
        #expect(VirtualItems.symbolName(of: card) == "externaldrive")
        #expect(VirtualItems.status(of: vault) == .notMounted)
        #expect(LocalizationOverride.withLanguage("en") { ThisMacContents.lockedVolumeText } == "Locked")
        #expect(LocalizationOverride.withLanguage("de") { ThisMacContents.lockedVolumeText } == "Gesperrt")
        #expect(vault.typeDescription == ThisMacContents.lockedVolumeText, "VoiceOver reads it after the name")
        #expect(card.typeDescription == VolumeNaming.notMountedStatus)
    }

    /// DEV-024: a locked volume is not an empty drive (DEV-005), so its padlock tile is listed
    /// with the default `view.hideEmptyDrives` = on, and opening it asks to unlock. Other
    /// disks without a mounted file system stay hidden.
    @Test func lockedEncryptedVolumesAreListedWithTheDefaultSettings() async throws {
        let fixture = try await ModelFixture.make()
        #expect(fixture.app.settings[AppSettings.Keys.viewHideEmptyDrives], "the default hides empty drives")
        try await fixture.setVolumes([volumes()[1]], unmounted: [
            UnmountedDisk(bsdName: "disk5s1", volumeName: "Vault", volumeKind: "apfs", isLockedEncryptedVolume: true),
            UnmountedDisk(bsdName: "disk4s1", volumeName: "CARD", volumeKind: "msdos", isMountable: true),
        ])
        let tab = try await fixture.open(.thisMac)
        let vault = try #require(fixture.items(of: tab).first { $0.displayName == "Vault" })
        #expect(!fixture.items(of: tab).contains { $0.displayName == "CARD" }, "an unmounted readable disk stays hidden")
        #expect(VirtualItems.symbolName(of: vault) == ThisMacContents.lockedVolumeSymbolName)
        #expect(vault.typeDescription == ThisMacContents.lockedVolumeText)
        #expect(vault.extra[.thisMacGroup] == .string("devicesAndDrives"))
        var performed: [CommandID] = []
        fixture.app.commands.register(BlockCommandHandler([.driveUnlock, .driveMount]) { id, _ in
            performed.append(id)
            return .performed
        })
        await fixture.app.openIntents.open([vault], in: tab)
        #expect(performed == [.driveUnlock], "opening the padlock tile asks for the password")
    }

    @Test func camerasAndPhonesAreDevicesAndDrives() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.deviceBrowser.setDevices([CaptureDevice(id: DeviceID(rawValue: "PHONE"), name: "Alex's iPhone", kind: .iPhone)])
        let tab = try await fixture.open(.thisMac)
        try await eventuallyOnMain("devices load") { !fixture.app.devices.devices.isEmpty }
        try await fixture.advance(until: "the phone appears") { fixture.items(of: tab).contains { $0.displayName == "Alex's iPhone" } }
        let phone = try #require(fixture.items(of: tab).first { $0.displayName == "Alex's iPhone" })
        #expect(VirtualItems.navigationLocation(of: phone) == .device(DeviceID(rawValue: "PHONE"), innerPath: ""))
        #expect(phone.flags.contains(.readOnly))
    }

    @Test func theTitleIsThisMacOrTheComputerName() async throws {
        let fixture = try await ModelFixture.make()
        #expect(LocalizationOverride.withLanguage("de") { fixture.app.titles.info(for: .thisMac, cachedTitle: nil).baseTitle } == "Dieser Mac")
        try await fixture.set(.computerName, for: AppSettings.Keys.navigationPaneThisMacLabel)
        #expect(fixture.app.titles.info(for: .thisMac, cachedTitle: nil).baseTitle == "Test Mac")
    }
}

/// DEV-041, DEV-043, DEVICES-G1: Network and the share lists of computers.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct NetworkLocationProviderTests {
    private func host(_ name: String, hostName: String, category: NetworkCategory = .computer) -> DiscoveredHost {
        DiscoveredHost(id: name.lowercased(), name: name, category: category, symbolName: "desktopcomputer", hostNames: [hostName],
                       services: [BonjourServiceRecord(id: BonjourServiceID(name: name, type: "_smb._tcp"))], discoveryMethods: [.bonjour])
    }

    @Test func networkListsHostsWhileShown() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.networkBrowser.setHosts([host("Office NAS", hostName: "nas.local"), host("TV", hostName: "tv.local", category: .mediaDevices)])
        let tab = try await fixture.open(.network)
        try await eventuallyOnMain("browsing starts") { fixture.fakes.networkBrowser.receivedCalls.contains("start") }
        try await fixture.advance(until: "hosts") { fixture.items(of: tab).count == 2 }
        let nas = try #require(fixture.items(of: tab).first { $0.displayName == "Office NAS" })
        #expect(nas.extra[.networkCategory] == .string("computer"))
        #expect(nas.extra[.networkLocation] == .string("smb://nas.local"))
        #expect(VirtualItems.navigationLocation(of: nas) == .networkHost(NetworkHost(name: "Office NAS", hostName: "nas.local", serviceTypes: ["_smb._tcp"])))
        #expect(tab.capabilities.viewTemplate == .network && tab.capabilities.dropBehavior == .refuse)
        fixture.app.closeWindow(try #require(tab.window))
        try await eventuallyOnMain("browsing stops") { fixture.fakes.networkBrowser.receivedCalls.contains("stop") }
    }

    @Test func savedServersComeFromMappingsAndNetworkLocations() async throws {
        let fixture = try await ModelFixture.make()
        _ = fixture.app.stores.networkLocations.saveMapping(NetworkLocationStore.MappedDrive(url: URL(string: "smb://Backup.local/Data")!))
        _ = fixture.app.stores.networkLocations.addNetworkLocation(NetworkLocationStore.NetworkLocation(url: URL(string: "https://dav.example.com/files")!,
                                                                                                        name: "DAV"))
        try await eventuallyOnMain("saved servers") { fixture.fakes.networkBrowser.savedServers == ["backup.local", "dav.example.com"] }
    }

    @Test func aHostListsItsSharesAndMountedSharesOpenTheirMount() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.shareLister.setShares([
            NetworkShare(name: "Public", kind: .disk, comment: "Everyone"), NetworkShare(name: "Media", kind: .disk),
            NetworkShare(name: "ADMIN$", kind: .disk), NetworkShare(name: "Laser", kind: .printer),
        ], for: "nas.local")
        try await fixture.setVolumes([FakeVolumeEvents.volume(name: "Media", mountPoint: "/Volumes/Media", kind: .network,
                                                              remountURL: URL(string: "smb://alex@nas.local/Media"))])
        let location = Location.networkHost(NetworkHost(name: "Office NAS", hostName: "nas.local"))
        let tab = try await fixture.open(location)
        #expect(fixture.names(of: tab) == ["Laser", "Media", "Public"], "$ shares are hidden")
        let media = try #require(fixture.items(of: tab).first { $0.name == "Media" })
        #expect(VirtualItems.status(of: media) == .connected)
        #expect(VirtualItems.navigationLocation(of: media) == .folderLocation(URL(filePath: "/Volumes/Media")))
        let publicShare = try #require(fixture.items(of: tab).first { $0.name == "Public" })
        #expect(VirtualItems.target(of: publicShare) == .mount(URL(string: "smb://nas.local/Public")!))
        #expect(publicShare.extra[.comments] == .string("Everyone"))
        let printer = try #require(fixture.items(of: tab).first { $0.name == "Laser" })
        #expect(VirtualItems.target(of: printer) == .openURL(SpecialFolders.printersSettingsURL))
        #expect(fixture.app.network.connectionStatus(of: NetworkHost(name: "Office NAS", hostName: "nas.local")) == .user("alex"))
        #expect(tab.capabilities.viewTemplate == .networkHost)
        try await fixture.set(true, for: AppSettings.Keys.navigationNetworkShowHiddenShares)
        try await fixture.advance(until: "$ shares appear") { fixture.items(of: tab).contains { $0.name == "ADMIN$" } }
    }

    @Test func openingAnUnmountedShareMountsAndNavigates() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.shareLister.setShares([NetworkShare(name: "Public", kind: .disk)], for: "nas.local")
        let tab = try await fixture.open(.networkHost(NetworkHost(name: "NAS", hostName: "nas.local")))
        let share = try #require(fixture.items(of: tab).first)
        fixture.fakes.mounter.setMountPoint(URL(filePath: "/Volumes/Public", directoryHint: .isDirectory), for: URL(string: "smb://nas.local/Public")!)
        fixture.fileSystem.addFolder("/Volumes/Public")
        await fixture.app.openIntents.open([share], in: tab)
        try await eventuallyOnMain("navigated") { tab.location == .folderLocation(URL(filePath: "/Volumes/Public")) }
    }

    @Test func unreachableServersFailWithTheNetworkError() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.shareLister.setError(ExplorerError.network(.unreachable, server: "gone.local"), for: "gone.local")
        let tab = try await fixture.open(.networkHost(NetworkHost(name: "Gone", hostName: "gone.local")))
        guard case .failed(let failure)? = tab.directory?.loadState else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.kind == .unavailable(remountURL: nil))
    }

    @Test func deniedLocalNetworkAccessIsPublished() async throws {
        let fixture = try await ModelFixture.make()
        let token = fixture.app.network.beginBrowsing()
        fixture.fakes.networkBrowser.setAccess(.denied)
        try await eventuallyOnMain("access state") { fixture.app.network.access == .denied }
        token.cancel()
    }

    /// DEV-201: a denial reported while nothing browses (a mount or a TCP probe was refused)
    /// still reaches the model, so the Network page shows the banner when it opens.
    @Test func aDenialWithoutBrowsingIsPublishedToo() async throws {
        let fixture = try await ModelFixture.make()
        #expect(fixture.app.network.access != .denied)
        #expect(!fixture.fakes.networkBrowser.receivedCalls.contains("start"), "nothing browses")
        // The model subscribes when the app starts; wait until the subscription is live.
        await fixture.settle()
        fixture.fakes.networkBrowser.setAccess(.denied)
        try await eventuallyOnMain("the denial is published") { fixture.app.network.access == .denied }
        #expect(!fixture.fakes.networkBrowser.receivedCalls.contains("start"))
        fixture.fakes.networkBrowser.setAccess(.granted)
        try await eventuallyOnMain("access granted again") { fixture.app.network.access == .granted }
    }
}
