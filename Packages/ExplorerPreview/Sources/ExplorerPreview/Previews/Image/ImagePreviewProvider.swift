import CoreGraphics
import ExplorerCore
import Foundation
import ImageIO
import MediaAccessibility
import UniformTypeIdentifiers

/// The spoken description of an image (A11Y-G122): the embedded accessibility caption, then
/// the IPTC/XMP description or title, then the Finder comment.
public struct ImageDescription: Sendable, Hashable {
    public enum Source: String, Sendable, Hashable {
        case accessibilityCaption
        case embeddedDescription
        case finderComment
    }

    public var text: String
    public var source: Source

    public init(text: String, source: Source) {
        self.text = text
        self.source = source
    }

    /// Reads the description of an image file (metadata only). Synchronous.
    public static func read(url: URL, source: CGImageSource? = nil) -> ImageDescription? {
        if let caption = MAImageCaptioningCopyCaption(url as CFURL, nil) as String?, !caption.isEmpty {
            return ImageDescription(text: caption, source: .accessibilityCaption)
        }
        if let source = source ?? ImageDecoding.source(for: url), let text = embeddedDescription(source) {
            return ImageDescription(text: text, source: .embeddedDescription)
        }
        if let comment = finderComment(of: url) {
            return ImageDescription(text: comment, source: .finderComment)
        }
        return nil
    }

    /// The IPTC caption, XMP `dc:description`/`dc:title` or TIFF image description.
    static func embeddedDescription(_ source: CGImageSource) -> String? {
        let properties = ImageDecoding.properties(of: source)
        if let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any],
           let caption = iptc[kCGImagePropertyIPTCCaptionAbstract] as? String, !caption.isEmpty { return caption }
        if let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) {
            for path in ["dc:description", "dc:title", "photoshop:Headline"] {
                if let tag = CGImageMetadataCopyTagWithPath(metadata, nil, path as CFString), let text = text(of: tag), !text.isEmpty { return text }
            }
        }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let text = tiff[kCGImagePropertyTIFFImageDescription] as? String, !text.trimmingCharacters(in: .whitespaces).isEmpty { return text }
        return nil
    }

    private static func text(of tag: CGImageMetadataTag) -> String? {
        let value = CGImageMetadataTagCopyValue(tag)
        if let string = value as? String { return string }
        if let array = value as? [CGImageMetadataTag] { return array.compactMap { text(of: $0) }.first }
        if let dictionary = value as? [String: CGImageMetadataTag] { return dictionary.values.compactMap { text(of: $0) }.first }
        return nil
    }

    /// The Finder comment (`com.apple.metadata:kMDItemFinderComment`, a binary plist string, D-25).
    static func finderComment(of url: URL) -> String? {
        guard let data = FileProbe.extendedAttribute("com.apple.metadata:kMDItemFinderComment", of: url, followsLinks: true) else { return nil }
        if let string = try? PropertyListSerialization.propertyList(from: data, format: nil) as? String, !string.isEmpty { return string }
        let text = String(decoding: data, as: UTF8.self)
        return text.isEmpty ? nil : text
    }
}

/// A decoded image for the preview pane (PANE-082).
public struct ImagePreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .image
    public var item: PreviewItem
    /// The first frame or page, decoded for the pane, EXIF orientation applied.
    public var image: CGImage
    /// The full pixel size as displayed (orientation applied).
    public var pixelSize: CGSize
    /// The frame delays of an animated image (empty for stills).
    public var frameDelays: [Double]
    /// The page count of a multi-page TIFF (1 otherwise).
    public var pageCount: Int
    public var profileName: String?
    public var hasAlpha: Bool
    public var isPhoto: Bool
    public var description: ImageDescription?
    /// The pixel size the frames were decoded at.
    public var decodedPixelSize: Int
    /// The image is a camera RAW (full decode only on zoom).
    public var isRaw: Bool
    /// The image was decoded by the own QOI decoder (no ImageIO source).
    public var isQOI: Bool

    public var isAnimated: Bool { frameDelays.count > 1 }

    /// "4032 × 3024" and the colour profile.
    public var metadataText: String {
        let dimensions = loc("preview.image.dimensions \(Int(pixelSize.width)) \(Int(pixelSize.height))")
        guard let profileName, !profileName.isEmpty else { return dimensions }
        return "\(dimensions) · \(profileName)"
    }

    /// The accessibility label (A11Y-G016, A11Y-G122): "Photo, IMG_4211.HEIC, “caption”" and
    /// "4032 × 3024 pixels".
    public var accessibilityLabel: String {
        let kind = isPhoto ? loc("preview.image.accessibility.photo") : loc("preview.image.accessibility.image")
        let pixels = loc("preview.image.accessibility.pixels \(Int(pixelSize.width)) \(Int(pixelSize.height))")
        if let description {
            return loc("preview.image.accessibility.described \(kind) \(item.displayName) \(description.text) \(pixels)")
        }
        return loc("preview.image.accessibility.plain \(kind) \(item.displayName) \(pixels)")
    }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        ImagePreviewViewController(content: self, context: context)
    }

    /// The display size in points: fitted into `bounds`, never above 100 % (1 pixel = 1 point).
    public static func displaySize(pixelSize: CGSize, in bounds: CGSize) -> CGSize {
        guard pixelSize.width > 0, pixelSize.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(1, min(bounds.width / pixelSize.width, bounds.height / pixelSize.height))
        return CGSize(width: (pixelSize.width * scale).rounded(), height: (pixelSize.height * scale).rounded())
    }
}

/// Images through ImageIO (PANE-082): JPEG, PNG, GIF/APNG/WebP (animated), multi-page TIFF,
/// BMP, ICO/ICNS, HEIC/HEIF, AVIF, JPEG XL, PSD, OpenEXR, DNG and camera RAW, TGA, plus QOI with
/// the own decoder. SVG and PDF have their own renderers.
public struct ImagePreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .image
    public init() {}
    public var displayName: String { loc("preview.previewer.image") }
    public var isRichPreview: Bool { false }

    public func canPreview(_ item: PreviewItem) -> Bool {
        if item.fileExtension == "qoi" { return true }
        if item.conforms(to: .svg) || item.conforms(to: .pdf) || ["eps", "ps", "ai"].contains(item.fileExtension) { return false }
        guard let type = item.contentType ?? FileProbe.contentTypeFromExtension(item.url) else { return false }
        return type.conforms(to: .image) && (ImageDecoding.canDecode(type) || type.conforms(to: .rawImage))
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let maximum = context.maximumPixelSize
        let isRaw = item.conforms(to: .rawImage)
        if item.fileExtension == "qoi" {
            let image = try await PreviewWork.shared.run { flag -> CGImage in
                let data = try FileProbe.readAll(of: url, maximumLength: 512 * 1024 * 1024, cancellation: flag)
                do {
                    return try QOIDecoder.decode(data)
                } catch {
                    throw PreviewError.failed(ExplorerError(.corrupt, url: url))
                }
            }
            let size = CGSize(width: image.width, height: image.height)
            return ImagePreviewContent(item: item, image: QOIDecoder.downsample(image, maximumPixelSize: maximum), pixelSize: size, frameDelays: [],
                                       pageCount: 1, profileName: nil, hasAlpha: true, isPhoto: false, description: nil,
                                       decodedPixelSize: maximum, isRaw: false, isQOI: true)
        }
        return try await PreviewWork.shared.run { flag -> ImagePreviewContent in
            guard let source = ImageDecoding.source(for: url), CGImageSourceGetCount(source) > 0 else {
                throw PreviewError.failed(ExplorerError(.corrupt, url: url))
            }
            let primary = CGImageSourceGetPrimaryImageIndex(source)
            let properties = ImageDecoding.properties(of: source, at: primary)
            let pixelSize = ImageDecoding.orientedPixelSize(properties)
            try flag.check()
            // Never decode more pixels than the image has (no upscaling).
            let edge = min(maximum, Int(max(pixelSize.width, pixelSize.height)))
            guard let image = ImageDecoding.image(from: source, at: primary, maximumPixelSize: max(1, edge), preferEmbedded: isRaw) else {
                throw PreviewError.failed(ExplorerError(.corrupt, url: url))
            }
            let paged = ImageDecoding.isPaged(source)
            return ImagePreviewContent(
                item: item, image: image,
                pixelSize: pixelSize == .zero ? CGSize(width: image.width, height: image.height) : pixelSize,
                frameDelays: paged ? [] : ImageDecoding.frameDelays(of: source),
                pageCount: paged ? CGImageSourceGetCount(source) : 1,
                profileName: ImageDecoding.profileName(properties), hasAlpha: ImageDecoding.hasAlpha(properties),
                isPhoto: ImageDecoding.isPhoto(properties), description: ImageDescription.read(url: url, source: source),
                decodedPixelSize: max(1, edge), isRaw: isRaw, isQOI: false
            )
        }
    }

    /// Decodes one page or frame (page stepper, animation, zoom). Synchronous.
    static func decode(url: URL, index: Int, maximumPixelSize: Int, preferEmbedded: Bool) -> CGImage? {
        guard let source = ImageDecoding.source(for: url), index < CGImageSourceGetCount(source) else { return nil }
        return ImageDecoding.image(from: source, at: index, maximumPixelSize: maximumPixelSize, preferEmbedded: preferEmbedded)
    }
}
