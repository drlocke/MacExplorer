import ExplorerCore
import Foundation

/// A capacity value from the cache (VIEWS-G261, DEV-002).
public struct CachedCapacity: Sendable, Hashable, Codable {
    /// `volumeTotalCapacityKey` (`f_blocks × f_bsize`).
    public var total: Int64
    /// `volumeAvailableCapacityKey` (`f_bavail × f_bsize`).
    public var available: Int64
    /// `volumeAvailableCapacityForImportantUsageKey` (local volumes only).
    public var availableForImportantUsage: Int64?
    /// When the values were read.
    public var updated: Date

    public init(total: Int64, available: Int64, availableForImportantUsage: Int64? = nil, updated: Date) {
        self.total = total
        self.available = available
        self.availableForImportantUsage = availableForImportantUsage
        self.updated = updated
    }

    /// The values as Core's ``VolumeCapacity``, with the time they were read.
    public var capacity: VolumeCapacity {
        VolumeCapacity(total: total, available: available, availableForImportantUsage: availableForImportantUsage, measuredAt: updated)
    }

    /// Values older than this show "Updated N minutes ago" in their tooltip.
    public static let staleAge: TimeInterval = VolumeCapacity.staleAge

    /// Whether the value is older than five minutes.
    public func isStale(now: Date) -> Bool { capacity.isStale(now: now) }

    /// "Updated 7 minutes ago" / „Vor 7 Minuten aktualisiert“ for values older than five
    /// minutes, `nil` for fresh values (Core's ``VolumeCapacity/updatedText(now:)``).
    public func updatedText(now: Date) -> String? { capacity.updatedText(now: now) }
}

/// Why a capacity is refreshed (VIEWS-G261).
public enum CapacityRefreshReason: String, Sendable, Hashable, CaseIterable {
    /// The volume was mounted.
    case mounted
    /// The volume was renamed.
    case renamed
    /// A MacExplorer operation on the volume finished (copy, move, delete, empty Trash).
    case operationFinished
    /// A view showing the volume became visible.
    case becameVisible
    /// `view.refresh` (⌘R).
    case userRefresh
    /// The 60 s refresh while visible.
    case periodic
}

/// Whether a network volume's server answers (VIEWS-G264, DEV-052).
public enum ServerResponsiveness: Sendable, Hashable {
    case responding
    /// The last probe failed; the next probe is due after the back-off.
    case notResponding(since: Date)

    /// "The server “host” isn't responding." (DEV-052).
    public static func message(host: String) -> String { loc("network.server.notResponding \(host)") }
}

/// A change published by the capacity cache.
public enum CapacityEvent: Sendable, Hashable {
    /// New values for the volume with the cache key.
    case capacityChanged(key: String, CachedCapacity)
    /// A network volume stopped or started responding.
    case responsivenessChanged(key: String, ServerResponsiveness)
}

/// Reads capacities. Production: ``SystemVolumeCapacityReader``; tests inject counting fakes.
public protocol VolumeCapacityReading: Sendable {
    /// Fresh statistics (`statfs` with waiting); may contact the server of a network volume.
    func statistics(ofMountPoint path: String) throws -> MountEntry
    /// `volumeAvailableCapacityForImportantUsageKey` (16–26 ms on APFS; local volumes only).
    func availableCapacityForImportantUsage(ofVolumeAt mountPoint: URL) throws -> Int64?
}

/// The production reader.
public struct SystemVolumeCapacityReader: VolumeCapacityReading {
    private let mountTable: any MountTableReading
    private let resources: any VolumeResourceReading

    public init(mountTable: any MountTableReading = SystemMountTable(), resources: any VolumeResourceReading = SystemVolumeResourceReader()) {
        self.mountTable = mountTable
        self.resources = resources
    }

    public func statistics(ofMountPoint path: String) throws -> MountEntry {
        try mountTable.statistics(ofMountPoint: path)
    }

    public func availableCapacityForImportantUsage(ofVolumeAt mountPoint: URL) throws -> Int64? {
        try resources.availableCapacityForImportantUsage(ofVolumeAt: mountPoint)
    }
}

/// The persisted capacity cache (VIEWS-G261, D-71: `volume-capacity.json` in
/// `~/Library/Application Support/MacExplorer`, keyed by volume UUID, fallback
/// `f_mntfromname` + `f_fstypename`).
///
/// Rules:
/// - Values are available immediately at launch from the file, without volume I/O.
/// - Refresh triggers: mount, rename, finished operations, becoming visible, ⌘R, and every 60 s
///   while something showing the volume is visible (never while hidden or idle).
/// - Local volumes additionally get the important-usage figure at most once per 60 s; between
///   two reads the purgeable amount of the last read is carried forward.
/// - Network volumes use the plain available capacity with a 3 s timeout, one call in flight
///   per volume, late results ignored; a failed probe marks the server "not responding" and
///   the next probes back off from 30 s to 5 min. After wake, network calls wait 10 s.
/// - Nothing runs on the main actor: every read runs on a private per-volume queue.
public actor VolumeCapacityCache {
    /// The shortest interval between two important-usage queries of a volume.
    public static let importantUsageInterval: Duration = .seconds(60)
    /// The refresh interval while a volume is visible.
    public static let periodicInterval: Duration = .seconds(60)
    /// The time limit of a network capacity query.
    public static let networkTimeout: Duration = .seconds(3)
    /// The time limit of a local capacity query.
    public static let localTimeout: Duration = .seconds(10)
    /// The quiet time after wake before network queries.
    public static let wakeQuietPeriod: Duration = .seconds(10)
    /// The first probe interval of a server that does not respond.
    public static let initialProbeBackoff: Duration = .seconds(30)
    /// The longest probe interval of a server that does not respond.
    public static let maximumProbeBackoff: Duration = .seconds(300)
    /// Entries kept in the file (the most recently updated).
    public static let maximumEntries = 256

    /// The cache file name inside the app's support folder.
    public static let fileName = "volume-capacity.json"

    private struct VolumeState {
        var lastImportantUsageRead: Duration?
        var lastNetworkRead: Duration?
        var inFlight = false
        var responsiveness: ServerResponsiveness = .responding
        var backoff: Duration = VolumeCapacityCache.initialProbeBackoff
        var nextProbe: Duration?
        var lastPeriodic: Duration?
    }

    private struct FileContents: Codable {
        var version: Int
        var volumes: [String: CachedCapacity]
    }

    private let fileURL: URL?
    private let reader: any VolumeCapacityReading
    private let clock: any MonitoringClock
    private let saveDelay: Duration
    private let networkQueryTimeout: Duration
    private let localQueryTimeout: Duration
    private var entries: [String: CachedCapacity] = [:]
    /// Reads the cache file on ``fileQueue``; merged into ``entries`` by ``ensureLoaded()``.
    private var loadTask: Task<[String: CachedCapacity], Never>?
    /// Reads and writes of the cache file (never on the actor or the cooperative pool).
    private let fileQueue = DeviceWorkQueue(label: "de.macexplorer.system.capacity.file")
    private var states: [String: VolumeState] = [:]
    private var queues: [String: DeviceWorkQueue] = [:]
    private var visible: [String: VolumeRecord] = [:]
    private var periodicTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var wakeTime: Duration?
    private let hub = DeviceEventHub<CapacityEvent>()

    /// - Parameters:
    ///   - fileURL: The JSON file (`nil` keeps the cache in memory only).
    ///   - reader: Reads the capacities.
    ///   - clock: The time source (tests inject a manual clock).
    ///   - saveDelay: The debounce of file writes.
    ///   - networkTimeout: The time limit of a network capacity query (tests shorten it).
    ///   - localTimeout: The time limit of a local capacity query.
    public init(fileURL: URL?, reader: any VolumeCapacityReading = SystemVolumeCapacityReader(),
                clock: any MonitoringClock = SystemMonitoringClock(), saveDelay: Duration = .seconds(2),
                networkTimeout: Duration = VolumeCapacityCache.networkTimeout, localTimeout: Duration = VolumeCapacityCache.localTimeout) {
        self.fileURL = fileURL
        self.reader = reader
        self.clock = clock
        self.saveDelay = saveDelay
        self.networkQueryTimeout = networkTimeout
        self.localQueryTimeout = localTimeout
        let queue = fileQueue
        loadTask = fileURL.map { url in Task { await queue.perform { Self.load(url) } } }
    }

    /// Waits for the cache file to be read (once) and merges it: values refreshed meanwhile
    /// win over the persisted ones.
    private func ensureLoaded() async {
        guard let task = loadTask else { return }
        let loaded = await task.value
        guard loadTask != nil else { return }
        loadTask = nil
        for (key, value) in loaded where entries[key] == nil { entries[key] = value }
    }

    /// The cache file in an application-support folder.
    public static func fileURL(inSupportDirectory directory: URL) -> URL {
        directory.appendingPathComponent(fileName, isDirectory: false) // posix-name: fixed cache file name
    }

    /// Capacity events from now on.
    public nonisolated func events() -> AsyncStream<CapacityEvent> { hub.subscribe() }

    // MARK: Reading the cache (no I/O)

    /// The cached value of a volume.
    public func capacity(for volume: VolumeRecord) async -> CachedCapacity? {
        await ensureLoaded()
        return entries[volume.cacheKey]
    }

    /// The cached value for a cache key.
    public func capacity(forKey key: String) async -> CachedCapacity? {
        await ensureLoaded()
        return entries[key]
    }

    /// Every cached value (offline network volumes in This Mac, D-71).
    public var allCapacities: [String: CachedCapacity] {
        get async {
            await ensureLoaded()
            return entries
        }
    }

    /// Whether the server of a network volume answers.
    public func responsiveness(of volume: VolumeRecord) -> ServerResponsiveness {
        states[volume.cacheKey]?.responsiveness ?? .responding
    }

    // MARK: Refreshing

    /// Records a wake from sleep: network reads wait ``wakeQuietPeriod``.
    public func noteWake() {
        wakeTime = clock.now
    }

    /// Refreshes the capacity of a volume for `reason` and returns the (possibly unchanged)
    /// cached value.
    @discardableResult
    public func refresh(_ volume: VolumeRecord, reason: CapacityRefreshReason) async -> CachedCapacity? {
        await ensureLoaded()
        let key = volume.cacheKey
        if volume.isNetworkVolume || !volume.isLocal {
            return await refreshNetwork(volume, key: key, reason: reason)
        }
        return await refreshLocal(volume, key: key)
    }

    private func queue(for key: String) -> DeviceWorkQueue {
        if let queue = queues[key] { return queue }
        let queue = DeviceWorkQueue(label: "de.macexplorer.system.capacity.\(queues.count)")
        queues[key] = queue
        return queue
    }

    private func refreshLocal(_ volume: VolumeRecord, key: String) async -> CachedCapacity? {
        var state = states[key] ?? VolumeState()
        let now = clock.now
        let readsImportantUsage = state.lastImportantUsageRead.map { now - $0 >= Self.importantUsageInterval } ?? true
        if readsImportantUsage { state.lastImportantUsageRead = now }
        states[key] = state
        let reader = reader
        let path = volume.mountPoint.path
        let mountPoint = volume.mountPoint
        let result: (MountEntry, Int64?)
        do {
            result = try await queue(for: key).run(timeout: localQueryTimeout) {
                let statistics = try reader.statistics(ofMountPoint: path)
                let important = readsImportantUsage ? try? reader.availableCapacityForImportantUsage(ofVolumeAt: mountPoint) : nil
                return (statistics, important)
            }
        } catch {
            Log.system.info("Capacity of \(path, privacy: .private) unavailable: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return entries[key]
        }
        let (statistics, freshImportant) = result
        let previous = entries[key]
        var important = freshImportant
        if !readsImportantUsage, let previous, let previousImportant = previous.availableForImportantUsage {
            // Carry the purgeable amount of the last read forward.
            important = statistics.availableBytes + max(0, previousImportant - previous.available)
        }
        return store(key, CachedCapacity(total: statistics.totalBytes, available: statistics.availableBytes,
                                         availableForImportantUsage: important, updated: clock.wallNow))
    }

    private func refreshNetwork(_ volume: VolumeRecord, key: String, reason: CapacityRefreshReason) async -> CachedCapacity? {
        var state = states[key] ?? VolumeState()
        let now = clock.now
        if state.inFlight { return entries[key] }
        if let wakeTime, now - wakeTime < Self.wakeQuietPeriod { return entries[key] }
        if reason == .periodic, let last = state.lastNetworkRead, now - last < Self.periodicInterval { return entries[key] }
        state.inFlight = true
        state.lastNetworkRead = now
        states[key] = state
        let reader = reader
        let path = volume.mountPoint.path
        let outcome: Result<MountEntry, any Error>
        do {
            outcome = .success(try await queue(for: key).run(timeout: networkQueryTimeout) { try reader.statistics(ofMountPoint: path) })
        } catch {
            outcome = .failure(error)
        }
        var updated = states[key] ?? VolumeState()
        updated.inFlight = false
        switch outcome {
        case .success(let statistics):
            let wasResponding = updated.responsiveness == .responding
            updated.responsiveness = .responding
            updated.backoff = Self.initialProbeBackoff
            updated.nextProbe = nil
            states[key] = updated
            if !wasResponding { hub.publish(.responsivenessChanged(key: key, .responding)) }
            // A server that reports no capacity shows no bar (DEV-002).
            guard statistics.totalBlocks > 0 else { return entries[key] }
            return store(key, CachedCapacity(total: statistics.totalBytes, available: statistics.availableBytes, updated: clock.wallNow))
        case .failure(let error):
            let wasResponding = updated.responsiveness == .responding
            if wasResponding {
                updated.responsiveness = .notResponding(since: clock.wallNow)
                updated.backoff = Self.initialProbeBackoff
            } else {
                updated.backoff = min(updated.backoff * 2, Self.maximumProbeBackoff)
            }
            updated.nextProbe = clock.now + updated.backoff
            states[key] = updated
            if wasResponding { hub.publish(.responsivenessChanged(key: key, updated.responsiveness)) }
            Log.system.info("The server of \(path, privacy: .private) did not answer: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return entries[key]
        }
    }

    /// The current probe back-off of a network volume (tests, diagnostics).
    public func probeBackoff(of volume: VolumeRecord) -> Duration? {
        guard let state = states[volume.cacheKey], state.responsiveness != .responding else { return nil }
        return state.backoff
    }

    @discardableResult
    private func store(_ key: String, _ value: CachedCapacity) -> CachedCapacity {
        let changed = entries[key].map { $0.total != value.total || $0.available != value.available
            || $0.availableForImportantUsage != value.availableForImportantUsage } ?? true
        entries[key] = value
        if changed { hub.publish(.capacityChanged(key: key, value)) }
        scheduleSave()
        return value
    }

    // MARK: Visibility and the periodic refresh

    /// The volumes something visible shows (This Mac tiles, navigation pane rows, the status
    /// bar …). Newly visible volumes are refreshed at once; while the set is not empty they are
    /// refreshed every 60 s, and not-responding servers are probed with back-off. An empty set
    /// stops all timers.
    public func setVisibleVolumes(_ volumes: [VolumeRecord]) async {
        let old = Set(visible.keys)
        visible = Dictionary(volumes.map { ($0.cacheKey, $0) }, uniquingKeysWith: { first, _ in first })
        for volume in volumes where !old.contains(volume.cacheKey) {
            states[volume.cacheKey, default: VolumeState()].lastPeriodic = clock.now
            await refresh(volume, reason: .becameVisible)
        }
        if visible.isEmpty {
            periodicTask?.cancel()
            periodicTask = nil
        } else if periodicTask == nil {
            startPeriodicLoop()
        }
    }

    /// The cache keys of the visible volumes.
    public var visibleVolumeKeys: Set<String> { Set(visible.keys) }

    private func startPeriodicLoop() {
        let clock = clock
        periodicTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = await self?.nextDueDelay() else { return }
                do {
                    try await clock.sleep(for: delay)
                } catch {
                    return
                }
                await self?.runDueRefreshes()
            }
        }
    }

    /// The time until the next refresh or probe is due.
    private func nextDueDelay() -> Duration? {
        guard !visible.isEmpty else { return nil }
        let now = clock.now
        var next: Duration?
        for key in visible.keys {
            let state = states[key] ?? VolumeState()
            let due: Duration
            if case .notResponding = state.responsiveness, let probe = state.nextProbe {
                due = probe
            } else {
                due = (state.lastPeriodic ?? now) + Self.periodicInterval
            }
            next = next.map { min($0, due) } ?? due
        }
        guard let next else { return nil }
        return max(.zero, next - now)
    }

    private func runDueRefreshes() async {
        let now = clock.now
        for (key, volume) in visible {
            var state = states[key] ?? VolumeState()
            if case .notResponding = state.responsiveness, let probe = state.nextProbe {
                guard now >= probe else { continue }
                state.lastNetworkRead = nil
                states[key] = state
                await refresh(volume, reason: .periodic)
                continue
            }
            let due = (state.lastPeriodic ?? now) + Self.periodicInterval
            guard now >= due else { continue }
            state.lastPeriodic = now
            states[key] = state
            await refresh(volume, reason: .periodic)
        }
    }

    // MARK: Persistence

    private func scheduleSave() {
        guard fileURL != nil, saveTask == nil else { return }
        let delay = saveDelay
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            await self?.flush()
        }
    }

    /// Writes the cache file now (also called at quit) and returns when it is written.
    public func flush() async {
        await ensureLoaded()
        saveTask?.cancel()
        saveTask = nil
        guard let fileURL else { return }
        let kept = entries.sorted { $0.value.updated > $1.value.updated }.prefix(Self.maximumEntries)
        let contents = FileContents(version: 1, volumes: Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) }))
        // The serial queue keeps the writes in call order, so a later flush never loses to an earlier one.
        await fileQueue.perform { Self.write(contents, to: fileURL) }
    }

    private static func write(_ contents: FileContents, to fileURL: URL) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(contents)
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Log.system.error("Writing the capacity cache failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    private static func load(_ url: URL) -> [String: CachedCapacity] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let contents = try? decoder.decode(FileContents.self, from: data), contents.version == 1 else {
            Log.system.info("The capacity cache at \(url.path, privacy: .private) was unreadable and is rebuilt")
            return [:]
        }
        return contents.volumes
    }
}
