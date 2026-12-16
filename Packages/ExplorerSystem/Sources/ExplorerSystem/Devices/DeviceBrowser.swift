import ExplorerCore
import Foundation

/// An event of the device browser.
public enum DeviceBrowserEvent: Sendable, Hashable {
    /// The connected devices changed (PANE-014: roots below the removable drives).
    case devicesChanged([CaptureDevice])
    /// A device was connected (AutoPlay, DEV-025).
    case connected(CaptureDevice)
    /// A device was disconnected (its tabs navigate to This Mac).
    case disconnected(DeviceID)
    /// The contents of a device changed.
    case contentsChanged(DeviceID)
    /// Android phones in MTP mode changed (DEV-030).
    case mtpDevicesChanged([MTPDevice])
}

/// The result of an import from a device (DEV-031 uses it for its job).
public struct DeviceImportResult: Sendable, Hashable {
    /// The files created in the destination.
    public var imported: [URL]
    /// Items skipped because they were imported before (name + size + date).
    public var skipped: [String]
    /// The items that failed, by device path.
    public var failures: [String: ExplorerError]
}

/// Cameras and phones as browsable, read-only devices (DEV-028, DEV-029, DEV-030, PANE-014).
///
/// Supported: listing folders (`Location.device(_, innerPath:)`), thumbnails, copying out
/// (download), Quick Look after download to a temporary folder, Delete from Device and import.
/// Not supported: copying onto the device, rename, new folder.
public actor DeviceBrowser {
    private let source: any CaptureDeviceSource
    private let mtpProbe: (any MTPDeviceProbing)?
    private let hub = DeviceEventHub<DeviceBrowserEvent>()
    private var devices: [DeviceID: CaptureDevice] = [:]
    private var order: [DeviceID] = []
    private var mtp: [MTPDevice] = []
    private var task: Task<Void, Never>?
    private let fileQueue = DeviceWorkQueue(label: "de.macexplorer.system.devicefiles")

    public init(source: any CaptureDeviceSource, mtpProbe: (any MTPDeviceProbing)? = nil) {
        self.source = source
        self.mtpProbe = mtpProbe
    }

    /// Events from now on.
    public nonisolated func events() -> AsyncStream<DeviceBrowserEvent> { hub.subscribe() }

    /// The connected devices in connection order.
    public var connectedDevices: [CaptureDevice] { order.compactMap { devices[$0] } }

    /// Android phones connected in MTP mode (not browsable).
    public var mtpDevices: [MTPDevice] { mtp }

    /// The device with an identifier.
    public func device(_ id: DeviceID) -> CaptureDevice? { devices[id] }

    /// Starts browsing (only while `navigation.pane.showDevices` is on or a device page is open).
    public func start() async {
        guard task == nil else { return }
        let stream = source.events()
        task = Task { [weak self] in
            for await event in stream {
                await self?.handle(event)
            }
        }
        await source.start()
        refreshMTPDevices()
    }

    /// Stops browsing and forgets the devices.
    public func stop() async {
        task?.cancel()
        task = nil
        await source.stop()
        devices.removeAll()
        order.removeAll()
        hub.publish(.devicesChanged([]))
    }

    /// Re-reads the MTP devices (on USB attach/detach).
    public func refreshMTPDevices() {
        guard let mtpProbe else { return }
        let found = mtpProbe.mtpDevices()
        guard found != mtp else { return }
        mtp = found
        hub.publish(.mtpDevicesChanged(found))
    }

    private func handle(_ event: CaptureDeviceEvent) {
        switch event {
        case .added(let device):
            let isNew = devices[device.id] == nil
            devices[device.id] = device
            if isNew { order.append(device.id) }
            hub.publish(.devicesChanged(connectedDevices))
            if isNew { hub.publish(.connected(device)) }
            refreshMTPDevices()
        case .changed(let device):
            guard devices[device.id] != nil else { return }
            devices[device.id] = device
            hub.publish(.devicesChanged(connectedDevices))
        case .removed(let id):
            guard devices.removeValue(forKey: id) != nil else { return }
            order.removeAll { $0 == id }
            hub.publish(.devicesChanged(connectedDevices))
            hub.publish(.disconnected(id))
            refreshMTPDevices()
        case .contentsChanged(let id):
            hub.publish(.contentsChanged(id))
        }
    }

    // MARK: Browsing

    /// The items of a folder on a device, folders first, then by name (natural order).
    public func contents(of device: DeviceID, innerPath: String = "") async throws -> [CaptureItem] {
        guard devices[device] != nil else { throw ExplorerError(.deviceGone, itemName: device.rawValue) }
        let items = try await source.contents(of: device, folder: Self.normalized(innerPath))
        return items.sorted { lhs, rhs in
            if lhs.isFolder != rhs.isFolder { return lhs.isFolder }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// A thumbnail of a file.
    public func thumbnail(of device: DeviceID, path: String, maximumPixelSize: Int = 256) async throws -> Data? {
        try await source.thumbnail(of: device, path: Self.normalized(path), maximumPixelSize: maximumPixelSize)
    }

    /// Downloads a file into a folder (copy out, Quick Look into a temporary folder); the
    /// original file is transferred unchanged.
    public func download(_ path: String, from device: DeviceID, to folder: URL, fileName: String? = nil, overwrite: Bool = false) async throws -> URL {
        try await fileQueue.run { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        return try await source.download(from: device, path: Self.normalized(path), to: folder, fileName: fileName, overwrite: overwrite)
    }

    /// Imports items into a folder, skipping items imported before (same name, size and date,
    /// DEV-031).
    public func importItems(_ items: [CaptureItem], from device: DeviceID, to folder: URL) async -> DeviceImportResult {
        var result = DeviceImportResult(imported: [], skipped: [], failures: [:])
        for item in items where !item.isFolder {
            // Image Capture saves under the device's item name; a "/" in it lands on disk as ":".
            let target = FileNameCodec.appending(displayName: item.name, to: folder)
            if await fileQueue.perform({ Self.isAlreadyImported(item, at: target) }) {
                result.skipped.append(item.path)
                continue
            }
            do {
                result.imported.append(try await download(item.path, from: device, to: folder))
            } catch {
                result.failures[item.path] = ExplorerError(error)
            }
        }
        return result
    }

    /// Deletes files from the device ("Delete from Device…", permanent after confirmation);
    /// returns the paths that could not be deleted.
    public func delete(_ paths: [String], from device: DeviceID) async throws -> [String] {
        try await source.delete(from: device, paths: paths.map(Self.normalized))
    }

    /// Sets "Connecting this device opens" (`ICDevice.autolaunchApplicationPath`, DEV-025).
    public func setAutolaunchApplication(_ application: URL?, for device: DeviceID) async {
        await source.setAutolaunchApplication(application, for: device)
    }

    /// Whether a file at `target` is the same item (name, size and — when both are known —
    /// the date within two seconds).
    static func isAlreadyImported(_ item: CaptureItem, at target: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: target.path),
              let size = (attributes[.size] as? NSNumber)?.int64Value, size == item.size else { return false }
        guard let itemDate = item.modificationDate ?? item.creationDate,
              let fileDate = attributes[.modificationDate] as? Date ?? attributes[.creationDate] as? Date else { return true }
        let creation = attributes[.creationDate] as? Date
        return abs(fileDate.timeIntervalSince(itemDate)) <= 2 || creation.map { abs($0.timeIntervalSince(itemDate)) <= 2 } == true
    }

    static func normalized(_ path: String) -> String {
        path.split(separator: "/").map(String.init).joined(separator: "/")
    }

    // MARK: Texts

    /// "Delete from Device…" (`file.moveToTrash` on a device).
    public static var deleteFromDeviceTitle: String { loc("device.delete.title") }
    /// "Delete “IMG_0001.JPG” from “Alex's iPhone”? You can't undo this action."
    public static func deleteConfirmation(itemName: String, deviceName: String) -> String {
        loc("device.delete.confirm \(itemName) \(deviceName)")
    }
    /// "Delete 3 items from “Alex's iPhone”? You can't undo this action."
    public static func deleteConfirmation(count: Int, deviceName: String) -> String {
        loc("device.delete.confirmMany \(count) \(deviceName)")
    }
    /// "Unlock your iPhone and tap “Trust” to see its photos." (DEV-029).
    public static var trustHint: String { loc("device.trust.hint") }
    /// "Open Image Capture".
    public static var openImageCaptureTitle: String { loc("device.openImageCapture") }
    /// The Image Capture app.
    public static let imageCaptureURL = URL(fileURLWithPath: "/System/Applications/Image Capture.app", isDirectory: true)
    /// The Photos app.
    public static let photosURL = URL(fileURLWithPath: "/System/Applications/Photos.app", isDirectory: true)
}
