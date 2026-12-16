import ExplorerCore
import Foundation

/// A shared folder (`sharing -l`, DEV-056).
public struct SharePoint: Sendable, Hashable {
    /// The share name.
    public var name: String
    /// The shared folder.
    public var path: String
    /// Shared over SMB.
    public var isSharedOverSMB: Bool
    /// Guests may connect over SMB.
    public var allowsGuests: Bool
    /// The SMB share is read-only.
    public var isReadOnly: Bool

    public init(name: String, path: String, isSharedOverSMB: Bool = true, allowsGuests: Bool = false, isReadOnly: Bool = false) {
        self.name = name
        self.path = path
        self.isSharedOverSMB = isSharedOverSMB
        self.allowsGuests = allowsGuests
        self.isReadOnly = isReadOnly
    }

    /// Parses `sharing -l` output: top-level `name:` and `path:` lines per share point, followed
    /// by one `{ … }` block per protocol (`afp`, `smb`, `ftp`) whose own `name:` lines belong to
    /// the block.
    public static func parse(_ output: String) -> [SharePoint] {
        var points: [SharePoint] = []
        var name: String?
        var path: String?
        var block: String?
        var shared = false
        var guests = false
        var readOnly = false
        func flush() {
            if let name, let path { points.append(SharePoint(name: name, path: path, isSharedOverSMB: shared, allowsGuests: guests, isReadOnly: readOnly)) }
            name = nil
            path = nil
            shared = false
            guests = false
            readOnly = false
        }
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("}") {
                block = nil
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("{") {
                block = key
                continue
            }
            if let block {
                guard block == "smb" else { continue }
                switch key {
                case "shared": shared = value == "1"
                case "guest access": guests = value == "1"
                case "read-only": readOnly = value == "1"
                default: continue
                }
                continue
            }
            switch key {
            case "name":
                flush()
                name = value
            case "path": path = value
            default: continue
            }
        }
        flush()
        return points
    }
}

/// Sharing a folder on the network (DEV-056): state from `sharing -l` (cached), File Sharing
/// state from `launchctl print system/com.apple.smbd`, and `sharing -a` / `sharing -r` through
/// the administrator helper (DEV-204). Per-user access uses POSIX/ACL permissions (DEV-158).
public actor FileSharingService {
    static let sharing = URL(fileURLWithPath: "/usr/sbin/sharing")
    static let launchctl = URL(fileURLWithPath: "/bin/launchctl")

    private let runner: any ProcessRunning
    private let administrator: (any AdministratorCommandRunning)?
    private let cacheLifetime: Duration
    private var cache: (time: ContinuousClock.Instant, points: [SharePoint])?

    public init(runner: any ProcessRunning, administrator: (any AdministratorCommandRunning)?, cacheLifetime: Duration = .seconds(30)) {
        self.runner = runner
        self.administrator = administrator
        self.cacheLifetime = cacheLifetime
    }

    /// Whether File Sharing (SMB) is on.
    public func isFileSharingOn() async -> Bool {
        let request = ProcessRequest(executable: Self.launchctl, arguments: ["print", "system/com.apple.smbd"], timeout: .seconds(5))
        guard let result = try? await runner.run(request) else { return false }
        return result.succeeded
    }

    /// The shared folders (cached for a short time).
    public func sharePoints() async -> [SharePoint] {
        let clock = ContinuousClock()
        if let cache, clock.now - cache.time < cacheLifetime { return cache.points }
        let request = ProcessRequest(executable: Self.sharing, arguments: ["-l"], timeout: .seconds(10))
        let points = (try? await runner.run(request)).map { SharePoint.parse($0.standardOutputText) } ?? []
        cache = (clock.now, points)
        return points
    }

    /// The share point of a folder, if it is shared.
    public func sharePoint(for folder: URL) async -> SharePoint? {
        let path = DeviceSupport.normalizedPath(folder)
        return await sharePoints().first { DeviceSupport.normalizedPath($0.path) == path && $0.isSharedOverSMB }
    }

    /// Shares a folder over SMB with a share name (`sharing -a <path> -S <name> -s 001`).
    public func share(_ folder: URL, name: String) async throws {
        guard let administrator else { throw ExplorerError(.accessDenied, url: folder) }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let shareName = trimmed.isEmpty ? folder.lastPathComponent : trimmed
        _ = try await administrator.runAsAdministrator(Self.shareRequest(folder: folder, name: shareName)).checked(tool: "sharing")
        cache = nil
    }

    /// Stops sharing a folder (`sharing -r <name>`, `share.removeAccess`).
    public func stopSharing(_ folder: URL) async throws {
        guard let administrator else { throw ExplorerError(.accessDenied, url: folder) }
        guard let point = await sharePoint(for: folder) else { return }
        _ = try await administrator.runAsAdministrator(Self.removeRequest(name: point.name)).checked(tool: "sharing")
        cache = nil
    }

    static func shareRequest(folder: URL, name: String) -> ProcessRequest {
        ProcessRequest(executable: sharing, arguments: ["-a", folder.path, "-S", name, "-s", "001"], timeout: .seconds(30))
    }

    static func removeRequest(name: String) -> ProcessRequest {
        ProcessRequest(executable: sharing, arguments: ["-r", name], timeout: .seconds(30))
    }

    // MARK: Texts

    /// "Share this folder on the network".
    public static var shareCheckboxTitle: String { loc("sharing.folder.checkbox") }
    /// "Share name".
    public static var shareNameLabel: String { loc("sharing.folder.name") }
    /// "File Sharing is turned off on this Mac."
    public static var fileSharingOffMessage: String { loc("sharing.fileSharingOff") }
    /// "Open Sharing Settings…".
    public static var openSettingsTitle: String { loc("sharing.openSettings") }
    /// The Sharing settings pane.
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Sharing-Settings.extension")!
    /// The `sharingStatus` of a shared folder ("Shared").
    public static var sharedStatus: String { loc("sharing.status.shared") }
    /// "Not Shared".
    public static var notSharedStatus: String { loc("sharing.status.notShared") }
}
