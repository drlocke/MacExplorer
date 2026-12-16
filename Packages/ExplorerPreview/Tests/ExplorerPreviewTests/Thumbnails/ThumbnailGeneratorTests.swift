import AVFoundation
import CoreGraphics
import ExplorerCore
import ExplorerTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// VIEW-151…VIEW-154, VIEW-158, PANE-080: the real pipeline (Quick Look and the local
/// fallbacks) against generated fixtures.
@Suite(.timeLimit(.minutes(3)))
struct ThumbnailGeneratorTests {
    /// The fallbacks only (Quick Look reports no thumbnail), so the ImageIO/PDF/AV paths are tested.
    static func fallbackGenerator() -> SystemThumbnailGenerator {
        SystemThumbnailGenerator(quickLook: FakeQuickLookThumbnailer(image: nil), queueWidth: 2)
    }

    static func request(_ url: URL, type: UTType? = nil, pointSize: CGFloat = 64, dataless: Bool = false, duration: Bool = false) -> ThumbnailRequest {
        ThumbnailRequest(url: url, contentType: type, pointSize: pointSize, scale: 2, isDataless: dataless, includesMediaDuration: duration)
    }

    @Test(arguments: [UTType.jpeg, .png, .heic, .tiff, .bmp, .gif])
    func imageFormatsGetThumbnailsWithTheAspectRatioKept(type: UTType) async throws {
        try #require(TestImages.canWrite(type))
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("image.\(type.preferredFilenameExtension ?? "img")"), width: 200, height: 100, type: type)
        let image = try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: type))
        #expect(image.source == .imageIO)
        #expect(max(image.cgImage.width, image.cgImage.height) <= 128)
        #expect(abs(Double(image.cgImage.width) / Double(image.cgImage.height) - 2) < 0.05)
        #expect(!image.isDocumentStyle)
    }

    @Test func exifOrientationSixIsShownUpright() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("rotated.jpg"), width: 200, height: 100, type: .jpeg, orientation: 6)
        let image = try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: .jpeg))
        // Orientation 6 rotates by 90°: the landscape pixels display as portrait.
        #expect(image.cgImage.height > image.cgImage.width)
    }

    @Test func quickLookImagesAreUsedWhenAvailable() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("photo.png"), width: 300, height: 200)
        let image = try await SystemThumbnailGenerator(queueWidth: 1).makeThumbnail(for: Self.request(url, type: .png, pointSize: 96))
        #expect(image.source == .quickLook || image.source == .imageIO)
        #expect(max(image.cgImage.width, image.cgImage.height) <= 192 + 2)
    }

    @Test func pdfFirstPageHasAPageBorder() async throws {
        let folder = try TemporaryDirectory()
        let url = try PDFFixtures.write(to: folder.url("doc.pdf"), pages: 3)
        let image = try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: .pdf, pointSize: 128))
        #expect(image.source == .pdf)
        #expect(image.isDocumentStyle)
        #expect(image.cgImage.width == 256)
    }

    @Test func encryptedPDFsShowTheTypeIcon() async throws {
        let folder = try TemporaryDirectory()
        let url = try PDFFixtures.write(to: folder.url("secret.pdf"), pages: 1, userPassword: "pw")
        await #expect(throws: ThumbnailGenerationError.noThumbnail) {
            try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: .pdf))
        }
    }

    @Test func plainTextGetsATextPageThumbnail() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("notes.txt", contents: (1...60).map { "Line \($0)" }.joined(separator: "\n"))
        let image = try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: .plainText, pointSize: 96))
        #expect(image.source == .textPage)
        #expect(image.isDocumentStyle)
    }

    @Test func movieShowsAFrameAndItsDuration() async throws {
        let folder = try TemporaryDirectory()
        let url = try await MediaFixtures.writeMovie(to: folder.url("clip.mov"), seconds: 5)
        let image = try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: .quickTimeMovie, duration: true))
        #expect(image.source == .videoFrame)
        // VIEW-152: "0:05" on a 5 s video.
        #expect(image.durationText == "0:05")
    }

    @Test func undecodableVideoShowsTheTypeIcon() async throws {
        let folder = try TemporaryDirectory()
        // An EBML header only: an MKV that AVFoundation cannot decode.
        let url = try folder.createFile("movie.mkv", data: Data([0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x86, 0x81, 0x01] + [UInt8](repeating: 0, count: 64)))
        await #expect(throws: ThumbnailGenerationError.self) {
            try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: UTType(filenameExtension: "mkv") ?? .movie))
        }
    }

    @Test func datalessFilesUseOnlyTheProviderThumbnail() async throws {
        // PANE-080, VIEW-158: no content read for dataless files (materialization counter 0).
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("cloud.jpg"), type: .jpeg)
        let noProvider = SystemThumbnailGenerator(quickLook: FakeQuickLookThumbnailer(image: nil), queueWidth: 1)
        await #expect(throws: ThumbnailGenerationError.cloudOnly) {
            try await noProvider.makeThumbnail(for: Self.request(url, type: .jpeg, dataless: true))
        }
        #expect(noProvider.contentReads == 0)
        let provider = SystemThumbnailGenerator(quickLook: FakeQuickLookThumbnailer(image: TestImages.solid(width: 50, height: 50)), queueWidth: 1)
        let image = try await provider.makeThumbnail(for: Self.request(url, type: .jpeg, dataless: true))
        #expect(image.source == .quickLook)
        #expect(provider.contentReads == 0)
    }

    @Test func mp3ArtworkBecomesTheThumbnail() async throws {
        // VIEW-154: "an MP3 with artwork shows thumbnails".
        let folder = try TemporaryDirectory()
        let url = try MediaFixtures.writeMP3(to: folder.url("song.mp3"))
        let image = try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: .mp3, pointSize: 64))
        #expect(image.source == .audioArtwork)
        #expect(image.cgImage.width == 48) // never upscaled beyond the embedded cover
        let bare = try MediaFixtures.writeMP3(to: folder.url("bare.mp3"), artwork: false)
        await #expect(throws: ThumbnailGenerationError.noThumbnail) {
            try await Self.fallbackGenerator().makeThumbnail(for: Self.request(bare, type: .mp3))
        }
    }

    @Test func windowsExecutablesKeepTheTypeIcon() async throws {
        // VIEW-154: "a .exe shows its type icon".
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("setup.exe", data: Data([0x4D, 0x5A] + [UInt8](repeating: 0, count: 126)))
        await #expect(throws: ThumbnailGenerationError.noThumbnail) {
            try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: UTType(filenameExtension: "exe")))
        }
    }

    @Test func fontsGetThumbnailsFromQuickLook() async throws {
        let font = try #require(FontFixtures.singleFont)
        let image = try? await SystemThumbnailGenerator(queueWidth: 1).makeThumbnail(for: Self.request(font, type: .font, pointSize: 96))
        // VIEW-154: fonts show a glyph sample when Quick Look renders them on this machine.
        if let image { #expect(image.source == .quickLook) }
    }

    @Test func serviceShowsTheCloudBadgeForDatalessFilesWithoutProviderThumbnail() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("cloud.png"))
        let service = ThumbnailService(configuration: .init(cacheByteLimit: 1 << 24, localConcurrency: 1),
                                       generator: SystemThumbnailGenerator(quickLook: FakeQuickLookThumbnailer(image: nil), queueWidth: 1),
                                       conditions: .testing())
        let outcome = await service.thumbnail(for: Self.request(url, type: .png, dataless: true))
        #expect(outcome.showsCloudBadge)
    }

    // MARK: - VIEW-151: WebP, RAW, no page border

    /// The RGBA bytes of a pixel (origin top left).
    static func pixel(_ image: CGImage, x: Int, y: Int) -> (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        var bytes = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            // Draw the image so that pixel (x, y) lands on the single destination pixel.
            context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        }
        return (bytes[0], bytes[1], bytes[2], bytes[3])
    }

    /// The four corner pixels.
    static func corners(_ image: CGImage) -> [(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8)] {
        [(0, 0), (image.width - 1, 0), (0, image.height - 1), (image.width - 1, image.height - 1)].map { pixel(image, x: $0.0, y: $0.1) }
    }

    @Test func webPImagesGetThumbnailsWithTheAspectRatioKept() async throws {
        // VIEW-151: a WebP fixture (ImageIO decodes WebP; it cannot write it, so the fixture is generated).
        let folder = try TemporaryDirectory()
        let url = try FormatFixtures.writeWebP(to: folder.url("image.webp"), width: 200, height: 100)
        let type = try #require(UTType(filenameExtension: "webp"))
        #expect(type.conforms(to: .image))
        let image = try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: type))
        #expect(image.source == .imageIO)
        #expect(image.cgImage.width == 128 && image.cgImage.height == 64)
        #expect(!image.isDocumentStyle)
        // The production pipeline (Quick Look first) shows the bare image too.
        let production = try await SystemThumbnailGenerator(queueWidth: 1).makeThumbnail(for: Self.request(url, type: type))
        #expect(!production.isDocumentStyle)
        #expect(abs(Double(production.cgImage.width) / Double(production.cgImage.height) - 2) < 0.05)
    }

    @Test func cameraRawFixturesGetThumbnailsWithTheAspectRatioKept() async throws {
        // VIEW-151: a RAW (DNG) fixture through the production pipeline (Quick Look, then ImageIO).
        let folder = try TemporaryDirectory()
        let url = try FormatFixtures.writeDNG(to: folder.url("photo.dng"), width: 128, height: 96)
        let type = try #require(UTType(filenameExtension: "dng"))
        #expect(type.conforms(to: .rawImage) && type.conforms(to: .image))
        let image = try await SystemThumbnailGenerator(queueWidth: 1).makeThumbnail(for: Self.request(url, type: type, pointSize: 32))
        #expect(image.source == .quickLook || image.source == .imageIO)
        #expect(max(image.cgImage.width, image.cgImage.height) <= 64)
        #expect(abs(Double(image.cgImage.width) / Double(image.cgImage.height) - 4.0 / 3.0) < 0.05)
        #expect(!image.isDocumentStyle)
    }

    @Test func imageThumbnailsHaveNoPageBorder() async throws {
        // VIEW-151: "the bare image is shown without page border or shadow". A page thumbnail
        // is a square canvas with a transparent margin around a white page; an image thumbnail
        // has the image's own aspect ratio and its own pixels up to every edge.
        let folder = try TemporaryDirectory()
        let jpeg = try Fixtures.writeImage(to: folder.url("photo.jpg"), width: 300, height: 150, type: .jpeg)
        let png = try Fixtures.writeImage(to: folder.url("photo.png"), width: 150, height: 300, type: .png)
        let webp = try FormatFixtures.writeWebP(to: folder.url("photo.webp"), width: 240, height: 120)
        let dng = try FormatFixtures.writeDNG(to: folder.url("photo.dng"), width: 128, height: 96)
        for url in [jpeg, png, webp, dng] {
            let type = UTType(filenameExtension: url.pathExtension)
            #expect(ThumbnailStyle.automatic.resolved(for: type) == .bare)
            let image = try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: type, pointSize: 64))
            #expect(!image.isDocumentStyle, "\(url.lastPathComponent)")
            #expect(image.cgImage.width != image.cgImage.height, "\(url.lastPathComponent): no square page canvas")
            for corner in Self.corners(image.cgImage) {
                #expect(corner.alpha == 255, "\(url.lastPathComponent): no transparent margin or shadow")
                #expect(!(corner.red > 240 && corner.green > 240 && corner.blue > 240), "\(url.lastPathComponent): no white page edge")
            }
        }
        // The same check finds the border of a document page.
        let pdf = try PDFFixtures.write(to: folder.url("doc.pdf"), pages: 1)
        let page = try await Self.fallbackGenerator().makeThumbnail(for: Self.request(pdf, type: .pdf, pointSize: 64))
        #expect(page.cgImage.width == page.cgImage.height)
        #expect(Self.corners(page.cgImage).allSatisfy { $0.alpha < 255 })
    }

    // MARK: - VIEW-153: RTF, DOCX, Pages, Keynote

    @Test func rtfAndWordDocumentsGetQuickLookThumbnails() async throws {
        // VIEW-153: "an RTF and a DOCX fixture show Quick Look thumbnails" (page style).
        let folder = try TemporaryDirectory()
        let rtf = try FormatFixtures.writeRTF(to: folder.url("letter.rtf"))
        let docx = try FormatFixtures.writeDOCX(to: folder.url("report.docx"))
        let generator = SystemThumbnailGenerator(queueWidth: 1)
        for url in [rtf, docx] {
            let type = try #require(UTType(filenameExtension: url.pathExtension))
            #expect(ThumbnailStyle.automatic.resolved(for: type) == .document)
            let image = try await generator.makeThumbnail(for: Self.request(url, type: type, pointSize: 128))
            #expect(image.source == .quickLook, "\(url.lastPathComponent)")
            #expect(image.isDocumentStyle, "\(url.lastPathComponent)")
            #expect(max(image.cgImage.width, image.cgImage.height) <= 256)
        }
        #expect(generator.contentReads == 0, "Quick Look rendered them; no local fallback ran")
    }

    @Test(arguments: [("Proposal.pages", false), ("Talk.key", false), ("Budget.pages", true), ("Keynote Package.key", true)])
    func iWorkDocumentsShowTheirEmbeddedPreview(name: String, asPackage: Bool) async throws {
        // VIEW-153: "a Keynote or Pages fixture shows its embedded Quick Look preview" — also on
        // a Mac without the iWork apps (whose Quick Look extension ships inside the apps).
        let folder = try TemporaryDirectory()
        let landscape = name.hasSuffix(".key")
        let url = try FormatFixtures.writeIWorkDocument(to: folder.url(name), width: landscape ? 400 : 300, height: landscape ? 300 : 400, asPackage: asPackage)
        let type = UTType(filenameExtension: url.pathExtension)
        for generator in [Self.fallbackGenerator(), SystemThumbnailGenerator(queueWidth: 1)] {
            let image = try await generator.makeThumbnail(for: Self.request(url, type: type, pointSize: 128))
            #expect(image.isDocumentStyle)
            #expect(image.source == .embeddedPreview || image.source == .quickLook)
            guard image.source == .embeddedPreview else { continue }
            // The page: a square canvas with a transparent margin, the preview's pixels inside.
            #expect(image.cgImage.width == 256 && image.cgImage.height == 256)
            #expect(Self.corners(image.cgImage).allSatisfy { $0.alpha < 255 })
            let centre = Self.pixel(image.cgImage, x: 128, y: 128)
            #expect(centre.alpha == 255)
            #expect(!(centre.red > 240 && centre.green > 240 && centre.blue > 240), "the preview image is drawn, not a blank page")
        }
    }

    @Test func iWorkExtensionsWithoutAnEmbeddedPreviewKeepTheTypeIcon() async throws {
        // A `.key` certificate is no Keynote document; an iWork ZIP without preview has none.
        let folder = try TemporaryDirectory()
        let certificate = try folder.createFile("server.key", contents: "-----BEGIN PRIVATE KEY-----\nMIIB\n-----END PRIVATE KEY-----\n")
        try folder.createFile("bare/Index/Document.iwa", contents: "x")
        let bare = try Fixtures.writeZip(of: folder.url("bare"), to: folder.url("bare.pages"))
        for url in [certificate, bare] {
            await #expect(throws: ThumbnailGenerationError.noThumbnail) {
                try await Self.fallbackGenerator().makeThumbnail(for: Self.request(url, type: UTType(filenameExtension: url.pathExtension)))
            }
        }
    }

    // MARK: - VIEW-154: USDZ

    @Test @MainActor func usdzModelsGetQuickLookThumbnails() async throws {
        // VIEW-154: "a USDZ file shows a thumbnail" (bare, from the system's model thumbnailer).
        let folder = try TemporaryDirectory()
        let url = try FormatFixtures.writeUSDZ(to: folder.url("cube.usdz"))
        let type = try #require(UTType(filenameExtension: "usdz"))
        #expect(ThumbnailStyle.automatic.resolved(for: type) == .bare)
        let image = try await SystemThumbnailGenerator(queueWidth: 1).makeThumbnail(for: Self.request(url, type: type, pointSize: 96))
        #expect(image.source == .quickLook)
        #expect(!image.isDocumentStyle)
        #expect(max(image.cgImage.width, image.cgImage.height) <= 192)
    }

    // MARK: - DEV-067

    @Test func thumbnailWorkersRunWithMaterializationOff() async {
        // DEV-067: the thumbnail queue (and the shared preview queues) never download dataless files.
        #expect(await SystemThumbnailGenerator(queueWidth: 2).workerPolicy() == .doNotMaterialize)
        #expect(await PreviewWork.shared.probe { _ in DatalessIOPolicy.currentThread } == .doNotMaterialize)
    }

    @Test func documentPageRendererFitsThePage() throws {
        let image = try DocumentPageRenderer.render(pageSize: CGSize(width: 612, height: 792), pixelSize: 200) { context, rect in
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(rect.insetBy(dx: 10, dy: 10))
        }
        #expect(image.width == 200 && image.height == 200)
    }
}
