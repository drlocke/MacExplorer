import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import MacExplorer

/// A camera's photos without ImageCaptureCore.
nonisolated final class FakePhotoSource: VirtualFileSource {
    let name: String
    private let photos: [String: Data]

    init(name: String, photos: [String: Data]) {
        self.name = name
        self.photos = photos
    }

    func items() async throws -> [VirtualSourceItem] {
        photos.keys.sorted().map { VirtualSourceItem(id: $0, name: $0, size: Int64(photos[$0]?.count ?? 0), dateCreated: Date(timeIntervalSinceReferenceDate: 800_000_000)) }
    }

    func contents(of item: VirtualSourceItem) -> AsyncThrowingStream<Data, any Error> {
        let data = photos[item.name] ?? Data()
        return AsyncThrowingStream { continuation in
            continuation.yield(data)
            continuation.finish()
        }
    }

    func delete(_ item: VirtualSourceItem) async throws {}
}

extension AppE2E {
    /// Add Phone Photos… (PANE-064): the three choices; the import and the Continuity Camera
    /// photo go to `~/Pictures/Imported`.
    @Suite(.timeLimit(.minutes(2))) struct PhonePhotosE2ETests {
        @Test func theSheetOffersThreeChoicesInBothLanguages() {
            let english = LocalizationOverride.withLanguage("en") { AppCommandPanels.phonePhotosContent() }
            #expect(english.title == "Add Phone Photos")
            #expect(english.choices.map(\.title) == ["Show the Photos Library (iCloud Photos)", "Import from a Connected iPhone or Camera", "Take Photo with iPhone"])
            let german = LocalizationOverride.withLanguage("de") { AppCommandPanels.phonePhotosContent() }
            #expect(german.title == "Telefonfotos hinzufügen")
            #expect(german.choices.map(\.title).last == "Foto mit dem iPhone aufnehmen")
            #expect(german.choices.allSatisfy { $0.detail?.isEmpty == false })
        }

        @Test func aConnectedCameraIsImportedIntoPicturesImported() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let browser = try #require(fixture.app.services.locations.devices as? FakeDeviceBrowser)
            browser.setDevices([CaptureDevice(id: DeviceID(rawValue: "camera-1"), name: "Travel Camera", kind: .camera, isReady: true)])
            let window = try await fixture.openWindow(at: fixture.home)
            try await eventuallyOnMain(timeout: .seconds(5), "the camera is connected") { fixture.app.devices.devices.count == 1 }
            var services = AppCommandPanels.PhonePhotosServices.live(fixture.environment)
            let source = FakePhotoSource(name: "Travel Camera", photos: ["IMG_0001.JPG": Data(repeating: 1, count: 2048), "IMG_0002.MOV": Data(repeating: 2, count: 4096)])
            services.importSource = { _, _ in source }
            await AppCommandPanels.perform(.connectedDevice, app: fixture.app, windowID: window.id, services: services)
            let imported = AppCommandPanels.importedPhotosFolder(home: fixture.home)
            #expect(imported.path.hasSuffix("/Pictures/Imported"))
            try await fixture.waitForOperations()
            #expect(fixture.namesOnDisk(in: imported) == ["IMG_0001.JPG", "IMG_0002.MOV"])
            #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Imported", "the folder opens")
        }

        @Test func withoutADeviceThisMacShowsWhereItAppears() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            await AppCommandPanels.perform(.connectedDevice, app: fixture.app, windowID: window.id, services: AppCommandPanels.PhonePhotosServices.live(fixture.environment))
            #expect(window.activeTab?.location == .thisMac)
            #expect(fixture.app.feedback.message(for: window.id)?.text == loc("phonePhotos.noDevice"))
        }

        @Test func takePhotoOpensImportedAndShowsContinuityCamera() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            let services = AppCommandPanels.PhonePhotosServices.live(fixture.environment)
            let before = fixture.popper.menus.count
            await AppCommandPanels.perform(.takePhoto, app: fixture.app, windowID: window.id, services: services)
            let imported = AppCommandPanels.importedPhotosFolder(home: fixture.home)
            #expect(FileManager.default.fileExists(atPath: imported.path))
            #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Imported")
            try await eventuallyOnMain(timeout: .seconds(5), "the Continuity Camera menu is shown") { fixture.popper.menus.count == before + 1 }
            let menu = try #require(fixture.popper.menus.last)
            #expect(menu.items.contains { $0.identifier == NSMenuItem.importFromDeviceIdentifier }, "AppKit fills this item with Take Photo")
        }
    }
}
