import ExplorerCore
import Foundation

/// Names, type labels and descriptions of volumes (DEV-003, DEV-011, DEV-036, VIEW-113,
/// PANE-078, PANE-144, PANE-153).
///
/// The display name is the volume name, never a fake drive letter. An empty name falls back to a
/// type name ("Local Disk", "USB Drive", "Memory Card", "DVD Drive", "CD Drive", "Disk Image").
/// Network volumes are named "share on server" (URL path style) or "share (\\server)" (UNC).
/// Everything here is computed from the cached record, so drawing names makes no volume I/O.
public enum VolumeNaming {
    /// How a name is decorated.
    public struct Options: Sendable, Hashable {
        /// `navigation.addressBar.networkPathStyle`.
        public var networkPathStyle: AppSettings.NetworkPathStyle
        /// `view.showDeviceIdentifiers` (VIEW-113): "Macintosh HD (disk3s1)", "Projects (nas.local)".
        public var showsDeviceIdentifier: Bool
        /// The label of a mapped network drive ("Z:"), shown in brackets (DEV-044).
        public var mappingLabel: String?

        public init(networkPathStyle: AppSettings.NetworkPathStyle = .url, showsDeviceIdentifier: Bool = false, mappingLabel: String? = nil) {
            self.networkPathStyle = networkPathStyle
            self.showsDeviceIdentifier = showsDeviceIdentifier
            self.mappingLabel = mappingLabel
        }
    }

    /// The name shown in tiles, the navigation pane and the address bar root.
    public static func displayName(for volume: VolumeRecord, options: Options = Options()) -> String {
        var name: String
        let identifier = options.showsDeviceIdentifier ? deviceIdentifier(of: volume) : nil
        if volume.isNetworkVolume {
            if let identifier {
                // VIEW-113: "Projects (nas.local)" — the identifier already names the server.
                name = loc("volume.name.withIdentifier \(shareName(of: volume)) \(identifier)")
            } else {
                name = networkName(share: shareName(of: volume), server: volume.serverHost, style: options.networkPathStyle)
            }
        } else {
            let trimmed = volume.name.trimmingCharacters(in: .whitespacesAndNewlines)
            name = trimmed.isEmpty ? fallbackName(for: volume.kind, opticalMedia: volume.opticalMedia) : trimmed
            if let identifier { name = loc("volume.name.withIdentifier \(name) \(identifier)") }
        }
        if let label = options.mappingLabel?.trimmingCharacters(in: .whitespaces), !label.isEmpty {
            name = loc("volume.name.withLabel \(name) \(label)")
        }
        return name
    }

    /// The identifier of VIEW-113: the BSD name of local volumes, the server host of network
    /// volumes.
    public static func deviceIdentifier(of volume: VolumeRecord) -> String? {
        volume.isNetworkVolume ? volume.serverHost : volume.bsdName
    }

    /// The share name of a network volume (the last path component of the remount URL, else the
    /// volume name).
    public static func shareName(of volume: VolumeRecord) -> String {
        if let url = volume.remountURL {
            let components = url.path(percentEncoded: false).split(separator: "/").map(String.init)
            if let last = components.last, !last.isEmpty { return last }
        }
        let name = volume.name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? volume.mountPoint.lastPathComponent : name
    }

    /// "share on server" (URL style) or "share (\\server)" (UNC style).
    public static func networkName(share: String, server: String?, style: AppSettings.NetworkPathStyle) -> String {
        guard let server, !server.isEmpty else { return share }
        switch style {
        case .url: return loc("volume.name.shareOnServer \(share) \(server)")
        case .unc: return loc("volume.name.shareUNC \(share) \(server)")
        }
    }

    /// The fallback name of a volume without a name (DEV-003).
    public static func fallbackName(for kind: VolumeKind, opticalMedia: OpticalMediaKind? = nil) -> String {
        switch kind {
        case .startup, .internalDisk, .externalDisk, .other: loc("volume.fallback.localDisk")
        case .usbDrive: loc("volume.fallback.usbDrive")
        case .memoryCard: loc("volume.fallback.memoryCard")
        case .diskImage: loc("volume.fallback.diskImage")
        case .network: loc("volume.fallback.networkVolume")
        case .optical:
            switch opticalMedia {
            case .cd: loc("volume.fallback.cdDrive")
            case .bluRay: loc("volume.fallback.bluRayDrive")
            case .dvd, nil: loc("volume.fallback.dvdDrive")
            }
        }
    }

    /// The type part of the tile's secondary line ("USB drive", "Disk image").
    public static func tileTypeName(for volume: VolumeRecord) -> String {
        switch volume.kind {
        case .startup, .internalDisk, .other: loc("volume.tileType.localDisk")
        case .externalDisk: loc("volume.tileType.externalDisk")
        case .usbDrive: loc("volume.tileType.usbDrive")
        case .memoryCard: loc("volume.tileType.memoryCard")
        case .diskImage: loc("volume.tileType.diskImage")
        case .network: loc("volume.tileType.networkVolume")
        case .optical:
            switch volume.opticalMedia {
            case .cd: loc("volume.tileType.cdDrive")
            case .bluRay: loc("volume.tileType.bluRayDrive")
            case .dvd, nil: loc("volume.tileType.dvdDrive")
            }
        }
    }

    /// The tile's secondary line: "USB drive · ExFAT"; disk images read "Disk image" (DEV-036).
    public static func secondaryLine(for volume: VolumeRecord) -> String {
        let type = tileTypeName(for: volume)
        guard volume.kind != .diskImage, let format = formatName(of: volume) else { return type }
        return loc("volume.tileLine \(type) \(format)")
    }

    /// The Properties "Type" (PANE-078, PANE-144): Internal Disk · External Disk · Disk Image ·
    /// Network Volume · Optical Disc.
    public static func propertiesType(for volume: VolumeRecord) -> String {
        switch volume.kind {
        case .startup, .internalDisk: loc("volume.type.internal")
        case .externalDisk, .usbDrive, .memoryCard, .other: loc("volume.type.external")
        case .diskImage: loc("volume.type.diskImage")
        case .network: loc("volume.type.network")
        case .optical: loc("volume.type.optical")
        }
    }

    /// The file system shown to the user: `volumeLocalizedFormatDescriptionKey`, else a name for
    /// the `f_fstypename` ("ExFAT", "MS-DOS (FAT)", "APFS", "Mac OS Extended").
    public static func formatName(of volume: VolumeRecord) -> String? {
        if let description = volume.formatDescription?.trimmingCharacters(in: .whitespaces), !description.isEmpty {
            return description
        }
        return formatName(fileSystemType: volume.fileSystemType)
    }

    /// The name of a file-system type (technical names are the same in every language).
    public static func formatName(fileSystemType: String) -> String? {
        switch fileSystemType.lowercased() {
        case "apfs": "APFS"
        case "hfs": "Mac OS Extended"
        case "msdos": "MS-DOS (FAT)"
        case "exfat": "ExFAT"
        case "ntfs": "NTFS"
        case "smbfs": "SMB"
        case "nfs": "NFS"
        case "webdav": "WebDAV"
        case "afpfs": "AFP"
        case "ftp": "FTP"
        case "cd9660": "ISO 9660"
        case "udf": "UDF"
        case "cddafs": loc("volume.format.audioCD")
        case "": nil
        default: fileSystemType
        }
    }

    /// The `protocol` property (Appendix C §C.1.18): the DiskArbitration device protocol, "Disk
    /// Image" for images, the URL scheme for network volumes ("SMB", "NFS", "WebDAV").
    public static func protocolName(of volume: VolumeRecord) -> String? {
        if volume.isNetworkVolume {
            switch volume.remountURL?.scheme?.lowercased() ?? volume.fileSystemType.lowercased() {
            case "smb", "cifs", "smbfs": return "SMB"
            case "nfs": return "NFS"
            case "http", "https", "webdav": return "WebDAV"
            case "afp", "afpfs": return "AFP"
            case "ftp": return "FTP"
            case let other: return other.uppercased()
            }
        }
        if volume.isDiskImage { return loc("volume.fallback.diskImage") }
        return volume.deviceProtocol
    }

    /// The SF Symbol for the volume (the file icon comes from `NSWorkspace`, DEV-003).
    public static func symbolName(for volume: VolumeRecord) -> String {
        switch volume.kind {
        case .startup, .internalDisk: "internaldrive"
        case .externalDisk, .usbDrive, .other, .diskImage: "externaldrive"
        case .memoryCard: "sdcard"
        case .optical: "opticaldisc"
        case .network: "server.rack"
        }
    }

    // MARK: Status texts

    /// "Not mounted" (DEV-005).
    public static var notMountedStatus: String { loc("volume.status.notMounted") }

    /// "Read-only volume" (DEV-012, status bar).
    public static var readOnlyStatus: String { loc("volume.status.readOnly") }

    /// "This disk isn't readable by macOS" (DEV-011).
    public static var unreadableTitle: String { loc("volume.unreadable.title") }

    /// The detail line naming the detected format of an unreadable disk, `nil` when unknown.
    public static func unreadableDetail(_ format: UnreadableMediaFormat) -> String? {
        switch format {
        case .windows: loc("volume.unreadable.windows")
        case .linux: loc("volume.unreadable.linux")
        case .unknown: nil
        }
    }

    /// "BitLocker-encrypted (not supported on macOS)" (DEV-024).
    public static var bitLockerLabel: String { loc("volume.encryption.bitLocker") }

    /// The name of an unmounted disk tile: its volume name, else the media name, else the type
    /// fallback.
    public static func displayName(for disk: UnmountedDisk) -> String {
        if let name = disk.volumeName?.trimmingCharacters(in: .whitespaces), !name.isEmpty { return name }
        if disk.opticalMedia != nil { return fallbackName(for: .optical, opticalMedia: disk.opticalMedia) }
        if disk.isDiskImage { return fallbackName(for: .diskImage) }
        if let media = disk.mediaName?.trimmingCharacters(in: .whitespaces), !media.isEmpty { return media }
        return disk.deviceProtocol == "Secure Digital" ? fallbackName(for: .memoryCard) : fallbackName(for: .usbDrive)
    }
}
