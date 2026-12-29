import ExplorerCore
import Foundation
import NetFS

/// The network file systems of the protocol support matrix (DEV-051).
public enum NetworkFileSystem: String, Sendable, Hashable, CaseIterable {
    case smb
    case nfs
    case webdav
    case ftp
    case afp

    /// The file system bundle (`/System/Library/Filesystems/<name>.fs`).
    var bundleName: String {
        switch self {
        case .smb: "smbfs"
        case .nfs: "nfs"
        case .webdav: "webdav"
        case .ftp: "ftp"
        case .afp: "afpfs"
        }
    }

    /// The mount tool (`/sbin/mount_<name>`).
    var mountToolName: String {
        switch self {
        case .smb: "mount_smbfs"
        case .nfs: "mount_nfs"
        case .webdav: "mount_webdav"
        case .ftp: "mount_ftp"
        case .afp: "mount_afp"
        }
    }

    /// The file system of a URL scheme (`http`/`https` are WebDAV); `nil` for schemes that never mount.
    public init?(scheme: String) {
        switch scheme.lowercased() {
        case "smb", "cifs": self = .smb
        case "nfs": self = .nfs
        case "http", "https": self = .webdav
        case "ftp": self = .ftp
        case "afp": self = .afp
        default: return nil
        }
    }

    /// Whether the file system mounts read-only (FTP, DEV-051).
    public var isReadOnly: Bool { self == .ftp }
}

/// Which network file systems this Mac can mount (DEV-051), detected at run time by the presence
/// of `/System/Library/Filesystems/<fs>.fs` and `/sbin/mount_<fs>` (AFP is gone in macOS 27;
/// SFTP is never supported in 1.0).
public struct NetworkProtocolSupport: Sendable, Hashable {
    /// The file-system bundles (`/System/Library/Filesystems`).
    public var filesystemsDirectory: URL
    /// The mount tools (`/sbin`).
    public var toolsDirectory: URL

    public init(filesystemsDirectory: URL, toolsDirectory: URL) {
        self.filesystemsDirectory = filesystemsDirectory
        self.toolsDirectory = toolsDirectory
    }

    /// The system locations.
    public static func system() -> NetworkProtocolSupport {
        NetworkProtocolSupport(filesystemsDirectory: URL(fileURLWithPath: "/System/Library/Filesystems", isDirectory: true),
                               toolsDirectory: URL(fileURLWithPath: "/sbin", isDirectory: true))
    }

    /// Whether the file system is installed.
    public func isSupported(_ fileSystem: NetworkFileSystem) -> Bool {
        let manager = FileManager.default
        return manager.fileExists(atPath: filesystemsDirectory.appendingPathComponent(fileSystem.bundleName + ".fs").path) // posix-name: fixed file-system bundle name
            && manager.fileExists(atPath: toolsDirectory.appendingPathComponent(fileSystem.mountToolName).path) // posix-name: fixed mount tool name
    }

    /// Whether a URL scheme can be mounted here.
    public func isSupported(scheme: String) -> Bool {
        guard let fileSystem = NetworkFileSystem(scheme: scheme) else { return false }
        return isSupported(fileSystem)
    }

    /// "This kind of server isn't supported on this Mac." (DEV-051).
    public static var unsupportedMessage: String { loc("network.unsupportedServer") }
}

/// How the NetFS authentication UI is used (DEV-044, DEV-045, DEV-046).
public enum NetworkAuthenticationMode: String, Sendable, Hashable, CaseIterable {
    /// The system NetAuth dialog appears when needed (`kNAUIOptionAllowUI`).
    case allowUI
    /// No UI: Keychain and Kerberos credentials only (`kNAUIOptionNoUI`, reconnect at login).
    case noUI
    /// Always show the dialog and open a new session (`kNAUIOptionForceUI` +
    /// `kNetFSForceNewSessionKey`: Connect As…, Connect using different credentials).
    case forceUI
    /// Connect as guest (`kNetFSUseGuestKey`).
    case guest
}

/// The user and password handed to `NetFSMountURLAsync` (SRV-011).
public struct NetFSCredentials: Sendable, Hashable {
    /// The user name; it replaces the one of the URL.
    public var user: String
    /// The password; its description never shows it.
    public var password: ServerPassword

    public init(user: String, password: ServerPassword) {
        self.user = user
        self.password = password
    }
}

/// The open and mount options handed to `NetFSMountURLAsync`.
public struct NetFSMountOptions: Sendable, Hashable {
    /// `kNAUIOptionAllowUI`, `kNAUIOptionNoUI` or `kNAUIOptionForceUI`.
    public var uiOption: String
    /// `kNetFSForceNewSessionKey`.
    public var forcesNewSession: Bool
    /// `kNetFSUseGuestKey`.
    public var usesGuest: Bool
    /// `kNetFSSoftMountKey` (avoids hangs on dead servers).
    public var softMount: Bool
    /// `kNetFSAllowLoopbackKey` (tests against a loopback share).
    public var allowsLoopback: Bool
    /// `kNetFSMountAtMountDirKey`: mount exactly at the given path (tests).
    public var mountsAtMountDirectory: Bool
    /// A saved login (SRV-011); `nil`: the Keychain, Kerberos or the dialog.
    public var credentials: NetFSCredentials?

    public init(mode: NetworkAuthenticationMode, softMount: Bool = true, allowsLoopback: Bool = false, mountsAtMountDirectory: Bool = false,
                credentials: NetFSCredentials? = nil) {
        switch mode {
        case .allowUI: uiOption = NetFSKeys.allowUI
        case .noUI: uiOption = NetFSKeys.noUI
        case .forceUI: uiOption = NetFSKeys.forceUI
        case .guest: uiOption = NetFSKeys.noUI
        }
        forcesNewSession = mode == .forceUI
        usesGuest = mode == .guest
        self.softMount = softMount
        self.allowsLoopback = allowsLoopback
        self.mountsAtMountDirectory = mountsAtMountDirectory
        self.credentials = credentials
    }

    /// The open options dictionary.
    public var openOptions: [String: Any] {
        var options: [String: Any] = [NetFSKeys.uiOptionKey: uiOption]
        if forcesNewSession { options[NetFSKeys.forceNewSession] = true }
        if usesGuest { options[NetFSKeys.useGuest] = true }
        if allowsLoopback { options[NetFSKeys.allowLoopback] = true }
        return options
    }

    /// The mount options dictionary.
    public var mountOptions: [String: Any] {
        var options: [String: Any] = [:]
        if softMount { options[NetFSKeys.softMount] = true }
        if forcesNewSession { options[NetFSKeys.forceNewSession] = true }
        if mountsAtMountDirectory { options[NetFSKeys.mountAtMountDirectory] = true }
        return options
    }
}

/// The NetFS dictionary keys (the header defines them with `CFSTR`, which Swift does not import).
public enum NetFSKeys {
    /// `kNAUIOptionKey`.
    public static let uiOptionKey = "UIOption"
    /// `kNAUIOptionNoUI`.
    public static let noUI = "NoUI"
    /// `kNAUIOptionAllowUI`.
    public static let allowUI = "AllowUI"
    /// `kNAUIOptionForceUI`.
    public static let forceUI = "ForceUI"
    /// `kNetFSForceNewSessionKey`.
    public static let forceNewSession = "ForceNewSession"
    /// `kNetFSUseGuestKey`.
    public static let useGuest = "Guest"
    /// `kNetFSAllowLoopbackKey`.
    public static let allowLoopback = "AllowLoopback"
    /// `kNetFSSoftMountKey`.
    public static let softMount = "SoftMount"
    /// `kNetFSMountAtMountDirKey`.
    public static let mountAtMountDirectory = "MountAtMountDir"
}

/// A NetFS mount status other than success (`errno`, −128 for a cancelled dialog, `ENETFS*`).
public struct NetFSMountFailure: Error, Sendable, Hashable {
    /// The status NetFS reported.
    public var status: Int32
    public init(status: Int32) { self.status = status }
}

/// Mounts URLs through NetFS. Production: ``SystemNetFSMounter``; tests inject a fake that
/// records the options (DEV-045, DEV-046).
public protocol NetFSMounting: Sendable {
    /// Mounts `url` and returns the mount points; throws ``NetFSMountFailure``.
    func mount(_ url: URL, at mountPath: URL?, options: NetFSMountOptions) async throws -> [URL]
}

/// `NetFSMountURLAsync` with the system authentication UI. Credentials are entered in the NetAuth
/// dialog, come from the Keychain and Kerberos, or are the saved login of a server (SRV-011).
public struct SystemNetFSMounter: NetFSMounting {
    private let queue = DispatchQueue(label: "de.macexplorer.system.netfs")

    public init() {}

    public func mount(_ url: URL, at mountPath: URL?, options: NetFSMountOptions) async throws -> [URL] {
        let request = NetFSRequestBox()
        let queue = queue
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[URL], any Error>) in
                let open = NSMutableDictionary(dictionary: options.openOptions)
                let mount = NSMutableDictionary(dictionary: options.mountOptions)
                var requestID: AsyncRequestID?
                let status = NetFSMountURLAsync(url as CFURL, mountPath as CFURL?, options.credentials?.user as CFString?,
                                                options.credentials?.password.value as CFString?, open as CFMutableDictionary,
                                                mount as CFMutableDictionary, &requestID, queue) { @Sendable status, _, mountPoints in
                    if status == 0 {
                        let paths = (mountPoints as? [String]) ?? []
                        continuation.resume(returning: paths.map { URL(fileURLWithPath: $0, isDirectory: true) })
                    } else {
                        continuation.resume(throwing: NetFSMountFailure(status: status))
                    }
                }
                if status != 0 {
                    continuation.resume(throwing: NetFSMountFailure(status: status))
                } else {
                    request.set(requestID)
                }
            }
        } onCancel: {
            request.cancel()
        }
    }
}

/// Holds the NetFS request identifier for cancellation.
private final class NetFSRequestBox: @unchecked Sendable {
    // @unchecked: the identifier is an opaque pointer, read and written under `lock`.
    private let lock = NSLock()
    private var requestID: AsyncRequestID?
    private var cancelled = false

    func set(_ id: AsyncRequestID?) {
        let cancelNow = lock.withLock { () -> Bool in
            requestID = id
            return cancelled
        }
        if cancelNow, let id { NetFSMountURLCancel(id) }
    }

    func cancel() {
        let id = lock.withLock { () -> AsyncRequestID? in
            cancelled = true
            return requestID
        }
        if let id { NetFSMountURLCancel(id) }
    }
}

/// The result of a network mount.
public struct NetworkMountResult: Sendable, Hashable {
    /// The mount point of the share.
    public var mountPoint: URL
    /// Where the tab navigates: mount point + the address's inner path (DEV-044, DEV-050).
    public var navigationURL: URL
    /// The share was already mounted and is reused (`EEXIST`, DEV-053).
    public var wasAlreadyMounted: Bool
    /// The server refused the saved password; the user signed in another way (SRV-011).
    public var refusedPassword = false
}

/// Mounts and disconnects network shares (DEV-043, DEV-044, DEV-046, DEV-048, DEV-051,
/// DEV-052, DEV-053, DEV-201, DEVICES-G1).
public struct NetworkMounter: Sendable {
    /// The mounted shares right now (from ``VolumeList/mountedShares``).
    public typealias MountedSharesProvider = @Sendable () async -> [NetworkPathParser.MountedShare]
    /// The Local Network access state known from browsing.
    public typealias AccessProvider = @Sendable () async -> LocalNetworkAccess

    private let netFS: any NetFSMounting
    private let support: NetworkProtocolSupport
    private let unmounter: any VolumeUnmounting
    private let mountedShares: MountedSharesProvider
    private let localNetworkAccess: AccessProvider
    private let privacy: LocalNetworkPrivacyMonitor
    /// Checks the installed file systems off the cooperative pool.
    private let supportQueue = DeviceWorkQueue(label: "de.macexplorer.system.netfs.support")

    /// - Parameters:
    ///   - netFS, support, unmounter, mountedShares: the system services (tests inject fakes).
    ///   - localNetworkAccess: the Local Network access known so far; `nil` reads it from
    ///     `privacy` (what browsing and probes reported).
    ///   - privacy: receives a mount that failed because of Local Network privacy, so the
    ///     DEV-042 banner appears (DEV-201), and a successful mount of a local-network host,
    ///     which removes it again; tests inject their own monitor.
    public init(netFS: any NetFSMounting = SystemNetFSMounter(), support: NetworkProtocolSupport = .system(), unmounter: any VolumeUnmounting,
                mountedShares: @escaping MountedSharesProvider, localNetworkAccess: AccessProvider? = nil,
                privacy: LocalNetworkPrivacyMonitor = .shared) {
        self.netFS = netFS
        self.support = support
        self.unmounter = unmounter
        self.mountedShares = mountedShares
        self.localNetworkAccess = localNetworkAccess ?? { privacy.access }
        self.privacy = privacy
    }

    /// Mounts the share of an address and returns where to navigate. Already mounted shares
    /// are reused without a new mount. Throws ``ExplorerError`` mapped per DEV-053
    /// (`network(.userCancelled)` when the user cancelled the dialog: no alert).
    public func mount(_ address: NetworkPathParser.Address, mode: NetworkAuthenticationMode = .allowUI, credentials: NetFSCredentials? = nil,
                      mountDirectory: URL? = nil, allowsLoopback: Bool = false) async throws -> NetworkMountResult {
        guard let fileSystem = NetworkFileSystem(scheme: address.scheme), await isSupported(fileSystem) else {
            throw ExplorerError.network(.unsupportedServer, server: address.host)
        }
        guard let url = address.connectionURL else { throw ExplorerError.network(.invalidAddress, server: address.host) }
        if mode != .forceUI, let existing = NetworkPathParser.mountedFolder(for: address, mounts: await mountedShares()) {
            return NetworkMountResult(mountPoint: existing.mount.mountPoint, navigationURL: existing.folder, wasAlreadyMounted: true)
        }
        let options = NetFSMountOptions(mode: mode, allowsLoopback: allowsLoopback, mountsAtMountDirectory: mountDirectory != nil,
                                        credentials: credentials)
        do {
            let mountPoints = try await netFS.mount(url, at: mountDirectory, options: options)
            guard let mountPoint = mountPoints.first else { throw ExplorerError.network(.unreachable, server: address.host) }
            reportSuccessfulConnection(to: address.host)
            return NetworkMountResult(mountPoint: mountPoint, navigationURL: Self.appending(address.pathBelowConnection, to: mountPoint),
                                      wasAlreadyMounted: false)
        } catch let failure as NetFSMountFailure {
            if failure.status == EEXIST, let existing = NetworkPathParser.mountedFolder(for: address, mounts: await mountedShares()) {
                return NetworkMountResult(mountPoint: existing.mount.mountPoint, navigationURL: existing.folder, wasAlreadyMounted: true)
            }
            throw await mapError(failure.status, host: address.host, mode: mode)
        } catch is CancellationError {
            throw ExplorerError.network(.userCancelled, server: address.host)
        }
    }

    /// Parses and mounts a typed address (Connect to Server, the address bar). Remote-access
    /// schemes are not mounted (``RemoteAccessLauncher``); `\\?\` paths are rejected.
    ///
    /// `password` is the saved one of the address's user (SRV-011). It is tried without a dialog;
    /// when the server refuses it, the system's dialog asks and the result says so.
    public func mount(_ input: String, mode: NetworkAuthenticationMode = .allowUI, password: ServerPassword? = nil) async throws -> NetworkMountResult {
        switch NetworkPathParser.parse(input) {
        case .address(let address)?:
            if address.isHostOnly {
                // A computer with a user but no share: the system signs in and asks which share.
                if mode == .allowUI, address.scheme == "smb", let user = address.hostURL?.user(percentEncoded: false), !user.isEmpty {
                    return try await mountChosenShare(of: address, credentials: password.map { NetFSCredentials(user: user, password: $0) })
                }
                throw ExplorerError.network(.invalidAddress, server: address.host)
            }
            if mode == .allowUI, let password, let user = address.connectionURL?.user(percentEncoded: false), !user.isEmpty {
                return try await mount(address, credentials: NetFSCredentials(user: user, password: password))
            }
            return try await mount(address, mode: mode)
        case .remoteAccess?:
            throw ExplorerError(.unsupported, itemName: input)
        case .rejectedDevicePath?:
            throw ExplorerError(.invalidName, itemName: input, underlyingDescription: NetworkPathParser.devicePathMessage)
        case nil:
            if let scheme = input.split(separator: ":").first.map(String.init), !scheme.isEmpty, input.contains("://") {
                throw ExplorerError.network(.unsupportedServer, server: input)
            }
            throw ExplorerError.network(.invalidAddress, server: input)
        }
    }

    /// Mounts with a saved login first, then with the system's dialog when that did not sign in.
    private func mount(_ address: NetworkPathParser.Address, credentials: NetFSCredentials) async throws -> NetworkMountResult {
        do {
            return try await mount(address, mode: .noUI, credentials: credentials)
        } catch let error as ExplorerError where Self.asksAfterFailure(error) {
            var result = try await mount(address, mode: .allowUI)
            result.refusedPassword = Self.isRefusedLogin(error) && !result.wasAlreadyMounted
            return result
        }
    }

    /// Lets the system list the shares of a computer; the user chooses one in its dialog (SRV-003).
    private func mountChosenShare(of address: NetworkPathParser.Address, credentials: NetFSCredentials?) async throws -> NetworkMountResult {
        guard await isSupported(.smb), let url = address.hostURL else { throw ExplorerError.network(.unsupportedServer, server: address.host) }
        do {
            let mountPoints = try await netFS.mount(url, at: nil, options: NetFSMountOptions(mode: .allowUI, credentials: credentials))
            guard let mountPoint = mountPoints.first else { throw ExplorerError.network(.userCancelled, server: address.host) }
            reportSuccessfulConnection(to: address.host)
            return NetworkMountResult(mountPoint: mountPoint, navigationURL: mountPoint, wasAlreadyMounted: false)
        } catch let failure as NetFSMountFailure {
            throw await mapError(failure.status, host: address.host, mode: .allowUI)
        }
    }

    /// Whether the server refused user or password.
    static func isRefusedLogin(_ error: ExplorerError) -> Bool { error.kind == .network(.authenticationFailed) }

    /// Whether the system's dialog can help after a login without one: not when the user gave up
    /// or the server does not answer.
    static func asksAfterFailure(_ error: ExplorerError) -> Bool {
        switch error.kind {
        case .cancelled, .privacyDenied, .timeout, .network(.userCancelled), .network(.unreachable), .network(.unsupportedServer), .network(.invalidAddress): false
        default: true
        }
    }

    /// Opens a new authenticated session to a computer with the NetAuth dialog (Connect As…,
    /// DEVICES-G1): `smb://host` with `kNAUIOptionForceUI` and `kNetFSForceNewSessionKey`; the
    /// system share picker lets the user choose a share, whose mount point is returned.
    public func connectAs(host: String) async throws -> [URL] {
        guard await isSupported(.smb), let url = NetworkPathParser.Address(scheme: "smb", host: host).hostURL else {
            throw ExplorerError.network(.unsupportedServer, server: host)
        }
        do {
            let mountPoints = try await netFS.mount(url, at: nil, options: NetFSMountOptions(mode: .forceUI))
            if !mountPoints.isEmpty { reportSuccessfulConnection(to: host) }
            return mountPoints
        } catch let failure as NetFSMountFailure {
            throw await mapError(failure.status, host: host, mode: .forceUI)
        }
    }

    /// Unmounts network volumes (Disconnect, Eject on a network volume, DEVICES-G1). The saved
    /// mapping is removed by the caller only for Disconnect (DEV-048). Failures are collected
    /// into one aggregated error per volume.
    public func disconnect(_ volumes: [VolumeRecord], force: Bool = false) async -> [VolumeID: ExplorerError] {
        var failures: [VolumeID: ExplorerError] = [:]
        for volume in volumes where volume.isNetworkVolume {
            do {
                try await unmounter.unmount(at: volume.mountPoint, force: force)
            } catch {
                failures[volume.id] = ExplorerError(error, url: volume.mountPoint)
            }
        }
        return failures
    }

    /// Whether this Mac can mount a network file system (DEV-051).
    public func isSupported(_ fileSystem: NetworkFileSystem) async -> Bool {
        let support = support
        return await supportQueue.perform { support.isSupported(fileSystem) }
    }

    // MARK: Errors (DEV-053, DEV-201)

    /// Maps a NetFS status for `host`. A Local Network denial is also reported to the privacy
    /// monitor, which shows the DEV-042 banner (DEV-201).
    func mapError(_ status: Int32, host: String, mode: NetworkAuthenticationMode) async -> ExplorerError {
        let access = await localNetworkAccess()
        if Self.indicatesLocalNetworkDenial(status: status, host: host, knownAccess: access) {
            privacy.report(.denied(.mount))
            return ExplorerError(.privacyDenied, itemName: host, domain: "NetFS", code: Int(status),
                                 posixCode: status > 0 ? status : nil, underlyingDescription: LocalNetworkAccess.bannerText)
        }
        return Self.error(forStatus: status, host: host, mode: mode)
    }

    /// A new mount of a host on the local network worked, so Local Network access is granted:
    /// the privacy monitor hears it (the DEV-042 banner of an earlier denial disappears, and a
    /// later `EHOSTUNREACH` is a plain network error again). Loopback and public hosts prove
    /// nothing about Local Network access and are not reported.
    private func reportSuccessfulConnection(to host: String) {
        guard LocalNetworkPrivacy.isLocalNetworkHost(host), privacy.access != .granted else { return }
        privacy.report(.granted(.mount))
    }

    /// The error of a NetFS status (DEV-053).
    public static func error(forStatus status: Int32, host: String, mode: NetworkAuthenticationMode = .allowUI) -> ExplorerError {
        if mode == .guest, status == EAUTH || status == EACCES || status == EPERM {
            return ExplorerError.network(.guestAccessDenied, server: host, posixCode: status)
        }
        switch status {
        case -128, ECANCELED:
            return ExplorerError.network(.userCancelled, server: host, posixCode: status > 0 ? status : nil)
        case -5045, -5046, -5999:
            return ExplorerError(.network(.authenticationFailed), itemName: host, domain: "NetFS", code: Int(status))
        case -5998:
            return ExplorerError(.notFound, itemName: host, domain: "NetFS", code: Int(status))
        case -5997, -5996:
            return ExplorerError(.network(.unsupportedServer), itemName: host, domain: "NetFS", code: Int(status))
        default:
            guard status > 0 else {
                return ExplorerError(.network(.unreachable), itemName: host, domain: "NetFS", code: Int(status))
            }
            var error = ExplorerError.posix(status, itemName: host, context: .networkConnection)
            if case .network = error.kind {} else if error.kind == .timeout || error.kind == .notFound {
                error.kind = .network(.unreachable)
            }
            return error
        }
    }

    /// Whether a failed mount means Local Network access is denied (DEV-201): the DNS-SD policy
    /// code, or `EHOSTUNREACH` for a host on the local network while access is not known to be
    /// granted. Public hosts never count.
    public static func indicatesLocalNetworkDenial(status: Int32, host: String, knownAccess: LocalNetworkAccess) -> Bool {
        if status == dnsServicePolicyDenied { return true }
        guard LocalNetworkAddress.isLocal(host) else { return false }
        return status == EHOSTUNREACH && knownAccess != .granted
    }

    // MARK: Helpers

    static func appending(_ innerPath: String, to mountPoint: URL) -> URL {
        var url = mountPoint
        for part in innerPath.split(separator: "/") { url.append(component: String(part)) }
        return url
    }

    // MARK: Texts

    /// "Connecting to “server”…" (DEV-044).
    public static func connectingText(server: String) -> String { loc("network.connecting \(server)") }
    /// "There are open files on “share”. Disconnecting can lose unsaved changes. Disconnect anyway?" (DEV-048).
    public static func openFilesWarning(share: String) -> String { loc("network.disconnect.openFiles \(share)") }
    /// [Disconnect] (destructive).
    public static var disconnectButtonTitle: String { loc("network.disconnect.button") }
    /// "Disconnect the shares mounted as “Guest”?" (DEV-046).
    public static var guestDisconnectQuestion: String { loc("network.guest.disconnectQuestion") }
    /// The help tag of Disconnect vs Eject (DEV-048).
    public static var disconnectHelp: String { loc("network.disconnect.help") }
    /// The help tag of Eject on a network volume (DEV-048).
    public static var ejectHelp: String { loc("network.eject.help") }
}
