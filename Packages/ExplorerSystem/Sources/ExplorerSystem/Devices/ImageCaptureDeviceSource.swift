import ExplorerCore
import Foundation
import ImageCaptureCore
import IOKit
import IOKit.usb

/// ImageCaptureCore cameras and phones (DEV-028, DEV-029, PANE-014).
///
/// ImageCaptureCore objects live on the main thread: the browser is created and driven there
/// and its delegate callbacks, which the framework delivers on the main thread, are forwarded
/// with `DispatchQueue.main.async`, so a callback from another thread can never trap an actor
/// check. Only Sendable values (``CaptureDevice``, ``CaptureItem``) leave this class.
@MainActor
public final class ImageCaptureDeviceSource: NSObject, CaptureDeviceSource {
    private var browser: ICDeviceBrowser?
    private var devices: [String: ICCameraDevice] = [:]
    private var readyDevices: Set<String> = []
    private var readyWaiters: [String: [CheckedContinuation<Void, any Error>]] = [:]
    private let hub = DeviceEventHub<CaptureDeviceEvent>()

    /// How long a content catalog may take.
    public static let catalogTimeout: Duration = .seconds(60)

    /// Creates the source; ``start()`` begins browsing.
    public override init() {
        super.init()
    }

    public nonisolated func events() -> AsyncStream<CaptureDeviceEvent> { hub.subscribe() }

    public func start() async {
        guard browser == nil else { return }
        let browser = ICDeviceBrowser()
        browser.delegate = self
        // Cameras (phones are cameras for ImageCaptureCore), local and remote.
        let mask = ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue | ICDeviceLocationTypeMask.remote.rawValue
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: mask) ?? .camera
        browser.start()
        self.browser = browser
    }

    public func stop() async {
        browser?.stop()
        browser?.delegate = nil
        browser = nil
        for device in devices.values where device.hasOpenSession {
            device.requestCloseSession(options: nil) { @Sendable _ in }
        }
        devices.removeAll()
        readyDevices.removeAll()
    }

    // MARK: Records

    private static func record(_ device: ICCameraDevice, ready: Bool) -> CaptureDevice {
        let vendor = Int(device.usbVendorID)
        return CaptureDevice(
            id: DeviceID(rawValue: device.uuidString ?? device.name ?? UUID().uuidString), name: device.name ?? "",
            kind: CaptureDevice.kind(productKind: device.productKind, systemSymbolName: device.systemSymbolName, usbVendorID: vendor),
            needsTrust: device.isAccessRestrictedAppleDevice, isReady: ready, usbVendorID: vendor == 0 ? nil : vendor,
            autolaunchApplication: device.autolaunchApplicationPath.map { URL(fileURLWithPath: $0) }
        )
    }

    private static func item(_ item: ICCameraItem, folder: String) -> CaptureItem {
        let name = item.name ?? ""
        let file = item as? ICCameraFile
        return CaptureItem(path: CaptureItem.path(folder, name), name: name, isFolder: item is ICCameraFolder,
                           size: file.map { Int64($0.fileSize) }, creationDate: item.creationDate, modificationDate: item.modificationDate,
                           contentType: item.uti, pixelWidth: file.map(\.width), pixelHeight: file.map(\.height))
    }

    // MARK: Delegate forwarding

    fileprivate func add(_ device: ICDevice) {
        guard let camera = device as? ICCameraDevice else { return }
        let record = Self.record(camera, ready: false)
        devices[record.id.rawValue] = camera
        camera.delegate = self
        hub.publish(.added(record))
    }

    fileprivate func remove(_ device: ICDevice) {
        guard let key = devices.first(where: { $0.value === device })?.key else { return }
        devices.removeValue(forKey: key)
        readyDevices.remove(key)
        failWaiters(key, ExplorerError(.deviceGone, itemName: device.name))
        hub.publish(.removed(DeviceID(rawValue: key)))
    }

    fileprivate func changed(_ device: ICDevice) {
        guard let camera = device as? ICCameraDevice, let key = devices.first(where: { $0.value === camera })?.key else { return }
        hub.publish(.changed(Self.record(camera, ready: readyDevices.contains(key))))
    }

    fileprivate func contentsChanged(_ device: ICDevice) {
        guard let key = devices.first(where: { $0.value === device })?.key else { return }
        hub.publish(.contentsChanged(DeviceID(rawValue: key)))
    }

    fileprivate func becameReady(_ device: ICDevice) {
        guard let camera = device as? ICCameraDevice, let key = devices.first(where: { $0.value === camera })?.key else { return }
        readyDevices.insert(key)
        for waiter in readyWaiters.removeValue(forKey: key) ?? [] { waiter.resume() }
        hub.publish(.changed(Self.record(camera, ready: true)))
    }

    fileprivate func sessionFailed(_ device: ICDevice, error: (any Error)?) {
        guard let key = devices.first(where: { $0.value === device })?.key else { return }
        failWaiters(key, error.map { ExplorerError($0) } ?? ExplorerError(.deviceNotReady, itemName: device.name))
    }

    private func failWaiters(_ key: String, _ error: ExplorerError) {
        for waiter in readyWaiters.removeValue(forKey: key) ?? [] { waiter.resume(throwing: error) }
    }

    // MARK: Sessions

    private func camera(_ id: DeviceID) throws -> ICCameraDevice {
        guard let camera = devices[id.rawValue] else { throw ExplorerError(.deviceGone, itemName: id.rawValue) }
        return camera
    }

    /// Opens a session and waits for the complete content catalog.
    private func readyCamera(_ id: DeviceID) async throws -> ICCameraDevice {
        let camera = try camera(id)
        if readyDevices.contains(id.rawValue) { return camera }
        if !camera.hasOpenSession {
            camera.requestOpenSession(options: nil) { @Sendable error in
                guard let error else { return }
                let failure = ExplorerError(error)
                DispatchQueue.main.async { MainActor.assumeIsolated { self.failWaiters(id.rawValue, failure) } }
            }
        }
        let key = id.rawValue
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.catalogTimeout)
            guard let self, !self.readyDevices.contains(key) else { return }
            self.failWaiters(key, ExplorerError(.timeout, itemName: key))
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            readyWaiters[key, default: []].append(continuation)
        }
        return camera
    }

    private func items(in camera: ICCameraDevice, folder: String) throws -> [ICCameraItem] {
        var items = camera.contents ?? []
        for part in folder.split(separator: "/") {
            guard let next = items.first(where: { $0.name == String(part) }) as? ICCameraFolder else {
                throw ExplorerError(.notFound, itemName: folder)
            }
            items = next.contents ?? []
        }
        return items
    }

    private func file(in camera: ICCameraDevice, path: String) throws -> ICCameraFile {
        let folder = path.split(separator: "/").dropLast().joined(separator: "/")
        let name = path.split(separator: "/").last.map(String.init) ?? path
        guard let file = try items(in: camera, folder: folder).first(where: { $0.name == name }) as? ICCameraFile else {
            throw ExplorerError(.notFound, itemName: name)
        }
        return file
    }

    // MARK: CaptureDeviceSource

    public func contents(of device: DeviceID, folder: String) async throws -> [CaptureItem] {
        let camera = try await readyCamera(device)
        return try items(in: camera, folder: folder).map { Self.item($0, folder: folder) }
    }

    public func thumbnail(of device: DeviceID, path: String, maximumPixelSize: Int) async throws -> Data? {
        let camera = try await readyCamera(device)
        let file = try file(in: camera, path: path)
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data?, any Error>) in
            file.requestThumbnailData(options: [.imageSourceThumbnailMaxPixelSize: maximumPixelSize]) { @Sendable data, error in
                if let error { continuation.resume(throwing: ExplorerError(error)) } else { continuation.resume(returning: data) }
            }
        }
    }

    public func download(from device: DeviceID, path: String, to folder: URL, fileName: String?, overwrite: Bool) async throws -> URL {
        let camera = try await readyCamera(device)
        let file = try file(in: camera, path: path)
        var options: [ICDownloadOption: Any] = [.downloadsDirectoryURL: folder, .overwrite: overwrite]
        if let fileName { options[.saveAsFilename] = fileName }
        let fallbackName = fileName ?? file.name ?? (path as NSString).lastPathComponent
        let name: String = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, any Error>) in
            _ = file.requestDownload(options: options) { @Sendable name, error in
                if let error { continuation.resume(throwing: ExplorerError(error)) } else { continuation.resume(returning: name ?? fallbackName) }
            }
        }
        return folder.appendingPathComponent(name, isDirectory: false) // posix-name: the file name Image Capture saved
    }

    public func delete(from device: DeviceID, paths: [String]) async throws -> [String] {
        let camera = try await readyCamera(device)
        var files: [ICCameraItem] = []
        var missing: [String] = []
        for path in paths {
            if let file = try? file(in: camera, path: path) { files.append(file) } else { missing.append(path) }
        }
        guard !files.isEmpty else { return missing }
        let failedNames: [String] = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[String], any Error>) in
            _ = camera.requestDeleteFiles(files, deleteFailed: { @Sendable _ in }, completion: { @Sendable result, error in
                let failed = (result[.failed] ?? []).compactMap(\.name)
                if let error, failed.isEmpty { continuation.resume(throwing: ExplorerError(error)) } else { continuation.resume(returning: failed) }
            })
        }
        return missing + paths.filter { path in failedNames.contains(path.split(separator: "/").last.map(String.init) ?? path) }
    }

    public func setAutolaunchApplication(_ application: URL?, for device: DeviceID) async {
        guard let camera = devices[device.rawValue] else { return }
        camera.autolaunchApplicationPath = application?.path
        hub.publish(.changed(Self.record(camera, ready: readyDevices.contains(device.rawValue))))
    }
}

extension ImageCaptureDeviceSource: ICDeviceBrowserDelegate, ICCameraDeviceDelegate {
    // The framework calls these on the main thread; they hop explicitly so that a call from
    // elsewhere is still safe.
    private nonisolated func onMain(_ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { work() } }
    }

    public nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        nonisolated(unsafe) let device = device
        onMain { self.add(device) }
    }

    public nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        nonisolated(unsafe) let device = device
        onMain { self.remove(device) }
    }

    public nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, deviceDidChangeName device: ICDevice) {
        nonisolated(unsafe) let device = device
        onMain { self.changed(device) }
    }

    public nonisolated func didRemove(_ device: ICDevice) {
        nonisolated(unsafe) let device = device
        onMain { self.remove(device) }
    }

    public nonisolated func device(_ device: ICDevice, didOpenSessionWithError error: (any Error)?) {
        guard let error else { return }
        nonisolated(unsafe) let device = device
        let failure = ExplorerError(error)
        onMain { self.sessionFailed(device, error: failure) }
    }

    public nonisolated func device(_ device: ICDevice, didCloseSessionWithError error: (any Error)?) {}

    public nonisolated func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        nonisolated(unsafe) let device = device
        onMain { self.becameReady(device) }
    }

    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {
        nonisolated(unsafe) let camera = camera
        onMain { self.contentsChanged(camera) }
    }

    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {
        nonisolated(unsafe) let camera = camera
        onMain { self.contentsChanged(camera) }
    }

    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {
        nonisolated(unsafe) let camera = camera
        onMain { self.contentsChanged(camera) }
    }

    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem,
                                         error: (any Error)?) {}

    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem,
                                         error: (any Error)?) {}

    public nonisolated func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}

    public nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}

    public nonisolated func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {
        nonisolated(unsafe) let device = device
        onMain { self.changed(device) }
    }

    public nonisolated func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {
        nonisolated(unsafe) let device = device
        onMain { self.changed(device) }
    }
}

/// Android phones in MTP mode from the IOKit USB registry (DEV-030): an `IOUSBHostDevice` of a
/// known Android vendor with an interface named "MTP" (or a vendor-specific interface with the
/// MTP interface string).
public struct USBMTPDeviceProbe: MTPDeviceProbing {
    public init() {}

    public func mtpDevices() -> [MTPDevice] {
        guard let matching = IOServiceMatching("IOUSBHostDevice") else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [MTPDevice] = []
        while case let device = IOIteratorNext(iterator), device != IO_OBJECT_NULL {
            defer { IOObjectRelease(device) }
            let vendor = Self.intProperty(device, "idVendor") ?? 0
            guard AndroidVendors.isAndroid(vendorID: vendor) else { continue }
            let product = Self.intProperty(device, "idProduct") ?? 0
            let name = Self.stringProperty(device, "USB Product Name") ?? Self.stringProperty(device, "kUSBProductString") ?? ""
            guard Self.interfaceNames(device).contains(where: { $0.uppercased().contains("MTP") }) else { continue }
            let location = Self.intProperty(device, "locationID") ?? 0
            result.append(MTPDevice(id: String(format: "%08x", location), name: name, vendorID: vendor, productID: product))
        }
        return result
    }

    private static func intProperty(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        (IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue
    }

    private static func stringProperty(_ entry: io_registry_entry_t, _ key: String) -> String? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
    }

    /// The interface strings of the device's interfaces.
    private static func interfaceNames(_ device: io_registry_entry_t) -> [String] {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(device, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var names: [String] = []
        while case let child = IOIteratorNext(iterator), child != IO_OBJECT_NULL {
            if let name = stringProperty(child, "kUSBString") ?? stringProperty(child, "USB Interface Name") { names.append(name) }
            IOObjectRelease(child)
        }
        return names
    }
}
