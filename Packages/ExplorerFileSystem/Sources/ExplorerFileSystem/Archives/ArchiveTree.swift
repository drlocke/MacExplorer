import ExplorerCore
import Foundation

/// The folder tree of an archive listing (DEV-078): implied parent folders are synthesized, so
/// `docs/a/readme.txt` without separate folder entries still browses as `docs` › `a`. Builds the
/// ``FileItem``s of one archive folder for `Location.archive(archiveURL:innerPath:)`.
public struct ArchiveTree: Sendable {
    /// One node: an entry or an implied folder.
    public struct Node: Sendable, Hashable {
        /// The "/"-separated path inside the archive ("" for the root).
        public var path: String
        /// The listed entry; `nil` for implied folders.
        public var entry: ArchiveEntry?
        public var isFolder: Bool
        /// The paths of the direct children.
        public var children: [String]
    }

    public let contents: ArchiveContents
    private let nodes: [String: Node]

    public init(contents: ArchiveContents) {
        self.contents = contents
        var nodes: [String: Node] = ["": Node(path: "", entry: nil, isFolder: true, children: [])]
        var childSets: [String: Set<String>] = [:]
        func ensureFolder(_ path: String) {
            guard !path.isEmpty else { return }
            if nodes[path] == nil { nodes[path] = Node(path: path, entry: nil, isFolder: true, children: []) }
            let parent = Self.parentPath(of: path)
            ensureFolder(parent)
            childSets[parent, default: []].insert(path)
        }
        for entry in contents.entries {
            let path = Self.normalized(entry.path)
            guard !path.isEmpty else { continue }
            let parent = Self.parentPath(of: path)
            ensureFolder(parent)
            childSets[parent, default: []].insert(path)
            if let existing = nodes[path], existing.entry != nil, !entry.isDirectory { continue }
            nodes[path] = Node(path: path, entry: entry, isFolder: entry.isDirectory || nodes[path]?.isFolder == true, children: [])
        }
        for (path, children) in childSets {
            nodes[path]?.children = children.sorted()
            if !children.isEmpty { nodes[path]?.isFolder = true }
        }
        self.nodes = nodes
    }

    static func normalized(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: true).filter { $0 != "." }.joined(separator: "/")
    }

    static func parentPath(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    /// The node at `path` ("" is the root).
    public func node(at path: String) -> Node? { nodes[Self.normalized(path)] }

    /// Whether `path` is a folder (listed or implied).
    public func isFolder(_ path: String) -> Bool { node(at: path)?.isFolder ?? false }

    /// The number of entries and implied folders (not counting the root).
    public var nodeCount: Int { nodes.count - 1 }

    /// The items of the folder at `innerPath` (`Location.archive(archiveURL:innerPath:)`), or
    /// `nil` when there is no such folder. Items carry `archivePath` and the archive columns
    /// (`compressedSize`, `passwordProtected`, `compressionMethod`; Core derives the ratio).
    /// With `hidesMacMetadata` (`files.archives.hideMacMetadata`, default true) `__MACOSX`
    /// folders and AppleDouble `._*` entries are left out (DEV-091).
    public func items(in innerPath: String, types: TypeDescriptions = .shared, hidesMacMetadata: Bool = true) -> [FileItem]? {
        guard let folder = node(at: innerPath), folder.isFolder else { return nil }
        return folder.children.compactMap { nodes[$0] }
            .filter { !hidesMacMetadata || !ArchiveMacMetadata.isMacMetadata($0.path) }
            .map { item(for: $0, types: types) }
    }

    /// The item of one node.
    public func item(for node: Node, types: TypeDescriptions = .shared) -> FileItem {
        let name = node.path.split(separator: "/").last.map(String.init) ?? node.path
        let archivePath = Location.normalizedPath(POSIX.path(contents.archiveURL))
        let kind: ItemKind = node.isFolder ? .archiveFolder : .archiveEntry
        let fileExtension = (name as NSString).pathExtension
        let contentType = node.isFolder ? .folder : types.fileType(forExtension: fileExtension)
        var extra: [PropertyKey: PropertyValue] = [:]
        var flags: ItemFlags = []
        if let entry = node.entry, !node.isFolder {
            if let compressed = entry.compressedSize { extra[.compressedSize] = .size(compressed) }
            extra[.passwordProtected] = .bool(entry.isEncrypted)
            if let method = entry.compressionMethod { extra[.compressionMethod] = .string(method) }
            if entry.posixPermissions.map({ $0 & 0o111 != 0 }) == true { flags.insert(.executable) }
        }
        if name.hasPrefix(".") { flags.insert(.hidden) }
        if contents.format != .zip { flags.insert(.readOnly) }
        let typeDescription = node.entry?.isSymbolicLink == true
            ? types.typeDescription(kind: .symlink, name: name, contentType: nil)
            : types.typeDescription(kind: node.isFolder ? .folder : .file, name: name, contentType: contentType)
        return FileItem(
            id: ItemID(rawValue: "archive:" + archivePath + "#" + node.path),
            url: contents.archiveURL,
            name: name,
            displayName: FileNameCodec.display(name),
            kind: kind,
            contentType: contentType,
            typeDescription: typeDescription,
            size: node.isFolder ? nil : node.entry?.size,
            dateModified: node.entry?.dateModified,
            flags: flags,
            linkTarget: nil,
            archivePath: node.path,
            extra: extra
        )
    }
}

/// macOS metadata inside archives (DEV-091): the `__MACOSX` folder that Finder's Compress
/// (`ditto -c -k --sequesterRsrc`) writes, with one AppleDouble file `._name` per item that has
/// extended attributes, Finder info or a resource fork.
public enum ArchiveMacMetadata {
    /// The folder name.
    public static let folderName = "__MACOSX"
    /// The prefix of AppleDouble names.
    public static let appleDoublePrefix = "._"

    /// What an entry is.
    public enum Role: Sendable, Hashable {
        /// An ordinary entry.
        case content
        /// `__MACOSX` itself or an entry below it that is not an AppleDouble file.
        case container
        /// An AppleDouble file carrying the metadata of the item at `targetPath`
        /// (`__MACOSX/sub/._file.txt` → `sub/file.txt`).
        case appleDouble(targetPath: String)
    }

    /// The role of an entry path ("/"-separated, normalized).
    public static func role(of path: String) -> Role {
        let components = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard components.first == folderName else { return .content }
        guard components.count >= 2, let last = components.last, last.hasPrefix(appleDoublePrefix), last.count > appleDoublePrefix.count else {
            return .container
        }
        let target = components.dropFirst().dropLast() + [String(last.dropFirst(appleDoublePrefix.count))]
        return .appleDouble(targetPath: target.joined(separator: "/"))
    }

    /// Whether browsing hides the entry: anything below `__MACOSX` and every `._*` name.
    public static func isMacMetadata(_ path: String) -> Bool {
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        if components.first == Substring(folderName) { return true }
        return components.last.map { $0.hasPrefix(appleDoublePrefix) && $0.count > appleDoublePrefix.count } ?? false
    }
}

/// The AppleDouble file format (RFC 1740): magic 0x00051607, big-endian.
enum AppleDouble {
    static let magic: [UInt8] = [0x00, 0x05, 0x16, 0x07]

    /// Whether `data` starts with the AppleDouble magic number.
    static func isAppleDouble(_ data: Data) -> Bool {
        data.count >= 26 && Array(data.prefix(4)) == magic
    }
}
