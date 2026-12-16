import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// What the engine needs to know about a volume (OPS-G006, OPS-046, OPS-053, OPS-057, DEV-013).
public struct VolumeCapability: Hashable, Sendable {
    /// The mount point as `statfs` reports it ("/System/Volumes/Data", "/Volumes/USB").
    public var mountPoint: String
    /// The volume's root as the system presents it (`volumeURL`: "/" for the startup volume's
    /// data volume, whose items appear under "/" through firmlinks). Volume-relative paths of the
    /// Trash ledger and the journal are relative to it.
    public var rootPath: String
    /// `st_dev` of the volume.
    public var device: Int64
    /// `volumeUUIDString`, when the volume has one.
    public var uuid: String?
    /// The volume name.
    public var name: String
    /// The `statfs` type ("apfs", "hfs", "msdos", "exfat", "smbfs", …).
    public var fileSystemType: String
    /// `VOL_CAP_INT_RENAME_SWAP`.
    public var supportsSwapRenaming: Bool
    /// `VOL_CAP_INT_RENAME_EXCL`.
    public var supportsExclusiveRenaming: Bool
    /// `volumeSupportsFileCloning` (APFS clones).
    public var supportsCloning: Bool
    public var isCaseSensitive: Bool
    /// `volumeSupportsPersistentIDs` (file IDs survive remounts; false on FAT).
    public var supportsPersistentIDs: Bool
    public var supportsHardLinks: Bool
    public var supportsSymbolicLinks: Bool
    /// The largest file the file system accepts (FAT32: 4 GiB − 1).
    public var maximumFileSize: Int64?
    /// `pathconf(_PC_NAME_MAX)`.
    public var maximumNameLength: Int?
    public var isReadOnly: Bool
    public var isRemovable: Bool
    public var isEjectable: Bool
    /// `volumeIsInternal` (`nil` when the system does not say).
    public var isInternal: Bool?
    public var isLocal: Bool
    /// Whether items on the volume can go to a Trash (DEV-054): a local, writable volume, where
    /// `FileManager.url(for: .trashDirectory, …, appropriateFor:)` resolves or can be created.
    /// Network shares (SMB, NFS, WebDAV, FTP, AFP) and read-only volumes have none, so Move to
    /// Trash goes straight to the "delete immediately" question there, without a trash attempt.
    public var supportsTrash: Bool

    public init(
        mountPoint: String, rootPath: String? = nil, device: Int64, uuid: String? = nil, name: String, fileSystemType: String,
        supportsSwapRenaming: Bool = false, supportsExclusiveRenaming: Bool = false, supportsCloning: Bool = false,
        isCaseSensitive: Bool = false, supportsPersistentIDs: Bool = true, supportsHardLinks: Bool = true,
        supportsSymbolicLinks: Bool = true, maximumFileSize: Int64? = nil, maximumNameLength: Int? = nil,
        isReadOnly: Bool = false, isRemovable: Bool = false, isEjectable: Bool = false, isInternal: Bool? = true, isLocal: Bool = true,
        supportsTrash: Bool? = nil
    ) {
        self.mountPoint = mountPoint
        self.rootPath = rootPath ?? mountPoint
        self.device = device
        self.uuid = uuid
        self.name = name
        self.fileSystemType = fileSystemType
        self.supportsSwapRenaming = supportsSwapRenaming
        self.supportsExclusiveRenaming = supportsExclusiveRenaming
        self.supportsCloning = supportsCloning
        self.isCaseSensitive = isCaseSensitive
        self.supportsPersistentIDs = supportsPersistentIDs
        self.supportsHardLinks = supportsHardLinks
        self.supportsSymbolicLinks = supportsSymbolicLinks
        self.maximumFileSize = maximumFileSize
        self.maximumNameLength = maximumNameLength
        self.isReadOnly = isReadOnly
        self.isRemovable = isRemovable
        self.isEjectable = isEjectable
        self.isInternal = isInternal
        self.isLocal = isLocal
        self.supportsTrash = supportsTrash ?? Self.hasTrash(fileSystemType: fileSystemType, isLocal: isLocal, isReadOnly: isReadOnly)
    }

    /// The default of ``supportsTrash``: local, writable, not a network file system.
    public static func hasTrash(fileSystemType: String, isLocal: Bool, isReadOnly: Bool) -> Bool {
        isLocal && !isReadOnly && !networkFileSystems.contains(fileSystemType)
    }

    /// The network file systems of OPS-048 and OPS-G029.
    public static let networkFileSystems: Set<String> = ["smbfs", "afpfs", "nfs", "webdav", "ftp", "cifs"]

    /// Whether the volume is a network share.
    public var isNetwork: Bool { Self.networkFileSystems.contains(fileSystemType) || !isLocal }

    /// Whether the file system is a Mac file system that stores extended attributes natively
    /// (non-Mac volumes store them as `._` AppleDouble files, OPS-054).
    public var storesExtendedAttributesNatively: Bool { ["apfs", "hfs"].contains(fileSystemType) }

    /// FAT and exFAT keep modification times with 2 s resolution (OPS-060) and synthesize inode
    /// numbers (journal identity falls back to path, size and mtime, OPS-G009).
    public var hasCoarseTimestamps: Bool { ["msdos", "exfat", "fat", "fat32"].contains(fileSystemType) }

    /// Whether a copy reports done only after a final `F_FULLFSYNC` (OPS-G008).
    public var needsFinalFlush: Bool { isRemovable || isEjectable || isInternal == false || isNetwork }

    /// The naming rules of the volume (OPS-073, DEV-013, DEV-055).
    public func nameRules(windowsRulesEverywhere: Bool) -> NameValidator.NameRules {
        NameValidator.NameRules.forFileSystem(
            fileSystemType, windowsRulesEverywhere: windowsRulesEverywhere, isCaseSensitive: isCaseSensitive,
            maximumNameLength: maximumNameLength
        )
    }

    /// The facts in the form of ExplorerCore's `VolumeInfo`.
    public var volumeInfo: VolumeInfo {
        VolumeInfo(
            mountPoint: URL(fileURLWithPath: mountPoint, isDirectory: true), name: name, fileSystemType: fileSystemType,
            volumeUUID: uuid, isLocal: isLocal, isReadOnly: isReadOnly, isRemovable: isRemovable, isEjectable: isEjectable,
            isInternal: isInternal ?? false, isCaseSensitive: isCaseSensitive, maximumFileSize: maximumFileSize,
            maximumNameLength: maximumNameLength, volumeClass: isNetwork ? .network : (hasCoarseTimestamps ? .localSlow : .localFast)
        )
    }

    /// The state the error classifier needs (OPS-G029).
    public func classifierState(isPresent: Bool, isUbiquitous: Bool = false) -> ErrorClassifier.VolumeState {
        ErrorClassifier.VolumeState(isNetwork: isNetwork, isPresent: isPresent, isRemovableOrOptical: isRemovable || isEjectable, isUbiquitous: isUbiquitous)
    }
}

/// Probes and caches volume capabilities per device (OPS-G006: "cached per volumeUUIDString").
///
/// `adjust` lets tests pretend that a volume lacks a capability (for example to exercise the
/// placeholder and backup methods on the APFS temporary folder); production passes `nil`.
public final class VolumeCapabilities: Sendable {
    private let cache = Mutex<[Int64: VolumeCapability]>([:])
    /// The names of the volumes probed so far, by UUID (and by mount point for volumes without
    /// one); kept after unmounts so undo can name a disconnected volume (DEVICES-G9).
    private let names = Mutex<[String: String]>([:])
    private let adjust: (@Sendable (inout VolumeCapability) -> Void)?

    public init(adjust: (@Sendable (inout VolumeCapability) -> Void)? = nil) {
        self.adjust = adjust
    }

    /// The capability of the volume that holds `url` (or its nearest existing ancestor).
    /// Blocking; call from a job's queue.
    public func capability(for url: URL) throws(ExplorerError) -> VolumeCapability {
        var path = url.standardizedFileURL.path
        var info = stat()
        while lstat(path, &info) != 0 {
            let parent = (path as NSString).deletingLastPathComponent
            if parent == path || parent.isEmpty { throw ExplorerError.posix(ENOENT, url: url) }
            path = parent
        }
        if let cached = cache.withLock({ $0[Int64(info.st_dev)] }) { return cached }
        var capability = try Self.probe(path: path, device: Int64(info.st_dev))
        adjust?(&capability)
        let result = capability
        cache.withLock { $0[result.device] = result }
        names.withLock { $0[result.uuid ?? result.mountPoint] = result.name }
        return result
    }

    /// The name of a volume seen before by its UUID (or mount point), mounted or not.
    public func knownName(forUUID uuid: String) -> String? {
        names.withLock { $0[uuid] }
    }

    /// The capability of the volume with device number `device`, if it was probed.
    public func cachedCapability(device: Int64) -> VolumeCapability? {
        cache.withLock { $0[device] }
    }

    /// Forgets a volume (after an unmount or a remount).
    public func invalidate(device: Int64? = nil) {
        cache.withLock { cache in
            if let device { cache[device] = nil } else { cache.removeAll() }
        }
    }

    /// Whether the volume with `device` is still mounted (`statfs` of its mount point reports the
    /// same device). Used to tell a vanished device from a failing one (OPS-G029, OPS-G032).
    public func isMounted(_ capability: VolumeCapability) -> Bool {
        var info = stat()
        guard stat(capability.mountPoint, &info) == 0 else { return false }
        return Int64(info.st_dev) == capability.device
    }

    /// The root path (`volumeURL`) of the mounted volume with `uuid`, if it is mounted.
    public func rootPath(forUUID uuid: String) -> String? {
        let keys: [URLResourceKey] = [.volumeUUIDStringKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: []) ?? []
        for volume in volumes where (try? volume.resourceValues(forKeys: Set(keys)))?.volumeUUIDString == uuid {
            return canonicalPath(Location.normalizedPath(volume.path))
        }
        return nil
    }

    /// The mounted volume with a UUID, if any (a volume that came back, OPS-G032, OPS-048).
    public func mountedVolume(uuid: String) -> VolumeCapability? {
        let keys: [URLResourceKey] = [.volumeUUIDStringKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: []) ?? []
        for volume in volumes {
            guard (try? volume.resourceValues(forKeys: Set(keys)))?.volumeUUIDString == uuid else { continue }
            var info = stat()
            if lstat(volume.path, &info) == 0 { invalidate(device: Int64(info.st_dev)) }
            return try? capability(for: volume)
        }
        return nil
    }

    // MARK: Probing

    private static func probe(path: String, device: Int64) throws(ExplorerError) -> VolumeCapability {
        var fileSystem = statfs()
        guard statfs(path, &fileSystem) == 0 else { throw ExplorerError.posix(errno, url: URL(fileURLWithPath: path)) }
        let type = withUnsafeBytes(of: fileSystem.f_fstypename) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        let mountPoint = withUnsafeBytes(of: fileSystem.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [
            .volumeUUIDStringKey, .volumeNameKey, .volumeSupportsSwapRenamingKey, .volumeSupportsExclusiveRenamingKey,
            .volumeSupportsFileCloningKey, .volumeSupportsCaseSensitiveNamesKey, .volumeSupportsPersistentIDsKey,
            .volumeSupportsHardLinksKey, .volumeSupportsSymbolicLinksKey, .volumeMaximumFileSizeKey, .volumeIsReadOnlyKey,
            .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey, .volumeIsLocalKey, .volumeURLKey,
        ]
        let values = try? url.resourceValues(forKeys: keys)
        let nameMax = pathconf(path, _PC_NAME_MAX)
        return VolumeCapability(
            mountPoint: mountPoint,
            rootPath: values?.volume.map { canonicalPath(Location.normalizedPath($0.path)) },
            device: device,
            uuid: values?.volumeUUIDString,
            name: values?.volumeName ?? (mountPoint as NSString).lastPathComponent,
            fileSystemType: type.lowercased(),
            supportsSwapRenaming: values?.volumeSupportsSwapRenaming ?? false,
            supportsExclusiveRenaming: values?.volumeSupportsExclusiveRenaming ?? false,
            supportsCloning: values?.volumeSupportsFileCloning ?? false,
            isCaseSensitive: values?.volumeSupportsCaseSensitiveNames ?? false,
            supportsPersistentIDs: values?.volumeSupportsPersistentIDs ?? false,
            supportsHardLinks: values?.volumeSupportsHardLinks ?? false,
            supportsSymbolicLinks: values?.volumeSupportsSymbolicLinks ?? true,
            maximumFileSize: values?.volumeMaximumFileSize.map(Int64.init),
            maximumNameLength: nameMax > 0 ? nameMax : nil,
            isReadOnly: values?.volumeIsReadOnly ?? (fileSystem.f_flags & UInt32(MNT_RDONLY) != 0),
            isRemovable: values?.volumeIsRemovable ?? false,
            isEjectable: values?.volumeIsEjectable ?? false,
            isInternal: values?.volumeIsInternal,
            isLocal: values?.volumeIsLocal ?? (fileSystem.f_flags & UInt32(MNT_LOCAL) != 0)
        )
    }
}

/// A path with its symbolic links resolved (`/var` → `/private/var`), so volume-relative paths
/// of the ledger and the journal are stable.
func canonicalPath(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
}

/// The capacity numbers of a destination volume for the free-space pre-flight (OPS-046, OPS-069).
enum VolumeSpace {
    /// Space available for important usage (includes purgeable space) or the strict available
    /// space where the system does not report it.
    static func available(at url: URL) -> Int64? {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }
}
