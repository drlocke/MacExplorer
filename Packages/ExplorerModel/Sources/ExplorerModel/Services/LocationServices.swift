import ExplorerCore
import ExplorerFileSystem
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation

// The services of the virtual locations (Home, This Mac, Network, Trash, Libraries, Gallery,
// archives, tags, union folders, devices) and of the navigation tree. Like the services of
// `ServiceProtocols.swift`, each protocol is nonisolated and `Sendable`, has a live
// implementation over a service package (`LiveLocationServices.swift`) and a test double in
// `TestSupport/FakeLocationServices.swift`. A `nil` service means the feature is unavailable on
// this Mac (the location then shows its empty state instead of failing).

// MARK: - Trash

/// The contents of every trash folder (ExplorerFileSystem `TrashInventory`, DEV-094, DEVICES-G8).
public nonisolated protocol TrashInventoryReading: Sendable {
    /// Scans every trash folder; other users' and other computers' items only when requested.
    func scan(includesOtherComputers: Bool) async -> TrashSnapshot
    /// A signal whenever a trash folder changes (FSEvents on every root); the stream ends when
    /// the consumer cancels.
    func changes() async -> AsyncStream<Void>
}

// MARK: - Network

/// Discovers computers and devices on the local network (ExplorerSystem `NetworkBrowser`,
/// DEV-041, PANE-009).
public nonisolated protocol NetworkBrowsing: Sendable {
    /// Starts browsing (no effect while running).
    func start() async
    /// Stops browsing and forgets discovered services (saved servers stay).
    func stop() async
    /// The current hosts, grouped by category in the fixed order, then by name.
    func currentHosts() async -> [DiscoveredHost]
    /// The Local Network access state (DEV-042).
    func currentAccess() async -> LocalNetworkAccess
    /// Host and access changes from now on.
    func events() -> AsyncStream<NetworkBrowserEvent>
    /// The host names of mapped drives and saved network locations (`discoveryMethod` Saved).
    func setSavedServers(_ servers: [String]) async
}

/// Lists the shares of a server (ExplorerSystem `ShareLister`, DEV-043).
public nonisolated protocol ShareListing: Sendable {
    /// The disk and printer shares of `host`; `$` shares only with `showsHiddenShares`. Throws
    /// an ``ExplorerError`` of kind `network` (unreachable, authentication).
    func shares(of host: String, showsHiddenShares: Bool) async throws -> [NetworkShare]
}

// MARK: - Devices

/// Cameras and phones (ExplorerSystem `DeviceBrowser`, DEV-028, PANE-014).
public nonisolated protocol DeviceBrowsing: Sendable {
    /// Starts browsing (no effect while running).
    func start() async
    /// The connected devices in connection order.
    func connectedDevices() async -> [CaptureDevice]
    /// Device events from now on.
    func events() -> AsyncStream<DeviceBrowserEvent>
    /// The items of a folder of a device ("" = the root), folders first.
    func contents(of device: DeviceID, innerPath: String) async throws -> [CaptureItem]
    /// Downloads a file of a device into a folder (open, Quick Look, copy out).
    func download(_ path: String, from device: DeviceID, to folder: URL) async throws -> URL
    /// The thumbnail of a file of a device (JPEG or PNG data), `nil` when the device has none
    /// (DEV-028). Default: none.
    func thumbnail(of device: DeviceID, path: String, maximumPixelSize: Int) async throws -> Data?
}

public extension DeviceBrowsing {
    func thumbnail(of device: DeviceID, path: String, maximumPixelSize: Int) async throws -> Data? { nil }
}

// MARK: - Spotlight facts

/// The files other apps used recently (Spotlight `kMDItemLastUsedDate`, PANE-046).
public nonisolated protocol RecentFilesQuerying: Sendable {
    /// Files used since `date`, newest first, at most `limit`.
    func recentFiles(since date: Date, limit: Int) async -> [RecentItemsStore.ExternalRecent]
}

/// How many items carry each tag (the Spotlight value list of `kMDItemUserTags`, MAC-G022).
public nonisolated protocol TagUsageReading: Sendable {
    /// Every tag in use with its item count.
    func tagUsage() async -> [TagRegistryStore.TagUsage]
}

/// The Spotlight activity behind Home's Recommended and Shared sections (PANE-048, PANE-049):
/// ExplorerSearch's `HomeActivityQueries` in production. Every call is one bounded gathering
/// query; folders, applications and packages are never returned.
public nonisolated protocol HomeActivityProviding: Sendable {
    /// Files opened at least three times and last used since `date`, most recently used first.
    func frequentlyOpenedFiles(since date: Date, limit: Int) async -> [HomeActivityItem]
    /// Files downloaded into `folder` since `date`, newest first.
    func recentDownloads(in folder: URL, since date: Date, limit: Int) async -> [HomeActivityItem]
    /// Files others shared with the user (Messages, Mail) since `date`, newest first.
    func sharedWithYou(since date: Date, limit: Int) async -> [HomeActivityItem]
    /// The most recently modified files of iCloud Drive at `root` (the candidates of Shared).
    func cloudDocuments(in root: URL, limit: Int) async -> [HomeActivityItem]
}

/// Whether Spotlight indexes a volume (`mdutil -s`, ExplorerSearch's `IndexStatusService`):
/// the Recent footnote of Home (PANE-046) and the coverage of tag views (SEARCH-G015).
public nonisolated protocol SpotlightIndexStateReading: Sendable {
    /// Whether Spotlight answers queries for the volume mounted at `mountPoint`; `nil` when the
    /// state cannot be determined.
    func isIndexed(volumeAt mountPoint: URL, isLocal: Bool) async -> Bool?
}

// MARK: - Folders

/// Whether a folder has at least one visible subfolder (the disclosure triangles of the
/// navigation tree, PANE-018). The live implementation stops at the first subdirectory.
public nonisolated protocol SubfolderProbing: Sendable {
    /// `true` when `folder` has a subfolder visible under `showsHiddenItems`; `nil` when unknown
    /// (dataless, unreadable, too slow).
    func hasSubfolders(_ folder: URL, showsHiddenItems: Bool) async -> Bool?
}

/// Reads the folder the system saves screenshots to (`com.apple.screencapture location`,
/// DEV-116); `nil` when unset.
public nonisolated protocol ScreenshotLocationReading: Sendable {
    /// The configured folder, `nil` when the preference is unset or not a folder path.
    func screenshotFolder() -> URL?
}

// MARK: - The bundle

/// The services of the virtual locations and the navigation tree, a part of ``AppServices``.
///
/// Every member is optional or has a default, so compositions that do not supply one keep
/// working: the location then shows no items (and, for the Trash, the Full Disk Access card when
/// the probe says so).
public struct LocationServices {
    /// The Trash inventory (`nil`: the Trash is always empty).
    public var trash: (any TrashInventoryReading)?
    /// Network discovery (`nil`: the Network location lists saved servers only).
    public var network: (any NetworkBrowsing)?
    /// Share lists of servers (`nil`: hosts list no shares).
    public var shares: (any ShareListing)?
    /// Cameras and phones (`nil`: no devices).
    public var devices: (any DeviceBrowsing)?
    /// Archive listings (`nil`: archives cannot be browsed).
    public var archives: (any ArchiveListing)?
    /// Spotlight recents of other apps (`nil`: only files opened in MacExplorer).
    public var recentFiles: (any RecentFilesQuerying)?
    /// Tag item counts (`nil`: counts are unknown and the Home Tags section stays hidden).
    public var tagUsage: (any TagUsageReading)?
    /// Subfolder probes for tree chevrons (`nil`: children are listed to find out).
    public var subfolders: (any SubfolderProbing)?
    /// The screenshot folder preference (`nil`: the Desktop).
    public var screenshots: (any ScreenshotLocationReading)?
    /// The Spotlight activity of Home's Recommended and Shared sections (`nil`: only what
    /// MacExplorer recorded itself and the Downloads listing).
    public var homeActivity: (any HomeActivityProviding)?
    /// The Spotlight state of volumes (`nil`: unknown, no footnotes or coverage banners).
    public var indexState: (any SpotlightIndexStateReading)?
    /// The roots of the union folders; `nil` uses ``SpecialFolders/defaultRoots(for:homeDirectory:)``
    /// (tests inject temporary folders).
    public var specialFolderRoots: [SpecialFolderID: [URL]]?
    /// The folder that receives new items and pastes in Applications (`/Applications`).
    public var applicationsDestination: URL
    /// The system root shown by the optional "/" node (PANE-010).
    public var systemRoot: URL
    /// The optical drives (DEV-040: empty drives in This Mac with `view.hideEmptyDrives` off);
    /// `nil` = none. The call blocks (DiscRecording) and runs on a private queue.
    public var opticalDrives: (any OpticalDriveProviding)?
    /// Where the burn folders of drives with blank media live (DEV-038: "Files Ready to Be
    /// Written to the Disc"); `nil` = no burn folders.
    public var burnFolderRoot: URL?

    /// Services; every argument is optional.
    public init(
        trash: (any TrashInventoryReading)? = nil, network: (any NetworkBrowsing)? = nil, shares: (any ShareListing)? = nil,
        devices: (any DeviceBrowsing)? = nil, archives: (any ArchiveListing)? = nil, recentFiles: (any RecentFilesQuerying)? = nil,
        tagUsage: (any TagUsageReading)? = nil, subfolders: (any SubfolderProbing)? = nil,
        screenshots: (any ScreenshotLocationReading)? = nil, specialFolderRoots: [SpecialFolderID: [URL]]? = nil,
        applicationsDestination: URL = URL(filePath: "/Applications", directoryHint: .isDirectory),
        systemRoot: URL = URL(filePath: "/", directoryHint: .isDirectory),
        homeActivity: (any HomeActivityProviding)? = nil, indexState: (any SpotlightIndexStateReading)? = nil
    ) {
        self.homeActivity = homeActivity
        self.indexState = indexState
        self.trash = trash
        self.network = network
        self.shares = shares
        self.devices = devices
        self.archives = archives
        self.recentFiles = recentFiles
        self.tagUsage = tagUsage
        self.subfolders = subfolders
        self.screenshots = screenshots
        self.specialFolderRoots = specialFolderRoots
        self.applicationsDestination = applicationsDestination
        self.systemRoot = systemRoot
    }
}
