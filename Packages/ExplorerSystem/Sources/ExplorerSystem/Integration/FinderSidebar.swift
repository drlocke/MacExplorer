import ExplorerCore
import Foundation

/// A Finder sidebar favourite offered for import (MAC-G030).
public struct FinderFavorite: Sendable, Hashable, Identifiable {
    /// Finder's localized display name („Programme“).
    public var name: String
    public var url: URL
    /// `false` when the item is on a volume that is not mounted: it is pinned as unavailable.
    public var isAvailable: Bool

    public init(name: String, url: URL, isAvailable: Bool) {
        self.name = name
        self.url = url
        self.isAvailable = isAvailable
    }

    public var id: String { url.standardizedFileURL.path }
}

/// A row of the "Locations" group: a Finder location that maps to one of MacExplorer's
/// navigation-pane visibility settings (MAC-G030).
public struct FinderLocationSetting: Sendable, Hashable, Identifiable {
    /// The `AppSettings` key (`navigation.pane.showTrash` …).
    public var settingKey: String
    /// The row title.
    public var title: String
    /// Finder shows the location, so the row is preset to checked.
    public var isShownInFinder: Bool

    public init(settingKey: String, title: String, isShownInFinder: Bool) {
        self.settingKey = settingKey
        self.title = title
        self.isShownInFinder = isShownInFinder
    }

    public var id: String { settingKey }
}

/// Everything the import checklist offers (MAC-G030, MAC-G031).
public struct FinderSidebarImport: Sendable, Hashable {
    /// Favourites in Finder order.
    public var favorites: [FinderFavorite]
    /// Location rows (only those that map to a MacExplorer setting).
    public var locations: [FinderLocationSetting]
    /// Connect to Server favourites (`smb`, `nfs`, `ftp`, `http(s)`), without credentials.
    public var serverFavorites: [URL]
    /// Connect to Server recent servers.
    public var recentServers: [URL]

    public init(favorites: [FinderFavorite] = [], locations: [FinderLocationSetting] = [], serverFavorites: [URL] = [], recentServers: [URL] = []) {
        self.favorites = favorites
        self.locations = locations
        self.serverFavorites = serverFavorites
        self.recentServers = recentServers
    }

    /// Nothing to import: the onboarding step is skipped.
    public var isEmpty: Bool { favorites.isEmpty && locations.isEmpty && serverFavorites.isEmpty && recentServers.isEmpty }

    /// "Server favorites (2)" / „Serverfavoriten (2)“, `nil` when there are none (the row is hidden).
    public var serverFavoritesRowTitle: String? {
        serverFavorites.isEmpty ? nil : loc("finderImport.serverFavorites \(serverFavorites.count)")
    }

    /// "Recent servers (3)" / „Zuletzt verwendete Server (3)“, `nil` when there are none.
    public var recentServersRowTitle: String? {
        recentServers.isEmpty ? nil : loc("finderImport.recentServers \(recentServers.count)")
    }
}

/// Reads Finder's sidebar Favorites, Locations and Connect to Server lists for the read-only
/// import (MAC-G030, MAC-G031).
///
/// Decision D-69: the lists are decoded from Finder's shared file list store
/// (`~/Library/Application Support/com.apple.sharedfilelist/*.sfl4|sfl3|sfl2`, see
/// ``SharedFileListArchiveReader``); the deprecated `LSSharedFileList` API is not used for the
/// import. The store is TCC-protected, so the import needs Full Disk Access; while access is
/// denied the read is not attempted. Any failure (no access, undecodable store, 2-second
/// timeout, no items) makes ``read()`` return `nil` and logs it; the onboarding step is then
/// skipped silently. The store is never written.
public final class FinderSidebarReader: Sendable {
    /// The time limit of the whole read.
    public static let timeout: Duration = .seconds(2)

    private let homeDirectory: URL
    private let mayReadStore: @Sendable () async -> Bool
    private let isReachable: @Sendable (URL) -> Bool
    private let timeout: Duration
    private let queue = IntegrationSupport.makeQueue("finderSidebar")

    /// - Parameters:
    ///   - homeDirectory: the home folder whose shared file list store is read (tests inject a
    ///     temporary folder with fixture stores).
    ///   - mayReadStore: whether the TCC-protected store may be read; `nil` asks
    ///     ``PermissionsService`` (anything but a denied Full Disk Access probe).
    ///   - isReachable: whether an item's URL exists (never mounts volumes).
    ///   - timeout: the time limit of the whole read.
    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        mayReadStore: (@Sendable () async -> Bool)? = nil,
        isReachable: @escaping @Sendable (URL) -> Bool = { (try? $0.checkResourceIsReachable()) == true },
        timeout: Duration = FinderSidebarReader.timeout
    ) {
        self.homeDirectory = homeDirectory
        self.mayReadStore = mayReadStore ?? { [homeDirectory] in
            await PermissionsService(homeDirectory: homeDirectory).fullDiskAccessStatus() != .denied
        }
        self.isReachable = isReachable
        self.timeout = timeout
    }

    /// Reads the import checklist, `nil` when the import is not possible or empty.
    public func read() async -> FinderSidebarImport? {
        let queue = queue, isReachable = isReachable, homeDirectory = homeDirectory
        guard await mayReadStore() else {
            Log.system.info("Finder sidebar import skipped: the shared file list store needs Full Disk Access")
            return nil
        }
        do {
            let result = try await IntegrationSupport.withTimeout(timeout, itemName: "Finder sidebar") {
                try await IntegrationSupport.run(on: queue) {
                    try Self.readLists(homeDirectory: homeDirectory, isReachable: isReachable)
                }
            }
            guard !result.isEmpty else {
                Log.system.info("Finder sidebar import: nothing to import")
                return nil
            }
            return result
        } catch {
            Log.error(ExplorerError(error), category: .system, context: "Finder sidebar import skipped")
            return nil
        }
    }

    /// Decodes the four lists; the Favorites store is required, the others are optional.
    static func readLists(homeDirectory: URL, isReachable: (URL) -> Bool) throws -> FinderSidebarImport {
        func items(_ list: SharedFileListName) -> [SharedFileListItem] {
            (try? SharedFileListArchiveReader.items(of: list, homeDirectory: homeDirectory)) ?? []
        }
        let favoriteItems = try SharedFileListArchiveReader.items(of: .favoriteItems, homeDirectory: homeDirectory)
        return FinderSidebarImport(
            favorites: favorites(from: favoriteItems, isReachable: isReachable),
            locations: locations(from: items(.favoriteVolumes)),
            serverFavorites: servers(from: items(.favoriteServers)),
            recentServers: servers(from: items(.recentServers))
        )
    }

    // MARK: - Mapping

    /// Favourites to pin: file URLs only; AirDrop (`nwnode:`), `x-finder:`, `com-apple-sfl:`,
    /// Finder's Recents (a `.cannedSearch`) and entries Finder hides are skipped; duplicates removed.
    public static func favorites(from items: [SharedFileListItem], isReachable: (URL) -> Bool) -> [FinderFavorite] {
        var result: [FinderFavorite] = []
        var seen = Set<String>()
        for item in items where !item.isHidden {
            guard let url = item.url, url.isFileURL else { continue }
            if url.path.contains(".cannedSearch") || item.specialIdentifier == "com.apple.LSSharedFileList.IsMeetingRoom" { continue }
            let key = IntegrationSupport.canonicalPath(url)
            guard seen.insert(key).inserted else { continue }
            let name = item.name.flatMap { $0.isEmpty ? nil : $0 } ?? FileManager.default.displayName(atPath: url.path)
            result.append(FinderFavorite(name: name, url: url, isAvailable: isReachable(url)))
        }
        return result
    }

    /// The Locations rows: Trash, cloud storage, This Mac and Network map to MacExplorer's
    /// navigation-pane settings, preset to Finder's state (shown when any entry of the row is
    /// not hidden); everything else (AirDrop, the boot volume, remote discs, the home folder) has
    /// no setting and is not listed.
    public static func locations(from items: [SharedFileListItem]) -> [FinderLocationSetting] {
        var keys: [String] = []
        var shown: [String: Bool] = [:]
        for item in items {
            guard let key = settingKey(for: item) else { continue }
            if !keys.contains(key) { keys.append(key) }
            shown[key] = (shown[key] ?? false) || !item.isHidden
        }
        return keys.map { FinderLocationSetting(settingKey: $0, title: locationTitle(for: $0), isShownInFinder: shown[$0] ?? true) }
    }

    static func settingKey(for item: SharedFileListItem) -> String? {
        let special = item.specialIdentifier ?? ""
        let url = item.url
        if special.hasSuffix("IsTrash") || url?.absoluteString == "x-finder:Trash" { return "navigation.pane.showTrash" }
        if special == "FileProvider" || special.hasSuffix("IsICloudDrive") || special.hasSuffix("IsCloudStorage")
            || url?.path.contains("/Library/CloudStorage/") == true || url?.path.contains("/Library/Mobile Documents/") == true {
            return "navigation.pane.showCloudProviders"
        }
        if special.hasSuffix("IsComputer") { return "navigation.pane.showThisMac" }
        if special.hasSuffix("IsNetwork") || special.hasSuffix("IsBonjour")
            || (url?.scheme == "nwnode" && url?.absoluteString.contains("AirDrop") == false) {
            return "navigation.pane.showNetwork"
        }
        return nil
    }

    static func locationTitle(for key: String) -> String {
        switch key {
        case "navigation.pane.showTrash": loc("finderImport.location.trash")
        case "navigation.pane.showCloudProviders": loc("finderImport.location.cloud")
        case "navigation.pane.showThisMac": loc("finderImport.location.thisMac")
        default: loc("finderImport.location.network")
        }
    }

    /// The schemes imported into Connect to Server (`afp` was removed in macOS 27).
    public static let importedServerSchemes: Set<String> = ["smb", "nfs", "ftp", "http", "https"]

    /// Server URLs without user names or passwords, deduplicated by normalized URL.
    public static func servers(from items: [SharedFileListItem]) -> [URL] {
        var result: [URL] = []
        var seen = Set<String>()
        for item in items {
            guard let url = item.url, let normalized = normalizedServerURL(url) else { continue }
            guard seen.insert(normalized.absoluteString.lowercased()).inserted else { continue }
            result.append(normalized)
        }
        return result
    }

    /// Lowercases scheme and host, drops credentials and a trailing slash; `nil` for other schemes.
    public static func normalizedServerURL(_ url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(), importedServerSchemes.contains(scheme),
              let host = components.host, !host.isEmpty
        else { return nil }
        components.scheme = scheme
        components.host = host.lowercased()
        components.user = nil
        components.password = nil
        if components.path.hasSuffix("/") { components.path.removeLast() }
        return components.url
    }

    // MARK: - Merging with existing pins

    /// The favourites that are not pinned yet (dedupe by resolved file identity, then by path),
    /// so a second import adds nothing new.
    public static func newFavorites(_ favorites: [FinderFavorite], existingPins: [URL]) -> [FinderFavorite] {
        let pinnedPaths = Set(existingPins.map(IntegrationSupport.canonicalPath))
        let pinnedIdentities = Set(existingPins.compactMap(fileIdentity))
        return favorites.filter { favorite in
            if pinnedPaths.contains(IntegrationSupport.canonicalPath(favorite.url)) { return false }
            if let identity = fileIdentity(favorite.url), pinnedIdentities.contains(identity) { return false }
            return true
        }
    }

    static func fileIdentity(_ url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.fileResourceIdentifierKey, .volumeIdentifierKey]),
              let file = values.fileResourceIdentifier, let volume = values.volumeIdentifier
        else { return nil }
        return "\(volume)|\(file)"
    }
}

/// The experimental mirroring of new pins into Finder's sidebar Favorites (MAC-G032).
///
/// MacExplorer pins are not written to Finder's sidebar by default. Only while
/// `integrations.finder.addPinsToFinderSidebar` is on, and only after ``selfTest()`` passed,
/// new pins are also inserted. Unpinning never changes Finder's sidebar; the `.sfl` store is
/// never written directly.
public final class FinderSidebarWriter: Sendable {
    private let api: any SharedFileListAccessing
    private let temporaryDirectory: URL
    private let queue = IntegrationSupport.makeQueue("finderSidebarWriter")

    /// - Parameters:
    ///   - api: the shared file list access (tests inject a fake; the real sidebar is never
    ///     touched by tests).
    ///   - temporaryDirectory: where the self-test creates its temporary folder.
    public init(api: any SharedFileListAccessing = DeprecatedSharedFileListAPI(),
                temporaryDirectory: URL = FileManager.default.temporaryDirectory) {
        self.api = api
        self.temporaryDirectory = temporaryDirectory
    }

    /// Runs when the user turns the setting on: inserts a temporary folder, re-reads the
    /// snapshot, removes the item again. `false` means the setting turns itself off and shows
    /// ``selfTestFailedMessage``.
    public func selfTest() async -> Bool {
        let api = api, temporaryDirectory = temporaryDirectory
        return await IntegrationSupport.run(on: queue) {
            guard api.isAvailable else { return false }
            let folder = temporaryDirectory.appendingPathComponent("MacExplorer Sidebar Test \(UUID().uuidString)", isDirectory: true) // posix-name: fixed name plus a UUID
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                return false
            }
            defer { try? FileManager.default.removeItem(at: folder) }
            do {
                try api.insert(folder, into: .favoriteItems)
                let found = try api.snapshot(of: .favoriteItems).contains { item in
                    item.url.map(IntegrationSupport.canonicalPath) == IntegrationSupport.canonicalPath(folder)
                }
                let removed = try api.remove(folder, from: .favoriteItems)
                return found && removed
            } catch {
                _ = try? api.remove(folder, from: .favoriteItems)
                Log.error(ExplorerError(error), category: .system, context: "Finder sidebar self-test failed")
                return false
            }
        }
    }

    /// Adds a new pin to Finder's Favorites (only while the setting is on and the self-test passed).
    public func addPin(_ folder: URL) async throws(ExplorerError) {
        let api = api
        do {
            try await IntegrationSupport.run(on: queue) {
                let exists = try api.snapshot(of: .favoriteItems).contains { item in
                    item.url.map(IntegrationSupport.canonicalPath) == IntegrationSupport.canonicalPath(folder)
                }
                if !exists { try api.insert(folder, into: .favoriteItems) }
            }
        } catch {
            throw ExplorerError(error, url: folder)
        }
    }

    /// "Finder’s sidebar can’t be changed on this Mac."
    public static var selfTestFailedMessage: String { loc("finderSidebar.selfTestFailed") }

    /// The one-time tip after the first pin (MAC-G032).
    public static var firstPinTip: String { loc("finderSidebar.firstPinTip") }
}
