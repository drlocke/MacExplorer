import Foundation

/// What a server runs; it proposes the ways in (SRV-006). A value of a newer version is kept.
public struct ServerSystem: RawRepresentable, Hashable, Codable, Sendable {
    /// `linux`, `windows`, `mac`, `nas`, or a value of a newer version.
    public var rawValue: String
    /// A system.
    public init(rawValue: String) { self.rawValue = rawValue }

    /// Linux and other Unix systems.
    public static let linux = ServerSystem(rawValue: "linux")
    /// Windows.
    public static let windows = ServerSystem(rawValue: "windows")
    /// macOS.
    public static let mac = ServerSystem(rawValue: "mac")
    /// A network drive or a cloud storage.
    public static let nas = ServerSystem(rawValue: "nas")

    /// The systems the editor offers.
    public static let all: [ServerSystem] = [.linux, .windows, .mac, .nas]

    /// "Linux", "Windows", "Mac", "NAS or Cloud".
    public var title: String {
        switch self {
        case .linux: loc("server.system.linux")
        case .windows: loc("server.system.windows")
        case .mac: loc("server.system.mac")
        case .nas: loc("server.system.nas")
        default: loc("server.system.other")
        }
    }

    /// The symbol of the rows.
    public var symbolName: String {
        switch self {
        case .windows: "pc"
        case .mac: "desktopcomputer"
        case .nas: "externaldrive.connected.to.line.below"
        default: "server.rack"
        }
    }

    /// The ways in a new server of this system starts with, the default first.
    public var suggestedWays: [ServerWayKind] {
        switch self {
        case .linux: [.ssh]
        case .windows: [.remoteDesktop, .smb]
        case .mac: [.smb, .screenSharing, .ssh]
        case .nas: [.smb, .webDAV]
        default: [.ssh]
        }
    }
}

/// How a server is entered (SRV-005). A kind of a newer version is kept, but not offered.
public struct ServerWayKind: RawRepresentable, Hashable, Codable, Sendable {
    /// `smb`, `nfs`, `webdav`, `ftp`, `ssh`, `rdp`, `vnc`, or a value of a newer version.
    public var rawValue: String
    /// A kind.
    public init(rawValue: String) { self.rawValue = rawValue }

    /// Files over SMB.
    public static let smb = ServerWayKind(rawValue: "smb")
    /// Files over NFS.
    public static let nfs = ServerWayKind(rawValue: "nfs")
    /// Files over WebDAV.
    public static let webDAV = ServerWayKind(rawValue: "webdav")
    /// Files over FTP (macOS mounts them read-only).
    public static let ftp = ServerWayKind(rawValue: "ftp")
    /// Terminal over SSH.
    public static let ssh = ServerWayKind(rawValue: "ssh")
    /// Remote Desktop.
    public static let remoteDesktop = ServerWayKind(rawValue: "rdp")
    /// Screen Sharing.
    public static let screenSharing = ServerWayKind(rawValue: "vnc")

    /// Every kind this version can connect with, in the order of the editor's menu.
    public static let all: [ServerWayKind] = [.smb, .webDAV, .nfs, .ftp, .ssh, .remoteDesktop, .screenSharing]

    /// Whether this version can connect with the kind.
    public var isKnown: Bool { Self.all.contains(self) }

    /// Whether the way shows files in MacExplorer; the other ways open their app.
    public var isFiles: Bool { self == .smb || self == .nfs || self == .webDAV || self == .ftp }

    /// "Files", "Terminal", "Remote Desktop", "Screen Sharing".
    public var title: String {
        switch self {
        case .smb, .nfs, .webDAV, .ftp: loc("server.way.files")
        case .ssh: loc("server.way.terminal")
        case .remoteDesktop: loc("server.way.remoteDesktop")
        case .screenSharing: loc("server.way.screenSharing")
        default: loc("server.way.unknown \(rawValue)")
        }
    }

    /// "Files (SMB)", "Files (FTP, read-only)", "Terminal (SSH)".
    public var detailedTitle: String {
        switch self {
        case .smb: loc("server.way.smb")
        case .nfs: loc("server.way.nfs")
        case .webDAV: loc("server.way.webdav")
        case .ftp: loc("server.way.ftp")
        case .ssh: loc("server.way.ssh")
        default: title
        }
    }

    /// The way as the subject of a sentence: "File access doesn't answer".
    var subjectTitle: String { isFiles ? loc("server.way.fileAccess") : title }

    /// The protocol of a file way, for telling two of them apart.
    var protocolName: String {
        switch self {
        case .webDAV: "WebDAV" // lint:allow name of the protocol
        default: rawValue.uppercased()
        }
    }

    /// The symbol of rows and buttons.
    public var symbolName: String {
        switch self {
        case .smb, .nfs, .webDAV, .ftp: "folder"
        case .ssh: "terminal"
        case .remoteDesktop: "display"
        case .screenSharing: "rectangle.on.rectangle"
        default: "questionmark.circle"
        }
    }

    /// The system a server entered this way probably runs.
    public var likelySystem: ServerSystem {
        switch self {
        case .remoteDesktop: .windows
        case .screenSharing: .mac
        case .smb, .nfs, .webDAV, .ftp: .nas
        default: .linux
        }
    }

    /// The port without an own one.
    public func defaultPort(isSecure: Bool) -> Int? {
        switch self {
        case .smb: 445
        case .nfs: 2049
        case .webDAV: isSecure ? 443 : 80
        case .ftp: 21
        case .ssh: 22
        case .remoteDesktop: 3389
        case .screenSharing: 5900
        default: nil
        }
    }
}

/// One way into a server: the kind with the details it needs. The first way of a server is its
/// default. There is no password: it stays in the keychain, in the SSH keys or in the other app.
public struct ServerWay: Hashable, Sendable, Identifiable {
    /// The identity.
    public var id: UUID
    /// The kind.
    public var kind: ServerWayKind
    /// The user name, when one was given.
    public var userName: String?
    /// The port, when it is not the usual one.
    public var port: Int?
    /// The share and folder ("photos/2026"), the export or the path of a WebDAV server, without
    /// slashes at the ends. Without a share SMB lists the shares.
    public var path: String
    /// WebDAV over https.
    public var isSecure: Bool
    /// The entry of `~/.ssh/config` Terminal connects with; its user, port and keys apply.
    public var sshAlias: String?
    /// Fields of a newer version, written back as they were read.
    var unknownFields: [String: SettingValue]

    /// A way in.
    public init(id: UUID = UUID(), kind: ServerWayKind, userName: String? = nil, port: Int? = nil, path: String = "", isSecure: Bool = true,
                sshAlias: String? = nil) {
        self.id = id
        self.kind = kind
        self.userName = userName
        self.port = port
        self.path = path
        self.isSecure = isSecure
        self.sshAlias = sshAlias
        unknownFields = [:]
    }

    /// The port the way uses.
    public var effectivePort: Int? { port ?? kind.defaultPort(isSecure: isSecure) }

    /// The address of a file way on `host`; `nil` for the other kinds.
    public func fileAddress(host: String) -> NetworkPathParser.Address? {
        let parts = path.split(separator: "/").map(String.init)
        // smb takes the domain of DOMAIN\user before a semicolon.
        let user = userName.flatMap { $0.isEmpty ? nil : $0 }
        switch kind {
        case .smb:
            return .init(scheme: "smb", host: host, port: port, user: user?.replacingOccurrences(of: "\\", with: ";"), share: parts.first,
                         innerPath: parts.dropFirst().joined(separator: "/"))
        case .nfs: return .init(scheme: "nfs", host: host, port: port, share: parts.first, innerPath: parts.dropFirst().joined(separator: "/"))
        case .webDAV: return .init(scheme: isSecure ? "https" : "http", host: host, port: port, user: user, innerPath: parts.joined(separator: "/"))
        case .ftp: return .init(scheme: "ftp", host: host, port: port, user: user, innerPath: parts.joined(separator: "/"))
        default: return nil
        }
    }

    /// The same way under a new identity.
    public func withNewID() -> ServerWay {
        var copy = self
        copy.id = UUID()
        return copy
    }
}

/// A server of the list (SRV-001): a name, an address and its ways in.
public struct ServerEntry: Hashable, Sendable, Identifiable {
    /// The identity.
    public var id: UUID
    /// The name in the list.
    public var name: String
    /// The host name or IP address.
    public var address: String
    /// What the server runs.
    public var system: ServerSystem
    /// The group, `nil` at the top level.
    public var groupID: UUID?
    /// The ways in by priority; the first one is the default.
    public var ways: [ServerWay]
    /// Fields of a newer version, written back as they were read.
    var unknownFields: [String: SettingValue]

    /// A server.
    public init(id: UUID = UUID(), name: String, address: String, system: ServerSystem, groupID: UUID? = nil, ways: [ServerWay]) {
        self.id = id
        self.name = name
        self.address = address
        self.system = system
        self.groupID = groupID
        self.ways = ways
        unknownFields = [:]
    }

    /// Whether two ways lead to the same place: a pasted address finds the way it names.
    public static func isSame(_ first: ServerWay, _ second: ServerWay) -> Bool {
        first.kind == second.kind && first.effectivePort == second.effectivePort && first.path.caseInsensitiveCompare(second.path) == .orderedSame
    }

    /// Whether the server has a way that leads to the same place.
    public func hasWay(like way: ServerWay) -> Bool { ways.contains { Self.isSame($0, way) } }

    /// The ways this version can connect with.
    public var usableWays: [ServerWay] { ways.filter(\.kind.isKnown) }
    /// The way a click uses.
    public var defaultWay: ServerWay? { usableWays.first }
    /// A way by identity.
    public func way(_ id: UUID) -> ServerWay? { ways.first { $0.id == id } }

    /// The title of a way: "Files", and "Files (WebDAV)" next to another file way. Two ways of
    /// one kind also tell their folder, user or port apart.
    public func title(of way: ServerWay) -> String {
        let others = usableWays.filter { $0.id != way.id }
        guard others.contains(where: { $0.kind.title == way.kind.title }) else { return way.kind.title }
        guard others.contains(where: { $0.kind == way.kind }) else { return way.kind.detailedTitle }
        let detail = Self.detail(of: way)
        return detail.isEmpty ? way.kind.detailedTitle : loc("server.way.withDetail \(way.kind.title) \(detail)")
    }

    /// The way as the subject of a sentence: "File access doesn't answer", not "Files doesn't
    /// answer"; next to another way of its title with what tells them apart.
    public func subject(of way: ServerWay) -> String {
        guard way.kind.isFiles else { return title(of: way) }
        let others = usableWays.filter { $0.id != way.id && $0.kind.isFiles }
        guard !others.isEmpty else { return way.kind.subjectTitle }
        let detail = others.contains { $0.kind == way.kind } ? Self.detail(of: way) : ""
        return loc("server.way.withDetail \(way.kind.subjectTitle) \(detail.isEmpty ? way.kind.protocolName : detail)")
    }

    /// What tells two ways of one kind apart.
    private static func detail(of way: ServerWay) -> String {
        [way.path, way.userName ?? "", way.effectivePort.map(String.init) ?? ""].first { !$0.isEmpty } ?? ""
    }

    /// The same server under new identities, for Duplicate.
    public func duplicated(name: String) -> ServerEntry {
        var copy = self
        copy.id = UUID()
        copy.name = name
        copy.ways = ways.map { $0.withNewID() }
        return copy
    }
}

/// A group of servers.
public struct ServerGroup: Hashable, Sendable, Identifiable {
    /// The identity.
    public var id: UUID
    /// The name.
    public var name: String
    /// Whether the navigation pane shows only the group itself.
    public var isCollapsed: Bool
    /// Fields of a newer version, written back as they were read.
    var unknownFields: [String: SettingValue]

    /// A group.
    public init(id: UUID = UUID(), name: String, isCollapsed: Bool = false) {
        self.id = id
        self.name = name
        self.isCollapsed = isCollapsed
        unknownFields = [:]
    }
}

// MARK: - Coding

extension ServerWay: Codable {
    private static let knownKeys: Set<String> = ["id", "kind", "user", "port", "path", "secure", "sshAlias"]

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: RuleCodingKey.self)
        self.init(
            id: c.value("id", default: UUID()), kind: try c.decode(ServerWayKind.self, forKey: RuleCodingKey("kind")),
            userName: c.value("user", default: nil), port: c.value("port", default: nil), path: c.value("path", default: ""),
            isSecure: c.value("secure", default: true), sshAlias: c.value("sshAlias", default: nil)
        )
        unknownFields = c.unknownFields(known: Self.knownKeys)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: RuleCodingKey.self)
        for (key, value) in unknownFields { try c.encode(value, forKey: RuleCodingKey(key)) }
        try c.encode(id, forKey: RuleCodingKey("id"))
        try c.encode(kind, forKey: RuleCodingKey("kind"))
        try c.encodeIfPresent(userName, forKey: RuleCodingKey("user"))
        try c.encodeIfPresent(port, forKey: RuleCodingKey("port"))
        if !path.isEmpty { try c.encode(path, forKey: RuleCodingKey("path")) }
        if kind == .webDAV || !isSecure { try c.encode(isSecure, forKey: RuleCodingKey("secure")) }
        try c.encodeIfPresent(sshAlias, forKey: RuleCodingKey("sshAlias"))
    }
}

extension ServerEntry: Codable {
    private static let knownKeys: Set<String> = ["id", "name", "address", "system", "group", "ways"]

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: RuleCodingKey.self)
        self.init(
            id: c.value("id", default: UUID()), name: c.value("name", default: ""), address: try c.decode(String.self, forKey: RuleCodingKey("address")),
            system: c.value("system", default: .linux), groupID: c.value("group", default: nil), ways: c.value("ways", default: [])
        )
        if name.isEmpty { name = address }
        unknownFields = c.unknownFields(known: Self.knownKeys)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: RuleCodingKey.self)
        for (key, value) in unknownFields { try c.encode(value, forKey: RuleCodingKey(key)) }
        try c.encode(id, forKey: RuleCodingKey("id"))
        try c.encode(name, forKey: RuleCodingKey("name"))
        try c.encode(address, forKey: RuleCodingKey("address"))
        try c.encode(system, forKey: RuleCodingKey("system"))
        try c.encodeIfPresent(groupID, forKey: RuleCodingKey("group"))
        try c.encode(ways, forKey: RuleCodingKey("ways"))
    }
}

extension ServerGroup: Codable {
    private static let knownKeys: Set<String> = ["id", "name", "isCollapsed"]

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: RuleCodingKey.self)
        self.init(id: try c.decode(UUID.self, forKey: RuleCodingKey("id")), name: c.value("name", default: ""), isCollapsed: c.value("isCollapsed", default: false))
        unknownFields = c.unknownFields(known: Self.knownKeys)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: RuleCodingKey.self)
        for (key, value) in unknownFields { try c.encode(value, forKey: RuleCodingKey(key)) }
        try c.encode(id, forKey: RuleCodingKey("id"))
        try c.encode(name, forKey: RuleCodingKey("name"))
        try c.encode(isCollapsed, forKey: RuleCodingKey("isCollapsed"))
    }
}
