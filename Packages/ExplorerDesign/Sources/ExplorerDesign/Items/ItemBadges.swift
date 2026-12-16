import CoreGraphics
import ExplorerCore
import ExplorerPreview
import Foundation

/// What an item icon shows besides the image (VIEW-103, VIEW-160, VIEW-163, VIEW-164, VIEW-165,
/// DEV-062, A11Y-G092).
public struct ItemIconContent: Hashable, Sendable {
    /// The item.
    public var item: FileItem
    /// The icon edge in points (16–256).
    public var iconSize: CGFloat
    /// The item is cut (VIEW-141).
    public var isCut: Bool
    /// Hidden items are shown, so a hidden item is ghosted (VIEW-140).
    public var showsHiddenItems: Bool
    /// The item is encrypted (encrypted disk image or PDF; lock badge, VIEW-163).
    public var isEncrypted: Bool
    /// The view asks for a thumbnail (layout, per-folder "Show icon preview" and the volume
    /// policy resolved by the Model).
    public var requestsThumbnail: Bool
    /// The item's volume (thumbnail concurrency and policy).
    public var volume: VolumeInfo?
    /// The access class of a folder (drop-box and no-access badges, NAV-G021).
    public var folderAccess: FolderAccess
    /// Custom icons may be read (off on network volumes by default).
    public var allowsCustomIcon: Bool
    /// `view.icons.brokenAliasBadge` (off on network volumes, VIEWS-G273).
    public var marksBrokenLinks: Bool
    /// `view.icons.quarantineBadge` (off on network volumes).
    public var marksQuarantine: Bool
    /// `view.fileIconOnThumbnails` (VIEW-103).
    public var showsFileIconOnThumbnails: Bool
    /// `view.icons.videoDurationBadge` (VIEW-152).
    public var showsVideoDuration: Bool
    /// The cloud status badge is drawn; off in Details while the Status column is visible (VIEW-165).
    public var showsCloudBadge: Bool
    /// The Git status of the item (optional badge).
    public var gitStatus: GitBadgeStatus?
    /// The item is shared with other people (people overlay, DEV-062).
    public var isShared: Bool
    /// The item check box of check-box selection (VIEW-191), `nil` when not shown.
    public var checkbox: MenuItemState.Check?
    /// Progress over the icon: another app's (MAC-G051) or one of MacExplorer's transfers that
    /// is still writing the item (OPS-G005); `nil` for none.
    public var progress: ItemProgressOverlay?
    /// The label of the partial-copy badge of an interrupted copy's destination folder
    /// ("Partial copy" / „Unvollständige Kopie“, "Partial copy (Finder)", OPS-G012), `nil` for
    /// complete items. The Model decides it.
    public var partialCopyLabel: String?

    /// Content for an item; the defaults are those of a local volume.
    public init(
        item: FileItem, iconSize: CGFloat, isCut: Bool = false, showsHiddenItems: Bool = true, isEncrypted: Bool = false,
        requestsThumbnail: Bool = false, volume: VolumeInfo? = nil, folderAccess: FolderAccess = .normal, allowsCustomIcon: Bool = true,
        marksBrokenLinks: Bool = true, marksQuarantine: Bool = false, showsFileIconOnThumbnails: Bool = true, showsVideoDuration: Bool = false,
        showsCloudBadge: Bool = true, gitStatus: GitBadgeStatus? = nil, isShared: Bool = false, checkbox: MenuItemState.Check? = nil,
        progress: ItemProgressOverlay? = nil, partialCopyLabel: String? = nil
    ) {
        self.item = item
        self.iconSize = max(1, iconSize)
        self.isCut = isCut
        self.showsHiddenItems = showsHiddenItems
        self.isEncrypted = isEncrypted
        self.requestsThumbnail = requestsThumbnail
        self.volume = volume
        self.folderAccess = folderAccess
        self.allowsCustomIcon = allowsCustomIcon
        self.marksBrokenLinks = marksBrokenLinks
        self.marksQuarantine = marksQuarantine
        self.showsFileIconOnThumbnails = showsFileIconOnThumbnails
        self.showsVideoDuration = showsVideoDuration
        self.showsCloudBadge = showsCloudBadge
        self.gitStatus = gitStatus
        self.isShared = isShared
        self.checkbox = checkbox
        self.progress = progress
        self.partialCopyLabel = partialCopyLabel
    }

    /// The visual state of the item's own attributes.
    public var visualState: ItemVisualState {
        ItemVisualState(item: item, isCut: isCut, showsHiddenItems: showsHiddenItems, isEncrypted: isEncrypted)
    }

    /// The link kind (alias, symbolic link, `.lnk`, `.url`), `nil` for regular items.
    public var linkKind: LinkKind? { LinkKind.of(item) }

    /// The link target is missing.
    public var isBrokenLink: Bool { (item.kind == .alias || item.kind == .symlink) && item.linkTarget == nil }

    /// The icon request of the content (badges beyond the link arrow and the access class are
    /// laid over as layers).
    public func iconRequest(scale: CGFloat, appearance: IconAppearance) -> IconRequest {
        IconRequest(item: item, pointSize: iconSize, scale: scale, appearance: appearance, folderAccess: folderAccess,
                    allowsCustomIcon: allowsCustomIcon, marksBrokenLinks: marksBrokenLinks)
    }

    /// The thumbnail request, `nil` when no thumbnail is asked for.
    public func thumbnailRequest(scale: CGFloat) -> ThumbnailRequest? {
        guard requestsThumbnail, !item.isFolderLike || item.kind == .package else { return nil }
        return ThumbnailRequest(item: item, pointSize: iconSize, scale: scale, volume: volume, includesMediaDuration: showsVideoDuration)
    }
}

/// A badge an item view lays over its icon or thumbnail.
public enum ItemBadgeKind: Hashable, Sendable {
    /// A badge rendered by ExplorerPreview's `IconService.badge(_:pointSize:scale:appearance:)`.
    case icon(IconBadge)
    /// A mini-badge for a colour-only signal (SF Symbol in `labelColor`, A11Y-G092).
    case mini(ItemStyle.MiniBadge)
    /// The default application's icon on a thumbnail (VIEW-103).
    case applicationIcon
    /// The video duration on a thumbnail (VIEW-152).
    case videoDuration(String)
    /// The selection check box (VIEW-191).
    case checkbox(MenuItemState.Check)
    /// The lock of a read-only volume's tile (DEV-012) and of a camera's or phone's tile
    /// (DEV-028): drawn like the lock badge, spoken "read-only".
    case readOnlyVolume
    /// An in-flight download container without a live progress (MAC-G052): Safari `.download`,
    /// Chrome/Edge `.crdownload`, Firefox `.part`, `.partial`; `arrow.down.circle.dotted`, spoken
    /// "Partial download".
    case partialDownload
    /// The destination folder of an interrupted copy (OPS-G012): `exclamationmark.arrow.circlepath`,
    /// spoken with its label ("Partial copy", "Partial copy (Finder)").
    case partialCopy(String)

    /// The spoken word of the read-only volume badge ("read-only" / „schreibgeschützt“).
    public static var readOnlyVolumeDescription: String { loc("design.item.state.readOnly") }

    /// The label and spoken word of the partial-download badge ("Partial download" /
    /// „Unvollständiger Download“, MAC-G052).
    public static var partialDownloadDescription: String { loc("design.item.state.partialDownload") }
}

/// A badge with its frame in the icon view (non-flipped coordinates).
public struct PlacedItemBadge: Hashable, Sendable {
    /// The badge.
    public var kind: ItemBadgeKind
    /// The frame.
    public var frame: CGRect
}

/// The badges of an icon and their spoken description.
public struct ItemBadgePlan: Hashable, Sendable {
    /// The badges the view draws as layers, in drawing order.
    public var badges: [PlacedItemBadge]
    /// Every badge state of the item, including the link arrow and access badge that
    /// `IconService` draws into the icon itself, in announcement order.
    public var states: [ItemBadgeKind]

    /// The spoken words of the badge states that Core's `ItemSpeechFormatter` does not announce
    /// (quarantine, cloud status, sharing, Git, access, compression, encryption).
    public var additionalAccessibilityStates: [String] {
        states.compactMap { state -> String? in
            switch state {
            case .icon(let badge):
                switch badge {
                case .aliasArrow, .symbolicLinkArrow, .brokenLink, .locked, .hidden: return nil
                default: return badge.accessibilityDescription
                }
            case .mini(let mini):
                switch mini {
                case .compressed, .encrypted: return mini.accessibilityDescription
                case .cut, .hidden: return nil
                }
            case .readOnlyVolume:
                return ItemBadgeKind.readOnlyVolumeDescription
            case .partialDownload:
                return ItemBadgeKind.partialDownloadDescription
            case .partialCopy(let label):
                return label
            case .applicationIcon, .videoDuration, .checkbox:
                return nil
            }
        }
    }
}

/// Places the badges of an item icon (VIEW-165).
///
/// Fixed positions, each badge ¼ of the icon edge (at least 10 pt, ExplorerPreview's
/// `IconBadgeLayout`): bottom-left the alias/link arrow or broken-link badge, else the video
/// duration; bottom-right the cloud status, then the partial-download badge (MAC-G052), the
/// partial-copy badge (OPS-G012), sharing and Git status to its left (inside thumbnails the default app's icon takes the corner unless a
/// cloud badge is present); top-right the lock (also on read-only volumes and on the tiles of
/// cameras and phones, DEV-028), with quarantine and the compressed mini-badge to its left;
/// top-left the check box, then the hidden and cut mini-badges. Several badges coexist; there is
/// no handler limit.
///
/// On plain icons the link arrow and the access badge are part of `IconService`'s image, so the
/// view does not draw them again; on thumbnails it lays them over.
public enum ItemBadgePlanner {
    /// The share of the thumbnail edge the default app's icon takes (VIEW-103).
    public static let applicationIconFraction: CGFloat = 0.25
    /// The smallest thumbnail that gets the default app's icon.
    public static let applicationIconMinimumThumbnail: CGFloat = 48

    /// Whether an item's tile carries the read-only lock: a read-only volume (DEV-012) or a
    /// device (a camera or a phone, DEV-028; virtual items are read-only only when they stand for
    /// a device). Read-only folders and files of a device do not.
    public static func showsReadOnlyLock(_ item: FileItem) -> Bool {
        guard item.flags.contains(.readOnly) else { return false }
        return item.kind == .volume || item.kind == .virtual
    }

    /// The plan for a content.
    ///
    /// - Parameters:
    ///   - content: what the icon shows.
    ///   - showsThumbnail: a real thumbnail (not the type icon) is displayed.
    ///   - videoDuration: the formatted media duration of the thumbnail, if any.
    ///   - style: the item style (mini-badges for colour-only signals).
    ///   - iconRect: the icon frame in the view.
    public static func plan(for content: ItemIconContent, showsThumbnail: Bool, videoDuration: String? = nil, style: ItemStyle,
                            iconRect: CGRect) -> ItemBadgePlan {
        let item = content.item
        let edge = IconBadgeLayout.badgeEdge(forIconEdge: min(iconRect.width, iconRect.height))
        var badges: [PlacedItemBadge] = []
        var states: [ItemBadgeKind] = []

        func place(_ kind: ItemBadgeKind, at position: IconBadgePosition, index: Int, width: CGFloat? = nil) {
            var frame = IconBadgeLayout.frame(for: position, in: iconRect)
            let step = edge + 1
            switch position {
            case .bottomTrailing, .topTrailing:
                frame.origin.x -= CGFloat(index) * step
            case .topTrailingInner:
                frame.origin.x -= CGFloat(index) * step
            case .bottomLeading, .topLeading:
                frame.origin.x += CGFloat(index) * step
            }
            if let width { frame.size.width = width }
            badges.append(PlacedItemBadge(kind: kind, frame: frame))
        }

        // Bottom-left: link arrow (drawn into plain icons by IconService), else video duration.
        var bottomLeading = false
        if let link = content.linkKind {
            let broken = content.isBrokenLink && content.marksBrokenLinks
            let badge = IconBadge.link(link, isBroken: broken)
            states.append(.icon(badge))
            if showsThumbnail {
                place(.icon(badge), at: .bottomLeading, index: 0)
                bottomLeading = true
            }
        }
        if !bottomLeading, showsThumbnail, content.showsVideoDuration, let videoDuration {
            let width = max(edge * 2, CGFloat(videoDuration.count) * edge * 0.45 + edge * 0.6)
            place(.videoDuration(videoDuration), at: .bottomLeading, index: 0, width: width)
        }

        // Bottom-right: cloud status, then sharing and Git to its left; the access badge is part of folder icons.
        var bottomTrailing = 0
        if let access = content.folderAccess.badge, item.kind == .folder || item.kind == .volume {
            states.append(.icon(access))
        }
        var hasCloudBadge = false
        if content.showsCloudBadge, let status = item.cloudStatus {
            let badge = IconBadge.cloud(CloudBadgeState(status))
            place(.icon(badge), at: .bottomTrailing, index: bottomTrailing)
            states.append(.icon(badge))
            bottomTrailing += 1
            hasCloudBadge = true
        }
        // MAC-G052: a download container without a live progress (the bar replaces the badge
        // while the browser reports one).
        if item.flags.contains(.partialDownload), content.progress == nil {
            place(.partialDownload, at: .bottomTrailing, index: bottomTrailing)
            states.append(.partialDownload)
            bottomTrailing += 1
        }
        // OPS-G012: the destination folder of an interrupted copy.
        if let label = content.partialCopyLabel, !label.isEmpty {
            place(.partialCopy(label), at: .bottomTrailing, index: bottomTrailing)
            states.append(.partialCopy(label))
            bottomTrailing += 1
        }
        if showsThumbnail, content.showsFileIconOnThumbnails, !hasCloudBadge, iconRect.width >= applicationIconMinimumThumbnail,
           item.contentType != nil {
            let side = (min(iconRect.width, iconRect.height) * applicationIconFraction).rounded()
            let frame = CGRect(x: iconRect.maxX - side, y: iconRect.minY, width: side, height: side)
            badges.append(PlacedItemBadge(kind: .applicationIcon, frame: frame))
            bottomTrailing += 1
        }
        if content.isShared {
            place(.icon(.shared), at: .bottomTrailing, index: bottomTrailing)
            states.append(.icon(.shared))
            bottomTrailing += 1
        }
        if let git = content.gitStatus {
            place(.icon(.gitStatus(git)), at: .bottomTrailing, index: bottomTrailing)
            states.append(.icon(.gitStatus(git)))
            bottomTrailing += 1
        }

        // Top-right: lock (locked or encrypted, a read-only volume, DEV-012, or the tile of a
        // camera or phone, which is read-only, DEV-028), quarantine and compressed to its left.
        var topTrailing = 0
        let isLocked = item.flags.contains(.locked) || content.isEncrypted
        if isLocked {
            place(.icon(.locked), at: .topTrailing, index: 0)
            states.append(.icon(.locked))
            topTrailing += 1
        } else if Self.showsReadOnlyLock(item) {
            place(.readOnlyVolume, at: .topTrailing, index: 0)
            states.append(.readOnlyVolume)
            topTrailing += 1
        }
        if content.marksQuarantine, item.flags.contains(.quarantined) {
            place(.icon(.quarantined), at: .topTrailing, index: topTrailing)
            states.append(.icon(.quarantined))
            topTrailing += 1
        }
        let minis = style.miniBadges
        if minis.contains(.compressed) {
            place(.mini(.compressed), at: .topTrailing, index: topTrailing)
            states.append(.mini(.compressed))
            topTrailing += 1
        }
        if content.isEncrypted, style.environment.colorsCompressedAndEncrypted {
            states.append(.mini(.encrypted))
        }

        // Top-left: check box, then hidden and cut mini-badges.
        var topLeading = 0
        if let checkbox = content.checkbox {
            place(.checkbox(checkbox), at: .topLeading, index: 0)
            topLeading += 1
        }
        if minis.contains(.hidden) {
            place(.mini(.hidden), at: .topLeading, index: topLeading)
            states.append(.mini(.hidden))
            topLeading += 1
        }
        if minis.contains(.cut) {
            place(.mini(.cut), at: .topLeading, index: topLeading)
            states.append(.mini(.cut))
            topLeading += 1
        }
        return ItemBadgePlan(badges: badges, states: states)
    }
}
