import Darwin
import ExplorerCore
import Foundation

/// The mount flags of `statfs.f_flags` that the volume rules use (`<sys/mount.h>`).
public struct MountFlags: OptionSet, Sendable, Hashable, Codable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// `MNT_RDONLY`: mounted read-only.
    public static let readOnly = MountFlags(rawValue: 0x0000_0001)
    /// `MNT_NOEXEC`.
    public static let noExec = MountFlags(rawValue: 0x0000_0004)
    /// `MNT_NOSUID`.
    public static let noSUID = MountFlags(rawValue: 0x0000_0008)
    /// `MNT_NODEV`.
    public static let noDev = MountFlags(rawValue: 0x0000_0010)
    /// `MNT_REMOVABLE`: the medium is removable.
    public static let removable = MountFlags(rawValue: 0x0000_0200)
    /// `MNT_QUARANTINE`: files on the volume are quarantined.
    public static let quarantine = MountFlags(rawValue: 0x0000_0400)
    /// `MNT_LOCAL`: stored locally (not a network file system).
    public static let local = MountFlags(rawValue: 0x0000_1000)
    /// `MNT_ROOTFS`: the root file system.
    public static let rootFileSystem = MountFlags(rawValue: 0x0000_4000)
    /// `MNT_DONTBROWSE`: not an appropriate path to user data (`nobrowse`).
    public static let dontBrowse = MountFlags(rawValue: 0x0010_0000)
    /// `MNT_IGNORE_OWNERSHIP`: ownership on the volume is ignored (DEV-171).
    public static let ignoreOwnership = MountFlags(rawValue: 0x0020_0000)
    /// `MNT_AUTOMOUNTED`: mounted by the automounter.
    public static let automounted = MountFlags(rawValue: 0x0040_0000)
    /// `MNT_JOURNALED`.
    public static let journaled = MountFlags(rawValue: 0x0080_0000)
    /// `MNT_SNAPSHOT`: the mount is a snapshot (the sealed system volume at "/").
    public static let snapshot = MountFlags(rawValue: 0x4000_0000)
}

/// One entry of the kernel mount table (`getfsstat` with `MNT_NOWAIT`).
///
/// The table comes from kernel-cached data only: reading it never wakes a sleeping disk and never
/// contacts a network server (VIEWS-G260, VIEWS-G264), so it is safe at launch and from timers.
public struct MountEntry: Sendable, Hashable, Codable {
    /// `f_mntonname`: the mount point ("/", "/Volumes/USB").
    public var mountPoint: String
    /// `f_mntfromname`: "/dev/disk4s1", "//alex@nas.local/Photos", "map auto_home".
    public var mountedFrom: String
    /// `f_fstypename`: "apfs", "hfs", "msdos", "exfat", "ntfs", "smbfs", "nfs", "webdav", "autofs" …
    public var fileSystemType: String
    /// `f_flags`.
    public var flags: MountFlags
    /// `f_flags_ext` (`MNT_EXT_FSKIT` = 0x2 marks FSKit mounts).
    public var extendedFlags: UInt32
    /// `f_bsize`.
    public var blockSize: UInt32
    /// `f_blocks`.
    public var totalBlocks: UInt64
    /// `f_bavail` (blocks available to non-superusers).
    public var availableBlocks: UInt64
    /// `f_fsid` (both words): identifies the mount instance.
    public var fileSystemID: [Int32]
    /// `f_owner`: the user that mounted the file system.
    public var ownerUID: UInt32
    /// `f_fssubtype`.
    public var subtype: UInt32

    public init(
        mountPoint: String, mountedFrom: String, fileSystemType: String, flags: MountFlags, extendedFlags: UInt32 = 0,
        blockSize: UInt32 = 4096, totalBlocks: UInt64 = 0, availableBlocks: UInt64 = 0, fileSystemID: [Int32] = [0, 0],
        ownerUID: UInt32 = 0, subtype: UInt32 = 0
    ) {
        self.mountPoint = mountPoint
        self.mountedFrom = mountedFrom
        self.fileSystemType = fileSystemType
        self.flags = flags
        self.extendedFlags = extendedFlags
        self.blockSize = blockSize
        self.totalBlocks = totalBlocks
        self.availableBlocks = availableBlocks
        self.fileSystemID = fileSystemID
        self.ownerUID = ownerUID
        self.subtype = subtype
    }

    /// The mount point as a directory URL.
    public var mountPointURL: URL { URL(fileURLWithPath: mountPoint, isDirectory: true) }

    /// The BSD device name for device-backed mounts ("disk4s1"), `nil` for network and virtual
    /// file systems.
    public var bsdName: String? {
        guard mountedFrom.hasPrefix("/dev/") else { return nil }
        return String(mountedFrom.dropFirst("/dev/".count))
    }

    /// Whether the file system is local (`MNT_LOCAL`) and not one of the network types.
    public var isLocal: Bool { flags.contains(.local) && !Self.networkFileSystemTypes.contains(fileSystemType.lowercased()) }

    /// Whether the mount is an FSKit (user-space) file system (`MNT_EXT_FSKIT`).
    public var isFSKit: Bool { extendedFlags & 0x2 != 0 }

    /// Whether the mount is the Data volume of the root volume group (`MNT_EXT_ROOT_DATA_VOL`).
    public var isRootDataVolume: Bool { extendedFlags & 0x1 != 0 }

    /// Whether the mount is the root file system ("/", `MNT_ROOTFS`).
    public var isRootFileSystem: Bool { flags.contains(.rootFileSystem) || mountPoint == "/" }

    /// Whether the mount is read-only (`MNT_RDONLY`).
    public var isReadOnly: Bool { flags.contains(.readOnly) }

    /// Total capacity in bytes from the cached statistics.
    public var totalBytes: Int64 { Self.bytes(totalBlocks, blockSize) }

    /// Available capacity in bytes from the cached statistics (`f_bavail × f_bsize`, the value of
    /// `volumeAvailableCapacityKey`).
    public var availableBytes: Int64 { Self.bytes(availableBlocks, blockSize) }

    /// A key that is stable for one volume across remounts when no UUID is known
    /// (`f_mntfromname` + `f_fstypename`, VIEWS-G261).
    public var fallbackVolumeKey: String { "\(mountedFrom)|\(fileSystemType)" }

    /// The file-system types that are network file systems.
    public static let networkFileSystemTypes: Set<String> = ["smbfs", "afpfs", "nfs", "webdav", "ftp", "cifs", "cddafs-network"]

    private static func bytes(_ blocks: UInt64, _ size: UInt32) -> Int64 {
        let (product, overflow) = blocks.multipliedReportingOverflow(by: UInt64(size))
        return overflow || product > UInt64(Int64.max) ? Int64.max : Int64(product)
    }
}

/// Reads the kernel mount table. Production: ``SystemMountTable``; tests inject fixed tables.
public protocol MountTableReading: Sendable {
    /// All mounted file systems, from kernel-cached data (no device or server I/O).
    func mounts() -> [MountEntry]
    /// Fresh statistics of one mounted file system (`statfs` with waiting). For network mounts
    /// this may contact the server; callers run it off the main actor with a timeout.
    func statistics(ofMountPoint path: String) throws -> MountEntry
}

/// The production mount table: `getfsstat(MNT_NOWAIT)` and `statfs`.
public struct SystemMountTable: MountTableReading {
    public init() {}

    public func mounts() -> [MountEntry] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return [] }
        // Room for mounts that appear between the two calls.
        let capacity = Int(count) + 16
        let buffer = UnsafeMutablePointer<statfs>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        let filled = getfsstat(buffer, Int32(capacity * MemoryLayout<statfs>.stride), MNT_NOWAIT)
        guard filled > 0 else { return [] }
        return (0..<Int(filled)).map { Self.entry(buffer[$0]) }
    }

    public func statistics(ofMountPoint path: String) throws -> MountEntry {
        var value = statfs()
        guard statfs(path, &value) == 0 else {
            throw ExplorerError.posix(errno, url: URL(fileURLWithPath: path))
        }
        return Self.entry(value)
    }

    static func entry(_ value: statfs) -> MountEntry {
        MountEntry(
            mountPoint: DeviceSupport.string(fixedCString: value.f_mntonname),
            mountedFrom: DeviceSupport.string(fixedCString: value.f_mntfromname),
            fileSystemType: DeviceSupport.string(fixedCString: value.f_fstypename),
            flags: MountFlags(rawValue: value.f_flags),
            extendedFlags: value.f_flags_ext,
            blockSize: value.f_bsize,
            totalBlocks: value.f_blocks,
            availableBlocks: value.f_bavail,
            fileSystemID: [value.f_fsid.val.0, value.f_fsid.val.1],
            ownerUID: value.f_owner,
            subtype: value.f_fssubtype
        )
    }
}
