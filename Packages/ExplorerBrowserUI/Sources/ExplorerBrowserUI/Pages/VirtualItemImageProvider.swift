import AppKit
import CoreGraphics
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers

/// The icons of virtual items (network hosts and shares, mapped drives, libraries, tags,
/// cameras and phones, virtual pins), rendered once per size and appearance:
///
/// - libraries, shares and mapped drives: the system folder icon with the item's SF Symbol
///   embossed on it, like the standard folders of macOS;
/// - files of a camera or phone: the icon of their type;
/// - everything else: the item's SF Symbol (``VirtualItems/symbolName(of:)``) in hierarchical
///   secondary colours;
///
/// dimmed with a red badge while disconnected and with a green badge while a share is
/// connected (DEV-043, DEV-052). The icon service is never asked for their `macexplorer-item:`
/// URLs; every other request goes to the wrapped provider. Thumbnail requests pass the tab's
/// ``ThumbnailGate``, which holds them while the tab is not in the foreground (TABS-G12). The
/// thumbnails of camera and phone files come from the device itself (``deviceThumbnail``,
/// DEV-028), never from the file system.
nonisolated final class VirtualItemImageProvider: ItemImageProviding {
    /// The wrapped provider (file icons, thumbnails, badges); `nil` renders virtual icons only.
    let base: (any ItemImageProviding)?
    /// The tab's thumbnail gate (`nil`: thumbnails always pass).
    let gate: ThumbnailGate?
    /// The thumbnail data of a file on a camera or phone (the Model's `DevicesModel`,
    /// DEV-028); `nil` without a device browser.
    let deviceThumbnail: (@Sendable (FileItem) async -> Data?)?
    private let cache = Mutex<[CacheKey: IconImage]>([:])
    private static let cacheLimit = 256

    /// How a virtual item is drawn.
    enum Style: Hashable, Sendable {
        /// The folder icon with an embossed symbol (`nil`: a plain folder).
        case folder(symbol: String?)
        /// An SF Symbol.
        case symbol(String)
        /// The icon of a content type.
        case type(String)
        /// A tag of All Tags: a dot in the tag's colour (colourless tags keep their symbol).
        case tag(TagColor)
    }

    private struct CacheKey: Hashable {
        var style: Style
        var status: VirtualItemStatus?
        var pixels: Int
        var appearance: IconAppearance
        var accent: UInt32
    }

    init(base: (any ItemImageProviding)?, gate: ThumbnailGate? = nil, deviceThumbnail: (@Sendable (FileItem) async -> Data?)? = nil) {
        self.base = base
        self.gate = gate
        self.deviceThumbnail = deviceThumbnail
    }

    /// Whether a request is for a virtual item.
    static func isVirtual(_ request: IconRequest) -> Bool {
        request.url?.scheme == VirtualItems.scheme
    }

    /// The symbol and status of a virtual item's request.
    static func symbol(of request: IconRequest) -> (name: String, status: VirtualItemStatus?)? {
        guard let url = request.url, url.scheme == VirtualItems.scheme else { return nil }
        let item = FileItem(url: url, name: "", displayName: "", kind: .virtual)
        let name = VirtualItems.symbolName(of: item) ?? (request.kind == .folder ? "folder" : "questionmark.square.dashed")
        return (name, VirtualItems.status(of: item))
    }

    /// How a virtual item's request is drawn.
    static func style(of request: IconRequest) -> Style? {
        guard let url = request.url, url.scheme == VirtualItems.scheme else { return nil }
        let item = FileItem(url: url, name: "", displayName: "", kind: .virtual)
        let symbol = VirtualItems.symbolName(of: item)
        var isLibrary = false
        if case .location(.library)? = VirtualItems.target(of: item) { isLibrary = true }
        // A tag is drawn in its colour in every layout, Details included.
        if case .location(.tag(let tag))? = VirtualItems.target(of: item), tag.color != .none { return .tag(tag.color) }
        if request.kind == .folder || isLibrary {
            return .folder(symbol: symbol == nil || symbol == "folder" ? nil : symbol)
        }
        if let symbol { return .symbol(symbol) }
        if let type = request.contentType { return .type(type.identifier) }
        return .symbol("questionmark.square.dashed")
    }

    /// The icon of a virtual item's request, rendered once per size and appearance.
    func virtualIcon(for request: IconRequest) -> IconImage? {
        guard let style = Self.style(of: request), let url = request.url else { return nil }
        let status = VirtualItems.status(of: FileItem(url: url, name: "", displayName: "", kind: .virtual))
        let pixels = max(1, Int((request.pointSize * request.scale).rounded()))
        let accent = Self.accentKey()
        let key = CacheKey(style: style, status: status, pixels: pixels, appearance: request.appearance, accent: accent)
        if let cached = cache.withLock({ $0[key] }) { return cached }
        guard let image = Self.render(style: style, status: status, pointSize: request.pointSize, scale: request.scale,
                                      appearance: request.appearance) else { return nil }
        let icon = IconImage(cgImage: image, pointSize: request.pointSize, scale: request.scale)
        cache.withLock { cache in
            if cache.count >= Self.cacheLimit { cache.removeAll() }
            cache[key] = icon
        }
        return icon
    }

    /// The accent colour as a cache key (a change of the system accent renders again).
    static func accentKey() -> UInt32 {
        guard let color = NSColor.controlAccentColor.usingColorSpace(.sRGB) else { return 0 }
        let red = UInt32((color.redComponent * 255).rounded()), green = UInt32((color.greenComponent * 255).rounded())
        let blue = UInt32((color.blueComponent * 255).rounded())
        return red << 16 | green << 8 | blue
    }

    /// Draws a virtual item's icon into a square bitmap of `pointSize × scale` pixels.
    static func render(style: Style, status: VirtualItemStatus?, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> CGImage? {
        let pixels = max(1, Int((pointSize * scale).rounded()))
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: CGFloat(pixels) / pointSize, y: CGFloat(pixels) / pointSize)
        let rect = CGRect(x: 0, y: 0, width: pointSize, height: pointSize)
        let drawingAppearance = NSAppearance(named: appearance.appearanceName) ?? NSAppearance(named: .aqua)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let draw = {
            let dimmed = status == .disconnected || status == .notMounted
            switch style {
            case .folder(let symbol):
                let folder = NSWorkspace.shared.icon(for: .folder)
                folder.draw(in: rect, from: .zero, operation: .sourceOver, fraction: dimmed ? 0.55 : 1, respectFlipped: true, hints: nil)
                // The symbol is embossed on the folder's front, like the standard folders.
                if let symbol, pointSize >= 24 {
                    let side = pointSize * 0.36
                    let configuration = NSImage.SymbolConfiguration(pointSize: side, weight: .semibold)
                    if let image = Self.symbolImage(symbol, configuration: configuration) {
                        let fitted = Self.fit(image.size, in: CGSize(width: side * 1.25, height: side))
                        let target = CGRect(x: rect.midX - fitted.width / 2, y: rect.height * 0.40 - fitted.height / 2, width: fitted.width, height: fitted.height)
                        let tinted = NSImage(size: target.size, flipped: false) { bounds in
                            image.draw(in: bounds)
                            NSColor.black.withAlphaComponent(0.24).set()
                            bounds.fill(using: .sourceIn)
                            return true
                        }
                        tinted.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                    }
                }
            case .symbol(let symbol):
                let tint = dimmed ? NSColor.tertiaryLabelColor : NSColor.secondaryLabelColor
                let configuration = NSImage.SymbolConfiguration(pointSize: pointSize * 0.6, weight: pointSize >= 48 ? .thin : .regular)
                    .applying(NSImage.SymbolConfiguration(hierarchicalColor: tint))
                if let image = Self.symbolImage(symbol, configuration: configuration) {
                    let fitted = Self.fit(image.size, in: CGSize(width: rect.width * 0.76, height: rect.height * 0.76))
                    let target = CGRect(x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
                    image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
            case .type(let identifier):
                let icon = NSWorkspace.shared.icon(for: UTType(identifier) ?? .data)
                icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            case .tag(let color):
                let diameter = (pointSize * 0.56).rounded()
                let dot = CGRect(x: rect.midX - diameter / 2, y: rect.midY - diameter / 2, width: diameter, height: diameter)
                (color.systemColor ?? .systemGray).setFill() // lint:allow the Finder tag palette
                NSBezierPath(ovalIn: dot).fill()
                NSColor.separatorColor.setStroke()
                let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 0.25, dy: 0.25))
                ring.lineWidth = 0.5
                ring.stroke()
            }
            if let status, status != .notMounted {
                let badgeSide = max(8, pointSize * 0.34)
                let badgeRect = CGRect(x: rect.maxX - badgeSide - pointSize * 0.02, y: rect.minY + pointSize * 0.02, width: badgeSide, height: badgeSide)
                NSColor.windowBackgroundColor.setFill()
                NSBezierPath(ovalIn: badgeRect.insetBy(dx: -badgeSide * 0.06, dy: -badgeSide * 0.06)).fill()
                let badgeSymbol = status == .connected ? "checkmark.circle.fill" : "xmark.circle.fill"
                let badgeColor = status == .connected ? NSColor.systemGreen : NSColor.systemRed
                let badgeConfiguration = NSImage.SymbolConfiguration(pointSize: badgeSide, weight: .regular)
                    .applying(NSImage.SymbolConfiguration(paletteColors: [.white, badgeColor]))
                NSImage(systemSymbolName: badgeSymbol, accessibilityDescription: nil)?.withSymbolConfiguration(badgeConfiguration)?
                    .draw(in: badgeRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
        if let drawingAppearance { drawingAppearance.performAsCurrentDrawingAppearance(draw) } else { draw() }
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    private static func symbolImage(_ name: String, configuration: NSImage.SymbolConfiguration) -> NSImage? {
        let resolved = NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil ? "questionmark.square.dashed" : name
        return NSImage(systemSymbolName: resolved, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    private static func fit(_ size: CGSize, in box: CGSize) -> CGSize {
        let factor = min(box.width / max(size.width, 1), box.height / max(size.height, 1))
        return CGSize(width: size.width * factor, height: size.height * factor)
    }

    // MARK: ItemImageProviding

    func placeholderIcon(for request: IconRequest) -> IconImage? {
        if Self.isVirtual(request) { return virtualIcon(for: request) }
        return base?.placeholderIcon(for: request)
    }

    func icon(for request: IconRequest) async -> IconImage? {
        if Self.isVirtual(request) { return virtualIcon(for: request) }
        return await base?.icon(for: request)
    }

    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? {
        guard request.url.scheme != VirtualItems.scheme else { return nil }
        return base?.cachedThumbnail(for: request)
    }

    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome {
        if request.url.scheme == VirtualItems.scheme { return await deviceFileThumbnail(for: request) }
        guard let base else { return .unavailable(.noThumbnail) }
        guard let gate else { return await base.thumbnail(for: request) }
        return await gate.run { await base.thumbnail(for: request) }
    }

    /// The thumbnail of a file on a camera or phone (DEV-028): the device's own thumbnail,
    /// scaled to the request; other virtual items have none.
    private func deviceFileThumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome {
        let item = FileItem(url: request.url, name: request.url.lastPathComponent, displayName: request.url.lastPathComponent, kind: .file)
        guard let load = deviceThumbnail, case .deviceFile? = VirtualItems.target(of: item) else { return .unavailable(.noThumbnail) }
        let pixels = max(1, Int((request.pointSize * request.scale).rounded()))
        let scale = request.scale
        let fetch: @Sendable () async -> ThumbnailOutcome = {
            let data = await load(item)
            if Task.isCancelled { return .unavailable(.cancelled) }
            guard let data, let image = Self.decode(data, maximumPixelSize: pixels) else { return .unavailable(.noThumbnail) }
            return .thumbnail(ThumbnailImage(cgImage: image, scale: scale, source: .imageIO))
        }
        guard let gate else { return await fetch() }
        return await gate.run(fetch)
    }

    /// Decodes thumbnail data (JPEG, HEIC, PNG) upright, at most `maximumPixelSize` on its longer side.
    static func decode(_ data: Data, maximumPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? {
        base?.badge(badge, pointSize: pointSize, scale: scale, appearance: appearance)
    }

    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? {
        await base?.defaultApplicationIcon(for: type, pointSize: pointSize, scale: scale, appearance: appearance)
    }
}
