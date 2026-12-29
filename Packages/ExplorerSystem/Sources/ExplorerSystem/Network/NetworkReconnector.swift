import AppKit
import ExplorerCore
import Foundation
import Network

/// A saved network mapping ("mapped drive", DEV-044). The record is persisted by
/// ExplorerStores' `NetworkLocationStore` (`mappedDrives.json`); this is the part the mounter
/// needs.
public struct NetworkMapping: Sendable, Hashable, Identifiable, Codable {
    public var id: UUID
    /// The share URL, possibly with a sub-path (`smb://server/share/sub`).
    public var url: URL
    /// The free-text label that replaces the Windows drive letter ("Z:").
    public var label: String?
    /// "Reconnect at login" (default on).
    public var reconnectAtLogin: Bool
    /// "Connect using different credentials": the NetAuth dialog is forced.
    public var usesDifferentCredentials: Bool

    public init(id: UUID = UUID(), url: URL, label: String? = nil, reconnectAtLogin: Bool = true, usesDifferentCredentials: Bool = false) {
        self.id = id
        self.url = url
        self.label = label
        self.reconnectAtLogin = reconnectAtLogin
        self.usesDifferentCredentials = usesDifferentCredentials
    }

    /// The parsed address.
    public var address: NetworkPathParser.Address? {
        if case .address(let address)? = NetworkPathParser.parse(url.absoluteString) { return address }
        return nil
    }

    /// "share (\\server) (Z:)" in UNC style or "share on server (Z:)" (DEV-044).
    public func displayName(style: AppSettings.NetworkPathStyle) -> String {
        let address = address
        let share = address?.share ?? url.lastPathComponent
        var name = VolumeNaming.networkName(share: share.isEmpty ? (address?.host ?? url.absoluteString) : share, server: address?.host, style: style)
        if let label = label?.trimmingCharacters(in: .whitespaces), !label.isEmpty {
            name = loc("volume.name.withLabel \(name) \(label)")
        }
        return name
    }

    /// The Network path column of Disconnect Network Drive… (`smb://server/share` or `\\server\share`).
    public func networkPath(style: AppSettings.NetworkPathStyle) -> String {
        guard let address else { return url.absoluteString }
        switch style {
        case .url: return address.fullURL?.absoluteString.removingPercentEncoding ?? url.absoluteString
        case .unc: return address.uncPath ?? url.absoluteString
        }
    }
}

/// Whether a mapping is mounted (DEV-052).
public enum NetworkMappingStatus: Sendable, Hashable {
    /// Mounted; the local folder of the mapping (mount point + sub-path).
    case connected(URL)
    /// Not mounted: drawn dimmed with the red badge.
    case disconnected

    /// "Connected" / "Disconnected" / „Getrennt“.
    public var localizedDescription: String {
        switch self {
        case .connected: loc("network.mapping.connected")
        case .disconnected: loc("network.mapping.disconnected")
        }
    }

    /// The status of a mapping among the mounted shares.
    public static func status(of mapping: NetworkMapping, mounts: [NetworkPathParser.MountedShare]) -> NetworkMappingStatus {
        guard let address = mapping.address, let url = NetworkPathParser.mountedURL(for: address, mounts: mounts) else { return .disconnected }
        return .connected(url)
    }

    /// The badge symbol of a disconnected mapping.
    public static let disconnectedBadgeSymbol = "xmark.circle.fill"
}

/// What started a reconnect round (DEV-045).
public enum ReconnectTrigger: String, Sendable, Hashable {
    /// App launch (and so login, with `general.openAtLogin`).
    case launch
    /// The network path became satisfied (`NWPathMonitor`).
    case networkAvailable
    /// The Mac woke from sleep.
    case wake
    /// The user opened a disconnected mapping (UI allowed).
    case userOpened
}

/// The result of a reconnect round.
public struct ReconnectReport: Sendable, Hashable {
    /// What started the round.
    public var trigger: ReconnectTrigger
    /// Mappings mounted in this round.
    public var connected: [UUID]
    /// Mappings that stayed disconnected, with the last error.
    public var failed: [UUID: ExplorerError]
    /// Whether the aggregated failure notification was posted.
    public var postedNotification: Bool
}

/// Reconnects mappings with "Reconnect at login" (DEV-045): at launch, when the network becomes
/// available and after wake, every such mapping that is not mounted is mounted silently
/// (`kNAUIOptionNoUI`; Keychain and Kerberos credentials are used automatically). Attempts are
/// spaced 5 s apart, at most three per mapping and trigger; after wake network I/O waits 10 s
/// (VIEWS-G260). Failures leave the mapping disconnected and post one aggregated notification
/// when `general.notifications.networkDrivesNotReconnected` is on.
public actor NetworkReconnector {
    /// The pause between two attempts of one mapping.
    public static let attemptSpacing: Duration = .seconds(5)
    /// The attempts per mapping and trigger.
    public static let maximumAttempts = 3
    /// The quiet time after wake before network I/O.
    public static let wakeDelay: Duration = .seconds(10)

    /// The mappings to reconnect (from the store).
    public typealias MappingsProvider = @Sendable () async -> [NetworkMapping]
    /// Whether failures are notified (`general.notifications.networkDrivesNotReconnected`).
    public typealias NotificationSetting = @Sendable () async -> Bool

    private let mounter: NetworkMounter
    private let passwords: ServerPasswords?
    private let mountedShares: NetworkMounter.MountedSharesProvider
    private let mappings: MappingsProvider
    private let notifiesFailures: NotificationSetting
    private let notifier: (any DeviceNotificationPosting)?
    private let clock: any MonitoringClock
    private let hub = DeviceEventHub<ReconnectReport>()
    private var roundInProgress = false
    private var triggerTask: Task<Void, Never>?
    private var lastStatus: [UUID: ExplorerError] = [:]

    /// `passwords` are the saved ones of the servers (SRV-011).
    public init(mounter: NetworkMounter, passwords: ServerPasswords? = nil, mountedShares: @escaping NetworkMounter.MountedSharesProvider,
                mappings: @escaping MappingsProvider, notifiesFailures: @escaping NotificationSetting, notifier: (any DeviceNotificationPosting)?,
                clock: any MonitoringClock = SystemMonitoringClock()) {
        self.mounter = mounter
        self.passwords = passwords
        self.mountedShares = mountedShares
        self.mappings = mappings
        self.notifiesFailures = notifiesFailures
        self.notifier = notifier
        self.clock = clock
    }

    /// Reports of finished rounds.
    public nonisolated func reports() -> AsyncStream<ReconnectReport> { hub.subscribe() }

    /// The last error of each mapping that failed to reconnect.
    public var failures: [UUID: ExplorerError] { lastStatus }

    /// Listens to triggers (network available, wake) until ``stopObserving()``.
    public func observe(_ triggers: some ReconnectTriggerSource) {
        triggerTask?.cancel()
        let stream = triggers.triggers()
        triggerTask = Task { [weak self] in
            for await trigger in stream {
                await self?.reconnect(trigger: trigger)
            }
        }
    }

    /// Stops listening to triggers.
    public func stopObserving() {
        triggerTask?.cancel()
        triggerTask = nil
    }

    /// Runs one reconnect round. A round that is already running absorbs the trigger.
    @discardableResult
    public func reconnect(trigger: ReconnectTrigger) async -> ReconnectReport {
        guard !roundInProgress else { return ReconnectReport(trigger: trigger, connected: [], failed: [:], postedNotification: false) }
        roundInProgress = true
        defer { roundInProgress = false }
        if trigger == .wake { try? await clock.sleep(for: Self.wakeDelay) }
        let candidates = await mappings().filter(\.reconnectAtLogin)
        var connected: [UUID] = []
        var failed: [UUID: ExplorerError] = [:]
        for mapping in candidates {
            guard let address = mapping.address else {
                failed[mapping.id] = ExplorerError.network(.invalidAddress, server: mapping.url.absoluteString)
                continue
            }
            if case .connected = NetworkMappingStatus.status(of: mapping, mounts: await mountedShares()) { continue }
            var lastError: ExplorerError?
            var credentials = await savedLogin(for: address)
            for attempt in 1...Self.maximumAttempts {
                do {
                    _ = try await mounter.mount(address, mode: .noUI, credentials: credentials)
                    lastError = nil
                    break
                } catch {
                    lastError = ExplorerError(error)
                    // Tried once per round only: servers lock accounts after wrong passwords.
                    if let lastError, NetworkMounter.isRefusedLogin(lastError) { credentials = nil }
                    if case .network(.unsupportedServer) = lastError?.kind { break }
                    if case .network(.invalidAddress) = lastError?.kind { break }
                    if attempt < Self.maximumAttempts { try? await clock.sleep(for: Self.attemptSpacing) }
                }
            }
            if let lastError { failed[mapping.id] = lastError } else { connected.append(mapping.id) }
        }
        for id in connected { lastStatus.removeValue(forKey: id) }
        for (id, error) in failed { lastStatus[id] = error }
        var posted = false
        if !failed.isEmpty, trigger != .userOpened, await notifiesFailures(), let notifier {
            do {
                try await notifier.post(Self.failureNotification())
                posted = true
            } catch {
                Log.system.info("The reconnect notification was not posted: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        }
        let report = ReconnectReport(trigger: trigger, connected: connected, failed: failed, postedNotification: posted)
        hub.publish(report)
        return report
    }

    /// The saved login of an address with a user.
    private func savedLogin(for address: NetworkPathParser.Address) async -> NetFSCredentials? {
        guard let url = address.connectionURL, let user = url.user(percentEncoded: false), !user.isEmpty,
              let password = await passwords?.password(forAddress: url) else { return nil }
        return NetFSCredentials(user: user, password: password)
    }

    /// "Couldn't reconnect all network drives." (DEV-045).
    public static func failureNotification() -> DeviceNotification {
        DeviceNotification(id: "network.reconnect", title: loc("network.reconnect.failed.title"), body: loc("network.reconnect.failed.body"),
                           categoryIdentifier: "de.macexplorer.network.reconnect")
    }
}

/// A source of reconnect triggers. Production: ``SystemReconnectTriggerSource``
/// (`NWPathMonitor` + wake notifications); tests inject triggers.
public protocol ReconnectTriggerSource: Sendable {
    func triggers() -> AsyncStream<ReconnectTrigger>
}

/// `NWPathMonitor` (path became satisfied) and `NSWorkspace.didWakeNotification`.
public final class SystemReconnectTriggerSource: ReconnectTriggerSource {
    private let queue = DispatchQueue(label: "de.macexplorer.system.pathmonitor")

    public init() {}

    public func triggers() -> AsyncStream<ReconnectTrigger> {
        let (stream, continuation) = AsyncStream.makeStream(of: ReconnectTrigger.self, bufferingPolicy: .bufferingNewest(8))
        let monitor = NWPathMonitor()
        let state = PathState()
        monitor.pathUpdateHandler = { @Sendable path in
            let satisfied = path.status == .satisfied
            if state.update(satisfied), satisfied { continuation.yield(.networkAvailable) }
        }
        monitor.start(queue: queue)
        let center = NSWorkspace.shared.notificationCenter
        let bag = ObserverBag(center: center)
        bag.add(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { @Sendable _ in
            continuation.yield(.wake)
        })
        continuation.onTermination = { @Sendable _ in
            monitor.cancel()
            bag.removeAll()
        }
        return stream
    }
}

/// Remembers the last path status to report only transitions to "satisfied".
private final class PathState: @unchecked Sendable {
    // @unchecked: `satisfied` is only changed under `lock`.
    private let lock = NSLock()
    private var satisfied: Bool?

    /// Records the new status; returns whether it changed.
    func update(_ value: Bool) -> Bool {
        lock.withLock {
            defer { satisfied = value }
            return satisfied != value && satisfied != nil
        }
    }
}
