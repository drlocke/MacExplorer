import ExplorerCore
import Foundation

/// Mapped network drives, network locations, recent servers and favorite servers (DEV-044,
/// DEV-045, DEV-048, DEV-049; `mappedDrives.json`).
///
/// MacExplorer never sees or stores a password: every URL is stored without its password
/// component (credentials live in the Keychain, entered in the system NetAuth dialog, DEV-046).
/// Mounting and reconnecting are ExplorerSystem's `NetworkMounter`; this store only keeps the
/// records (``mappingsToReconnect`` feeds the reconnect at launch).
public final class NetworkLocationStore: PersistentStore {
    /// A mapped network drive (Map Network Drive with "Reconnect at login", DEV-044).
    public struct MappedDrive: Hashable, Codable, Sendable, Identifiable {
        public var id: UUID
        /// The share URL (`smb://server/share`, `nfs://…`, `https://…` WebDAV), without password.
        public var url: URL
        /// The optional label, the Mac replacement of a drive letter ("Z:").
        public var label: String?
        /// A name the user gave the mapping; `nil` = ``defaultDisplayName(style:)``.
        public var displayName: String?
        /// "Reconnect at login" (DEV-045).
        public var reconnectAtLogin: Bool
        /// "Connect using different credentials" (forces the NetAuth dialog, DEV-046).
        public var useDifferentCredentials: Bool
        /// The mount point of the last connection (`/Volumes/share`).
        public var lastMountPath: String?
        /// The last successful connection.
        public var lastConnected: Date?

        public init(
            id: UUID = UUID(),
            url: URL,
            label: String? = nil,
            displayName: String? = nil,
            reconnectAtLogin: Bool = true,
            useDifferentCredentials: Bool = false,
            lastMountPath: String? = nil,
            lastConnected: Date? = nil
        ) {
            self.id = id
            self.url = NetworkLocationStore.withoutPassword(url)
            self.label = label
            self.displayName = displayName
            self.reconnectAtLogin = reconnectAtLogin
            self.useDifferentCredentials = useDifferentCredentials
            self.lastMountPath = lastMountPath
            self.lastConnected = lastConnected
        }

        /// The share name (last path component) and server of the URL.
        public var shareName: String { url.pathComponents.dropFirst().first ?? url.host() ?? url.absoluteString }
        public var serverName: String { url.host() ?? url.absoluteString }

        /// The name shown in This Mac and the navigation pane: "share (\\server) (Z:)" in UNC
        /// style or "share on server (Z:)" (DEV-044).
        public func defaultDisplayName(style: AppSettings.NetworkPathStyle) -> String {
            let base: String = switch style {
            case .unc: loc("network.mapping.name.unc \(shareName) \(serverName)")
            case .url: loc("network.mapping.name.url \(shareName) \(serverName)")
            }
            guard let label, !label.isEmpty else { return base }
            return loc("network.mapping.name.labeled \(base) \(label)")
        }

        /// ``displayName`` or the default name.
        public func title(style: AppSettings.NetworkPathStyle) -> String {
            if let displayName, !displayName.isEmpty { return displayName }
            return defaultDisplayName(style: style)
        }
    }

    /// A saved network location (Add a Network Location, DEV-049): saved without mounting.
    public struct NetworkLocation: Hashable, Codable, Sendable, Identifiable {
        public var id: UUID
        /// The location URL (`smb://`, `http(s)://` WebDAV, `ftp://`), without password.
        public var url: URL
        /// The name the user gave it.
        public var name: String
        /// FTP: "Log on anonymously".
        public var anonymous: Bool
        /// FTP: the user name (never a password).
        public var userName: String?

        public init(id: UUID = UUID(), url: URL, name: String, anonymous: Bool = false, userName: String? = nil) {
            self.id = id
            self.url = NetworkLocationStore.withoutPassword(url)
            self.name = name
            self.anonymous = anonymous
            self.userName = userName
        }
    }

    /// A removed record with its position (undo).
    public enum Removed: Hashable, Sendable {
        case mappedDrive(MappedDrive, index: Int)
        case networkLocation(NetworkLocation, index: Int)
    }

    /// The number of recent servers kept (DEV-044).
    public static let recentServerLimit = 20

    /// The store content.
    public struct Snapshot: Hashable, Sendable {
        public var mappedDrives: [MappedDrive]
        public var networkLocations: [NetworkLocation]
        /// Most recent first.
        public var recentServers: [URL]
        public var favoriteServers: [URL]
    }

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["mappedDrives", "networkLocations", "recentServers", "favoriteServers"]
        var mappedDrives: [MappedDrive] = []
        var networkLocations: [NetworkLocation] = []
        var recentServers: [URL] = []
        var favoriteServers: [URL] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            mappedDrives = c.decodeLossyArray(MappedDrive.self, forKey: .mappedDrives)
            networkLocations = c.decodeLossyArray(NetworkLocation.self, forKey: .networkLocations)
            recentServers = Array(c.decodeLossyArray(URL.self, forKey: .recentServers).map(NetworkLocationStore.withoutPassword).prefix(NetworkLocationStore.recentServerLimit))
            favoriteServers = c.decodeLossyArray(URL.self, forKey: .favoriteServers).map(NetworkLocationStore.withoutPassword)
        }

        var snapshot: Snapshot {
            Snapshot(mappedDrives: mappedDrives, networkLocations: networkLocations, recentServers: recentServers, favoriteServers: favoriteServers)
        }
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let broadcaster = ChangeBroadcaster<Snapshot>()

    private init(store: DocumentStore<Document>, environment: StoreEnvironment) {
        self.store = store
        self.environment = environment
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> NetworkLocationStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.networkLocations)
        return NetworkLocationStore(store: await DocumentStore.open(configuration) { Document() }, environment: environment)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment) -> NetworkLocationStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.networkLocations)
        return NetworkLocationStore(store: DocumentStore.openSynchronously(configuration) { Document() }, environment: environment)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// `url` without the password component (user names are kept).
    public static func withoutPassword(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false), components.password != nil else { return url }
        components.password = nil
        return components.url ?? url
    }

    /// The identity of a server or share for de-duplication: scheme, host, port and path, case-
    /// insensitive, without user, password and trailing slash.
    static func identity(_ url: URL) -> String {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false) ?? URLComponents()
        components.user = nil
        components.password = nil
        var path = components.path
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        components.path = path
        return (components.string ?? url.absoluteString).lowercased()
    }

    /// The store content.
    public var snapshot: Snapshot { store.read(\.snapshot) }
    public var mappedDrives: [MappedDrive] { store.read(\.mappedDrives) }
    public var networkLocations: [NetworkLocation] { store.read(\.networkLocations) }
    public var recentServers: [URL] { store.read(\.recentServers) }
    public var favoriteServers: [URL] { store.read(\.favoriteServers) }

    /// The mappings to mount silently at launch, on network changes and on wake (DEV-045).
    public var mappingsToReconnect: [MappedDrive] { mappedDrives.filter(\.reconnectAtLogin) }

    /// Changes (the current content first).
    public func changes() -> AsyncStream<Snapshot> { broadcaster.stream(initial: snapshot) }

    @discardableResult
    private func mutate<T>(_ body: (inout Document) -> T) -> T {
        let outcome = store.mutateReturningDocument(body)
        if outcome.changed { broadcaster.yield(outcome.document.snapshot) }
        return outcome.result
    }

    // MARK: Mapped drives

    /// Saves a mapping after a successful Map Network Drive (DEV-044). A mapping of the same
    /// share is updated instead of duplicated. The server is recorded as recent.
    @discardableResult
    public func saveMapping(_ drive: MappedDrive) -> MappedDrive {
        var drive = drive
        drive.url = Self.withoutPassword(drive.url)
        let identity = Self.identity(drive.url)
        let saved = mutate { document -> MappedDrive in
            if let index = document.mappedDrives.firstIndex(where: { Self.identity($0.url) == identity }) {
                drive.id = document.mappedDrives[index].id
                document.mappedDrives[index] = drive
            } else {
                document.mappedDrives.append(drive)
            }
            return drive
        }
        recordRecentServer(drive.url)
        return saved
    }

    /// The mapping of a share URL.
    public func mapping(for url: URL) -> MappedDrive? {
        let identity = Self.identity(url)
        return mappedDrives.first { Self.identity($0.url) == identity }
    }

    /// The mapping mounted at `mountPath`.
    public func mapping(mountedAt mountPath: String) -> MappedDrive? {
        mappedDrives.first { $0.lastMountPath == mountPath }
    }

    /// Changes one mapping.
    public func updateMapping(_ id: UUID, _ body: (inout MappedDrive) -> Void) {
        mutate { document in
            guard let index = document.mappedDrives.firstIndex(where: { $0.id == id }) else { return }
            body(&document.mappedDrives[index])
            document.mappedDrives[index].url = Self.withoutPassword(document.mappedDrives[index].url)
        }
    }

    /// `network.reconnectAtLogin` toggles the flag of a mapping.
    public func setReconnectAtLogin(_ reconnect: Bool, for id: UUID) {
        updateMapping(id) { $0.reconnectAtLogin = reconnect }
    }

    /// Records a successful (re)connection.
    public func recordConnection(of id: UUID, mountPath: String) {
        let date = environment.clock.now()
        updateMapping(id) {
            $0.lastMountPath = mountPath
            $0.lastConnected = date
        }
    }

    /// `network.disconnect` removes the saved mapping (Windows semantics, DEV-048); returns it
    /// for undo.
    @discardableResult
    public func removeMapping(_ id: UUID) -> Removed? {
        mutate { document -> Removed? in
            guard let index = document.mappedDrives.firstIndex(where: { $0.id == id }) else { return nil }
            return .mappedDrive(document.mappedDrives.remove(at: index), index: index)
        }
    }

    // MARK: Network locations (DEV-049)

    /// Saves a network location (without mounting). The same URL is not saved twice.
    @discardableResult
    public func addNetworkLocation(_ location: NetworkLocation) -> NetworkLocation {
        let identity = Self.identity(location.url)
        return mutate { document -> NetworkLocation in
            if let existing = document.networkLocations.first(where: { Self.identity($0.url) == identity }) { return existing }
            document.networkLocations.append(location)
            return location
        }
    }

    /// Renames a network location.
    public func renameNetworkLocation(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutate { document in
            guard let index = document.networkLocations.firstIndex(where: { $0.id == id }) else { return }
            document.networkLocations[index].name = trimmed
        }
    }

    /// `network.removeNetworkLocation`.
    @discardableResult
    public func removeNetworkLocation(_ id: UUID) -> Removed? {
        mutate { document -> Removed? in
            guard let index = document.networkLocations.firstIndex(where: { $0.id == id }) else { return nil }
            return .networkLocation(document.networkLocations.remove(at: index), index: index)
        }
    }

    /// Puts a removed record back (Edit ▸ Undo).
    public func restore(_ removed: Removed) {
        mutate { document in
            switch removed {
            case .mappedDrive(let drive, let index):
                guard !document.mappedDrives.contains(where: { $0.id == drive.id }) else { return }
                document.mappedDrives.insert(drive, at: min(max(index, 0), document.mappedDrives.count))
            case .networkLocation(let location, let index):
                guard !document.networkLocations.contains(where: { $0.id == location.id }) else { return }
                document.networkLocations.insert(location, at: min(max(index, 0), document.networkLocations.count))
            }
        }
    }

    // MARK: Servers (Connect to Server combo box)

    /// Records a server the user connected to (most recent first, 20 kept).
    public func recordRecentServer(_ url: URL) {
        let clean = Self.withoutPassword(url)
        let identity = Self.identity(clean)
        mutate { document in
            document.recentServers.removeAll { Self.identity($0) == identity }
            document.recentServers.insert(clean, at: 0)
            if document.recentServers.count > Self.recentServerLimit {
                document.recentServers.removeLast(document.recentServers.count - Self.recentServerLimit)
            }
        }
    }

    /// Clears the recent servers.
    public func clearRecentServers() {
        mutate { $0.recentServers.removeAll() }
    }

    /// Adds a favorite server (the "+" button of Connect to Server).
    public func addFavoriteServer(_ url: URL) {
        let clean = Self.withoutPassword(url)
        let identity = Self.identity(clean)
        mutate { document in
            guard !document.favoriteServers.contains(where: { Self.identity($0) == identity }) else { return }
            document.favoriteServers.append(clean)
        }
    }

    /// Removes a favorite server.
    public func removeFavoriteServer(_ url: URL) {
        let identity = Self.identity(url)
        mutate { $0.favoriteServers.removeAll { Self.identity($0) == identity } }
    }

    // MARK: Transfer (MAC-G075)

    /// The URLs an export includes (network favorites: mappings, locations and favorite
    /// servers, never passwords).
    public var exportableURLs: [URL] {
        let snapshot = snapshot
        var seen = Set<String>()
        return (snapshot.mappedDrives.map(\.url) + snapshot.networkLocations.map(\.url) + snapshot.favoriteServers)
            .map(Self.withoutPassword)
            .filter { seen.insert(Self.identity($0)).inserted }
    }

    /// Imports exported URLs as favorite servers (merge) or replaces the favorite servers.
    public func importFavoriteServers(_ urls: [URL], replacing: Bool) {
        mutate { document in
            if replacing { document.favoriteServers.removeAll() }
            for url in urls.map(Self.withoutPassword) where !document.favoriteServers.contains(where: { Self.identity($0) == Self.identity(url) }) {
                document.favoriteServers.append(url)
            }
        }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        broadcaster.yield(snapshot)
    }
}
