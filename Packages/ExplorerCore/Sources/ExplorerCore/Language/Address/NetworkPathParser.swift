import Foundation

/// Parses and formats network addresses: Windows UNC paths, WebDAV UNC forms, `smb://`,
/// `cifs://`, `afp://`, `nfs://`, `ftp://`, `http(s)://` and the remote-access schemes
/// `vnc://`, `rdp://`, `ssh://` (DEV-050, NAV-049, DEVICES-G5).
///
/// Conversions (DEV-050):
///
/// | Input | Result |
/// |---|---|
/// | `\\host\share\p` | `smb://host/share` + `p` |
/// | `\\host@SSL@port\DavWWWRoot\p` | `https://host:port/p` |
/// | `\\host@port\DavWWWRoot\p` | `http://host:port/p` |
/// | `\\host\DavWWWRoot\p` | `http://host/p` |
/// | `file://host/share` | `smb://host/share` |
/// | `cifs://host/share` | `smb://host/share` |
/// | `\\?\…`, `\\.\…` | rejected (Windows device paths) |
///
/// The parser is pure; mounting is ExplorerSystem's `NetworkMounter`.
public enum NetworkPathParser {
    /// A parsed network location.
    public struct Address: Hashable, Sendable {
        /// `smb`, `afp`, `nfs`, `ftp`, `http` or `https` (the last two are WebDAV).
        public var scheme: String
        /// The server name or address.
        public var host: String
        /// The port, when given.
        public var port: Int?
        /// The user name of `user@host`, when given.
        public var user: String?
        /// The share (SMB, AFP) or export (NFS); `nil` for WebDAV, FTP and host-only addresses.
        public var share: String?
        /// The path below the share or the server root, `/`-separated, without leading or
        /// trailing slash (percent-decoded).
        public var innerPath: String

        /// An address; the scheme is stored lowercased.
        public init(scheme: String, host: String, port: Int? = nil, user: String? = nil, share: String? = nil, innerPath: String = "") {
            self.scheme = scheme.lowercased()
            self.host = host
            self.port = port
            self.user = user
            self.share = share
            self.innerPath = innerPath
        }

        /// The share or export and the path below it, in order.
        var pathParts: [String] { (share.map { [$0] } ?? []) + innerPath.split(separator: "/").map(String.init) }

        /// Whether the address is a WebDAV location (`http`/`https`).
        public var isWebDAV: Bool { scheme == "http" || scheme == "https" }

        /// Whether the scheme mounts shares (SMB, AFP, NFS) rather than a server root.
        public var usesShares: Bool { scheme == "smb" || scheme == "afp" || scheme == "nfs" }

        /// Only a server was given (`\\server`, `smb://server`): the tab shows its shares.
        public var isHostOnly: Bool { usesShares && share == nil }

        /// The server URL (`smb://server`).
        public var hostURL: URL? { NetworkPathParser.makeURL(scheme: scheme, user: user, host: host, port: port, components: []) }

        /// The URL to mount: the share for SMB/AFP/NFS, the server root for WebDAV and FTP;
        /// `nil` for host-only addresses.
        public var mountURL: URL? {
            if usesShares {
                guard let share else { return nil }
                return NetworkPathParser.makeURL(scheme: scheme, user: user, host: host, port: port, components: [share])
            }
            return NetworkPathParser.makeURL(scheme: scheme, user: user, host: host, port: port, components: [], trailingSlash: true)
        }

        /// The complete URL including the inner path (`smb://host/share/sub/dir`,
        /// `https://host:443/p`).
        public var fullURL: URL? {
            var components: [String] = []
            if let share { components.append(share) }
            components.append(contentsOf: innerPath.split(separator: "/").map(String.init))
            return NetworkPathParser.makeURL(scheme: scheme, user: user, host: host, port: port, components: components,
                                             trailingSlash: components.isEmpty && !usesShares)
        }

        /// Whether the system mounts exactly the folder the address names: a WebDAV collection
        /// (`https://cloud/remote.php/dav/files/me` has no usable server root) and an NFS export
        /// (`nfs://nas/volume1/media`). SMB and AFP mount the share, FTP the server root.
        public var mountsNamedFolder: Bool { isWebDAV || scheme == "nfs" }

        /// The URL a complete address is connected with: ``fullURL`` where the system mounts the
        /// named folder itself, else ``mountURL``.
        public var connectionURL: URL? { mountsNamedFolder && !isHostOnly ? fullURL : mountURL }

        /// The path below the mount point of ``connectionURL`` that the address names.
        public var pathBelowConnection: String { mountsNamedFolder ? "" : innerPath }

        /// The UNC form (`\\host\share\p`, `\\host@SSL@443\DavWWWRoot\p`), where one exists.
        public var uncPath: String? {
            var hostPart = host
            switch scheme {
            case "smb":
                break
            case "https":
                hostPart += "@SSL"
                if let port { hostPart += "@\(port)" }
            case "http":
                if let port { hostPart += "@\(port)" }
            default:
                return nil
            }
            var parts = ["\\\\" + hostPart]
            if isWebDAV { parts.append("DavWWWRoot") }
            if let share { parts.append(share) }
            parts.append(contentsOf: innerPath.split(separator: "/").map(String.init))
            return parts.joined(separator: "\\")
        }
    }

    /// The outcome of ``parse(_:)``.
    public enum Result: Hashable, Sendable {
        /// A file-sharing address (mount or host).
        case address(Address)
        /// A remote-access address that opens its handler app instead of mounting (DEVICES-G5).
        case remoteAccess(URL)
        /// `\\?\` and `\\.\` Windows device paths (see ``devicePathMessage``).
        case rejectedDevicePath
    }

    /// Schemes that mount file shares.
    public static let fileSharingSchemes: Set<String> = ["smb", "cifs", "afp", "nfs", "ftp", "http", "https", "file"]
    /// Schemes that open a remote-access app.
    public static let remoteAccessSchemes: Set<String> = ["vnc", "rdp", "ssh"]

    /// Whether `input` starts like a UNC path (`\\`).
    public static func isUNC(_ input: String) -> Bool { input.hasPrefix("\\\\") }

    /// Parses a network address; `nil` when `input` is not one.
    public static func parse(_ input: String) -> Result? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if isUNC(text) { return parseUNC(text) }
        guard let colon = text.firstIndex(of: ":") else { return nil }
        let scheme = text[..<colon].lowercased()
        if remoteAccessSchemes.contains(scheme) {
            if let url = URL(string: text) { return .remoteAccess(url) }
            // `rdp://full%20address=s:host` carries colons that are not a port.
            let body = text[text.index(after: colon)...].replacingOccurrences(of: ":", with: "%3A")
            return URL(string: scheme + ":" + body).map { .remoteAccess($0) }
        }
        guard fileSharingSchemes.contains(scheme) else { return nil }
        return parseURL(text, scheme: scheme)
    }

    /// "Windows device paths aren’t supported on macOS." (DEV-050).
    public static var devicePathMessage: String { loc("address.error.devicePath") }

    /// "There’s no app on this Mac to open “vnc://…”." (DEVICES-G5).
    public static func noHandlerMessage(for address: String) -> String {
        loc("address.remote.noHandler \(address)")
    }

    // MARK: - UNC

    static func parseUNC(_ text: String) -> Result? {
        let body = text.dropFirst(2)
        if body.hasPrefix("?\\") || body.hasPrefix(".\\") || body.hasPrefix("?/") || body.hasPrefix("./") || body == "?" || body == "." {
            return .rejectedDevicePath
        }
        let parts = body.split(whereSeparator: { $0 == "\\" || $0 == "/" }).map(String.init)
        guard let hostSpec = parts.first else { return nil }
        var hostPieces = hostSpec.split(separator: "@", omittingEmptySubsequences: true).map(String.init)
        guard !hostPieces.isEmpty else { return nil }
        let host = hostPieces.removeFirst()
        var isSSL = false
        var port: Int?
        for piece in hostPieces {
            if piece.caseInsensitiveCompare("SSL") == .orderedSame {
                isSSL = true
            } else if let number = Int(piece) {
                port = number
            }
        }
        var rest = Array(parts.dropFirst())
        let hasDavRoot = rest.first.map { $0.caseInsensitiveCompare("DavWWWRoot") == .orderedSame } ?? false
        if hasDavRoot || isSSL || port != nil {
            if hasDavRoot { rest.removeFirst() }
            return .address(Address(scheme: isSSL ? "https" : "http", host: host, port: port, innerPath: rest.joined(separator: "/")))
        }
        guard let share = rest.first else {
            return .address(Address(scheme: "smb", host: host))
        }
        return .address(Address(scheme: "smb", host: host, share: share, innerPath: rest.dropFirst().joined(separator: "/")))
    }

    // MARK: - URLs

    static func parseURL(_ text: String, scheme: String) -> Result? {
        guard let components = URLComponents(string: text) ?? URLComponents(string: text.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? text) else {
            return nil
        }
        let host = components.host.map { $0.removingPercentEncoding ?? $0 } ?? ""
        let pathParts = components.path.split(separator: "/").map(String.init)
        let user = components.user
        let port = components.port
        switch scheme {
        case "file":
            // file://server/share → smb://server/share; file:///path and file://localhost/path are local.
            guard !host.isEmpty, host.lowercased() != "localhost" else { return nil }
            return shareAddress(scheme: "smb", host: host, port: port, user: user, parts: pathParts)
        case "cifs", "smb":
            guard !host.isEmpty else { return nil }
            return shareAddress(scheme: "smb", host: host, port: port, user: user, parts: pathParts)
        case "afp", "nfs":
            guard !host.isEmpty else { return nil }
            return shareAddress(scheme: scheme, host: host, port: port, user: user, parts: pathParts)
        case "ftp", "http", "https":
            guard !host.isEmpty else { return nil }
            return .address(Address(scheme: scheme, host: host, port: port, user: user, innerPath: pathParts.joined(separator: "/")))
        default:
            return nil
        }
    }

    static func shareAddress(scheme: String, host: String, port: Int?, user: String?, parts: [String]) -> Result {
        guard let share = parts.first else {
            return .address(Address(scheme: scheme, host: host, port: port, user: user))
        }
        return .address(Address(scheme: scheme, host: host, port: port, user: user, share: share, innerPath: parts.dropFirst().joined(separator: "/")))
    }

    static func makeURL(scheme: String, user: String?, host: String, port: Int?, components: [String], trailingSlash: Bool = false) -> URL? {
        let hostAllowed = CharacterSet.urlHostAllowed.subtracting(CharacterSet(charactersIn: "%"))
        let pathAllowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/%;?#"))
        var text = scheme + "://"
        if let user, !user.isEmpty {
            text += (user.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? user) + "@"
        }
        let hostPart = host.contains(":") && !host.hasPrefix("[") ? "[" + host + "]" : host
        text += hostPart.addingPercentEncoding(withAllowedCharacters: hostAllowed) ?? hostPart
        if let port { text += ":\(port)" }
        for component in components {
            text += "/" + (component.addingPercentEncoding(withAllowedCharacters: pathAllowed) ?? component)
        }
        if trailingSlash, components.isEmpty { text += "/" }
        return URL(string: text)
    }

    // MARK: - Mounted shares

    /// A mounted network volume: its mount point and `volumeURLForRemounting`.
    public struct MountedShare: Hashable, Sendable {
        /// The mount point (`/Volumes/share`).
        public var mountPoint: URL
        /// The URL the volume was mounted from (`smb://server/share`).
        public var remountURL: URL

        /// A mounted share.
        public init(mountPoint: URL, remountURL: URL) {
            self.mountPoint = mountPoint
            self.remountURL = remountURL
        }
    }

    /// The local folder of `address` when its share is already mounted (NAV-049): mount point +
    /// inner path. Scheme family, host and share compare case-insensitively; the user is ignored,
    /// and the port unless both name one.
    public static func mountedURL(for address: Address, mounts: [MountedShare]) -> URL? {
        mountedFolder(for: address, mounts: mounts)?.folder
    }

    /// The mounted share that contains `address`, with the local folder the address names.
    public static func mountedFolder(for address: Address, mounts: [MountedShare]) -> (mount: MountedShare, folder: URL)? {
        for mount in mounts {
            guard case .address(let mounted)? = parse(mount.remountURL.absoluteString) else { continue }
            guard mounted.scheme == address.scheme, mounted.host.caseInsensitiveCompare(address.host) == .orderedSame else { continue }
            if let port = address.port, let mountedPort = mounted.port, port != mountedPort { continue }
            // A host-only address names no folder.
            guard !address.isHostOnly else { continue }
            let mountedParts = mounted.pathParts.map { $0.lowercased() }
            let parts = address.pathParts
            guard !mounted.isHostOnly, parts.count >= mountedParts.count, zip(parts, mountedParts).allSatisfy({ $0.lowercased() == $1 }) else { continue }
            var url = mount.mountPoint
            for part in parts.dropFirst(mountedParts.count) {
                url.append(component: part)
            }
            return (mount, url)
        }
        return nil
    }

    /// How network paths are shown (`navigation.addressBar.networkPathStyle`).
    public enum PathStyle: String, Hashable, Codable, Sendable, CaseIterable {
        /// `smb://server/share/sub` (default).
        case url
        /// `\\server\share\sub`.
        case unc
    }

    /// The network form of a local path on a mounted share (breadcrumb edit text, Copy as Path,
    /// `edit.copyAsUNCPath`), or `nil` when `fileURL` is not on a mounted network share.
    public static func networkPath(for fileURL: URL, mounts: [MountedShare], style: PathStyle) -> String? {
        let path = fileURL.standardizedFileURL.path(percentEncoded: false)
        for mount in mounts {
            let root = mount.mountPoint.standardizedFileURL.path(percentEncoded: false)
            let normalizedRoot = root.hasSuffix("/") ? String(root.dropLast()) : root
            guard path == normalizedRoot || path.hasPrefix(normalizedRoot + "/") else { continue }
            guard case .address(var address)? = parse(mount.remountURL.absoluteString) else { continue }
            let relative = String(path.dropFirst(normalizedRoot.count)).split(separator: "/").map(String.init)
            let inner = (address.innerPath.split(separator: "/").map(String.init) + relative).joined(separator: "/")
            address.innerPath = inner
            address.user = nil
            switch style {
            case .url:
                return address.fullURL.map { $0.absoluteString.removingPercentEncoding ?? $0.absoluteString }
            case .unc:
                return address.uncPath ?? address.fullURL?.absoluteString
            }
        }
        return nil
    }
}
