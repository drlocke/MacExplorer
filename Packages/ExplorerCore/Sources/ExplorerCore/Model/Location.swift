import Foundation

/// A place a tab can show: a real folder or one of the virtual locations of Windows File
/// Explorer (Home, This PC, Network, Recycle Bin, Libraries, Gallery, search results) plus the
/// Mac-specific ones (tags, Applications, cameras).
///
/// `Location` is a value: two tabs showing the same place have equal locations. It is `Codable`
/// so sessions, history and pins can persist it.
public indirect enum Location: Hashable, Codable, Sendable {
    /// Any directory, including volume roots and packages opened as folders.
    case folder(URL)
    /// Windows 11 "Home": Quick access, Favorites, Recent.
    case home
    /// "This PC": standard folders, devices and drives, network locations.
    case thisMac
    /// Discovered computers and saved network locations.
    case network
    /// The shares of one network computer.
    case networkHost(NetworkHost)
    /// The Recycle Bin: the contents of every trash folder on every volume.
    case trash
    /// The Libraries root.
    case libraries
    /// One library (aggregated view of its included folders).
    case library(LibraryID)
    /// Windows 11 Gallery: photo and video timeline of the collection folders.
    case gallery
    /// Search results for a query in a scope.
    case search(SearchRequest)
    /// A folder inside an archive (`innerPath` is "" for the archive root, otherwise a
    /// "/"-separated path without leading or trailing slash).
    case archive(archiveURL: URL, innerPath: String)
    /// All items with a Finder tag.
    case tag(TagRef)
    /// The list of all tags ("All Tags…").
    case allTags
    /// A virtual union folder whose items keep their real URLs (Applications, Utilities).
    case special(SpecialFolderID)
    /// A camera, phone or scanner (ImageCaptureCore); `innerPath` is "" for the device root,
    /// otherwise a folder path such as "DCIM/100APPLE" (browsable like an archive).
    case device(DeviceID, innerPath: String)
    /// The disk space analysis of a folder or drive (DEV-206 … DEV-209).
    case storage(StorageView)
    /// Two folders or two files next to each other with their differences (CMP-001).
    case comparison(ComparisonRequest)
    /// The servers of a group with their ways in, or every server (`nil`) (SRV-004).
    case servers(group: UUID?)

    /// The file system folder behind the location, if it is a real folder.
    public var folderURL: URL? {
        if case .folder(let url) = self { return url }
        return nil
    }

    /// Whether the location is backed by one real directory whose contents can be changed
    /// directly (new folder, paste, drop).
    public var isFileSystemFolder: Bool { folderURL != nil }

    /// Whether the location is virtual (computed from several sources, not one directory).
    public var isVirtual: Bool { !isFileSystemFolder }
}

/// A computer on the network, discovered through Bonjour or entered by the user.
public struct NetworkHost: Hashable, Codable, Sendable {
    /// The Bonjour service name or the host name the user typed (for example "Office NAS").
    public var name: String
    /// The resolvable host name, if known (for example "office-nas.local").
    public var hostName: String?
    /// The Bonjour service types the host advertises (for example `["_smb._tcp"]`).
    public var serviceTypes: [String]
    /// The Bonjour domain (usually "local.").
    public var domain: String

    /// A host; the domain defaults to `local.`.
    public init(name: String, hostName: String? = nil, serviceTypes: [String] = [], domain: String = "local.") {
        self.name = name
        self.hostName = hostName
        self.serviceTypes = serviceTypes
        self.domain = domain
    }
}

/// One page of a disk space analysis: the folder shown, the folder or drive that was analysed,
/// and the way the results are listed.
public struct StorageView: Hashable, Codable, Sendable {
    /// How the results are listed.
    public enum Mode: String, Hashable, Codable, Sendable, CaseIterable {
        /// The contents of the folder, largest first, with the chart (DEV-206).
        case folders
        /// The largest files of the folder and all its subfolders (DEV-207).
        case largestFiles
        /// Groups of files with the same contents (DEV-208).
        case duplicates
    }

    /// The folder or drive the analysis started at.
    public var root: URL
    /// The folder shown: the root or a folder inside it.
    public var folder: URL
    /// The way the results are listed.
    public var mode: Mode

    /// A page; without `folder` it shows the root.
    public init(root: URL, folder: URL? = nil, mode: Mode = .folders) {
        self.root = root
        self.folder = folder ?? root
        self.mode = mode
    }

    /// The normalized path of ``root``.
    public var rootPath: String { Location.normalizedPath(root.path(percentEncoded: false)) }
    /// The normalized path of ``folder``.
    public var folderPath: String { Location.normalizedPath(folder.path(percentEncoded: false)) }
    /// Whether the page shows the folder the analysis started at.
    public var isAtRoot: Bool { rootPath == folderPath || !Location.path(folderPath, isInside: rootPath) }

    /// The same page for another folder of the analysis.
    public func showing(_ folder: URL) -> StorageView { StorageView(root: root, folder: folder, mode: mode) }
    /// The same folder listed in another way.
    public func listing(_ mode: Mode) -> StorageView { StorageView(root: root, folder: folder, mode: mode) }
}

/// The identity of a library. The four Windows libraries have well-known identifiers;
/// user-created libraries use a UUID string.
public struct LibraryID: RawRepresentable, Hashable, Codable, Sendable {
    /// `documents`, `music`, `pictures`, `videos`, `cameraRoll`, `savedPictures` or a UUID string.
    public var rawValue: String
    /// A library identity.
    public init(rawValue: String) { self.rawValue = rawValue }

    /// The Documents library.
    public static let documents = LibraryID(rawValue: "documents")
    /// The Music library.
    public static let music = LibraryID(rawValue: "music")
    /// The Pictures library.
    public static let pictures = LibraryID(rawValue: "pictures")
    /// The Videos library.
    public static let videos = LibraryID(rawValue: "videos")
    /// The Camera Roll library.
    public static let cameraRoll = LibraryID(rawValue: "cameraRoll")
    /// The Saved Pictures library.
    public static let savedPictures = LibraryID(rawValue: "savedPictures")

    /// The libraries with well-known identifiers and localized names, in Windows order.
    public static let wellKnown: [LibraryID] = [.documents, .music, .pictures, .videos, .cameraRoll, .savedPictures]

    /// A new identifier for a user-created library.
    public static func makeUnique() -> LibraryID { LibraryID(rawValue: UUID().uuidString) }
}

/// A virtual union folder (like Finder's Applications, which merges several directories).
public enum SpecialFolderID: String, Hashable, Codable, Sendable, CaseIterable {
    /// /Applications ∪ ~/Applications ∪ /System/Applications; new items and pastes go to /Applications.
    case applications
    /// /Applications/Utilities ∪ /System/Applications/Utilities.
    case utilities
}

/// The identity of an ImageCaptureCore device (camera, phone, scanner).
public struct DeviceID: RawRepresentable, Hashable, Codable, Sendable {
    /// The ImageCaptureCore device UUID.
    public var rawValue: String
    /// A device identity.
    public init(rawValue: String) { self.rawValue = rawValue }
}

/// A reference to a Finder tag. Equality and hashing ignore case and Unicode normalization,
/// like Finder ("Work", "work" and a decomposed "Wörk"/"Wörk" are the same tag).
public struct TagRef: Codable, Sendable, CustomStringConvertible {
    /// The tag name as the user wrote it.
    public var name: String
    /// The Finder color of the tag, if known.
    public var color: TagColor

    /// A tag reference; colorless unless `color` is given.
    public init(name: String, color: TagColor = .none) {
        self.name = name
        self.color = color
    }

    /// The comparison key: case-folded, precomposed (NFC).
    public var normalizedName: String {
        name.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive], locale: nil)
    }

    public var description: String { name }
}

extension TagRef: Hashable {
    public static func == (lhs: TagRef, rhs: TagRef) -> Bool { lhs.normalizedName == rhs.normalizedName }
    public func hash(into hasher: inout Hasher) { hasher.combine(normalizedName) }
}

/// The seven Finder tag colors plus "no color". Raw values are Finder's label numbers
/// (as stored in `com.apple.metadata:_kMDItemUserTags`: "Name\n<number>").
public enum TagColor: Int, Codable, Sendable, CaseIterable {
    /// No color.
    case none = 0
    /// Gray.
    case gray = 1
    /// Green.
    case green = 2
    /// Purple.
    case purple = 3
    /// Blue.
    case blue = 4
    /// Yellow.
    case yellow = 5
    /// Red.
    case red = 6
    /// Orange.
    case orange = 7
}

/// A search: the query text in Advanced Query Syntax, where to search and how.
public struct SearchRequest: Hashable, Codable, Sendable {
    /// The query as typed (AQS, for example `kind:picture date:this week`).
    public var query: String
    /// The location that was searched ("Search in Documents"). For a search of several folders
    /// it is the first folder of ``roots``.
    public var scope: Location
    /// The search options of this search.
    public var options: SearchOptions
    /// The folders of a search in several folders (Search Again In ▸ Custom…, SRCH-013), in the
    /// order they were chosen; empty for every other search.
    public var roots: [URL]
    /// The `RawQuery` of a Finder smart folder (SRCH-091): Spotlight runs it verbatim in the
    /// scope, and ``query`` holds the same text for the read-only search box. `nil` for AQS
    /// searches.
    public var rawSpotlightQuery: String?
    /// The search connector that answers the search instead of the file search (Search Again
    /// In ▸ <connector>, SRCH-094): ``query`` is sent to its OpenSearch URL template and the
    /// results are web links. `nil` for file searches.
    public var connector: SearchConnector?

    /// A request with the default options unless given.
    public init(query: String, scope: Location, options: SearchOptions = SearchOptions()) {
        self.init(query: query, scope: scope, options: options, roots: [])
    }

    /// A request; with two or more `roots` it searches all of them (the scope becomes the first
    /// folder), a single root is an ordinary folder search.
    public init(query: String, scope: Location, options: SearchOptions = SearchOptions(), roots: [URL]) {
        let unique = SearchRequest.uniqueRoots(roots)
        self.query = query
        self.options = options
        if unique.count > 1 {
            self.scope = .folder(unique[0])
            self.roots = unique
        } else {
            self.scope = unique.first.map(Location.folder) ?? scope
            self.roots = []
        }
        rawSpotlightQuery = nil
        connector = nil
    }

    /// The search of `query` through a search connector (SRCH-094). Its scope is Network, the
    /// results are web links; nothing is sent until the search runs.
    public static func connectorSearch(query: String, connector: SearchConnector) -> SearchRequest {
        var request = SearchRequest(query: query, scope: .network)
        request.connector = connector
        return request
    }

    /// The search of a Finder smart folder (a `.savedSearch` without MacExplorer's keys,
    /// SRCH-090, SRCH-091): its `RawQuery` runs verbatim in its `SearchScopes`
    /// (`kMDQueryScopeComputer` and `kMDQueryScopeComputerIndexed` → This Mac,
    /// `kMDQueryScopeHome` → the home folder, `kMDQueryScopeNetwork…` → the connected servers,
    /// absolute paths → those folders; no scope → This Mac).
    public static func finderSmartFolder(rawQuery: String, searchScopes: [String], homeDirectory: URL) -> SearchRequest {
        var folders: [URL] = []
        var scope: Location?
        for value in searchScopes {
            switch value {
            case "kMDQueryScopeComputer", "kMDQueryScopeComputerIndexed", "kMDQueryScopeAllIndexed": scope = scope ?? .thisMac
            case "kMDQueryScopeHome": folders.append(homeDirectory)
            case "kMDQueryScopeNetwork", "kMDQueryScopeNetworkIndexed": scope = scope ?? .network
            default:
                let path = value.hasPrefix("file://") ? (URL(string: value)?.path ?? "") : (value as NSString).expandingTildeInPath
                if path.hasPrefix("/") { folders.append(URL(fileURLWithPath: path, isDirectory: true)) }
            }
        }
        var request = folders.isEmpty
            ? SearchRequest(query: rawQuery, scope: scope ?? .thisMac)
            : SearchRequest(query: rawQuery, scope: .thisMac, roots: folders)
        request.rawSpotlightQuery = rawQuery
        return request
    }

    /// Whether the request searches several folders.
    public var isMultiRoot: Bool { roots.count > 1 }

    /// The folders searched: ``roots`` for a multi-folder search, otherwise the scope folder
    /// (empty for virtual scopes).
    public var searchedFolders: [URL] {
        if isMultiRoot { return roots }
        if case .folder(let url) = scope { return [url] }
        return []
    }

    /// The roots without repeats (compared by standardized path, trailing slashes ignored).
    static func uniqueRoots(_ roots: [URL]) -> [URL] {
        var seen = Set<String>()
        return roots.filter { url in
            var path = url.standardizedFileURL.path(percentEncoded: false)
            while path.count > 1, path.hasSuffix("/") { path.removeLast() }
            return seen.insert(path).inserted
        }
    }

    enum CodingKeys: String, CodingKey {
        case query, scope, options, roots, rawSpotlightQuery, connector
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        query = try container.decode(String.self, forKey: .query)
        scope = try container.decode(Location.self, forKey: .scope)
        options = try container.decode(SearchOptions.self, forKey: .options)
        // Documents written before multi-folder searches have no roots.
        roots = try container.decodeIfPresent([URL].self, forKey: .roots) ?? []
        rawSpotlightQuery = try container.decodeIfPresent(String.self, forKey: .rawSpotlightQuery)
        connector = try container.decodeIfPresent(SearchConnector.self, forKey: .connector)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(query, forKey: .query)
        try container.encode(scope, forKey: .scope)
        try container.encode(options, forKey: .options)
        if !roots.isEmpty { try container.encode(roots, forKey: .roots) }
        try container.encodeIfPresent(rawSpotlightQuery, forKey: .rawSpotlightQuery)
        try container.encodeIfPresent(connector, forKey: .connector)
    }
}

/// Windows search options (Search tab of Folder Options and the Search options menu).
public struct SearchOptions: Hashable, Codable, Sendable {
    /// Search all subfolders (default) or only the current folder.
    public var includesSubfolders: Bool
    /// Match file contents, also in non-indexed locations.
    public var includesFileContents: Bool
    /// Include system files (inside ~/Library, /System …).
    public var includesSystemFiles: Bool
    /// Look inside compressed (zipped) folders.
    public var includesArchives: Bool
    /// Use the Spotlight index where available ("Don't use the index" = false).
    public var usesIndex: Bool
    /// Include hidden items even when hidden items are not shown.
    public var includesHiddenItems: Bool

    /// Options; the defaults are those of Windows (subfolders and the index, nothing else).
    public init(
        includesSubfolders: Bool = true,
        includesFileContents: Bool = false,
        includesSystemFiles: Bool = false,
        includesArchives: Bool = false,
        usesIndex: Bool = true,
        includesHiddenItems: Bool = false
    ) {
        self.includesSubfolders = includesSubfolders
        self.includesFileContents = includesFileContents
        self.includesSystemFiles = includesSystemFiles
        self.includesArchives = includesArchives
        self.usesIndex = usesIndex
        self.includesHiddenItems = includesHiddenItems
    }
}
