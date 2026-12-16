import AppKit
import ExplorerCore
import Foundation
import Synchronization

/// A volume notification of the system (NSWorkspace).
public enum VolumeNotification: Sendable, Hashable {
    /// `NSWorkspace.didMountNotification`.
    case didMount(URL)
    /// `NSWorkspace.willUnmountNotification`.
    case willUnmount(URL)
    /// `NSWorkspace.didUnmountNotification`.
    case didUnmount(URL)
    /// `NSWorkspace.didRenameVolumeNotification` (old and new mount point).
    case didRename(from: URL?, to: URL)
    /// `NSWorkspace.didWakeNotification`.
    case didWake
    /// `NSWorkspace.sessionDidBecomeActiveNotification`.
    case sessionDidBecomeActive
}

/// A source of volume notifications. Production: ``WorkspaceVolumeNotificationSource``; tests
/// inject a controllable source.
public protocol VolumeNotificationSource: Sendable {
    /// The notifications from now on; the stream ends when the consumer cancels.
    func notifications() -> AsyncStream<VolumeNotification>
}

/// `NSWorkspace.shared.notificationCenter` volume notifications.
///
/// The observer blocks are built here, outside any actor, as `@Sendable` closures: NSWorkspace
/// posts on the main thread, and a main-actor-isolated closure would trap in Swift 6 when it is
/// called from elsewhere.
public final class WorkspaceVolumeNotificationSource: VolumeNotificationSource {
    public init() {}

    public func notifications() -> AsyncStream<VolumeNotification> {
        let (stream, continuation) = AsyncStream.makeStream(of: VolumeNotification.self, bufferingPolicy: .bufferingNewest(256))
        let center = NSWorkspace.shared.notificationCenter
        let observers = ObserverBag(center: center)
        func observe(_ name: Notification.Name, _ map: @escaping @Sendable (Notification) -> VolumeNotification?) {
            observers.add(center.addObserver(forName: name, object: nil, queue: nil) { @Sendable notification in
                if let event = map(notification) { continuation.yield(event) }
            })
        }
        observe(NSWorkspace.didMountNotification) { note in
            (note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL).map { .didMount($0) }
        }
        observe(NSWorkspace.willUnmountNotification) { note in
            (note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL).map { .willUnmount($0) }
        }
        observe(NSWorkspace.didUnmountNotification) { note in
            (note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL).map { .didUnmount($0) }
        }
        observe(NSWorkspace.didRenameVolumeNotification) { note in
            guard let new = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return nil }
            return .didRename(from: note.userInfo?[NSWorkspace.oldVolumeURLUserInfoKey] as? URL, to: new)
        }
        observe(NSWorkspace.didWakeNotification) { _ in .didWake }
        observe(NSWorkspace.sessionDidBecomeActiveNotification) { _ in .sessionDidBecomeActive }
        continuation.onTermination = { _ in observers.removeAll() }
        return stream
    }
}

/// Holds notification observers until the stream ends.
final class ObserverBag: @unchecked Sendable {
    // @unchecked: the observer tokens are opaque, non-Sendable objects; they are only appended
    // and removed while `lock` is held, and NotificationCenter itself is thread-safe.
    private let center: NotificationCenter
    private let lock = NSLock()
    private var tokens: [any NSObjectProtocol] = []

    init(center: NotificationCenter) {
        self.center = center
    }

    func add(_ token: any NSObjectProtocol) {
        lock.withLock { tokens.append(token) }
    }

    func removeAll() {
        lock.withLock {
            for token in tokens { center.removeObserver(token) }
            tokens.removeAll()
        }
    }
}

/// A user of volumes inside MacExplorer that must let go of a volume before it is unmounted:
/// directory watchers, thumbnail and Quick Look requests, preview providers, archive readers,
/// Git processes, searches and trash scans (6.8.20 rule 3, DEVICES-G10).
public protocol VolumeUser: Sendable {
    /// Closes every handle on `volume` (cancel work, close descriptors, navigate away).
    func releaseVolume(_ volume: VolumeRecord) async
}

/// The registration of a ``VolumeUser``.
public struct VolumeUserToken: Hashable, Sendable {
    let id: UUID
}

/// A volume event for the app (DEV-007, NAV-153, DEVICES-G8, DEVICES-G9).
public enum VolumeEvent: Sendable, Hashable {
    /// The list of volumes changed (mount, unmount, rename, disk appeared or changed, details
    /// completed in the background).
    case volumesChanged(VolumeList)
    /// A volume was mounted.
    case mounted(VolumeRecord)
    /// A volume is about to be unmounted; MacExplorer released it already.
    case willUnmount(VolumeRecord)
    /// A volume was unmounted (tabs on it navigate to This Mac).
    case unmounted(VolumeRecord)
    /// A volume was renamed (its mount point may have changed).
    case renamed(VolumeRecord, oldMountPoint: URL?)
    /// The Mac woke from sleep (network I/O waits 10 s, VIEWS-G260).
    case didWake
    /// The user session became active again.
    case sessionDidBecomeActive
}

/// Tracks mounts, unmounts, renames and disk changes and keeps the volume list current
/// (DEV-007, PANE-007, VIEWS-G260).
///
/// It owns the `NSWorkspace` volume notifications and the DiskArbitration events, publishes
/// ``VolumeEvent``s to any number of subscribers, and on `willUnmount` or before an eject that
/// MacExplorer starts asks every registered ``VolumeUser`` to release the volume, waiting at
/// most ``releaseTimeout``.
public actor VolumeMonitor: VolumeReleasing {
    /// The longest wait for volume users to release a volume.
    public static let releaseTimeout: Duration = .seconds(2)

    private let service: VolumeService
    private let notificationSource: any VolumeNotificationSource
    private let diskArbitration: (any DiskArbitrationProviding)?
    private let debounce: Duration
    private let hub = DeviceEventHub<VolumeEvent>()
    private var options: VolumeListingOptions
    private var list = VolumeList()
    private var users: [UUID: any VolumeUser] = [:]
    private var tasks: [Task<Void, Never>] = []
    private var refreshTask: Task<Void, Never>?
    private var isStarted = false
    private var lastWake: ContinuousClock.Instant?

    /// - Parameters:
    ///   - service: The volume service that builds the list.
    ///   - notificationSource: NSWorkspace notifications (injectable).
    ///   - diskArbitration: The DiskArbitration session for appear/disappear/change events.
    ///   - options: The listing options (`navigation.thisMac.showAllVolumes`, `view.hideEmptyDrives`).
    ///   - debounce: The coalescing delay of DiskArbitration bursts.
    public init(
        service: VolumeService, notificationSource: any VolumeNotificationSource, diskArbitration: (any DiskArbitrationProviding)?,
        options: VolumeListingOptions = VolumeListingOptions(), debounce: Duration = .milliseconds(100)
    ) {
        self.service = service
        self.notificationSource = notificationSource
        self.diskArbitration = diskArbitration
        self.options = options
        self.debounce = debounce
    }

    /// The events from now on.
    public nonisolated func events() -> AsyncStream<VolumeEvent> { hub.subscribe() }

    /// The current list (empty before ``start()``).
    public var currentList: VolumeList { list }

    /// When the Mac last woke (network I/O waits 10 s after it).
    public var lastWakeTime: ContinuousClock.Instant? { lastWake }

    /// Loads the list and starts observing. Calling it again has no effect.
    @discardableResult
    public func start() async -> VolumeList {
        guard !isStarted else { return list }
        isStarted = true
        // Subscribe before the first listing: changes during it (a mount, details completed in
        // the background) are buffered and handled afterwards instead of being lost.
        let notifications = notificationSource.notifications()
        let diskEvents = diskArbitration?.events()
        let changes = service.changes()
        list = await service.volumes(options: options)
        tasks.append(Task { [weak self] in
            for await notification in notifications {
                await self?.handle(notification)
            }
        })
        if let diskEvents {
            tasks.append(Task { [weak self] in
                for await _ in diskEvents {
                    await self?.scheduleRefresh()
                }
            })
        }
        tasks.append(Task { [weak self] in
            for await _ in changes {
                await self?.scheduleRefresh()
            }
        })
        hub.publish(.volumesChanged(list))
        return list
    }

    /// Stops observing and ends every event stream.
    public func stop() {
        for task in tasks { task.cancel() }
        tasks.removeAll()
        refreshTask?.cancel()
        refreshTask = nil
        isStarted = false
        hub.finish()
    }

    /// Changes the listing options and reloads the list.
    public func setOptions(_ options: VolumeListingOptions) async {
        guard options != self.options else { return }
        self.options = options
        await refresh()
    }

    /// Reloads the list now and publishes it when it changed.
    @discardableResult
    public func refresh() async -> VolumeList {
        let new = await service.volumes(options: options)
        if new != list {
            list = new
            hub.publish(.volumesChanged(new))
        }
        return new
    }

    private func scheduleRefresh() {
        refreshTask?.cancel()
        let delay = debounce
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    // MARK: Volume users

    /// Registers a volume user.
    public func register(_ user: any VolumeUser) -> VolumeUserToken {
        let token = VolumeUserToken(id: UUID())
        users[token.id] = user
        return token
    }

    /// Removes a volume user.
    public func unregister(_ token: VolumeUserToken) {
        users.removeValue(forKey: token.id)
    }

    /// The number of registered volume users.
    public var userCount: Int { users.count }

    public func releaseVolumes(_ volumes: [VolumeRecord]) async {
        let registered = Array(users.values)
        guard !registered.isEmpty, !volumes.isEmpty else { return }
        // A continuation race, not a task group: a group would wait for users that ignore the
        // cancellation at the timeout, so a hanging user would block the eject without end.
        _ = try? await IntegrationSupport.withTimeout(Self.releaseTimeout) {
            await withTaskGroup(of: Void.self) { group in
                for user in registered {
                    for volume in volumes {
                        group.addTask { await user.releaseVolume(volume) }
                    }
                }
            }
        }
    }

    // MARK: Notifications

    private func handle(_ notification: VolumeNotification) async {
        switch notification {
        case .didMount(let url):
            await service.invalidate(mountPoint: url)
            let new = await refresh()
            var record = new.volume(mountedAt: url)
            if record == nil { record = await service.volume(mountedAt: url) }
            if let record { hub.publish(.mounted(record)) }
        case .willUnmount(let url):
            let record = list.volume(mountedAt: url)
            let target: VolumeRecord? = if let record { record } else { await service.volume(mountedAt: url) }
            if let target {
                await releaseVolumes([target])
                hub.publish(.willUnmount(target))
            }
        case .didUnmount(let url):
            let old = list.volume(mountedAt: url)
            await service.invalidate(mountPoint: url)
            await refresh()
            if let old { hub.publish(.unmounted(old)) }
        case .didRename(let from, let to):
            if let from { await service.invalidate(mountPoint: from) }
            await service.invalidate(mountPoint: to)
            let new = await refresh()
            if let record = new.volume(mountedAt: to) { hub.publish(.renamed(record, oldMountPoint: from)) }
        case .didWake:
            lastWake = ContinuousClock().now
            hub.publish(.didWake)
            scheduleRefresh()
        case .sessionDidBecomeActive:
            hub.publish(.sessionDidBecomeActive)
            scheduleRefresh()
        }
    }
}
