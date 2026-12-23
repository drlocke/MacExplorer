import ExplorerCore
import Foundation
import Synchronization

/// Runs blocking file-system calls off the cooperative pool (plan §4.4, VIEWS-G274).
///
/// Every blocking system call of this package (`getattrlistbulk`, `stat`, `getxattr`, `readdir`,
/// `open`, bookmark resolution) runs on a private serial dispatch queue. Private serial queues
/// overcommit, so a saturated global pool cannot delay them (INSIGHTS: global queues do not
/// overcommit). Queues are grouped by ``Lane`` and by volume, so a hung network server never
/// blocks the listing of a local folder; each group has a small number of serial queues that
/// are used round-robin.
///
/// Work runs with the dataless-file policy of the request (default
/// ``DatalessIOPolicy/doNotMaterialize``): an access that would download a cloud-only file fails
/// with `EDEADLK` instead (VIEWS-G274). The policy is thread state and is set and restored
/// around every block with Core's `withIOPolicy(_:_:)`.
///
/// Automount maps (`autofs`: `auto_home` on `/System/Volumes/Data/home` behind the `/home`
/// link, `/Network/Servers`, `/net`) get groups of their own, like network volumes: on Macs
/// bound to a directory service, `open()` of such a map (or a lookup of one of its triggers)
/// can block for good while `automountd` waits for the server, and such a call must never take
/// one of the startup volume's queues (it would stall every later listing there). The map
/// roots come from the kernel's mount table (`getfsstat` with `MNT_NOWAIT`, which never
/// contacts a server; ``AutomountMaps``), so choosing a queue needs no I/O on the path itself.
public final class IOScheduler: Sendable {
    /// The kind of work; each lane has its own queues and quality of service.
    public enum Lane: String, Sendable, Hashable, CaseIterable {
        /// Directory enumeration for views and the crawler.
        case listing
        /// Listings of cloud-only folders the user opened (DEV-067): the provider may take long to
        /// answer, so they never occupy a queue of ``listing``.
        case cloudListing
        /// Single-item reads: stat, extended attributes, T2 details, link resolution.
        case metadata
        /// Folder size walks (low priority, VIEW-029, PANE-135).
        case sizes
        /// Disk space analysis and duplicate search (user-started, long; own queues so folder
        /// sizes keep working meanwhile, DEV-206, DEV-208).
        case analysis
        /// Watcher bookkeeping: opening descriptors, re-stat of changed paths.
        case watching
        /// Trash scans.
        case trash
        /// Archive reading and extraction.
        case archives

        var qos: DispatchQoS {
            switch self {
            case .listing, .cloudListing, .metadata, .watching: .userInitiated
            case .trash, .archives, .analysis: .utility
            case .sizes: .utility
            }
        }

        /// Serial queues per volume: local volumes allow some parallelism, network servers less.
        func width(isNetworkVolume: Bool) -> Int {
            switch self {
            case .listing, .cloudListing, .metadata: isNetworkVolume ? 2 : 4
            case .analysis: isNetworkVolume ? 1 : 4
            case .sizes: isNetworkVolume ? 1 : 2
            case .watching, .trash, .archives: isNetworkVolume ? 1 : 2
            }
        }
    }

    private struct Key: Hashable {
        let lane: Lane
        let volume: String
    }

    private struct Group {
        var queues: [DispatchQueue]
        var next = 0
    }

    /// The scheduler shared by the production services.
    public static let shared = IOScheduler()

    private let groups = Mutex<[Key: Group]>([:])
    private let labelPrefix: String
    /// The automount maps whose paths get their own queues.
    let automountMaps: AutomountMaps

    /// Creates a scheduler; `labelPrefix` names its dispatch queues in diagnostics, and
    /// `automountMaps` tells which paths belong to automount maps (tests inject their own).
    public init(labelPrefix: String = "de.macexplorer.fs", automountMaps: AutomountMaps = .system) {
        self.labelPrefix = labelPrefix
        self.automountMaps = automountMaps
    }

    /// Runs `body` on a queue of `lane` for the volume of `url` with the dataless policy
    /// `policy`, and returns its result. Throws `CancellationError` when the task is already
    /// cancelled before the work starts.
    public func run<T: Sendable>(
        _ lane: Lane, for url: URL? = nil, policy: DatalessIOPolicy = .doNotMaterialize,
        _ body: @escaping @Sendable () throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        let queue = queue(lane, for: url)
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
            queue.async {
                continuation.resume(with: Result { try withIOPolicy(policy) { try body() } })
            }
        }
    }

    /// Schedules `body` on a queue of `lane` without waiting (streams and watchers).
    public func perform(_ lane: Lane, for url: URL? = nil, policy: DatalessIOPolicy = .doNotMaterialize,
                        _ body: @escaping @Sendable () -> Void) {
        queue(lane, for: url).async {
            withIOPolicy(policy) { body() }
        }
    }

    /// The serial queue the next piece of work of `lane` for `url` runs on.
    func queue(_ lane: Lane, for url: URL?) -> DispatchQueue {
        let volume = volumeKey(for: url?.path(percentEncoded: false) ?? "/")
        // Automount maps get the narrow widths of network servers.
        let isNetwork = Self.isAutomountKey(volume)
        let key = Key(lane: lane, volume: volume)
        return groups.withLock { groups in
            var group = groups[key] ?? Group(queues: [])
            let width = lane.width(isNetworkVolume: isNetwork)
            if group.queues.count < width {
                let index = group.queues.count
                let suffix = volume == "/" ? "" : Self.isAutomountKey(volume) ? ".automount" : ".volume"
                let queue = DispatchQueue(label: "\(labelPrefix).\(lane.rawValue).\(index)\(suffix)", qos: lane.qos)
                group.queues.append(queue)
                groups[key] = group
                return queue
            }
            let queue = group.queues[group.next % group.queues.count]
            group.next = (group.next + 1) % group.queues.count
            groups[key] = group
            return queue
        }
    }

    /// The grouping key of `path`: the automount map it lies in, `/Volumes/<name>` for mounted
    /// volumes, `/` for everything else on the startup volume.
    func volumeKey(for path: String) -> String {
        Self.volumeKey(for: path, automountMaps: automountMaps)
    }

    /// The grouping key of a path without any I/O: `automount:<mount point>` for paths at or
    /// below an automount map (also through its startup-volume alias, `/home` for
    /// `/System/Volumes/Data/home`), `/Volumes/<name>` for mounted volumes, `/` for everything
    /// on the startup volume.
    static func volumeKey(for path: String, automountMaps: AutomountMaps = .none) -> String {
        if let mountPoint = automountMaps.mountPoint(containing: path) { return automountKeyPrefix + mountPoint }
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        if components.count >= 2, components[0] == "Volumes" { return "/Volumes/" + components[1] }
        return "/"
    }

    static let automountKeyPrefix = "automount:"

    static func isAutomountKey(_ key: String) -> Bool { key.hasPrefix(automountKeyPrefix) }
}

/// The automount maps of the Mac (`autofs` mounts such as `auto_home` on
/// `/System/Volumes/Data/home`, reached through the `/home` link): reading a map root, or
/// looking up a trigger inside it, asks `automountd`, which can block for good on Macs bound to
/// a directory service that does not answer. MacExplorer never lets such a call take a shared
/// queue (``IOScheduler``) and never enumerates a map root just to probe or count it
/// (``FolderItemCounter``).
public struct AutomountMaps: Sendable {
    /// The file system type of automount maps and their unmounted triggers.
    public static let fileSystemType = "autofs"

    private let provider: @Sendable () -> [String]

    /// Maps mounted at fixed mount points (tests).
    public init(mountPoints: [String]) {
        let normalized = mountPoints.map(Location.normalizedPath)
        provider = { normalized }
    }

    /// Maps whose mount points a provider returns; it is asked on every use.
    public init(provider: @escaping @Sendable () -> [String]) {
        self.provider = provider
    }

    /// The automount maps of the running system, from the kernel's mount table (`getfsstat`
    /// with `MNT_NOWAIT`, refreshed at most every 2 s).
    public static let system = AutomountMaps(provider: { SystemMountTable.shared.automountMountPoints() })

    /// No automount maps.
    public static let none = AutomountMaps(mountPoints: [])

    /// The mount points of the maps.
    public var mountPoints: [String] { provider().map(Location.normalizedPath) }

    /// Whether `path` is the root of a map, directly or through its startup-volume alias
    /// (listing it asks `automountd`).
    public func isMapRoot(_ path: String) -> Bool {
        let normalized = Location.normalizedPath(path)
        return Self.entries(mountPoints).contains { $0.prefix == normalized }
    }

    /// The mount point of the map that `path` lies in (at its root or below), `nil` outside every
    /// map. String comparison only, no I/O.
    public func mountPoint(containing path: String) -> String? {
        let normalized = Location.normalizedPath(path)
        return Self.entries(mountPoints)
            .filter { entry in normalized == entry.prefix || Location.path(normalized, isInside: entry.prefix) }
            .max { $0.prefix.count < $1.prefix.count }?.mountPoint
    }

    /// Every path prefix that reaches a map: the mount point itself and, for a map on the Data
    /// volume, the same path on the startup volume (`/home` for `/System/Volumes/Data/home`).
    static func entries(_ mountPoints: [String]) -> [(prefix: String, mountPoint: String)] {
        let dataVolume = "/System/Volumes/Data"
        var entries: [(prefix: String, mountPoint: String)] = []
        for mountPoint in mountPoints where mountPoint != "/" {
            entries.append((mountPoint, mountPoint))
            if Location.path(mountPoint, isInside: dataVolume), mountPoint != dataVolume {
                entries.append((String(mountPoint.dropFirst(dataVolume.count)), mountPoint))
            }
        }
        return entries
    }
}

/// The kernel's mount table, read with `getfsstat(MNT_NOWAIT)` (never contacts a server) and
/// kept for 2 s.
final class SystemMountTable: Sendable {
    static let shared = SystemMountTable()

    private struct Cache {
        var mountPoints: [String] = []
        var readAt: ContinuousClock.Instant?
    }

    private let cache = Mutex(Cache())
    private static let lifetime: Duration = .seconds(2)

    /// The mount points of the `autofs` volumes.
    func automountMountPoints() -> [String] {
        let now = ContinuousClock.now
        if let cached = cache.withLock({ cache -> [String]? in
            guard let readAt = cache.readAt, now - readAt < Self.lifetime else { return nil }
            return cache.mountPoints
        }) {
            return cached
        }
        let roots = VolumeClassifier.mountedVolumes().filter { $0.fileSystemType == AutomountMaps.fileSystemType }.map(\.mountPoint)
        cache.withLock { cache in
            cache.mountPoints = roots
            cache.readAt = now
        }
        return roots
    }
}

/// Detects blocking calls from the main thread (VIEWS-G275: "Debug builds trap on any call from
/// the main thread").
///
/// The synchronous, blocking entry points of this package call ``check(_:)``. On the main
/// thread the handler runs: in Debug builds it stops in the debugger (`assertionFailure`), in
/// Release builds it logs a fault. Tests install their own handler for the current task with
/// `BlockingCallGuard.$handler.withValue { … }`, which is safe in parallel tests.
public enum BlockingCallGuard {
    /// A handler for violations; receives the name of the blocking function.
    public typealias Handler = @Sendable (String) -> Void

    /// The handler of the current task (tests); `nil` uses the default handler.
    @TaskLocal public static var handler: Handler?

    /// Reports a blocking call from the main thread.
    public static func check(_ function: StaticString = #function) {
        guard Thread.isMainThread else { return }
        let name = "\(function)"
        if let handler {
            handler(name)
            return
        }
        Log.fs.fault("Blocking file-system call \(name, privacy: .public) on the main thread")
        #if DEBUG
        assertionFailure("Blocking file-system call \(name) on the main thread (VIEWS-G275)")
        #endif
    }
}
