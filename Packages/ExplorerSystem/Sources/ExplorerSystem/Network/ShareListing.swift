import ExplorerCore
import Foundation

/// One share of a server (DEV-043).
public struct NetworkShare: Sendable, Hashable, Identifiable {
    /// The share type of `smbutil view`.
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case disk
        case printer
        case pipe
        case device
        case other

        /// The Type column ("Shared folder", "Printer").
        public var localizedTitle: String {
            switch self {
            case .disk: loc("network.share.type.disk")
            case .printer: loc("network.share.type.printer")
            case .pipe, .device, .other: loc("network.share.type.other")
            }
        }
    }

    /// The share name.
    public var name: String
    /// The share type.
    public var kind: Kind
    /// The Comments column.
    public var comment: String?

    public var id: String { name }

    public init(name: String, kind: Kind, comment: String? = nil) {
        self.name = name
        self.kind = kind
        self.comment = comment
    }

    /// `$` administrative shares (hidden unless `navigation.network.showHiddenShares`).
    public var isHidden: Bool { name.hasSuffix("$") }

    /// The URL of the share on `host` (`smb://host/Share`).
    public func url(host: String, user: String? = nil) -> URL? {
        NetworkPathParser.Address(scheme: "smb", host: host, user: user, share: name).mountURL
    }
}

/// Parses `smbutil view` output (Share / Type / Comments table).
public enum SMBShareListParser {
    static let typeTokens: [String: NetworkShare.Kind] = [
        "disk": .disk, "printer": .printer, "pipe": .pipe, "device": .device, "comm": .other, "ipc": .pipe,
    ]

    /// The shares of a `smbutil view` listing.
    public static func parse(_ output: String) -> [NetworkShare] {
        let lines = output.components(separatedBy: .newlines)
        guard let headerIndex = lines.firstIndex(where: { line in
            let lower = line.lowercased()
            return lower.hasPrefix("share") && lower.contains("type")
        }) else { return [] }
        let header = lines[headerIndex]
        let typeColumn = header.range(of: "Type", options: .caseInsensitive).map { header.distance(from: header.startIndex, to: $0.lowerBound) }
        let commentColumn = header.range(of: "Comment", options: .caseInsensitive)
            .map { header.distance(from: header.startIndex, to: $0.lowerBound) }
        var shares: [NetworkShare] = []
        for line in lines[(headerIndex + 1)...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.allSatisfy({ $0 == "-" }) { continue }
            if trimmed.lowercased().hasSuffix("shares listed") || trimmed.lowercased().hasSuffix("share listed") { continue }
            if let share = parseColumns(line, typeColumn: typeColumn, commentColumn: commentColumn) ?? parseTokens(line) {
                shares.append(share)
            }
        }
        return shares
    }

    /// Splits a line at the header's column positions.
    private static func parseColumns(_ line: String, typeColumn: Int?, commentColumn: Int?) -> NetworkShare? {
        guard let typeColumn, line.count > typeColumn else { return nil }
        let typeStart = line.index(line.startIndex, offsetBy: typeColumn)
        let name = line[..<typeStart].trimmingCharacters(in: .whitespaces)
        let rest: Substring = line[typeStart...]
        let typeText: String
        var comment: String?
        if let commentColumn, commentColumn > typeColumn, line.count > commentColumn {
            let commentStart = line.index(line.startIndex, offsetBy: commentColumn)
            typeText = line[typeStart..<commentStart].trimmingCharacters(in: .whitespaces)
            comment = line[commentStart...].trimmingCharacters(in: .whitespaces)
        } else {
            let parts = rest.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            typeText = parts.first.map(String.init) ?? ""
            comment = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : nil
        }
        guard !name.isEmpty, let kind = typeTokens[typeText.lowercased()] else { return nil }
        return NetworkShare(name: name, kind: kind, comment: comment?.isEmpty == false ? comment : nil)
    }

    /// Finds the last known type token (for names longer than the Share column).
    private static func parseTokens(_ line: String) -> NetworkShare? {
        let tokens = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard let index = tokens.lastIndex(where: { typeTokens[$0.lowercased()] != nil }), index > 0,
              let kind = typeTokens[tokens[index].lowercased()] else { return nil }
        let name = tokens[..<index].joined(separator: " ")
        let comment = tokens[(index + 1)...].joined(separator: " ")
        return NetworkShare(name: name, kind: kind, comment: comment.isEmpty ? nil : comment)
    }
}

/// Lists the shares of an SMB server (DEV-043): `smbutil view -N //[domain;][user@]server`
/// reuses an existing session and never prompts (`-G` allows guest access). When it fails, the
/// caller falls back to mounting `smb://server` with the system share picker (NetFS UI).
public struct ShareLister: Sendable {
    static let smbutil = URL(fileURLWithPath: "/usr/bin/smbutil")
    private let runner: any ProcessRunning

    public init(runner: any ProcessRunning) {
        self.runner = runner
    }

    /// The command for a server.
    static func request(host: String, user: String?, domain: String?, allowsGuest: Bool) -> ProcessRequest {
        var target = "//"
        if let domain, !domain.isEmpty { target += domain + ";" }
        if let user, !user.isEmpty { target += user + "@" }
        target += host
        var arguments = ["view", "-N"]
        if allowsGuest { arguments.append("-G") }
        arguments.append(target)
        return ProcessRequest(executable: smbutil, arguments: arguments, timeout: .seconds(15))
    }

    /// The shares of `host`, `$` shares removed unless `showsHiddenShares`.
    public func shares(of host: String, user: String? = nil, domain: String? = nil, allowsGuest: Bool = true,
                       showsHiddenShares: Bool = false) async throws -> [NetworkShare] {
        let result: ProcessResult
        do {
            result = try await runner.run(Self.request(host: host, user: user, domain: domain, allowsGuest: allowsGuest))
        } catch {
            throw ExplorerError(error, context: .networkConnection)
        }
        guard result.succeeded else { throw Self.error(result, host: host) }
        let shares = SMBShareListParser.parse(result.standardOutputText)
        return shares
            .filter { showsHiddenShares || !$0.isHidden }
            .filter { $0.kind == .disk || $0.kind == .printer }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Maps a failed `smbutil view` (it prints "smbutil: server rejected the connection:
    /// Authentication error" and similar).
    static func error(_ result: ProcessResult, host: String) -> ExplorerError {
        let text = (result.standardErrorText + result.standardOutputText).lowercased()
        let failure: ExplorerError.NetworkFailure
        if text.contains("authentication") || text.contains("permission denied") || text.contains("access denied") {
            failure = .authenticationFailed
        } else if text.contains("guest") {
            failure = .guestAccessDenied
        } else {
            failure = .unreachable
        }
        var error = ExplorerError.network(failure, server: host)
        error.underlyingDescription = result.standardErrorText.trimmingCharacters(in: .whitespacesAndNewlines)
        return error
    }
}

/// How MacExplorer is connected to a computer (DEVICES-G1, PANE-153).
public enum NetworkHostConnectionStatus: Sendable, Hashable {
    case notConnected
    case guest
    /// Connected as a registered user.
    case user(String)

    /// "Not Connected" / "Connected as: Guest" / "Connected as: alex".
    public var localizedDescription: String {
        switch self {
        case .notConnected: loc("network.host.notConnected")
        case .guest: loc("network.host.connectedAsGuest")
        case .user(let name): loc("network.host.connectedAs \(name)")
        }
    }

    /// Whether [Connect As…] is offered (not connected or guest); otherwise [Disconnect].
    public var offersConnectAs: Bool {
        switch self {
        case .notConnected, .guest: true
        case .user: false
        }
    }

    /// The status of a host from the mounted network volumes whose server matches one of the
    /// host's names (user empty or "guest" = guest).
    public static func status(of host: DiscoveredHost, volumes: [VolumeRecord]) -> NetworkHostConnectionStatus {
        status(knownNames: host.knownNames, volumes: volumes)
    }

    /// The status for a set of host names.
    public static func status(knownNames: Set<String>, volumes: [VolumeRecord]) -> NetworkHostConnectionStatus {
        let mounted = mountedVolumes(knownNames: knownNames, volumes: volumes)
        guard !mounted.isEmpty else { return .notConnected }
        if let user = mounted.lazy.compactMap(\.sessionUser).first(where: { !isGuestUser($0) }) { return .user(user) }
        return .guest
    }

    /// The mounted volumes of a host.
    public static func mountedVolumes(knownNames: Set<String>, volumes: [VolumeRecord]) -> [VolumeRecord] {
        volumes.filter { volume in
            guard volume.isNetworkVolume, let server = volume.serverHost?.lowercased() else { return false }
            var candidates: Set<String> = [server]
            if server.hasSuffix(".local") { candidates.insert(String(server.dropLast(".local".count))) }
            if let range = server.range(of: "._smb._tcp.local") { candidates.insert(String(server[..<range.lowerBound])) }
            return !candidates.isDisjoint(with: knownNames)
        }
    }

    /// Whether a URL user is the guest account (verify the guest form on macOS 26).
    public static func isGuestUser(_ user: String) -> Bool {
        let lower = user.lowercased()
        return lower.isEmpty || lower == "guest" || lower == "gast"
    }

    /// The header button titles (DEVICES-G1), each with the host in its accessibility label.
    public static var connectAsTitle: String { loc("network.host.connectAs") }
    /// [Disconnect].
    public static var disconnectTitle: String { loc("network.host.disconnect") }
    /// "Connect to “host” as a different user".
    public static func connectAsAccessibilityLabel(host: String) -> String { loc("network.host.connectAs.a11y \(host)") }
    /// "Disconnect from “host”".
    public static func disconnectAccessibilityLabel(host: String) -> String { loc("network.host.disconnect.a11y \(host)") }
}
