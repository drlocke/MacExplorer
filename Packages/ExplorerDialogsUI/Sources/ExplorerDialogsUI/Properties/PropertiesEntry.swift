import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// What kind of object a Properties window shows; decides the tabs (PANE-107).
public enum PropertiesKind: String, Hashable, Sendable {
    /// A regular file.
    case file
    /// A folder.
    case folder
    /// A package shown as a file (documents bundles).
    case package
    /// An app bundle (Signature tab, More Info with version and architecture).
    case application
    /// A Finder alias.
    case alias
    /// A symbolic link.
    case symbolicLink
    /// A `.webloc`, `.inetloc` or `.url` file (Link tab, PANE-158).
    case internetShortcut
    /// A Windows `.lnk` file (read-only Windows Shortcut tab).
    case windowsShortcut
    /// A mounted volume (its mount point).
    case volume
    /// An item in a Trash (PANE-161).
    case trashItem
    /// Several items (PANE-142).
    case multiple
}

/// The facts of one item shown by a Properties window.
public struct PropertiesEntry: Hashable {
    /// The item's URL.
    public var url: URL
    /// The item with T2 details; `nil` when it does not exist (any more).
    public var item: FileItem?
    /// The attributes (flags, owner, mode, ACL, quarantine); `nil` when unreadable.
    public var attributes: ItemAttributes?
    /// The Trash record of an item in a Trash.
    public var trashItem: TrashItem?
    /// The volume whose mount point the item is.
    public var volume: VolumeRecord?
    /// The volume that contains the item.
    public var containingVolume: VolumeRecord?
    /// Lazily read properties (Date last opened, Date attributes changed, version, copyright,
    /// architecture, comments).
    public var metadata: [PropertyKey: PropertyValue]
    /// The fields the property writers can change.
    public var writableFields: Set<PropertyField>
    /// Whether the item has a custom icon.
    public var hasCustomIcon: Bool
    /// Whether transparent compression is possible / active.
    public var compressionSupported: Bool
    public var isCompressed: Bool
    /// The current user's access.
    public var access: EffectiveAccess?
    /// The default app (files).
    public var defaultApplication: ApplicationInfo?
    /// Alias facts.
    public var alias: AliasFacts?
    /// The target text of a symbolic link.
    public var symbolicLinkDestination: String?
    /// The address of an internet shortcut.
    public var internetShortcut: InternetShortcutReader.Shortcut?
    /// The fields of a Windows shortcut.
    public var shellLink: ShellLinkParser.ShellLink?
    /// Whether the Signature tab applies.
    public var showsSignatureTab: Bool

    /// An entry with only the URL (before loading).
    public init(url: URL) {
        self.url = url
        metadata = [:]
        writableFields = []
        hasCustomIcon = false
        compressionSupported = false
        isCompressed = false
        showsSignatureTab = false
    }

    /// Whether the item exists.
    public var exists: Bool { item != nil }

    /// The display name.
    public var displayName: String { item?.displayName ?? FileNameCodec.displayName(of: url) }

    /// The kind of the single item.
    public var kind: PropertiesKind {
        if trashItem != nil { return .trashItem }
        if volume != nil || item?.kind == .volume { return .volume }
        guard let item else { return url.hasDirectoryPath ? .folder : .file }
        switch item.kind {
        case .folder, .archiveFolder: return .folder
        case .alias: return .alias
        case .symlink: return .symbolicLink
        case .volume: return .volume
        case .package:
            return item.contentType?.conforms(to: .application) == true || url.pathExtension.lowercased() == "app" ? .application : .package
        case .file, .virtual, .archiveEntry:
            let ext = url.pathExtension.lowercased()
            if InternetShortcutReader.fileExtensions.contains(ext) { return .internetShortcut }
            if ext == "lnk" { return .windowsShortcut }
            return .file
        }
    }

    /// Whether the item is a folder (or a volume root) for attribute scopes.
    public var isFolderLike: Bool {
        switch kind {
        case .folder, .volume: true
        default: false
        }
    }

    /// Whether the name begins with a period (Hidden is fixed, DEV-164).
    public var hasDotName: Bool { (item?.name ?? url.lastPathComponent).hasPrefix(".") }

    /// Whether the item is locked (Read-only).
    public var isLocked: Bool { attributes?.isLocked ?? item?.flags.contains(.locked) ?? false }

    /// Whether the item is hidden.
    public var isHidden: Bool { attributes?.isHidden ?? item?.flags.contains(.hidden) ?? false }

    /// Whether the item carries a quarantine (downloaded, PANE-118).
    public var isQuarantined: Bool { attributes?.quarantine != nil || item?.flags.contains(.quarantined) == true }

    /// The Finder tags.
    public var tags: [FinderTag] { item?.tags ?? [] }

    /// The Finder comment.
    public var comment: String? {
        if case .string(let text)? = metadata[.comments], !text.isEmpty { return text }
        return nil
    }

    /// Whether the extension is hidden (`hasHiddenExtension`).
    public var hasHiddenExtension: Bool { item?.flags.contains(.extensionHidden) ?? false }

    /// Whether the stationery pad flag is set (FinderInfo `kIsStationery`).
    public var isStationery: Bool { attributes?.finderInfo.map { $0.finderFlags & 0x0800 != 0 } ?? false }

    /// Whether the item is excluded from Time Machine backups (attribute letter E).
    public var isExcludedFromBackup: Bool { item?.flags.contains(.excludedFromBackup) ?? false }

    /// The parent folder (POSIX path, PANE-111): a Trash item shows its origin instead.
    public var parentPath: String {
        Location.normalizedPath(url.deletingLastPathComponent().path(percentEncoded: false))
    }

    /// The item's content type.
    public var contentType: UTType? { item?.contentType ?? UTType(filenameExtension: url.pathExtension) }
}

/// A tag of the Tags field with the number of items that carry it (MAC-G026).
public struct PropertiesTag: Hashable, Sendable, Identifiable {
    /// The tag (name and colour).
    public var tag: FinderTag
    /// On how many of the items it is.
    public var count: Int
    /// Of how many items.
    public var total: Int

    /// A tag.
    public init(tag: FinderTag, count: Int, total: Int) {
        self.tag = tag
        self.count = count
        self.total = total
    }

    public var id: String { TagRef(name: tag.name).normalizedName }

    /// Whether only some items carry the tag (a dashed token).
    public var isMixed: Bool { count < total }
}

/// The summary of several items (PANE-142) and the tri-state attributes of any selection.
public struct PropertiesSummary: Hashable {
    /// Files (packages count as files).
    public var fileCount: Int
    /// Folders.
    public var folderCount: Int
    /// "All of type Plain Text Document" or `nil` for mixed types.
    public var commonType: String?
    /// The common parent folder, `nil` when the items are in several folders.
    public var commonFolder: String?
    /// Read-only: on, off or mixed.
    public var locked: NSControl.StateValue
    /// Hidden: on, off or mixed.
    public var hidden: NSControl.StateValue
    /// Whether every hidden item is hidden because of a dot name (the box is fixed).
    public var hiddenIsFixed: Bool
    /// The tags with counts, in first-seen order.
    public var tags: [PropertiesTag]
    /// The summed logical sizes of the files (folders are added by the live walk).
    public var fileBytes: Int64
    public var fileAllocatedBytes: Int64

    /// The summary of `entries`.
    public init(entries: [PropertiesEntry]) {
        let existing = entries.filter(\.exists)
        folderCount = existing.filter(\.isFolderLike).count
        fileCount = existing.count - folderCount
        let types = Set(existing.map { $0.item?.typeDescription ?? "" })
        commonType = types.count == 1 ? types.first.flatMap { $0.isEmpty ? nil : $0 } : nil
        let folders = Set(existing.map(\.parentPath))
        commonFolder = folders.count == 1 ? folders.first : nil
        locked = Self.state(existing.map(\.isLocked))
        hidden = Self.state(existing.map(\.isHidden))
        hiddenIsFixed = !existing.isEmpty && existing.allSatisfy(\.hasDotName)
        var order: [String] = []
        var byName: [String: PropertiesTag] = [:]
        for entry in existing {
            for tag in entry.tags {
                let key = TagRef(name: tag.name).normalizedName
                if var known = byName[key] {
                    known.count += 1
                    byName[key] = known
                } else {
                    order.append(key)
                    byName[key] = PropertiesTag(tag: tag, count: 1, total: existing.count)
                }
            }
        }
        tags = order.compactMap { byName[$0] }
        fileBytes = existing.filter { !$0.isFolderLike }.reduce(0) { $0 + ($1.item?.size ?? 0) }
        fileAllocatedBytes = existing.filter { !$0.isFolderLike }.reduce(0) { $0 + ($1.item?.allocatedSize ?? $1.item?.size ?? 0) }
    }

    /// The tri-state value of Boolean flags.
    public static func state(_ values: [Bool]) -> NSControl.StateValue {
        guard let first = values.first else { return .off }
        return values.allSatisfy { $0 == first } ? (first ? .on : .off) : .mixed
    }
}

/// Loads ``PropertiesEntry`` values through the Model's services and the data source.
@MainActor
enum PropertiesLoader {
    /// The T2 details a Properties window needs.
    static let detailKeys: ItemDetailKeys = [.localizedName, .tags, .quarantine, .whereFrom, .accessControlList, .linkTarget, .cloudStatus,
                                             .excludedFromBackup, .internetShortcut]

    /// The lazily read properties of the General tab.
    static let metadataKeys: Set<PropertyKey> = [.dateLastOpened, .dateAttributesChanged, .version, .copyright, .architecture, .comments,
                                                 .whereFrom, .dateDownloaded]

    /// Loads one entry; `complete` also reads what only a single-item window shows.
    static func load(_ url: URL, app: AppModel, dataSource: any PropertiesDataSource, complete: Bool) async -> PropertiesEntry {
        var entry = PropertiesEntry(url: url)
        entry.item = try? await app.services.details.item(at: url, details: detailKeys)
        entry.attributes = try? await dataSource.attributes(of: url)
        entry.trashItem = app.trash.trashItem(for: ItemID(url: url))
        // A volume's Properties read its capacity now: the list may be up to a minute old (DEV-002).
        if let volume = app.volumes.volume(mountedAt: url) { entry.volume = await app.capacities.refreshed(volume) }
        entry.containingVolume = app.volumes.volume(containing: url)
        guard complete, let item = entry.item else { return entry }
        entry.metadata = await app.services.metadata.values(for: item, keys: metadataKeys, allowsSpotlight: true)
        entry.writableFields = await dataSource.writableFields(for: url)
        entry.hasCustomIcon = await dataSource.hasCustomIcon(url)
        let compression = await dataSource.compression(of: url)
        entry.compressionSupported = compression.isSupported
        entry.isCompressed = compression.isCompressed
        entry.access = await dataSource.currentUserAccess(to: url)
        switch entry.kind {
        case .file, .package, .internetShortcut, .windowsShortcut:
            entry.defaultApplication = await dataSource.defaultApplication(for: url)
        case .alias:
            entry.alias = await dataSource.aliasFacts(of: url)
        case .symbolicLink:
            entry.symbolicLinkDestination = await dataSource.symbolicLinkDestination(of: url)
        default:
            break
        }
        switch entry.kind {
        case .internetShortcut: entry.internetShortcut = await dataSource.internetShortcut(at: url)
        case .windowsShortcut: entry.shellLink = await dataSource.shellLink(at: url)
        default: break
        }
        // Finding a signature reads the file: an item that is only in the cloud has no Signature tab (DEV-067).
        if !item.flags.contains(.dataless), entry.kind == .application || entry.kind == .file || entry.kind == .package {
            entry.showsSignatureTab = await dataSource.showsSignatureTab(for: url)
        }
        return entry
    }
}
