import Darwin
import Foundation

/// What is wrong with a field of a server (SRV-006). The checks also keep options and line
/// breaks out of the addresses and files other apps get.
public enum ServerFieldProblem: Hashable, Sendable {
    case emptyAddress
    case invalidAddress
    /// "sftp://…": an address of a kind no way in uses.
    case unsupportedAddress(scheme: String)
    case invalidUser
    case invalidPort
    /// NFS needs a folder, it cannot list them.
    case missingPath
    case invalidPath
    case noWays

    /// The message below the field.
    public var message: String {
        switch self {
        case .emptyAddress: loc("server.problem.emptyAddress")
        case .invalidAddress: loc("server.problem.invalidAddress")
        case .unsupportedAddress(let scheme): loc("server.problem.unsupportedAddress \(scheme)")
        case .invalidUser: loc("server.problem.invalidUser")
        case .invalidPort: loc("server.problem.invalidPort")
        case .missingPath: loc("server.problem.missingPath")
        case .invalidPath: loc("server.problem.invalidPath")
        case .noWays: loc("server.problem.noWays")
        }
    }
}

/// Checks the fields of a server.
public enum ServerValidation {
    /// Whether `host` is a host name or an IP address. A name starting with "-" would be read as
    /// an option by `ssh`.
    public static func isValidHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.utf8.count <= 253 else { return false }
        if host.contains(":") { return isIPv6(host) }
        guard !host.hasPrefix("-"), !host.hasPrefix("."), !host.contains("..") else { return false }
        return host.unicodeScalars.allSatisfy { isLetterOrDigit($0) || "-._".unicodeScalars.contains($0) }
    }

    private static func isIPv6(_ host: String) -> Bool {
        var address = host
        if address.hasPrefix("["), address.hasSuffix("]") { address = String(address.dropFirst().dropLast()) }
        if let percent = address.firstIndex(of: "%") {
            let zone = address[address.index(after: percent)...]
            guard !zone.isEmpty, zone.unicodeScalars.allSatisfy({ $0.isASCII && isLetterOrDigit($0) }) else { return false }
            address = String(address[..<percent])
        }
        var buffer = in6_addr()
        return inet_pton(AF_INET6, address, &buffer) == 1
    }

    private static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar)
    }

    /// Whether `user` can be handed to the app of a way: no line breaks or control characters,
    /// no leading "-", and only plain characters for `ssh`.
    public static func isValidUser(_ user: String, for kind: ServerWayKind) -> Bool {
        guard !user.isEmpty, user.count <= 104, !user.hasPrefix("-") else { return false }
        if kind == .ssh {
            return user.unicodeScalars.allSatisfy { $0.isASCII && (isLetterOrDigit($0) || "._-+@".unicodeScalars.contains($0)) }
        }
        return isSingleLine(user) && !user.contains(where: { "/:;".contains($0) })
    }

    /// Whether `port` is a TCP port.
    public static func isValidPort(_ port: Int) -> Bool { (1 ... 65_535).contains(port) }

    /// Whether a path stays on one line and names no parent folder.
    public static func isValidPath(_ path: String) -> Bool {
        isSingleLine(path) && !path.split(separator: "/").contains { $0 == ".." || $0 == "." }
    }

    private static func isSingleLine(_ text: String) -> Bool {
        !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }
    }

    /// The first problem of a way.
    public static func problem(of way: ServerWay) -> ServerFieldProblem? {
        guard way.kind.isKnown else { return nil }
        if let alias = way.sshAlias, !isValidHost(alias) { return .invalidAddress }
        if let user = way.userName, !isValidUser(user, for: way.kind) { return .invalidUser }
        if let port = way.port, !isValidPort(port) { return .invalidPort }
        if !isValidPath(way.path) { return .invalidPath }
        if way.kind == .nfs, way.path.split(separator: "/").isEmpty { return .missingPath }
        return nil
    }

    /// The problem that keeps a way of a server from connecting. Entries can come from a file
    /// (settings import), so this is asked again before every connection.
    public static func problem(of server: ServerEntry, way: ServerWay) -> ServerFieldProblem? {
        if server.address.isEmpty { return .emptyAddress }
        return isValidHost(server.address) ? problem(of: way) : .invalidAddress
    }
}
