import ExplorerCore
import Foundation
import Synchronization

/// The component that observed Local Network access (DEV-201).
public enum LocalNetworkObservationSource: String, Sendable, Hashable, CaseIterable {
    /// Bonjour browsing or a WS-Discovery/SSDP round of the network browser.
    case discovery
    /// A NetFS mount to a host on the local network (Connect to Server, the address bar,
    /// reconnecting mapped drives).
    case mount
    /// A TCP probe: Remote Desktop detection (DEVICES-G4) or [Diagnose] (DEV-053).
    case connectionProbe
}

/// What a network component learned about Local Network access (DEV-201).
public enum LocalNetworkObservation: Sendable, Hashable {
    /// macOS blocked an access to the local network.
    case denied(LocalNetworkObservationSource)
    /// An access to the local network succeeded.
    case granted(LocalNetworkObservationSource)

    /// The access state the observation implies.
    public var access: LocalNetworkAccess {
        switch self {
        case .denied: .denied
        case .granted: .granted
        }
    }

    /// Who observed it.
    public var source: LocalNetworkObservationSource {
        switch self {
        case .denied(let source), .granted(let source): source
        }
    }
}

/// The Local Network privacy state of the MacExplorer process (DEV-042, DEV-201).
///
/// macOS grants Local Network access per process, so a denial that one component sees holds for
/// all of them: ``NetworkMounter`` reports a mount that failed because of Local Network privacy
/// (and a later successful mount of a local host), ``RemoteDesktopProber`` and
/// ``ServerReachabilityCheck`` report blocked probes (the prober also successful local ones), and
/// ``NetworkBrowser`` reports what browsing shows. Every ``NetworkBrowser`` follows the reports,
/// so the DEV-042 banner (``LocalNetworkAccess/denied``, published as
/// ``NetworkBrowserEvent/accessChanged(_:)``) also appears after a failed mount or a blocked
/// probe, whether or not the browser is browsing at that moment. Browsing is the most direct
/// evidence: a browser answers a contradicting report of a mount or probe with its own, but
/// never answers another browser, so reports cannot go back and forth.
///
/// Production components share ``shared``; tests inject their own monitor so that parallel
/// tests never see each other's reports.
public final class LocalNetworkPrivacyMonitor: Sendable {
    /// The monitor of the process.
    public static let shared = LocalNetworkPrivacyMonitor()

    private let latest = Mutex<LocalNetworkObservation?>(nil)
    private let hub = DeviceEventHub<LocalNetworkObservation>()

    /// A monitor without reports.
    public init() {}

    /// The latest report, `nil` before the first one.
    public var latestObservation: LocalNetworkObservation? { latest.withLock { $0 } }

    /// The access the latest report implies (``LocalNetworkAccess/unknown`` before the first one).
    public var access: LocalNetworkAccess { latestObservation?.access ?? .unknown }

    /// Records an observation and delivers it to every follower.
    public func report(_ observation: LocalNetworkObservation) {
        latest.withLock { $0 = observation }
        hub.publish(observation)
    }

    /// The observations reported from now on (the stream ends when the consumer is cancelled).
    public func observations() -> AsyncStream<LocalNetworkObservation> { hub.subscribe() }

    /// The number of followers (tests).
    var followerCount: Int { hub.subscriberCount }
}

/// Runs one long-lived task and cancels it when its owner goes away (an actor cannot cancel a
/// task from its `deinit` through isolated state).
final class OwnedTask: Sendable {
    private let task = Mutex<Task<Void, Never>?>(nil)

    init() {}

    /// Starts `operation` (once; later calls have no effect).
    func start(_ operation: @escaping @Sendable () async -> Void) {
        task.withLock { current in
            guard current == nil else { return }
            current = Task { await operation() }
        }
    }

    /// Cancels the task.
    func cancel() {
        task.withLock { $0 }?.cancel()
    }

    deinit {
        task.withLock { $0 }?.cancel()
    }
}
