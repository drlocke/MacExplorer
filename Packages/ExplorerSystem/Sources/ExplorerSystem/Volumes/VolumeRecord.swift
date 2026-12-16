import ExplorerCore
import Foundation

/// What kind of volume a record describes (DEV-003, DEV-027, DEV-036, DEV-040).
public enum VolumeKind: String, Sendable, Hashable, Codable, CaseIterable {
    /// The startup volume ("/", the APFS system/data pair shown once).
    case startup
    /// Another internal volume.
    case internalDisk
    /// A fixed external disk (Thunderbolt, SATA, external SSD/HDD with "Removable Media: Fixed").
    case externalDisk
    /// A removable USB drive (stick, external drive that reports removable media).
    case usbDrive
    /// A memory card (SD, CompactFlash) in a built-in or USB card reader.
    case memoryCard
    /// An attached disk image (DMG, ISO, sparse bundle …).
    case diskImage
    /// Optical media (CD, DVD, Blu-ray); see ``VolumeRecord/opticalMedia``.
    case optical
    /// A mounted network share (SMB, NFS, WebDAV, AFP, FTP).
    case network
    /// Anything else (user-space file systems without device information).
    case other
}

/// A stable identifier of a volume: its UUID, or `f_mntfromname` + `f_fstypename` when the file
/// system has no UUID (FAT without serial, network shares).
public struct VolumeID: RawRepresentable, Sendable, Hashable, Codable, CustomStringConvertible {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }
}

/// One mounted volume with everything the UI and the services need, built without I/O at draw
/// time: the record is assembled once per mount from the mount table, DiskArbitration and the
/// volume's resource values, then cached (VIEWS-G260, VIEW-113).
public struct VolumeRecord: Sendable, Hashable, Identifiable {
    /// The UUID or the fallback key (see ``VolumeID``).
    public var id: VolumeID
    /// The mount point.
    public var mountPoint: URL
    /// The on-disk volume name ("" when the volume has none; see ``VolumeNaming``).
    public var name: String
    /// `f_fstypename` ("apfs", "hfs", "msdos", "exfat", "ntfs", "smbfs" …).
    public var fileSystemType: String
    /// `volumeLocalizedFormatDescriptionKey` ("APFS (Encrypted)", "MS-DOS (FAT32)").
    public var formatDescription: String?
    /// `volumeUUIDStringKey`; for the startup volume the UUID of its Data volume (where user
    /// items live, so it matches `volumeUUIDString` of any item in the home folder).
    public var uuid: String?
    /// The BSD name of the volume ("disk4s1"); for the sealed startup snapshot, the volume
    /// that holds it ("disk3s5").
    public var bsdName: String?
    /// The BSD name of the whole disk ("disk4"); for APFS volumes the synthesized container.
    public var wholeDiskBSDName: String?
    /// The BSD name of the physical whole disk that is ejected ("disk16" for a volume of an
    /// APFS disk image whose container is "disk17").
    public var physicalWholeDiskBSDName: String?
    /// DiskArbitration device protocol ("USB", "Secure Digital", "Virtual Interface", …).
    public var deviceProtocol: String?
    /// DiskArbitration device model ("Disk Image", the drive model).
    public var deviceModel: String?
    /// DiskArbitration device vendor.
    public var deviceVendor: String?
    /// DiskArbitration media name.
    public var mediaName: String?
    /// The volume kind.
    public var kind: VolumeKind
    /// The optical media kind for ``VolumeKind/optical``.
    public var opticalMedia: OpticalMediaKind?
    /// Not a network volume.
    public var isLocal: Bool
    /// An internal disk.
    public var isInternal: Bool
    /// Removable media.
    public var isRemovable: Bool
    /// The medium can be ejected.
    public var isEjectable: Bool
    /// Mounted read-only or write-protected (DEV-012).
    public var isReadOnly: Bool
    /// `volumeIsBrowsableKey`.
    public var isBrowsable: Bool
    /// The volume is encrypted.
    public var isEncrypted: Bool
    /// The file system is journaled.
    public var isJournaled: Bool
    /// Names differing only in case are distinct.
    public var isCaseSensitive: Bool
    /// Hard links are supported.
    public var supportsHardLinks: Bool
    /// Symbolic links are supported.
    public var supportsSymbolicLinks: Bool
    /// File IDs survive remounts (not on FAT).
    public var supportsPersistentIDs: Bool
    /// The mount flags (`MNT_*`).
    public var mountFlags: MountFlags
    /// `f_mntfromname`.
    public var mountedFrom: String
    /// `f_fsid` of the mount instance.
    public var fileSystemID: [Int32]
    /// `volumeURLForRemountingKey` for network volumes (`smb://alex@nas.local/Photos`).
    public var remountURL: URL?
    /// The largest file size in bytes (FAT32: 4 GiB − 1), when known.
    public var maximumFileSize: Int64?
    /// The longest name component in bytes, when known.
    public var maximumNameLength: Int?
    /// `volumeCreationDateKey`.
    public var creationDate: Date?
    /// The capacity from the mount table at listing time (see ``VolumeCapacityCache`` for the
    /// cached, refreshed values).
    public var capacity: VolumeCapacity?
    /// The static performance class (VIEWS-G270).
    public var volumeClass: VolumeClass
    /// Whether the volume root contains a `DCIM` folder (camera memory cards, DEV-027).
    public var hasDCIMFolder: Bool
    /// Whether a Trash can be used on the volume (DEV-054).
    public var supportsTrash: Bool
    /// The user that mounted the file system.
    public var ownerUID: UInt32

    public init(
        id: VolumeID, mountPoint: URL, name: String, fileSystemType: String, formatDescription: String? = nil, uuid: String? = nil,
        bsdName: String? = nil, wholeDiskBSDName: String? = nil, physicalWholeDiskBSDName: String? = nil, deviceProtocol: String? = nil, deviceModel: String? = nil,
        deviceVendor: String? = nil, mediaName: String? = nil, kind: VolumeKind, opticalMedia: OpticalMediaKind? = nil,
        isLocal: Bool = true, isInternal: Bool = false, isRemovable: Bool = false, isEjectable: Bool = false,
        isReadOnly: Bool = false, isBrowsable: Bool = true, isEncrypted: Bool = false, isJournaled: Bool = false,
        isCaseSensitive: Bool = false, supportsHardLinks: Bool = true, supportsSymbolicLinks: Bool = true,
        supportsPersistentIDs: Bool = true, mountFlags: MountFlags = [.local], mountedFrom: String = "",
        fileSystemID: [Int32] = [0, 0], remountURL: URL? = nil, maximumFileSize: Int64? = nil, maximumNameLength: Int? = nil,
        creationDate: Date? = nil, capacity: VolumeCapacity? = nil, volumeClass: VolumeClass = .localFast,
        hasDCIMFolder: Bool = false, supportsTrash: Bool = true, ownerUID: UInt32 = 0
    ) {
        self.id = id
        self.mountPoint = mountPoint
        self.name = name
        self.fileSystemType = fileSystemType
        self.formatDescription = formatDescription
        self.uuid = uuid
        self.bsdName = bsdName
        self.wholeDiskBSDName = wholeDiskBSDName
        self.physicalWholeDiskBSDName = physicalWholeDiskBSDName
        self.deviceProtocol = deviceProtocol
        self.deviceModel = deviceModel
        self.deviceVendor = deviceVendor
        self.mediaName = mediaName
        self.kind = kind
        self.opticalMedia = opticalMedia
        self.isLocal = isLocal
        self.isInternal = isInternal
        self.isRemovable = isRemovable
        self.isEjectable = isEjectable
        self.isReadOnly = isReadOnly
        self.isBrowsable = isBrowsable
        self.isEncrypted = isEncrypted
        self.isJournaled = isJournaled
        self.isCaseSensitive = isCaseSensitive
        self.supportsHardLinks = supportsHardLinks
        self.supportsSymbolicLinks = supportsSymbolicLinks
        self.supportsPersistentIDs = supportsPersistentIDs
        self.mountFlags = mountFlags
        self.mountedFrom = mountedFrom
        self.fileSystemID = fileSystemID
        self.remountURL = remountURL
        self.maximumFileSize = maximumFileSize
        self.maximumNameLength = maximumNameLength
        self.creationDate = creationDate
        self.capacity = capacity
        self.volumeClass = volumeClass
        self.hasDCIMFolder = hasDCIMFolder
        self.supportsTrash = supportsTrash
        self.ownerUID = ownerUID
    }

    /// Whether this is the startup volume.
    public var isStartupVolume: Bool { kind == .startup }

    /// Whether this is a mounted network share.
    public var isNetworkVolume: Bool { kind == .network }

    /// Whether this is an attached disk image.
    public var isDiskImage: Bool { kind == .diskImage }

    /// Whether ownership is ignored on the volume (`MNT_IGNORE_OWNERSHIP`, DEV-171).
    public var ignoresOwnership: Bool { mountFlags.contains(.ignoreOwnership) }

    /// Whether the volume is writable for commands (DEV-012): New, Paste, Rename, Move to Trash,
    /// Delete, New Folder and drops are disabled on read-only volumes.
    public var isWritable: Bool { !isReadOnly }

    /// The key of the capacity cache and per-volume settings: the UUID, else `f_mntfromname` +
    /// `f_fstypename` (VIEWS-G261).
    public var cacheKey: String { uuid ?? "\(mountedFrom)|\(fileSystemType)" }

    /// The server host of a network volume ("nas.local").
    public var serverHost: String? { remountURL?.host(percentEncoded: false) }

    /// The user of a network volume's session ("alex"); `nil` or "guest" for guest sessions.
    public var sessionUser: String? {
        guard let user = remountURL?.user(percentEncoded: false), !user.isEmpty else { return nil }
        return user
    }

    /// Whether a delete on this volume counts as "removable drive" for the delete policy
    /// (DEVICES-G6): DA removable media or `volumeIsRemovable`, local, and not a disk image;
    /// SD cards count, external SSDs/HDDs with fixed media do not.
    public var isRemovableForDeletePolicy: Bool {
        guard isLocal, kind != .diskImage, kind != .network, kind != .startup else { return false }
        return isRemovable || kind == .memoryCard || kind == .usbDrive
    }

    /// The volume as Core's ``VolumeInfo``.
    public var info: VolumeInfo {
        VolumeInfo(
            mountPoint: mountPoint, name: name, fileSystemType: fileSystemType, volumeUUID: uuid, isLocal: isLocal,
            isReadOnly: isReadOnly, isRemovable: isRemovable, isEjectable: isEjectable, isInternal: isInternal,
            isCaseSensitive: isCaseSensitive, maximumFileSize: maximumFileSize, maximumNameLength: maximumNameLength,
            volumeClass: volumeClass
        )
    }

    /// The volume as an entry of Core's ``Location/VolumeSnapshot`` (parent rules, NAV-002).
    public func snapshotVolume(displayName: String) -> Location.VolumeSnapshot.Volume {
        Location.VolumeSnapshot.Volume(rootPath: mountPoint.path, name: displayName, remountURL: remountURL, uuid: uuid,
                                       bsdName: bsdName)
    }

    /// The command capabilities of the volume (DEV-010).
    public var capabilities: VolumeCapabilities { VolumeCapabilities(self) }
}

/// What can be done with a volume; evaluated by context menus and command validation (DEV-010,
/// DEV-012, DEV-014, DEV-016, DEV-017, DEV-024, DEV-027, DEV-054, DEV-171, DEVICES-G12).
public struct VolumeCapabilities: Sendable, Hashable {
    /// Eject is offered: ejectable, removable, network, disk images and optical media, never the
    /// startup volume (DEV-009, DEV-036, DEV-040).
    public var isEjectable: Bool
    /// Rename Volume… is enabled (not on network, read-only or NTFS volumes, DEV-016).
    public var isRenamable: Bool
    /// Format… is enabled (never the startup volume or its container, DEV-017).
    public var isFormattable: Bool
    /// The encryption command that applies (DEV-024).
    public var encryption: EncryptionAction
    /// The startup volume.
    public var isBoot: Bool
    /// A network volume.
    public var isNetwork: Bool
    /// An attached disk image.
    public var isDiskImage: Bool
    /// Optical media.
    public var isOptical: Bool
    /// The volume has a `DCIM` folder: Import Pictures and Videos… is offered (DEV-027).
    public var hasDCIM: Bool
    /// New, Paste, Rename, Move to Trash, Delete, New Folder and drops are possible (DEV-012).
    public var isWritable: Bool
    /// Move to Trash can use a Trash (DEV-054); otherwise delete immediately after confirmation.
    public var supportsTrash: Bool
    /// "Ignore ownership on this volume" is shown (external APFS/HFS+, DEV-171).
    public var canIgnoreOwnership: Bool
    /// "Eject for Windows" is available (msdos and exfat, DEVICES-G12).
    public var supportsEjectForWindows: Bool
    /// Check for Errors… can verify the volume (local, not optical).
    public var canVerify: Bool
    /// The volume is a removable drive for the delete policy (DEVICES-G6).
    public var isRemovableForDeletePolicy: Bool

    /// The encryption command of a volume.
    public enum EncryptionAction: String, Sendable, Hashable {
        /// Encrypt “NAME”… (unencrypted APFS).
        case encrypt
        /// Decrypt “NAME”… (encrypted external APFS).
        case decrypt
        /// HFS+: "must be erased as APFS (Encrypted) first" with Format….
        case requiresErase
        /// Not applicable (startup volume: FileVault settings; network, read-only, FAT …).
        case unavailable
    }

    /// The capabilities of `volume`.
    ///
    /// - Parameter startupContainer: The whole disk (APFS container) of the startup volume;
    ///   internal volumes in that container cannot be formatted (DEV-017).
    public init(_ volume: VolumeRecord, startupContainer: String? = nil) {
        let type = volume.fileSystemType.lowercased()
        isBoot = volume.isStartupVolume
        isNetwork = volume.isNetworkVolume
        isDiskImage = volume.isDiskImage
        isOptical = volume.kind == .optical
        hasDCIM = volume.hasDCIMFolder
        isWritable = volume.isWritable
        supportsTrash = volume.supportsTrash && volume.isWritable
        isEjectable = !volume.isStartupVolume
            && (volume.isEjectable || volume.isRemovable || !volume.isLocal || VolumeRecordBuilder.isExternalDevice(volume.kind))
        let validation = NameValidator.validateVolumeName("X", fileSystem: volume.fileSystemType,
                                                          isNetworkVolume: volume.isNetworkVolume, isReadOnly: volume.isReadOnly)
        isRenamable = validation != .cannotRename && volume.kind != .optical
        let inStartupContainer = volume.kind == .internalDisk && startupContainer != nil
            && volume.wholeDiskBSDName == startupContainer
        if volume.isStartupVolume || !volume.isLocal || volume.kind == .optical || Self.isSystemContainerVolume(volume)
            || inStartupContainer {
            isFormattable = false
        } else {
            isFormattable = true
        }
        let external = !volume.isStartupVolume && volume.isLocal && volume.kind != .internalDisk
        if volume.isStartupVolume || !volume.isLocal || volume.isReadOnly || volume.kind == .optical {
            encryption = .unavailable
        } else if type == "apfs" {
            encryption = volume.isEncrypted ? .decrypt : .encrypt
        } else if type == "hfs" {
            encryption = .requiresErase
        } else {
            encryption = .unavailable
        }
        canIgnoreOwnership = external && (type == "apfs" || type == "hfs")
        supportsEjectForWindows = (type == "msdos" || type == "exfat") && isEjectable
        canVerify = volume.isLocal && volume.kind != .optical && volume.kind != .other
        isRemovableForDeletePolicy = volume.isRemovableForDeletePolicy
    }

    /// Whether an internal volume belongs to the startup container's helper volumes.
    private static func isSystemContainerVolume(_ volume: VolumeRecord) -> Bool {
        volume.mountPoint.path.hasPrefix("/System/Volumes") || volume.mountPoint.path == "/Volumes/Recovery"
    }
}

/// A disk that is present but has no mounted file system (DEV-005, DEV-011): unformatted,
/// unreadable, not mountable, or ejected but still attached.
public struct UnmountedDisk: Sendable, Hashable, Identifiable {
    /// The BSD name ("disk5s1" or "disk5" for a disk without partitions).
    public var bsdName: String
    public var id: String { bsdName }
    /// The whole disk ("disk5").
    public var wholeDiskBSDName: String?
    /// The volume name from DiskArbitration, if any.
    public var volumeName: String?
    /// The media name.
    public var mediaName: String?
    /// The media size in bytes.
    public var mediaSize: Int64?
    /// The file system DiskArbitration recognized (`nil`: not readable by macOS).
    public var volumeKind: String?
    /// The partition type (`kDADiskDescriptionMediaContentKey`).
    public var mediaContent: String?
    /// Whether macOS can mount it (Mount is offered).
    public var isMountable: Bool
    /// The device protocol.
    public var deviceProtocol: String?
    /// Whether the disk is a disk image.
    public var isDiskImage: Bool
    /// Whether the disk is optical media.
    public var opticalMedia: OpticalMediaKind?
    /// Whether the volume is a locked encrypted APFS volume (padlock badge, DEV-024).
    public var isLockedEncryptedVolume: Bool

    public init(
        bsdName: String, wholeDiskBSDName: String? = nil, volumeName: String? = nil, mediaName: String? = nil, mediaSize: Int64? = nil,
        volumeKind: String? = nil, mediaContent: String? = nil, isMountable: Bool = false, deviceProtocol: String? = nil,
        isDiskImage: Bool = false, opticalMedia: OpticalMediaKind? = nil, isLockedEncryptedVolume: Bool = false
    ) {
        self.bsdName = bsdName
        self.wholeDiskBSDName = wholeDiskBSDName
        self.volumeName = volumeName
        self.mediaName = mediaName
        self.mediaSize = mediaSize
        self.volumeKind = volumeKind
        self.mediaContent = mediaContent
        self.isMountable = isMountable
        self.deviceProtocol = deviceProtocol
        self.isDiskImage = isDiskImage
        self.opticalMedia = opticalMedia
        self.isLockedEncryptedVolume = isLockedEncryptedVolume
    }

    /// Whether macOS cannot read the disk (the content-unavailable view of DEV-011 applies).
    public var isUnreadable: Bool { volumeKind == nil && !isLockedEncryptedVolume }

    /// The detected format of an unreadable disk (DEV-011).
    public var unreadableFormat: UnreadableMediaFormat? {
        guard isUnreadable else { return nil }
        return UnreadableMediaFormat(mediaContent: mediaContent)
    }
}

/// The format of media macOS cannot read, from the partition type GUID (DEV-011).
public enum UnreadableMediaFormat: String, Sendable, Hashable, CaseIterable {
    /// Microsoft basic data or reserved partitions (NTFS, ReFS or BitLocker).
    case windows
    /// A Linux file system partition.
    case linux
    /// Unknown content (unformatted or unrecognized).
    case unknown

    /// Microsoft basic data partition.
    public static let microsoftBasicDataGUID = "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7"
    /// Linux file system partition.
    public static let linuxFileSystemGUID = "0FC63DAF-8483-4772-8E79-3D69D8477DE4"
    /// Microsoft reserved partition.
    public static let microsoftReservedGUID = "E3C9E316-0B5C-4DB8-817D-F92DF00215AE"

    public init(mediaContent: String?) {
        let content = (mediaContent ?? "").uppercased()
        switch content {
        case Self.microsoftBasicDataGUID, Self.microsoftReservedGUID, "WINDOWS_NTFS", "MICROSOFT BASIC DATA", "MICROSOFT RESERVED":
            self = .windows
        case Self.linuxFileSystemGUID, "LINUX", "LINUX_FILESYSTEM", "LINUX FILESYSTEM":
            self = .linux
        default:
            self = .unknown
        }
    }
}
