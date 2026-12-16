import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerPreview
import Foundation
import UniformTypeIdentifiers

/// Thumbnails of the "File Conflicts" rows (OPS-060): requested only for rows that are shown
/// (cell configuration), cached per file and date, de-duplicated while in flight. Without an
/// image provider the type icon is used.
public final class ConflictThumbnailLoader {
    /// The edge of the thumbnails.
    public static let pointSize: CGFloat = 48

    private struct Key: Hashable {
        var url: URL
        var date: Date?
        var size: Int64?
    }

    private let provider: (any ItemImageProviding)?
    private var cache: [Key: NSImage] = [:]
    private struct Rendered: Sendable {
        var image: CGImage
        var size: CGSize
    }

    private var inFlight: [Key: Task<Rendered?, Never>] = [:]
    /// The number of thumbnail requests sent to the provider (tests: only visible rows ask).
    public private(set) var requestCount = 0

    /// A loader over `provider`.
    public init(provider: (any ItemImageProviding)?) {
        self.provider = provider
    }

    /// The image to show at once: a cached thumbnail, else the type icon (no file access).
    public func placeholder(for url: URL, date: Date?, size: Int64?, isFolder: Bool) -> NSImage {
        if let cached = cache[Key(url: url, date: date, size: size)] { return cached }
        let type: UTType = isFolder ? .folder : (UTType(filenameExtension: url.pathExtension) ?? .data)
        let image = NSWorkspace.shared.icon(for: type)
        image.size = NSSize(width: Self.pointSize, height: Self.pointSize)
        return image
    }

    /// Whether a thumbnail is cached.
    public func hasCachedThumbnail(for url: URL, date: Date?, size: Int64?) -> Bool {
        cache[Key(url: url, date: date, size: size)] != nil
    }

    /// Loads the thumbnail (or the file's icon) off the main actor.
    public func thumbnail(for url: URL, date: Date?, size: Int64?, isFolder: Bool, scale: CGFloat, appearance: NSAppearance) async -> NSImage? {
        let key = Key(url: url, date: date, size: size)
        if let cached = cache[key] { return cached }
        if let task = inFlight[key] { return await task.value.map { NSImage(cgImage: $0.image, size: $0.size) } }
        guard let provider else { return nil }
        requestCount += 1
        let pointSize = Self.pointSize
        let iconAppearance = IconAppearance(appearance)
        let task = Task<Rendered?, Never> {
            if !isFolder {
                let request = ThumbnailRequest(url: url, modificationDate: date, fileSize: size, pointSize: pointSize, scale: scale, priority: .visible)
                if let image = await provider.thumbnail(for: request).image {
                    return Rendered(image: image.cgImage, size: image.pointSize)
                }
            }
            let iconRequest = IconRequest(url: url, contentType: isFolder ? .folder : UTType(filenameExtension: url.pathExtension),
                                          kind: isFolder ? .folder : .file, pointSize: pointSize, scale: scale, appearance: iconAppearance,
                                          modificationDate: date)
            guard let icon = await provider.icon(for: iconRequest) else { return nil }
            return Rendered(image: icon.cgImage, size: CGSize(width: icon.pointSize, height: icon.pointSize))
        }
        inFlight[key] = task
        let rendered = await task.value
        inFlight[key] = nil
        guard let rendered else { return nil }
        let image = NSImage(cgImage: rendered.image, size: rendered.size)
        cache[key] = image
        return image
    }
}
