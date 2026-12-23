import ExplorerCore
import Foundation
import Network

/// The outcome of a TCP connection attempt.
public enum TCPProbeResult: String, Sendable, Hashable {
    /// The connection became ready.
    case open
    /// The host refused or the connection failed.
    case closed
    /// No answer within the timeout.
    case timedOut
    /// Local Network access is denied (DEV-201).
    case policyDenied
    /// The name could not be looked up within the timeout.
    case nameNotFound
}

/// Opens a TCP connection and closes it at once. Production: ``NWConnectionProber``; tests
/// inject fixed answers.
public protocol TCPProbing: Sendable {
    func probe(host: String, port: UInt16, timeout: Duration) async -> TCPProbeResult
}

/// `NWConnection(host:port:using: .tcp)`; `.ready` counts as open, the connection is cancelled
/// immediately.
public struct NWConnectionProber: TCPProbing {
    private let queue = DispatchQueue(label: "de.macexplorer.system.tcpprobe")

    public init() {}

    public func probe(host: String, port: UInt16, timeout: Duration) async -> TCPProbeResult {
        guard let endpointPort = NWEndpoint.Port(rawValue: port) else { return .closed }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: .tcp)
        let isLocal = LocalNetworkAddress.isLocal(host)
        let queue = queue
        return await withCheckedContinuation { (continuation: CheckedContinuation<TCPProbeResult, Never>) in
            let gate = ProbeGate(connection: connection, continuation: continuation)
            connection.stateUpdateHandler = { @Sendable state in
                switch state {
                case .ready:
                    gate.finish(.open)
                case .waiting(let error):
                    if Self.isPolicyDenied(error, isLocal: isLocal) { gate.finish(.policyDenied) }
                    else if case .posix(let code) = error, code == .ECONNREFUSED { gate.finish(.closed) }
                    else if case .dns = error { gate.setTimeoutResult(.nameNotFound) } else { gate.setTimeoutResult(.timedOut) }
                case .failed(let error):
                    gate.finish(Self.isPolicyDenied(error, isLocal: isLocal) ? .policyDenied : .closed)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + DeviceSupport.seconds(timeout)) { gate.finishAfterTimeout() }
        }
    }

    static func isPolicyDenied(_ error: NWError, isLocal: Bool) -> Bool {
        switch error {
        case .dns(let code): return code == dnsServicePolicyDenied
        case .posix(let code): return isLocal && code == .EHOSTUNREACH
        default: return false
        }
    }
}

/// Resumes a probe once and cancels its connection.
private final class ProbeGate: @unchecked Sendable {
    // @unchecked: `done` and `timeoutResult` are guarded by `lock`; the connection is thread-safe.
    private let lock = NSLock()
    private var done = false
    private var timeoutResult = TCPProbeResult.timedOut
    private let connection: NWConnection
    private let continuation: CheckedContinuation<TCPProbeResult, Never>

    init(connection: NWConnection, continuation: CheckedContinuation<TCPProbeResult, Never>) {
        self.connection = connection
        self.continuation = continuation
    }

    /// What the timeout means: a name that is still looked up differs from a silent server.
    func setTimeoutResult(_ result: TCPProbeResult) { lock.withLock { timeoutResult = result } }

    func finishAfterTimeout() { finish(lock.withLock { timeoutResult }) }

    func finish(_ result: TCPProbeResult) {
        let first = lock.withLock { () -> Bool in
            defer { done = true }
            return !done
        }
        guard first else { return }
        connection.stateUpdateHandler = nil
        connection.cancel()
        continuation.resume(returning: result)
    }
}

/// Detects Remote Desktop hosts (DEVICES-G3, DEVICES-G4): a TCP connection to port 3389 that
/// becomes ready within 1.5 s. Probes run lazily (when a host is shown or selected), only for
/// hosts classified as Windows or typed by the user, at most four in parallel, and results are
/// cached for five minutes. Hosts outside the local network are probed only on an explicit
/// action. A Local Network denial leaves the capability unknown (the command stays enabled).
public actor RemoteDesktopProber {
    /// The Remote Desktop port.
    public static let port: UInt16 = 3389
    /// A connection that is ready within this time counts as capable.
    public static let timeout: Duration = .milliseconds(1500)
    /// How long a result is reused.
    public static let cacheLifetime: Duration = .seconds(300)
    /// The most probes that run at once.
    public static let maximumConcurrentProbes = 4

    private let prober: any TCPProbing
    private let clock: any MonitoringClock
    private let privacy: LocalNetworkPrivacyMonitor
    private var cache: [String: (result: RDPCapability, time: Duration)] = [:]
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var maximumObservedConcurrency = 0
    private var policyDenied = false

    /// - Parameters:
    ///   - prober, clock: the connection attempts and the cache clock (tests inject fakes).
    ///   - privacy: receives blocked probes and successful local connections, so the DEV-042
    ///     banner follows them (DEV-201); tests inject their own monitor.
    public init(prober: any TCPProbing = NWConnectionProber(), clock: any MonitoringClock = SystemMonitoringClock(),
                privacy: LocalNetworkPrivacyMonitor = .shared) {
        self.prober = prober
        self.clock = clock
        self.privacy = privacy
    }

    /// Whether the host qualifies for a probe.
    public static func isEligible(_ host: DiscoveredHost, explicit: Bool) -> Bool {
        guard host.isWindows || host.discoveryMethods.contains(.typed) || explicit else { return false }
        return explicit || LocalNetworkAddress.isLocal(host.connectionHost)
    }

    /// The Remote Desktop capability of a discovered host (probing when eligible).
    public func capability(of host: DiscoveredHost, explicit: Bool = false) async -> RDPCapability {
        guard Self.isEligible(host, explicit: explicit) else { return host.capabilities.rdp }
        return await capability(ofHost: host.connectionHost, explicit: explicit)
    }

    /// The capability of a host name or address (typed hosts).
    public func capability(ofHost name: String, explicit: Bool = true) async -> RDPCapability {
        let key = name.lowercased()
        if let cached = cache[key], clock.now - cached.time < Self.cacheLifetime { return cached.result }
        guard explicit || LocalNetworkAddress.isLocal(name) else { return .unknown }
        await acquire()
        let result = await prober.probe(host: name, port: Self.port, timeout: Self.timeout)
        release()
        let capability: RDPCapability
        switch result {
        case .open:
            capability = .capable
            if LocalNetworkPrivacy.isLocalNetworkHost(name) {
                // A connection into the local network (not loopback) worked: access is granted.
                policyDenied = false
                privacy.report(.granted(.connectionProbe))
            }
        case .closed, .timedOut, .nameNotFound: capability = .notCapable
        case .policyDenied:
            policyDenied = true
            privacy.report(.denied(.connectionProbe))
            return .unknown
        }
        cache[key] = (capability, clock.now)
        return capability
    }

    /// The cached result of a host, if still valid.
    public func cachedCapability(ofHost name: String) -> RDPCapability? {
        guard let cached = cache[name.lowercased()], clock.now - cached.time < Self.cacheLifetime else { return nil }
        return cached.result
    }

    /// Every valid cached result (host name → capability), for ``NetworkHostAggregator``.
    public var cachedCapabilities: [String: RDPCapability] {
        cache.filter { clock.now - $0.value.time < Self.cacheLifetime }.mapValues(\.result)
    }

    /// Whether the latest probe of a local host was blocked by the Local Network privacy
    /// setting (DEV-201); a later successful local connection clears it.
    public var sawPolicyDenial: Bool { policyDenied }

    /// The highest number of probes that ran at once (tests).
    public var peakConcurrency: Int { maximumObservedConcurrency }

    /// Takes one of the probe slots, waiting while all are in use. A released slot is handed
    /// directly to the longest waiter, so a caller that arrives meanwhile cannot take it too.
    private func acquire() async {
        if running >= Self.maximumConcurrentProbes {
            await withCheckedContinuation { waiters.append($0) }
        } else {
            running += 1
        }
        maximumObservedConcurrency = max(maximumObservedConcurrency, running)
    }

    private func release() {
        if waiters.isEmpty {
            running -= 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}

/// The [Diagnose] reachability check of a network error (DEV-053): a TCP connection to the SMB
/// port (445) within 3 s.
public struct ServerReachabilityCheck: Sendable {
    /// The SMB port.
    public static let port: UInt16 = 445
    /// The time limit of the check.
    public static let timeout: Duration = .seconds(3)

    private let prober: any TCPProbing
    private let privacy: LocalNetworkPrivacyMonitor

    /// - Parameters:
    ///   - prober: the connection attempt (tests inject fixed answers).
    ///   - privacy: receives a blocked check, so the DEV-042 banner appears (DEV-201); tests
    ///     inject their own monitor.
    public init(prober: any TCPProbing = NWConnectionProber(), privacy: LocalNetworkPrivacyMonitor = .shared) {
        self.prober = prober
        self.privacy = privacy
    }

    /// Probes the host. A Local Network denial is reported to the privacy monitor.
    public func check(host: String, port: UInt16 = ServerReachabilityCheck.port) async -> TCPProbeResult {
        let result = await prober.probe(host: host, port: port, timeout: Self.timeout)
        if result == .policyDenied { privacy.report(.denied(.connectionProbe)) }
        return result
    }

    /// The result sentence shown after [Diagnose].
    public static func message(for result: TCPProbeResult, host: String) -> String {
        switch result {
        case .open: loc("network.diagnose.reachable \(host)")
        case .closed: loc("network.diagnose.refused \(host)")
        case .timedOut, .nameNotFound: loc("network.diagnose.noAnswer \(host)")
        case .policyDenied: loc("network.diagnose.localNetworkDenied")
        }
    }
}
