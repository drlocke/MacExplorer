import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// What opening a virtual item does (hosts, shares, libraries, tags, devices, virtual pins,
/// mapped drives, the System Settings leaf).
public nonisolated enum VirtualItemTarget: Hashable, Codable, Sendable {
    /// Navigates to a location.
    case location(Location)
    /// Mounts a network share or mapped drive with the system authentication UI, then navigates
    /// into the mount point (DEV-043, DEV-052).
    case mount(URL)
    /// Opens a URL with its default handler (System Settings, Printers & Scanners, a device
    /// webpage; PANE-013, DEV-043).
    case openURL(URL)
    /// Downloads a file of a camera or phone to the session folder and opens the copy (DEV-028).
    case deviceFile(DeviceID, path: String)
    /// A disk that is present but has no mounted file system (DEV-005, DEV-011): a readable
    /// disk mounts and opens, an encrypted one asks to unlock, a disk macOS cannot read shows
    /// "This disk isn't readable by macOS" with Format…, Eject and Open Disk Utility.
    case disk(bsdName: String)
    /// An optical drive without a disc (DEV-040, listed only with `view.hideEmptyDrives` off):
    /// nothing opens; Eject opens its tray.
    case opticalDrive(id: String)
    /// Connects to a server over one of its ways in, `nil`: the default one (SRV-003).
    case server(UUID, way: UUID?)
}

/// The connection state a virtual item shows (badges and status texts).
public nonisolated enum VirtualItemStatus: String, Hashable, Codable, Sendable {
    /// A saved mapping or network location that is not mounted: dimmed with a red badge,
    /// "Disconnected" / „Getrennt“ (DEV-052).
    case disconnected
    /// A share that is mounted: the connected badge (DEV-043).
    case connected
    /// A disk that is present but not mounted: "Not mounted" (DEV-005).
    case notMounted

    /// The status text.
    public var text: String {
        switch self {
        case .disconnected: loc("location.status.disconnected")
        case .connected: loc("location.status.connected")
        case .notMounted: loc("location.status.notMounted")
        }
    }
}

/// Virtual items: `FileItem`s without a file-system counterpart whose URL encodes their
/// ``VirtualItemTarget`` and SF Symbol, so opening them needs no registry (the URL scheme is
/// ``scheme``; the identity is `virtual:<namespace>:<key>`).
///
/// Real items keep their file URLs everywhere; only hosts, shares, libraries, tags, devices and
/// virtual pins are virtual. ``navigationLocation(of:)`` answers "where does this item lead" for
/// every item kind, which the navigation tree, drop targets and the open intent use.
public nonisolated enum VirtualItems {
    /// The URL scheme of virtual items.
    public static let scheme = "macexplorer-item"

    private struct Payload: Codable {
        var target: VirtualItemTarget?
        var symbol: String?
        var status: VirtualItemStatus?
    }

    /// The identity of a virtual item.
    public static func id(_ namespace: String, _ key: String) -> ItemID {
        ItemID(rawValue: "virtual:" + namespace + ":" + key)
    }

    /// The URL of a virtual item.
    public static func url(target: VirtualItemTarget?, symbolName: String? = nil, status: VirtualItemStatus? = nil) -> URL {
        let data = (try? JSONEncoder().encode(Payload(target: target, symbol: symbolName, status: status))) ?? Data()
        let encoded = data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: scheme + "://item?d=" + encoded) ?? URL(filePath: "/")
    }

    /// A virtual item.
    ///
    /// - Parameters:
    ///   - id: the identity (``id(_:_:)``).
    ///   - target: what opening does (`nil`: nothing).
    ///   - name: the name (also the display name).
    ///   - kind: `.virtual` unless the item should sort and look like a folder (`.folder` for
    ///     device folders and shares).
    ///   - symbolName: the SF Symbol the views draw.
    ///   - status: the connection state (badges, status text).
    public static func item(
        id: ItemID, target: VirtualItemTarget?, name: String, kind: ItemKind = .virtual, symbolName: String? = nil,
        status: VirtualItemStatus? = nil, typeDescription: String = "", contentType: UTType? = nil, size: Int64? = nil, dateCreated: Date? = nil, dateModified: Date? = nil,
        flags: ItemFlags = [], tags: [FinderTag] = [], extra: [PropertyKey: PropertyValue] = [:]
    ) -> FileItem {
        FileItem(
            id: id, url: url(target: target, symbolName: symbolName, status: status), name: name, displayName: name, kind: kind, contentType: contentType,
            typeDescription: typeDescription, size: size, dateCreated: dateCreated, dateModified: dateModified, flags: flags, tags: tags,
            extra: extra
        )
    }

    /// Whether the item is virtual (its URL uses ``scheme``).
    public static func isVirtual(_ item: FileItem) -> Bool { item.url.scheme == scheme }

    /// The target of a virtual item, `nil` for real items and targetless virtual items.
    public static func target(of item: FileItem) -> VirtualItemTarget? { payload(of: item.url)?.target }

    /// The SF Symbol of a virtual item.
    public static func symbolName(of item: FileItem) -> String? { payload(of: item.url)?.symbol }

    /// The connection state of a virtual item.
    public static func status(of item: FileItem) -> VirtualItemStatus? { payload(of: item.url)?.status }

    /// The colour of a tag item (All Tags, Home's tag chips, tag nodes): the colour of the tag its
    /// target opens, else of its first Finder tag; `nil` for other items. `.none` is a tag
    /// without a colour (drawn as an outlined circle).
    public static func tagColor(of item: FileItem) -> TagColor? {
        if case .location(.tag(let tag))? = target(of: item) {
            return tag.color == .none ? (item.tags.first?.color ?? .none) : tag.color
        }
        return isVirtual(item) ? item.tags.first?.color : nil
    }

    private static func payload(of url: URL) -> Payload? {
        guard url.scheme == scheme, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              var encoded = components.queryItems?.first(where: { $0.name == "d" })?.value else { return nil }
        encoded = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while encoded.count % 4 != 0 { encoded += "=" }
        guard let data = Data(base64Encoded: encoded) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }

    /// The location opening an item navigates to: the target of a virtual item, the folder of a
    /// folder or volume, the inner folder of an archive folder; `nil` for files and targets that
    /// do not navigate.
    public static func navigationLocation(of item: FileItem) -> Location? {
        if isVirtual(item) {
            if case .location(let location)? = target(of: item) { return location }
            return nil
        }
        switch item.kind {
        case .folder, .volume: return .folderLocation(item.url)
        case .archiveFolder: return .archive(archiveURL: item.url, innerPath: item.archivePath ?? "")
        default: return nil
        }
    }
}

extension FileItem {
    /// The item under another identity (Home lists the same file in several sections; each
    /// section entry needs its own identity, the URL stays the file's).
    public nonisolated func withID(_ id: ItemID) -> FileItem {
        FileItem(
            id: id, url: url, name: name, displayName: displayName, kind: kind, contentType: contentType, typeDescription: typeDescription,
            size: size, allocatedSize: allocatedSize, dateCreated: dateCreated, dateModified: dateModified, dateAccessed: dateAccessed,
            dateAdded: dateAdded, flags: flags, tags: tags, cloudStatus: cloudStatus, linkTarget: linkTarget, archivePath: archivePath,
            extra: extra
        )
    }
}

extension FileItem {
    /// The item at another place (MacExplorer renamed or moved it): the identity, URL and names
    /// follow the new path, every other fact stays (SRCH-027: a search result renamed in place).
    public nonisolated func relocated(to newURL: URL) -> FileItem {
        let url = URL(filePath: newURL.path(percentEncoded: false), directoryHint: isFolderLike || self.url.hasDirectoryPath ? .isDirectory : .notDirectory)
        return FileItem(
            url: url, name: url.lastPathComponent, displayName: FileNameCodec.displayName(of: url), kind: kind, contentType: contentType,
            typeDescription: typeDescription, size: size, allocatedSize: allocatedSize, dateCreated: dateCreated, dateModified: dateModified,
            dateAccessed: dateAccessed, dateAdded: dateAdded, flags: flags, tags: tags, cloudStatus: cloudStatus, linkTarget: linkTarget,
            archivePath: archivePath, extra: extra
        )
    }
}

/// Path texts of the virtual locations.
public nonisolated enum PathText {
    /// A POSIX path with the home folder abbreviated as `~` (Location column, tile subtitles,
    /// library locations).
    public static func abbreviated(_ path: String, home: String) -> String {
        let path = Location.normalizedPath(path)
        let home = Location.normalizedPath(home)
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}
