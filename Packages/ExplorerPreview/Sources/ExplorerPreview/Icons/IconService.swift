import AppKit
import CoreGraphics
import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// Where system icons come from; tests inject a counting fake (VIEW-150: "1,000 files of one
/// type call the per-type icon API once"; "a folder's custom icon is not read on a network
/// volume").
public protocol IconSource: Sendable {
    /// The icon of a content type (`NSWorkspace.icon(for:)`).
    func typeIcon(for type: UTType) -> NSImage
    /// The icon of a file, including custom icons and the alias arrow (`NSWorkspace.icon(forFile:)`).
    func fileIcon(forPath path: String) -> NSImage
    /// The application that opens a content type by default (VIEW-103).
    func defaultApplication(for type: UTType) -> URL?
}

/// `NSWorkspace` icons. `NSWorkspace` icon lookups are thread-safe; the service calls them on
/// its own serial queue (TAB-020: off the main actor).
public struct WorkspaceIconSource: IconSource {
    /// The system icon source.
    public init() {}

    public func typeIcon(for type: UTType) -> NSImage { NSWorkspace.shared.icon(for: type) }

    public func fileIcon(forPath path: String) -> NSImage { NSWorkspace.shared.icon(forFile: path) }

    public func defaultApplication(for type: UTType) -> URL? { NSWorkspace.shared.urlForApplication(toOpen: type) }
}

/// System icons with badges for every surface (VIEW-150, VIEW-160, NAV-G021, TAB-020).
///
/// - Plain documents use the icon of their type, cached per type × size × scale × appearance ×
///   badges (one `NSWorkspace` call per type for any number of files).
/// - Only items that can carry their own icon (applications, items with the custom-icon flag,
///   volumes) and Finder aliases (whose system icon has the arrow) read the file's icon, and
///   custom icons are skipped where the volume policy disallows them (network volumes,
///   `view.network.customIcons`).
/// - FAT, exFAT and NTFS volumes without a `.VolumeIcon.icns` show the image their
///   `autorun.inf` names (`icon=`, DEV-026).
/// - Symbolic links, `.lnk` and `.url` get the drawn arrow; write-only folders the drop-box
///   badge and no-access folders the red badge; the cache key includes the access class, so two
///   folders of the same type but different access classes get different icons.
/// - The cache is limited to 32 MB (VIEWS-G282).
///
/// Dimming of cut and hidden items is done by the views.
public final class IconService: Sendable {
    /// Counters for tests and diagnostics.
    public struct Statistics: Sendable, Hashable {
        /// Calls of the per-type icon API.
        public var typeIconLoads = 0
        /// Calls of the per-file icon API.
        public var fileIconLoads = 0
        /// Requests served from the cache.
        public var cacheHits = 0
        /// Rendered images (misses).
        public var renders = 0
    }

    private enum CacheKey: Hashable {
        case type(identifier: String, badges: [IconBadge], pixels: Int, scale: CGFloat, appearance: IconAppearance)
        case file(path: String, modified: Date?, badges: [IconBadge], pixels: Int, scale: CGFloat, appearance: IconAppearance)
        case badge(IconBadge, pixels: Int, scale: CGFloat, appearance: IconAppearance)
    }

    private struct TagDotsKey: Hashable {
        var colors: [TagColor]
        var pixels: Int
        var scale: CGFloat
        var appearance: IconAppearance
    }

    private struct State {
        var cache: ByteLimitedCache<CacheKey, IconImage>
        /// The resolution-independent source images of content types (few hundred entries at most).
        var typeImages: [String: NSImage] = [:]
        /// Rendered tag dot strips (a few kilobytes each, bounded by ``tagDotsLimit``).
        var tagDots: [TagDotsKey: TagDotsImage] = [:]
        var stats = Statistics()
    }

    /// The most tag dot strips kept (every colour combination at a few sizes).
    static let tagDotsLimit = 512

    private let source: any IconSource
    private let state: Mutex<State>
    private let queue: BlockingWorkQueue

    /// The icon a volume shows instead of its system icon: the `autorun.inf` icon of Windows
    /// drives (DEV-026). Tests inject their own reader.
    private let volumeIconOverride: @Sendable (URL) -> NSImage?

    /// Creates the service. `source` provides the system icons (tests inject a counting fake);
    /// `byteLimit` bounds the rendered-icon cache (32 MB, VIEWS-G282); `volumeIconOverride`
    /// replaces the reader of the `autorun.inf` icon of FAT, exFAT and NTFS volumes (DEV-026).
    public init(source: any IconSource = WorkspaceIconSource(), byteLimit: Int = PreviewMemoryBudget.iconCacheLimit,
                volumeIconOverride: (@Sendable (URL) -> NSImage?)? = nil) {
        self.source = source
        self.volumeIconOverride = volumeIconOverride ?? { AutorunIcon.image(forVolumeAt: $0) }
        self.state = Mutex(State(cache: ByteLimitedCache(limit: byteLimit)))
        self.queue = BlockingWorkQueue(label: "de.macexplorer.preview.icons", width: 2, qos: .userInitiated)
    }

    // MARK: - Icons

    /// The icon for a request, reading the file's own icon where it may have one. Runs off the
    /// calling actor. `nil` only when no bitmap could be allocated.
    public func icon(for request: IconRequest) async -> IconImage? {
        if let cached = cachedIcon(for: request) { return cached }
        let rendered = try? await queue.run { [self] _ in self.render(request) }
        return rendered ?? placeholderIcon(for: request)
    }

    /// The cached icon, `nil` when it has not been rendered yet.
    public func cachedIcon(for request: IconRequest) -> IconImage? {
        state.withLock { state in
            let image = state.cache.value(for: Self.cacheKey(for: request))
            if image != nil { state.stats.cacheHits += 1 }
            return image
        }
    }

    /// An icon that never touches the file: the cached icon, otherwise the type icon with the
    /// same badges. Use it synchronously while ``icon(for:)`` loads a custom icon.
    public func placeholderIcon(for request: IconRequest) -> IconImage? {
        if let cached = cachedIcon(for: request) { return cached }
        return renderTypeIcon(request)
    }

    /// The icon of a content type (synchronous; cheap after the first call per type).
    public func typeIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance, badges: [IconBadge] = []) -> IconImage? {
        renderTypeIcon(IconRequest(contentType: type, kind: type.conforms(to: .folder) ? .folder : .file, pointSize: pointSize,
                                   scale: scale, appearance: appearance, overlays: badges))
    }

    /// A badge on its own, for item views that lay badges over icons and thumbnails (VIEW-160,
    /// VIEW-165). `pointSize` is the badge edge (see ``IconBadgeLayout/badgeEdge(forIconEdge:)``).
    public func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance = .light) -> IconImage? {
        let key = CacheKey.badge(badge, pixels: Int((pointSize * scale).rounded()), scale: scale, appearance: appearance)
        if let cached = state.withLock({ $0.cache.value(for: key) }) { return cached }
        guard let image = IconRenderer.renderBadge(badge, pointSize: pointSize, scale: scale, appearance: appearance) else { return nil }
        let icon = IconImage(cgImage: image, pointSize: pointSize, scale: scale, badges: [badge])
        state.withLock { _ = $0.cache.insert(icon, for: key, cost: icon.cost) }
        return icon
    }

    /// Finder tag dots (VIEW-210) as one bitmap for surfaces that composite images (tab icons,
    /// menus, drag images); `nil` when no colour has a dot. `colors` usually comes from
    /// ``TagDotsLayout/colors(of:)``.
    public func tagDots(_ colors: [TagColor], diameter: CGFloat = 8, scale: CGFloat = 2, appearance: IconAppearance = .light) -> TagDotsImage? {
        let shown = Array(colors.filter { $0 != .none }.prefix(TagDotsLayout.maximumDots))
        guard !shown.isEmpty else { return nil }
        let key = TagDotsKey(colors: shown, pixels: Int((diameter * scale).rounded()), scale: scale, appearance: appearance)
        if let cached = state.withLock({ $0.tagDots[key] }) { return cached }
        guard let image = IconRenderer.renderTagDots(shown, diameter: diameter, scale: scale, appearance: appearance) else { return nil }
        let dots = TagDotsImage(cgImage: image, size: TagDotsLayout.size(dotCount: shown.count, diameter: diameter), scale: scale, colors: shown)
        state.withLock { state in
            if state.tagDots.count >= Self.tagDotsLimit { state.tagDots.removeAll(keepingCapacity: true) }
            state.tagDots[key] = dots
        }
        return dots
    }

    /// A thumbnail with badges composited (the details pane header, the navigation pane).
    public func composite(_ thumbnail: ThumbnailImage, pointSize: CGFloat, badges: [IconBadge], appearance: IconAppearance = .light) -> IconImage? {
        guard let image = IconRenderer.render(thumbnail.cgImage, pointSize: pointSize, scale: thumbnail.scale, appearance: appearance, badges: badges) else {
            return nil
        }
        return IconImage(cgImage: image, pointSize: pointSize, scale: thumbnail.scale, badges: badges)
    }

    /// The icon of the application that opens a content type by default, else the type icon
    /// (the small app icon on thumbnails, VIEW-103).
    public func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance = .light) async -> IconImage? {
        let source = source
        let appURL = try? await queue.run { _ in source.defaultApplication(for: type) }
        guard let appURL else { return typeIcon(for: type, pointSize: pointSize, scale: scale, appearance: appearance) }
        return await icon(for: IconRequest(url: appURL, contentType: .applicationBundle, kind: .package, mayHaveCustomIcon: true,
                                           pointSize: pointSize, scale: scale, appearance: appearance))
    }

    /// The icon of a folder location for tab icons and the address bar (TAB-020): the folder's
    /// own icon (custom and special-folder icons), loaded off the calling actor and cached per
    /// path and modification date. `overlays` adds badges such as ``IconBadge/disconnected``.
    public func locationIcon(for url: URL, pointSize: CGFloat = 16, scale: CGFloat = 2, appearance: IconAppearance = .light,
                             overlays: [IconBadge] = []) async -> IconImage? {
        let modified = await queue.probe { _ in FileProbe.modificationDate(url) }
        let isVolume = url.standardizedFileURL.path == "/" || url.deletingLastPathComponent().standardizedFileURL.path == "/Volumes"
        let request = IconRequest(url: url, contentType: isVolume ? .volume : .folder, kind: isVolume ? .volume : .folder, mayHaveCustomIcon: true,
                                  pointSize: pointSize, scale: scale, appearance: appearance, overlays: overlays, modificationDate: modified)
        return await icon(for: request)
    }

    // MARK: - Maintenance

    /// The current cache use in bytes.
    public var cacheUsage: (bytes: Int, limit: Int, count: Int) {
        state.withLock { ($0.cache.totalCost, $0.cache.limit, $0.cache.count) }
    }

    /// Empties the cache (appearance change, memory pressure).
    public func clearCache() {
        state.withLock { state in
            state.cache.removeAll()
            state.typeImages.removeAll()
            state.tagDots.removeAll()
        }
    }

    /// Forgets the per-file icon of an item (its custom icon changed).
    public func invalidate(_ url: URL) {
        let path = url.standardizedFileURL.path
        state.withLock { state in
            state.cache.removeAll { key, _ in
                if case .file(let keyPath, _, _, _, _, _) = key { return keyPath == path }
                return false
            }
        }
    }

    /// Handles memory pressure: warning halves the cache, critical empties it (VIEWS-G284).
    public func handleMemoryPressure(_ level: PreviewMemoryPressure) {
        state.withLock { state in
            switch level {
            case .normal: break
            case .warning: state.cache.evict(toFit: state.cache.limit / 2)
            case .critical:
                state.cache.removeAll()
                state.typeImages.removeAll()
                state.tagDots.removeAll()
            }
        }
    }

    /// The counters.
    public var statistics: Statistics { state.withLock { $0.stats } }

    // MARK: - Rendering

    private static func cacheKey(for request: IconRequest) -> CacheKey {
        let badges = request.intrinsicBadges
        if request.usesFileIcon, let url = request.url {
            return .file(path: url.standardizedFileURL.path, modified: request.modificationDate, badges: badges, pixels: request.pixelSize,
                         scale: request.scale, appearance: request.appearance)
        }
        return .type(identifier: typeIdentifier(for: request), badges: badges, pixels: request.pixelSize, scale: request.scale,
                     appearance: request.appearance)
    }

    private static func typeIdentifier(for request: IconRequest) -> String {
        switch request.kind {
        case .folder, .archiveFolder: return (request.contentType?.conforms(to: .folder) == true ? request.contentType : UTType.folder)?.identifier ?? UTType.folder.identifier
        case .volume: return UTType.volume.identifier
        default: return (request.contentType ?? .data).identifier
        }
    }

    private func render(_ request: IconRequest) -> IconImage? {
        guard request.usesFileIcon, let url = request.url else { return renderTypeIcon(request) }
        #if DEBUG
        // TAB-020: reading an item's own icon touches the file system and never runs on the main thread.
        dispatchPrecondition(condition: .notOnQueue(.main))
        #endif
        let key = Self.cacheKey(for: request)
        var image = source.fileIcon(forPath: url.path)
        // DEV-026: a Windows drive without its own volume icon shows its autorun.inf icon.
        if request.kind == .volume, let autorun = volumeIconOverride(url) { image = autorun }
        let badges = request.intrinsicBadges
        return state.withLock { state in
            state.stats.fileIconLoads += 1
            if let cached = state.cache.value(for: key) { return cached }
            return Self.store(image, request: request, badges: badges, key: key, in: &state)
        }
    }

    private func renderTypeIcon(_ request: IconRequest) -> IconImage? {
        var request = request
        // Without a URL the request never reads the file (aliases get the drawn arrow).
        request.url = nil
        request.mayHaveCustomIcon = false
        let key = Self.cacheKey(for: request)
        let identifier = Self.typeIdentifier(for: request)
        let badges = request.intrinsicBadges
        return state.withLock { state in
            if let cached = state.cache.value(for: key) {
                state.stats.cacheHits += 1
                return cached
            }
            let image: NSImage
            if let known = state.typeImages[identifier] {
                image = known
            } else {
                image = source.typeIcon(for: UTType(identifier) ?? .data)
                state.typeImages[identifier] = image
                state.stats.typeIconLoads += 1
            }
            return Self.store(image, request: request, badges: badges, key: key, in: &state)
        }
    }

    private static func store(_ image: NSImage, request: IconRequest, badges: [IconBadge], key: CacheKey, in state: inout State) -> IconImage? {
        state.stats.renders += 1
        guard let rendered = IconRenderer.render(image, pointSize: request.pointSize, scale: request.scale, appearance: request.appearance, badges: badges) else {
            Log.preview.error("Could not allocate an icon bitmap of \(request.pixelSize, privacy: .public) pixels")
            return nil
        }
        let icon = IconImage(cgImage: rendered, pointSize: request.pointSize, scale: request.scale, badges: badges)
        state.cache.insert(icon, for: key, cost: icon.cost)
        return icon
    }
}
