import ExplorerCore
import Foundation

/// The groups of the Network page in their fixed order (DEV-041, `networkCategory`).
public enum NetworkCategory: String, Sendable, Hashable, Codable, CaseIterable, Comparable {
    case computer
    case mediaDevices
    case networkInfrastructure
    case printers
    case scanners
    case otherDevices

    /// The position in the fixed group order.
    public var order: Int { Self.allCases.firstIndex(of: self) ?? Self.allCases.count }

    public static func < (lhs: NetworkCategory, rhs: NetworkCategory) -> Bool { lhs.order < rhs.order }

    /// "Computer" / „Computer“, "Media Devices" / „Mediengeräte“ … (Core's `networkCategory`
    /// enumeration labels, so group headers and the column read the same).
    public var localizedTitle: String {
        PropertyEnumeration.enumeration(.networkCategory).label(for: rawValue) ?? rawValue
    }
}

/// The Bonjour service types MacExplorer browses (DEV-041; every type is listed in the app's
/// `NSBonjourServices`).
public enum BonjourServiceType: String, Sendable, Hashable, Codable, CaseIterable {
    case smb = "_smb._tcp"
    case afp = "_afpovertcp._tcp"
    case nfs = "_nfs._tcp"
    case webdav = "_webdav._tcp"
    case webdavs = "_webdavs._tcp"
    case sftp = "_sftp-ssh._tcp"
    case ssh = "_ssh._tcp"
    case ftp = "_ftp._tcp"
    case adisk = "_adisk._tcp"
    case deviceInfo = "_device-info._tcp"
    case airplay = "_airplay._tcp"
    case raop = "_raop._tcp"
    case ipp = "_ipp._tcp"
    case ipps = "_ipps._tcp"
    case printer = "_printer._tcp"
    case uscan = "_uscan._tcp"
    case scanner = "_scanner._tcp"
    case rfb = "_rfb._tcp"
    case http = "_http._tcp"

    /// The types to browse: AFP only where the AFP client still exists (macOS 26).
    public static func browsedTypes(afpClientAvailable: Bool) -> [BonjourServiceType] {
        allCases.filter { $0 != .afp || afpClientAvailable }
    }

    /// Whether the service offers file sharing (the host is a computer or NAS).
    public var isFileSharing: Bool {
        switch self {
        case .smb, .afp, .nfs, .webdav, .webdavs, .sftp, .ftp, .adisk: true
        default: false
        }
    }

    /// The category the service suggests for its host, most specific first.
    var suggestedCategory: NetworkCategory {
        switch self {
        case .smb, .afp, .nfs, .webdav, .webdavs, .sftp, .ssh, .ftp, .adisk, .rfb, .deviceInfo: .computer
        case .airplay, .raop: .mediaDevices
        case .ipp, .ipps, .printer: .printers
        case .uscan, .scanner: .scanners
        case .http: .otherDevices
        }
    }

    /// Whether the service's host is not a computer (it only appears on a device).
    var isDeviceOnly: Bool {
        switch self {
        case .airplay, .raop, .ipp, .ipps, .printer, .uscan, .scanner, .http: true
        default: false
        }
    }

    /// The URL scheme of a file-sharing service ("smb", "afp", "nfs", "http", "https", "ftp").
    public var urlScheme: String? {
        switch self {
        case .smb: "smb"
        case .afp: "afp"
        case .nfs: "nfs"
        case .webdav: "http"
        case .webdavs: "https"
        case .ftp: "ftp"
        case .sftp, .ssh: "ssh"
        case .rfb: "vnc"
        case .http: "http"
        default: nil
        }
    }
}

/// How a host was found (`discoveryMethod`, DEV-041).
public enum DiscoveryMethod: String, Sendable, Hashable, Codable, CaseIterable {
    case bonjour
    case wsDiscovery
    case ssdp
    case netBIOS
    /// A saved mapping or network location (DEV-044, DEV-049).
    case saved
    /// Typed by the user (Connect to Server, address bar).
    case typed

    /// The `discoveryMethod` property value.
    public var localizedTitle: String {
        switch self {
        case .bonjour: loc("network.discovery.bonjour")
        case .wsDiscovery: loc("network.discovery.wsDiscovery")
        case .ssdp: loc("network.discovery.ssdp")
        case .netBIOS: loc("network.discovery.netBIOS")
        case .saved: loc("network.discovery.saved")
        case .typed: loc("network.discovery.typed")
        }
    }
}

/// The SF Symbols of network hosts (DEV-041, PANE-009).
public enum NetworkHostSymbol {
    /// The symbol of a host from its category and model (`_device-info._tcp` TXT `model=`,
    /// SSDP `modelName`).
    public static func symbol(category: NetworkCategory, model: String?, isWindows: Bool = false) -> String {
        let model = (model ?? "").lowercased()
        switch category {
        case .computer:
            if model.contains("macbook") { return "laptopcomputer" }
            if model.hasPrefix("imac") || model.hasPrefix("macmini") || model.hasPrefix("macpro") || model.hasPrefix("mac1")
                || model.hasPrefix("macstudio") { return "desktopcomputer" }
            if model.contains("xserve") || model.contains("rackmac") || model.contains("timecapsule") || model.contains("nas")
                || model.contains("synology") || model.contains("qnap") || model.contains("diskstation") { return "server.rack" }
            if isWindows { return "pc" }
            return model.isEmpty ? "server.rack" : "desktopcomputer"
        case .mediaDevices:
            return model.contains("appletv") || model.contains("tv") ? "tv" : "hifispeaker"
        case .networkInfrastructure: return "wifi.router"
        case .printers: return "printer"
        case .scanners: return "scanner"
        case .otherDevices: return "network"
        }
    }
}
