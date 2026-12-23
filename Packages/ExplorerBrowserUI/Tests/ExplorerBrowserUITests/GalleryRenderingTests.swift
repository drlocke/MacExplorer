import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import ImageIO
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import ExplorerBrowserUI

/// Thumbnails of a fixed pixel size per file name (the generator's upright output): the
/// Gallery lays rows out with the metadata's aspect ratio first and corrects it when the
/// upright thumbnail arrives.
nonisolated final class SizedThumbnailProvider: ItemImageProviding {
    /// The pixel size of a name's thumbnail (others are 4 : 3).
    let sizes: [String: CGSize]
    /// The shape of a name's thumbnail when ``sizes`` has none (`nil`: 4 : 3).
    let shape: @Sendable (String) -> CGSize?
    private let requests = Mutex(0)

    init(sizes: [String: CGSize] = [:], shape: @escaping @Sendable (String) -> CGSize? = { _ in nil }) {
        self.sizes = sizes
        self.shape = shape
    }

    /// The thumbnails requested so far.
    var thumbnailRequests: Int { requests.withLock { $0 } }

    private static func image(width: Int, height: Int) -> CGImage? {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }

    func placeholderIcon(for request: IconRequest) -> IconImage? { nil }
    func icon(for request: IconRequest) async -> IconImage? { nil }
    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? { nil }
    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome {
        requests.withLock { $0 += 1 }
        let side = request.pointSize * request.scale
        let name = request.url.lastPathComponent
        let shape = sizes[name] ?? self.shape(name) ?? CGSize(width: 4, height: 3)
        let factor = side / max(shape.width, shape.height)
        guard let image = Self.image(width: max(1, Int(shape.width * factor)), height: max(1, Int(shape.height * factor))) else {
            return .unavailable(.noThumbnail)
        }
        return .thumbnail(ThumbnailImage(cgImage: image, scale: request.scale, source: .imageIO))
    }
    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? { nil }
    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? { nil }
}

/// PANE-057 (EXIF-rotated images appear upright), PANE-060 (the scrubber at the leading edge in
/// right-to-left layouts), A11Y-G048 (the Increase Contrast focus outline) and A11Y-G122
/// (pictures speak their description). PANE-066 is ``GalleryLargeCollectionTests``.
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(3)))
@MainActor
struct GalleryRenderingTests {
    private func openGallery(_ fixture: BrowserFixture, items: [FileItem], size: NSSize = NSSize(width: 900, height: 600)) async throws -> GalleryViewController {
        fixture.serve(.gallery, items: items)
        try await fixture.open(location: .gallery, size: size, loadTimeout: .seconds(120))
        try await eventuallyOnMain(timeout: .seconds(60), "the gallery shows the items") { fixture.gallery?.items.count == items.count }
        await fixture.settle()
        return try #require(fixture.gallery)
    }

    /// The width / height of an item's frame in the grid.
    private func aspect(of id: ItemID, in gallery: GalleryViewController) -> CGFloat? {
        guard let index = gallery.items.firstIndex(where: { $0.id == id }), gallery.pageLayout.frames.indices.contains(index) else { return nil }
        let frame = gallery.pageLayout.frames[index]
        return frame.height > 0 ? frame.width / frame.height : nil
    }

    @Test func aRotatedPhotoAppearsUpright() async throws {
        let fixture = try await BrowserFixture.make()
        // The file's pixels are 4000 × 3000, its EXIF orientation turns it upright to 3000 × 4000:
        // the metadata reports the stored size, the thumbnail generator the upright image.
        let rotated = fixture.picture("rotated.jpg", taken: BrowserFixture.date(2026, 9, 2), width: 4_000, height: 3_000)
        let plain = fixture.picture("plain.jpg", taken: BrowserFixture.date(2026, 9, 1), width: 4_000, height: 3_000)
        fixture.environment.imageProvider = SizedThumbnailProvider(sizes: ["rotated.jpg": CGSize(width: 3, height: 4)])
        let gallery = try await openGallery(fixture, items: [rotated, plain])
        try await eventuallyOnMain("the upright thumbnail lays the row out again") {
            (aspect(of: rotated.id, in: gallery) ?? 0) < 1
        }
        #expect(abs((aspect(of: rotated.id, in: gallery) ?? 0) - 0.75) < 0.02)
        #expect(abs((aspect(of: plain.id, in: gallery) ?? 0) - 4.0 / 3.0) < 0.02)
        // The shown image is the upright one.
        let view = try #require(gallery.itemViews[rotated.id])
        let image = try #require(view.displayedImage)
        #expect(image.height > image.width)
    }

    @Test func theScrubberSitsAtTheLeadingEdgeInRightToLeftLayouts() async throws {
        let fixture = try await BrowserFixture.make()
        var items: [FileItem] = []
        for index in 0..<60 {
            let month = 1 + index % 6
            items.append(fixture.picture(String(format: "IMG_%04d.jpg", index), taken: BrowserFixture.date(2026, month, 1 + index % 20)))
        }
        let gallery = try await openGallery(fixture, items: items, size: NSSize(width: 700, height: 400))
        #expect(gallery.showsScrubber)
        let container = gallery.view
        // Left to right: the trailing (right) edge.
        #expect(abs(gallery.scrubber.frame.maxX - (container.bounds.width - 2)) < 1)
        container.userInterfaceLayoutDirection = .rightToLeft
        container.needsLayout = true
        container.layoutSubtreeIfNeeded()
        // Right to left: the leading edge is the left one.
        #expect(abs(gallery.scrubber.frame.minX - 2) < 1)
        container.userInterfaceLayoutDirection = .leftToRight
    }

    // MARK: A11Y-G048

    @Test func theFocusedThumbnailGetsTheContrastOutlineWithIncreaseContrast() async throws {
        let fixture = try await BrowserFixture.make()
        let items = (0..<6).map { fixture.picture("IMG_\($0).jpg", taken: BrowserFixture.date(2026, 9, 1 + $0)) }
        let gallery = try await openGallery(fixture, items: items)
        fixture.hostWindow?.makeFirstResponder(gallery.documentView)
        fixture.press(GridKey.right, in: gallery.documentView)
        let focused = try #require(fixture.tab.selection.focusedID)
        let view = try #require(gallery.itemViews[focused])
        #expect(view.showsFocus)
        #expect(!view.showsContrastOutline)
        fixture.accessibilitySource.change { $0.increaseContrast = true }
        await fixture.settle()
        gallery.refreshStates()
        #expect(view.showsFocus)
        #expect(view.showsContrastOutline)
        // A thumbnail without keyboard focus has neither.
        let other = try #require(gallery.itemViews.first { $0.key != focused }?.value)
        #expect(!other.showsFocus && !other.showsContrastOutline)
    }

    // MARK: A11Y-G122

    /// Writes a small JPEG with an IPTC caption to `path` (inside the fixture's temporary folder).
    private func writeCaptionedJPEG(to path: String, caption: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let context = try #require(CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(URL(filePath: path) as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        let properties: [CFString: Any] = [kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCaptionAbstract: caption]]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
    }

    @Test func picturesSpeakTheirEmbeddedDescription() async throws {
        let fixture = try await BrowserFixture.make()
        let path = fixture.home + "/Pictures/beach.jpg"
        try writeCaptionedJPEG(to: path, caption: "Two people on a beach at sunset")
        let picture = fixture.picture("beach.jpg", taken: BrowserFixture.date(2026, 9, 2), width: 8, height: 6)
        let plain = fixture.picture("plain.jpg", taken: BrowserFixture.date(2026, 9, 1), width: 8, height: 6)
        fixture.environment.imageProvider = SizedThumbnailProvider()
        let gallery = try await openGallery(fixture, items: [picture, plain])
        try await eventuallyOnMain("the description is read") { gallery.imageDescription(of: picture.id) != nil }
        let english = LocalizationOverride.$language.withValue("en") { gallery.accessibilityLabel(of: picture) }
        #expect(english.hasPrefix("Photo, beach.jpg, “Two people on a beach at sunset”"))
        let german = LocalizationOverride.$language.withValue("de") { gallery.accessibilityLabel(of: picture) }
        #expect(german.contains(", „Two people on a beach at sunset“"))
        // A picture without a description keeps the plain label.
        await fixture.settle()
        #expect(gallery.imageDescription(of: plain.id) == nil)
        #expect(!LocalizationOverride.$language.withValue("en") { gallery.accessibilityLabel(of: plain) }.contains("“"))
    }

    /// DEV-067: a picture that is only in the cloud is not downloaded to read its description.
    @Test func cloudOnlyPicturesAreNotReadForTheirDescription() async throws {
        let fixture = try await BrowserFixture.make()
        try writeCaptionedJPEG(to: fixture.home + "/Pictures/beach.jpg", caption: "Two people on a beach at sunset")
        try writeCaptionedJPEG(to: fixture.home + "/Pictures/cloud.jpg", caption: "A cloud")
        let local = fixture.picture("beach.jpg", taken: BrowserFixture.date(2026, 9, 2), width: 8, height: 6)
        var cloudOnly = fixture.picture("cloud.jpg", taken: BrowserFixture.date(2026, 9, 1), width: 8, height: 6)
        cloudOnly.flags.insert(.dataless)
        fixture.environment.imageProvider = SizedThumbnailProvider()
        let gallery = try await openGallery(fixture, items: [local, cloudOnly])
        // The descriptions are read one after the other: the cloud-only one would be there first.
        gallery.requestImageDescription(of: cloudOnly)
        gallery.requestImageDescription(of: local)
        try await eventuallyOnMain("the local description is read") { gallery.imageDescription(of: local.id) != nil }
        await fixture.settle()
        #expect(gallery.imageDescription(of: cloudOnly.id) == nil)
    }
}

/// PANE-066: scrolling a large Gallery keeps the main thread's blocks short and the decoded
/// thumbnails bounded. Its own suite with a long time limit: the 100 000-item fixture of the
/// Performance test plan takes minutes to build in Debug. It runs alone among the gated suites,
/// because its stall monitor measures everything the main actor runs.
@Suite(.serialized, .exclusive, .timeLimit(.minutes(10)), .tags(.performance))
@MainActor
struct GalleryLargeCollectionTests {
    private func openGallery(_ fixture: BrowserFixture, items: [FileItem], size: NSSize = NSSize(width: 900, height: 600)) async throws -> GalleryViewController {
        fixture.serve(.gallery, items: items)
        try await fixture.open(location: .gallery, size: size, loadTimeout: .seconds(300))
        try await eventuallyOnMain(timeout: .seconds(300), "the gallery shows the items") { fixture.gallery?.items.count == items.count }
        await fixture.settle()
        return try #require(fixture.gallery)
    }

    /// The size of the large fixture: 10 000 by default (the Model's Debug listing of 100 000
    /// fake items starves suites running in parallel), 100 000 with
    /// `MACEXPLORER_LARGE_UI_FIXTURES=1` (the Performance test plan; one to three minutes in Debug).
    private static let count = ProcessInfo.processInfo.environment["MACEXPLORER_LARGE_UI_FIXTURES"] == nil ? 10_000 : 100_000

    /// Every third picture is a portrait (or EXIF-rotated) photo whose metadata says 4000 × 3000:
    /// its upright thumbnail is 3 : 4, so the Gallery lays its rows out again while scrolling.
    private nonisolated static func isPortrait(_ name: String) -> Bool {
        guard let digits = Int(name.dropFirst(4).prefix(6)) else { return false }
        return digits % 3 == 1
    }

    /// The longest main-thread block while scrolling 40 steps through the grid, with the
    /// thumbnails that arrive meanwhile (the relayouts of corrected aspect ratios, the headers and
    /// the scrubber), stays within the §4.9 budget of 50 ms (Debug × 2, × MACEXPLORER_PERF_TOLERANCE);
    /// the decoded thumbnails stay bounded.
    @Test func scrollingALargeGalleryBlocksBrieflyAndKeepsFewThumbnails() async throws {
        let fixture = try await BrowserFixture.make()
        let start = BrowserFixture.date(2026, 9, 1)
        var items: [FileItem] = []
        items.reserveCapacity(Self.count)
        for index in 0..<Self.count {
            let url = URL(filePath: fixture.home + "/Pictures/" + String(format: "IMG_%06d.jpg", index))
            let taken = start.addingTimeInterval(-Double(index) * 3_600)
            items.append(FileItem(url: url, kind: .file, contentType: .jpeg, typeDescription: "JPEG image", size: 2_000_000, dateCreated: taken,
                                  dateModified: taken, extra: [.dimensions: .dimensions(width: 4_000, height: 3_000),
                                                               .dateTaken: .date(taken)]))
        }
        let provider = SizedThumbnailProvider { name in Self.isPortrait(name) ? CGSize(width: 3, height: 4) : nil }
        fixture.environment.imageProvider = provider
        let gallery = try await openGallery(fixture, items: items)
        let height = gallery.documentView.frame.height
        // One step out and back first: what the process does once (the first thumbnails and
        // header views, system frameworks loading) is not the scrolling being measured.
        for origin in [height / 80, 0] {
            gallery.scroll(to: NSPoint(x: 0, y: origin))
            gallery.syncViews()
            await fixture.settle()
            try? await Task.sleep(for: .milliseconds(50))
            await fixture.settle()
        }
        let relayoutsBefore = gallery.aspectRelayoutCount
        let monitor = MainActorStallMonitor()
        // Without a sleep between its turns the ticker measures how long the main actor's queue
        // keeps it waiting (a sleeping ticker of a background test process wakes up late).
        monitor.start(pause: nil)
        var largestFootprint = 0
        for step in 1...40 {
            gallery.scroll(to: NSPoint(x: 0, y: height * Double(step) / 40))
            gallery.syncViews()
            // The thumbnails of the new position arrive, and their aspect ratios lay rows out again.
            await fixture.settle()
            try? await Task.sleep(for: .milliseconds(20))
            await fixture.settle()
            // The decoded thumbnails the realized views hold.
            let bytes = gallery.itemViews.values.compactMap(\.displayedImage).reduce(0) { $0 + $1.bytesPerRow * $1.height }
            largestFootprint = max(largestFootprint, bytes)
        }
        let longest = await monitor.stop()
        let budget = TestBudget.scaled(.milliseconds(50))
        #expect(longest <= budget, "longest main-thread block \(TestBudget.milliseconds(longest)) ms (budget \(TestBudget.milliseconds(budget)) ms, \(Self.count) items)")
        // The portrait thumbnails corrected the metadata's 4 : 3 and laid rows out again while scrolling.
        #expect(gallery.aspectRelayoutCount > relayoutsBefore, "the measured aspect ratios laid the grid out again")
        let portrait = try #require(gallery.itemViews.keys.first { Self.isPortrait(URL(filePath: $0.rawValue).lastPathComponent) && gallery.measuredAspectRatios[$0] != nil })
        let index = try #require(gallery.items.firstIndex { $0.id == portrait })
        let frame = gallery.pageLayout.frames[index]
        #expect(frame.width < frame.height, "a portrait photo is laid out upright: \(frame)")
        #expect(largestFootprint <= 256 * 1_024 * 1_024, "thumbnail footprint \(largestFootprint) bytes")
        // Only the area around the viewport is realized, whatever the collection's size.
        #expect(gallery.itemViews.count < 400)
        #expect(provider.thumbnailRequests > 0)
    }
}
