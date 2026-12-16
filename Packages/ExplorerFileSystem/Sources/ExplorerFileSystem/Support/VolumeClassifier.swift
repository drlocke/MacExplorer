import Darwin
import ExplorerCore
import Foundation

/// Classifies volumes into Core's ``VolumeClass`` from facts that cost no I/O beyond `statfs`
/// (VIEWS-G270, VIEWS-G273).
///
/// The network and slow-volume policy (no per-item reads during listing, display names are
/// file names, icons from UTTypes, T2 only for visible rows) applies to network file systems,
/// to FAT/exFAT flash media and to user-space file systems. Rotational disks and cloud roots
/// are recognized by ExplorerSystem (IOKit, File Provider) and passed in.
public enum VolumeClassifier {
    /// `statfs` type names of network file systems.
    public static let networkFileSystemTypes: Set<String> = [
        "smbfs", "afpfs", "nfs", "webdav", "ftp", "cifs", "sshfs", "davfs", "9p",
    ]

    /// `statfs` type names of local but slow file systems (flash media, user-space modules).
    public static let slowFileSystemTypes: Set<String> = [
        "msdos", "exfat", "fat32", "fat", "ntfs", "udf", "cd9660", "cddafs", "macfuse", "osxfuse", "fusefs", "fuse",
        "fuse-t", "fskit", "lifs",
    ]

    /// Volumes that deliver no reliable change notifications and are polled instead (VIEW-204:
    /// NFS, WebDAV, some NAS).
    public static let pollingFileSystemTypes: Set<String> = ["nfs", "webdav", "ftp", "davfs", "sshfs", "9p"]

    /// Volumes whose change notifications come from kernel vnode events instead of FSEvents
    /// (VIEW-204: SMB).
    public static let vnodeEventFileSystemTypes: Set<String> = ["smbfs", "afpfs", "cifs"]

    /// The class of a volume from its type and flags.
    public static func volumeClass(fileSystemType: String, isLocal: Bool, isRotational: Bool = false, isCloud: Bool = false) -> VolumeClass {
        let type = fileSystemType.lowercased()
        if isCloud { return .cloud }
        if !isLocal || networkFileSystemTypes.contains(type) { return .network }
        if slowFileSystemTypes.contains(type) { return .localSlow }
        return isRotational ? .localRotational : .localFast
    }

    /// Whether the network and slow-volume policy applies to a file system (VIEWS-G273).
    public static func usesNetworkPolicy(fileSystemType: String, isLocal: Bool) -> Bool {
        volumeClass(fileSystemType: fileSystemType, isLocal: isLocal).usesNetworkPolicy
    }

    /// How changes on a volume are observed (VIEW-204).
    public enum ChangeNotificationMechanism: String, Sendable, Hashable, CaseIterable {
        /// File-system events (local volumes).
        case fileSystemEvents
        /// Kernel vnode notifications (`O_EVTONLY` + kqueue, SMB).
        case vnodeEvents
        /// No notifications: poll while visible (NFS, WebDAV).
        case polling
    }

    /// The mechanism for a file system type.
    public static func changeNotificationMechanism(fileSystemType: String, isLocal: Bool) -> ChangeNotificationMechanism {
        let type = fileSystemType.lowercased()
        if pollingFileSystemTypes.contains(type) { return .polling }
        if vnodeEventFileSystemTypes.contains(type) || !isLocal { return .vnodeEvents }
        return .fileSystemEvents
    }

    /// The `statfs` facts of the volume holding `path` (the kernel answers from its mount
    /// table; no server round trip).
    public struct MountFacts: Sendable, Hashable {
        /// The mount point ("/", "/Volumes/USB").
        public var mountPoint: String
        /// The type name ("apfs", "smbfs").
        public var fileSystemType: String
        /// The device the volume was mounted from ("/dev/disk4s1", "//alex@server/share").
        public var mountedFrom: String
        public var isLocal: Bool
        public var isReadOnly: Bool
        /// `MNT_DONTBROWSE`: hidden from the user interface.
        public var isHiddenFromBrowsing: Bool
        /// The `fsid` of the volume (distinguishes volumes without UUIDs).
        public var fileSystemID: fsid_t

        public static func == (lhs: MountFacts, rhs: MountFacts) -> Bool {
            lhs.mountPoint == rhs.mountPoint && lhs.fileSystemType == rhs.fileSystemType && lhs.mountedFrom == rhs.mountedFrom
                && lhs.isLocal == rhs.isLocal && lhs.isReadOnly == rhs.isReadOnly
                && lhs.fileSystemID.val.0 == rhs.fileSystemID.val.0 && lhs.fileSystemID.val.1 == rhs.fileSystemID.val.1
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(mountPoint)
            hasher.combine(fileSystemType)
            hasher.combine(mountedFrom)
        }

        /// The class of the volume (rotational and cloud facts come from ExplorerSystem).
        public var volumeClass: VolumeClass { VolumeClassifier.volumeClass(fileSystemType: fileSystemType, isLocal: isLocal) }
        /// Whether the network and slow-volume policy applies.
        public var usesNetworkPolicy: Bool { volumeClass.usesNetworkPolicy }
        /// How changes are observed.
        public var changeNotificationMechanism: ChangeNotificationMechanism {
            VolumeClassifier.changeNotificationMechanism(fileSystemType: fileSystemType, isLocal: isLocal)
        }
    }

    /// Reads the mount facts of the volume holding `path` (`statfs`, blocking but answered by
    /// the kernel's mount table).
    public static func mountFacts(forPath path: String) throws(ExplorerError) -> MountFacts {
        var info = statfs()
        guard systemStatfs(path, &info) == 0 else { throw POSIX.error(path: path) }
        return mountFacts(from: info)
    }

    /// The mount facts of every mounted volume (`getfsstat` with `MNT_NOWAIT`, which never
    /// contacts a server).
    public static func mountedVolumes() -> [MountFacts] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return [] }
        var buffer = Array(repeating: Darwin.statfs(), count: Int(count) + 8)
        let filled = buffer.withUnsafeMutableBufferPointer { pointer in
            getfsstat(pointer.baseAddress, Int32(pointer.count * MemoryLayout<statfs>.stride), MNT_NOWAIT)
        }
        guard filled > 0 else { return [] }
        return buffer.prefix(Int(filled)).map(mountFacts(from:))
    }

    static func mountFacts(from info: statfs) -> MountFacts {
        func string<T>(_ tuple: T) -> String {
            withUnsafeBytes(of: tuple) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        return MountFacts(
            mountPoint: string(info.f_mntonname),
            fileSystemType: string(info.f_fstypename),
            mountedFrom: string(info.f_mntfromname),
            isLocal: info.f_flags & UInt32(MNT_LOCAL) != 0,
            isReadOnly: info.f_flags & UInt32(MNT_RDONLY) != 0,
            isHiddenFromBrowsing: info.f_flags & UInt32(MNT_DONTBROWSE) != 0,
            fileSystemID: info.f_fsid
        )
    }
}

/// The process's open-file limit and descriptor count (TABS-G11 steps 1 and 7, OPS-G018).
public enum DescriptorLimit {
    /// The largest soft limit MacExplorer asks for (`OPEN_MAX`, 10 240).
    public static let preferredLimit: rlim_t = rlim_t(OPEN_MAX)

    /// The system calls behind the limit; tests inject a Mac whose `kern.maxfilesperproc` is
    /// below `OPEN_MAX`, where `setrlimit` refuses a larger soft limit with `EINVAL`.
    struct SystemCalls: Sendable {
        /// `getrlimit(RLIMIT_NOFILE)`, `nil` on failure (errno set).
        var getLimit: @Sendable () -> rlimit?
        /// `setrlimit(RLIMIT_NOFILE)`, `0` or an errno value.
        var setLimit: @Sendable (rlimit) -> Int32
        /// `sysctl kern.maxfilesperproc`, `nil` when it cannot be read.
        var maximumFilesPerProcess: @Sendable () -> rlim_t?

        static let live = SystemCalls(
            getLimit: {
                var limit = rlimit()
                return getrlimit(RLIMIT_NOFILE, &limit) == 0 ? limit : nil
            },
            setLimit: { limit in
                var limit = limit
                return setrlimit(RLIMIT_NOFILE, &limit) == 0 ? 0 : errno
            },
            maximumFilesPerProcess: {
                var value: Int32 = 0
                var size = MemoryLayout<Int32>.size
                guard sysctlbyname("kern.maxfilesperproc", &value, &size, nil, 0) == 0, value > 0 else { return nil }
                return rlim_t(value)
            }
        )
    }

    /// The current soft and hard `RLIMIT_NOFILE`.
    public static func current() -> (soft: rlim_t, hard: rlim_t)? {
        var limit = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &limit) == 0 else { return nil }
        return (limit.rlim_cur, limit.rlim_max)
    }

    /// `kern.maxfilesperproc`: the most descriptors the kernel allows one process, `nil` when the
    /// value cannot be read.
    public static func maximumFilesPerProcess() -> rlim_t? {
        SystemCalls.live.maximumFilesPerProcess()
    }

    /// The soft limit a launch asks for: min(`wanted`, hard limit, `kern.maxfilesperproc`),
    /// never below the inherited soft limit (a larger inherited limit stays, OPS-G018).
    public static func targetLimit(soft: rlim_t, hard: rlim_t, maximumFilesPerProcess: rlim_t?, wanted: rlim_t = preferredLimit) -> rlim_t {
        var target = min(wanted, hard)
        if let maximumFilesPerProcess, maximumFilesPerProcess > 0 { target = min(target, maximumFilesPerProcess) }
        return max(soft, target)
    }

    /// Raises the soft `RLIMIT_NOFILE` from launchd's default of 256 to
    /// min(`OPEN_MAX`, `rlim_max`, `kern.maxfilesperproc`) (OPS-G018; called by the app before
    /// anything opens descriptors). `setrlimit` refuses a soft limit above
    /// `kern.maxfilesperproc` with `EINVAL`, so that value caps the request. Returns the soft
    /// limit in effect afterwards; a failure is logged and the old limit kept.
    @discardableResult
    public static func raiseSoftLimit(to wanted: rlim_t = preferredLimit) -> rlim_t {
        raiseSoftLimit(to: wanted, using: .live)
    }

    static func raiseSoftLimit(to wanted: rlim_t, using calls: SystemCalls) -> rlim_t {
        guard let limit = calls.getLimit() else {
            Log.app.error("getrlimit(RLIMIT_NOFILE) failed with errno \(errno, privacy: .public)")
            return 256
        }
        let perProcess = calls.maximumFilesPerProcess()
        let target = targetLimit(soft: limit.rlim_cur, hard: limit.rlim_max, maximumFilesPerProcess: perProcess, wanted: wanted)
        guard limit.rlim_cur < target else { return limit.rlim_cur }
        var raised = limit
        raised.rlim_cur = target
        let code = calls.setLimit(raised)
        guard code == 0 else {
            Log.app.error("setrlimit(RLIMIT_NOFILE, \(target, privacy: .public)) failed with errno \(code, privacy: .public)")
            return limit.rlim_cur
        }
        Log.app.info(
            "Raised RLIMIT_NOFILE from \(limit.rlim_cur, privacy: .public) to \(target, privacy: .public) (hard \(limit.rlim_max, privacy: .public), kern.maxfilesperproc \(perProcess ?? 0, privacy: .public))"
        )
        return target
    }

    /// The number of descriptors the process has open (`proc_pidinfo(PROC_PIDLISTFDS)`).
    public static func openDescriptorCount() -> Int {
        openDescriptors().count
    }

    /// The descriptors the process has open (`proc_pidinfo(PROC_PIDLISTFDS)`), for the
    /// diagnostics of TABS-G11 rule 7.
    public static func openDescriptors() -> [Int32] {
        let pid = getpid()
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        let capacity = Int(size) / MemoryLayout<proc_fdinfo>.stride + 64
        var buffer = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        let filled = buffer.withUnsafeMutableBytes { raw in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, Int32(raw.count))
        }
        guard filled > 0 else { return [] }
        return buffer.prefix(Int(filled) / MemoryLayout<proc_fdinfo>.stride).map(\.proc_fd)
    }
}
