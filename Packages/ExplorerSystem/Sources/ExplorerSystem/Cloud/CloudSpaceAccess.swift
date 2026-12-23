import Darwin
import ExplorerCore
import Foundation

/// One entry of a folder, from the file system alone.
public struct CloudSpaceEntry: Hashable, Sendable {
    /// Where it is.
    public var url: URL
    /// What it is.
    public var kind: CloudSpaceFacts.Kind
    /// Whether only the entry is on this Mac. The contents of such a folder are never listed:
    /// that would download the list.
    public var isDataless: Bool

    /// An entry.
    public init(url: URL, kind: CloudSpaceFacts.Kind, isDataless: Bool = false) {
        self.url = url
        self.kind = kind
        self.isDataless = isDataless
    }
}

/// What freeing space needs from the system. Production: ``SystemCloudSpaceAccess``; tests inject
/// fakes. Nothing here can delete a file, and ``evict(_:)`` is the system's own way to remove a
/// local copy.
public protocol CloudSpaceAccessing: Sendable {
    /// Reads the facts of an item, never a cached or guessed value.
    func facts(of url: URL, domainRoot: URL) throws -> CloudSpaceFacts
    /// The entries of a folder that is on this Mac.
    func entries(of folder: URL) throws -> [CloudSpaceEntry]
    /// The files any app has open; `nil` when they cannot be found out.
    func openFiles() -> Set<CloudFileID>?
    /// `FileManager.evictUbiquitousItem(at:)`.
    func evict(_ url: URL) throws
}

/// The production implementation. The caller's thread has to run with the policy "do not
/// materialize" (``DeviceWorkQueue`` sets it), so nothing here downloads anything.
public struct SystemCloudSpaceAccess: CloudSpaceAccessing {
    private let reader = SystemCloudResourceReader()

    public init() {}

    public func facts(of url: URL, domainRoot: URL) throws -> CloudSpaceFacts {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw ExplorerError.posix(errno, url: url) }
        let isDataless = info.st_flags & UInt32(SF_DATALESS) != 0
        var facts = CloudSpaceFacts(
            kind: Self.kind(of: url, info: info), fileID: CloudFileID(device: info.st_dev, inode: info.st_ino), size: info.st_size,
            allocatedBytes: Int64(info.st_blocks) * 512, modified: Self.date(info.st_mtimespec), statusChanged: Self.date(info.st_ctimespec),
            linkCount: Int(info.st_nlink), isDataless: isDataless, isUbiquitous: nil, downloadingStatus: nil, isDownloading: nil, isUploaded: nil,
            isUploading: nil, hasConflicts: nil, isExcluded: nil
        )
        var fresh = URL(fileURLWithPath: url.path)
        fresh.removeAllCachedResourceValues()
        let values = try fresh.resourceValues(forKeys: SystemCloudResourceReader.keys.union([.addedToDirectoryDateKey]))
        facts.isUbiquitous = values.isUbiquitousItem
        facts.downloadingStatus = switch values.ubiquitousItemDownloadingStatus {
        case .some(.notDownloaded): .notDownloaded
        case .some(.downloaded): .downloaded
        case .some(.current): .current
        default: nil
        }
        facts.isDownloading = values.ubiquitousItemIsDownloading
        facts.isUploaded = values.ubiquitousItemIsUploaded
        facts.isUploading = values.ubiquitousItemIsUploading
        facts.hasTransferError = values.ubiquitousItemUploadingError != nil || values.ubiquitousItemDownloadingError != nil
        facts.hasConflicts = values.ubiquitousItemHasUnresolvedConflicts
        facts.isExcluded = url.lastPathComponent.lowercased().hasSuffix(".nosync") ? true : values.ubiquitousItemIsExcludedFromSync
        facts.isSyncPaused = (values.allValues[SystemCloudResourceReader.syncPausedKey] as? NSNumber)?.boolValue ?? false
        facts.isPinned = reader.isPinned(url, domainRoot: domainRoot)
        facts.lastOpened = Self.lastOpened(url)
        facts.dateAdded = values.addedToDirectoryDate
        return facts
    }

    public func entries(of folder: URL) throws -> [CloudSpaceEntry] {
        guard let directory = opendir(folder.path) else { throw ExplorerError.posix(errno, url: folder) }
        defer { closedir(directory) }
        var entries: [CloudSpaceEntry] = []
        errno = 0
        while let entry = readdir(directory) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            let url = folder.appendingPathComponent(name) // posix-name: name read from the directory
            var info = stat()
            guard lstat(url.path, &info) == 0 else { continue }
            entries.append(CloudSpaceEntry(url: url, kind: Self.kind(of: url, info: info), isDataless: info.st_flags & UInt32(SF_DATALESS) != 0))
        }
        if errno != 0 { throw ExplorerError.posix(errno, url: folder) }
        return entries
    }

    public func openFiles() -> Set<CloudFileID>? { OpenFileList.current() }

    public func evict(_ url: URL) throws { try reader.evict(url) }

    private static func kind(of url: URL, info: stat) -> CloudSpaceFacts.Kind {
        switch info.st_mode & S_IFMT {
        case S_IFREG: return .file
        case S_IFDIR:
            guard !url.pathExtension.isEmpty else { return .folder }
            return (try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isPackageKey]))?.isPackage == true ? .package : .folder
        default: return .other
        }
    }

    private static func date(_ time: timespec) -> Date {
        Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000)
    }

    /// The date Launch Services writes when an app opens a file. The access time is no help: APFS
    /// updates it only now and then, and backups change it.
    private static func lastOpened(_ url: URL) -> Date? {
        var time = timespec()
        let size = MemoryLayout<timespec>.size
        guard getxattr(url.path, "com.apple.lastuseddate#PS", &time, size, 0, XATTR_NOFOLLOW) == size, time.tv_sec > 0 else { return nil }
        return date(time)
    }
}

/// The files that apps have open, by identity (DEV-211): one look at the open files of every
/// process of the user takes about 15 ms, while asking the system who has *one* file open
/// (`proc_listpidspath`) takes up to 400 ms.
///
/// Processes of other users and of macOS do not show their files; the system itself refuses to
/// free a file that has open descriptors, so this check is the first of two.
enum OpenFileList {
    static func current() -> Set<CloudFileID>? {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var processes = [pid_t](repeating: 0, count: Int(count) + 64)
        let listed = proc_listallpids(&processes, Int32(processes.count * MemoryLayout<pid_t>.stride))
        guard listed > 0 else { return nil }
        var files: Set<CloudFileID> = []
        let stride = MemoryLayout<proc_fdinfo>.stride
        for process in processes.prefix(Int(listed)) where process > 0 {
            let needed = proc_pidinfo(process, PROC_PIDLISTFDS, 0, nil, 0)
            guard needed > 0 else { continue }
            var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(needed) / stride + 16)
            let read = proc_pidinfo(process, PROC_PIDLISTFDS, 0, &descriptors, Int32(descriptors.count * stride))
            guard read > 0 else { continue }
            for descriptor in descriptors.prefix(Int(read) / stride) where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
                var info = vnode_fdinfo()
                let size = Int32(MemoryLayout<vnode_fdinfo>.size)
                guard proc_pidfdinfo(process, descriptor.proc_fd, PROC_PIDFDVNODEINFO, &info, size) == size else { continue }
                let status = info.pvi.vi_stat
                files.insert(CloudFileID(device: Int32(bitPattern: status.vst_dev), inode: status.vst_ino))
            }
        }
        return files
    }
}
