import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ExplorerBrowserUI

/// DEV-028 (and the PTP criterion of DEV-030): a camera's tile carries the read-only lock, its
/// files show the device's thumbnails and drag out as file promises of the original files.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DeviceFilesTests {
    private static let photo = "IMG_0001.JPG"

    /// A small JPEG like a camera's thumbnail.
    private func jpeg(width: Int = 40, height: Int = 30) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0.4, alpha: 1)) // lint:allow test image
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// The realized view of the photo (device items have virtual identities).
    private func photoView(_ fixture: BrowserFixture) -> GridItemView? {
        guard let grid = fixture.grid, let id = grid.snapshot.items.first(where: { $0.name == Self.photo })?.id,
              let position = grid.position(of: id) else { return nil }
        return grid.view(at: position)
    }

    /// A camera with one photo whose thumbnail the device provides.
    private func openCamera() async throws -> (BrowserFixture, DeviceID) {
        let fixture = try await BrowserFixture.make()
        let device = DeviceID(rawValue: "cam-1")
        let browser = fixture.fakes.deviceBrowser
        browser.setDevices([.init(id: device, name: "EOS R6", kind: .camera, isReady: true)])
        browser.setContents([.init(path: Self.photo, name: Self.photo, isFolder: false, size: 2_000_000, contentType: UTType.jpeg.identifier,
                                   pixelWidth: 4_000, pixelHeight: 3_000)], of: device, innerPath: "")
        browser.setThumbnail(try jpeg(), of: device, path: Self.photo)
        fixture.app.devices.activate()
        try await eventuallyOnMain("the camera is connected") { fixture.app.devices.devices.contains { $0.id == device } }
        try await fixture.open(location: .device(device, innerPath: ""))
        try await eventuallyOnMain("the photo is listed") { fixture.tab.contents.snapshot.items.contains { $0.name == Self.photo } }
        try await fixture.switchLayout(.largeIcons)
        await fixture.settleGrid()
        return (fixture, device)
    }

    @Test func aCamerasTileOnThisMacHasTheReadOnlyLock() async throws {
        let fixture = try await BrowserFixture.make()
        let device = DeviceID(rawValue: "cam-1")
        fixture.fakes.deviceBrowser.setDevices([.init(id: device, name: "EOS R6", kind: .camera, isReady: true)])
        fixture.app.devices.activate()
        try await eventuallyOnMain("the camera is connected") { fixture.app.devices.devices.contains { $0.id == device } }
        try await fixture.open(location: .thisMac)
        try await eventuallyOnMain("This Mac lists the camera") {
            fixture.grid?.snapshot.items.contains { $0.name == "EOS R6" } == true && fixture.tab.resolvedView.resolution != nil
        }
        await fixture.settleGrid()
        let grid = try #require(fixture.grid)
        let id = try #require(grid.snapshot.items.first { $0.name == "EOS R6" }?.id)
        let tile = try #require(grid.position(of: id).flatMap { grid.view(at: $0) })
        #expect(tile.configuration?.item.kind == .virtual)
        #expect(tile.configuration?.item.flags.contains(.readOnly) == true)
        // The lock sits in the top-right corner of the camera symbol, like a read-only volume's.
        let lock = try #require(tile.iconView.badgePlan.badges.first { $0.kind == .readOnlyVolume })
        #expect(lock.frame.midX > tile.iconView.iconRect.midX && lock.frame.midY > tile.iconView.iconRect.midY)
        // VoiceOver hears "read-only" with the camera's name.
        let label = try #require(grid.accessibilityDescriptor(for: id)?.label)
        #expect(label.contains("EOS R6") && label.contains(ItemBadgeKind.readOnlyVolumeDescription))
        LocalizationOverride.$language.withValue("de") { #expect(ItemBadgeKind.readOnlyVolumeDescription == "schreibgeschützt") }
    }

    @Test func aCamerasPhotoShowsTheDevicesThumbnail() async throws {
        let (fixture, _) = try await openCamera()
        try await eventuallyOnMain("the device's thumbnail is shown") { photoView(fixture)?.iconView.showsThumbnail == true }
        let view = try #require(photoView(fixture))
        let image = try #require(view.iconView.displayedImage)
        // The 40 × 30 thumbnail keeps its shape (upright, scaled to the request).
        #expect(abs(CGFloat(image.width) / CGFloat(image.height) - 4.0 / 3.0) < 0.1)
        // Other virtual items have no thumbnail.
        let provider = fixture.context.imageProvider(over: fixture.environment.imageProvider)
        let hostURL = try #require(URL(string: "\(VirtualItems.scheme):host"))
        let request = ThumbnailRequest(url: hostURL, pointSize: 64, scale: 2)
        #expect(await provider.thumbnail(for: request) == .unavailable(.noThumbnail))
    }

    @Test func draggingAPhotoOutPromisesTheOriginalFile() async throws {
        let (fixture, device) = try await openCamera()
        let item = try #require(fixture.tab.contents.snapshot.items.first { $0.name == Self.photo })
        guard case .deviceFile(let id, let path)? = VirtualItems.target(of: item) else {
            Issue.record("not a device file")
            return
        }
        #expect(id == device && path == Self.photo)
        let view = try #require(photoView(fixture))
        let items = fixture.context.dragSource.draggingItems(for: [item], in: view, iconFrame: { _ in nil }, image: { _ in nil })
        #expect(items.count == 1)
        let promise = try #require(fixture.context.dragSource.lastWriters.first as? NSFilePromiseProvider)
        #expect(promise.fileType == UTType.jpeg.identifier)
        #expect(!(fixture.context.dragSource.lastWriters.first is NSURL), "never the item's virtual URL")
    }
}
