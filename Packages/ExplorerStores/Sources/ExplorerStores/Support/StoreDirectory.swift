import Foundation

/// The folder that holds MacExplorer's persisted data (plan §4.8): the JSON files of every store
/// and the `Backups/` folder for migration backups and quarantined unreadable files.
///
/// Every store takes its directory as a parameter, so tests work inside a temporary folder and
/// never touch the user's real `~/Library/Application Support/MacExplorer`.
public struct StoreDirectory: Hashable, Sendable {
    /// The directory URL.
    public let url: URL

    /// A store directory at `url` (created on the first write).
    public init(url: URL) {
        self.url = url.standardizedFileURL
    }

    /// The name of MacExplorer's folder inside Application Support.
    public static let applicationFolderName = "MacExplorer"

    /// `~/Library/Application Support/MacExplorer` of the current user (production default).
    public static func applicationSupport(fileManager: FileManager = .default) -> StoreDirectory {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return StoreDirectory(url: base.appendingPathComponent(applicationFolderName, isDirectory: true)) // posix-name: fixed folder name
    }

    /// `Backups/`: migration backups, reset backups and quarantined unreadable files (MAC-G073).
    public var backupsURL: URL { url.appendingPathComponent("Backups", isDirectory: true) }

    /// The URL of a file in the directory.
    public func fileURL(_ name: String) -> URL {
        url.appendingPathComponent(name, isDirectory: false) // posix-name: store file name constant
    }
}

/// The file names of the stores (plan §4.8, Appendix B §B.3.4, D-30).
public enum StoreFileName {
    /// `QuickAccessStore` (PANE-006).
    public static let quickAccess = "quick-access.json"
    /// `FavoritesStore` (PANE-045).
    public static let favorites = "favorites.json"
    /// `RecentItemsStore` (PANE-042, PANE-046, NAV-141, NAV-142).
    public static let recentItems = "recent-items.json"
    /// `RecentDestinationsStore` (OPS-019).
    public static let recentDestinations = "recent-destinations.json"
    /// `ViewSettingsStore` (VIEW-070, Appendix B §B.4.6).
    public static let viewSettings = "view-settings.json"
    /// `LibraryStore` (DEV-107).
    public static let libraries = "libraries.json"
    /// `SessionStore` (TAB-070).
    public static let session = "session.json"
    /// `WorkspaceStore` (TAB-085).
    public static let workspaces = "workspaces.json"
    /// `ServerListStore`: the servers and their groups (SRV-001).
    public static let servers = "servers.json"
    /// `RulesStore`: the automatic rules (RULE-001).
    public static let rules = "rules.json"
    /// `RulesStore`: what the rules did and handled (RULE-007, RULE-009).
    public static let ruleHistory = "rule-history.json"
    /// `CloudSpaceStore`: files whose space is freed after the upload (DEV-210).
    public static let cloudSpace = "cloud-space.json"
    /// `SearchHistoryStore` (SRCH-084).
    public static let searchHistory = "search-history.json"
    /// `CommandUsageStore` (PAL-006).
    public static let commandUsage = "command-usage.json"
    /// `NetworkLocationStore` (DEV-044, DEV-049).
    public static let networkLocations = "mappedDrives.json"
    /// `AddressHistoryStore` (NAV-062).
    public static let addressHistory = "address-history.json"
    /// `TagRegistryStore` (MAC-G022).
    public static let tags = "tags.json"
    /// `KeyBindingsStore` (Appendix A §1.1).
    public static let keyBindings = "KeyBindings.json"
    /// `CommandBarLayoutStore` (CMD-048).
    public static let commandBar = "command-bar.json"
    /// `CustomActionsStore` (CMD-195).
    public static let customActions = "custom-actions.json"
    /// `SearchConnectorStore` (SRCH-094).
    public static let searchConnectors = "search-connectors.json"
}

/// The time source of the stores. Frecency scores, LRU order, backups and history dates use it,
/// so tests are deterministic.
public struct StoreClock: Sendable {
    /// Returns the current date.
    public let now: @Sendable () -> Date

    /// A clock that asks `now` for the date.
    public init(now: @escaping @Sendable () -> Date) {
        self.now = now
    }

    /// The system clock.
    public static let system = StoreClock { Date() }

    /// A clock that always returns `date`.
    public static func fixed(_ date: Date) -> StoreClock {
        StoreClock { date }
    }
}
