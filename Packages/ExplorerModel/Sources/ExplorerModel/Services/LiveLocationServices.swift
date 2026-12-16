import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation

// Live implementations of the location services (`LocationServices.swift`) over the service
// packages. Blocking work runs inside the service packages (IOScheduler lanes, actors, private
// queues); these adapters only forward.

// MARK: - Trash

nonisolated extension TrashInventory: TrashInventoryReading {}

// MARK: - Network

/// ``NetworkBrowsing`` over ExplorerSystem's `NetworkBrowser` actor.
public nonisolated struct LiveNetworkBrowsing: NetworkBrowsing {
    /// The browser.
    public let browser: NetworkBrowser

    /// An adapter over `browser`.
    public init(browser: NetworkBrowser) {
        self.browser = browser
    }

    public func start() async { await browser.start() }
    public func stop() async { await browser.stop() }
    public func currentHosts() async -> [DiscoveredHost] { await browser.hosts }
    public func currentAccess() async -> LocalNetworkAccess { await browser.access }
    public func events() -> AsyncStream<NetworkBrowserEvent> { browser.events() }
    public func setSavedServers(_ servers: [String]) async { await browser.setSavedServers(servers) }
}

/// ``ShareListing`` over ExplorerSystem's `ShareLister` (`smbutil view -N`, never prompts).
public nonisolated struct LiveShareListing: ShareListing {
    /// The lister.
    public let lister: ShareLister

    /// An adapter over `lister`.
    public init(lister: ShareLister) {
        self.lister = lister
    }

    public func shares(of host: String, showsHiddenShares: Bool) async throws -> [NetworkShare] {
        try await lister.shares(of: host, showsHiddenShares: showsHiddenShares)
    }
}

// MARK: - Devices

/// ``DeviceBrowsing`` over ExplorerSystem's `DeviceBrowser` actor.
public nonisolated struct LiveDeviceBrowsing: DeviceBrowsing {
    /// The browser.
    public let browser: DeviceBrowser

    /// An adapter over `browser`.
    public init(browser: DeviceBrowser) {
        self.browser = browser
    }

    public func start() async { await browser.start() }
    public func connectedDevices() async -> [CaptureDevice] { await browser.connectedDevices }
    public func events() -> AsyncStream<DeviceBrowserEvent> { browser.events() }
    public func contents(of device: DeviceID, innerPath: String) async throws -> [CaptureItem] {
        try await browser.contents(of: device, innerPath: innerPath)
    }
    public func download(_ path: String, from device: DeviceID, to folder: URL) async throws -> URL {
        try await IOScheduler.shared.run(.metadata, for: folder) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) // lint:allow session download folder of the live device adapter
        }
        return try await browser.download(path, from: device, to: folder)
    }
    public func thumbnail(of device: DeviceID, path: String, maximumPixelSize: Int) async throws -> Data? {
        try await browser.thumbnail(of: device, path: path, maximumPixelSize: maximumPixelSize)
    }
}

// MARK: - Spotlight facts

/// ``RecentFilesQuerying`` with one Spotlight query over `kMDItemLastUsedDate` (PANE-046):
/// indexed local volumes, sorted newest first, folders and applications flagged so the store
/// drops them.
public nonisolated struct SpotlightRecentFiles: RecentFilesQuerying {
    /// The query runner (`MetadataQueryRunner` in production).
    public let runner: any SpotlightQuerying

    /// An adapter over `runner`.
    public init(runner: any SpotlightQuerying = MetadataQueryRunner()) {
        self.runner = runner
    }

    public func recentFiles(since date: Date, limit: Int) async -> [RecentItemsStore.ExternalRecent] {
        let days = max(0, Int((Date().timeIntervalSince(date) / 86_400).rounded(.up)))
        let request = SpotlightQueryRequest(
            predicate: .queryString("kMDItemLastUsedDate >= $time.today(-\(days))"),
            scopes: [.indexedLocalComputer],
            attributes: [NSMetadataItemPathKey, "kMDItemLastUsedDate", "kMDItemContentTypeTree"],
            sortAttribute: "kMDItemLastUsedDate", sortAscending: false, limit: limit
        )
        var result: [RecentItemsStore.ExternalRecent] = []
        do {
            for try await event in runner.run(request, control: nil) {
                guard case .results(let results) = event else { continue }
                for item in results {
                    guard case .date(let used)? = item.attributes["kMDItemLastUsedDate"] else { continue }
                    let tree: [String]
                    switch item.attributes["kMDItemContentTypeTree"] {
                    case .strings(let values)?: tree = values
                    case .string(let value)?: tree = [value]
                    default: tree = []
                    }
                    result.append(RecentItemsStore.ExternalRecent(
                        url: item.url, lastUsed: used, isFolder: tree.contains("public.folder"),
                        isApplication: tree.contains("com.apple.application") || tree.contains("public.unix-executable")
                    ))
                }
            }
        } catch {
            Log.search.info("Recent files query failed: \(String(describing: error), privacy: .public)")
        }
        return Array(result.filter { $0.lastUsed >= date }.sorted { $0.lastUsed > $1.lastUsed }.prefix(limit))
    }
}

/// ``TagUsageReading`` with the Spotlight value list of `kMDItemUserTags` (MAC-G022): one
/// gathering query over this Mac, the value list reports every tag with its item count.
public nonisolated struct SpotlightTagUsage: TagUsageReading {
    /// The query runner (`MetadataQueryRunner` in production).
    public let runner: any SpotlightQuerying

    /// An adapter over `runner`.
    public init(runner: any SpotlightQuerying = MetadataQueryRunner()) {
        self.runner = runner
    }

    public func tagUsage() async -> [TagRegistryStore.TagUsage] {
        let request = SpotlightQueryRequest(
            predicate: .queryString("kMDItemUserTags == *"), scopes: [.localComputer], attributes: [NSMetadataItemPathKey, "kMDItemUserTags"],
            valueListAttributes: ["kMDItemUserTags"]
        )
        var samples: [String: URL] = [:]
        do {
            for try await event in runner.run(request, control: nil) {
                switch event {
                case .results(let results):
                    for item in results {
                        guard case .strings(let names)? = item.attributes["kMDItemUserTags"] else { continue }
                        for name in names where samples[TagRef(name: name).normalizedName] == nil {
                            samples[TagRef(name: name).normalizedName] = item.url
                        }
                    }
                case .finishedGathering(let lists):
                    return (lists["kMDItemUserTags"] ?? []).map { value in
                        TagRegistryStore.TagUsage(name: value.value, itemCount: value.count,
                                                  sampleItem: samples[TagRef(name: value.value).normalizedName])
                    }
                case .changes:
                    break
                }
            }
        } catch {
            Log.search.info("Tag value list query failed: \(String(describing: error), privacy: .public)")
        }
        return []
    }
}

/// ``HomeActivityProviding`` over ExplorerSearch's `HomeActivityQueries` (PANE-048, PANE-049).
public nonisolated struct SpotlightHomeActivity: HomeActivityProviding {
    /// The queries.
    public let queries: HomeActivityQueries

    /// An adapter over `runner`.
    public init(runner: any SpotlightQuerying = MetadataQueryRunner()) {
        queries = HomeActivityQueries(runner: runner)
    }

    public func frequentlyOpenedFiles(since date: Date, limit: Int) async -> [HomeActivityItem] {
        await queries.frequentlyOpenedFiles(minimumUseCount: HomeModel.openedOftenMinimumUseCount, since: date, limit: limit)
    }

    public func recentDownloads(in folder: URL, since date: Date, limit: Int) async -> [HomeActivityItem] {
        await queries.recentDownloads(in: folder, since: date, limit: limit)
    }

    public func sharedWithYou(since date: Date, limit: Int) async -> [HomeActivityItem] {
        await queries.sharedWithYou(since: date, limit: limit)
    }

    public func cloudDocuments(in root: URL, limit: Int) async -> [HomeActivityItem] {
        await queries.cloudDocuments(in: root, limit: limit)
    }
}

/// ``SpotlightIndexStateReading`` over ExplorerSearch's `IndexStatusService` (cached per
/// volume, invalidated on mounts).
public nonisolated struct LiveSpotlightIndexState: SpotlightIndexStateReading {
    /// The service (shared with the search engine's volume provider).
    public let service: IndexStatusService

    /// An adapter over `service`.
    public init(service: IndexStatusService) {
        self.service = service
    }

    public func isIndexed(volumeAt mountPoint: URL, isLocal: Bool) async -> Bool? {
        switch await service.status(ofVolumeAt: mountPoint, isLocal: isLocal) {
        case .enabled, .serverSearch: true
        case .disabled: false
        case .unknown: nil
        }
    }
}

// MARK: - Folders

/// ``SubfolderProbing`` over ExplorerFileSystem's `FolderItemCounter` (stops at the first
/// subdirectory, 200 ms budget).
public nonisolated struct LiveSubfolderProbe: SubfolderProbing {
    /// The counter.
    public let counter: FolderItemCounter

    /// A probe over `counter`.
    public init(counter: FolderItemCounter = FolderItemCounter()) {
        self.counter = counter
    }

    public func hasSubfolders(_ folder: URL, showsHiddenItems: Bool) async -> Bool? {
        try? await counter.hasSubfolders(folder, visibility: FolderItemCounter.Visibility(showsHiddenItems: showsHiddenItems))
    }
}

/// ``ScreenshotLocationReading`` over the `com.apple.screencapture` preferences (read-only).
public nonisolated struct SystemScreenshotLocation: ScreenshotLocationReading {
    /// The home folder that expands a `~` path.
    public let homeDirectory: URL

    /// A reader.
    public init(homeDirectory: URL) {
        self.homeDirectory = homeDirectory
    }

    public func screenshotFolder() -> URL? {
        let value = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString)
        guard let path = value as? String else { return nil }
        return SpecialFolders.screenshotFolder(fromPreference: path, homeDirectory: homeDirectory)
    }
}

// MARK: - Assembly

extension LocationServices {
    /// The production location services.
    ///
    /// - Parameters:
    ///   - homeDirectory: the user's home folder.
    ///   - ledger: the Trash ledger of the operation engine (Original Location of items trashed
    ///     by MacExplorer).
    ///   - archives: the archive reader.
    ///   - processRunner: the process runner (`smbutil view`).
    ///   - indexStatus: the Spotlight state of volumes (shared with the search engine).
    public static func live(homeDirectory: URL, ledger: TrashLedger, archives: ArchiveReader, processRunner: any ProcessRunning,
                            indexStatus: IndexStatusService? = nil) -> LocationServices {
        let spotlight = MetadataQueryRunner()
        var services = LocationServices(
            trash: TrashInventory(ledger: { await ledger.allRecords() }),
            network: LiveNetworkBrowsing(browser: NetworkBrowser()),
            shares: LiveShareListing(lister: ShareLister(runner: processRunner)),
            devices: LiveDeviceBrowsing(browser: DeviceBrowser(source: ImageCaptureDeviceSource(), mtpProbe: USBMTPDeviceProbe())),
            archives: archives,
            recentFiles: SpotlightRecentFiles(runner: spotlight),
            tagUsage: SpotlightTagUsage(runner: spotlight),
            subfolders: LiveSubfolderProbe(),
            screenshots: SystemScreenshotLocation(homeDirectory: homeDirectory),
            homeActivity: SpotlightHomeActivity(runner: spotlight),
            indexState: indexStatus.map(LiveSpotlightIndexState.init(service:))
        )
        services.opticalDrives = DiscRecordingDrives()
        return services
    }
}
