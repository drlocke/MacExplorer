import AppKit
import CoreGraphics
import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// Lists the first children of a folder for folder previews; tests inject a counting fake
/// (VIEW-155: "on a network shim no child enumeration happens by default").
public protocol FolderChildListing: Sendable {
    /// The non-hidden children found within `budget` (the first batch only), in any order.
    func firstChildren(of folder: URL, budget: Duration, limit: Int) async -> [URL]
}

/// `FileManager` enumeration of direct children, hidden items skipped, stopped at the time
/// budget (50 ms) or the limit. Runs on a private queue with the dataless policy off.
public struct FileManagerFolderChildListing: FolderChildListing {
    public init() {}

    public func firstChildren(of folder: URL, budget: Duration, limit: Int) async -> [URL] {
        await PreviewWork.shared.probe { flag in
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: budget)
            guard let enumerator = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: [.contentTypeKey, .isHiddenKey],
                options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants, .skipsPackageDescendants], errorHandler: { _, _ in true }
            ) else { return [] }
            var children: [URL] = []
            while let child = enumerator.nextObject() as? URL {
                children.append(child)
                if children.count >= limit || clock.now >= deadline || flag.isCancelled { break }
            }
            return children
        }
    }
}

/// A folder preview request (VIEW-155).
public struct FolderPreviewRequest: Sendable, Hashable {
    public var itemID: ItemID
    public var folderURL: URL
    public var modificationDate: Date?
    public var pointSize: CGFloat
    public var scale: CGFloat
    public var volumeClass: VolumeClass
    /// The folder is a dataless cloud placeholder: nothing is enumerated (VIEWS-G274).
    public var isDataless: Bool
    /// The folder has a custom icon (PANE-140): it always wins, no preview.
    public var hasCustomIcon: Bool
    /// The folder picture chosen in Properties ▸ Customize (PANE-139); replaces the contents.
    public var folderPicture: URL?
    public var appearance: IconAppearance

    public init(
        itemID: ItemID? = nil, folderURL: URL, modificationDate: Date? = nil, pointSize: CGFloat, scale: CGFloat = 2,
        volumeClass: VolumeClass = .localFast, isDataless: Bool = false, hasCustomIcon: Bool = false, folderPicture: URL? = nil,
        appearance: IconAppearance = .light
    ) {
        self.itemID = itemID ?? ItemID(url: folderURL)
        self.folderURL = folderURL
        self.modificationDate = modificationDate
        self.pointSize = max(16, pointSize)
        self.scale = max(1, scale)
        self.volumeClass = volumeClass
        self.isDataless = isDataless
        self.hasCustomIcon = hasCustomIcon
        self.folderPicture = folderPicture
        self.appearance = appearance
    }

    /// The request for a folder item.
    public init(item: FileItem, pointSize: CGFloat, scale: CGFloat, volume: VolumeInfo? = nil, folderPicture: URL? = nil, appearance: IconAppearance = .light) {
        self.init(itemID: item.id, folderURL: item.url, modificationDate: item.dateModified, pointSize: pointSize, scale: scale,
                  volumeClass: volume?.volumeClass ?? .localFast, isDataless: item.flags.contains(.dataless),
                  hasCustomIcon: item.flags.contains(.customIcon), folderPicture: folderPicture, appearance: appearance)
    }

    /// The cache key: charged to the thumbnail budget (VIEWS-G282).
    var key: ThumbnailKey {
        ThumbnailKey(itemID: itemID, modificationDate: modificationDate, fileSize: folderPicture.map { Int64($0.path.hashValue) },
                     pixelSize: Int((pointSize * scale).rounded()), scale: scale, style: .bare)
    }
}

/// Why a folder shows the plain folder icon.
public enum FolderPreviewUnavailableReason: Sendable, Hashable {
    /// "Always show icons" or the folder-preview settings (VIEW-100, VIEW-155, VIEWS-G273).
    case disabled
    /// A custom folder icon wins (PANE-140).
    case customIcon
    /// A dataless folder is never enumerated (VIEWS-G274).
    case dataless
    /// No image, PDF or document inside (or only hidden ones).
    case noPreviewableContents
}

/// The outcome of a folder preview.
public enum FolderPreviewOutcome: Sendable, Hashable {
    case composite(ThumbnailImage)
    case plainFolder(FolderPreviewUnavailableReason)

    public var image: ThumbnailImage? {
        if case .composite(let image) = self { return image }
        return nil
    }
}

/// Folder icons with contents previews (VIEW-155): up to two thumbnails of contained images,
/// PDFs or documents (non-hidden, first by natural name) between the back and the front of the
/// macOS folder icon, so the icon stays a blue macOS folder.
public actor FolderThumbnailComposer {
    /// Counters for tests.
    public struct Statistics: Sendable, Hashable {
        public var requests = 0
        public var enumerations = 0
        public var composites = 0
        public var cacheHits = 0
    }

    private let thumbnailService: ThumbnailService
    private let iconSource: any IconSource
    private let listing: any FolderChildListing
    private let budget: Duration
    private var plain: [ThumbnailKey: FolderPreviewUnavailableReason] = [:]
    private var stats = Statistics()
    /// The number of children previewed.
    public static let previewCount = 2

    public init(thumbnailService: ThumbnailService, iconSource: any IconSource = WorkspaceIconSource(),
                listing: any FolderChildListing = FileManagerFolderChildListing(), enumerationBudget: Duration = .milliseconds(50)) {
        self.thumbnailService = thumbnailService
        self.iconSource = iconSource
        self.listing = listing
        self.budget = enumerationBudget
    }

    public var statistics: Statistics { stats }

    /// The folder preview of a request.
    public func preview(for request: FolderPreviewRequest) async -> FolderPreviewOutcome {
        stats.requests += 1
        if request.hasCustomIcon { return .plainFolder(.customIcon) }
        let policy = await thumbnailService.currentPolicy
        guard policy.allowsFolderPreviews(on: request.volumeClass) || (request.folderPicture != nil && !policy.alwaysShowIcons) else {
            return .plainFolder(.disabled)
        }
        if request.isDataless || FileProbe.isDataless(request.folderURL) { return .plainFolder(.dataless) }
        let key = request.key
        if let cached = thumbnailService.cache.image(for: key) {
            stats.cacheHits += 1
            return .composite(cached)
        }
        if let reason = plain[key] { return .plainFolder(reason) }

        var sources: [URL] = []
        if let picture = request.folderPicture {
            sources = [picture]
        } else {
            stats.enumerations += 1
            let children = await listing.firstChildren(of: request.folderURL, budget: budget, limit: 500)
            let compare = NaturalCompare()
            sources = children.filter(Self.isPreviewable).sorted { compare.compare($0.lastPathComponent, $1.lastPathComponent) == .orderedAscending }
                .prefix(Self.previewCount).map { $0 }
        }
        guard !sources.isEmpty else {
            plain[key] = .noPreviewableContents
            return .plainFolder(.noPreviewableContents)
        }
        var thumbnails: [ThumbnailImage] = []
        for source in sources {
            if Task.isCancelled { return .plainFolder(.disabled) }
            let childRequest = ThumbnailRequest(url: source, pointSize: request.pointSize * 0.55, scale: request.scale, priority: .visible,
                                                volumeClass: request.volumeClass)
            if let image = await thumbnailService.thumbnail(for: childRequest).image { thumbnails.append(image) }
        }
        guard !thumbnails.isEmpty else {
            plain[key] = .noPreviewableContents
            return .plainFolder(.noPreviewableContents)
        }
        let folderIcon = iconSource.typeIcon(for: .folder)
        guard let composite = Self.compose(folderIcon: UncheckedSendableBox(folderIcon), thumbnails: thumbnails, pointSize: request.pointSize,
                                           scale: request.scale, appearance: request.appearance) else {
            return .plainFolder(.noPreviewableContents)
        }
        let image = ThumbnailImage(cgImage: composite, scale: request.scale, source: .folderComposite)
        thumbnailService.cache.insert(image, for: key)
        stats.composites += 1
        return .composite(image)
    }

    /// Forgets the preview of a folder (its contents changed, VIEW-155).
    public func invalidate(folder: URL) {
        let itemID = ItemID(url: folder)
        thumbnailService.cache.removeItem(itemID)
        plain = plain.filter { $0.key.itemID != itemID }
    }

    /// Whether a child can appear on the folder icon: images, PDFs and documents.
    static func isPreviewable(_ url: URL) -> Bool {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension)
        guard let type else { return false }
        if type.conforms(to: .folder) || type.conforms(to: .directory) { return false }
        if type.conforms(to: .image) || type.conforms(to: .pdf) || type.conforms(to: .presentation) || type.conforms(to: .spreadsheet)
            || type.conforms(to: .rtf) || type.conforms(to: .compositeContent) { return true }
        return ["doc", "docx", "pages", "key", "numbers", "odt", "xlsx", "pptx", "rtfd"].contains(url.pathExtension.lowercased())
    }

    /// Draws the thumbnails between the back and the front of the folder icon.
    static func compose(folderIcon: UncheckedSendableBox<NSImage>, thumbnails: [ThumbnailImage], pointSize: CGFloat, scale: CGFloat,
                        appearance: IconAppearance) -> CGImage? {
        guard let context = IconRenderer.makeContext(pointSize: pointSize, scale: scale) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: pointSize, height: pointSize)
        IconRenderer.withAppKit(context, appearance: appearance) {
            // Back layer: the whole folder icon.
            folderIcon.value.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            // Contents: up to two thumbnails peeking out of the folder.
            let slot = CGRect(x: pointSize * 0.2, y: pointSize * 0.28, width: pointSize * 0.6, height: pointSize * 0.52)
            let angles: [CGFloat] = thumbnails.count > 1 ? [-7, 6] : [-3]
            let offsets: [CGFloat] = thumbnails.count > 1 ? [-pointSize * 0.09, pointSize * 0.09] : [0]
            for (index, thumbnail) in thumbnails.prefix(2).enumerated() {
                let size = CGSize(width: thumbnail.cgImage.width, height: thumbnail.cgImage.height)
                var frame = IconRenderer.aspectFit(size, in: slot.insetBy(dx: slot.width * 0.08, dy: slot.height * 0.04))
                frame.origin.x += offsets[index]
                context.saveGState()
                context.translateBy(x: frame.midX, y: frame.midY)
                context.rotate(by: angles[index] * .pi / 180)
                let centered = CGRect(x: -frame.width / 2, y: -frame.height / 2, width: frame.width, height: frame.height)
                context.setShadow(offset: CGSize(width: 0, height: -pointSize * 0.01), blur: pointSize * 0.03, color: CGColor(gray: 0, alpha: 0.35)) // lint:allow rendered thumbnail bitmap, not UI chrome
                context.setFillColor(CGColor(gray: 1, alpha: 1)) // lint:allow rendered thumbnail bitmap, not UI chrome
                context.fill(centered.insetBy(dx: -pointSize * 0.012, dy: -pointSize * 0.012))
                context.setShadow(offset: .zero, blur: 0, color: nil)
                context.draw(thumbnail.cgImage, in: centered)
                context.restoreGState()
            }
            // Front layer: the lower part of the folder icon covers the contents' bottom.
            context.saveGState()
            context.clip(to: CGRect(x: 0, y: 0, width: pointSize, height: pointSize * 0.5))
            folderIcon.value.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            context.restoreGState()
        }
        return context.makeImage()
    }
}
