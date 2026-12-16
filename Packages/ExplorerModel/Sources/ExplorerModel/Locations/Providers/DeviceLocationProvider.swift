import ExplorerCore
import ExplorerSystem
import Foundation
import Observation
import UniformTypeIdentifiers

/// The connected cameras and phones of the app (PANE-014, DEV-028): the device list of This
/// Mac, the navigation tree's device roots and the device names of breadcrumbs. Browsing starts
/// with the first consumer (the tree while `navigation.pane.showDevices` is on, This Mac, a
/// device page) and keeps running afterwards.
@Observable
public final class DevicesModel {
    /// The connected devices in connection order.
    public private(set) var devices: [CaptureDevice] = []
    /// Android phones in MTP mode (not browsable, DEV-030).
    public private(set) var mtpDevices: [MTPDevice] = []
    /// Whether browsing runs.
    public private(set) var isActive = false

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private let browser: (any DeviceBrowsing)?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let observers = ObserverList<DeviceBrowserEvent>()

    init(app: AppModel, browser: (any DeviceBrowsing)?) {
        self.app = app
        self.browser = browser
    }

    /// Whether devices can be browsed on this Mac.
    public var isAvailable: Bool { browser != nil }

    /// Starts browsing (idempotent).
    public func activate() {
        guard !isActive, let browser else { return }
        isActive = true
        let events = browser.events()
        task = Task { [weak self] in
            await browser.start()
            let current = await browser.connectedDevices()
            self?.devices = current
            self?.observers.send(.devicesChanged(current))
            for await event in events {
                self?.handle(event)
            }
        }
    }

    /// Stops observing (tear-down).
    func deactivate() {
        task?.cancel()
        task = nil
        isActive = false
    }

    /// Observes device events (list changes, disconnections, content changes).
    public func addObserver(_ handler: @escaping (DeviceBrowserEvent) -> Void) -> ObserverToken {
        observers.add(handler)
    }

    /// A connected device.
    public func device(_ id: DeviceID) -> CaptureDevice? { devices.first { $0.id == id } }

    /// The names of the connected devices by identity (breadcrumbs, titles), phones in MTP mode
    /// included.
    public var deviceNames: [String: String] {
        let browsable = devices.map { ($0.id.rawValue, $0.displayName) }
        let phones = mtpDevices.map { (Self.deviceID(of: $0).rawValue, $0.name) }
        return Dictionary(browsable + phones, uniquingKeysWith: { first, _ in first })
    }

    // MARK: Phones in MTP mode (DEV-030)

    /// The identity prefix of the location of a phone in MTP mode.
    nonisolated static let mtpPrefix = "mtp:"

    /// The location identity of a phone in MTP mode.
    public nonisolated static func deviceID(of phone: MTPDevice) -> DeviceID { DeviceID(rawValue: mtpPrefix + phone.id) }

    /// The phone in MTP mode a device location shows, `nil` for cameras and phones in PTP mode.
    public func mtpDevice(_ id: DeviceID) -> MTPDevice? {
        guard id.rawValue.hasPrefix(Self.mtpPrefix) else { return nil }
        return mtpDevices.first { Self.deviceID(of: $0) == id }
    }

    /// The item of a phone in MTP mode (This Mac, the tree): its page explains how to switch it
    /// to "Transfer photos (PTP)" (DEV-030).
    public static func item(for phone: MTPDevice) -> FileItem {
        VirtualItems.item(
            id: VirtualItems.id("device", deviceID(of: phone).rawValue), target: .location(.device(deviceID(of: phone), innerPath: "")), name: phone.name,
            symbolName: phoneSymbol, typeDescription: loc("location.device.type"), flags: .readOnly,
            extra: [.thisMacGroup: .string("devicesAndDrives")]
        )
    }

    /// The symbol of a phone in MTP mode.
    public nonisolated static let phoneSymbol = "smartphone"

    // MARK: Thumbnails (DEV-028)

    /// The longest side of a device thumbnail.
    public static let thumbnailPixelSize = 256

    /// The thumbnail of a file on a device (the item views and the Gallery of a device page), or
    /// `nil`; never touches the device on the main actor.
    public func thumbnail(of item: FileItem) async -> Data? {
        guard let browser, case .deviceFile(let device, let path)? = VirtualItems.target(of: item) else { return nil }
        return try? await browser.thumbnail(of: device, path: path, maximumPixelSize: Self.thumbnailPixelSize)
    }

    /// The items of a folder of a device.
    public func contents(of device: DeviceID, innerPath: String) async throws -> [CaptureItem] {
        guard let browser else { throw ExplorerError(.deviceGone, itemName: device.rawValue) }
        return try await browser.contents(of: device, innerPath: innerPath)
    }

    /// Downloads a file of a device into `folder` (open, Quick Look).
    public func download(_ path: String, from device: DeviceID, to folder: URL) async throws -> URL {
        guard let browser else { throw ExplorerError(.deviceGone, itemName: device.rawValue) }
        return try await browser.download(path, from: device, to: folder)
    }

    // MARK: Copying out (DEV-028)

    /// The download of device files usable off the main actor (file promises of a drag-out).
    public var downloader: (@Sendable (_ path: String, _ device: DeviceID, _ folder: URL) async throws -> URL)? {
        guard let browser else { return nil }
        return { path, device, folder in try await browser.download(path, from: device, to: folder) }
    }

    /// Copies device files out as their original files (⌘C, Copy to…): each is downloaded into a
    /// new folder under the temporary folder; the returned files are what the pasteboard and the
    /// copy job carry. Items that are not device files are left out.
    public func export(_ items: [FileItem]) async throws -> [URL] {
        let folder = URL.temporaryDirectory.appending(components: "MacExplorer", "Devices", UUID().uuidString, directoryHint: .isDirectory) // posix-name: a generated UUID folder
        var files: [URL] = []
        for item in items {
            guard case .deviceFile(let device, let path)? = VirtualItems.target(of: item) else { continue }
            files.append(try await download(path, from: device, to: folder))
        }
        return files
    }

    private func handle(_ event: DeviceBrowserEvent) {
        switch event {
        case .devicesChanged(let list):
            devices = list
        case .mtpDevicesChanged(let list):
            let removed = mtpDevices.filter { phone in !list.contains { $0.id == phone.id } }
            mtpDevices = list
            for phone in removed { app?.deviceDisconnected(Self.deviceID(of: phone)) }
        case .disconnected(let id):
            app?.deviceDisconnected(id)
        case .connected, .contentsChanged:
            break
        }
        observers.send(event)
    }

    /// The item of a device (This Mac, the tree): opens `Location.device(id, "")`.
    public static func item(for device: CaptureDevice) -> FileItem {
        VirtualItems.item(
            id: VirtualItems.id("device", device.id.rawValue), target: .location(.device(device.id, innerPath: "")), name: device.displayName,
            symbolName: device.symbolName, typeDescription: loc("location.device.type"), flags: .readOnly,
            extra: [.thisMacGroup: .string("devicesAndDrives")]
        )
    }

    /// The item of a file or folder on a device: folders navigate further, files download and
    /// open (DEV-028).
    public nonisolated static func item(for entry: CaptureItem, on device: DeviceID) -> FileItem {
        let type = entry.utType
        if entry.isFolder {
            return VirtualItems.item(
                id: VirtualItems.id("device", device.rawValue + "#" + entry.path), target: .location(.device(device, innerPath: entry.path)),
                name: entry.name, kind: .folder, symbolName: "folder", typeDescription: loc("location.device.folderType"),
                dateCreated: entry.creationDate, dateModified: entry.modificationDate, flags: .readOnly
            )
        }
        return VirtualItems.item(
            id: VirtualItems.id("device", device.rawValue + "#" + entry.path), target: .deviceFile(device, path: entry.path), name: entry.name,
            typeDescription: TypeDescriptionResolver.shared.typeDescription(kind: .file, name: entry.name, contentType: type), contentType: type,
            size: entry.size,
            dateCreated: entry.creationDate, dateModified: entry.modificationDate, flags: .readOnly,
            extra: entry.pixelWidth.flatMap { width in entry.pixelHeight.map { [.dimensions: .dimensions(width: width, height: $0)] } } ?? [:]
        )
    }
}

/// The provider of `Location.device(id, innerPath:)` (DEV-028): the folders and files of a
/// camera or phone, read-only (copy out, Quick Look after download, Delete from Device through
/// the Commands package), live while the device reports content changes.
public final class DeviceLocationProvider: LocationProvider {
    public let identifier = "device"
    /// The devices model.
    public let devices: DevicesModel
    private let scheduler: any ModelScheduling

    init(devices: DevicesModel, scheduler: any ModelScheduling) {
        self.devices = devices
        self.scheduler = scheduler
    }

    public func handles(_ location: Location) -> Bool {
        if case .device = location { return true }
        return false
    }

    public func capabilities(for location: Location) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: false, canPaste: false, canRenameItems: false, canMoveItemsToTrash: false, canDeleteItems: true, canCutItems: false,
            dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: false, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: false, isLive: true, hasSections: false, viewTemplate: .device, itemsComeFromSeveralFolders: false
        )
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        guard case .device(let id, let innerPath) = location else { return EmptyLocationSession() }
        let devices = devices
        return ComputedLocationSession(scheduler: scheduler, observe: { changed in
            devices.activate()
            return [devices.addObserver { event in
                switch event {
                case .contentsChanged(let changedID) where changedID == id: changed()
                case .devicesChanged, .mtpDevicesChanged: changed()
                default: break
                }
            }]
        }, compute: {
            // A phone in MTP mode lists nothing: its page shows how to switch it (DEV-030).
            if devices.mtpDevice(id) != nil { return LocationSnapshot(items: []) }
            do {
                let entries = try await devices.contents(of: id, innerPath: innerPath)
                return LocationSnapshot(items: entries.map { DevicesModel.item(for: $0, on: id) })
            } catch {
                let explorerError = error.asExplorerError
                return .failed(LocationFailure(kind: .unavailable(remountURL: nil), error: explorerError))
            }
        })
    }
}

extension TabModel {
    /// The explanation a device page shows instead of items: "Switch your phone to “Transfer
    /// photos (PTP)” to see its photos here, or use a file transfer app." for an Android phone in
    /// MTP mode (DEV-030); `nil` otherwise.
    public var deviceEmptyStateMessage: String? {
        guard case .device(let id, _) = location, app.devices.mtpDevice(id) != nil else { return nil }
        return MTPDevice.emptyStateText
    }
}
