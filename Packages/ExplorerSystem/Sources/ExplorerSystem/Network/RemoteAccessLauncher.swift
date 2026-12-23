import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// The workspace calls of remote access (opening URLs and files with apps). Production:
/// ``SystemRemoteAccessWorkspace`` (`NSWorkspace`); tests inject a recording fake.
public protocol RemoteAccessWorkspace: Sendable {
    /// Opens a URL with its default handler.
    func open(_ url: URL) async throws
    /// Opens URLs or files with a specific app.
    func open(_ urls: [URL], withApplicationAt application: URL) async throws
    /// The app with a bundle identifier, if installed.
    func applicationURL(bundleIdentifier: String) -> URL?
    /// The default app for a URL (`urlForApplication(toOpen:)`), if any.
    func defaultApplication(toOpen url: URL) -> URL?
    /// The apps that open files of a type.
    func applications(toOpen contentType: UTType) -> [URL]
}

/// `NSWorkspace`.
public struct SystemRemoteAccessWorkspace: RemoteAccessWorkspace {
    public init() {}

    public func open(_ url: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        _ = try await NSWorkspace.shared.open(url, configuration: configuration)
    }

    public func open(_ urls: [URL], withApplicationAt application: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        _ = try await NSWorkspace.shared.open(urls, withApplicationAt: application, configuration: configuration)
    }

    public func applicationURL(bundleIdentifier: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    public func defaultApplication(toOpen url: URL) -> URL? {
        NSWorkspace.shared.urlForApplication(toOpen: url)
    }

    public func applications(toOpen contentType: UTType) -> [URL] {
        NSWorkspace.shared.urlsForApplications(toOpen: contentType)
    }
}

/// Why a remote-access action could not start.
public enum RemoteAccessFailure: Error, Sendable, Hashable {
    /// No app opens the address ("There's no app on this Mac to open “vnc://…”.", DEVICES-G5).
    case noHandler(String)
    /// No RDP client is installed ("To connect with Remote Desktop, install Windows App.").
    case noRemoteDesktopClient
    /// The app failed to open.
    case openFailed(ExplorerError)

    /// The alert text.
    public var message: String {
        switch self {
        case .noHandler(let address): NetworkPathParser.noHandlerMessage(for: address)
        case .noRemoteDesktopClient: loc("remote.rdp.noClient")
        case .openFailed(let error): error.localizedDescription
        }
    }
}

/// The kinds of alias Create Alias offers on a computer with remote capabilities (DEVICES-G5).
public enum RemoteAliasKind: String, Sendable, Hashable, CaseIterable {
    /// An `.inetloc` to `smb://host` (the computer's shares, the default).
    case shares
    /// A Screen Sharing `.vncloc` (plist with `URL = vnc://host`).
    case screenSharing
    /// A persistent Remote Desktop `.rdp` file.
    case remoteDesktop

    /// The popover choice.
    public var localizedTitle: String {
        switch self {
        case .shares: loc("remote.alias.shares")
        case .screenSharing: loc("remote.alias.screenSharing")
        case .remoteDesktop: loc("remote.alias.remoteDesktop")
        }
    }
}

/// Screen Sharing, Remote Desktop and remote-access addresses (DEVICES-G2, DEVICES-G3,
/// DEVICES-G5). MacExplorer never handles a password: authentication happens in the client app.
public struct RemoteAccessLauncher: Sendable {
    /// The Screen Sharing app (`/System/Applications/Utilities/Screen Sharing.app`).
    public static let screenSharingBundleIdentifier = "com.apple.ScreenSharing"
    /// Microsoft's Windows App (Remote Desktop client).
    public static let windowsAppBundleIdentifier = "com.microsoft.rdc.macos"
    /// The RDP document type.
    public static let rdpContentType = UTType("com.microsoft.uti.rdpfile") ?? UTType(filenameExtension: "rdp") ?? .data
    /// The App Store page of Windows App (product ID 1295203466, verify).
    public static let windowsAppStoreURL = URL(string: "macappstore://apps.apple.com/app/id1295203466")!
    /// The default VNC port.
    public static let defaultVNCPort: UInt16 = 5900
    /// More hosts than this ask for confirmation.
    public static let confirmationThreshold = 4

    private let workspace: any RemoteAccessWorkspace
    private let temporaryDirectory: URL
    private let fileQueue = DeviceWorkQueue(label: "de.macexplorer.system.rdpfiles")

    /// - Parameters:
    ///   - workspace: Opens URLs and files.
    ///   - temporaryDirectory: Where temporary `.rdp` files are written
    ///     (`~/Library/Caches/de.macexplorer.MacExplorer/RDP` in the app); emptied at launch.
    public init(workspace: any RemoteAccessWorkspace = SystemRemoteAccessWorkspace(), temporaryDirectory: URL) {
        self.workspace = workspace
        self.temporaryDirectory = temporaryDirectory
    }

    /// The default temporary folder inside a caches directory.
    public static func defaultTemporaryDirectory(cachesDirectory: URL) -> URL {
        cachesDirectory.appendingPathComponent("de.macexplorer.MacExplorer", isDirectory: true).appendingPathComponent("RDP", isDirectory: true)
    }

    // MARK: Screen Sharing (DEVICES-G2)

    /// `vnc://[user@]host[:port]`: the port only when it is not 5900, IPv6 addresses in
    /// brackets, the user of the current SMB session prefilled, never a password.
    public static func screenSharingURL(host: String, port: UInt16? = nil, user: String? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = "vnc"
        var hostPart = host
        while hostPart.hasSuffix(".") { hostPart.removeLast() }
        if hostPart.contains(":"), !hostPart.hasPrefix("[") { hostPart = "[" + hostPart + "]" }
        components.percentEncodedHost = hostPart.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed.union(CharacterSet(charactersIn: "[]:")))
        if let port, port != defaultVNCPort { components.port = Int(port) }
        if let user, !NetworkHostConnectionStatus.isGuestUser(user) { components.user = user }
        return components.url
    }

    /// The Share Screen URL of a discovered host (resolved `_rfb._tcp` endpoint, else its host).
    public static func screenSharingURL(for host: DiscoveredHost, endpoint: ResolvedEndpoint?, sessionUser: String?) -> URL? {
        let target = endpoint?.hostName ?? host.connectionHost
        return screenSharingURL(host: target, port: endpoint?.port, user: sessionUser)
    }

    /// Whether opening `count` sessions asks first ("Open N screen sharing sessions?").
    public static func needsConfirmation(forSessionCount count: Int) -> Bool { count > confirmationThreshold }

    /// "Open N screen sharing sessions?"
    public static func confirmationQuestion(count: Int) -> String { loc("remote.screenSharing.confirm \(count)") }

    /// Opens screen-sharing sessions: with the system default `vnc` handler, or always with
    /// Screen Sharing (`integrations.screenSharingApp` = screenSharing), bypassing third-party
    /// handlers.
    public func shareScreen(_ urls: [URL], app: AppSettings.ScreenSharingApp) async throws(RemoteAccessFailure) {
        for url in urls {
            do {
                switch app {
                case .systemDefault:
                    guard workspace.defaultApplication(toOpen: url) != nil else { throw RemoteAccessFailure.noHandler(url.absoluteString) }
                    try await workspace.open(url)
                case .screenSharing:
                    guard let application = workspace.applicationURL(bundleIdentifier: Self.screenSharingBundleIdentifier) else {
                        throw RemoteAccessFailure.noHandler(url.absoluteString)
                    }
                    try await workspace.open([url], withApplicationAt: application)
                }
            } catch let failure as RemoteAccessFailure {
                throw failure
            } catch {
                throw .openFailed(ExplorerError(error, url: url))
            }
        }
    }

    /// "Share Screen…".
    public static var shareScreenTitle: String { loc("remote.screenSharing.title") }
    /// "This computer doesn't offer screen sharing." (disabled command-bar button).
    public static var screenSharingUnavailableTooltip: String { loc("remote.screenSharing.unavailable") }
    /// "Share screen of “Alex's Mac mini”".
    public static func shareScreenAccessibilityLabel(host: String) -> String { loc("remote.screenSharing.a11y \(host)") }
    /// The SF Symbol (fallback `display`).
    public static let shareScreenSymbol = "rectangle.inset.filled.and.person.filled"

    // MARK: Remote Desktop (DEVICES-G3)

    /// The installed RDP client: Windows App, else any app for `.rdp` files.
    public func remoteDesktopClient() -> URL? {
        workspace.applicationURL(bundleIdentifier: Self.windowsAppBundleIdentifier) ?? workspace.applications(toOpen: Self.rdpContentType).first
    }

    /// The `.rdp` file text (UTF-8, CRLF): `full address:s:host[:port]`,
    /// `prompt for credentials on client:i:1`, `username:s:DOMAIN\user` when known.
    ///
    /// Line breaks and control characters are dropped: a value cannot add a setting to the file.
    public static func rdpFileContents(host: String, port: UInt16? = nil, user: String? = nil, domain: String? = nil) -> String {
        func singleLine(_ value: String) -> String {
            String(String.UnicodeScalarView(value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) }))
        }
        var address = singleLine(host)
        if address.contains(":"), !address.hasPrefix("[") { address = "[" + address + "]" }
        if let port, port != 3389 { address += ":\(port)" }
        var lines = ["full address:s:\(address)", "prompt for credentials on client:i:1"]
        if let user, !user.isEmpty, !NetworkHostConnectionStatus.isGuestUser(user) {
            let name = domain.map { $0.isEmpty ? user : $0 + "\\" + user } ?? user
            lines.append("username:s:\(singleLine(name))")
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// The fallback URL `rdp://full%20address=s:host:3389`, with the colons percent-encoded
    /// (`rdp://full%20address=s%3Ahost%3A3389`) because a strict URL parser reads them as a port.
    public static func rdpURL(host: String, port: UInt16 = 3389) -> URL? {
        let value = "s:\(host):\(port)".addingPercentEncoding(withAllowedCharacters: rdpValueAllowed) ?? "s:\(host):\(port)"
        return URL(string: "rdp://full%20address=" + value)
    }

    /// The characters kept unencoded in an `rdp:` parameter value.
    private static let rdpValueAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~[]"))

    /// Connects with Remote Desktop: writes a temporary `.rdp` file and opens it with the
    /// client; falls back to the `rdp://` URL.
    @discardableResult
    public func remoteDesktop(host: String, port: UInt16? = nil, user: String? = nil, domain: String? = nil) async throws(RemoteAccessFailure) -> URL {
        guard let client = remoteDesktopClient() else { throw .noRemoteDesktopClient }
        let directory = temporaryDirectory
        let file = directory.appendingPathComponent(Self.fileName(forHost: host) + ".rdp", isDirectory: false) // posix-name: host reduced to [A-Za-z0-9._-]
        let contents = Data(Self.rdpFileContents(host: host, port: port, user: user, domain: domain).utf8)
        do {
            try await fileQueue.run {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try contents.write(to: file, options: .atomic)
            }
            try await workspace.open([file], withApplicationAt: client)
            return file
        } catch {
            Log.system.info("Opening the RDP file failed, trying the rdp URL: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
        guard let url = Self.rdpURL(host: host, port: port ?? 3389) else { throw .noHandler(host) }
        do {
            try await workspace.open([url], withApplicationAt: client)
        } catch {
            throw .openFailed(ExplorerError(error, url: url))
        }
        return url
    }

    /// Deletes the temporary `.rdp` files (called at launch) and returns how many were deleted.
    @discardableResult
    public func deleteTemporaryFiles() async -> Int {
        let directory = temporaryDirectory
        return await fileQueue.perform {
            guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return 0 }
            var deleted = 0
            for file in files where file.pathExtension.lowercased() == "rdp" {
                if (try? FileManager.default.removeItem(at: file)) != nil { deleted += 1 }
            }
            return deleted
        }
    }

    /// A file-name-safe version of a host.
    static func fileName(forHost host: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._"))
        let mapped = host.unicodeScalars.map { allowed.contains($0) ? String($0) : "_" }.joined()
        return mapped.isEmpty ? "host" : mapped
    }

    /// "Remote Desktop…".
    public static var remoteDesktopTitle: String { loc("remote.rdp.title") }
    /// [Open App Store].
    public static var openAppStoreTitle: String { loc("remote.rdp.openAppStore") }
    /// "Remote Desktop to “Office PC”".
    public static func remoteDesktopAccessibilityLabel(host: String) -> String { loc("remote.rdp.a11y \(host)") }
    /// The SF Symbol.
    public static let remoteDesktopSymbol = "pc"

    // MARK: Remote addresses (DEVICES-G5)

    /// Opens a `vnc://`, `rdp://` or `ssh://` address with its handler app.
    public func openRemoteAddress(_ url: URL, screenSharingApp: AppSettings.ScreenSharingApp = .systemDefault) async throws(RemoteAccessFailure) {
        if url.scheme?.lowercased() == "vnc" {
            try await shareScreen([url], app: screenSharingApp)
            return
        }
        guard workspace.defaultApplication(toOpen: url) != nil else { throw .noHandler(url.absoluteString) }
        do {
            try await workspace.open(url)
        } catch {
            throw .openFailed(ExplorerError(error, url: url))
        }
    }

    /// `ssh://user@host:port` for "Connect with SSH…" and the Terminal way of a server. The
    /// handler passes host and user to `ssh`, so names it could read as an option or a command
    /// give no address (SRV-005).
    public static func sshURL(host: String, port: Int? = nil, user: String?) -> URL? {
        var hostPart = host
        while hostPart.hasSuffix(".") { hostPart.removeLast() }
        guard ServerValidation.isValidHost(hostPart) else { return nil }
        if hostPart.contains(":"), !hostPart.hasPrefix("[") { hostPart = "[" + hostPart + "]" }
        var components = URLComponents()
        components.scheme = "ssh"
        components.host = hostPart
        if let port, port != 22 {
            guard ServerValidation.isValidPort(port) else { return nil }
            components.port = port
        }
        if let user, !user.isEmpty {
            guard ServerValidation.isValidUser(user, for: .ssh) else { return nil }
            components.user = user
        }
        return components.url
    }

    /// The name and contents of a remote alias file for Create Alias (DEVICES-G5).
    public static func aliasFile(_ kind: RemoteAliasKind, hostName: String, displayName: String, user: String? = nil) throws -> (fileName: String, data: Data) {
        let base = displayName.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        switch kind {
        case .shares:
            let url = NetworkPathParser.Address(scheme: "smb", host: hostName).hostURL?.absoluteString ?? "smb://\(hostName)"
            let data = try PropertyListSerialization.data(fromPropertyList: ["URL": url], format: .xml, options: 0)
            return (base + ".inetloc", data)
        case .screenSharing:
            let url = screenSharingURL(host: hostName, user: user)?.absoluteString ?? "vnc://\(hostName)"
            let data = try PropertyListSerialization.data(fromPropertyList: ["URL": url], format: .xml, options: 0)
            return (base + ".vncloc", data)
        case .remoteDesktop:
            return (base + ".rdp", Data(rdpFileContents(host: hostName, user: user).utf8))
        }
    }
}
