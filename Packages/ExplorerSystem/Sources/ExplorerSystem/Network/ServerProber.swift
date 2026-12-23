import ExplorerCore
import Foundation

/// Asks a server whether its ways in answer (SRV-008): one TCP connection to the port of each
/// way, closed at once. It runs only when it is called; nothing here repeats by itself.
public actor ServerProber {
    /// A connection that is not ready by then counts as no answer.
    public static let timeout: Duration = .milliseconds(2_500)
    /// How long an answer is reused unless the user asks again.
    public static let cacheLifetime: Duration = .seconds(30)
    /// The most connections opened at once.
    public static let maximumConcurrentProbes = 6

    private struct Key: Hashable {
        var host: String
        var port: Int
    }

    private let prober: any TCPProbing
    private let clock: any MonitoringClock
    private let privacy: LocalNetworkPrivacyMonitor
    private var cache: [Key: (status: ServerWayStatus, time: Duration)] = [:]
    private var pending: [Key: Task<ServerWayStatus, Never>] = [:]
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// - Parameters:
    ///   - prober, clock: the connection attempts and the cache clock (tests inject fakes).
    ///   - privacy: hears of blocked and of successful local connections (DEV-201).
    public init(prober: any TCPProbing = NWConnectionProber(), clock: any MonitoringClock = SystemMonitoringClock(),
                privacy: LocalNetworkPrivacyMonitor = .shared) {
        self.prober = prober
        self.clock = clock
        self.privacy = privacy
    }

    /// The status of a way into `host`. `ignoringCache` is Check Again.
    public func status(of way: ServerWay, host: String, ignoringCache: Bool = false) async -> ServerWayStatus {
        // Only ssh knows where an entry of its configuration leads (another name, a jump host).
        guard way.sshAlias == nil, let port = way.effectivePort, ServerValidation.isValidPort(port), ServerValidation.isValidHost(host) else { return .notCheckable }
        let key = Key(host: host.lowercased(), port: port)
        if !ignoringCache, let cached = cache[key], clock.now - cached.time < Self.cacheLifetime { return cached.status }
        if let task = pending[key] { return await task.value }
        let task = Task { await self.probe(host: host, port: UInt16(port)) }
        pending[key] = task
        let status = await task.value
        pending[key] = nil
        // A denial ends when the user allows the access, so it is asked again every time.
        cache[key] = status == .accessDenied ? nil : (status, clock.now)
        return status
    }

    private func probe(host: String, port: UInt16) async -> ServerWayStatus {
        await acquire()
        let result = await prober.probe(host: host, port: port, timeout: Self.timeout)
        release()
        switch result {
        case .open:
            if LocalNetworkPrivacy.isLocalNetworkHost(host) { privacy.report(.granted(.connectionProbe)) }
            return .answers
        case .closed: return .refused
        case .timedOut: return .noAnswer
        case .nameNotFound: return .nameNotFound
        case .policyDenied:
            privacy.report(.denied(.connectionProbe))
            return .accessDenied
        }
    }

    private func acquire() async {
        if running >= Self.maximumConcurrentProbes { await withCheckedContinuation { waiters.append($0) } } else { running += 1 }
    }

    /// Hands the slot to the longest waiter.
    private func release() {
        if waiters.isEmpty { running -= 1 } else { waiters.removeFirst().resume() }
    }
}
