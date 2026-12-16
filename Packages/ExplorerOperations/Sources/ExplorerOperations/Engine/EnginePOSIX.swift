import Darwin
import ExplorerCore
import Foundation

/// An open file descriptor owned by a worker; closed exactly once (explicitly or on deinit).
/// Confined to the job's private queue.
final class OwnedDescriptor {
    let fd: Int32
    private var isOpen = true
    private let hooks: IOHooks?

    init(_ fd: Int32, hooks: IOHooks?) {
        self.fd = fd
        self.hooks = hooks
        hooks?.descriptorOpened()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        Darwin.close(fd)
        hooks?.descriptorClosed()
    }

    deinit { close() }
}

/// The descriptor-relative system calls of the engine (OPS-057, OPS-G005, OPS-G006, OPS-G020).
///
/// Every call is retried on `EINTR` (OPS-G029), consults the injected ``IOHooks`` and throws
/// ``EngineIOError`` with the `errno`. Every descriptor is opened close-on-exec (OPS-G018).
/// All functions block; they run on a job's private queue.
struct EnginePOSIX {
    let hooks: IOHooks?
    /// The most descriptors one ``DirectoryCursor`` of the job keeps open, from the job's
    /// descriptor reservation (OPS-G019, OPS-G020).
    let directoryCursorLimit: Int

    init(hooks: IOHooks?, directoryCursorLimit: Int = DirectoryCursor.defaultMaximumOpen) {
        self.hooks = hooks
        self.directoryCursorLimit = max(2, directoryCursorLimit)
    }

    // MARK: Opening

    /// Opens a directory by absolute path (the root of a walk). Destination directories open
    /// for search only (`O_SEARCH`), so write-only folders (drop boxes, NAV-G025) work: the
    /// engine never lists a destination, it only creates, probes and renames names in it.
    func openDirectory(path: String, call: IOCall = .openSource) throws(EngineIOError) -> OwnedDescriptor {
        try hooks?.check(call, path: path)
        if call.opensDirectoryForSearch {
            var fd: Int32
            repeat { fd = Darwin.open(path, O_SEARCH | O_CLOEXEC) } while fd < 0 && errno == EINTR
            if fd >= 0 { return OwnedDescriptor(fd, hooks: hooks) }
            if !Self.searchUnsupported(errno) { throw .posix(errno, call: call, path: path) }
        }
        let fd = try retrying(call, path) { Darwin.open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC) }
        return OwnedDescriptor(fd, hooks: hooks)
    }

    /// File systems that reject `O_SEARCH` fall back to `O_RDONLY`.
    private static func searchUnsupported(_ code: Int32) -> Bool {
        code == EINVAL || code == ENOTSUP || code == EOPNOTSUPP
    }

    /// Opens `name` inside the directory `dir`.
    func open(_ dir: Int32, _ name: String, flags: Int32, mode: mode_t = 0, call: IOCall) throws(EngineIOError) -> OwnedDescriptor {
        try hooks?.check(call, path: name)
        let fd = try retrying(call, name) { openat(dir, name, flags | O_CLOEXEC, mode) }
        return OwnedDescriptor(fd, hooks: hooks)
    }

    /// Opens a subdirectory (never following a link); destination directories for search only.
    func openSubdirectory(_ dir: Int32, _ name: String, call: IOCall = .openSource) throws(EngineIOError) -> OwnedDescriptor {
        if call.opensDirectoryForSearch {
            try hooks?.check(call, path: name)
            var fd: Int32
            repeat { fd = openat(dir, name, O_SEARCH | O_NOFOLLOW | O_CLOEXEC) } while fd < 0 && errno == EINTR
            if fd >= 0 { return OwnedDescriptor(fd, hooks: hooks) }
            if !Self.searchUnsupported(errno) { throw .posix(errno, call: call, path: name) }
            let fallback = try retrying(call, name) { openat(dir, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) }
            return OwnedDescriptor(fallback, hooks: hooks)
        }
        return try open(dir, name, flags: O_RDONLY | O_DIRECTORY | O_NOFOLLOW, call: call)
    }

    // MARK: Status

    /// `fstatat` without following links; `nil` when nothing exists under the name.
    func status(_ dir: Int32, _ name: String) throws(EngineIOError) -> stat? {
        try hooks?.check(.readMetadata, path: name)
        var info = stat()
        while fstatat(dir, name, &info, AT_SYMLINK_NOFOLLOW) != 0 {
            let code = errno
            if code == EINTR { continue }
            if code == ENOENT || code == ENOTDIR { return nil }
            throw .posix(code, call: .readMetadata, path: name)
        }
        return info
    }

    /// `fstat` of an open descriptor.
    func status(_ fd: Int32, path: String) throws(EngineIOError) -> stat {
        var info = stat()
        while fstat(fd, &info) != 0 {
            let code = errno
            if code == EINTR { continue }
            throw .posix(code, call: .readMetadata, path: path)
        }
        return info
    }

    /// `lstat` by absolute path; `nil` when nothing exists.
    func status(path: String) throws(EngineIOError) -> stat? {
        try hooks?.check(.readMetadata, path: path)
        var info = stat()
        while lstat(path, &info) != 0 {
            let code = errno
            if code == EINTR { continue }
            if code == ENOENT || code == ENOTDIR { return nil }
            throw .posix(code, call: .readMetadata, path: path)
        }
        return info
    }

    /// The names in a directory (without "." and ".."), read through a transient descriptor.
    func directoryNames(_ dir: Int32, path: String) throws(EngineIOError) -> [String] {
        try hooks?.check(.readMetadata, path: path)
        let fd = try retrying(.readMetadata, path) { openat(dir, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC) }
        hooks?.descriptorOpened()
        defer { hooks?.descriptorClosed() }
        guard let stream = fdopendir(fd) else {
            let code = errno
            Darwin.close(fd)
            throw .posix(code, call: .readMetadata, path: path)
        }
        defer { closedir(stream) }
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(stream) else {
                if errno != 0 { throw .posix(errno, call: .readMetadata, path: path) }
                break
            }
            let name = withUnsafePointer(to: entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            names.append(name)
        }
        return names
    }

    /// The target of a symbolic link.
    func linkTarget(_ dir: Int32, _ name: String) throws(EngineIOError) -> String {
        try hooks?.check(.readMetadata, path: name)
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        var length = -1
        while true {
            length = readlinkat(dir, name, &buffer, buffer.count - 1)
            if length >= 0 { break }
            let code = errno
            if code == EINTR { continue }
            throw .posix(code, call: .readMetadata, path: name)
        }
        return String(decoding: buffer.prefix(length).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    // MARK: Creating

    /// Creates a directory.
    func makeDirectory(_ dir: Int32, _ name: String, mode: mode_t = 0o777) throws(EngineIOError) {
        try hooks?.check(.create, path: name)
        try retryingStatus(.create, name) { mkdirat(dir, name, mode) }
    }

    /// Creates a symbolic link `name` → `target`.
    func makeSymbolicLink(_ dir: Int32, _ name: String, target: String) throws(EngineIOError) {
        try hooks?.check(.create, path: name)
        try retryingStatus(.create, name) { symlinkat(target, dir, name) }
    }

    /// Creates a hard link.
    func makeHardLink(fromDir: Int32, _ fromName: String, toDir: Int32, _ toName: String) throws(EngineIOError) {
        try hooks?.check(.create, path: toName)
        try retryingStatus(.create, toName) { linkat(fromDir, fromName, toDir, toName, 0) }
    }

    /// Clones `source` into `dir` under `name` (APFS; atomic, `EEXIST` on collision).
    func clone(_ source: Int32, into dir: Int32, _ name: String) throws(EngineIOError) {
        try hooks?.check(.clone, path: name)
        try retryingStatus(.clone, name) { fclonefileat(source, dir, name, UInt32(CLONE_NOFOLLOW | CLONE_ACL)) }
    }

    // MARK: Renaming and removing

    /// `renameatx_np(RENAME_EXCL)`: fails with `EEXIST` instead of replacing.
    func renameExclusive(_ fromDir: Int32, _ from: String, _ toDir: Int32, _ to: String) throws(EngineIOError) {
        try hooks?.check(.renameExclusive, path: to)
        try retryingStatus(.renameExclusive, to) { renameatx_np(fromDir, from, toDir, to, UInt32(RENAME_EXCL)) }
    }

    /// `renameatx_np(RENAME_SWAP)`. Only called on volumes that advertise swap renaming
    /// (OPS-G006: on FAT32 a swap reports success while overwriting the destination).
    func renameSwap(_ dir: Int32, _ first: String, _ second: String, capability: VolumeCapability) throws(EngineIOError) {
        guard capability.supportsSwapRenaming else { throw .posix(ENOTSUP, call: .renameSwap, path: second) }
        try hooks?.check(.renameSwap, path: second)
        try retryingStatus(.renameSwap, second) { renameatx_np(dir, first, dir, second, UInt32(RENAME_SWAP)) }
    }

    /// `renameatx_np(RENAME_SWAP)` between two folders of one volume (a temp staged outside a
    /// cloud folder takes the original's place, OPS-G005).
    func renameSwap(_ firstDir: Int32, _ first: String, _ secondDir: Int32, _ second: String, capability: VolumeCapability) throws(EngineIOError) {
        guard capability.supportsSwapRenaming else { throw .posix(ENOTSUP, call: .renameSwap, path: second) }
        try hooks?.check(.renameSwap, path: second)
        try retryingStatus(.renameSwap, second) { renameatx_np(firstDir, first, secondDir, second, UInt32(RENAME_SWAP)) }
    }

    /// A plain `renameat` (replaces an existing destination; used only for own placeholders,
    /// case-only renames and own backups).
    func rename(_ fromDir: Int32, _ from: String, _ toDir: Int32, _ to: String) throws(EngineIOError) {
        try hooks?.check(.rename, path: to)
        try retryingStatus(.rename, to) { renameat(fromDir, from, toDir, to) }
    }

    /// Removes a file or link.
    func unlink(_ dir: Int32, _ name: String) throws(EngineIOError) {
        try hooks?.check(.unlink, path: name)
        try retryingStatus(.unlink, name) { unlinkat(dir, name, 0) }
    }

    /// Removes an empty directory.
    func removeDirectory(_ dir: Int32, _ name: String) throws(EngineIOError) {
        try hooks?.check(.removeDirectory, path: name)
        try retryingStatus(.removeDirectory, name) { unlinkat(dir, name, AT_REMOVEDIR) }
    }

    // MARK: Metadata

    /// Sets the flags of an open descriptor.
    func setFlags(_ fd: Int32, _ flags: UInt32, path: String) throws(EngineIOError) {
        try hooks?.check(.setFlags, path: path)
        try retryingStatus(.setFlags, path) { fchflags(fd, flags) }
    }

    /// Sets the flags of `name` in `dir` without following links.
    func setFlags(_ dir: Int32, _ name: String, _ flags: UInt32, isSymbolicLink: Bool) throws(EngineIOError) {
        let descriptor = try open(dir, name, flags: isSymbolicLink ? O_RDONLY | O_SYMLINK : O_RDONLY | O_NOFOLLOW, call: .readMetadata)
        try setFlags(descriptor.fd, flags, path: name)
    }

    /// Sets the creation date (`ATTR_CMN_CRTIME`) of an open descriptor (OPS-054).
    func setCreationDate(_ fd: Int32, _ date: timespec, path: String) throws(EngineIOError) {
        try hooks?.check(.writeMetadata, path: path)
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_CRTIME)
        var value = date
        try retryingStatus(.writeMetadata, path) { fsetattrlist(fd, &list, &value, MemoryLayout<timespec>.size, 0) }
    }

    /// Sets access and modification times of an open descriptor.
    func setTimes(_ fd: Int32, access: timespec, modification: timespec, path: String) throws(EngineIOError) {
        try hooks?.check(.writeMetadata, path: path)
        var times = [access, modification]
        try retryingStatus(.writeMetadata, path) { futimens(fd, &times) }
    }

    /// Reads an extended attribute of an open descriptor; `nil` when it does not exist.
    func extendedAttribute(_ fd: Int32, _ name: String) -> Data? {
        let size = fgetxattr(fd, name, nil, 0, 0, 0)
        guard size >= 0 else { return nil }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { fgetxattr(fd, name, $0.baseAddress, size, 0, 0) }
        guard read >= 0 else { return nil }
        return data.prefix(read)
    }

    /// Writes an extended attribute on an open descriptor.
    func setExtendedAttribute(_ fd: Int32, _ name: String, _ value: Data, path: String) throws(EngineIOError) {
        try hooks?.check(.writeMetadata, path: path)
        let result = value.withUnsafeBytes { fsetxattr(fd, name, $0.baseAddress, value.count, 0, 0) }
        if result != 0 { throw .posix(errno, call: .writeMetadata, path: path) }
    }

    /// Removes an extended attribute from an open descriptor (missing attributes are fine).
    func removeExtendedAttribute(_ fd: Int32, _ name: String) {
        _ = fremovexattr(fd, name, 0)
    }

    /// The names of the extended attributes of an open descriptor.
    func extendedAttributeNames(_ fd: Int32) -> [String] {
        let size = flistxattr(fd, nil, 0, 0)
        guard size > 0 else { return [] }
        var buffer = [CChar](repeating: 0, count: size)
        let read = flistxattr(fd, &buffer, size, 0)
        guard read > 0 else { return [] }
        return buffer.prefix(read).split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
    }

    // MARK: Durability (OPS-G008)

    /// `fsync`.
    func flush(_ fd: Int32, path: String) throws(EngineIOError) {
        try hooks?.check(.flush, path: path)
        try retryingStatus(.flush, path) { fsync(fd) }
    }

    /// `F_FULLFSYNC`, falling back to `fsync` where the file system rejects it.
    func fullFlush(_ fd: Int32, path: String) throws(EngineIOError) {
        try hooks?.check(.fullFlush, path: path)
        if fcntl(fd, F_FULLFSYNC) == 0 { return }
        let code = errno
        if code == ENOTSUP || code == ENOTTY || code == EINVAL {
            try retryingStatus(.fullFlush, path) { fsync(fd) }
            return
        }
        throw .posix(code, call: .fullFlush, path: path)
    }

    /// `F_BARRIERFSYNC`, falling back to `fsync`.
    func barrierFlush(_ fd: Int32, path: String) throws(EngineIOError) {
        try hooks?.check(.barrierFlush, path: path)
        if fcntl(fd, F_BARRIERFSYNC) == 0 { return }
        let code = errno
        if code == ENOTSUP || code == ENOTTY || code == EINVAL {
            try retryingStatus(.barrierFlush, path) { fsync(fd) }
            return
        }
        throw .posix(code, call: .barrierFlush, path: path)
    }

    // MARK: Helpers

    private func retrying(_ call: IOCall, _ path: String, _ body: () -> Int32) throws(EngineIOError) -> Int32 {
        while true {
            let result = body()
            if result >= 0 { return result }
            let code = errno
            if code == EINTR || code == EAGAIN { continue }
            throw .posix(code, call: call, path: path)
        }
    }

    private func retryingStatus(_ call: IOCall, _ path: String, _ body: () -> Int32) throws(EngineIOError) {
        while body() != 0 {
            let code = errno
            if code == EINTR || code == EAGAIN { continue }
            throw .posix(code, call: call, path: path)
        }
    }
}

extension IOCall {
    /// Directories opened for these calls are destinations: search access suffices.
    var opensDirectoryForSearch: Bool {
        switch self {
        case .create, .flush, .fullFlush, .barrierFlush: true
        default: false
        }
    }
}

// MARK: - stat helpers

extension stat {
    var isDirectory: Bool { (st_mode & S_IFMT) == S_IFDIR }
    var isRegularFile: Bool { (st_mode & S_IFMT) == S_IFREG }
    var isSymbolicLink: Bool { (st_mode & S_IFMT) == S_IFLNK }
    /// FIFOs, sockets and device nodes (OPS-056).
    var isSpecialFile: Bool {
        let type = st_mode & S_IFMT
        return type == S_IFIFO || type == S_IFSOCK || type == S_IFCHR || type == S_IFBLK || type == S_IFWHT
    }

    /// `UF_IMMUTABLE` (Finder's Locked, OPS-081, OPS-118).
    var isUserImmutable: Bool { st_flags & UInt32(UF_IMMUTABLE) != 0 }
    /// `SF_IMMUTABLE` or `SF_RESTRICTED`: not changeable by the user.
    var isSystemProtected: Bool { st_flags & UInt32(SF_IMMUTABLE | SF_RESTRICTED) != 0 }
    /// A cloud placeholder without local data (`SF_DATALESS`, OPS-058).
    var isDataless: Bool { st_flags & UInt32(SF_DATALESS) != 0 }

    var modificationDate: Date { Date(timespec: st_mtimespec) }
    var creationDate: Date { Date(timespec: st_birthtimespec) }

    /// Nanoseconds since 1970 of the modification time (journal records, OPS-G009).
    var modificationNanoseconds: Int64 { Int64(st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st_mtimespec.tv_nsec) }

    /// The device and inode pair.
    var identity: FileIdentity { FileIdentity(device: Int64(st_dev), inode: UInt64(st_ino)) }
}

/// The `(st_dev, st_ino)` pair of an item.
public struct FileIdentity: Hashable, Codable, Sendable {
    public var device: Int64
    public var inode: UInt64

    public init(device: Int64, inode: UInt64) {
        self.device = device
        self.inode = inode
    }
}

extension Date {
    init(timespec value: timespec) {
        self.init(timeIntervalSince1970: TimeInterval(value.tv_sec) + TimeInterval(value.tv_nsec) / 1_000_000_000)
    }

    var timespecValue: timespec {
        let seconds = timeIntervalSince1970.rounded(.down)
        return timespec(tv_sec: Int(seconds), tv_nsec: Int((timeIntervalSince1970 - seconds) * 1_000_000_000))
    }
}

/// `SF_DATALESS` is not exported to Swift by every SDK.
let SF_DATALESS: Int32 = 0x4000_0000

/// A NUL-terminated C string buffer as a Swift string.
func stringFromCBuffer(_ buffer: [CChar]) -> String {
    String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
}
