import ExplorerCore
import ExplorerStores
import ExplorerSystem
import Foundation

/// The contents of This Mac (DEV-001, DEV-005, DEV-052, PANE-007): the Folders group, the
/// devices and drives, and the network locations, as items the This Mac page, the navigation
/// tree and the Send To volume entries share.
public enum ThisMacContents {
    /// The groups of This Mac in their fixed order (`thisMacGroup` values).
    public enum Group: String, CaseIterable, Sendable {
        case folders, devicesAndDrives, networkLocations

        /// "Folders" / „Ordner“, "Devices and drives" / „Geräte und Laufwerke“, "Network
        /// locations" / „Netzwerkadressen“ (Core's `thisMacGroup` labels).
        public var title: String {
            PropertyEnumeration.enumeration(.thisMacGroup).label(for: rawValue) ?? rawValue
        }
    }

    /// The local volumes in This Mac order: the startup volume first, then by name.
    public nonisolated static func sortedLocalVolumes(_ list: VolumeList) -> [VolumeRecord] {
        list.localVolumes.sorted { lhs, rhs in
            if lhs.isStartupVolume != rhs.isStartupVolume { return lhs.isStartupVolume }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// The mounted network volumes by name.
    public nonisolated static func sortedNetworkVolumes(_ list: VolumeList) -> [VolumeRecord] {
        list.networkVolumes.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The item of a mounted volume: kind `volume` at its mount point with the This Mac columns
    /// (Type, Total Size, Free Space, File system … from the cached record, no I/O).
    public static func item(for volume: VolumeRecord, settings: AppSettings, mappingLabel: String? = nil) -> FileItem {
        let options = VolumeNaming.Options(networkPathStyle: settings[AppSettings.Keys.navigationAddressBarNetworkPathStyle],
                                           showsDeviceIdentifier: settings[AppSettings.Keys.viewShowDeviceIdentifiers], mappingLabel: mappingLabel)
        let name = VolumeNaming.displayName(for: volume, options: options)
        var flags: ItemFlags = [.mountPoint]
        if volume.isReadOnly { flags.insert(.readOnly) }
        return FileItem(url: URL(filePath: volume.mountPoint.modelPath, directoryHint: .isDirectory), name: name, displayName: name, kind: .volume,
                        typeDescription: VolumeNaming.tileTypeName(for: volume), dateCreated: volume.creationDate, flags: flags,
                        extra: volume.propertyValues())
    }

    /// The Folders group (Desktop, Documents, Downloads, Music, Pictures, Movies; folders that do
    /// not exist are left out).
    public static func folderItems(app: AppModel) async -> [FileItem] {
        let urls = SpecialFolders.thisMacFolders.compactMap { app.specialFolders.url(for: $0) }
        let items = await HomeModel.stat(urls, fileSystem: app.services.fileSystem, details: app.services.details)
        return urls.compactMap { url in
            guard var item = items[url.modelPath] else { return nil }
            item.extra[.thisMacGroup] = .string(Group.folders.rawValue)
            return item
        }
    }

    /// The network locations: mounted network volumes, mapped drives that are not mounted
    /// (Disconnected), and saved network locations that are not mounted.
    public static func networkLocationItems(app: AppModel) -> [FileItem] {
        let settings = app.settings
        let style = settings[AppSettings.Keys.navigationAddressBarNetworkPathStyle]
        let store = app.stores.networkLocations
        let mounted = sortedNetworkVolumes(app.volumes)
        var items = mounted.map { volume in
            item(for: volume, settings: settings, mappingLabel: store.mapping(mountedAt: volume.mountPoint.modelPath)?.label)
        }
        let mountedURLs = Set(mounted.compactMap { $0.remountURL.map(normalizedShare) })
        for drive in store.mappedDrives where !mountedURLs.contains(normalizedShare(drive.url)) {
            var extra: [PropertyKey: PropertyValue] = [.thisMacGroup: .string(Group.networkLocations.rawValue), .networkLocation: .string(drive.url.absoluteString)]
            extra.merge(offlineCapacityValues(of: drive.url, app: app)) { $1 }
            items.append(VirtualItems.item(
                id: VirtualItems.id("mapping", drive.id.uuidString), target: .mount(drive.url), name: drive.title(style: style), kind: .folder,
                symbolName: "externaldrive.connected.to.line.below", status: .disconnected, typeDescription: loc("location.thisMac.mappedDrive.type"),
                extra: extra
            ))
        }
        for location in store.networkLocations where !mountedURLs.contains(normalizedShare(location.url)) {
            var extra: [PropertyKey: PropertyValue] = [.thisMacGroup: .string(Group.networkLocations.rawValue), .networkLocation: .string(location.url.absoluteString)]
            extra.merge(offlineCapacityValues(of: location.url, app: app)) { $1 }
            items.append(VirtualItems.item(
                id: VirtualItems.id("networkLocation", location.id.uuidString), target: .mount(location.url), name: location.name, kind: .folder,
                symbolName: "globe", typeDescription: loc("location.thisMac.networkLocation.type"),
                extra: extra
            ))
        }
        return items
    }

    /// The last cached capacity of a share that is not mounted (D-71, DEV-001): Total Size,
    /// Free Space and % Full for the tile's capacity bar; empty when it was never measured. The
    /// info tip adds "Updated N minutes ago" through `VolumeCapacities.updatedText(ofShare:)`.
    static func offlineCapacityValues(of share: URL, app: AppModel) -> [PropertyKey: PropertyValue] {
        guard let cached = app.capacities.cachedCapacity(ofShare: share), cached.total > 0 else { return [:] }
        let capacity = cached.capacity
        return [.totalSize: .size(capacity.total), .freeSpace: .size(capacity.free), .percentFull: .number(capacity.fractionUsed)]
    }

    /// The disks that are present but not mounted (DEV-005, only with `view.hideEmptyDrives`
    /// off). A locked encrypted APFS volume is not an empty drive: it is always listed, with a
    /// padlock and "Locked" / „Gesperrt“ as its kind, which VoiceOver reads after the name, so
    /// it can be opened and unlocked with the default settings (DEV-024).
    public static func unmountedDiskItems(app: AppModel) -> [FileItem] {
        let hidesEmptyDrives = app.settings[AppSettings.Keys.viewHideEmptyDrives]
        let disks = app.volumes.unmountedDisks.filter { !hidesEmptyDrives || $0.isLockedEncryptedVolume }
        return disks.map { disk in
            let name = disk.volumeName ?? disk.mediaName ?? disk.bsdName
            let isLocked = disk.isLockedEncryptedVolume
            return VirtualItems.item(id: VirtualItems.id("disk", disk.bsdName), target: .disk(bsdName: disk.bsdName), name: name,
                                     symbolName: isLocked ? lockedVolumeSymbolName : "externaldrive", status: .notMounted,
                                     typeDescription: isLocked ? lockedVolumeText : VolumeNaming.notMountedStatus,
                                     extra: [.thisMacGroup: .string(Group.devicesAndDrives.rawValue), .device: .string(disk.bsdName)])
        }
    }

    /// The symbol of a locked encrypted volume (DEV-024).
    public nonisolated static let lockedVolumeSymbolName = "lock.fill"

    /// "Locked" / „Gesperrt“: the kind of a locked encrypted volume (DEV-024).
    public nonisolated static var lockedVolumeText: String { loc("location.thisMac.lockedVolume.type") }

    /// The optical drives without a mounted disc: empty drives (DEV-040, only with
    /// `view.hideEmptyDrives` off) and drives with blank media, whose item opens their burn
    /// folder "Files Ready to Be Written to the Disc" (DEV-038).
    public static func emptyOpticalDriveItems(app: AppModel) async -> [FileItem] {
        guard let provider = app.services.locations.opticalDrives else { return [] }
        let showsEmpty = !app.settings[AppSettings.Keys.viewHideEmptyDrives]
        let drives = await opticalDrives(provider)
        return drives.compactMap { drive in
            let type: String
            if drive.mediaState == .present, drive.isBlank, drive.isBurner {
                type = loc("location.thisMac.blankOpticalDisc.type")
            } else if drive.isEmpty, showsEmpty {
                type = loc("location.thisMac.emptyOpticalDrive.type")
            } else {
                return nil
            }
            return VirtualItems.item(id: VirtualItems.id("optical", drive.id), target: .opticalDrive(id: drive.id), name: drive.name, symbolName: "opticaldiscdrive",
                                     typeDescription: type, extra: [.thisMacGroup: .string(Group.devicesAndDrives.rawValue)])
        }
    }

    /// The optical drives; DiscRecording answers synchronously, so it never runs on the main
    /// actor or the cooperative pool.
    nonisolated static func opticalDrives(_ provider: any OpticalDriveProviding) async -> [OpticalDrive] {
        await withCheckedContinuation { continuation in
            DispatchQueue(label: "de.macexplorer.model.opticalDrives").async {
                continuation.resume(returning: provider.drives())
            }
        }
    }

    /// The share URL without user and trailing slash, for matching mappings to mounts.
    nonisolated static func normalizedShare(_ url: URL) -> String {
        let host = url.host(percentEncoded: false)?.lowercased() ?? ""
        let path = url.path(percentEncoded: false).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        return (url.scheme?.lowercased() ?? "smb") + "://" + host + "/" + path
    }

    /// The complete snapshot of This Mac.
    public static func snapshot(app: AppModel) async -> LocationSnapshot {
        let settings = app.settings
        var sections: [LocationSection] = []
        var items: [FileItem] = []
        if settings[AppSettings.Keys.navigationThisMacShowFolders] {
            let folders = await folderItems(app: app)
            if !folders.isEmpty {
                sections.append(LocationSection(id: Group.folders.rawValue, title: Group.folders.title, itemIDs: folders.map(\.id), presentation: .tiles))
                items += folders
            }
        }
        var drives = sortedLocalVolumes(app.volumes).map { item(for: $0, settings: settings) }
        drives += unmountedDiskItems(app: app)
        drives += await emptyOpticalDriveItems(app: app)
        drives += app.devices.devices.map(DevicesModel.item(for:))
        drives += app.devices.mtpDevices.map(DevicesModel.item(for:))
        sections.append(LocationSection(id: Group.devicesAndDrives.rawValue, title: Group.devicesAndDrives.title, itemIDs: drives.map(\.id),
                                        presentation: .tiles))
        items += drives
        let network = networkLocationItems(app: app)
        if !network.isEmpty {
            sections.append(LocationSection(id: Group.networkLocations.rawValue, title: Group.networkLocations.title, itemIDs: network.map(\.id),
                                            presentation: .tiles))
            items += network
        }
        return LocationSnapshot(items: items, sections: sections)
    }
}

/// The provider of `Location.thisMac` (DEV-001): the groups Folders, Devices and drives and
/// Network locations, updated live on mounts, unmounts, renames, device connections, mapping
/// changes and setting changes. Volume items rename the volume label; nothing else is writable.
public final class ThisMacLocationProvider: LocationProvider {
    public let identifier = "thisMac"
    private weak var app: AppModel?
    private let scheduler: any ModelScheduling

    init(app: AppModel) {
        self.app = app
        scheduler = app.scheduler
    }

    public func handles(_ location: Location) -> Bool { location == .thisMac }

    public func capabilities(for location: Location) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: false, canPaste: false, canRenameItems: true, canMoveItemsToTrash: false, canDeleteItems: false, canCutItems: false,
            dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: true, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: false, isLive: true, hasSections: true, viewTemplate: .thisMac, itemsComeFromSeveralFolders: true
        )
    }

    static let observedKeys = [
        AppSettings.Keys.navigationThisMacShowFolders.name, AppSettings.Keys.viewHideEmptyDrives.name,
        AppSettings.Keys.viewShowDeviceIdentifiers.name, AppSettings.Keys.navigationAddressBarNetworkPathStyle.name,
    ]

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        return ComputedLocationSession(scheduler: scheduler, observe: { [weak app] changed in
            guard let app else { return [] }
            app.devices.activate()
            return [
                app.addObserver { event in
                    if case .volumesChanged = event { changed() }
                },
                app.observeSettings(Self.observedKeys, changed),
                app.devices.addObserver { event in
                    switch event {
                    case .devicesChanged, .mtpDevicesChanged: changed()
                    default: break
                    }
                },
                .observing(app.stores.networkLocations.changes(), skipsFirst: true) { _ in changed() },
                // Offline shares show their last cached capacity (D-71).
                app.capacities.addObserver(changed),
            ]
        }, compute: { [weak app] in
            guard let app else { return LocationSnapshot() }
            return await ThisMacContents.snapshot(app: app)
        })
    }
}
