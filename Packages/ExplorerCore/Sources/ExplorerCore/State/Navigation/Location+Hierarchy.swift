import Foundation

extension Location {
    /// The volumes and cloud roots the parent rules need (NAV-002). ExplorerModel builds it from
    /// `VolumeService` and `CloudStatusService`; tests use fixed snapshots, so every rule is
    /// testable without disks.
    public struct VolumeSnapshot: Hashable, Sendable {
        /// A mounted volume.
        public struct Volume: Hashable, Sendable {
            /// The mount point ("/" for the startup volume, "/Volumes/USB" …).
            public var rootPath: String
            /// The volume's display name ("Macintosh HD").
            public var name: String
            /// The URL the volume was mounted from (`smb://server/share`), for network volumes.
            public var remountURL: URL?
            /// `volumeUUIDString`, when known.
            public var uuid: String?
            /// The BSD device name ("disk3s1"), when known.
            public var bsdName: String?

            /// A volume; the mount point is normalized.
            public init(rootPath: String, name: String, remountURL: URL? = nil, uuid: String? = nil, bsdName: String? = nil) {
                self.rootPath = Location.normalizedPath(rootPath)
                self.name = name
                self.remountURL = remountURL
                self.uuid = uuid
                self.bsdName = bsdName
            }

            /// Whether this is the startup volume.
            public var isStartupVolume: Bool { rootPath == "/" }
            /// Whether the volume is a mounted network share.
            public var isNetworkVolume: Bool { remountURL != nil }
            /// The last component of the mount point ("Untitled 1"), used to tell volumes with the
            /// same name apart (TABS-G17).
            public var mountPointName: String {
                rootPath == "/" ? name : (rootPath as NSString).lastPathComponent
            }
        }

        /// A cloud root (iCloud Drive or a File Provider domain), shown as a root of its own
        /// (NAV-009).
        public struct CloudRoot: Hashable, Sendable {
            /// The root folder's path.
            public var path: String
            /// "iCloud Drive", "OneDrive - Personal" …
            public var name: String

            /// A cloud root; the path is normalized.
            public init(path: String, name: String) {
                self.path = Location.normalizedPath(path)
                self.name = name
            }
        }

        /// The mounted volumes (the startup volume at "/").
        public var volumes: [Volume]
        /// iCloud Drive and the File Provider roots.
        public var cloudRoots: [CloudRoot]
        /// The user's home folder ("/Users/alex").
        public var homeDirectory: String

        /// A snapshot.
        public init(volumes: [Volume], cloudRoots: [CloudRoot] = [], homeDirectory: String) {
            self.volumes = volumes
            self.cloudRoots = cloudRoots
            self.homeDirectory = Location.normalizedPath(homeDirectory)
        }

        /// The startup volume (mounted at "/").
        public var startupVolume: Volume? { volumes.first(where: \.isStartupVolume) }

        /// The volume mounted exactly at `path`.
        public func volume(rootedAt path: String) -> Volume? {
            let path = Location.normalizedPath(path)
            return volumes.first { $0.rootPath == path }
        }

        /// The volume that contains `path` (the longest mount point that prefixes it).
        public func volume(containing path: String) -> Volume? {
            let path = Location.normalizedPath(path)
            return volumes
                .filter { Location.path(path, isInside: $0.rootPath) }
                .max { $0.rootPath.count < $1.rootPath.count }
        }

        /// The cloud root at `path`.
        public func cloudRoot(at path: String) -> CloudRoot? {
            let path = Location.normalizedPath(path)
            return cloudRoots.first { $0.path == path }
        }

        /// The cloud root that contains `path` (or is `path`).
        public func cloudRoot(containing path: String) -> CloudRoot? {
            let path = Location.normalizedPath(path)
            return cloudRoots
                .filter { Location.path(path, isInside: $0.path) }
                .max { $0.path.count < $1.path.count }
        }
    }

    // MARK: Paths

    /// A POSIX path without a trailing slash ("/" stays "/"), with `.` and `..` resolved
    /// logically (symbolic links are never resolved, NAV-005).
    public static func normalizedPath(_ path: String) -> String {
        guard !path.isEmpty else { return "/" }
        var components: [Substring] = []
        for component in path.split(separator: "/", omittingEmptySubsequences: true) {
            switch component {
            case ".": continue
            case "..": if !components.isEmpty { components.removeLast() }
            default: components.append(component)
            }
        }
        return "/" + components.joined(separator: "/")
    }

    /// Whether `path` equals `root` or lies inside it.
    public static func path(_ path: String, isInside root: String) -> Bool {
        if root == "/" { return path.hasPrefix("/") }
        return path == root || path.hasPrefix(root + "/")
    }

    /// The normalized POSIX path of a `.folder` location.
    public var folderPath: String? {
        guard case .folder(let url) = self else { return nil }
        return Self.normalizedPath(url.path(percentEncoded: false))
    }

    static func folder(path: String) -> Location {
        .folder(URL(filePath: path, directoryHint: .isDirectory))
    }

    /// An inner path of an archive or device without empty components ("a//b/" → "a/b").
    public static func normalizedInnerPath(_ innerPath: String) -> String {
        innerPath.split(separator: "/", omittingEmptySubsequences: true).joined(separator: "/")
    }

    private static func parentInnerPath(_ innerPath: String) -> String? {
        let components = innerPath.split(separator: "/", omittingEmptySubsequences: true)
        guard !components.isEmpty else { return nil }
        return components.dropLast().joined(separator: "/")
    }

    // MARK: Parent rules (NAV-002)

    /// The location Up goes to, or `nil` at a root (NAV-002, NAV-072, NAV-173).
    ///
    /// - A local path walks up to "/" (the startup volume), then This Mac.
    /// - Other volume roots go to This Mac (`/Volumes` is skipped); a mounted network share root
    ///   goes to its server under Network while `serversUnderNetwork` is on.
    /// - A cloud root goes to This Mac; its breadcrumb nevertheless starts at the cloud root.
    /// - A network host goes to Network, a library to Libraries, a tag view to All Tags, search
    ///   results to their scope, archive and device folders to their parent inner folder (the
    ///   archive root to the folder that contains the archive, the device root to This Mac).
    /// - The Applications union has the parent chain of `/Applications`; Utilities' parent is
    ///   the Applications union.
    /// - A comparison inside two folders goes to the comparison of their parent folders (CMP-001).
    /// - A group of servers goes to the list of all servers (SRV-004).
    /// - Home, Gallery, This Mac, Network, Trash, Libraries, All Tags, all servers and the
    ///   comparison of the chosen pair have no parent.
    public func parent(in snapshot: VolumeSnapshot, serversUnderNetwork: Bool = true) -> Location? {
        switch self {
        case .folder:
            guard let path = folderPath else { return nil }
            if snapshot.cloudRoot(at: path) != nil { return .thisMac }
            if path == "/" { return .thisMac }
            if let volume = snapshot.volume(rootedAt: path) {
                if serversUnderNetwork, let host = volume.remountURL.flatMap(Self.networkHost(forRemountURL:)) {
                    return .networkHost(host)
                }
                return .thisMac
            }
            return Self.folder(path: (path as NSString).deletingLastPathComponent)
        case .home, .thisMac, .network, .trash, .libraries, .gallery, .allTags:
            return nil
        case .networkHost:
            return .network
        case .library:
            return .libraries
        case .search(let request):
            return request.scope
        case .archive(let archiveURL, let innerPath):
            if let parentInner = Self.parentInnerPath(innerPath) {
                return .archive(archiveURL: archiveURL, innerPath: parentInner)
            }
            let archivePath = Self.normalizedPath(archiveURL.path(percentEncoded: false))
            return Self.folder(path: (archivePath as NSString).deletingLastPathComponent)
        case .tag:
            return .allTags
        case .device(let id, let innerPath):
            if let parentInner = Self.parentInnerPath(innerPath) {
                return .device(id, innerPath: parentInner)
            }
            return .thisMac
        case .comparison(let request):
            return request.parent.map(Location.comparison)
        case .servers(let group):
            return group == nil ? nil : .servers(group: nil)
        case .special(let id):
            switch id {
            case .applications: return Self.folder(path: "/")
            case .utilities: return .special(.applications)
            }
        case .storage(let view):
            // Above the analysed folder, Up leaves the analysis.
            guard !view.isAtRoot else { return Self.folder(path: view.rootPath) }
            let parent = URL(filePath: (view.folderPath as NSString).deletingLastPathComponent, directoryHint: .isDirectory)
            return .storage(view.showing(parent))
        }
    }

    /// Whether Up is enabled for the location.
    public func hasParent(in snapshot: VolumeSnapshot, serversUnderNetwork: Bool = true) -> Bool {
        parent(in: snapshot, serversUnderNetwork: serversUnderNetwork) != nil
    }

    /// The parent chain, nearest first, ending at the root (bounded to 512 steps).
    public func ancestors(in snapshot: VolumeSnapshot, serversUnderNetwork: Bool = true) -> [Location] {
        var result: [Location] = []
        var current = self
        while result.count < 512, let next = current.parent(in: snapshot, serversUnderNetwork: serversUnderNetwork) {
            result.append(next)
            current = next
        }
        return result
    }

    /// The server under Network for a remount URL (`smb://server/share` → "server").
    public static func networkHost(forRemountURL url: URL) -> NetworkHost? {
        guard let host = url.host(percentEncoded: false), !host.isEmpty else { return nil }
        let service: String? = switch url.scheme?.lowercased() {
        case "smb", "cifs": "_smb._tcp"
        case "afp": "_afpovertcp._tcp"
        case "nfs": "_nfs._tcp"
        case "http", "https", "webdav", "webdavs": "_webdav._tcp"
        case "sftp", "ssh": "_sftp-ssh._tcp"
        default: nil
        }
        return NetworkHost(name: host, hostName: host, serviceTypes: service.map { [$0] } ?? [])
    }

    // MARK: Identity (NAV-001, NAV-008)

    /// The top-level paths that are firmlinked from `/System/Volumes/Data` (a built-in copy of
    /// `/usr/share/firmlinks`, NAV-008).
    public static let firmlinkedPaths: [String] = [
        "/AppleInternal", "/Applications", "/Library", "/System/Library/Caches", "/System/Library/Assets",
        "/System/Library/PreinstalledAssets", "/System/Library/AssetsV2", "/System/Library/PreinstalledAssetsV2",
        "/System/Library/CoreServices/CoreTypes.bundle/Contents/Library", "/System/Library/Speech", "/Users",
        "/Volumes", "/cores", "/opt", "/private", "/usr/local", "/usr/libexec/cups", "/usr/share/snmp",
    ]

    /// A path in its canonical comparison form: `/System/Volumes/Data/<firmlink>` becomes the
    /// firmlinked path and `/private/tmp`, `/private/var`, `/private/etc` become `/tmp`, `/var`,
    /// `/etc` (they compare equal for history, tab reuse and selection, NAV-008).
    public static func canonicalPath(_ path: String) -> String {
        var path = normalizedPath(path)
        let dataPrefix = "/System/Volumes/Data"
        if path.hasPrefix(dataPrefix + "/") {
            let stripped = String(path.dropFirst(dataPrefix.count))
            if firmlinkedPaths.contains(where: { Self.path(stripped, isInside: $0) }) { path = stripped }
        }
        for alias in ["tmp", "var", "etc"] where Self.path(path, isInside: "/private/" + alias) {
            path = String(path.dropFirst("/private".count))
        }
        return path
    }

    /// A string that is equal for two locations exactly when they denote the same object as far
    /// as paths can tell (file-system identity by volume and file ID is checked by the Model).
    public var identityKey: String {
        switch self {
        case .folder: "folder:" + Self.canonicalPath(folderPath ?? "/")
        case .home: "home"
        case .thisMac: "thisMac"
        case .network: "network"
        case .networkHost(let host): "networkHost:" + (host.hostName ?? host.name).lowercased()
        case .trash: "trash"
        case .libraries: "libraries"
        case .library(let id): "library:" + id.rawValue
        case .gallery: "gallery"
        case .search(let request): Self.searchIdentity(request)
        case .archive(let url, let inner):
            "archive:" + Self.canonicalPath(url.path(percentEncoded: false)) + "#" + Self.normalizedInnerPath(inner)
        case .tag(let tag): "tag:" + tag.normalizedName
        case .allTags: "allTags"
        case .device(let id, let inner): "device:" + id.rawValue + "#" + Self.normalizedInnerPath(inner)
        case .special(let id): "special:" + id.rawValue
        case .storage(let view):
            "storage:" + view.mode.rawValue + ":" + Self.canonicalPath(view.rootPath) + "#" + Self.canonicalPath(view.folderPath)
        case .comparison(let request): request.identityKey
        case .servers(let group): "servers:" + (group?.uuidString ?? "")
        }
    }

    /// The identity of a search: query, scope and options, plus the folders of a multi-folder
    /// search (SRCH-013), the raw query of a Finder smart folder (SRCH-091) and the connector
    /// (SRCH-094), so Search Again In ▸ Custom… with more folders is a new location.
    static func searchIdentity(_ request: SearchRequest) -> String {
        var key = "search:" + request.query + "|" + request.scope.identityKey + "|" + String(describing: request.options)
        if request.isMultiRoot { key += "|roots:" + request.roots.map { canonicalPath($0.path(percentEncoded: false)) }.joined(separator: ",") }
        if let raw = request.rawSpotlightQuery { key += "|raw:" + raw }
        if let connector = request.connector { key += "|connector:" + connector.id.uuidString }
        return key
    }

    /// Whether two locations denote the same object (same identity key).
    public func isSameLocation(as other: Location) -> Bool {
        identityKey == other.identityKey
    }
}
