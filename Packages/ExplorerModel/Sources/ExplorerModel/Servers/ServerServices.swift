import ExplorerCore
import ExplorerSystem
import Foundation

/// Asks whether the ways into a server answer (SRV-008).
public nonisolated protocol ServerChecking: Sendable {
    /// The status of one way into `host`; `ignoringCache` asks again even shortly after a check.
    func status(of way: ServerWay, host: String, ignoringCache: Bool) async -> ServerWayStatus
}

extension ServerProber: ServerChecking {}

/// Reads the hosts of the SSH configuration for the import (SRV-009).
public nonisolated protocol SSHConfigReading: Sendable {
    /// The hosts in the order of the file, none without a file.
    func hosts() async throws -> [SSHConfigHost]
}

extension SSHConfigReader: SSHConfigReading {}

/// The services of the server list. The defaults do nothing: only the live services open
/// connections and read `~/.ssh/config`.
public nonisolated struct ServerServices: Sendable {
    /// The reachability check.
    public var checker: any ServerChecking
    /// The SSH configuration.
    public var sshConfig: any SSHConfigReading

    /// Services.
    public init(checker: any ServerChecking = NoServerChecks(), sshConfig: any SSHConfigReading = NoSSHConfig()) {
        self.checker = checker
        self.sshConfig = sshConfig
    }
}

/// Checks nothing.
public nonisolated struct NoServerChecks: ServerChecking {
    /// The checks.
    public init() {}
    public func status(of way: ServerWay, host: String, ignoringCache: Bool) async -> ServerWayStatus { .notCheckable }
}

/// An SSH configuration without hosts.
public nonisolated struct NoSSHConfig: SSHConfigReading {
    /// The configuration.
    public init() {}
    public func hosts() async throws -> [SSHConfigHost] { [] }
}
