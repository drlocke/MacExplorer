import CoreGraphics
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// How urgently a thumbnail is needed (VIEW-157, VIEWS-G272). Visible items go first, then
/// the prefetch window (local volumes only), then everything else.
public enum ThumbnailPriority: Int, Sendable, Hashable, Comparable, CaseIterable {
    case background = 0
    case prefetch = 1
    case visible = 2

    public static func < (lhs: ThumbnailPriority, rhs: ThumbnailPriority) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// How the thumbnail is drawn.
public enum ThumbnailStyle: String, Sendable, Hashable, CaseIterable {
    /// Chosen from the content type: images and videos bare, documents as pages.
    case automatic
    /// The bare image without page border or shadow (images, videos, VIEW-151).
    case bare
    /// A page with border and shadow (PDF, Office, iWork, text, VIEW-153): Quick Look icon mode.
    case document

    /// The concrete style for a content type.
    public func resolved(for contentType: UTType?) -> ThumbnailStyle {
        guard self == .automatic else { return self }
        guard let contentType else { return .document }
        if contentType.conforms(to: .image) || contentType.conforms(to: .movie) || contentType.conforms(to: .audiovisualContent) {
            return .bare
        }
        if contentType.conforms(to: .threeDContent) || contentType.conforms(to: .font) { return .bare }
        return .document
    }
}

/// One thumbnail request of an item view, Gallery, the details pane or the preview pane.
///
/// Thumbnails are requested at the displayed pixel size only (VIEWS-G282): `pointSize` is the
/// edge of the square the thumbnail is fitted into, `scale` the backing scale factor.
public struct ThumbnailRequest: Sendable, Hashable {
    /// The item's identity (one size per item is kept in the cache).
    public var itemID: ItemID
    public var url: URL
    public var contentType: UTType?
    /// The modification date and size: a changed file gets a new thumbnail (VIEW-157).
    public var modificationDate: Date?
    public var fileSize: Int64?
    public var pointSize: CGFloat
    public var scale: CGFloat
    public var priority: ThumbnailPriority
    public var style: ThumbnailStyle
    /// The performance class of the item's volume (VIEWS-G270).
    public var volumeClass: VolumeClass
    /// The mount point path of the item's volume (per-volume concurrency on network volumes).
    public var volumeID: String?
    /// A dataless cloud placeholder: only the provider's thumbnail may be used, no content is
    /// read (VIEW-158, PANE-080, VIEWS-G274).
    public var isDataless: Bool
    /// Also load the media duration for the video duration badge (VIEW-152).
    public var includesMediaDuration: Bool

    public init(
        itemID: ItemID? = nil, url: URL, contentType: UTType? = nil, modificationDate: Date? = nil, fileSize: Int64? = nil,
        pointSize: CGFloat, scale: CGFloat = 2, priority: ThumbnailPriority = .visible, style: ThumbnailStyle = .automatic,
        volumeClass: VolumeClass = .localFast, volumeID: String? = nil, isDataless: Bool = false, includesMediaDuration: Bool = false
    ) {
        self.itemID = itemID ?? ItemID(url: url)
        self.url = url
        self.contentType = contentType ?? FileProbe.contentTypeFromExtension(url)
        self.modificationDate = modificationDate
        self.fileSize = fileSize
        self.pointSize = max(1, pointSize)
        self.scale = max(1, scale)
        self.priority = priority
        self.style = style
        self.volumeClass = volumeClass
        self.volumeID = volumeID
        self.isDataless = isDataless
        self.includesMediaDuration = includesMediaDuration
    }

    /// A request for a view item.
    public init(
        item: FileItem, pointSize: CGFloat, scale: CGFloat, priority: ThumbnailPriority = .visible,
        volume: VolumeInfo? = nil, style: ThumbnailStyle = .automatic, includesMediaDuration: Bool = false
    ) {
        self.init(
            itemID: item.id, url: item.linkTarget ?? item.url, contentType: item.contentType, modificationDate: item.dateModified,
            fileSize: item.size, pointSize: pointSize, scale: scale, priority: priority, style: style,
            volumeClass: volume?.volumeClass ?? .localFast, volumeID: volume?.mountPoint.path,
            isDataless: item.flags.contains(.dataless) || item.cloudStatus == .cloudOnly,
            includesMediaDuration: includesMediaDuration
        )
    }

    /// The edge of the requested bitmap in pixels.
    public var pixelSize: Int { Int((pointSize * scale).rounded()) }

    /// The cache key of the request.
    public var key: ThumbnailKey {
        ThumbnailKey(itemID: itemID, modificationDate: modificationDate, fileSize: fileSize, pixelSize: pixelSize,
                     scale: scale, style: style.resolved(for: contentType))
    }

    /// Whether the network and slow-volume policy applies (VIEW-158, VIEWS-G273).
    public var usesNetworkPolicy: Bool { volumeClass.usesNetworkPolicy }
}

/// The cache identity of a thumbnail: item, modification date, size, pixel size, scale, style
/// (VIEW-157, VIEWS-G282).
public struct ThumbnailKey: Sendable, Hashable, CustomStringConvertible {
    public var itemID: ItemID
    public var modificationDate: Date?
    public var fileSize: Int64?
    public var pixelSize: Int
    public var scale: CGFloat
    public var style: ThumbnailStyle

    public init(itemID: ItemID, modificationDate: Date?, fileSize: Int64?, pixelSize: Int, scale: CGFloat, style: ThumbnailStyle) {
        self.itemID = itemID
        self.modificationDate = modificationDate
        self.fileSize = fileSize
        self.pixelSize = pixelSize
        self.scale = scale
        self.style = style
    }

    public var description: String { "\(itemID.rawValue)@\(pixelSize)px" }
}

/// How the thumbnail image was produced.
public enum ThumbnailSource: String, Sendable, Hashable {
    /// `QLThumbnailGenerator` (system and third-party thumbnail extensions, File Provider).
    case quickLook
    /// ImageIO (`CGImageSourceCreateThumbnailAtIndex`).
    case imageIO
    /// The first page of a PDF (Core Graphics PDF renderer, the engine behind PDFKit).
    case pdf
    /// A video frame from AVFoundation.
    case videoFrame
    /// Embedded audio artwork.
    case audioArtwork
    /// A rendered text page.
    case textPage
    /// A 3D model drawn by MacExplorer (STL, 3MF; VIEW-159).
    case model
    /// The preview image a document embeds (Pages, Keynote, Numbers, VIEW-153; 3MF, VIEW-159).
    case embeddedPreview
    /// A composite folder icon with contents previews (VIEW-155).
    case folderComposite
}

/// A generated thumbnail. `CGImage` is immutable and thread-safe.
public struct ThumbnailImage: Sendable, Hashable {
    public var cgImage: CGImage
    /// The scale the image was drawn for (pixel size = point size × scale).
    public var scale: CGFloat
    public var source: ThumbnailSource
    /// Whether the image is a page with border and shadow (document style).
    public var isDocumentStyle: Bool
    /// Whether Quick Look delivered only a low-quality representation.
    public var isLowQuality: Bool
    /// The media duration in seconds (videos, when requested), for the duration badge.
    public var mediaDuration: Double?

    public init(cgImage: CGImage, scale: CGFloat, source: ThumbnailSource, isDocumentStyle: Bool = false,
                isLowQuality: Bool = false, mediaDuration: Double? = nil) {
        self.cgImage = cgImage
        self.scale = max(1, scale)
        self.source = source
        self.isDocumentStyle = isDocumentStyle
        self.isLowQuality = isLowQuality
        self.mediaDuration = mediaDuration
    }

    /// The size in points.
    public var pointSize: CGSize { CGSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale) }

    /// The memory cost: bytes per row × height (VIEWS-G282).
    public var cost: Int { cgImage.bytesPerRow * cgImage.height }

    /// The duration badge text ("3:12"), `nil` without a duration.
    public var durationText: String? { mediaDuration.map(MediaDurationFormatter.string(seconds:)) }

    public static func == (lhs: ThumbnailImage, rhs: ThumbnailImage) -> Bool {
        lhs.cgImage === rhs.cgImage && lhs.scale == rhs.scale && lhs.source == rhs.source
            && lhs.isDocumentStyle == rhs.isDocumentStyle && lhs.mediaDuration == rhs.mediaDuration
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(cgImage))
        hasher.combine(scale)
        hasher.combine(source)
    }
}

/// Why no thumbnail is shown: the view keeps the type icon (VIEW-157).
public enum ThumbnailUnavailableReason: Sendable, Hashable {
    /// "Always show icons, never thumbnails" is on (VIEW-100).
    case alwaysShowIcons
    /// "Show thumbnails" is off for network and slow volumes (VIEW-158).
    case networkThumbnailsOff
    /// No generator produced a thumbnail for this format (type icon, VIEW-152/VIEW-154).
    case noThumbnail
    /// A dataless cloud file without a provider thumbnail: type icon with a cloud badge (PANE-080).
    case cloudOnly
    /// The request was cancelled (the item left the visible and prefetch window).
    case cancelled
    /// Generation failed (unreadable, corrupt, encrypted PDF).
    case failed(ExplorerError)
}

/// The result of a thumbnail request.
public enum ThumbnailOutcome: Sendable, Hashable {
    case thumbnail(ThumbnailImage)
    case unavailable(ThumbnailUnavailableReason)

    /// The image, if one was produced.
    public var image: ThumbnailImage? {
        if case .thumbnail(let image) = self { return image }
        return nil
    }

    /// Whether the view should show the cloud badge on the type icon (PANE-080, VIEW-158).
    public var showsCloudBadge: Bool {
        if case .unavailable(.cloudOnly) = self { return true }
        return false
    }
}

/// The global settings that decide whether thumbnails are requested at all.
///
/// The per-folder "Show icon preview" and the layout are resolved by Core's
/// `ViewSettingsResolver`; the service enforces the global vetoes itself so that no request is
/// ever generated while they apply (VIEW-100: 0 requests; VIEW-158).
public struct ThumbnailPolicy: Sendable, Hashable {
    /// `view.alwaysShowIcons` (VIEW-100).
    public var alwaysShowIcons: Bool
    /// `view.network.thumbnails` (VIEW-158).
    public var networkThumbnails: Bool
    /// `view.icons.folderContentPreviews` (VIEW-155).
    public var folderContentPreviews: Bool
    /// `view.network.folderPreviews` (VIEW-155, VIEWS-G273).
    public var networkFolderPreviews: Bool

    /// The policy; the defaults are the defaults of Appendix B.
    public init(alwaysShowIcons: Bool = false, networkThumbnails: Bool = true, folderContentPreviews: Bool = true, networkFolderPreviews: Bool = false) {
        self.alwaysShowIcons = alwaysShowIcons
        self.networkThumbnails = networkThumbnails
        self.folderContentPreviews = folderContentPreviews
        self.networkFolderPreviews = networkFolderPreviews
    }

    /// The policy from the settings.
    public init(settings: AppSettings) {
        self.init(
            alwaysShowIcons: settings.view.alwaysShowIcons, networkThumbnails: settings.view.networkThumbnails,
            folderContentPreviews: settings.view.iconsFolderContentPreviews, networkFolderPreviews: settings.view.networkFolderPreviews
        )
    }

    /// The veto for a request, `nil` when thumbnails may be generated.
    public func veto(for request: ThumbnailRequest) -> ThumbnailUnavailableReason? {
        if alwaysShowIcons { return .alwaysShowIcons }
        if request.usesNetworkPolicy, !networkThumbnails { return .networkThumbnailsOff }
        return nil
    }

    /// Whether folder contents previews may be composed on a volume class (VIEW-155).
    public func allowsFolderPreviews(on volumeClass: VolumeClass) -> Bool {
        guard !alwaysShowIcons, folderContentPreviews else { return false }
        return !volumeClass.usesNetworkPolicy || networkFolderPreviews
    }
}

/// Positional media durations for the duration badge: "0:05", "3:12", "1:02:03" (VIEW-152,
/// Appendix C §C.4.4).
public enum MediaDurationFormatter {
    /// The positional duration; non-finite or non-positive values read "0:00".
    public static func string(seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let hours = total / 3600, minutes = (total % 3600) / 60, secs = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%d:%02d", minutes, secs)
    }
}

extension FileProbe {
    /// The content type implied by the file name extension (no I/O).
    static func contentTypeFromExtension(_ url: URL) -> UTType? {
        let ext = url.pathExtension
        return ext.isEmpty ? nil : UTType(filenameExtension: ext)
    }
}
