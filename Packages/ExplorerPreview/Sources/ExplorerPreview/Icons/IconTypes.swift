import AppKit
import CoreGraphics
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// The appearance an icon is rendered for (application icons follow the system icon style:
/// light, dark, tinted, clear; the cache key includes it, VIEW-150).
public enum IconAppearance: String, Sendable, Hashable, CaseIterable {
    case light
    case dark
    case lightHighContrast
    case darkHighContrast

    /// The AppKit appearance name.
    public var appearanceName: NSAppearance.Name {
        switch self {
        case .light: .aqua
        case .dark: .darkAqua
        case .lightHighContrast: .accessibilityHighContrastAqua
        case .darkHighContrast: .accessibilityHighContrastDarkAqua
        }
    }

    /// The icon appearance matching an AppKit appearance.
    public init(_ appearance: NSAppearance) {
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
        switch match {
        case .darkAqua?: self = .dark
        case .accessibilityHighContrastAqua?: self = .lightHighContrast
        case .accessibilityHighContrastDarkAqua?: self = .darkHighContrast
        default: self = .light
        }
    }

    /// Whether the appearance is dark.
    public var isDark: Bool { self == .dark || self == .darkHighContrast }

    var nsAppearance: NSAppearance {
        NSAppearance(named: appearanceName) ?? NSAppearance(named: isDark ? .darkAqua : .aqua) ?? NSAppearance.currentDrawing()
    }
}

/// The access class of a folder for the current user (NAV-G020); it selects the drop-box and
/// no-access badges (NAV-G021). The file system service computes it from the r/w/x matrix.
public enum FolderAccess: String, Sendable, Hashable, CaseIterable, Codable {
    /// Lists normally (read, search).
    case normal
    /// Lists normally, cannot be written; no badge.
    case readOnly
    /// Write and search only: a drop box (blue down-arrow badge).
    case writeOnly
    /// Search only (red "no entry" badge).
    case traverseOnly
    /// No search permission (red "no entry" badge).
    case noAccess
    /// Read without search: names only; no badge.
    case listOnly

    /// The badge of the class, if it has one.
    public var badge: IconBadge? {
        switch self {
        case .writeOnly: .dropBox
        case .traverseOnly, .noAccess: .noAccess
        case .normal, .readOnly, .listOnly: nil
        }
    }
}

/// What kind of link an item is (VIEW-160).
public enum LinkKind: String, Sendable, Hashable, CaseIterable {
    /// A Finder alias (bookmark file); its system icon already contains the arrow.
    case alias
    case symbolicLink
    /// A Windows `.lnk` shortcut (DEV-181).
    case windowsShortcut
    /// A Windows `.url` internet shortcut (DEV-180).
    case internetShortcut

    /// The link kind of an item, `nil` for regular items.
    public static func of(_ item: FileItem) -> LinkKind? {
        switch item.kind {
        case .alias: return .alias
        case .symlink: return .symbolicLink
        default: break
        }
        switch item.fileExtension.lowercased() {
        case "lnk": return .windowsShortcut
        case "url": return .internetShortcut
        default: return nil
        }
    }
}

/// The Git status values of the `gitStatus` property (Appendix C), in priority order: a folder
/// shows the highest-priority status of its contents (D-29).
public enum GitBadgeStatus: String, Sendable, Hashable, CaseIterable {
    case mergeConflict
    case untracked
    case added
    case staged
    case stagedRenamed
    case modified
    case renamed

    /// The one-letter code drawn on the badge (VS Code style).
    public var letter: String {
        switch self {
        case .mergeConflict: "!"
        case .untracked: "U"
        case .added: "A"
        case .staged: "S"
        case .stagedRenamed, .renamed: "R"
        case .modified: "M"
        }
    }

    /// The highest-priority status of several (D-29), `nil` for none.
    public static func folderStatus(of statuses: some Sequence<GitBadgeStatus>) -> GitBadgeStatus? {
        statuses.min { lhs, rhs in
            (allCases.firstIndex(of: lhs) ?? 0) < (allCases.firstIndex(of: rhs) ?? 0)
        }
    }

    /// The localized label ("Modified" / „Geändert“) from Core's property enumeration.
    public var label: String {
        PropertyEnumeration.enumeration(.gitStatus).label(for: rawValue) ?? rawValue
    }
}

/// The availability states of cloud items (DEV-062), in declared order.
///
/// Every state except ``waitingToUpload`` is a value of Core's `cloudStatus` enumeration
/// (``enumerationValueID``), whose declared order sorts, groups and filters the Status column.
/// ``waitingToUpload`` is a variant of the syncing badge for an item whose upload has not
/// started yet (offline, or not picked up by the provider): it keeps the syncing symbol and
/// reads Finder's badge term "Waiting to Upload" / „Auf Upload warten“ (DEV-062, OPS-G024),
/// while the item still sorts and filters as syncing.
public enum CloudBadgeState: String, Sendable, Hashable, CaseIterable {
    case pinned
    case available
    case cloudOnly
    case syncing
    case waitingToUpload
    case paused
    case error
    case conflict
    case excluded

    /// The state of an item's cloud status.
    public init(_ status: CloudItemStatus) {
        switch status {
        case .cloudOnly: self = .cloudOnly
        case .downloading, .uploading: self = .syncing
        case .waitingToUpload: self = .waitingToUpload
        case .downloaded: self = .available
        case .pinned: self = .pinned
        case .error: self = .error
        case .paused: self = .paused
        case .excluded: self = .excluded
        }
    }

    /// The SF Symbol of the state.
    public var symbolName: String {
        switch self {
        case .pinned: "checkmark.circle.fill"
        case .available: "checkmark.circle"
        case .cloudOnly: "icloud"
        case .syncing, .waitingToUpload: "arrow.triangle.2.circlepath"
        case .paused: "pause.circle"
        case .error: "xmark.circle.fill"
        case .conflict: "exclamationmark.triangle.fill"
        case .excluded: "icloud.slash"
        }
    }

    /// The value of Core's `cloudStatus` enumeration the state belongs to: its own raw value,
    /// "syncing" for ``waitingToUpload``.
    public var enumerationValueID: String {
        self == .waitingToUpload ? CloudBadgeState.syncing.rawValue : rawValue
    }

    /// The localized label, also the badge's tooltip and accessibility text: the Availability
    /// status wording from Core's property enumeration ("Available when online"), Finder's
    /// "Waiting to Upload" / „Auf Upload warten“ for ``waitingToUpload``.
    public var label: String {
        if self == .waitingToUpload { return loc("a11y.badge.waitingToUpload") }
        return PropertyEnumeration.enumeration(.cloudStatus).label(for: rawValue) ?? rawValue
    }
}

/// Where a badge sits on the icon frame (VIEW-165): each badge is ¼ of the icon edge, at least
/// 10 pt.
public enum IconBadgePosition: String, Sendable, Hashable, CaseIterable {
    /// Alias and link arrow, broken-link badge.
    case bottomLeading
    /// Cloud status, drop-box and no-access badges, Git status.
    case bottomTrailing
    /// Lock.
    case topTrailing
    /// Quarantine (left of the lock).
    case topTrailingInner
    /// Check box or hidden badge.
    case topLeading
}

/// A badge drawn on an icon or thumbnail. ``IconService`` renders every badge; item views lay
/// them over icons and thumbnails at ``position`` (VIEW-160, VIEW-165, NAV-G021).
public enum IconBadge: Sendable, Hashable {
    /// Finder aliases, `.lnk` and `.url` files.
    case aliasArrow
    /// Symbolic links (the same arrow, described differently).
    case symbolicLinkArrow
    /// An alias or link whose original is missing (VIEW-164).
    case brokenLink
    /// A write-only folder (NAV-G021).
    case dropBox
    /// A traverse-only or no-access folder (NAV-G021).
    case noAccess
    /// Locked (`uchg`, VIEW-163).
    case locked
    /// Downloaded from the internet (VIEW-164).
    case quarantined
    case cloud(CloudBadgeState)
    /// Shared with other people (people overlay, DEV-062).
    case shared
    case gitStatus(GitBadgeStatus)
    /// Hidden item (`eye.slash`, VIEW-140).
    case hidden
    /// A restored tab whose location is not connected (TAB-020, TAB-070).
    case disconnected

    /// The fixed position of the badge.
    public var position: IconBadgePosition {
        switch self {
        case .aliasArrow, .symbolicLinkArrow, .brokenLink: .bottomLeading
        case .dropBox, .noAccess, .cloud, .shared, .gitStatus, .disconnected: .bottomTrailing
        case .locked: .topTrailing
        case .quarantined: .topTrailingInner
        case .hidden: .topLeading
        }
    }

    /// The badge's part of the item's accessibility description (A11Y-G002).
    public var accessibilityDescription: String {
        switch self {
        case .aliasArrow: ItemSpeechFormatter.State.alias.word
        case .symbolicLinkArrow: ItemSpeechFormatter.State.symbolicLink.word
        case .brokenLink: ItemSpeechFormatter.State.originalMissing.word
        case .dropBox: loc("a11y.badge.dropBox")
        case .noAccess: loc("a11y.badge.noAccess")
        case .locked: ItemSpeechFormatter.State.locked.word
        case .quarantined: loc("a11y.badge.quarantined")
        case .cloud(let state): state.label
        case .shared: loc("a11y.badge.shared")
        case .gitStatus(let status): status.label
        case .hidden: ItemSpeechFormatter.State.hidden.word
        case .disconnected: loc("a11y.badge.disconnected")
        }
    }

    /// The link badge of a link kind.
    public static func link(_ kind: LinkKind, isBroken: Bool) -> IconBadge {
        if isBroken { return .brokenLink }
        return kind == .symbolicLink ? .symbolicLinkArrow : .aliasArrow
    }
}

/// Badge geometry shared by ``IconService`` (composited icons) and the item views (badge
/// layers), so both place badges identically (VIEW-165).
public enum IconBadgeLayout {
    /// The badge edge for an icon edge: ¼ of the icon, at least 10 pt; at 16 pt icons the small
    /// variant is 9 pt so it stays legible without covering the whole icon (NAV-G021).
    public static func badgeEdge(forIconEdge edge: CGFloat) -> CGFloat {
        if edge <= 16 { return min(9, edge) }
        return max(10, (edge / 4).rounded())
    }

    /// The badge rectangle in an icon rectangle (non-flipped coordinates, origin bottom-left).
    public static func frame(for position: IconBadgePosition, in iconRect: CGRect) -> CGRect {
        let edge = badgeEdge(forIconEdge: min(iconRect.width, iconRect.height))
        let size = CGSize(width: edge, height: edge)
        switch position {
        case .bottomLeading: return CGRect(origin: CGPoint(x: iconRect.minX, y: iconRect.minY), size: size)
        case .bottomTrailing: return CGRect(origin: CGPoint(x: iconRect.maxX - edge, y: iconRect.minY), size: size)
        case .topTrailing: return CGRect(origin: CGPoint(x: iconRect.maxX - edge, y: iconRect.maxY - edge), size: size)
        case .topTrailingInner: return CGRect(origin: CGPoint(x: iconRect.maxX - edge * 2 - 1, y: iconRect.maxY - edge), size: size)
        case .topLeading: return CGRect(origin: CGPoint(x: iconRect.minX, y: iconRect.maxY - edge), size: size)
        }
    }
}

/// A rendered icon or badge. `CGImage` is immutable and thread-safe; views wrap it in an
/// `NSImage` of ``pointSize``.
public struct IconImage: Sendable, Hashable {
    /// The bitmap (point size × scale pixels square).
    public var cgImage: CGImage
    /// The edge in points.
    public var pointSize: CGFloat
    /// The backing scale the bitmap was rendered for.
    public var scale: CGFloat
    /// The badges composited into the image.
    public var badges: [IconBadge]

    /// Wraps a rendered bitmap.
    public init(cgImage: CGImage, pointSize: CGFloat, scale: CGFloat, badges: [IconBadge] = []) {
        self.cgImage = cgImage
        self.pointSize = pointSize
        self.scale = scale
        self.badges = badges
    }

    /// The memory cost (bytes per row × height).
    public var cost: Int { cgImage.bytesPerRow * cgImage.height }

    /// An `NSImage` of the icon's point size.
    public func makeNSImage() -> NSImage {
        NSImage(cgImage: cgImage, size: NSSize(width: pointSize, height: pointSize))
    }

    /// The combined accessibility description of the composited badges.
    public var badgeDescription: String? {
        let words = badges.map(\.accessibilityDescription)
        return words.isEmpty ? nil : words.joined(separator: ", ")
    }

    public static func == (lhs: IconImage, rhs: IconImage) -> Bool {
        lhs.cgImage === rhs.cgImage && lhs.pointSize == rhs.pointSize && lhs.scale == rhs.scale && lhs.badges == rhs.badges
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(cgImage))
        hasher.combine(pointSize)
        hasher.combine(scale)
    }
}

/// One icon request (VIEW-150, VIEW-160, NAV-G021, TAB-020).
public struct IconRequest: Sendable, Hashable {
    /// The item's file URL (`nil` for pure type icons).
    public var url: URL?
    /// The content type; for symbolic links the target's type when known.
    public var contentType: UTType?
    public var kind: ItemKind
    public var linkKind: LinkKind?
    /// The alias or link target is missing (broken-link badge instead of the arrow, VIEW-164).
    public var isBrokenLink: Bool
    /// Whether "Mark broken aliases and links" is on (`view.icons.brokenAliasBadge`).
    public var marksBrokenLinks: Bool
    /// The item can carry its own icon (applications, custom-icon flag, volumes).
    public var mayHaveCustomIcon: Bool
    /// Custom icons may be read (off on network and slow volumes by default, VIEW-150, VIEWS-G273).
    public var allowsCustomIcon: Bool
    public var folderAccess: FolderAccess
    public var pointSize: CGFloat
    public var scale: CGFloat
    public var appearance: IconAppearance
    /// Additional badges composited into the image (navigation pane, tab icons, details pane).
    /// Item views usually draw these as layers with ``IconService/badge(_:pointSize:scale:)``.
    public var overlays: [IconBadge]
    /// The modification date of the item (per-file icons are re-read when it changes).
    public var modificationDate: Date?

    public init(
        url: URL? = nil, contentType: UTType? = nil, kind: ItemKind = .file, linkKind: LinkKind? = nil, isBrokenLink: Bool = false,
        marksBrokenLinks: Bool = true, mayHaveCustomIcon: Bool = false, allowsCustomIcon: Bool = true, folderAccess: FolderAccess = .normal,
        pointSize: CGFloat, scale: CGFloat = 2, appearance: IconAppearance = .light, overlays: [IconBadge] = [], modificationDate: Date? = nil
    ) {
        self.url = url
        self.contentType = contentType
        self.kind = kind
        self.linkKind = linkKind
        self.isBrokenLink = isBrokenLink
        self.marksBrokenLinks = marksBrokenLinks
        self.mayHaveCustomIcon = mayHaveCustomIcon
        self.allowsCustomIcon = allowsCustomIcon
        self.folderAccess = folderAccess
        self.pointSize = max(1, pointSize)
        self.scale = max(1, scale)
        self.appearance = appearance
        self.overlays = overlays
        self.modificationDate = modificationDate
    }

    /// The request for a view item.
    public init(
        item: FileItem, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance, folderAccess: FolderAccess = .normal,
        allowsCustomIcon: Bool = true, marksBrokenLinks: Bool = true, overlays: [IconBadge] = []
    ) {
        let link = LinkKind.of(item)
        let isBroken = (item.kind == .alias || item.kind == .symlink) && item.linkTarget == nil
        let targetType: UTType?
        if item.kind == .symlink || item.kind == .alias, let target = item.linkTarget {
            targetType = target.hasDirectoryPath ? .folder : (FileProbe.contentTypeFromExtension(target) ?? item.contentType)
        } else {
            targetType = item.contentType
        }
        let isApplication = item.kind == .package && item.fileExtension.lowercased() == "app"
        let isSpecialFolder = item.kind == .folder && SpecialFolderIcons.hasOwnIcon(item.url)
        self.init(
            url: item.url, contentType: targetType, kind: item.kind, linkKind: link, isBrokenLink: isBroken, marksBrokenLinks: marksBrokenLinks,
            mayHaveCustomIcon: isApplication || isSpecialFolder || item.flags.contains(.customIcon) || item.kind == .volume || item.flags.contains(.mountPoint),
            allowsCustomIcon: allowsCustomIcon, folderAccess: folderAccess, pointSize: pointSize, scale: scale, appearance: appearance,
            overlays: overlays, modificationDate: item.dateModified
        )
    }

    /// The badges drawn into the icon itself: the link arrow (not for Finder aliases, whose
    /// system icon has it), the broken-link badge, the access badge, then the overlays.
    public var intrinsicBadges: [IconBadge] {
        var badges: [IconBadge] = []
        if let linkKind {
            if isBrokenLink, marksBrokenLinks {
                badges.append(.brokenLink)
            } else if linkKind != .alias || !usesFileIcon {
                badges.append(IconBadge.link(linkKind, isBroken: false))
            }
        }
        if kind == .folder || kind == .volume, let access = folderAccess.badge { badges.append(access) }
        for overlay in overlays where !badges.contains(overlay) { badges.append(overlay) }
        return badges
    }

    /// Whether the icon comes from the file itself (`icon(forFile:)`) rather than its type.
    public var usesFileIcon: Bool {
        guard url != nil else { return false }
        if kind == .alias, !isBrokenLink { return true }
        return mayHaveCustomIcon && allowsCustomIcon
    }

    /// The pixel edge.
    public var pixelSize: Int { Int((pointSize * scale).rounded()) }
}

/// Folders whose system icon differs from the plain folder (Desktop, Documents, Downloads …):
/// their icon is read from the file like a custom icon (VIEW-150, TAB-020).
public enum SpecialFolderIcons {
    /// The paths with their own system icon.
    public static let paths: Set<String> = {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        var set: Set<String> = ["/Applications", "/System/Applications", "/Library", "/System", "/Users", "/Users/Shared", "/Volumes",
                                "/Applications/Utilities", "/System/Applications/Utilities", home]
        for name in ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Library", "Applications", "Sites",
                     "Developer", "Library/Mobile Documents/com~apple~CloudDocs"] {
            set.insert(home + "/" + name)
        }
        return set
    }()

    /// Whether a folder has its own system icon.
    public static func hasOwnIcon(_ url: URL) -> Bool { paths.contains(url.standardizedFileURL.path) }
}
