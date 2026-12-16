import AppKit
import ExplorerCore
import ExplorerPreview
import Foundation

/// SF Symbols for every command, location, item kind, badge and design glyph (§5.3), with
/// verified fallbacks.
///
/// Command symbols come from ``CommandCatalog`` (`CommandDescriptor.symbolName`), location
/// symbols from Core's `Location.symbolName`. Every name is checked with
/// `NSImage(systemSymbolName:accessibilityDescription:)` at run time; a symbol that the running
/// macOS lacks falls back along ``fallbacks`` and finally to ``finalFallback``, so no surface ever
/// shows an empty image. `SymbolCatalogTests` resolves every name on the build machine.
public enum SymbolCatalog {
    /// Glyphs of the design components.
    public nonisolated enum Glyph: Hashable, Sendable, CaseIterable {
        /// Disclosure and breadcrumb chevrons.
        case chevronRight
        /// An expanded disclosure chevron.
        case chevronDown
        /// Back.
        case chevronLeft
        /// The breadcrumb overflow.
        case overflow
        /// Pull-down indicator of menu buttons.
        case pullDown
        /// Close buttons (tabs, balloons).
        case close
        /// New tab.
        case add
        /// "…" See more.
        case more
        /// Eject.
        case eject
        /// Quick access pin.
        case pin
        /// Search.
        case search
        /// Clear a field.
        case clear
        /// Warnings: low disk space, progress errors (A11Y-G092).
        case warning
        /// Cut items (A11Y-G092).
        case cut
        /// Hidden items (VIEW-140).
        case hidden
        /// Compressed items (A11Y-G092).
        case compressed
        /// Locked and encrypted items (VIEW-163).
        case locked
        /// Drop description: move (OPS-024).
        case dropMove
        /// Drop description: copy.
        case dropCopy
        /// Drop description: create alias.
        case dropAlias
        /// Drop description: open with.
        case dropOpenWith
        /// Drop description: move to Trash.
        case dropTrash
        /// A checked check box.
        case checkboxOn
        /// An unchecked check box.
        case checkboxOff
        /// A mixed check box.
        case checkboxMixed
        /// Empty folders and states.
        case emptyFolder
        /// No search results.
        case noResults
        /// Access denied.
        case accessDenied
        /// A location that is not available.
        case unavailable
        /// Video duration badge.
        case video
        /// A partial download without a live progress (MAC-G052).
        case partialDownload
        /// The destination folder of an interrupted copy (OPS-G012).
        case partialCopy

        /// The SF Symbol name.
        public var name: String {
            switch self {
            case .chevronRight: "chevron.right"
            case .chevronDown: "chevron.down"
            case .chevronLeft: "chevron.left"
            case .overflow: "chevron.left.2"
            case .pullDown: "chevron.down.square"
            case .close: "xmark"
            case .add: "plus"
            case .more: "ellipsis"
            case .eject: "eject.fill"
            case .pin: "pin.fill"
            case .search: "magnifyingglass"
            case .clear: "xmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .cut: "scissors"
            case .hidden: "eye.slash"
            case .compressed: "archivebox"
            case .locked: "lock.fill"
            case .dropMove: "arrow.right"
            case .dropCopy: "plus"
            case .dropAlias: "arrow.turn.up.right"
            case .dropOpenWith: "app"
            case .dropTrash: "trash"
            case .checkboxOn: "checkmark.square.fill"
            case .checkboxOff: "square"
            case .checkboxMixed: "minus.square.fill"
            case .emptyFolder: "folder"
            case .noResults: "magnifyingglass"
            case .accessDenied: "lock"
            case .unavailable: "exclamationmark.circle"
            case .video: "video.fill"
            case .partialDownload: "arrow.down.circle.dotted"
            case .partialCopy: "exclamationmark.arrow.circlepath"
            }
        }
    }

    /// The last resort when neither a symbol nor its fallbacks exist.
    public nonisolated static let finalFallback = "circle.dashed"

    /// Fallbacks for symbols that are missing on older systems (checked in order).
    public nonisolated static let fallbacks: [String: [String]] = [
        "chevron.left.2": ["chevron.backward.2", "ellipsis"],
        "chevron.down.square": ["chevron.down"],
        "arrow.turn.up.right": ["arrowshape.turn.up.right", "arrow.right"],
        "archivebox": ["shippingbox", "doc.zipper"],
        "eye.slash": ["eye.slash.fill"],
        "icloud.slash": ["icloud", "xmark.circle"],
        "arrow.triangle.2.circlepath": ["arrow.clockwise"],
        "photo.on.rectangle": ["photo"],
        "books.vertical": ["book"],
        "desktopcomputer": ["display", "macwindow"],
        "arrow.turn.up.right.slash": ["exclamationmark.triangle"],
        "arrow.down.circle.dotted": ["arrow.down.circle"],
        "exclamationmark.arrow.circlepath": ["arrow.clockwise.circle", "exclamationmark.circle"],
    ]

    // MARK: Names

    /// The SF Symbol of a command (its catalog symbol).
    public static func symbolName(for command: CommandID) -> String {
        CommandCatalog.descriptor(for: command)?.symbolName ?? finalFallback
    }

    /// The SF Symbol of a location (folders use `folder`).
    public static func symbolName(for location: Location) -> String {
        if let name = location.symbolName { return name }
        switch location {
        case .archive: return "doc.zipper"
        case .special: return "square.grid.3x3"
        default: return "folder"
        }
    }

    /// The SF Symbol of an item kind (used where no file icon is drawn: menus, tokens, VoiceOver
    /// rotor images).
    public static func symbolName(for kind: ItemKind) -> String {
        switch kind {
        case .folder, .archiveFolder: "folder"
        case .package: "shippingbox"
        case .file, .archiveEntry: "doc"
        case .symlink, .alias: "arrow.turn.up.right"
        case .volume: "externaldrive"
        case .virtual: "square.dashed"
        }
    }

    /// The SF Symbol of an icon badge (the same symbols ExplorerPreview draws).
    public static func symbolName(for badge: IconBadge) -> String {
        switch badge {
        case .aliasArrow, .symbolicLinkArrow: "arrow.turn.up.right"
        case .brokenLink: "arrow.turn.up.right.slash"
        case .dropBox: "arrow.down.circle.fill"
        case .noAccess: "minus.circle.fill"
        case .locked: Glyph.locked.name
        case .quarantined: "exclamationmark.shield.fill"
        case .cloud(let state): state.symbolName
        case .shared: "person.2.fill"
        case .gitStatus: "circle.fill"
        case .hidden: Glyph.hidden.name
        case .disconnected: "xmark.circle.fill"
        }
    }

    // MARK: Resolution

    private static var availability: [String: Bool] = [:]

    /// Whether the running macOS has the symbol (cached).
    public static func isAvailable(_ name: String) -> Bool {
        if let known = availability[name] { return known }
        let available = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        availability[name] = available
        return available
    }

    /// The first available name of `name` and its fallbacks, else ``finalFallback``.
    public static func resolvedName(_ name: String) -> String {
        if isAvailable(name) { return name }
        for fallback in fallbacks[name] ?? [] where isAvailable(fallback) { return fallback }
        return finalFallback
    }

    /// A symbol image (never `nil`): the symbol, a fallback, or ``finalFallback``.
    ///
    /// - Parameters:
    ///   - name: the SF Symbol name.
    ///   - accessibilityDescription: the image description (the control's label for icon-only
    ///     controls; `nil` for decorative images).
    ///   - pointSize: the symbol point size; `nil` keeps the default.
    ///   - weight: the symbol weight.
    public static func image(_ name: String, accessibilityDescription: String? = nil, pointSize: CGFloat? = nil,
                             weight: NSFont.Weight = .regular) -> NSImage {
        let resolved = resolvedName(name)
        let base = NSImage(systemSymbolName: resolved, accessibilityDescription: accessibilityDescription)
            ?? NSImage(systemSymbolName: finalFallback, accessibilityDescription: accessibilityDescription)
            ?? NSImage(size: NSSize(width: 16, height: 16))
        guard let pointSize else { return base }
        return base.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)) ?? base
    }

    /// A glyph image.
    public static func image(_ glyph: Glyph, accessibilityDescription: String? = nil, pointSize: CGFloat? = nil,
                             weight: NSFont.Weight = .regular) -> NSImage {
        image(glyph.name, accessibilityDescription: accessibilityDescription, pointSize: pointSize, weight: weight)
    }

    /// The image of a command (decorative in menus; the title carries the meaning).
    public static func image(for command: CommandID, pointSize: CGFloat? = nil) -> NSImage {
        image(symbolName(for: command), pointSize: pointSize)
    }

    /// Every symbol name the design uses: commands, locations, item kinds, badges and glyphs,
    /// plus the symbols Core defines for the Settings toolbar tabs and the Refine ▸ Kind menu.
    public static var allSymbolNames: Set<String> {
        var names = Set(CommandCatalog.descriptors.map(\.symbolName))
        names.formUnion(Glyph.allCases.map(\.name))
        names.formUnion(ItemKind.allCases.map { symbolName(for: $0) })
        names.formUnion(SettingsTab.allCases.map(\.symbolName))
        names.formUnion(KindMap.Kind.allCases.map(\.symbolName))
        let locations: [Location] = [.home, .thisMac, .network, .trash, .libraries, .gallery, .allTags, .folder(URL(fileURLWithPath: "/"))]
        names.formUnion(locations.map { symbolName(for: $0) })
        names.formUnion(CloudBadgeState.allCases.map(\.symbolName))
        let badges: [IconBadge] = [.aliasArrow, .brokenLink, .dropBox, .noAccess, .locked, .quarantined, .shared, .hidden, .disconnected]
        names.formUnion(badges.map { symbolName(for: $0) })
        names.formUnion(["doc.zipper", "square.grid.3x3", "camera", "tag", "magnifyingglass", "network"])
        return names
    }
}
