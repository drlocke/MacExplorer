import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation

// The app-wide background services the composition root starts after the session restore:
// the reconnection of mapped network drives (DEV-045) and the release of volumes before an
// eject (DEVICES-G10, DEV-014). The name index (SRCH-106) is the app model's own `NameIndexController`.

// MARK: - Mapped network drives (DEV-045)

/// Reconnects the mapped drives with "Reconnect at login" at launch, when the network becomes
/// available and after wake, through ExplorerSystem's `NetworkReconnector` (silent mounts,
/// Keychain credentials, one aggregated notification when some could not be reconnected). A
/// successful reconnection is recorded in the store (the last mount point shown for
/// disconnected drives).
@MainActor // explicit: the isolated deinit needs it in optimized (whole-module) builds
final class NetworkReconnection {
    private let reconnector: NetworkReconnector
    private let store: NetworkLocationStore
    private let mountedShares: NetworkMounter.MountedSharesProvider
    private var reportsTask: Task<Void, Never>?
    private var isObserving = false

    /// The rounds finished so far (tests, the log).
    private(set) var reports: [ReconnectReport] = []

    /// - Parameters:
    ///   - mounter: mounts the shares (the live services' mounter).
    ///   - passwords: the saved passwords of the servers.
    ///   - store: the mapped drives.
    ///   - mountedShares: the shares mounted now.
    ///   - notifiesFailures: `general.notifications.networkDrivesNotReconnected`.
    ///   - notifier: posts the failure notification (`nil` = none).
    ///   - clock: the attempt spacing and the wake delay (tests use a manual clock).
    init(mounter: NetworkMounter, passwords: ServerPasswords? = nil, store: NetworkLocationStore, mountedShares: @escaping NetworkMounter.MountedSharesProvider,
         notifiesFailures: @escaping NetworkReconnector.NotificationSetting, notifier: (any DeviceNotificationPosting)?,
         clock: any MonitoringClock = SystemMonitoringClock()) {
        self.store = store
        self.mountedShares = mountedShares
        let mappings: NetworkReconnector.MappingsProvider = { [store] in
            store.mappingsToReconnect.map(NetworkReconnection.mapping(of:))
        }
        reconnector = NetworkReconnector(mounter: mounter, passwords: passwords, mountedShares: mountedShares, mappings: mappings,
                                         notifiesFailures: notifiesFailures, notifier: notifier, clock: clock)
    }

    isolated deinit {
        reportsTask?.cancel()
    }

    /// The reconnector's mapping of a stored drive.
    nonisolated static func mapping(of drive: NetworkLocationStore.MappedDrive) -> NetworkMapping {
        NetworkMapping(id: drive.id, url: drive.url, label: drive.label, reconnectAtLogin: drive.reconnectAtLogin,
                       usesDifferentCredentials: drive.useDifferentCredentials)
    }

    /// Starts following the rounds and listens to `triggers`; runs the launch round.
    @discardableResult
    func start(triggers: (any ReconnectTriggerSource)?) -> Task<ReconnectReport, Never> {
        if reportsTask == nil {
            let stream = reconnector.reports()
            reportsTask = Task { [weak self] in
                for await report in stream {
                    await self?.record(report)
                }
            }
        }
        let reconnector = reconnector
        if let triggers, !isObserving {
            isObserving = true
            Task { await reconnector.observe(triggers) }
        }
        return Task { await reconnector.reconnect(trigger: .launch) }
    }

    /// Stops listening to the triggers.
    func stop() {
        reportsTask?.cancel()
        reportsTask = nil
        isObserving = false
        let reconnector = reconnector
        Task { await reconnector.stopObserving() }
    }

    /// Records the connected drives' mount points.
    private func record(_ report: ReconnectReport) async {
        reports.append(report)
        if !report.failed.isEmpty {
            Log.app.notice("\(report.failed.count, privacy: .public) mapped drive(s) could not be reconnected (\(report.trigger.rawValue, privacy: .public))")
        }
        guard !report.connected.isEmpty else { return }
        let mounts = await mountedShares()
        for drive in store.mappedDrives where report.connected.contains(drive.id) {
            if case .connected(let folder) = NetworkMappingStatus.status(of: Self.mapping(of: drive), mounts: mounts) {
                store.recordConnection(of: drive.id, mountPath: folder.path(percentEncoded: false))
            }
        }
    }
}

// MARK: - Volume users (DEVICES-G10)

/// Registers the app-wide services that hold files open on volumes (Git status watchers,
/// mounted Previous Versions snapshots) with ExplorerSystem's `VolumeMonitor`, so an eject
/// first asks them to let go of the volume.
enum VolumeUsers {
    /// Registers `users` with `monitor`; returns the tokens.
    static func register(_ users: [any VolumeUser], with monitor: VolumeMonitor) async -> [VolumeUserToken] {
        var tokens: [VolumeUserToken] = []
        for user in users {
            tokens.append(await monitor.register(user))
        }
        return tokens
    }
}

// MARK: - MacExplorer's own previews (DEV-014)

/// Lets go of a volume before an eject on behalf of MacExplorer's previews (DEV-014): the
/// preview panes that show an item on it are cleared, the Quick Look panels of the browser
/// views close when they show anything on it, and the thumbnail service drops the volume's
/// items and cancels their requests. A tab showing the volume is moved by the app model itself.
nonisolated final class PreviewVolumeUser: VolumeUser {
    private let release: @MainActor @Sendable (URL) async -> Void

    /// A user that runs `release` with the volume's mount point.
    init(release: @escaping @MainActor @Sendable (URL) async -> Void) {
        self.release = release
    }

    func releaseVolume(_ volume: VolumeRecord) async {
        await release(volume.mountPoint)
    }
}

extension AppEnvironment {
    /// Whether a URL lies on the volume mounted at `mountPoint` (the volume root included).
    nonisolated static func isOnVolume(_ url: URL, mountedAt mountPoint: URL) -> Bool {
        let root = mountPoint.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard root != "/" else { return false }
        return path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    /// Releases the previews of a volume (``PreviewVolumeUser``).
    func releasePreviews(onVolumeAt mountPoint: URL) async {
        for pane in previewPanes.allObjects where pane.currentItem.map({ Self.isOnVolume($0.url, mountedAt: mountPoint) }) ?? false {
            pane.clear()
        }
        var items: Set<ItemID> = []
        for tab in app.windows.flatMap(\.allTabs) {
            guard let browser = browserEnvironment.viewCache.cachedController(for: tab.id) else { continue }
            browser.quickLook.volumeWillUnmount(mountPoint)
            for item in tab.contents.snapshot.items where Self.isOnVolume(item.url, mountedAt: mountPoint) { items.insert(item.id) }
        }
        await thumbnailService.cancel(itemIDs: items)
        await thumbnailService.invalidate(itemsUnder: mountPoint)
    }
}
