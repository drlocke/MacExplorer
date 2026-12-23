import Foundation
import UniformTypeIdentifiers

/// The stable identity of an item shown in a view.
///
/// For file system items it is the standardized path (so an item keeps its identity while its
/// attributes change); virtual items (network hosts, libraries, archive entries, volumes in
/// This Mac) use a scheme prefix, for example `"archive:/path/a.zip#docs/readme.txt"`.
public struct ItemID: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
    /// The identity string (standardized path or scheme-prefixed virtual identity).
    public var rawValue: String
    /// An identity from its string.
    public init(rawValue: String) { self.rawValue = rawValue }

    /// The identity of a file system item.
    public init(url: URL) {
        rawValue = url.standardizedFileURL.path
    }

    public var description: String { rawValue }
}

/// What kind of object an item is. Drives icons, default open behaviour and available commands.
public enum ItemKind: String, Codable, Sendable, CaseIterable {
    /// A directory that is not a package.
    case folder
    /// A bundle presented as a file (apps, `.rtfd`, `.pages` …); "Show Package Contents" opens it.
    case package
    /// A regular file.
    case file
    /// A symbolic link (the target kind is in `FileItem.linkTarget`).
    case symlink
    /// A Finder alias file (bookmark file).
    case alias
    /// A mounted volume (shown in This Mac and the navigation pane).
    case volume
    /// A virtual object without a file system counterpart (network host, library, tag, device).
    case virtual
    /// An entry inside an archive being browsed.
    case archiveEntry
    /// A folder inside an archive being browsed.
    case archiveFolder

    /// Whether the item can be navigated into like a folder.
    public var isContainer: Bool {
        switch self {
        case .folder, .volume, .archiveFolder: true
        case .package, .file, .symlink, .alias, .virtual, .archiveEntry: false
        }
    }
}

/// Boolean attributes of an item (Windows attributes and their macOS counterparts).
public struct ItemFlags: OptionSet, Hashable, Codable, Sendable {
    /// The flag bits.
    public let rawValue: UInt32
    /// Flags from their bits.
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// Hidden (dot file or `UF_HIDDEN`); drawn at 50 % opacity when hidden items are shown.
    public static let hidden = ItemFlags(rawValue: 1 << 0)
    /// Locked (`UF_IMMUTABLE`/`uchg`); the Windows "Read-only" attribute maps here.
    public static let locked = ItemFlags(rawValue: 1 << 1)
    /// Not writable by the current user (permissions or read-only volume).
    public static let readOnly = ItemFlags(rawValue: 1 << 2)
    /// Protected system item (inside the sealed system volume or `SF_RESTRICTED`).
    public static let system = ItemFlags(rawValue: 1 << 3)
    /// The file name extension is hidden for this item (`hasHiddenExtension`).
    public static let extensionHidden = ItemFlags(rawValue: 1 << 4)
    /// A package (bundle shown as a file).
    public static let package = ItemFlags(rawValue: 1 << 5)
    /// Executable by the current user.
    public static let executable = ItemFlags(rawValue: 1 << 6)
    /// Carries a quarantine attribute (downloaded from the internet).
    public static let quarantined = ItemFlags(rawValue: 1 << 7)
    /// A dataless cloud placeholder (contents not on this Mac).
    public static let dataless = ItemFlags(rawValue: 1 << 8)
    /// Not readable by the current user.
    public static let unreadable = ItemFlags(rawValue: 1 << 9)
    /// Has a custom Finder icon.
    public static let customIcon = ItemFlags(rawValue: 1 << 10)
    /// Has extended attributes beyond the standard ones.
    public static let hasExtendedAttributes = ItemFlags(rawValue: 1 << 11)
    /// Has an access control list.
    public static let hasACL = ItemFlags(rawValue: 1 << 12)
    /// A mount point (root of another volume).
    public static let mountPoint = ItemFlags(rawValue: 1 << 13)
}

/// A Finder tag as stored on an item.
public struct FinderTag: Hashable, Codable, Sendable {
    /// The tag name as stored (case preserved).
    public var name: String
    /// The tag color (`none` for colorless tags).
    public var color: TagColor

    /// A tag.
    public init(name: String, color: TagColor = .none) {
        self.name = name
        self.color = color
    }

    /// The tag as a reference (for tag locations and filters).
    public var reference: TagRef { TagRef(name: name, color: color) }
}

/// Sync status of an item in iCloud Drive or a File Provider domain (OneDrive, Dropbox …),
/// shown as the Windows "Status" column and overlay icons.
public enum CloudItemStatus: Hashable, Codable, Sendable {
    /// Only in the cloud (dataless placeholder).
    case cloudOnly
    /// Being downloaded; progress 0…1 when known.
    case downloading(progress: Double?)
    /// Downloaded and current ("Available on this device").
    case downloaded
    /// Pinned: always kept on this device.
    case pinned
    /// Being uploaded; progress 0…1 when known.
    case uploading(progress: Double?)
    /// Not uploaded yet while no upload runs (offline, or not picked up by the provider yet);
    /// Finder's badge reads "Waiting to Upload" (DEV-062, OPS-G024). Sorts, groups and filters
    /// as "Sync pending" (`syncing`), like an upload without progress.
    case waitingToUpload
    /// The provider reported an error.
    case error(message: String)
    /// Sync is paused for the item or the provider.
    case paused
    /// Excluded from sync.
    case excluded
}

/// One item as shown in a view: a snapshot of its attributes at load time.
///
/// `FileItem` is an immutable-by-convention value; views receive new snapshots when the item
/// changes. Expensive extended properties (media metadata, Git status) live in `extra` and are
/// loaded lazily for visible columns only.
public struct FileItem: Identifiable, Hashable, Sendable {
    /// The stable identity (file resource identifier or URL).
    public let id: ItemID
    /// The file URL (for archive entries: the archive's URL; see `archivePath`).
    public let url: URL
    /// The on-disk name including the extension.
    public var name: String
    /// The name shown to the user (localized system folder names, extension hiding is applied by
    /// the view according to the settings, not here).
    public var displayName: String
    /// Folder, package, file, symbolic link, alias, volume or virtual item.
    public var kind: ItemKind
    /// The uniform type, when known.
    public var contentType: UTType?
    /// The localized type description ("PNG image" / "PNG-Bild"), cached per type.
    public var typeDescription: String
    /// Logical size in bytes (`totalFileSizeKey`, D-03); nil for folders unless computed.
    public var size: Int64?
    /// Allocated size in bytes ("Size on disk", `totalFileAllocatedSizeKey`).
    public var allocatedSize: Int64?
    /// The creation date.
    public var dateCreated: Date?
    /// The content modification date.
    public var dateModified: Date?
    /// The last access date (D-23).
    public var dateAccessed: Date?
    /// The date the item was added to its folder.
    public var dateAdded: Date?
    /// Hidden, locked, package and the other item flags.
    public var flags: ItemFlags
    /// The Finder tags in stored order.
    public var tags: [FinderTag]
    /// The sync status in iCloud Drive or a File Provider domain, `nil` elsewhere.
    public var cloudStatus: CloudItemStatus?
    /// The resolved target of a symbolic link or alias, if resolvable.
    public var linkTarget: URL?
    /// For entries inside an archive: the path inside the archive.
    public var archivePath: String?
    /// Lazily loaded extended properties.
    public var extra: [PropertyKey: PropertyValue]

    /// An item; `id` defaults to the URL identity, `name` to the URL's last component and `displayName` to the name.
    public init(
        id: ItemID? = nil,
        url: URL,
        name: String? = nil,
        displayName: String? = nil,
        kind: ItemKind,
        contentType: UTType? = nil,
        typeDescription: String = "",
        size: Int64? = nil,
        allocatedSize: Int64? = nil,
        dateCreated: Date? = nil,
        dateModified: Date? = nil,
        dateAccessed: Date? = nil,
        dateAdded: Date? = nil,
        flags: ItemFlags = [],
        tags: [FinderTag] = [],
        cloudStatus: CloudItemStatus? = nil,
        linkTarget: URL? = nil,
        archivePath: String? = nil,
        extra: [PropertyKey: PropertyValue] = [:]
    ) {
        let resolvedName = name ?? url.lastPathComponent
        self.id = id ?? ItemID(url: url)
        self.url = url
        self.name = resolvedName
        self.displayName = displayName ?? resolvedName
        self.kind = kind
        self.contentType = contentType
        self.typeDescription = typeDescription
        self.size = size
        self.allocatedSize = allocatedSize
        self.dateCreated = dateCreated
        self.dateModified = dateModified
        self.dateAccessed = dateAccessed
        self.dateAdded = dateAdded
        self.flags = flags
        self.tags = tags
        self.cloudStatus = cloudStatus
        self.linkTarget = linkTarget
        self.archivePath = archivePath
        self.extra = extra
    }

    /// Whether the item is shown as a folder (sorted with folders, opened by navigating).
    public var isFolderLike: Bool { kind.isContainer }

    /// Whether the item is only listed here and its contents are in the cloud (DEV-062): reading
    /// it would download it.
    public var isCloudOnly: Bool { flags.contains(.dataless) || cloudStatus == .cloudOnly }

    /// The file name extension without the dot ("" for folders and names without one).
    public var fileExtension: String {
        kind == .folder || kind == .volume ? "" : (name as NSString).pathExtension
    }

    /// The name without its extension (the part selected when renaming).
    public var nameWithoutExtension: String {
        let ext = fileExtension
        guard !ext.isEmpty, name.count > ext.count + 1 else { return name }
        return String(name.dropLast(ext.count + 1))
    }

    /// Whether the item is hidden (dot file or `UF_HIDDEN`).
    public var isHidden: Bool { flags.contains(.hidden) }
}
