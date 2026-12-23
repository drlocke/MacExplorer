import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerPreview
import Foundation
import UniformTypeIdentifiers

/// The icons of the Properties windows: the item's icon (a thumbnail for images, PANE-109), a
/// stack for multiple items, and app icons of "Opens with".
@MainActor
enum PropertiesIcons {
    /// The icon edge of the General tab.
    static let headerSize: CGFloat = 32

    /// The icon of an item: its thumbnail for images, else its real icon (off the main actor).
    static func icon(for entry: PropertiesEntry, pointSize: CGFloat, appearance: NSAppearance, environment: DialogEnvironment) async -> NSImage {
        guard let provider = environment.imageProvider, let item = entry.item else {
            return typeIcon(for: entry, pointSize: pointSize)
        }
        if entry.contentType?.conforms(to: .image) == true {
            let request = ThumbnailRequest(url: item.url, contentType: item.contentType, modificationDate: item.dateModified, fileSize: item.size,
                                           pointSize: pointSize, scale: 2)
            if let image = await provider.thumbnail(for: request).image {
                return NSImage(cgImage: image.cgImage, size: NSSize(width: pointSize, height: pointSize))
            }
        }
        let request = IconRequest(item: item, pointSize: pointSize, scale: 2, appearance: IconAppearance(appearance))
        if let image = await provider.icon(for: request) ?? provider.placeholderIcon(for: request) {
            return image.makeNSImage()
        }
        return typeIcon(for: entry, pointSize: pointSize)
    }

    /// The generic icon of the item's type (no file access).
    static func typeIcon(for entry: PropertiesEntry, pointSize: CGFloat) -> NSImage {
        let type: UTType = entry.isFolderLike ? .folder : (entry.contentType ?? .data)
        let image = NSWorkspace.shared.icon(for: type)
        image.size = NSSize(width: pointSize, height: pointSize)
        return image
    }

    /// The multiple-items icon (a stack of documents, PANE-142).
    static func multipleItemsIcon(pointSize: CGFloat) -> NSImage {
        let image = SymbolCatalog.image("doc.on.doc", accessibilityDescription: nil, pointSize: pointSize * 0.8)
        image.size = NSSize(width: pointSize, height: pointSize)
        return image
    }

    /// An app's icon at `pointSize`.
    static func applicationIcon(_ url: URL, pointSize: CGFloat = 16) -> NSImage {
        // Launch Services icons are cached by the system; reading one does not block (lint:allow).
        let image = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        image.size = NSSize(width: pointSize, height: pointSize)
        return image
    }
}

public extension PropertiesDataSource {
    /// The spoken description of a picture (A11Y-G122): its embedded accessibility caption, else
    /// the IPTC/XMP description or title, else the Finder comment; `nil` without one. The
    /// metadata is read on a private queue; a cloud-only file is not downloaded (DEV-067).
    func imageDescription(of url: URL) async -> String? {
        await withCheckedContinuation { continuation in
            PropertiesImageDescriptions.queue.async {
                let description = withIOPolicy(.doNotMaterialize) { ImageDescription.read(url: url) }
                let text = description?.text.trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: text?.isEmpty == false ? text : nil)
            }
        }
    }
}

/// The queue that reads image metadata for the Properties header (blocking file I/O never runs
/// on the main thread or the cooperative pool).
nonisolated enum PropertiesImageDescriptions {
    static let queue = DispatchQueue(label: "de.macexplorer.dialogs.imageDescriptions", qos: .userInitiated)
}
