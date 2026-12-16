import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// The contents summary of a folder (PANE-097, `view.preview.folderContents` on): the item
/// count and a mosaic of the first nine image thumbnails.
public struct FolderSummaryContent: PreviewContent {
    public let providerID: PreviewProviderID = .folder
    public var item: PreviewItem
    /// The number of visible (non-hidden) items; `nil` inside dataless folders (VIEWS-G274).
    public var itemCount: Int?
    public var thumbnails: [ThumbnailImage]

    /// "%lld items".
    public var countText: String {
        guard let itemCount else { return "—" }
        return loc("preview.folder.items \(itemCount)")
    }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        FolderSummaryViewController(content: self, context: context)
    }
}

/// The folder summary renderer (PANE-097).
public struct FolderSummaryProvider: PreviewProvider {
    public let id: PreviewProviderID = .folder
    public let thumbnailService: ThumbnailService
    /// The number of thumbnails in the mosaic.
    public static let mosaicCount = 9
    /// The edge of one mosaic thumbnail in points.
    public static let thumbnailPointSize: CGFloat = 96

    public init(thumbnailService: ThumbnailService) { self.thumbnailService = thumbnailService }
    public var displayName: String { loc("preview.previewer.folder") }

    public func canPreview(_ item: PreviewItem) -> Bool { item.isFolder }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let listing = try await PreviewWork.shared.run { _ -> (Int?, [URL]) in
            if FileProbe.isDataless(url) { return (nil, []) }
            let children = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isHiddenKey, .contentTypeKey],
                                                                         options: [.skipsHiddenFiles])
            let compare = NaturalCompare()
            let images = children.filter { child in
                guard let type = (try? child.resourceValues(forKeys: [.contentTypeKey]))?.contentType else { return false }
                return type.conforms(to: .image)
            }.sorted { compare.compare($0.lastPathComponent, $1.lastPathComponent) == .orderedAscending }
            return (children.count, Array(images.prefix(Self.mosaicCount)))
        }
        var thumbnails: [ThumbnailImage] = []
        for image in listing.1 {
            try Task.checkCancellation()
            let request = ThumbnailRequest(url: image, pointSize: Self.thumbnailPointSize, scale: context.scale, priority: .visible,
                                           volumeClass: item.volumeClass)
            if let thumbnail = await thumbnailService.thumbnail(for: request).image { thumbnails.append(thumbnail) }
        }
        return FolderSummaryContent(item: item, itemCount: listing.0, thumbnails: thumbnails)
    }
}

@MainActor
final class FolderSummaryViewController: PreviewContentViewController {
    let content: FolderSummaryContent
    private(set) var countLabel: NSTextField!
    private(set) var imageViews: [NSImageView] = []

    init(content: FolderSummaryContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let container = PreviewContainerView()
        let icon = NSImageView()
        icon.image = NSWorkspace.shared.icon(for: .folder)
        icon.setAccessibilityElement(false)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let name = PreviewUI.label(content.item.displayName, font: .boldSystemFont(ofSize: NSFont.systemFontSize), color: .labelColor, lines: 2)
        countLabel = PreviewUI.label(content.countText)
        let grid = NSGridView(numberOfColumns: 3, rows: 0)
        grid.rowSpacing = 6
        grid.columnSpacing = 6
        var row: [NSView] = []
        for thumbnail in content.thumbnails {
            let view = NSImageView()
            view.image = NSImage(cgImage: thumbnail.cgImage, size: thumbnail.pointSize)
            view.imageScaling = .scaleProportionallyDown
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalToConstant: 88).isActive = true
            view.heightAnchor.constraint(equalToConstant: 88).isActive = true
            view.setAccessibilityElement(false)
            imageViews.append(view)
            row.append(view)
            if row.count == 3 {
                grid.addRow(with: row)
                row = []
            }
        }
        if !row.isEmpty { grid.addRow(with: row + Array(repeating: NSGridCell.emptyContentView, count: 3 - row.count)) }
        let stack = NSStackView(views: [icon, name, countLabel, grid])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        container.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 24),
        ])
        container.setAccessibilityElement(true)
        container.setAccessibilityRole(.group)
        container.setAccessibilityLabel(loc("preview.accessibility.labelValue \(content.item.displayName) \(content.countText)"))
        view = container
    }
}

/// With rich previews off (PANE-096): the large thumbnail, else the icon, of any file.
public struct ThumbnailFallbackContent: PreviewContent {
    public let providerID: PreviewProviderID = .thumbnail
    public var item: PreviewItem
    public var image: CGImage
    public var pointSize: CGSize
    /// A real thumbnail (not the icon).
    public var isThumbnail: Bool

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        ThumbnailFallbackViewController(content: self, context: context)
    }
}

/// The thumbnail fallback renderer (PANE-096).
public struct ThumbnailFallbackProvider: PreviewProvider {
    public let id: PreviewProviderID = .thumbnail
    public let thumbnailService: ThumbnailService
    public let iconService: IconService

    public init(thumbnailService: ThumbnailService, iconService: IconService) {
        self.thumbnailService = thumbnailService
        self.iconService = iconService
    }

    public var displayName: String { loc("preview.previewer.thumbnail") }
    public var isRichPreview: Bool { false }

    public func canPreview(_ item: PreviewItem) -> Bool { true }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let edge = min(512, min(context.pointSize.width, context.pointSize.height) - 32)
        let request = ThumbnailRequest(itemID: item.id, url: item.url, contentType: item.contentType, modificationDate: item.modificationDate,
                                       fileSize: item.size, pointSize: max(64, edge), scale: context.scale, priority: .visible,
                                       volumeClass: item.volumeClass, isDataless: item.isDataless)
        if let thumbnail = await thumbnailService.thumbnail(for: request).image {
            return ThumbnailFallbackContent(item: item, image: thumbnail.cgImage, pointSize: thumbnail.pointSize, isThumbnail: true)
        }
        try Task.checkCancellation()
        let icon = await iconService.icon(for: IconRequest(url: item.url, contentType: item.contentType, kind: item.kind,
                                                           pointSize: 256, scale: context.scale, appearance: .light))
        guard let icon else { throw PreviewError.unsupported(.noRenderer) }
        return ThumbnailFallbackContent(item: item, image: icon.cgImage, pointSize: CGSize(width: icon.pointSize, height: icon.pointSize), isThumbnail: false)
    }
}

@MainActor
final class ThumbnailFallbackViewController: PreviewContentViewController {
    let content: ThumbnailFallbackContent
    private(set) var imageView: PreviewImageView!

    init(content: ThumbnailFallbackContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        let container = PreviewContainerView()
        let image = PreviewImageView()
        image.image = NSImage(cgImage: content.image, size: content.pointSize)
        image.imageScaling = .scaleProportionallyDown
        image.fileURL = content.item.url
        image.setAccessibilityElement(true)
        image.setAccessibilityRole(.image)
        image.setAccessibilityLabel(content.item.displayName)
        image.onDoubleClick = { [weak self] in
            guard let self else { return }
            self.context.open(self.content.item.url)
        }
        container.addSubview(image)
        image.pin(to: container, insets: NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
        imageView = image
        view = container
    }

    override var preferredFocusView: NSView? { imageView }
}
