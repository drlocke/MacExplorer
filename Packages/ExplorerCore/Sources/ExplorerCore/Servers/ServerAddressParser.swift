import Foundation

/// Reads an address typed or pasted into the address field (SRV-007): `smb://nas/share`,
/// `\\server\share`, `ssh://user@host:2222`, `rdp://…`, `user@host`, `ssh -p 2222 user@host`.
/// The password of an address is dropped.
public enum ServerAddressParser {
    /// What an address says about a server.
    public struct Reading: Hashable, Sendable {
        /// The host name or IP address.
        public var host: String
        /// The way the address names, `nil` for a plain host.
        public var way: ServerWay?

        /// A new server with the way of the address, named after the host.
        public var server: ServerEntry {
            let system = way?.kind.likelySystem ?? .linux
            return ServerEntry(name: host, address: host, system: system, ways: way.map { [$0] } ?? system.suggestedWays.map { ServerWay(kind: $0) })
        }
    }

    /// The outcome of reading an address.
    public enum Result: Hashable, Sendable {
        case reading(Reading)
        case problem(ServerFieldProblem)
    }

    /// Reads an address.
    public static func parse(_ input: String) -> Result {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .problem(.emptyAddress) }
        guard let reading = reading(of: text) else {
            if let scheme = scheme(of: text), !NetworkPathParser.fileSharingSchemes.contains(scheme), !NetworkPathParser.remoteAccessSchemes.contains(scheme) {
                return .problem(.unsupportedAddress(scheme: scheme))
            }
            return .problem(.invalidAddress)
        }
        guard ServerValidation.isValidHost(reading.host) else { return .problem(.invalidAddress) }
        if let way = reading.way, let problem = ServerValidation.problem(of: way), problem != .missingPath { return .problem(problem) }
        return .reading(reading)
    }

    private static func scheme(of text: String) -> String? {
        text.range(of: "://").map { text[..<$0.lowerBound].lowercased() }
    }

    private static func reading(of text: String) -> Reading? {
        if NetworkPathParser.isUNC(text) || scheme(of: text) != nil {
            switch NetworkPathParser.parse(text) {
            case .address(let address)?: return reading(of: address)
            case .remoteAccess(let url)?: return reading(ofRemote: url, text: text)
            default: return nil
            }
        }
        if text.lowercased().hasPrefix("ssh ") { return reading(ofCommand: text) }
        return plainReading(text)
    }

    private static func reading(of address: NetworkPathParser.Address) -> Reading? {
        let path = ([address.share].compactMap { $0 } + [address.innerPath]).filter { !$0.isEmpty }.joined(separator: "/")
        let user = address.user.map { $0.removingPercentEncoding ?? $0 }.flatMap { $0.isEmpty ? nil : $0 }
        let kind: ServerWayKind
        switch address.scheme {
        case "smb": kind = .smb
        case "nfs": kind = .nfs
        case "ftp": kind = .ftp
        case "http", "https": kind = .webDAV
        default: return nil
        }
        let isSecure = address.scheme != "http"
        let port = address.port == kind.defaultPort(isSecure: isSecure) ? nil : address.port
        return Reading(host: unbracketed(address.host), way: ServerWay(kind: kind, userName: user?.replacingOccurrences(of: ";", with: "\\"), port: port, path: path, isSecure: isSecure))
    }

    private static func reading(ofRemote url: URL, text: String) -> Reading? {
        let kind: ServerWayKind = switch url.scheme?.lowercased() {
        case "ssh": .ssh
        case "vnc": .screenSharing
        default: .remoteDesktop
        }
        if kind == .remoteDesktop, let values = rdpValues(text) {
            guard let address = values["full address"], let host = plainReading(address, guessesKind: false) else { return nil }
            let user = values["username"].map { name in values["domain"].map { $0 + "\\" + name } ?? name }
            return Reading(host: host.host, way: ServerWay(kind: kind, userName: user, port: host.way?.port))
        }
        guard let components = URLComponents(string: text), let host = components.host, !host.isEmpty else { return nil }
        let port = components.port == kind.defaultPort(isSecure: true) ? nil : components.port
        let user = components.user.flatMap { $0.isEmpty ? nil : $0 }
        return Reading(host: unbracketed(host), way: ServerWay(kind: kind, userName: user, port: port))
    }

    /// The values of `rdp://full%20address=s:host:3389&username=s:DOMAIN%5Cuser`.
    private static func rdpValues(_ text: String) -> [String: String]? {
        guard let start = text.range(of: "://"), text.contains("=") else { return nil }
        var values: [String: String] = [:]
        for pair in text[start.upperBound...].split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map { $0.removingPercentEncoding ?? String($0) }
            guard parts.count == 2 else { continue }
            // "s:" and "i:" name the type of the value.
            values[parts[0].lowercased()] = parts[1].hasPrefix("s:") || parts[1].hasPrefix("i:") ? String(parts[1].dropFirst(2)) : parts[1]
        }
        return values
    }

    /// `ssh [-p port] [-l user] [user@]host`, copied from Terminal.
    private static func reading(ofCommand text: String) -> Reading? {
        var words = text.split(separator: " ").map(String.init).dropFirst()
        var user: String?
        var port: Int?
        var target: String?
        while let word = words.popFirst() {
            if word == "-p" { port = words.popFirst().flatMap { Int($0) } } else if word == "-l" { user = words.popFirst() } else if !word.hasPrefix("-") { target = target ?? word }
        }
        guard let target, let plain = plainReading(target, guessesKind: false) else { return nil }
        return Reading(host: plain.host, way: ServerWay(kind: .ssh, userName: plain.way?.userName ?? user, port: port == 22 ? nil : port))
    }

    /// `host`, `user@host`, `host:port`. A user name alone means Terminal, a well-known port its way.
    private static func plainReading(_ text: String, guessesKind: Bool = true) -> Reading? {
        var rest = text
        var user: String?
        if let at = rest.lastIndex(of: "@") {
            user = String(rest[..<at].prefix { $0 != ":" })
            rest = String(rest[rest.index(after: at)...])
        }
        var port: Int?
        if let colon = rest.lastIndex(of: ":"), rest.firstIndex(of: ":") == colon || rest[..<colon].hasSuffix("]") {
            guard let number = Int(rest[rest.index(after: colon)...]) else { return nil }
            port = number
            rest = String(rest[..<colon])
        }
        let host = unbracketed(rest)
        guard user != nil || port != nil else { return Reading(host: host, way: nil) }
        guard guessesKind else { return Reading(host: host, way: ServerWay(kind: .ssh, userName: user, port: port)) }
        let kind = port.flatMap { port in ServerWayKind.all.first { $0.defaultPort(isSecure: true) == port } } ?? (user != nil ? .ssh : nil)
        guard let kind else { return nil }
        return Reading(host: host, way: ServerWay(kind: kind, userName: user, port: port == kind.defaultPort(isSecure: true) ? nil : port))
    }

    private static func unbracketed(_ host: String) -> String {
        host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
    }
}
