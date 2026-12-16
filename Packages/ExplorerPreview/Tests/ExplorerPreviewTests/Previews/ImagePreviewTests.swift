import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import ImageIO
import MediaAccessibility
import Testing
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// PANE-082: image previews.
@Suite(.timeLimit(.minutes(3)))
struct ImagePreviewTests {
    static func prepare(_ url: URL, size: CGSize = CGSize(width: 360, height: 480)) async throws -> ImagePreviewContent {
        let item = await PreviewItem.file(url)
        let content = try await ImagePreviewProvider().prepare(item, context: PreviewContext(pointSize: size, scale: 2))
        return try #require(content as? ImagePreviewContent)
    }

    @Test(arguments: [UTType.jpeg, .png, .gif, .tiff, .heic, .webP, .bmp, .ico, .icns, UTType("public.avif") ?? .png, UTType("com.adobe.photoshop-image") ?? .png, UTType("public.jpeg-xl") ?? .png, .rawImage])
    func formatsRender(type: UTType) async throws {
        // Formats ImageIO cannot write on this machine (camera RAW, sometimes AVIF or JPEG XL) are skipped.
        let folder = try TemporaryDirectory()
        guard TestImages.canWrite(type),
              let url = try? Fixtures.writeImage(to: folder.url("image.\(type.preferredFilenameExtension ?? "img")"), width: 128, height: 64, type: type) else { return }
        #expect(ImagePreviewProvider().canPreview(await PreviewItem.file(url)))
        let content = try await Self.prepare(url)
        #expect(content.image.width > 0)
        #expect(content.pixelSize.width >= content.pixelSize.height)
    }

    @Test func exifRotatedJPEGAppearsUpright() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("rotated.jpg"), width: 120, height: 60, type: .jpeg, orientation: 6)
        let content = try await Self.prepare(url)
        #expect(content.pixelSize == CGSize(width: 60, height: 120))
        #expect(content.image.height > content.image.width)
        #expect(content.isPhoto)
    }

    @Test func smallImagesAreNeverUpscaled() {
        #expect(ImagePreviewContent.displaySize(pixelSize: CGSize(width: 100, height: 100), in: CGSize(width: 400, height: 400)) == CGSize(width: 100, height: 100))
        #expect(ImagePreviewContent.displaySize(pixelSize: CGSize(width: 4000, height: 2000), in: CGSize(width: 400, height: 400)) == CGSize(width: 400, height: 200))
        #expect(ImagePreviewContent.displaySize(pixelSize: .zero, in: CGSize(width: 400, height: 400)) == .zero)
    }

    @Test func smallImagesAreNotDecodedLargerThanThemselves() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("tiny.png"), width: 100, height: 100)
        let content = try await Self.prepare(url)
        #expect(content.image.width == 100)
    }

    @Test func transparentPNGsShowTheCheckerboard() async throws {
        let folder = try TemporaryDirectory()
        let url = try TestImages.writeTransparentPNG(to: folder.url("alpha.png"))
        #expect(try await Self.prepare(url).hasAlpha)
        let opaque = try Fixtures.writeImage(to: folder.url("opaque.jpg"), type: .jpeg)
        let opaqueContent = try await Self.prepare(opaque)
        #expect(!opaqueContent.hasAlpha)
    }

    @Test func multiPageTIFFReportsItsPages() async throws {
        let folder = try TemporaryDirectory()
        let url = try TestImages.writeFrames(to: folder.url("pages.tiff"), type: .tiff, count: 3)
        let content = try await Self.prepare(url)
        #expect(content.pageCount == 3)
        #expect(!content.isAnimated)
    }

    @Test func animatedGIFReportsItsFrames() async throws {
        let folder = try TemporaryDirectory()
        let url = try TestImages.writeFrames(to: folder.url("anim.gif"), type: .gif, count: 4, delay: 0.05)
        let content = try await Self.prepare(url)
        #expect(content.isAnimated)
        #expect(content.frameDelays.count == 4)
        #expect(content.frameDelays.allSatisfy { abs($0 - 0.05) < 0.011 })
    }

    @Test func metadataTextShowsDimensionsAndProfile() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("p.png"), width: 40, height: 30)
        let content = try await Self.prepare(url)
        let text = LocalizationOverride.withLanguage("en") { content.metadataText }
        #expect(text.hasPrefix("40 × 30"))
    }

    @Test func qoiFilesUseTheOwnDecoder() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("pixels.qoi", data: TestImages.qoi(width: 4, height: 4) { _, _ in (1, 2, 3, 255) })
        let content = try await Self.prepare(url)
        #expect(content.isQOI)
        #expect(content.pixelSize == CGSize(width: 4, height: 4))
    }

    @Test func svgAndPDFAreNotImagePreviews() {
        #expect(!ImagePreviewProvider().canPreview(PreviewItem(url: URL(fileURLWithPath: "/tmp/a.svg"))))
        #expect(!ImagePreviewProvider().canPreview(PreviewItem(url: URL(fileURLWithPath: "/tmp/a.pdf"))))
        #expect(!ImagePreviewProvider().isRichPreview)
    }

    @Test func corruptImagesFail() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("broken.png", contents: "not a png")
        await #expect(throws: PreviewError.self) { _ = try await Self.prepare(url) }
    }
}

/// A11Y-G122: image descriptions.
@Suite(.timeLimit(.minutes(3)))
struct ImageDescriptionTests {
    @Test func accessibilityCaptionIsUsedFirst() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("beach.jpg"), type: .jpeg)
        let caption = "Two people on a beach at sunset"
        // Skipped where MediaAccessibility cannot write captions.
        guard MAImageCaptioningSetCaption(url as CFURL, caption as CFString, nil) else { return }
        let description = try #require(ImageDescription.read(url: url))
        #expect(description.text == caption)
        #expect(description.source == .accessibilityCaption)
        let item = await PreviewItem.file(url)
        let content = try #require(try await ImagePreviewProvider().prepare(item, context: PreviewContext()) as? ImagePreviewContent)
        let label = LocalizationOverride.withLanguage("en") { content.accessibilityLabel }
        #expect(label.hasPrefix("Photo, beach.jpg, “Two people on a beach at sunset”"))
        #expect(label.hasSuffix("pixels"))
        let german = LocalizationOverride.withLanguage("de") { content.accessibilityLabel }
        #expect(german.hasPrefix("Foto, beach.jpg, „Two people on a beach at sunset“"))
    }

    @Test func iptcDescriptionThenFinderComment() throws {
        let folder = try TemporaryDirectory()
        let url = folder.url("described.jpg")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, TestImages.solid(width: 10, height: 10),
                                   [kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCaptionAbstract: "A red square"]] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        #expect(ImageDescription.read(url: url) == ImageDescription(text: "A red square", source: .embeddedDescription))

        let plain = try Fixtures.writeImage(to: folder.url("plain.png"))
        #expect(ImageDescription.read(url: plain) == nil)
        let comment = try PropertyListSerialization.data(fromPropertyList: "Finder note", format: .binary, options: 0)
        _ = comment.withUnsafeBytes { setxattr(plain.path, "com.apple.metadata:kMDItemFinderComment", $0.baseAddress, comment.count, 0, 0) }
        #expect(ImageDescription.read(url: plain) == ImageDescription(text: "Finder note", source: .finderComment))
    }

    @Test func labelWithoutDescription() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("icon.png"), width: 20, height: 10)
        let item = await PreviewItem.file(url)
        let content = try #require(try await ImagePreviewProvider().prepare(item, context: PreviewContext()) as? ImagePreviewContent)
        #expect(LocalizationOverride.withLanguage("en") { content.accessibilityLabel } == "Image, icon.png, 20 × 10 pixels")
    }
}

/// PANE-082 views, A11Y-G101 animated images.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct AnimatedImagePreviewTests {
    static func controller(_ url: URL, animated: Bool = true, delegate: RecordingPaneDelegate? = nil) async throws -> (ImagePreviewViewController, NSWindow) {
        let item = await PreviewItem.file(url)
        let content = try #require(try await ImagePreviewProvider().prepare(item, context: PreviewContext()) as? ImagePreviewContent)
        let controller = content.makeViewController(context: .standalone(item: item, conditions: .testing(animatedImages: animated))) as! ImagePreviewViewController
        return (controller, ViewTesting.window(for: controller))
    }

    @Test func animatedGIFPlaysWhenAllowed() async throws {
        let folder = try TemporaryDirectory()
        let url = try TestImages.writeFrames(to: folder.url("anim.gif"), type: .gif, count: 4, delay: 0.03)
        let (controller, _) = try await Self.controller(url)
        #expect(controller.animator?.isPlaying == true)
        // Frames are decoded on the shared preview queue, which the parallel suites keep busy.
        try await eventuallyOnMain(timeout: .seconds(15)) { (controller.animator?.shownFrames ?? 0) >= 2 }
        controller.tearDown()
        #expect(controller.animator?.isPlaying == false)
    }

    @Test func animationsWaitForPlayWhenTheSystemSettingIsOff() async throws {
        let folder = try TemporaryDirectory()
        let url = try TestImages.writeFrames(to: folder.url("anim.gif"), type: .gif, count: 3)
        let (controller, _) = try await Self.controller(url, animated: false)
        #expect(controller.animator?.isPlaying == false)
        #expect(controller.playButton != nil)
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.media.play") } == "Wiedergeben")
        controller.toggleAnimation()
        #expect(controller.animator?.isPlaying == true)
        #expect(controller.togglePlayback())
        #expect(controller.animator?.isPlaying == false)
    }

    @Test func tiffPageStepperReachesTheLastPage() async throws {
        let folder = try TemporaryDirectory()
        let url = try TestImages.writeFrames(to: folder.url("pages.tiff"), type: .tiff, count: 3)
        let (controller, _) = try await LocalizationOverride.$language.withValue("en") { try await Self.controller(url) }
        #expect(controller.pageLabel?.stringValue == "Page 1 of 3")
        await withCheckedContinuation { continuation in
            LocalizationOverride.withLanguage("en") { controller.showPage(2) { continuation.resume() } }
        }
        #expect(controller.currentPage == 2)
        #expect(controller.pageLabel?.stringValue == "Page 3 of 3")
        #expect(controller.pageStepper?.integerValue == 3)
    }

    @Test func imageIsAnAccessibleImageElement() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("p.png"), width: 80, height: 40)
        let (controller, _) = try await Self.controller(url)
        #expect(controller.imageView.accessibilityRole() == .image)
        #expect(controller.imageView.accessibilityLabel()?.contains("p.png") == true)
        #expect(controller.displaySize.width <= 80)
    }

    @Test func doubleClickOpensTheFile() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("p.png"))
        let delegate = RecordingPaneDelegate()
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, conditions: .testing())
        pane.delegate = delegate
        _ = ViewTesting.window(for: pane)
        pane.show(.single(await PreviewItem.file(url)))
        await pane.waitForRender()
        let controller = try #require(pane.contentController as? ImagePreviewViewController)
        controller.imageView.onDoubleClick?()
        #expect(delegate.opened == [url])
    }

    @Test func draggingWritesACopyThroughTheFilePromise() throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("drag.png"))
        let delegate = PreviewFilePromiseDelegate(url: url)
        let provider = NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: delegate)
        #expect(delegate.filePromiseProvider(provider, fileNameForType: UTType.png.identifier) == "drag.png")
        let destination = try folder.createFolder("Dropped").appendingPathComponent("drag.png")
        let written = Counter()
        delegate.filePromiseProvider(provider, writePromiseTo: destination) { error in
            #expect(error == nil)
            written.increment()
        }
        #expect(written.count == 1)
        #expect(FileManager.default.fileExists(atPath: destination.path))
        #expect(FileManager.default.fileExists(atPath: url.path))
    }
}
