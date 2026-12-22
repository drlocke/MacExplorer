import ExplorerCore
import Foundation

/// Assembles ``VolumeRecord``s from the mount table, the DiskArbitration description and the
/// volume's resource values (DEV-003, DEV-012, DEV-027, DEV-036, DEV-040, VIEWS-G270).
///
/// Pure: every combination of fake mounts, fake DA descriptions and fake resource values is
/// unit-testable without disks.
public enum VolumeRecordBuilder {
    /// What is known about one mount.
    public struct Inputs: Sendable, Hashable {
        /// The mount-table entry.
        public var mount: MountEntry
        /// The DiskArbitration description of the volume's disk (`nil` for network and
        /// user-space file systems without a device).
        public var disk: DiskDescription?
        /// The volume's resource values (`nil` when not read, for example for network volumes
        /// before their background read finished).
        public var resources: VolumeResourceValues?
        /// The IOKit medium type.
        public var mediumType: MediumType
        /// The physical whole disk (`IOMediaProbing.physicalWholeDisk`).
        public var physicalWholeDisk: String?
        /// Whether the volume root contains a `DCIM` folder.
        public var hasDCIMFolder: Bool
        /// For the startup volume: the Data volume of the root volume group, whose UUID is the
        /// one every item in the home folder reports.
        public var dataVolume: MountEntry?
        /// The resource values of ``dataVolume``.
        public var dataVolumeResources: VolumeResourceValues?
        /// The DiskArbitration description of ``dataVolume``.
        public var dataVolumeDisk: DiskDescription?

        public init(
            mount: MountEntry, disk: DiskDescription? = nil, resources: VolumeResourceValues? = nil, mediumType: MediumType = .unknown,
            physicalWholeDisk: String? = nil, hasDCIMFolder: Bool = false, dataVolume: MountEntry? = nil,
            dataVolumeResources: VolumeResourceValues? = nil, dataVolumeDisk: DiskDescription? = nil
        ) {
            self.mount = mount
            self.disk = disk
            self.resources = resources
            self.mediumType = mediumType
            self.physicalWholeDisk = physicalWholeDisk
            self.hasDCIMFolder = hasDCIMFolder
            self.dataVolume = dataVolume
            self.dataVolumeResources = dataVolumeResources
            self.dataVolumeDisk = dataVolumeDisk
        }
    }

    /// File-system types of optical media.
    static let opticalFileSystemTypes: Set<String> = ["cd9660", "udf", "cddafs"]

    /// The record of one mount.
    public static func record(_ inputs: Inputs) -> VolumeRecord {
        let mount = inputs.mount
        let disk = inputs.disk
        let resources = inputs.resources
        let type = mount.fileSystemType.lowercased()
        let kind = kind(mount: mount, disk: disk, resources: resources)
        let isStartup = kind == .startup
        let isNetwork = kind == .network
        let isLocal = !isNetwork

        let bsdName = volumeBSDName(of: mount)
        let wholeDisk = disk?.wholeDiskBSDName ?? bsdName.flatMap(DiskDescriptionDecoder.wholeDiskName(of:))
        let uuid: String? = if isStartup {
            inputs.dataVolumeResources?.uuid ?? inputs.dataVolumeDisk?.volumeUUID ?? resources?.uuid ?? disk?.volumeUUID
        } else {
            resources?.uuid ?? disk?.volumeUUID
        }

        let isReadOnly: Bool = if isStartup {
            // The sealed system snapshot at "/" is read-only; writes go to the Data volume.
            inputs.dataVolume?.isReadOnly ?? false
        } else {
            mount.isReadOnly || resources?.isReadOnly == true || disk?.isWritable == false
        }
        let isRemovable = !isStartup && (disk?.isRemovable ?? resources?.isRemovable ?? mount.flags.contains(.removable))
        // Every external device can be ejected, as in Finder: many USB SSD enclosures report fixed,
        // non-ejectable media ("Removable Media: Fixed"), and those drives lost their ⏏ button and
        // their top-level navigation-pane node (DEV-009).
        let isEjectable = !isStartup
            && (disk?.isEjectable == true || resources?.isEjectable == true || isNetwork || isExternalDevice(kind))
        let isInternal: Bool = switch kind {
        case .startup, .internalDisk: true
        case .network, .diskImage: false
        default: disk?.isInternal ?? resources?.isInternal ?? false
        }
        let isEncrypted: Bool = if isStartup {
            inputs.dataVolumeResources?.isEncrypted ?? inputs.dataVolumeDisk?.isEncrypted ?? resources?.isEncrypted ?? false
        } else {
            resources?.isEncrypted ?? disk?.isEncrypted ?? false
        }
        let supportsLinks = defaultLinkSupport(fileSystemType: type)
        let remountURL = resources?.urlForRemounting ?? (isNetwork ? remountURL(mountedFrom: mount.mountedFrom, fileSystemType: type) : nil)
        let capacity: VolumeCapacity? = mount.totalBlocks > 0
            ? VolumeCapacity(total: mount.totalBytes, available: mount.availableBytes)
            : nil
        let volumeClass = VolumeClassifier.staticClass(fileSystemType: type, isLocal: isLocal, isFSKit: mount.isFSKit,
                                                       mediumType: inputs.mediumType)
        let optical = disk?.opticalMedia ?? (kind == .optical ? opticalMediaKind(fileSystemType: type) : nil)
        let supportsTrash = isLocal && !isReadOnly && kind != .optical

        return VolumeRecord(
            id: volumeID(uuid: uuid, mount: mount),
            mountPoint: mount.mountPointURL,
            name: volumeName(mount: mount, disk: disk, resources: resources),
            fileSystemType: mount.fileSystemType,
            formatDescription: nonEmpty(resources?.localizedFormatDescription) ?? disk?.volumeType,
            uuid: uuid,
            bsdName: bsdName,
            wholeDiskBSDName: wholeDisk,
            physicalWholeDiskBSDName: inputs.physicalWholeDisk ?? wholeDisk,
            deviceProtocol: disk?.deviceProtocol,
            deviceModel: disk?.deviceModel,
            deviceVendor: disk?.deviceVendor,
            mediaName: disk?.mediaName,
            kind: kind,
            opticalMedia: optical,
            isLocal: isLocal,
            isInternal: isInternal,
            isRemovable: isRemovable,
            isEjectable: isEjectable,
            isReadOnly: isReadOnly,
            isBrowsable: resources?.isBrowsable ?? !mount.flags.contains(.dontBrowse),
            isEncrypted: isEncrypted,
            isJournaled: resources?.isJournaling ?? mount.flags.contains(.journaled),
            isCaseSensitive: resources?.supportsCaseSensitiveNames ?? false,
            supportsHardLinks: resources?.supportsHardLinks ?? supportsLinks.hard,
            supportsSymbolicLinks: resources?.supportsSymbolicLinks ?? supportsLinks.symbolic,
            supportsPersistentIDs: resources?.supportsPersistentIDs ?? (type == "apfs" || type == "hfs"),
            mountFlags: mount.flags,
            mountedFrom: mount.mountedFrom,
            fileSystemID: mount.fileSystemID,
            remountURL: remountURL,
            maximumFileSize: resources?.maximumFileSize ?? defaultMaximumFileSize(fileSystemType: type),
            maximumNameLength: resources?.maximumNameLength,
            creationDate: resources?.creationDate,
            capacity: capacity,
            volumeClass: volumeClass,
            hasDCIMFolder: inputs.hasDCIMFolder,
            supportsTrash: supportsTrash,
            ownerUID: mount.ownerUID
        )
    }

    /// The kind of a mount (DEV-003, DEV-027, DEV-036, DEV-040).
    public static func kind(mount: MountEntry, disk: DiskDescription?, resources: VolumeResourceValues?) -> VolumeKind {
        let type = mount.fileSystemType.lowercased()
        if mount.isRootFileSystem || resources?.isRootFileSystem == true { return .startup }
        if !mount.isLocal || resources?.isLocal == false || disk?.isNetwork == true { return .network }
        guard let disk else {
            if opticalFileSystemTypes.contains(type) { return .optical }
            if resources?.isInternal == true { return .internalDisk }
            if resources?.isRemovable == true || mount.flags.contains(.removable) { return .usbDrive }
            // Right after mounting, DiskArbitration may not describe the disk yet: a volume that
            // is known not to be internal still belongs beside This Mac.
            if mount.bsdName != nil, resources?.isInternal == false { return .externalDisk }
            return .other
        }
        if disk.isDiskImage { return .diskImage }
        if disk.opticalMedia != nil || opticalFileSystemTypes.contains(type) { return .optical }
        if disk.isMemoryCard { return .memoryCard }
        if disk.isInternal { return .internalDisk }
        if disk.isRemovable { return .usbDrive }
        return .externalDisk
    }

    /// Kinds of volumes that sit on a device outside the Mac (or are attached images) and are
    /// therefore ejectable whatever the media reports.
    static func isExternalDevice(_ kind: VolumeKind) -> Bool {
        switch kind {
        case .externalDisk, .usbDrive, .memoryCard, .diskImage, .optical: true
        case .startup, .internalDisk, .network, .other: false
        }
    }

    /// The identifier of a volume: its UUID, else `f_mntfromname` + `f_fstypename`.
    public static func volumeID(uuid: String?, mount: MountEntry) -> VolumeID {
        if let uuid = nonEmpty(uuid) { return VolumeID(rawValue: uuid) }
        return VolumeID(rawValue: mount.fallbackVolumeKey)
    }

    /// The BSD name of the volume behind a mount; for the sealed startup snapshot
    /// ("disk3s5s1") the volume that holds the snapshot ("disk3s5").
    public static func volumeBSDName(of mount: MountEntry) -> String? {
        guard let name = mount.bsdName else { return nil }
        guard mount.flags.contains(.snapshot), name.hasPrefix("disk"),
              let range = name.range(of: "s", options: .backwards), range.lowerBound > name.index(name.startIndex, offsetBy: 4)
        else { return name }
        let snapshotIndex = name[range.upperBound...]
        let volume = name[..<range.lowerBound]
        // "disk3s5s1": the volume "disk3s5" holds snapshot 1.
        guard !snapshotIndex.isEmpty, snapshotIndex.allSatisfy(\.isNumber), volume.dropFirst(4).contains("s") else { return name }
        return String(volume)
    }

    /// The URL a network volume was mounted from, derived from `f_mntfromname` without I/O
    /// (`//alex@nas.local/Photos` → `smb://alex@nas.local/Photos`, `server:/export` →
    /// `nfs://server/export`, WebDAV and FTP mounts carry their URL).
    public static func remountURL(mountedFrom: String, fileSystemType: String) -> URL? {
        let source = mountedFrom.trimmingCharacters(in: .whitespaces)
        guard !source.isEmpty else { return nil }
        switch fileSystemType.lowercased() {
        case "smbfs", "cifs":
            guard source.hasPrefix("//") else { return nil }
            return URL(string: "smb:" + encodedAuthorityPath(source))
        case "afpfs":
            guard source.hasPrefix("//") else { return nil }
            return URL(string: "afp:" + encodedAuthorityPath(source))
        case "nfs":
            if let url = URL(string: source), url.scheme == "nfs" { return url }
            guard let colon = source.firstIndex(of: ":") else { return nil }
            let host = source[..<colon]
            var path = String(source[source.index(after: colon)...])
            if !path.hasPrefix("/") { path = "/" + path }
            let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
            return URL(string: "nfs://\(host)\(encoded)")
        case "webdav", "ftp":
            if let url = URL(string: source), url.scheme != nil { return url }
            return nil
        default:
            if let url = URL(string: source), let scheme = url.scheme, !scheme.isEmpty, url.host != nil { return url }
            return nil
        }
    }

    /// Percent-encodes the path of `//[user@]host/share` while keeping the authority.
    private static func encodedAuthorityPath(_ source: String) -> String {
        let body = source.dropFirst(2)
        guard let slash = body.firstIndex(of: "/") else { return source }
        let authority = body[..<slash]
        let path = body[slash...]
        let encodedPath = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(path)
        return "//" + authority + encodedPath
    }

    /// The on-disk name: `volumeLocalizedNameKey` → `volumeNameKey` → the DiskArbitration volume
    /// name → the mount-point name (not for "/", whose fallback is the type name).
    static func volumeName(mount: MountEntry, disk: DiskDescription?, resources: VolumeResourceValues?) -> String {
        if let name = nonEmpty(resources?.localizedName) ?? nonEmpty(resources?.name) ?? nonEmpty(disk?.volumeName) { return name }
        if mount.isRootFileSystem { return "" }
        if !mount.isLocal { return "" }
        let last = mount.mountPointURL.lastPathComponent
        return last == "/" ? "" : last
    }

    /// Hard and symbolic link support by file-system type when the resource values are unknown.
    static func defaultLinkSupport(fileSystemType type: String) -> (hard: Bool, symbolic: Bool) {
        switch type {
        case "apfs", "hfs": (true, true)
        case "msdos", "exfat", "ntfs", "cd9660", "udf", "cddafs": (false, type == "msdos")
        case "smbfs", "nfs", "afpfs": (false, true)
        default: (false, false)
        }
    }

    /// The largest file of a file system when the resource values are unknown (FAT32: 4 GiB − 1).
    static func defaultMaximumFileSize(fileSystemType type: String) -> Int64? {
        type == "msdos" ? 4 * 1_073_741_824 - 1 : nil
    }

    static func opticalMediaKind(fileSystemType type: String) -> OpticalMediaKind? {
        switch type {
        case "cddafs", "cd9660": .cd
        case "udf": .dvd
        default: nil
        }
    }

    static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    // MARK: - Unmounted disks (DEV-005, DEV-011, DEV-024)

    /// Partition types that are never shown as unmounted tiles (EFI, Apple boot and APFS
    /// container partitions, partition maps, free space).
    static let helperPartitionTypes: Set<String> = [
        "C12A7328-F81F-11D2-BA4B-00A0C93EC93B", "EFI",
        "426F6F74-0000-11AA-AA11-00306543ECAC", "APPLE_BOOT",
        "7C3457EF-0000-11AA-AA11-00306543ECAC", "APPLE_APFS",
        "69646961-6700-11AA-AA11-00306543ECAC", "APPLE_APFS_ISC",
        "52637672-7900-11AA-AA11-00306543ECAC", "APPLE_APFS_RECOVERY",
        "APPLE_PARTITION_MAP", "APPLE_FREE", "APPLE_DRIVER", "APPLE_DRIVER43", "APPLE_DRIVER_ATAPI", "APPLE_PATCHES",
        "GUID_PARTITION_SCHEME", "FDISK_PARTITION_SCHEME", "APPLE_PARTITION_SCHEME",
        "E3C9E316-0B5C-4DB8-817D-F92DF00215AE", "MICROSOFT RESERVED",
    ]

    /// Names of APFS helper volumes of bootable disks (never shown as unmounted tiles).
    static let helperVolumeNames: Set<String> = ["Preboot", "Recovery", "VM", "Update", "xART", "Hardware", "iSCPreboot"]

    /// The disks that are present without a mounted file system (DEV-005): partitions of
    /// external and image disks that have no mount point, and whole disks without partitions.
    /// Internal disks never appear (their unmounted partitions are system helpers).
    ///
    /// - Parameters:
    ///   - disks: Every DiskArbitration disk.
    ///   - mountedBSDNames: The BSD names of mounted volumes (from the mount table).
    ///   - physicalWholeDisk: Maps a BSD name to its physical whole disk.
    ///   - lockedVolumeUUIDs: UUIDs of locked encrypted APFS volumes (`diskutil apfs list`).
    public static func unmountedDisks(
        _ disks: [DiskDescription], mountedBSDNames: Set<String>, physicalWholeDisk: (String) -> String?,
        lockedVolumeUUIDs: Set<String> = []
    ) -> [UnmountedDisk] {
        var byPhysical: [String: [DiskDescription]] = [:]
        for disk in disks where !disk.bsdName.isEmpty {
            let physical = physicalWholeDisk(disk.bsdName) ?? disk.wholeDiskBSDName ?? disk.bsdName
            byPhysical[physical, default: []].append(disk)
        }
        var result: [UnmountedDisk] = []
        for (physical, members) in byPhysical {
            guard let whole = members.first(where: { $0.bsdName == physical }) ?? members.first(where: \.isWholeDisk) else { continue }
            if whole.isInternal && !whole.isDiskImage { continue }
            if whole.isNetwork { continue }
            let leaves = members.filter { member in
                guard member.bsdName != physical else { return false }
                // Whole disks of synthesized APFS containers hold volumes, they are no leaves.
                if member.isWholeDisk { return false }
                return true
            }
            let anyMounted = members.contains { mountedBSDNames.contains($0.bsdName) || $0.volumePath != nil }
            let candidates = leaves.filter { leaf in
                guard !mountedBSDNames.contains(leaf.bsdName), leaf.volumePath == nil else { return false }
                let content = (leaf.mediaContent ?? "").uppercased()
                if helperPartitionTypes.contains(content) { return false }
                if let name = leaf.volumeName, helperVolumeNames.contains(name) { return false }
                if anyMounted {
                    // Next to mounted volumes only real, known volumes are listed (unmounted by the user, locked).
                    return leaf.volumeKind != nil || isLocked(leaf, lockedVolumeUUIDs: lockedVolumeUUIDs)
                }
                return true
            }
            if candidates.isEmpty {
                // A whole disk without any partition or file system (unformatted media).
                if leaves.isEmpty, !anyMounted, whole.volumePath == nil, !mountedBSDNames.contains(whole.bsdName) {
                    result.append(unmountedDisk(whole, physical: physical, lockedVolumeUUIDs: lockedVolumeUUIDs))
                }
                continue
            }
            result += candidates.map { unmountedDisk($0, physical: physical, lockedVolumeUUIDs: lockedVolumeUUIDs, whole: whole) }
        }
        return result.sorted { $0.bsdName.localizedStandardCompare($1.bsdName) == .orderedAscending }
    }

    private static func isLocked(_ disk: DiskDescription, lockedVolumeUUIDs: Set<String>) -> Bool {
        guard let uuid = disk.volumeUUID else { return false }
        return lockedVolumeUUIDs.contains(uuid.uppercased())
    }

    private static func unmountedDisk(
        _ disk: DiskDescription, physical: String, lockedVolumeUUIDs: Set<String>, whole: DiskDescription? = nil
    ) -> UnmountedDisk {
        let locked = isLocked(disk, lockedVolumeUUIDs: lockedVolumeUUIDs)
        return UnmountedDisk(
            bsdName: disk.bsdName,
            wholeDiskBSDName: physical,
            volumeName: disk.volumeName,
            mediaName: disk.mediaName ?? whole?.mediaName,
            mediaSize: disk.mediaSize,
            volumeKind: disk.volumeKind,
            mediaContent: disk.mediaContent,
            isMountable: disk.isMountable && disk.volumeKind != nil && !locked,
            deviceProtocol: disk.deviceProtocol ?? whole?.deviceProtocol,
            isDiskImage: disk.isDiskImage || whole?.isDiskImage == true,
            opticalMedia: disk.opticalMedia ?? whole?.opticalMedia,
            isLockedEncryptedVolume: locked
        )
    }
}
