import Darwin
import ExplorerCore
import Foundation

/// The state of a macOS privacy (TCC) permission.
public enum PrivacyAccessStatus: String, Sendable, Hashable {
    /// Access is granted.
    case granted
    /// Access is denied (the probe got `EPERM`).
    case denied
    /// The state cannot be determined (no probe target exists or every probe was inconclusive).
    case undetermined
}

/// The privacy categories MacExplorer explains and links to (DEV-199, DEV-200, DEV-201, DEV-202).
public enum PrivacyCategory: String, Sendable, Hashable, CaseIterable {
    case fullDiskAccess
    case filesAndFolders
    case automation
    case localNetwork

    /// The Privacy & Security pane of the category.
    public var settingsPane: SystemSettingsPane {
        switch self {
        case .fullDiskAccess: .fullDiskAccess
        case .filesAndFolders: .filesAndFolders
        case .automation: .automation
        case .localNetwork: .localNetwork
        }
    }
}

/// The outcome of probing one protected path.
public enum PrivacyProbeResult: Sendable, Hashable {
    /// The path could be read.
    case readable
    /// `EPERM` ("Operation not permitted"): blocked by privacy protection.
    case permissionDenied
    /// The path does not exist (the probe says nothing).
    case missing
    /// Another error (POSIX permissions, I/O); inconclusive.
    case inconclusive(errno: Int32)
}

/// Probes whether a path can be read, without triggering a consent prompt (Full Disk Access has
/// no prompt; the probe paths are FDA-only locations).
public protocol PrivacyProbing: Sendable {
    func probe(_ url: URL) -> PrivacyProbeResult
}

/// The production probe: `opendir` for folders, `open(O_RDONLY)` for files.
public struct FileSystemPrivacyProbe: PrivacyProbing {
    public init() {}

    public func probe(_ url: URL) -> PrivacyProbeResult {
        var info = stat()
        if lstat(url.path, &info) != 0 {
            let code = errno
            return code == ENOENT || code == ENOTDIR ? .missing : Self.classify(code)
        }
        if (info.st_mode & S_IFMT) == S_IFDIR {
            guard let directory = opendir(url.path) else { return Self.classify(errno) }
            // Reading the first entry is what TCC checks for protected folders.
            errno = 0
            _ = readdir(directory)
            let code = errno
            closedir(directory)
            return code == 0 ? .readable : Self.classify(code)
        }
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return Self.classify(errno) }
        close(descriptor)
        return .readable
    }

    static func classify(_ code: Int32) -> PrivacyProbeResult {
        switch code {
        case EPERM: .permissionDenied
        case ENOENT, ENOTDIR: .missing
        default: .inconclusive(errno: code)
        }
    }
}

/// Full Disk Access detection and the Privacy & Security deep links (DEV-199, NAV-151, OPS-072).
///
/// The service never tries to bypass TCC (§4.10): it only reads locations that are protected
/// by Full Disk Access alone (no consent prompt), and it only opens System Settings when the
/// user clicks a button.
public final class PermissionsService: Sendable {
    /// The probe locations in order: `~/.Trash` (the Trash view needs FDA, DEV-106), Safari's
    /// data folder and bookmarks, Mail's data folder.
    public static func fullDiskAccessProbeLocations(homeDirectory: URL) -> [URL] {
        [
            homeDirectory.appendingPathComponent(".Trash", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Safari", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Safari/Bookmarks.plist"),
            homeDirectory.appendingPathComponent("Library/Mail", isDirectory: true),
        ]
    }

    private let probeLocations: [URL]
    private let prober: any PrivacyProbing
    private let links: SystemLinks
    private let queue = IntegrationSupport.makeQueue("permissions")

    /// - Parameters:
    ///   - homeDirectory: the home folder whose protected subfolders are probed.
    ///   - probeLocations: overrides the probe locations (tests).
    ///   - prober: reads a location (tests inject a fake).
    ///   - links: opens the Privacy & Security panes.
    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        probeLocations: [URL]? = nil,
        prober: any PrivacyProbing = FileSystemPrivacyProbe(),
        links: SystemLinks = SystemLinks()
    ) {
        self.probeLocations = probeLocations ?? Self.fullDiskAccessProbeLocations(homeDirectory: homeDirectory)
        self.prober = prober
        self.links = links
    }

    /// Whether Full Disk Access is granted. The first conclusive probe decides: a readable
    /// location means granted, `EPERM` means denied; missing locations are skipped. Called at
    /// launch, when the onboarding step is shown and on `NSApplication.didBecomeActiveNotification`.
    public func fullDiskAccessStatus() async -> PrivacyAccessStatus {
        let locations = probeLocations, prober = prober
        return await IntegrationSupport.run(on: queue) { Self.evaluate(locations.map { prober.probe($0) }) }
    }

    /// Combines probe results: the first readable or denied result wins.
    static func evaluate(_ results: [PrivacyProbeResult]) -> PrivacyAccessStatus {
        for result in results {
            switch result {
            case .readable: return .granted
            case .permissionDenied: return .denied
            case .missing, .inconclusive: continue
            }
        }
        return .undetermined
    }

    /// [Open Privacy Settings]: opens the matching Privacy & Security pane.
    @discardableResult
    public func openPrivacySettings(for category: PrivacyCategory) async -> Bool {
        await links.open(category.settingsPane)
    }

    /// The pane for an error: privacy denials inside a protected folder open Files and Folders
    /// (or Full Disk Access for other locations); `nil` for errors that are not privacy denials
    /// (POSIX permission errors are handled by the Security tab, DEV-161).
    public static func privacyCategory(for error: ExplorerError, isInsideUserFolders: Bool) -> PrivacyCategory? {
        guard case .privacyDenied = error.kind else { return nil }
        return isInsideUserFolders ? .filesAndFolders : .fullDiskAccess
    }
}

/// Local Network privacy helpers (DEV-201): which hosts are on the local network and which
/// errors mean that macOS blocked the access.
public enum LocalNetworkPrivacy {
    /// `kDNSServiceErr_PolicyDenied`: the browse or resolve was blocked by Local Network privacy.
    public static let dnsServicePolicyDenied: Int32 = -65570

    /// Whether a DNS-SD error means a Local Network denial.
    public static func isPolicyDenied(dnsServiceError: Int32) -> Bool {
        dnsServiceError == dnsServicePolicyDenied
    }

    /// Whether a connection error to `host` is probably a Local Network denial: `EHOSTUNREACH`
    /// or `EPERM` for a local host (private IPv4 ranges, link-local, unique-local IPv6, `.local`).
    public static func isProbablyDenied(posixCode: Int32, host: String) -> Bool {
        (posixCode == EHOSTUNREACH || posixCode == EPERM) && isLocalNetworkHost(host)
    }

    /// RFC 1918, link-local (169.254/16, fe80::/10), unique-local IPv6 (fc00::/7) and mDNS `.local` names.
    public static func isLocalNetworkHost(_ host: String) -> Bool {
        var name = host.trimmingCharacters(in: .whitespaces).lowercased()
        if name.hasPrefix("[") && name.hasSuffix("]") { name = String(name.dropFirst().dropLast()) }
        if name.hasSuffix(".") { name.removeLast() }
        if name.hasSuffix(".local") || name == "local" { return true }
        let ipv4 = name.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        if ipv4.count == 4, ipv4.allSatisfy({ $0 != nil }) {
            let octets = ipv4.compactMap { $0 }
            switch (octets[0], octets[1]) {
            case (10, _): return true
            case (172, 16...31): return true
            case (192, 168): return true
            case (169, 254): return true
            default: return false
            }
        }
        if name.contains(":") {
            let head = name.split(separator: ":", omittingEmptySubsequences: false).first.map(String.init) ?? ""
            guard let value = UInt16(head.isEmpty ? "0" : head, radix: 16) else { return false }
            if value & 0xFFC0 == 0xFE80 { return true }
            if value & 0xFE00 == 0xFC00 { return true }
        }
        return false
    }
}
