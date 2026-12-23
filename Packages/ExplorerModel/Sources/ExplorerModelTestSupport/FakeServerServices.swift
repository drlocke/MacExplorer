import ExplorerCore
import ExplorerModel
import Foundation

/// A scriptable ``ServerChecking``: fixed answers per "host:port", no connections.
public nonisolated final class FakeServerChecker: ServerChecking, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: ServerWayStatus] = [:]
    private var log: [String] = []
    private var isHeld = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init() {}

    /// The checks so far as "host:port", with a "!" for those of Check Again.
    public var checks: [String] { lock.withLock { log } }

    /// The answer of a port; every other port does not answer.
    public func set(_ status: ServerWayStatus, host: String, port: Int) { lock.withLock { answers["\(host):\(port)"] = status } }

    /// Keeps the checks running until ``release()``.
    public func hold() { lock.withLock { isHeld = true } }

    /// Lets the held checks finish.
    public func release() {
        let waiting = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            isHeld = false
            defer { waiters = [] }
            return waiters
        }
        waiting.forEach { $0.resume() }
    }

    public func status(of way: ServerWay, host: String, ignoringCache: Bool) async -> ServerWayStatus {
        guard way.sshAlias == nil else { return .notCheckable }
        let key = "\(host):\(way.effectivePort ?? 0)"
        await withCheckedContinuation { continuation in
            let waits = lock.withLock { () -> Bool in
                log.append(key + (ignoringCache ? "!" : ""))
                if isHeld { waiters.append(continuation) }
                return isHeld
            }
            if !waits { continuation.resume() }
        }
        return lock.withLock { answers[key] ?? .noAnswer }
    }
}

/// An SSH configuration with fixed hosts.
public nonisolated final class FakeSSHConfig: SSHConfigReading, @unchecked Sendable {
    private let lock = NSLock()
    private var list: [SSHConfigHost] = []

    public init() {}

    /// Sets the hosts.
    public func set(_ hosts: [SSHConfigHost]) { lock.withLock { list = hosts } }

    public func hosts() async throws -> [SSHConfigHost] { lock.withLock { list } }
}
