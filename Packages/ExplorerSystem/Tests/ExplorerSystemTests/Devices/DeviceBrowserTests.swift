import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerSystem

/// A fake ImageCaptureCore source ("fake ICC", DEV-028).
final class DeviceFakeCaptureSource: CaptureDeviceSource, @unchecked Sendable {
    private let lock = NSLock()
    private let hub = DeviceEventHub<CaptureDeviceEvent>()
    private var items: [DeviceID: [String: [CaptureItem]]] = [:]
    private var files: [DeviceID: [String: Data]] = [:]
    private var deleteFailures: Set<String> = []
    private var started = 0
    private var stopped = 0
    private var autolaunch: [DeviceID: URL?] = [:]
    private var log: [String] = []

    func emit(_ event: CaptureDeviceEvent) { hub.publish(event) }
    var subscriberCount: Int { hub.subscriberCount }
    var startCount: Int { lock.withLock { started } }
    var stopCount: Int { lock.withLock { stopped } }
    var calls: [String] { lock.withLock { log } }
    func autolaunchApplication(of device: DeviceID) -> URL?? { lock.withLock { autolaunch[device] } }

    func add(_ item: CaptureItem, data: Data = Data(), to device: DeviceID) {
        lock.withLock {
            items[device, default: [:]][item.parentPath, default: []].append(item)
            if !item.isFolder { files[device, default: [:]][item.path] = data }
        }
    }

    func failDeleting(_ path: String) { lock.withLock { _ = deleteFailures.insert(path) } }

    func events() -> AsyncStream<CaptureDeviceEvent> { hub.subscribe() }
    func start() async { lock.withLock { started += 1 } }
    func stop() async { lock.withLock { stopped += 1 } }

    func contents(of device: DeviceID, folder: String) async throws -> [CaptureItem] {
        try lock.withLock {
            log.append("contents \(folder)")
            guard let tree = items[device] else { throw ExplorerError(.deviceGone) }
            return tree[folder] ?? []
        }
    }

    func thumbnail(of device: DeviceID, path: String, maximumPixelSize: Int) async throws -> Data? {
        lock.withLock {
            log.append("thumbnail \(path) \(maximumPixelSize)")
            return Data([0xFF, 0xD8])
        }
    }

    func download(from device: DeviceID, path: String, to folder: URL, fileName: String?, overwrite: Bool) async throws -> URL {
        let data = try lock.withLock { () -> Data in
            log.append("download \(path)")
            guard let data = files[device]?[path] else { throw ExplorerError(.notFound, itemName: path) }
            return data
        }
        let target = folder.appendingPathComponent(fileName ?? (path as NSString).lastPathComponent)
        try data.write(to: target)
        return target
    }

    func delete(from device: DeviceID, paths: [String]) async throws -> [String] {
        lock.withLock {
            log.append("delete \(paths.joined(separator: ","))")
            return paths.filter { deleteFailures.contains($0) }
        }
    }

    func setAutolaunchApplication(_ application: URL?, for device: DeviceID) async {
        lock.withLock { autolaunch[device] = .some(application) }
    }
}

/// A fixed IOKit match for MTP phones ("fake IOKit match", DEV-030).
final class DeviceFakeMTPProbe: MTPDeviceProbing, @unchecked Sendable {
    private let lock = NSLock()
    private var devices: [MTPDevice]

    init(_ devices: [MTPDevice] = []) {
        self.devices = devices
    }

    func set(_ devices: [MTPDevice]) { lock.withLock { self.devices = devices } }
    func mtpDevices() -> [MTPDevice] { lock.withLock { devices } }
}

/// DEV-028 … DEV-031, PANE-014: cameras and phones as read-only devices.
@Suite(.timeLimit(.minutes(3)))
struct DeviceBrowserTests {
    static let iPhoneID = DeviceID(rawValue: "00008110-001A")
    static let iPhone = CaptureDevice(id: iPhoneID, name: "Alex’s iPhone", kind: .iPhone, isReady: true, usbVendorID: 0x05AC)
    static let camera = CaptureDevice(id: DeviceID(rawValue: "cam"), name: "", kind: .camera)

    struct Harness {
        let source = DeviceFakeCaptureSource()
        let mtp = DeviceFakeMTPProbe()
        let browser: DeviceBrowser

        init() {
            browser = DeviceBrowser(source: source, mtpProbe: mtp)
        }

        func started() async throws {
            await browser.start()
            try await eventually { source.subscriberCount > 0 }
        }
    }

    @Test func devicesAppearAndDisappearLive() async throws {
        let harness = Harness()
        let events = DeviceStreamCollector(harness.browser.events())
        try await harness.started()
        #expect(harness.source.startCount == 1)
        harness.source.emit(.added(Self.iPhone))
        harness.source.emit(.added(Self.camera))
        try await eventually { await harness.browser.connectedDevices.count == 2 }
        #expect(await harness.browser.connectedDevices.map(\.id) == [Self.iPhoneID, Self.camera.id], "connection order")
        try await eventually { events.elements.contains(.connected(Self.iPhone)) && events.elements.contains(.connected(Self.camera)) }
        var renamed = Self.iPhone
        renamed.name = "Work iPhone"
        harness.source.emit(.changed(renamed))
        try await eventually { await harness.browser.device(Self.iPhoneID)?.name == "Work iPhone" }
        harness.source.emit(.changed(CaptureDevice(id: DeviceID(rawValue: "unknown"), name: "X", kind: .camera)))
        harness.source.emit(.removed(Self.camera.id))
        try await eventually { await harness.browser.connectedDevices.count == 1 }
        try await eventually { events.elements.contains(.disconnected(Self.camera.id)) }
        harness.source.emit(.contentsChanged(Self.iPhoneID))
        try await eventually { events.elements.contains(.contentsChanged(Self.iPhoneID)) }
        let connectedCount = events.elements.filter { if case .connected = $0 { true } else { false } }.count
        harness.source.emit(.added(renamed))
        try await Task.sleep(for: .milliseconds(30))
        #expect(events.elements.filter { if case .connected = $0 { true } else { false } }.count == connectedCount,
                "a device that is already known is not connected again")
        await harness.browser.stop()
        #expect(harness.source.stopCount == 1)
        #expect(await harness.browser.connectedDevices.isEmpty)
        await harness.browser.start()
        #expect(harness.source.startCount == 2)
    }

    @Test func foldersAreListedFoldersFirstInNaturalOrder() async throws {
        let harness = Harness()
        try await harness.started()
        harness.source.emit(.added(Self.iPhone))
        try await eventually { await harness.browser.device(Self.iPhoneID) != nil }
        harness.source.add(CaptureItem(path: "DCIM", name: "DCIM", isFolder: true), to: Self.iPhoneID)
        for name in ["IMG_10.JPG", "IMG_9.JPG", "101APPLE", "100APPLE"] {
            let isFolder = !name.hasSuffix(".JPG")
            harness.source.add(CaptureItem(path: "DCIM/" + name, name: name, isFolder: isFolder, size: isFolder ? nil : 3), to: Self.iPhoneID)
        }
        let root = try await harness.browser.contents(of: Self.iPhoneID)
        #expect(root.map(\.name) == ["DCIM"])
        let dcim = try await harness.browser.contents(of: Self.iPhoneID, innerPath: "/DCIM/")
        #expect(dcim.map(\.name) == ["100APPLE", "101APPLE", "IMG_9.JPG", "IMG_10.JPG"])
        #expect(harness.source.calls.contains("contents DCIM"), "inner paths are normalized")
        await #expect(throws: ExplorerError.self) { _ = try await harness.browser.contents(of: DeviceID(rawValue: "gone")) }
        let thumbnail = try await harness.browser.thumbnail(of: Self.iPhoneID, path: "DCIM/IMG_9.JPG")
        #expect(thumbnail == Data([0xFF, 0xD8]))
        #expect(harness.source.calls.contains("thumbnail DCIM/IMG_9.JPG 256"))
    }

    @Test func copyingOutProducesTheOriginalFile() async throws {
        let directory = try TemporaryDirectory()
        let harness = Harness()
        try await harness.started()
        harness.source.emit(.added(Self.iPhone))
        let original = Data((0..<2_000).map { UInt8($0 % 251) })
        harness.source.add(CaptureItem(path: "DCIM/100APPLE/IMG_0001.HEIC", name: "IMG_0001.HEIC", isFolder: false, size: 2_000), data: original,
                           to: Self.iPhoneID)
        let copied = try await harness.browser.download("DCIM/100APPLE/IMG_0001.HEIC", from: Self.iPhoneID, to: directory.url("Out/Sub"))
        #expect(copied.path == directory.url("Out/Sub/IMG_0001.HEIC").path)
        #expect(try Data(contentsOf: copied) == original, "the original bytes")
    }

    @Test func importSkipsItemsImportedBefore() async throws {
        let directory = try TemporaryDirectory()
        let harness = Harness()
        try await harness.started()
        harness.source.emit(.added(Self.iPhone))
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let first = CaptureItem(path: "DCIM/A.JPG", name: "A.JPG", isFolder: false, size: 4, modificationDate: date)
        let second = CaptureItem(path: "DCIM/B.JPG", name: "B.JPG", isFolder: false, size: 4, modificationDate: date)
        let changed = CaptureItem(path: "DCIM/C.JPG", name: "C.JPG", isFolder: false, size: 4, modificationDate: date)
        let missing = CaptureItem(path: "DCIM/D.JPG", name: "D.JPG", isFolder: false, size: 4)
        harness.source.add(first, data: Data("aaaa".utf8), to: Self.iPhoneID)
        harness.source.add(second, data: Data("bbbb".utf8), to: Self.iPhoneID)
        harness.source.add(changed, data: Data("cccc".utf8), to: Self.iPhoneID)
        try directory.createFile("A.JPG", contents: "aaaa", modified: date.addingTimeInterval(1))
        try directory.createFile("C.JPG", contents: "cccc", modified: date.addingTimeInterval(3_600))
        let result = await harness.browser.importItems([first, second, changed, missing, CaptureItem(path: "DCIM", name: "DCIM", isFolder: true)],
                                                       from: Self.iPhoneID, to: directory.url)
        #expect(result.skipped == ["DCIM/A.JPG"], "same name, size and date (within 2 s)")
        #expect(result.imported.map(\.lastPathComponent).sorted() == ["B.JPG", "C.JPG"])
        #expect(result.failures.keys.sorted() == ["DCIM/D.JPG"])
        #expect(DeviceBrowser.isAlreadyImported(CaptureItem(path: "x", name: "B.JPG", isFolder: false, size: 4), at: directory.url("B.JPG")),
                "without a known date name and size decide")
        #expect(!DeviceBrowser.isAlreadyImported(CaptureItem(path: "x", name: "B.JPG", isFolder: false, size: 5), at: directory.url("B.JPG")))
    }

    @Test func importRecognisesItemsWhoseNameHasASlash() async throws {
        // NAV-G001: a "/" in a device item name lands on disk as ":", so the copy imported
        // before is found under "AC:DC.JPG" (and never as a nested "AC/DC.JPG" path).
        let directory = try TemporaryDirectory()
        let harness = Harness()
        try await harness.started()
        harness.source.emit(.added(Self.iPhone))
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let item = CaptureItem(path: "DCIM/E.JPG", name: "AC/DC.JPG", isFolder: false, size: 4, modificationDate: date)
        harness.source.add(item, data: Data("aaaa".utf8), to: Self.iPhoneID)
        try directory.createFile("AC:DC.JPG", contents: "aaaa", modified: date)
        let result = await harness.browser.importItems([item], from: Self.iPhoneID, to: directory.url)
        #expect(result.skipped == ["DCIM/E.JPG"])
        #expect(result.imported.isEmpty)
    }

    @Test func deleteFromDeviceReportsFailures() async throws {
        let harness = Harness()
        try await harness.started()
        harness.source.emit(.added(Self.iPhone))
        harness.source.failDeleting("DCIM/B.JPG")
        let failed = try await harness.browser.delete(["/DCIM/A.JPG", "DCIM/B.JPG"], from: Self.iPhoneID)
        #expect(failed == ["DCIM/B.JPG"])
        #expect(harness.source.calls.contains("delete DCIM/A.JPG,DCIM/B.JPG"))
    }

    @Test func autolaunchApplication() async throws {
        let harness = Harness()
        let photos = DeviceBrowser.photosURL
        await harness.browser.setAutolaunchApplication(photos, for: Self.iPhoneID)
        #expect(harness.source.autolaunchApplication(of: Self.iPhoneID) == .some(photos))
        await harness.browser.setAutolaunchApplication(nil, for: Self.iPhoneID)
        #expect(harness.source.autolaunchApplication(of: Self.iPhoneID) == .some(nil))
        #expect(DeviceBrowser.imageCaptureURL.lastPathComponent == "Image Capture.app")
    }

    // MARK: MTP (DEV-030)

    @Test func androidPhonesInMTPModeAreReported() async throws {
        let harness = Harness()
        let pixel = MTPDevice(id: "00100000", name: "Pixel 8", vendorID: 0x18D1, productID: 0x4EE1)
        harness.mtp.set([pixel])
        let events = DeviceStreamCollector(harness.browser.events())
        try await harness.started()
        #expect(await harness.browser.mtpDevices == [pixel])
        try await eventually { events.elements.contains(.mtpDevicesChanged([pixel])) }
        harness.mtp.set([])
        await harness.browser.refreshMTPDevices()
        #expect(await harness.browser.mtpDevices.isEmpty)
        try await eventually { events.elements.contains(.mtpDevicesChanged([])) }
        let count = events.elements.count
        await harness.browser.refreshMTPDevices()
        try await Task.sleep(for: .milliseconds(20))
        #expect(events.elements.count == count, "unchanged lists are not published")
        #expect(LocalizationOverride.withLanguage("en") { MTPDevice.emptyStateText }
            == "Switch your phone to “Transfer photos (PTP)” to see its photos here, or use a file transfer app.")
        #expect(LocalizationOverride.withLanguage("de") { MTPDevice.emptyStateText }
            == "Stelle dein Telefon auf „Fotos übertragen (PTP)“ um, um seine Fotos hier zu sehen, oder verwende eine App zur Dateiübertragung.")
    }

    @Test func realUSBProbeRuns() {
        // No phone needs to be connected: the IORegistry query itself must work.
        let devices = USBMTPDeviceProbe().mtpDevices()
        #expect(devices.allSatisfy { AndroidVendors.isAndroid(vendorID: $0.vendorID) })
    }

    // MARK: Devices (DEV-028, DEV-029)

    @Test func deviceKinds() {
        #expect(CaptureDevice.kind(productKind: "iPhone", systemSymbolName: nil, usbVendorID: 0x05AC) == .iPhone)
        #expect(CaptureDevice.kind(productKind: nil, systemSymbolName: "ipad.landscape", usbVendorID: nil) == .iPad)
        #expect(CaptureDevice.kind(productKind: "Camera", systemSymbolName: nil, usbVendorID: 0x18D1) == .androidPhone)
        #expect(CaptureDevice.kind(productKind: "Phone", systemSymbolName: nil, usbVendorID: 0x1234) == .otherPhone)
        #expect(CaptureDevice.kind(productKind: "Camera", systemSymbolName: "camera", usbVendorID: 0x04A9) == .camera)
        #expect(AndroidVendors.isAndroid(vendorID: 0x04E8))
        #expect(!AndroidVendors.isAndroid(vendorID: 0x05AC))
        #expect(CaptureDeviceKind.allCases.map(\.symbolName) == ["camera", "iphone", "ipad", "smartphone", "smartphone"])
    }

    @Test func devicesAreReadOnlyAndNamed() {
        #expect(Self.iPhone.displayName == "Alex’s iPhone", "the device's own name")
        #expect(Self.iPhone.isReadOnly)
        #expect(Self.iPhone.symbolName == "iphone")
        #expect(LocalizationOverride.withLanguage("en") { Self.camera.displayName } == "Camera")
        #expect(LocalizationOverride.withLanguage("de") { Self.camera.displayName } == "Kamera")
        #expect(LocalizationOverride.withLanguage("de") { CaptureDeviceKind.androidPhone.fallbackName } == "Telefon")
        #expect(LocalizationOverride.withLanguage("en") { CaptureDeviceKind.iPad.fallbackName } == "iPad")
    }

    @Test func captureItems() {
        let item = CaptureItem(path: "DCIM/100APPLE/IMG_0001.JPG", name: "IMG_0001.JPG", isFolder: false)
        #expect(item.parentPath == "DCIM/100APPLE")
        #expect(item.utType == .jpeg)
        #expect(CaptureItem(path: "DCIM", name: "DCIM", isFolder: true).utType == .folder)
        #expect(CaptureItem(path: "x.mov", name: "x.mov", isFolder: false, contentType: "com.apple.quicktime-movie").utType == .quickTimeMovie)
        #expect(CaptureItem.path("", "DCIM") == "DCIM")
        #expect(CaptureItem.path("DCIM", "A.JPG") == "DCIM/A.JPG")
        #expect(CaptureItem(path: "DCIM", name: "DCIM", isFolder: true).parentPath == "")
    }

    @Test func texts() {
        #expect(LocalizationOverride.withLanguage("en") { DeviceBrowser.deleteFromDeviceTitle } == "Delete from Device…")
        #expect(LocalizationOverride.withLanguage("de") { DeviceBrowser.deleteFromDeviceTitle } == "Vom Gerät löschen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { DeviceBrowser.deleteConfirmation(itemName: "IMG_0001.JPG", deviceName: "Alex’s iPhone") }
            == "Delete “IMG_0001.JPG” from “Alex’s iPhone”? You can’t undo this action.")
        #expect(LocalizationOverride.withLanguage("de") { DeviceBrowser.deleteConfirmation(itemName: "A", deviceName: "B") }
            == "„A“ von „B“ löschen? Du kannst diese Aktion nicht widerrufen.")
        #expect(LocalizationOverride.withLanguage("en") { DeviceBrowser.deleteConfirmation(count: 3, deviceName: "Camera") }
            == "Delete 3 items from “Camera”? You can’t undo this action.")
        #expect(LocalizationOverride.withLanguage("de") { DeviceBrowser.deleteConfirmation(count: 1, deviceName: "Kamera") }
            == "1 Objekt von „Kamera“ löschen? Du kannst diese Aktion nicht widerrufen.")
        #expect(LocalizationOverride.withLanguage("en") { DeviceBrowser.trustHint } == "Unlock your device and tap “Trust” to see its photos.")
        #expect(LocalizationOverride.withLanguage("de") { DeviceBrowser.openImageCaptureTitle } == "Digitale Bilder öffnen")
    }
}
