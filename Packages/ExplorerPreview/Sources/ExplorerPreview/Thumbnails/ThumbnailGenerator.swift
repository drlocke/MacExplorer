import AVFoundation
import CoreGraphics
import CoreText
import ExplorerCore
import Foundation
import ImageIO
import QuickLookThumbnailing
import Synchronization
import UniformTypeIdentifiers

/// Why a generator produced no thumbnail.
public enum ThumbnailGenerationError: Error, Sendable, Hashable {
    /// No generator supports the format; the view shows the type icon.
    case noThumbnail
    /// A dataless cloud file without a provider thumbnail; the view shows the icon with a cloud badge.
    case cloudOnly
    /// Generation failed (unreadable, corrupt).
    case failed(ExplorerError)
}

/// Produces thumbnail bitmaps. The production implementation is ``SystemThumbnailGenerator``;
/// tests inject fakes to count and delay requests.
public protocol ThumbnailGenerating: Sendable {
    /// Generates a thumbnail for the request. Implementations stop promptly when the task is
    /// cancelled and never read the contents of dataless files.
    func makeThumbnail(for request: ThumbnailRequest) async throws -> ThumbnailImage
}

/// The Quick Look part of thumbnail generation, injectable so tests can simulate a File
/// Provider thumbnail or a missing thumbnail extension.
public protocol QuickLookThumbnailing: Sendable {
    /// The best thumbnail Quick Look offers (system or third-party extension, File Provider
    /// thumbnail for dataless files), `nil` when it only has the generic icon.
    func thumbnail(for url: URL, pointSize: CGFloat, scale: CGFloat, iconMode: Bool) async throws -> (CGImage, isLowQuality: Bool)?
}

/// `QLThumbnailGenerator.shared` with cancellation.
public struct SystemQuickLookThumbnailer: QuickLookThumbnailing {
    public init() {}

    public func thumbnail(for url: URL, pointSize: CGFloat, scale: CGFloat, iconMode: Bool) async throws -> (CGImage, isLowQuality: Bool)? {
        try Task.checkCancellation()
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: pointSize, height: pointSize), scale: scale,
            representationTypes: [.lowQualityThumbnail, .thumbnail]
        )
        request.iconMode = iconMode
        let box = UncheckedSendableBox(request)
        let representation: QLThumbnailRepresentation
        do {
            representation = try await withTaskCancellationHandler {
                try await QLThumbnailGenerator.shared.generateBestRepresentation(for: box.value)
            } onCancel: {
                QLThumbnailGenerator.shared.cancel(box.value)
            }
        } catch {
            if Task.isCancelled { throw CancellationError() }
            return nil
        }
        switch representation.type {
        case .thumbnail: return (representation.cgImage, false)
        case .lowQualityThumbnail: return (representation.cgImage, true)
        default: return nil
        }
    }
}

/// The production thumbnail pipeline (VIEW-151…VIEW-154, VIEW-158, VIEW-159, PANE-080):
///
/// 0. STL models are drawn by ``ModelThumbnailRenderer``, because Quick Look shows only a flat grey
///    front view of them; Quick Look follows when that fails.
/// 1. Quick Look (`QLThumbnailGenerator`, representation `.thumbnail`, icon mode for
///    documents), which also covers third-party thumbnail extensions and File Provider
///    thumbnails of dataless files.
/// 2. Local fallbacks when Quick Look has none — never for dataless files: the embedded
///    preview of iWork documents, ImageIO for images (EXIF orientation applied), the first PDF
///    page, a video frame at min(10 % of the duration, 3 s), embedded audio artwork, a rendered
///    text page, the picture or the model of a 3MF file. Encrypted PDFs get no thumbnail.
///
/// Fallback reads run on private serial queues with the dataless policy off
/// (``BlockingWorkQueue``); the number of content reads is counted for tests (VIEW-158:
/// "materialization counter 0").
public final class SystemThumbnailGenerator: ThumbnailGenerating {
    private let quickLook: any QuickLookThumbnailing
    private let queue: BlockingWorkQueue
    /// 3D models have their own two queues: a large one takes a second and much memory, and must
    /// not hold up the thumbnails of other files.
    private let modelQueue: BlockingWorkQueue
    private let contentReadCount = Atomic<Int>(0)
    /// Whether the local fallbacks run (tests of the Quick Look path turn them off).
    public let usesFallbacks: Bool

    public init(quickLook: any QuickLookThumbnailing = SystemQuickLookThumbnailer(), queueWidth: Int = ProcessInfo.processInfo.activeProcessorCount, usesFallbacks: Bool = true) {
        self.quickLook = quickLook
        self.queue = BlockingWorkQueue(label: "de.macexplorer.preview.thumbnails", width: max(1, queueWidth), qos: .utility)
        self.modelQueue = BlockingWorkQueue(label: "de.macexplorer.preview.thumbnails.models", width: min(2, max(1, queueWidth)), qos: .utility)
        self.usesFallbacks = usesFallbacks
    }

    /// How many times a fallback read file contents (0 for dataless files).
    public var contentReads: Int { contentReadCount.load(ordering: .relaxed) }

    /// The dataless-file I/O policy of the generator's worker threads, read on one of them
    /// (DEV-067: every thumbnail read runs with materialization off; tests and diagnostics).
    func workerPolicy() async -> DatalessIOPolicy {
        await queue.probe { _ in DatalessIOPolicy.currentThread }
    }

    public func makeThumbnail(for request: ThumbnailRequest) async throws -> ThumbnailImage {
        let style = request.style.resolved(for: request.contentType)
        let url = request.url
        let isDataless = request.isDataless ? true : try await queue.run { _ in FileProbe.isCloudPlaceholder(url) }
        try Task.checkCancellation()

        if usesFallbacks, !isDataless, ModelFile(url: url) == .stl {
            do {
                return try await modelThumbnail(.stl, for: request)
            } catch is ModelFileError {
                // Damaged or very large: Quick Look may still have a picture.
            }
            try Task.checkCancellation()
        }
        if let (image, lowQuality) = try await quickLook.thumbnail(for: url, pointSize: request.pointSize, scale: request.scale, iconMode: style == .document) {
            var thumbnail = ThumbnailImage(cgImage: image, scale: request.scale, source: .quickLook, isDocumentStyle: style == .document, isLowQuality: lowQuality)
            if request.includesMediaDuration, !isDataless { thumbnail.mediaDuration = await Self.mediaDuration(of: url, type: request.contentType) }
            return thumbnail
        }
        try Task.checkCancellation()
        if isDataless { throw ThumbnailGenerationError.cloudOnly }
        guard usesFallbacks else { throw ThumbnailGenerationError.noThumbnail }
        return try await fallback(for: request, style: style)
    }

    // MARK: - Fallbacks

    private func fallback(for request: ThumbnailRequest, style: ThumbnailStyle) async throws -> ThumbnailImage {
        let type = request.contentType ?? .data
        let pixels = request.pixelSize
        let url = request.url
        let scale = request.scale
        if ModelFile(url: url) == .threeMF {
            do {
                return try await modelThumbnail(.threeMF, for: request)
            } catch is ModelFileError {
                throw ThumbnailGenerationError.noThumbnail
            }
        }
        if EmbeddedDocumentPreview.handles(url, contentType: request.contentType) {
            contentReadCount.add(1, ordering: .relaxed)
            let image = try await queue.run { flag in try Self.embeddedPreviewThumbnail(url: url, pixelSize: pixels, flag: flag) }
            return ThumbnailImage(cgImage: image, scale: scale, source: .embeddedPreview, isDocumentStyle: true)
        }
        if type.conforms(to: .pdf) {
            contentReadCount.add(1, ordering: .relaxed)
            let image = try await queue.run { flag in try Self.pdfThumbnail(url: url, pixelSize: pixels, flag: flag) }
            return ThumbnailImage(cgImage: image, scale: scale, source: .pdf, isDocumentStyle: true)
        }
        if type.conforms(to: .image) {
            contentReadCount.add(1, ordering: .relaxed)
            let image = try await queue.run { _ in try Self.imageThumbnail(url: url, pixelSize: pixels) }
            return ThumbnailImage(cgImage: image, scale: scale, source: .imageIO)
        }
        if type.conforms(to: .movie) || type.conforms(to: .video) {
            contentReadCount.add(1, ordering: .relaxed)
            let (image, duration) = try await Self.videoFrame(url: url, pixelSize: pixels)
            return ThumbnailImage(cgImage: image, scale: scale, source: .videoFrame, mediaDuration: request.includesMediaDuration ? duration : nil)
        }
        if type.conforms(to: .audio) {
            contentReadCount.add(1, ordering: .relaxed)
            let image = try await Self.audioArtwork(url: url, pixelSize: pixels)
            return ThumbnailImage(cgImage: image, scale: scale, source: .audioArtwork)
        }
        if type.conforms(to: .plainText) || type.conforms(to: .sourceCode) {
            contentReadCount.add(1, ordering: .relaxed)
            let image = try await queue.run { flag in try Self.textPage(url: url, pixelSize: pixels, flag: flag) }
            return ThumbnailImage(cgImage: image, scale: scale, source: .textPage, isDocumentStyle: true)
        }
        throw ThumbnailGenerationError.noThumbnail
    }

    /// The picture a slicer stored in a 3MF file, else the model drawn from its triangles (VIEW-159).
    private func modelThumbnail(_ format: ModelFile, for request: ThumbnailRequest) async throws -> ThumbnailImage {
        contentReadCount.add(1, ordering: .relaxed)
        let url = request.url, pixels = request.pixelSize
        let (image, source) = try await modelQueue.run { flag -> (CGImage, ThumbnailSource) in
            try flag.check()
            if format == .threeMF, let picture = try ModelPicture.read(url: url, pixelSize: pixels, flag: flag) { return (picture, .embeddedPreview) }
            let geometry = try format.geometry(of: url, flag: flag)
            return (try ModelThumbnailRenderer.render(geometry, pixelSize: pixels, flag: flag), .model)
        }
        return ThumbnailImage(cgImage: image, scale: request.scale, source: source)
    }

    /// An ImageIO thumbnail with the EXIF orientation applied and the aspect ratio kept.
    static func imageThumbnail(url: URL, pixelSize: Int) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else {
            throw ThumbnailGenerationError.noThumbnail
        }
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceThumbnailMaxPixelSize: pixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            // An embedded EXIF thumbnail may be much smaller than requested: decode the image then.
            let embeddedTooSmall = max(image.width, image.height) * 2 < pixelSize && Self.largestEdge(of: source) > max(image.width, image.height)
            if !embeddedTooSmall { return image }
        }
        options[kCGImageSourceCreateThumbnailFromImageIfAbsent] = nil
        options[kCGImageSourceCreateThumbnailFromImageAlways] = true
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ThumbnailGenerationError.noThumbnail
        }
        return image
    }

    private static func largestEdge(of source: CGImageSource) -> Int {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return 0 }
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        return max(width, height)
    }

    /// The first page of a PDF drawn as a white page with border and shadow; encrypted PDFs
    /// have no thumbnail (VIEW-153).
    static func pdfThumbnail(url: URL, pixelSize: Int, flag: BlockingWorkQueue.CancellationFlag) throws -> CGImage {
        guard let document = CGPDFDocument(url as CFURL) else { throw ThumbnailGenerationError.noThumbnail }
        if document.isEncrypted, !document.isUnlocked { throw ThumbnailGenerationError.noThumbnail }
        guard let page = document.page(at: 1) else { throw ThumbnailGenerationError.noThumbnail }
        try flag.check()
        let box = page.getBoxRect(.cropBox)
        return try DocumentPageRenderer.render(pageSize: box.size, pixelSize: pixelSize) { context, pageRect in
            let transform = page.getDrawingTransform(.cropBox, rect: pageRect, rotate: 0, preserveAspectRatio: true)
            context.concatenate(transform)
            context.drawPDFPage(page)
        }
    }

    /// The preview image an iWork document embeds, drawn as a page with border and shadow
    /// (VIEW-153: "a Keynote or Pages fixture shows its embedded Quick Look preview").
    static func embeddedPreviewThumbnail(url: URL, pixelSize: Int, flag: BlockingWorkQueue.CancellationFlag) throws -> CGImage {
        guard let data = EmbeddedDocumentPreview.imageData(of: url),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else {
            throw ThumbnailGenerationError.noThumbnail
        }
        try flag.check()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let preview = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw ThumbnailGenerationError.noThumbnail }
        let pageSize = CGSize(width: preview.width, height: preview.height)
        return try DocumentPageRenderer.render(pageSize: pageSize, pixelSize: pixelSize) { context, pageRect in
            context.interpolationQuality = .high
            context.draw(preview, in: pageRect)
        }
    }

    /// A frame at min(10 % of the duration, 3 s) with the track transform applied (VIEW-152).
    static func videoFrame(url: URL, pixelSize: Int) async throws -> (CGImage, Double?) {
        let asset = AVURLAsset(url: url)
        let duration = try? await asset.load(.duration)
        let seconds = duration.map(CMTimeGetSeconds).flatMap { $0.isFinite ? $0 : nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: pixelSize, height: pixelSize)
        let time = CMTime(seconds: min((seconds ?? 0) * 0.1, 3), preferredTimescale: 600)
        do {
            let (image, _) = try await generator.image(at: time)
            return (image, seconds)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw ThumbnailGenerationError.noThumbnail
        }
    }

    /// The duration of a video (for the duration badge), `nil` for other types.
    static func mediaDuration(of url: URL, type: UTType?) async -> Double? {
        guard let type, type.conforms(to: .movie) || type.conforms(to: .video) else { return nil }
        guard let duration = try? await AVURLAsset(url: url).load(.duration) else { return nil }
        let seconds = CMTimeGetSeconds(duration)
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }

    /// Embedded artwork of an audio file (`commonKeyArtwork`, VIEW-154).
    static func audioArtwork(url: URL, pixelSize: Int) async throws -> CGImage {
        let asset = AVURLAsset(url: url)
        guard let metadata = try? await asset.load(.commonMetadata) else { throw ThumbnailGenerationError.noThumbnail }
        let artwork = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork).first
        guard let artwork, let data = try? await artwork.load(.dataValue),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw ThumbnailGenerationError.noThumbnail
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ThumbnailGenerationError.noThumbnail
        }
        return image
    }

    /// A text-page thumbnail of the first lines of a plain-text file (VIEW-153).
    static func textPage(url: URL, pixelSize: Int, flag: BlockingWorkQueue.CancellationFlag) throws -> CGImage {
        let data = try FileProbe.readPrefix(of: url, maximumLength: 4096, cancellation: flag)
        guard let decoded = TextDecoder.decode(data, isTruncated: true), !decoded.isBinary else { throw ThumbnailGenerationError.noThumbnail }
        let lines = decoded.text.components(separatedBy: .newlines).prefix(40).joined(separator: "\n")
        let pageSize = CGSize(width: 612, height: 792)
        return try DocumentPageRenderer.render(pageSize: pageSize, pixelSize: pixelSize) { context, pageRect in
            let scale = pageRect.width / pageSize.width
            let font = CTFontCreateWithName("Menlo" as CFString, 11 * scale, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.1, alpha: 1), // lint:allow rendered thumbnail bitmap, not UI chrome
            ]
            let text = NSAttributedString(string: lines, attributes: attributes)
            let framesetter = CTFramesetterCreateWithAttributedString(text)
            let inset = 36 * scale
            let path = CGPath(rect: pageRect.insetBy(dx: inset, dy: inset), transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil)
            CTFrameDraw(frame, context)
        }
    }
}

extension FileProbe {
    /// Whether the item is a cloud placeholder: `SF_DATALESS` or an iCloud item that is not
    /// downloaded. Metadata only; it never triggers a download.
    public static func isCloudPlaceholder(_ url: URL) -> Bool {
        if isDataless(url) { return true }
        guard let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
              values.isUbiquitousItem == true else { return false }
        return values.ubiquitousItemDownloadingStatus == .notDownloaded
    }
}

/// Draws a document page (white page, thin border, soft shadow) fitted into a square bitmap.
enum DocumentPageRenderer {
    static func render(pageSize: CGSize, pixelSize: Int, draw: (CGContext, CGRect) throws -> Void) throws -> CGImage {
        let edge = max(16, pixelSize)
        guard pageSize.width > 0, pageSize.height > 0,
              let context = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ThumbnailGenerationError.noThumbnail
        }
        let margin = CGFloat(edge) * 0.06
        let available = CGFloat(edge) - margin * 2
        let fit = min(available / pageSize.width, available / pageSize.height)
        let size = CGSize(width: (pageSize.width * fit).rounded(), height: (pageSize.height * fit).rounded())
        let pageRect = CGRect(x: ((CGFloat(edge) - size.width) / 2).rounded(), y: ((CGFloat(edge) - size.height) / 2).rounded(),
                              width: size.width, height: size.height)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -margin * 0.15), blur: margin * 0.5, color: CGColor(gray: 0, alpha: 0.3)) // lint:allow rendered thumbnail bitmap, not UI chrome
        context.setFillColor(CGColor(gray: 1, alpha: 1)) // lint:allow rendered thumbnail bitmap, not UI chrome
        context.fill(pageRect)
        context.restoreGState()
        context.saveGState()
        context.clip(to: pageRect)
        try draw(context, pageRect)
        context.restoreGState()
        context.setStrokeColor(CGColor(gray: 0, alpha: 0.18)) // lint:allow rendered thumbnail bitmap, not UI chrome
        context.setLineWidth(max(1, CGFloat(edge) / 256))
        context.stroke(pageRect.insetBy(dx: 0.5, dy: 0.5))
        guard let image = context.makeImage() else { throw ThumbnailGenerationError.noThumbnail }
        return image
    }
}
