import AppKit
import ExplorerCore
import ExplorerFileSystem
import Foundation

extension FolderAccessClass {
    /// Whether items can be dropped or pasted into a folder of this class: it must be writable
    /// and searchable (normal folders and write-only drop boxes, NAV-G020, NAV-G022).
    nonisolated var acceptsDrops: Bool {
        switch self {
        case .normal, .writeOnly: true
        case .readOnly, .traverseOnly, .listOnly, .noAccess: false
        }
    }

    /// Whether the folder's items can be listed (spring-loading, NAV-G014): write-only drop
    /// boxes, traverse-only and no-access folders cannot; list-only folders show their names.
    nonisolated var isListable: Bool {
        switch self {
        case .normal, .readOnly, .listOnly: true
        case .writeOnly, .traverseOnly, .noAccess: false
        }
    }
}

/// The operation a drop performs.
public nonisolated enum DropOperation: Hashable, Sendable {
    /// Nothing (refused, or a plain drag within the items' own folder, OPS-038).
    case none
    /// Move.
    case move
    /// Copy (a duplicate within the same folder).
    case copy
    /// Create aliases.
    case alias
    /// Move to Trash (Trash targets).
    case moveToTrash
    /// Delete permanently (⌥ on a Trash target, with confirmation).
    case deletePermanently
    /// Add a tag without moving (tag views, MAC-G021).
    case addTag(TagRef)

    /// The `NSDragOperation` the destination returns (the cursor badge follows it). Tagging shows
    /// the generic badge without "+", because the items stay where they are (MAC-G021).
    public var dragOperation: NSDragOperation {
        switch self {
        case .none: []
        case .move, .moveToTrash, .deletePermanently: .move
        case .copy: .copy
        case .addTag: .generic
        case .alias: .link
        }
    }

    /// The hover hint of the drops ExplorerDesign's `DropDescription` does not describe: adding a
    /// tag in a tag view ("Add Tag “Red”" / „Tag „Rot“ hinzufügen“, SEARCH-G009, MAC-G021) and
    /// deleting permanently with ⌥ on the Trash ("Delete Permanently"). The captions of moves,
    /// copies, aliases and Move to Trash are `DropDescription`'s (OPS-024, D-74), so a label and
    /// the operation it performs always come from the same value; `nil` for those.
    public var hoverHint: String? {
        switch self {
        case .addTag(let tag): loc("drop.caption.addTag \(tag.name)")
        case .deletePermanently: loc("drop.caption.delete")
        case .none, .move, .copy, .alias, .moveToTrash: nil
        }
    }
}

/// The modifier keys that decide a drop (the Mac scheme of OPS-023, §5.8).
public nonisolated struct DropModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// ⌥: copy.
    public static let option = DropModifiers(rawValue: 1 << 0)
    /// ⌘: move.
    public static let command = DropModifiers(rawValue: 1 << 1)
    /// ⇧: move (Windows Shift).
    public static let shift = DropModifiers(rawValue: 1 << 2)
}

/// A dragged item.
public nonisolated struct DropSource: Hashable, Sendable {
    /// The item.
    public var url: URL
    /// Whether it is a folder (the ancestor test of OPS-039).
    public var isFolder: Bool
    /// `volumeIdentifierKey` of its volume.
    public var volumeID: String?
    /// Whether its volume is read-only (always copy).
    public var isOnReadOnlyVolume: Bool

    /// A source.
    public init(url: URL, isFolder: Bool, volumeID: String?, isOnReadOnlyVolume: Bool = false) {
        self.url = url
        self.isFolder = isFolder
        self.volumeID = volumeID
        self.isOnReadOnlyVolume = isOnReadOnlyVolume
    }
}

/// What a drop lands on.
public nonisolated enum DropTarget: Hashable, Sendable {
    /// A folder (item, breadcrumb segment, navigation-pane node, tab, background).
    case folder(URL, volumeID: String?, isReadOnly: Bool, accessClass: FolderAccessClass?)
    /// The Trash.
    case trash
    /// A tag view (adds the tag).
    case tag(TagRef)
    /// A location that refuses drops (This Mac root, Network, search results, Gallery, Home,
    /// unmounted network items).
    case refusing
}

/// The decision of a drop.
///
/// Every drop target builds it through ``DropPolicy`` or ``DropOperationResolver``; targets
/// that decide drops without file URLs themselves (promises, web links and text copy into
/// folders) and tests build one with ``init(operation:showsMenu:needsDropBoxWarning:)``.
public nonisolated struct DropDecision: Hashable, Sendable {
    /// The operation.
    public var operation: DropOperation
    /// The drop menu is shown instead (secondary-button drag, `keyboard.alwaysAskOnDrop`).
    public var showsMenu: Bool
    /// The write-only destination asks the drop-box warning first (NAV-G022).
    public var needsDropBoxWarning: Bool

    /// A decision.
    public init(operation: DropOperation, showsMenu: Bool = false, needsDropBoxWarning: Bool = false) {
        self.operation = operation
        self.showsMenu = showsMenu
        self.needsDropBoxWarning = needsDropBoxWarning
    }

    /// A refused drop (no highlight, no badge).
    public static let refused = DropDecision(operation: .none)

    /// Whether the drop is refused (no highlight, no badge).
    public var isRefused: Bool { operation == .none && !showsMenu }

    /// The operation AppKit shows as the cursor badge while the drag hovers the target: the
    /// operation's badge, the copy badge while the drop menu decides (secondary-button drag,
    /// `keyboard.alwaysAskOnDrop`), nothing when refused.
    public var cursorOperation: NSDragOperation {
        if showsMenu, operation == .none { return .copy }
        return operation.dragOperation
    }
}

/// Windows and Mac drop semantics (OPS-022, OPS-023, OPS-038, OPS-039): a pure function used by
/// every destination (item views, breadcrumb, navigation pane, tabs, the command bar's Trash).
public nonisolated enum DropPolicy {
    /// The operation of a drop.
    ///
    /// - Parameters:
    ///   - sources: the dragged items.
    ///   - target: the drop target.
    ///   - modifiers: the modifiers at the moment of the drop (or of the update).
    ///   - sourceMask: the operations the dragging source allows (copy-only sources such as Mail).
    ///   - alwaysAsks: `keyboard.alwaysAskOnDrop` or a secondary-button drag.
    ///   - warnsBeforeDropBox: `files.warnBeforeDropBox`.
    ///   - isFolderReference: the drag is a reference to a folder (the address bar's location
    ///     icon or a breadcrumb segment, NAV-011, NAV-020): a plain drop creates an alias, ⌥ copies,
    ///     and the folder is never moved.
    public static func decide(sources: [DropSource], target: DropTarget, modifiers: DropModifiers, sourceMask: NSDragOperation = .every,
                              alwaysAsks: Bool = false, warnsBeforeDropBox: Bool = true, isFolderReference: Bool = false) -> DropDecision {
        guard !sources.isEmpty else { return .refused }
        switch target {
        case .refusing:
            return .refused
        case .trash:
            // Items of a read-only volume (a disk image, a locked card) can be neither moved to
            // the Trash nor deleted (OPS-002, like Cut).
            if sources.contains(where: \.isOnReadOnlyVolume) { return .refused }
            let operation: DropOperation = modifiers.contains(.option) ? .deletePermanently : .moveToTrash
            return DropDecision(operation: allowed(operation, by: sourceMask) ? operation : .none, showsMenu: false, needsDropBoxWarning: false)
        case .tag(let tag):
            return DropDecision(operation: .addTag(tag), showsMenu: false, needsDropBoxWarning: false)
        case .folder(let folder, let volumeID, let isReadOnly, let accessClass):
            if isReadOnly || !(accessClass?.acceptsDrops ?? true) { return .refused }
            // Paths compare in their canonical form: `/private/tmp` is `/tmp`, firmlinked
            // `/System/Volumes/Data/Users` is `/Users`; a symbolic link to a folder arrives as its
            // resolved target (``DragPasteboard/dropTarget(forItem:)``), so a folder can never be
            // dropped into itself through a link either (OPS-039).
            let folderPath = Location.canonicalPath(folder.modelPath)
            for source in sources where source.isFolder {
                let path = Location.canonicalPath(source.url.modelPath)
                if folderPath == path || Location.path(folderPath, isInside: path) {
                    return .refused
                }
            }
            let sameFolder = sources.allSatisfy { Location.canonicalPath($0.url.deletingLastPathComponent().modelPath) == folderPath }
            var operation: DropOperation
            if BurnFolders.isBurnFolder(folder) {
                // A burn folder collects aliases; nothing is copied before the disc is burned (DEV-038).
                operation = restricted(.alias, to: sourceMask.subtracting([.move, .generic, .delete]))
                return DropDecision(operation: operation, showsMenu: false, needsDropBoxWarning: false)
            }
            if isFolderReference {
                // NAV-011: the location icon makes an alias; ⌥ copies; nothing moves the folder.
                operation = modifiers.contains(.option) && !modifiers.contains(.command) ? .copy : .alias
                operation = restricted(operation, to: sourceMask.subtracting([.move, .generic, .delete]))
                return DropDecision(operation: operation, showsMenu: alwaysAsks,
                                    needsDropBoxWarning: warnsBeforeDropBox && accessClass == .writeOnly && operation != .none)
            }
            if modifiers.contains(.option), modifiers.contains(.command) {
                operation = .alias
            } else if modifiers.contains(.option) {
                operation = .copy
            } else if modifiers.contains(.command) || modifiers.contains(.shift) {
                operation = sameFolder ? .none : .move
            } else if sameFolder {
                operation = .none
            } else {
                let sameVolume = sources.allSatisfy { $0.volumeID != nil && $0.volumeID == volumeID }
                let readOnlySource = sources.contains(where: \.isOnReadOnlyVolume)
                operation = sameVolume && !readOnlySource ? .move : .copy
            }
            if operation == .move, sources.contains(where: \.isOnReadOnlyVolume) { operation = .copy }
            operation = restricted(operation, to: sourceMask)
            let menu = alwaysAsks && !sameFolder
            return DropDecision(operation: operation, showsMenu: menu,
                                needsDropBoxWarning: warnsBeforeDropBox && accessClass == .writeOnly && (operation != .none || menu))
        }
    }

    /// Whether items can be dropped onto an archive item (OPS-032): only ZIP archives are updated
    /// in place; every other format refuses the drop.
    public static func acceptsDrops(onArchive archive: URL) -> Bool {
        ArchiveFormat(fileName: archive.lastPathComponent) == .zip
    }

    /// The feedback of a refused drop onto (or into) an archive MacExplorer only reads (DEV-079):
    /// "Items can only be added to ZIP archives." for every archive format except ZIP; `nil` for
    /// ZIP archives and for files that are no archives.
    public static func archiveDropRefusal(for archive: URL) -> String? {
        guard let format = ArchiveFormat(fileName: archive.lastPathComponent), format != .zip else { return nil }
        return ArchiveMessages.onlyZipAcceptsItems
    }

    /// The decision of a drop onto a ZIP item in the item list (OPS-032): the items are copied
    /// into the archive (caption "Copy to “a.zip”", the conflict dialog for existing entry
    /// names), whatever the modifiers; the drop menu is not offered because copying is the only
    /// choice. Refused for other archive formats, for a drag that contains the archive itself
    /// (or a folder containing it), for read-only archives and for sources that do not allow
    /// copying (``DragPasteboard/performArchiveDrop(_:onto:origin:)`` performs it).
    public static func decideArchiveDrop(sources: [DropSource], archive: URL, isReadOnly: Bool = false, sourceMask: NSDragOperation = .every) -> DropDecision {
        guard !sources.isEmpty, !isReadOnly, acceptsDrops(onArchive: archive), sourceMask.contains(.copy) || sourceMask.contains(.generic) else {
            return .refused
        }
        let archivePath = archive.modelPath
        for source in sources {
            let path = source.url.modelPath
            if path == archivePath || (source.isFolder && archivePath.hasPrefix(path + "/")) { return .refused }
        }
        return DropDecision(operation: .copy)
    }

    private static func allowed(_ operation: DropOperation, by mask: NSDragOperation) -> Bool {
        operation.dragOperation.isEmpty || !mask.intersection(operation.dragOperation.union(operation == .move ? .generic : [])).isEmpty
    }

    /// Restricts an operation to the source's mask: a forbidden operation falls back to copy,
    /// then move, then alias.
    private static func restricted(_ operation: DropOperation, to mask: NSDragOperation) -> DropOperation {
        guard operation != .none, !allowed(operation, by: mask) else { return operation }
        if mask.contains(.copy) { return .copy }
        if mask.contains(.move) || mask.contains(.generic) { return .move }
        if mask.contains(.link) { return .alias }
        return .none
    }
}

/// Decides drops from the dragging session at the moment of the drop (A11Y-G111): the modifiers
/// come from the source operation mask AppKit derives from the pressed keys, plus ⇧ from the
/// current modifier flags; `draggingUpdated` uses the same function, so the caption always
/// equals the performed operation.
public nonisolated enum DropOperationResolver {
    /// The modifiers of a dragging session.
    ///
    /// AppKit narrows the source mask with the keys: ⌥ → copy, ⌘ → generic/move, ⌥⌘ → link.
    /// `ownDragMask` is the mask MacExplorer's own drags offer (every operation).
    public static func modifiers(sourceMask: NSDragOperation, modifierFlags: NSEvent.ModifierFlags, ownDragMask: NSDragOperation = .every) -> DropModifiers {
        var modifiers: DropModifiers = []
        if modifierFlags.contains(.option) { modifiers.insert(.option) }
        if modifierFlags.contains(.command) { modifiers.insert(.command) }
        if modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        // Sticky Keys and remote input can report the narrowed mask without flags.
        if modifiers.isEmpty, sourceMask != ownDragMask {
            if sourceMask == .link { modifiers = [.option, .command] } else if sourceMask == .copy { modifiers = [.option] } else if sourceMask == .generic || sourceMask == .move {
                modifiers = [.command]
            }
        }
        return modifiers
    }

    /// The decision at drop time (and for the caption during `draggingUpdated`); a folder
    /// reference (the location icon, a breadcrumb segment) creates an alias (NAV-011).
    public static func decide(sources: [DropSource], target: DropTarget, sourceMask: NSDragOperation, modifierFlags: NSEvent.ModifierFlags,
                              isSecondaryButton: Bool, settings: AppSettings, isFolderReference: Bool = false) -> DropDecision {
        let modifiers = isFolderReference ? folderReferenceModifiers(modifierFlags: modifierFlags) : modifiers(sourceMask: sourceMask, modifierFlags: modifierFlags)
        return DropPolicy.decide(sources: sources, target: target, modifiers: modifiers, sourceMask: sourceMask,
                                 alwaysAsks: isSecondaryButton || settings[AppSettings.Keys.keyboardAlwaysAskOnDrop],
                                 warnsBeforeDropBox: settings[AppSettings.Keys.filesWarnBeforeDropBox], isFolderReference: isFolderReference)
    }

    /// The modifiers of a folder-reference drag: only the pressed keys count, because its
    /// copy-and-link mask is not narrowed by keys (AppKit would report it as a ⌥⌘ alias drag).
    static func folderReferenceModifiers(modifierFlags: NSEvent.ModifierFlags) -> DropModifiers {
        var modifiers: DropModifiers = []
        if modifierFlags.contains(.option) { modifiers.insert(.option) }
        if modifierFlags.contains(.command) { modifiers.insert(.command) }
        if modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        return modifiers
    }
}
