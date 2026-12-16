import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation
import UniformTypeIdentifiers

/// The shared caches warmed together with the spare window (VIEWS-G221): the type icons of the
/// most common types at 16, 32 and 64 pt in the current appearance, the SF Symbols of the
/// command bar, the locations and the sidebar, and the String Catalog tables of the command titles and the
/// drop descriptions (the spare window itself builds the sidebar model and the chrome's and the
/// browser view's tables). Quick Look UI, PDFKit, AVFoundation, Vision and Foundation Models stay
/// unloaded.
///
/// The work runs in slices that each stay well below a frame (16 ms): icons render one at a time
/// on a utility task off the main actor, symbols resolve in groups on the main actor between
/// yields. ``trimToIdleSize()`` gives the memory back when window preloading is turned off
/// (VIEWS-G220).
final class CachePrewarmer {
    /// What a warming pass did.
    struct Report: Hashable, Sendable {
        /// Type icons rendered or found in the cache.
        var typeIcons = 0
        /// Symbols resolved.
        var symbols = 0
        /// Strings resolved (one table lookup each).
        var strings = 0
    }

    /// The point sizes of the item views' common icon sizes (Details and List, Tiles and Content,
    /// Medium icons).
    nonisolated static let pointSizes: [CGFloat] = [16, 32, 64]

    /// The ~50 most common types in folders: documents, images, media, archives, code, apps.
    static var commonTypes: [UTType] {
        var types: [UTType] = [
            .folder, .directory, .volume, .applicationBundle, .package, .aliasFile, .symbolicLink, .data, .item,
            .plainText, .utf8PlainText, .rtf, .rtfd, .pdf, .html, .xml, .json, .yaml, .commaSeparatedText, .tabSeparatedText, .log,
            .png, .jpeg, .heic, .gif, .tiff, .bmp, .svg, .rawImage, .image, .icns,
            .mpeg4Movie, .quickTimeMovie, .movie, .mp3, .mpeg4Audio, .wav, .aiff,
            .zip, .gzip, .bz2, .diskImage, .archive,
            .swiftSource, .cSource, .cHeader, .pythonScript, .shellScript, .javaScript, .sourceCode, .unixExecutable,
            .font, .epub, .vCard, .emailMessage, .calendarEvent,
        ]
        let byExtension = ["docx", "xlsx", "pptx", "doc", "xls", "ppt", "pages", "numbers", "key", "md", "dmg", "pkg", "7z", "tar"]
        for name in byExtension {
            if let type = UTType(filenameExtension: name), !types.contains(type) { types.append(type) }
        }
        return types
    }

    /// The symbols resolved per main-actor slice.
    static let symbolsPerSlice = 24

    private let iconService: IconService
    /// The icon cache use before the first pass (the idle size ``trimToIdleSize()`` returns to).
    private var idleIconBytes: Int?
    /// Whether a pass filled the caches since the last trim.
    private(set) var isWarm = false
    /// The warming pass in flight.
    private var pass: Task<Report, Never>?
    /// The last finished pass (tests, diagnostics).
    private(set) var lastReport: Report?

    /// A prewarmer over the app's icon service.
    init(iconService: IconService) {
        self.iconService = iconService
    }

    /// Warms the caches (a pass already running is awaited instead of starting another).
    @discardableResult
    func warm(appearance: NSAppearance? = nil, scale: CGFloat? = nil) async -> Report {
        if let pass { return await pass.value }
        if isWarm, let lastReport { return lastReport }
        if idleIconBytes == nil { idleIconBytes = iconService.cacheUsage.bytes }
        let iconAppearance = IconAppearance(appearance ?? NSApp.effectiveAppearance)
        let backingScale = scale ?? NSScreen.main?.backingScaleFactor ?? 2
        let service = iconService
        let types = Self.commonTypes
        let task = Task<Report, Never> {
            var report = Report()
            report.typeIcons = await Self.warmTypeIcons(service, types: types, appearance: iconAppearance, scale: backingScale)
            report.symbols = await Self.warmSymbols()
            report.strings = Self.warmStrings()
            return report
        }
        pass = task
        let report = await task.value
        pass = nil
        lastReport = report
        isWarm = true
        return report
    }

    /// Gives back what the passes added: the icon cache returns to its size before warming
    /// (VIEWS-G220). Item views keep the images they show; icons are rendered again when needed.
    func trimToIdleSize() {
        pass?.cancel()
        guard isWarm else { return }
        isWarm = false
        if iconService.cacheUsage.bytes > (idleIconBytes ?? 0) {
            iconService.clearCache()
        }
        Log.app.debug("Prewarmed caches trimmed to their idle size")
    }

    /// Renders the type icons one at a time off the main actor (each render is well below 1 ms
    /// after the type's image is loaded).
    private nonisolated static func warmTypeIcons(_ service: IconService, types: [UTType], appearance: IconAppearance, scale: CGFloat) async -> Int {
        let sizes = pointSizes
        return await Task.detached(priority: .utility) {
            var count = 0
            for type in types {
                for size in sizes {
                    guard !Task.isCancelled else { return count }
                    if service.typeIcon(for: type, pointSize: size, scale: scale, appearance: appearance) != nil { count += 1 }
                    await Task.yield()
                }
            }
            return count
        }.value
    }

    /// The symbols a new window shows first: the command bar's default items, the locations of
    /// the navigation pane, the item kinds and the badges. Only these: resolving every symbol of
    /// the catalog loads about 20 MB of glyph data into the system's caches, which nothing gives
    /// back when preloading is turned off (measured, VIEWS-G220); context menus load theirs when
    /// they first open.
    static var newWindowSymbolNames: Set<String> {
        var names = Set(CommandBarLayout.defaultItems.map { SymbolCatalog.symbolName(for: $0) })
        let locations: [Location] = [.home, .thisMac, .network, .trash, .libraries, .gallery, .allTags, .folder(URL(fileURLWithPath: "/"))]
        names.formUnion(locations.map { SymbolCatalog.symbolName(for: $0) })
        names.formUnion(ItemKind.allCases.map { SymbolCatalog.symbolName(for: $0) })
        let badges: [IconBadge] = [.aliasArrow, .brokenLink, .dropBox, .noAccess, .locked, .quarantined, .shared, .hidden, .disconnected]
        names.formUnion(badges.map { SymbolCatalog.symbolName(for: $0) })
        return names
    }

    /// Resolves the symbols of ``newWindowSymbolNames``, a slice per main-actor turn.
    private static func warmSymbols() async -> Int {
        let names = newWindowSymbolNames.sorted()
        var count = 0
        for slice in stride(from: 0, to: names.count, by: symbolsPerSlice) {
            guard !Task.isCancelled else { return count }
            for name in names[slice..<min(slice + symbolsPerSlice, names.count)] {
                _ = SymbolCatalog.image(name)
                count += 1
            }
            await Task.yield()
        }
        return count
    }

    /// Loads the String Catalog tables the next window's menus and drags read first: the command
    /// titles (ExplorerCore) and the drop descriptions (ExplorerDesign).
    private static func warmStrings() -> Int {
        var count = 0
        for descriptor in CommandCatalog.descriptors.prefix(40) {
            _ = descriptor.title(for: .standard)
            count += 1
        }
        for operation in [DropDescription.Operation.move, .copy, .createAlias] {
            _ = DropDescription(operation: operation, destinationName: "").text
            count += 1
        }
        return count
    }
}
