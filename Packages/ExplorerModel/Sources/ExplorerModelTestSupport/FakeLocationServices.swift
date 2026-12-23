import ExplorerCore
import ExplorerModel
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation

// Test doubles of the location services (test-support API). Every fake is scriptable from the
// test and records the calls it receives; streams deliver what the test sends.

/// A scriptable ``NetworkBrowsing``.
public nonisolated final class FakeNetworkBrowser: NetworkBrowsing, @unchecked Sendable {
    private let lock = NSLock()
    private var hosts: [DiscoveredHost] = []
    private var access: LocalNetworkAccess = .granted
    private var continuations: [UUID: AsyncStream<NetworkBrowserEvent>.Continuation] = [:]
    private var calls: [String] = []
    private var saved: [String] = []

    public init() {}

    /// The calls received ("start", "stop").
    public var receivedCalls: [String] { lock.withLock { calls } }
    /// The saved servers passed last.
    public var savedServers: [String] { lock.withLock { saved } }

    /// Replaces the hosts and publishes them.
    public func setHosts(_ list: [DiscoveredHost]) {
        let targets = lock.withLock { () -> [AsyncStream<NetworkBrowserEvent>.Continuation] in
            hosts = list
            return Array(continuations.values)
        }
        for continuation in targets { continuation.yield(.hostsChanged(list)) }
    }

    /// Sets the Local Network access state and publishes it.
    public func setAccess(_ state: LocalNetworkAccess) {
        let targets = lock.withLock { () -> [AsyncStream<NetworkBrowserEvent>.Continuation] in
            access = state
            return Array(continuations.values)
        }
        for continuation in targets { continuation.yield(.accessChanged(state)) }
    }

    public func start() async { lock.withLock { calls.append("start") } }
    public func stop() async { lock.withLock { calls.append("stop") } }
    public func currentHosts() async -> [DiscoveredHost] { lock.withLock { hosts } }
    public func currentAccess() async -> LocalNetworkAccess { lock.withLock { access } }
    public func setSavedServers(_ servers: [String]) async { lock.withLock { saved = servers } }

    public func events() -> AsyncStream<NetworkBrowserEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: NetworkBrowserEvent.self)
        let id = UUID()
        lock.withLock { continuations[id] = continuation }
        continuation.onTermination = { [weak self] _ in self?.lock.withLock { _ = self?.continuations.removeValue(forKey: id) } }
        return stream
    }
}

/// A scriptable ``ShareListing``.
public nonisolated final class FakeShareLister: ShareListing, @unchecked Sendable {
    private let lock = NSLock()
    private var sharesByHost: [String: [NetworkShare]] = [:]
    private var errors: [String: ExplorerError] = [:]
    private var requests: [String] = []

    public init() {}

    /// The hosts asked, in order.
    public var requestedHosts: [String] { lock.withLock { requests } }

    /// Scripts the shares of a host (every share, `$` shares included).
    public func setShares(_ shares: [NetworkShare], for host: String) { lock.withLock { sharesByHost[host.lowercased()] = shares } }

    /// Scripts a failure for a host.
    public func setError(_ error: ExplorerError?, for host: String) { lock.withLock { errors[host.lowercased()] = error } }

    public func shares(of host: String, showsHiddenShares: Bool) async throws -> [NetworkShare] {
        let (list, error) = lock.withLock { () -> ([NetworkShare], ExplorerError?) in
            requests.append(host)
            return (sharesByHost[host.lowercased()] ?? [], errors[host.lowercased()])
        }
        if let error { throw error }
        return list.filter { showsHiddenShares || !$0.isHidden }
    }
}

/// A scriptable ``DeviceBrowsing``.
public nonisolated final class FakeDeviceBrowser: DeviceBrowsing, @unchecked Sendable {
    private let lock = NSLock()
    private var devices: [CaptureDevice] = []
    private var contents: [String: [CaptureItem]] = [:]
    private var continuations: [UUID: AsyncStream<DeviceBrowserEvent>.Continuation] = [:]
    private var downloads: [(String, URL)] = []

    public init() {}

    /// The downloads requested (path, folder).
    public var requestedDownloads: [(path: String, folder: URL)] { lock.withLock { downloads.map { ($0.0, $0.1) } } }

    /// Replaces the connected devices (publishes `devicesChanged`, and `disconnected` for removed ones).
    public func setDevices(_ list: [CaptureDevice]) {
        let (targets, removed) = lock.withLock { () -> ([AsyncStream<DeviceBrowserEvent>.Continuation], [DeviceID]) in
            let removed = devices.map(\.id).filter { id in !list.contains { $0.id == id } }
            devices = list
            return (Array(continuations.values), removed)
        }
        for continuation in targets {
            continuation.yield(.devicesChanged(list))
            for id in removed { continuation.yield(.disconnected(id)) }
        }
    }

    /// Scripts the items of a device folder.
    public func setContents(_ items: [CaptureItem], of device: DeviceID, innerPath: String = "") {
        lock.withLock { contents[device.rawValue + "#" + innerPath] = items }
    }

    public func start() async {}
    public func connectedDevices() async -> [CaptureDevice] { lock.withLock { devices } }

    public func events() -> AsyncStream<DeviceBrowserEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: DeviceBrowserEvent.self)
        let id = UUID()
        lock.withLock { continuations[id] = continuation }
        continuation.onTermination = { [weak self] _ in self?.lock.withLock { _ = self?.continuations.removeValue(forKey: id) } }
        return stream
    }

    public func contents(of device: DeviceID, innerPath: String) async throws -> [CaptureItem] {
        let (known, items) = lock.withLock { (devices.contains { $0.id == device }, contents[device.rawValue + "#" + innerPath]) }
        guard known else { throw ExplorerError(.deviceGone, itemName: device.rawValue) }
        return items ?? []
    }

    public func download(_ path: String, from device: DeviceID, to folder: URL) async throws -> URL {
        let known = lock.withLock { () -> Bool in
            guard devices.contains(where: { $0.id == device }) else { return false }
            downloads.append((path, folder))
            return true
        }
        guard known else { throw ExplorerError(.deviceGone, itemName: device.rawValue) }
        return folder.appending(component: (path as NSString).lastPathComponent) // posix-name: the device path’s own last component
    }

    private var thumbnails: [String: Data] = [:]
    private var mtp: [MTPDevice] = []

    /// Scripts the thumbnail of a device file.
    public func setThumbnail(_ data: Data?, of device: DeviceID, path: String) {
        lock.withLock { thumbnails[device.rawValue + "#" + path] = data }
    }

    public func thumbnail(of device: DeviceID, path: String, maximumPixelSize: Int) async throws -> Data? {
        let (known, data) = lock.withLock { (devices.contains { $0.id == device }, thumbnails[device.rawValue + "#" + path]) }
        guard known else { throw ExplorerError(.deviceGone, itemName: device.rawValue) }
        return data
    }

    /// Replaces the phones connected in MTP mode (publishes `mtpDevicesChanged`, DEV-030).
    public func setMTPDevices(_ list: [MTPDevice]) {
        let targets = lock.withLock { () -> [AsyncStream<DeviceBrowserEvent>.Continuation] in
            mtp = list
            return Array(continuations.values)
        }
        for continuation in targets { continuation.yield(.mtpDevicesChanged(list)) }
    }
}

/// A scriptable ``ArchiveListing``.
public nonisolated final class FakeArchiveListing: ArchiveListing, @unchecked Sendable {
    private let lock = NSLock()
    private var archives: [String: ArchiveContents] = [:]
    private var listings = 0

    public init() {}

    /// How often an archive was listed.
    public var listingCount: Int { lock.withLock { listings } }

    /// Scripts the entries of an archive.
    public func setEntries(_ entries: [ArchiveEntry], of archive: URL, format: ArchiveFormat = .zip) {
        lock.withLock { archives[archive.supportPath] = ArchiveContents(archiveURL: archive, format: format, entries: entries) }
    }

    public func contents(of archive: URL, password: ArchivePassword?) async throws -> ArchiveContents {
        let contents = lock.withLock { () -> ArchiveContents? in
            listings += 1
            return archives[archive.supportPath]
        }
        guard let contents else { throw ExplorerError(.notFound, url: archive) }
        return contents
    }

    public func entryData(_ entryPath: String, in archive: URL, password: ArchivePassword?, maximumSize: Int64?) -> AsyncThrowingStream<Data, any Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

/// A scriptable ``RecentFilesQuerying``.
public nonisolated final class FakeRecentFiles: RecentFilesQuerying, @unchecked Sendable {
    private let lock = NSLock()
    private var files: [RecentItemsStore.ExternalRecent] = []
    private var queries = 0

    public init() {}

    /// How often the recents were queried.
    public var queryCount: Int { lock.withLock { queries } }

    /// Scripts the files other apps used.
    public func set(_ list: [RecentItemsStore.ExternalRecent]) { lock.withLock { files = list } }

    public func recentFiles(since date: Date, limit: Int) async -> [RecentItemsStore.ExternalRecent] {
        lock.withLock {
            queries += 1
            return Array(files.filter { $0.lastUsed >= date }.sorted { $0.lastUsed > $1.lastUsed }.prefix(limit))
        }
    }
}

/// A scriptable ``TagUsageReading``.
public nonisolated final class FakeTagUsage: TagUsageReading, @unchecked Sendable {
    private let lock = NSLock()
    private var usage: [TagRegistryStore.TagUsage] = []

    public init() {}

    /// Scripts the tags in use with their counts.
    public func set(_ list: [TagRegistryStore.TagUsage]) { lock.withLock { usage = list } }

    public func tagUsage() async -> [TagRegistryStore.TagUsage] { lock.withLock { usage } }
}

/// A ``SubfolderProbing`` over the fake file system (a folder child that is not hidden).
public nonisolated final class FakeSubfolderProbe: SubfolderProbing, @unchecked Sendable {
    private let fileSystem: FakeFileSystem
    private let lock = NSLock()
    private var probed: [String] = []

    /// A probe over `fileSystem`.
    public init(fileSystem: FakeFileSystem) {
        self.fileSystem = fileSystem
    }

    /// The folders probed, in order.
    public var probedFolders: [String] { lock.withLock { probed } }

    public func hasSubfolders(_ folder: URL, showsHiddenItems: Bool) async -> Bool? {
        lock.withLock { probed.append(folder.supportPath) }
        // Like the real probe, which does not read a folder that is only in the cloud.
        if fileSystem.isCloudOnly(folder.supportPath) { return true }
        return fileSystem.children(of: folder.supportPath).contains { $0.isFolderLike && (showsHiddenItems || !$0.isHiddenByFlagOrName) }
    }
}

/// A scriptable ``ScreenshotLocationReading`` (the `com.apple.screencapture location` value).
public nonisolated final class FakeScreenshotLocation: ScreenshotLocationReading, @unchecked Sendable {
    private let lock = NSLock()
    private var folder: URL?

    public init(folder: URL? = nil) {
        self.folder = folder
    }

    /// Sets the preference (`nil`: unset).
    public func set(_ folder: URL?) { lock.withLock { self.folder = folder } }

    public func screenshotFolder() -> URL? { lock.withLock { folder } }
}

/// A scriptable ``HomeActivityProviding`` (Spotlight's use counts, downloads and shared items).
public nonisolated final class FakeHomeActivity: HomeActivityProviding, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var opened: [HomeActivityItem] = []
    private var downloads: [HomeActivityItem] = []
    private var shared: [HomeActivityItem] = []
    private var cloud: [HomeActivityItem] = []
    private var calls: [String] = []

    public init() {}

    /// The queries received ("frequentlyOpened", "downloads:<folder>", "shared", "cloud:<root>").
    public var queries: [String] { lock.withLock { calls } }

    /// Scripts the answers; the fake filters them by date like Spotlight.
    public func set(frequentlyOpened: [HomeActivityItem] = [], recentDownloads: [HomeActivityItem] = [], sharedWithYou: [HomeActivityItem] = [],
                    cloudDocuments: [HomeActivityItem] = []) {
        lock.withLock {
            opened = frequentlyOpened
            downloads = recentDownloads
            shared = sharedWithYou
            cloud = cloudDocuments
        }
    }

    private static func newest(_ items: [HomeActivityItem], since date: Date?, limit: Int) -> [HomeActivityItem] {
        let kept = items.filter { item in date.map { (item.date ?? .distantPast) >= $0 } ?? true }
        return Array(kept.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }.prefix(limit))
    }

    public func frequentlyOpenedFiles(since date: Date, limit: Int) async -> [HomeActivityItem] {
        lock.withLock {
            calls.append("frequentlyOpened")
            return Self.newest(opened, since: date, limit: limit)
        }
    }

    public func recentDownloads(in folder: URL, since date: Date, limit: Int) async -> [HomeActivityItem] {
        lock.withLock {
            calls.append("downloads:" + folder.supportPath)
            return Self.newest(downloads, since: date, limit: limit)
        }
    }

    public func sharedWithYou(since date: Date, limit: Int) async -> [HomeActivityItem] {
        lock.withLock {
            calls.append("shared")
            return Self.newest(shared, since: date, limit: limit)
        }
    }

    public func cloudDocuments(in root: URL, limit: Int) async -> [HomeActivityItem] {
        lock.withLock {
            calls.append("cloud:" + root.supportPath)
            return Self.newest(cloud, since: nil, limit: limit)
        }
    }
}

/// A scriptable ``SpotlightIndexStateReading`` (every volume indexed unless set).
public nonisolated final class FakeSpotlightIndexState: SpotlightIndexStateReading, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var states: [String: Bool?] = [:]

    public init() {}

    /// Sets whether Spotlight indexes the volume mounted at `mountPoint` (`nil` = unknown).
    public func setIndexed(_ indexed: Bool?, volumeAt mountPoint: String) {
        lock.withLock { states[Location.normalizedPath(mountPoint)] = .some(indexed) }
    }

    public func isIndexed(volumeAt mountPoint: URL, isLocal: Bool) async -> Bool? {
        lock.withLock { states[mountPoint.supportPath] ?? true }
    }
}
