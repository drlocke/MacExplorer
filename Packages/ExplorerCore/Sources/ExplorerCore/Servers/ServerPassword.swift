import Foundation

/// A password for a server (SRV-011). It never shows up in logs, descriptions or test output.
public struct ServerPassword: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The password text.
    public let value: String

    /// A password, `nil` when it is empty or has a line break (the login at the other end reads a line).
    public init?(_ value: String) {
        guard !value.isEmpty, !value.unicodeScalars.contains(where: { CharacterSet.newlines.contains($0) || $0.value == 0 }) else { return nil }
        self.value = value
    }

    public var description: String { "••••" }
    public var debugDescription: String { "ServerPassword(••••)" }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// Which login a saved password belongs to (SRV-011): the kind of the way, the user, the host and
/// the port. Another host, port or user is another login, so a password is never sent to a server
/// it was not entered for. Two ways of one login (two shares) have one password.
public struct ServerPasswordKey: Hashable, Sendable {
    /// The account of the keychain item: `smb://alex@nas.local:445`.
    public let account: String
    /// The host the password is for.
    public let host: String
    /// The user the password is for.
    public let user: String

    /// The key of a way, `nil` when the way takes no password from MacExplorer or has no user.
    public init?(host: String, way: ServerWay) {
        guard way.kind.takesPassword, way.sshAlias == nil, let user = way.userName, !user.isEmpty, let port = way.effectivePort,
              ServerValidation.isValidHost(host), ServerValidation.problem(of: way) == nil else { return nil }
        var host = host.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        guard !host.isEmpty else { return nil }
        // A password entered for https is not sent over http.
        let scheme = way.kind == .webDAV ? (way.isSecure ? "https" : "http") : way.kind.rawValue
        account = "\(scheme)://\(user)@\(host.contains(":") ? "[\(host)]" : host):\(port)" // lint:allow name of a keychain item, not shown
        self.host = host
        self.user = user
    }

    /// The key of an address such as `smb://alex@nas.local/media`.
    public init?(address: URL) {
        guard case .reading(let reading) = ServerAddressParser.parse(address.absoluteString), let way = reading.way else { return nil }
        self.init(host: reading.host, way: way)
    }
}

/// What the editor does with a saved password (SRV-011).
public enum ServerPasswordChange: Hashable, Sendable {
    /// Saves a password in the keychain.
    case save(ServerPassword)
    /// Deletes the saved one.
    case remove
}

public extension ServerWayKind {
    /// Whether MacExplorer can sign in with a saved password. Remote Desktop and Screen Sharing
    /// take none from another app; they remember it themselves. NFS has no passwords.
    var takesPassword: Bool { self == .smb || self == .webDAV || self == .ftp || self == .ssh }
}

public extension ServerEntry {
    /// The logins of the server that can have a saved password.
    var passwordKeys: Set<ServerPasswordKey> { Set(ways.compactMap { ServerPasswordKey(host: address, way: $0) }) }
}

public extension ServerList {
    /// The logins of every server that can have a saved password.
    var passwordKeys: Set<ServerPasswordKey> { servers.reduce(into: []) { $0.formUnion($1.passwordKeys) } }
}
