import ExplorerCore
import ExplorerSystem
import Foundation
import Observation

/// The capacities of the volumes for capacity bars, the status bar, the navigation pane and the
/// volume info tips (DEV-002, VIEW-172, VIEWS-G261), and whether network servers respond
/// (DEV-052, VIEWS-G264).
///
/// Values come from ExplorerSystem's `VolumeCapacityCache` (``AppServices/capacityCache``,
/// persisted, never read on the main actor), else from the volume list. What the views show is
/// registered with ``setVisibleVolumes(_:for:)`` per consumer: visible volumes are refreshed at
/// once and every 60 s while anything shows them, never while hidden. Mounts, renames, finished
/// operations, ⌘R and the app becoming active refresh too; wake from sleep delays network reads.
///
/// Every refreshed value also goes into the mounted volume's record in ``AppModel/volumes``
/// (``AppModel/applyCapacity(_:forKey:)``), which the capacity bars, the status bar, the details
/// pane and Properties read: without that they kept the values of the last volume listing
/// (launch or the last mount) however much was deleted meanwhile.
@Observable
public final class VolumeCapacities {
    /// The cached values by `VolumeRecord.cacheKey`.
    public private(set) var values: [String: CachedCapacity] = [:]
    /// Network volumes whose server stopped responding, by cache key, with the time.
    public private(set) var notResponding: [String: Date] = [:]

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private let cache: VolumeCapacityCache?
    @ObservationIgnored private var consumers: [String: [VolumeRecord]] = [:]
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var modelToken: ObserverToken?
    @ObservationIgnored private let observers = ObserverList<Void>()

    init(app: AppModel, cache: VolumeCapacityCache?) {
        self.app = app
        self.cache = cache
    }

    /// Starts following the cache and the volume events (the app model calls it once).
    func start() {
        guard let cache, eventTask == nil else { return }
        let events = cache.events()
        eventTask = Task { [weak self] in
            let initial = await cache.allCapacities
            self?.merge(initial)
            for await event in events {
                self?.handle(event)
            }
        }
        modelToken = app?.addObserver { [weak self] event in
            switch event {
            case .volume(let volumeEvent): self?.handle(volumeEvent)
            case .didBecomeActive: self?.refreshVisibleVolumes(reason: .becameVisible)
            default: break
            }
        }
    }

    /// Stops following (tear-down).
    func stop() {
        eventTask?.cancel()
        eventTask = nil
        modelToken?.cancel()
        modelToken = nil
    }

    // MARK: Reading (no I/O)

    /// The capacity of a volume: the cached value, else the value of the volume list.
    public func capacity(of volume: VolumeRecord) -> VolumeCapacity? {
        values[volume.cacheKey]?.capacity ?? volume.capacity
    }

    /// The cached value with its time, when the cache has one.
    public func cachedCapacity(of volume: VolumeRecord) -> CachedCapacity? {
        values[volume.cacheKey]
    }

    /// "Updated 7 minutes ago" / „Vor 7 Minuten aktualisiert“ for values older than five
    /// minutes (VIEW-172), `nil` for fresh values and values without a time.
    public func updatedText(of volume: VolumeRecord, now: Date? = nil) -> String? {
        values[volume.cacheKey]?.updatedText(now: now ?? app?.scheduler.date ?? Date())
    }

    /// The last value cached for a network share that is not mounted now (an offline mapped
    /// drive or network location in This Mac, D-71, DEV-001): the newest entry whose volume was
    /// mounted from the share's server and path (`//user@host/share` of `smbfs`, `afpfs`,
    /// `nfs`, `webdav`), `nil` when the share was never measured.
    public func cachedCapacity(ofShare url: URL) -> CachedCapacity? {
        guard let wanted = Self.shareKey(host: url.host(percentEncoded: false), path: url.path(percentEncoded: false)) else { return nil }
        return values.filter { Self.shareKey(ofCacheKey: $0.key) == wanted }.values.max { $0.updated < $1.updated }
    }

    /// "Updated 7 minutes ago" for the cached value of an offline share (VIEW-172).
    public func updatedText(ofShare url: URL, now: Date? = nil) -> String? {
        cachedCapacity(ofShare: url)?.updatedText(now: now ?? app?.scheduler.date ?? Date())
    }

    /// Observes the arrival of the persisted values at launch (This Mac then shows the offline
    /// shares' last capacities) and every refresh that changed a volume's numbers.
    public func addObserver(_ handler: @escaping () -> Void) -> ObserverToken {
        observers.add { handler() }
    }

    /// `host/share path` in lower case, the comparable part of a share URL or mount source.
    nonisolated static func shareKey(host: String?, path: String) -> String? {
        guard let host, !host.isEmpty else { return nil }
        let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return (host + "/" + trimmed).lowercased()
    }

    /// The share of a cache key `<mounted from>|<file system>` of a network volume without a
    /// UUID (`//alex@nas.local/Share%20Name|smbfs`, `nas.local:/export|nfs`); `nil` otherwise.
    nonisolated static func shareKey(ofCacheKey key: String) -> String? {
        guard let separator = key.lastIndex(of: "|") else { return nil }
        let source = String(key[..<separator])
        if source.hasPrefix("//") {
            var rest = source.dropFirst(2)
            if let slash = rest.firstIndex(of: "/"), let at = rest[..<slash].lastIndex(of: "@") {
                rest = rest[rest.index(after: at)...]
            } else if rest.firstIndex(of: "/") == nil, let at = rest.lastIndex(of: "@") {
                rest = rest[rest.index(after: at)...]
            }
            let slash = rest.firstIndex(of: "/") ?? rest.endIndex
            let host = String(rest[..<slash])
            let path = String(rest[slash...]).removingPercentEncoding ?? String(rest[slash...])
            return shareKey(host: host.removingPercentEncoding ?? host, path: path)
        }
        if let colon = source.firstIndex(of: ":"), source[source.index(after: colon)...].hasPrefix("/") {
            return shareKey(host: String(source[..<colon]), path: String(source[source.index(after: colon)...]))
        }
        return nil
    }

    /// Whether the server of a network volume responds (DEV-052).
    public func isResponding(_ volume: VolumeRecord) -> Bool {
        notResponding[volume.cacheKey] == nil
    }

    /// "The server “host” isn't responding." for a volume whose server stopped responding.
    public func notRespondingMessage(of volume: VolumeRecord) -> String? {
        guard !isResponding(volume) else { return nil }
        return ServerResponsiveness.message(host: volume.serverHost ?? volume.name)
    }

    // MARK: Refreshing

    /// The volumes a consumer shows ("windows": every mounted volume while a browser window is
    /// visible, ``AppModel/updateVisibleVolumes()``); an empty list removes the consumer. The
    /// union of all consumers is refreshed while shown.
    public func setVisibleVolumes(_ volumes: [VolumeRecord], for consumer: String) {
        let old = consumers[consumer] ?? []
        if volumes.isEmpty { consumers[consumer] = nil } else { consumers[consumer] = volumes }
        guard let cache, old.map(\.cacheKey) != volumes.map(\.cacheKey) else { return }
        var seen = Set<String>()
        let union = consumers.values.flatMap { $0 }.filter { seen.insert($0.cacheKey).inserted }
        Task { await cache.setVisibleVolumes(union) }
    }

    /// Refreshes one volume (⌘R, a finished operation).
    public func refresh(_ volume: VolumeRecord, reason: CapacityRefreshReason) {
        guard let cache else { return }
        Task { [weak self] in
            let signpost = ModelSignposts.begin(.volumeCapacityRefresh, "\(reason)")
            let value = await cache.refresh(volume, reason: reason)
            ModelSignposts.end(signpost, value == nil ? "unchanged" : "updated")
            if let value { self?.store(value, forKey: volume.cacheKey) }
        }
    }

    /// Refreshes every volume a consumer shows (the app became active: something may have
    /// changed the disks while another app was in front).
    func refreshVisibleVolumes(reason: CapacityRefreshReason) {
        var seen = Set<String>()
        for volume in consumers.values.flatMap({ $0 }) where seen.insert(volume.cacheKey).inserted {
            refresh(volume, reason: reason)
        }
    }

    /// Reads the capacity of a volume now and returns the volume with it (Properties opens with
    /// current values, DEV-002); the volume as it is when the value cannot be read.
    public func refreshed(_ volume: VolumeRecord) async -> VolumeRecord {
        guard let cache, let value = await cache.refresh(volume, reason: .becameVisible) else { return volume }
        store(value, forKey: volume.cacheKey)
        var record = volume
        record.capacity = value.capacity
        return record
    }

    /// The volume list with the cached values filled in (DEV-002, D-71): a volume the listing
    /// has no capacity for gets the cached one; a listed capacity without the important-usage
    /// figure (the mount table has none) keeps the purgeable amount of the cache, the way the
    /// cache carries it forward between two important-usage reads.
    func overlay(_ list: VolumeList) -> VolumeList {
        var list = list
        list.volumes = list.volumes.map { Self.overlay($0, with: values[$0.cacheKey]) }
        return list
    }

    nonisolated static func overlay(_ record: VolumeRecord, with cached: CachedCapacity?) -> VolumeRecord {
        guard let cached else { return record }
        var record = record
        guard let listed = record.capacity else {
            record.capacity = cached.capacity
            return record
        }
        if listed.availableForImportantUsage == nil, let purgeable = cached.capacity.purgeable {
            record.capacity?.availableForImportantUsage = listed.available + purgeable
        }
        return record
    }

    /// Refreshes the volume that contains a folder (after an operation wrote into it).
    public func refreshVolume(containing folder: URL, reason: CapacityRefreshReason = .operationFinished) {
        guard let volume = app?.volumes.volume(containing: folder) else { return }
        refresh(volume, reason: reason)
    }

    /// Writes the cache file now (quit).
    public func flush() async {
        await cache?.flush()
    }

    private func handle(_ event: VolumeEvent) {
        guard let cache else { return }
        switch event {
        case .mounted(let record):
            refresh(record, reason: .mounted)
        case .renamed(let record, _):
            refresh(record, reason: .renamed)
        case .didWake:
            Task { await cache.noteWake() }
        case .willUnmount, .unmounted, .volumesChanged, .sessionDidBecomeActive:
            break
        }
    }

    private func handle(_ event: CapacityEvent) {
        switch event {
        case .capacityChanged(let key, let value):
            store(value, forKey: key)
        case .responsivenessChanged(let key, let state):
            switch state {
            case .responding: notResponding[key] = nil
            case .notResponding(let since): notResponding[key] = since
            }
        }
    }

    private func merge(_ loaded: [String: CachedCapacity]) {
        var changed = false
        for (key, value) in loaded where values[key].map({ $0.updated < value.updated }) ?? true {
            values[key] = value
            changed = true
        }
        guard changed else { return }
        app?.overlayCachedCapacities()
        observers.send(())
    }

    /// Keeps a refreshed value and hands it to the mounted volume's record; observers hear of it
    /// when the numbers changed (This Mac rebuilds its tiles).
    private func store(_ value: CachedCapacity, forKey key: String) {
        let changed = values[key]?.capacity != value.capacity
        if values[key] != value { values[key] = value }
        guard changed else { return }
        app?.applyCapacity(value.capacity, forKey: key)
        observers.send(())
    }
}
