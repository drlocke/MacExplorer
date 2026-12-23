import Foundation

/// What a check found out about one way in (SRV-008).
public enum ServerWayStatus: Hashable, Sendable {
    /// The check runs.
    case checking
    /// The port accepts connections.
    case answers
    /// The computer is there, but nothing answers at the port.
    case refused
    /// Nothing answered in time.
    case noAnswer
    /// The name of the server cannot be looked up.
    case nameNotFound
    /// macOS does not let MacExplorer reach devices on the local network.
    case accessDenied
    /// The way goes through `~/.ssh/config`: only `ssh` knows where it leads.
    case notCheckable
}

/// The reachability of a server as one word and a symbol, never as a colour alone.
public enum ServerReachability: String, Hashable, Sendable, CaseIterable {
    case checking
    /// At least one way in answers.
    case reachable
    /// The computer is there, but none of its ways in answers.
    case noService
    /// Nothing answered.
    case notReachable
    case unknown

    /// The SF Symbol.
    public var symbolName: String {
        switch self {
        case .checking: "ellipsis.circle"
        case .reachable: "checkmark.circle.fill"
        case .noService: "exclamationmark.circle"
        case .notReachable: "xmark.circle"
        case .unknown: "questionmark.circle"
        }
    }
}

/// The result of checking a server: one status per way in.
public struct ServerStatus: Hashable, Sendable {
    /// The status per way.
    public var ways: [UUID: ServerWayStatus]

    /// A status.
    public init(ways: [UUID: ServerWayStatus] = [:]) { self.ways = ways }

    /// The status while the check runs.
    public static func checking(_ server: ServerEntry) -> ServerStatus {
        ServerStatus(ways: server.usableWays.reduce(into: [:]) { $0[$1.id] = $1.sshAlias == nil ? .checking : .notCheckable })
    }

    /// The status of the whole server.
    public func reachability(of server: ServerEntry) -> ServerReachability {
        let states = server.usableWays.compactMap { ways[$0.id] }
        if states.contains(.answers) { return .reachable }
        if states.contains(.checking) { return .checking }
        if states.contains(.refused) { return .noService }
        if states.isEmpty || states.contains(.accessDenied) || states.contains(.notCheckable) { return .unknown }
        // A name only ssh is asked for can be an entry of ~/.ssh/config.
        if states.allSatisfy({ $0 == .nameNotFound }), server.usableWays.allSatisfy({ $0.kind == .ssh }) { return .unknown }
        return .notReachable
    }

    /// "Reachable", "Not reachable" …
    public func title(of server: ServerEntry) -> String {
        switch reachability(of: server) {
        case .checking: loc("server.status.checking")
        case .reachable: loc("server.status.reachable")
        case .noService: loc("server.status.noService")
        case .notReachable: loc("server.status.notReachable")
        case .unknown: loc("server.status.unknown")
        }
    }

    /// What the title leaves open: which ways do not answer, or why nothing is known.
    public func detail(of server: ServerEntry) -> String? {
        let usable = server.usableWays
        func ways(_ states: Set<ServerWayStatus>) -> [ServerWay] { usable.filter { way in self.ways[way.id].map(states.contains) ?? false } }
        switch reachability(of: server) {
        case .checking: return nil
        case .reachable, .noService:
            let silent = ways([.refused, .noAnswer])
            return silent.isEmpty ? nil : Self.doesNotAnswer(silent.map { server.subject(of: $0) })
        case .notReachable:
            if usable.contains(where: { self.ways[$0.id] == .nameNotFound }) { return loc("server.status.nameNotFound \(server.address)") }
            return Self.doesNotAnswer(usable.map { server.subject(of: $0) })
        case .unknown:
            if !ways([.accessDenied]).isEmpty { return loc("server.status.accessDenied") }
            if !ways([.notCheckable]).isEmpty { return loc("server.status.sshConfig") }
            if !ways([.nameNotFound]).isEmpty { return loc("server.status.sshName \(server.address)") }
            return nil
        }
    }

    /// The status of one way for buttons and VoiceOver: "Terminal answers".
    public func text(of way: ServerWay, in server: ServerEntry) -> String? {
        let title = server.subject(of: way)
        return switch ways[way.id] {
        case nil: nil
        case .checking?: loc("server.wayStatus.checking \(title)")
        case .answers?: loc("server.wayStatus.answers \(title)")
        case .refused?, .noAnswer?: Self.doesNotAnswer([title])
        case .nameNotFound?: loc("server.status.nameNotFound \(server.address)")
        case .accessDenied?: loc("server.status.accessDenied")
        case .notCheckable?: loc("server.status.sshConfig")
        }
    }

    /// The likely reason a connection over `way` failed, `nil` when the check says nothing about it.
    public func failureReason(of way: ServerWay, in server: ServerEntry) -> String? {
        switch ways[way.id] {
        case .refused?: loc("server.failure.refused \(server.name) \(server.subject(of: way)) \(way.effectivePort.map(String.init) ?? "")")
        case .noAnswer?:
            reachability(of: server) == .notReachable
                ? loc("server.failure.noAnswer \(server.name)") : loc("server.failure.wayNoAnswer \(server.name) \(server.subject(of: way))")
        case .nameNotFound?: loc("server.status.nameNotFound \(server.address)")
        case .accessDenied?: loc("server.status.accessDenied")
        default: nil
        }
    }

    /// "Remote Desktop does not answer." / "Files and Terminal do not answer."
    private static func doesNotAnswer(_ titles: [String]) -> String {
        let formatter = ListFormatter()
        formatter.locale = LocalizationOverride.formattingLocale
        let list = formatter.string(from: titles) ?? titles.joined(separator: ", ")
        return titles.count == 1 ? loc("server.status.wayDoesNotAnswer \(list)") : loc("server.status.waysDoNotAnswer \(list)")
    }
}
