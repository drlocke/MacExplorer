import CoreGraphics
import ExplorerCore
import ExplorerPreview
import Foundation
import UniformTypeIdentifiers

/// Where item views get icons, thumbnails and badges from. Production uses
/// ``PreviewImageProvider`` (ExplorerPreview's `IconService` and `ThumbnailService`); tests
/// inject a fake that renders solid images and counts requests.
public protocol ItemImageProviding: AnyObject, Sendable {
    /// An icon that never touches the file (cached or the type icon), for immediate display.
    func placeholderIcon(for request: IconRequest) -> IconImage?
    /// The icon, reading the file's own icon where it may have one (off the main actor).
    func icon(for request: IconRequest) async -> IconImage?
    /// The cached thumbnail, without generating (cell reuse).
    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage?
    /// The thumbnail, generated if needed.
    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome
    /// A badge image of edge `pointSize` (VIEW-160, VIEW-165).
    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage?
    /// The icon of the default application for a type (VIEW-103).
    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage?
}

/// The production image provider on ExplorerPreview's services.
public final class PreviewImageProvider: ItemImageProviding {
    /// The icon service.
    public let iconService: IconService
    /// The thumbnail service; `nil` disables thumbnails (icons only).
    public let thumbnailService: ThumbnailService?

    /// A provider.
    public init(iconService: IconService, thumbnailService: ThumbnailService?) {
        self.iconService = iconService
        self.thumbnailService = thumbnailService
    }

    public nonisolated func placeholderIcon(for request: IconRequest) -> IconImage? {
        iconService.placeholderIcon(for: request)
    }

    public nonisolated func icon(for request: IconRequest) async -> IconImage? {
        await iconService.icon(for: request)
    }

    public nonisolated func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? {
        thumbnailService?.cachedThumbnail(for: request)
    }

    public nonisolated func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome {
        guard let thumbnailService else { return .unavailable(.noThumbnail) }
        return await thumbnailService.thumbnail(for: request)
    }

    public nonisolated func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? {
        iconService.badge(badge, pointSize: pointSize, scale: scale, appearance: appearance)
    }

    public nonisolated func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? {
        await iconService.defaultApplicationIcon(for: type, pointSize: pointSize, scale: scale, appearance: appearance)
    }
}
