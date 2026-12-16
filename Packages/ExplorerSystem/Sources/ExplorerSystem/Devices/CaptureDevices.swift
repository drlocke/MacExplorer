import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// What a connected camera device is (DEV-028 … DEV-030).
public enum CaptureDeviceKind: String, Sendable, Hashable, Codable, CaseIterable {
    case camera
    case iPhone
    case iPad
    case androidPhone
    case otherPhone

    /// The SF Symbol.
    public var symbolName: String {
        switch self {
        case .camera: "camera"
        case .iPhone: "iphone"
        case .iPad: "ipad"
        case .androidPhone, .otherPhone: "smartphone"
        }
    }

    /// The type fallback name when the device has no name.
    public var fallbackName: String {
        switch self {
        case .camera: loc("device.kind.camera")
        case .iPhone: loc("device.kind.iPhone")
        case .iPad: loc("device.kind.iPad")
        case .androidPhone, .otherPhone: loc("device.kind.phone")
        }
    }
}

/// Known USB vendor IDs of Android phone makers (DEV-030).
public enum AndroidVendors {
    /// The vendor IDs.
    public static let ids: Set<Int> = [
        0x18D1, // Google
        0x04E8, // Samsung
        0x2717, // Xiaomi
        0x2A70, // OnePlus
        0x22B8, // Motorola
        0x1004, // LG
        0x12D1, // Huawei
        0x0FCE, // Sony
        0x0BB4, // HTC
        0x22D9, // Oppo
        0x2D95, // Vivo
        0x2E04, // HMD / Nokia
        0x0B05, // Asus
        0x17EF, // Lenovo
        0x19D2, // ZTE
        0x1EBF, // Coolpad
        0x2A45, // Meizu
        0x29A9, // Nothing
        0x0E8D, // MediaTek reference devices
    ]

    /// Whether a vendor ID belongs to an Android phone maker.
    public static func isAndroid(vendorID: Int) -> Bool { ids.contains(vendorID) }
}

/// A connected camera or phone (ImageCaptureCore, DEV-028, PANE-014).
public struct CaptureDevice: Sendable, Hashable, Identifiable {
    public var id: DeviceID
    /// The device's own name ("Alex's iPhone").
    public var name: String
    /// What the device is (symbol and fallback name).
    public var kind: CaptureDeviceKind
    /// The iPhone or iPad waits for "Trust This Computer" (DEV-029).
    public var needsTrust: Bool
    /// The session is open and the content catalog complete.
    public var isReady: Bool
    /// The USB vendor ID, when connected over USB.
    public var usbVendorID: Int?
    /// "Connecting this device opens" (`autolaunchApplicationPath`).
    public var autolaunchApplication: URL?

    public init(id: DeviceID, name: String, kind: CaptureDeviceKind, needsTrust: Bool = false, isReady: Bool = false,
                usbVendorID: Int? = nil, autolaunchApplication: URL? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.needsTrust = needsTrust
        self.isReady = isReady
        self.usbVendorID = usbVendorID
        self.autolaunchApplication = autolaunchApplication
    }

    /// The name shown ("Alex's iPhone", else the kind).
    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? kind.fallbackName : trimmed
    }

    /// Devices are read-only: no copying onto them, no rename, no new folder (DEV-028).
    public var isReadOnly: Bool { true }

    /// The SF Symbol.
    public var symbolName: String { kind.symbolName }

    /// The classification of an ImageCaptureCore device from its product kind, symbol and USB
    /// vendor.
    public static func kind(productKind: String?, systemSymbolName: String?, usbVendorID: Int?) -> CaptureDeviceKind {
        let product = (productKind ?? "").lowercased()
        let symbol = (systemSymbolName ?? "").lowercased()
        if product.contains("iphone") || symbol.contains("iphone") { return .iPhone }
        if product.contains("ipad") || symbol.contains("ipad") { return .iPad }
        if let usbVendorID, AndroidVendors.isAndroid(vendorID: usbVendorID) { return .androidPhone }
        if product.contains("phone") || symbol.contains("phone") { return .otherPhone }
        return .camera
    }
}

/// A file or folder on a device, addressed by its path from the device root
/// ("DCIM/100APPLE/IMG_0001.JPG", `Location.device(_, innerPath:)`).
public struct CaptureItem: Sendable, Hashable, Identifiable {
    /// The path from the device root ("DCIM/100APPLE/IMG_0001.JPG").
    public var path: String
    /// The item name.
    public var name: String
    /// Whether the item is a folder (`ICCameraFolder`).
    public var isFolder: Bool
    /// The file size in bytes.
    public var size: Int64?
    /// The creation date the device reports.
    public var creationDate: Date?
    /// The modification date the device reports.
    public var modificationDate: Date?
    /// The type identifier (`ICCameraItem.UTI`).
    public var contentType: String?
    /// The image width in pixels, when known.
    public var pixelWidth: Int?
    /// The image height in pixels, when known.
    public var pixelHeight: Int?

    public var id: String { path }

    public init(path: String, name: String, isFolder: Bool, size: Int64? = nil, creationDate: Date? = nil, modificationDate: Date? = nil,
                contentType: String? = nil, pixelWidth: Int? = nil, pixelHeight: Int? = nil) {
        self.path = path
        self.name = name
        self.isFolder = isFolder
        self.size = size
        self.creationDate = creationDate
        self.modificationDate = modificationDate
        self.contentType = contentType
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }

    /// The containing folder's path ("" at the root).
    public var parentPath: String { path.split(separator: "/").dropLast().joined(separator: "/") }

    /// The `UTType` of the item.
    public var utType: UTType? {
        if isFolder { return .folder }
        return contentType.flatMap(UTType.init) ?? UTType(filenameExtension: (name as NSString).pathExtension)
    }

    /// Joins a folder path and a name.
    public static func path(_ folder: String, _ name: String) -> String {
        folder.isEmpty ? name : folder + "/" + name
    }
}

/// An event of the camera device source.
public enum CaptureDeviceEvent: Sendable, Hashable {
    case added(CaptureDevice)
    case changed(CaptureDevice)
    case removed(DeviceID)
    /// The contents of a device changed (items added, removed or renamed).
    case contentsChanged(DeviceID)
}

/// ImageCaptureCore access. Production: ``ImageCaptureDeviceSource``; tests inject a fake
/// ("fake ICC", DEV-028).
public protocol CaptureDeviceSource: Sendable {
    /// Device events; the stream starts with `added` for devices already connected.
    func events() -> AsyncStream<CaptureDeviceEvent>
    func start() async
    func stop() async
    /// The items directly inside a folder of the device ("" = the root); opens a session and
    /// waits for the content catalog when needed.
    func contents(of device: DeviceID, folder: String) async throws -> [CaptureItem]
    /// A thumbnail (JPEG or PNG data) of a file.
    func thumbnail(of device: DeviceID, path: String, maximumPixelSize: Int) async throws -> Data?
    /// Downloads a file into a folder and returns the downloaded file.
    func download(from device: DeviceID, path: String, to folder: URL, fileName: String?, overwrite: Bool) async throws -> URL
    /// Deletes files from the device; returns the paths that failed.
    func delete(from device: DeviceID, paths: [String]) async throws -> [String]
    /// Sets "Connecting this device opens" (`nil` = no application).
    func setAutolaunchApplication(_ application: URL?, for device: DeviceID) async
}

/// An Android phone connected in MTP mode, which ImageCaptureCore cannot browse (DEV-030).
public struct MTPDevice: Sendable, Hashable, Identifiable {
    /// The IORegistry location of the device (stable while it is connected).
    public var id: String
    /// The USB product name.
    public var name: String
    /// The USB vendor ID.
    public var vendorID: Int
    /// The USB product ID.
    public var productID: Int

    public init(id: String, name: String, vendorID: Int, productID: Int) {
        self.id = id
        self.name = name
        self.vendorID = vendorID
        self.productID = productID
    }

    /// "Switch your phone to “Transfer photos (PTP)” to see its photos here, or use a file
    /// transfer app." (the empty state of the device node).
    public static var emptyStateText: String { loc("device.mtp.emptyState") }
}

/// Finds Android phones in MTP mode (IOKit USB registry). Production: ``USBMTPDeviceProbe``;
/// tests inject fixed devices ("fake IOKit match").
public protocol MTPDeviceProbing: Sendable {
    func mtpDevices() -> [MTPDevice]
}
