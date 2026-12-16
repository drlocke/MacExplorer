import CoreGraphics
import ExplorerCore
import ExplorerDesign
import ExplorerPreview
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// Folder icons that show their contents (VIEW-155): ExplorerPreview's
/// `FolderThumbnailComposer` in production, a fake in tests.
public protocol FolderPreviewProviding: AnyObject, Sendable {
    /// The composite icon of a folder, or why it shows the plain folder.
    func preview(for request: FolderPreviewRequest) async -> FolderPreviewOutcome
}

extension FolderThumbnailComposer: FolderPreviewProviding {}

/// The image provider of the icon layouts with folder previews (VIEW-155): folders at 32 pt
/// and more get the composite of ``FolderPreviewProviding`` as their icon (a custom icon, a
/// folder with an access badge and aliases keep theirs); everything else comes from the wrapped
/// provider unchanged. A folder picture chosen in Properties ▸ Customize (PANE-139) is part of
/// the request, so the composite shows it. Composites are kept in a small cache so a reused cell
/// shows the composite at once instead of flashing the plain folder.
nonisolated final class FolderPreviewImageProvider: ItemImageProviding {
    /// The folder picture of a folder (Properties ▸ Customize, PANE-139), `nil` without one.
    typealias FolderPictureLookup = @Sendable (URL) async -> URL?

    /// The wrapped provider (icons, thumbnails, badges).
    let base: any ItemImageProviding
    /// The folder previews.
    let previews: any FolderPreviewProviding
    /// The volume of the folder shown (thumbnail concurrency and policy).
    let volume: VolumeInfo?
    /// Looks up folder pictures.
    let folderPicture: FolderPictureLookup?
    /// Only folders with a folder picture get a composite (Home tiles keep their folder icons
    /// otherwise).
    let picturesOnly: Bool
    /// The smallest icon that shows a preview (Medium icons).
    static let minimumPointSize: CGFloat = 32
    private let cache = Mutex<[CacheKey: (picture: URL?, image: IconImage)]>([:])
    private static let cacheLimit = 512

    private struct CacheKey: Hashable {
        var itemID: ItemID
        var modified: Date?
        var pixels: Int
        var appearance: IconAppearance
    }

    /// A provider over `base`.
    init(base: any ItemImageProviding, previews: any FolderPreviewProviding, volume: VolumeInfo?, folderPicture: FolderPictureLookup? = nil,
         picturesOnly: Bool = false) {
        self.base = base
        self.previews = previews
        self.volume = volume
        self.folderPicture = folderPicture
        self.picturesOnly = picturesOnly
    }

    /// Whether a request gets a folder preview.
    static func showsPreview(for request: IconRequest) -> Bool {
        request.kind == .folder && request.url != nil && request.pointSize >= minimumPointSize && !request.mayHaveCustomIcon
            && request.folderAccess == .normal && request.linkKind == nil
    }

    private func key(for request: IconRequest) -> CacheKey {
        CacheKey(itemID: request.url.map { ItemID(url: $0) } ?? ItemID(rawValue: ""), modified: request.modificationDate,
                 pixels: Int((request.pointSize * request.scale).rounded()), appearance: request.appearance)
    }

    func placeholderIcon(for request: IconRequest) -> IconImage? {
        if Self.showsPreview(for: request), let cached = cache.withLock({ $0[key(for: request)] }) { return cached.image }
        return base.placeholderIcon(for: request)
    }

    func icon(for request: IconRequest) async -> IconImage? {
        guard Self.showsPreview(for: request), let url = request.url else { return await base.icon(for: request) }
        let key = key(for: request)
        let picture = await folderPicture?(url)
        guard !Task.isCancelled else { return nil }
        if picturesOnly, picture == nil { return await base.icon(for: request) }
        if let cached = cache.withLock({ $0[key] }), cached.picture == picture { return cached.image }
        let outcome = await previews.preview(for: FolderPreviewRequest(
            itemID: key.itemID, folderURL: url, modificationDate: request.modificationDate, pointSize: request.pointSize, scale: request.scale,
            volumeClass: volume?.volumeClass ?? .localFast, hasCustomIcon: request.mayHaveCustomIcon, folderPicture: picture,
            appearance: request.appearance
        ))
        guard !Task.isCancelled else { return nil }
        guard let composite = outcome.image else { return await base.icon(for: request) }
        let image = IconImage(cgImage: composite.cgImage, pointSize: request.pointSize, scale: request.scale)
        cache.withLock { cache in
            if cache.count >= Self.cacheLimit { cache.removeAll() }
            cache[key] = (picture, image)
        }
        return image
    }

    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? {
        base.cachedThumbnail(for: request)
    }

    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome {
        await base.thumbnail(for: request)
    }

    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? {
        base.badge(badge, pointSize: pointSize, scale: scale, appearance: appearance)
    }

    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? {
        await base.defaultApplicationIcon(for: type, pointSize: pointSize, scale: scale, appearance: appearance)
    }
}
