import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// Runs the blocking file-system work of the writer jobs (archives, extraction, metadata,
/// permissions, templates) on a private serial dispatch queue.
///
/// Blocking system calls never run on the Swift cooperative pool (plan §4.4). Private serial
/// queues overcommit, global queues do not (INSIGHTS: under load, work on
/// `DispatchQueue.global()` waited seconds), so every job owns one of these queues. The queue
/// also serializes access to non-thread-safe helpers of one job (the ZIP writer).
final class WriterIOQueue: Sendable {
    private let queue: DispatchQueue
    private let policy: DatalessIOPolicy

    /// A queue labelled `de.macexplorer.operations.<label>`. The writer jobs are
    /// user-initiated, so by default they may download dataless cloud files they read
    /// (DEV-067: "threads that perform a user-initiated open or copy run with materialize").
    init(label: String, policy: DatalessIOPolicy = .materialize) {
        queue = DispatchQueue(label: "de.macexplorer.operations.\(label)", qos: .userInitiated)
        self.policy = policy
    }

    /// Runs `body` on the queue with the queue's dataless-file policy and returns its result.
    ///
    /// Task-local values do not travel into dispatch queues, so the caller's forced
    /// localization language (`LocalizationOverride.language`) is re-established inside the
    /// queue: names and messages built there (copy names, template names) use the same language
    /// as the rest of the job.
    func run<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        let policy = policy
        let language = LocalizationOverride.language
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
            queue.async {
                continuation.resume(with: Result {
                    try LocalizationOverride.$language.withValue(language) { try withIOPolicy(policy) { try body() } }
                })
            }
        }
    }

    /// Runs a long blocking `body` that polls the flag it receives; the flag is raised when the
    /// calling task is cancelled, so loops inside `body` stop within one iteration (DEV-092:
    /// cancellation within 250 ms).
    func runCancellable<T: Sendable>(_ body: @escaping @Sendable (WriterCancellationFlag) throws -> T) async throws -> T {
        let flag = WriterCancellationFlag()
        return try await withTaskCancellationHandler {
            try await run { try body(flag) }
        } onCancel: {
            flag.cancel()
        }
    }
}

/// A flag that blocking loops poll to notice task cancellation.
final class WriterCancellationFlag: Sendable {
    private let state = Mutex(false)

    var isCancelled: Bool { state.withLock { $0 } }

    func cancel() { state.withLock { $0 = true } }

    /// Throws `CancellationError` once the flag is raised.
    func check() throws {
        if isCancelled { throw CancellationError() }
    }
}

/// Thin wrappers around POSIX calls that map `errno` to ``ExplorerError`` (plan §4.6).
enum WriterPOSIX {
    /// `lstat` of an item (does not follow a final symbolic link).
    static func linkStatus(_ url: URL) throws(ExplorerError) -> Darwin.stat {
        var info = Darwin.stat()
        guard Darwin.lstat(url.path, &info) == 0 else { throw ExplorerError.posix(errno, url: url) }
        return info
    }

    /// `stat` of an item (follows symbolic links).
    static func status(_ url: URL) throws(ExplorerError) -> Darwin.stat {
        var info = Darwin.stat()
        guard stat(url.path, &info) == 0 else { throw ExplorerError.posix(errno, url: url) }
        return info
    }

    /// Whether anything (also a dangling symbolic link) exists at `url`.
    static func exists(_ url: URL) -> Bool {
        var info = Darwin.stat()
        return Darwin.lstat(url.path, &info) == 0
    }

    /// The file type bits of a `stat` result.
    static func fileType(_ info: Darwin.stat) -> mode_t { info.st_mode & S_IFMT }

    static func isDirectory(_ info: Darwin.stat) -> Bool { fileType(info) == S_IFDIR }
    static func isSymbolicLink(_ info: Darwin.stat) -> Bool { fileType(info) == S_IFLNK }
    static func isRegularFile(_ info: Darwin.stat) -> Bool { fileType(info) == S_IFREG }

    /// The modification date of a `stat` result.
    static func modificationDate(_ info: Darwin.stat) -> Date {
        Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000)
    }

    /// The access date of a `stat` result.
    static func accessDate(_ info: Darwin.stat) -> Date {
        Date(timeIntervalSince1970: TimeInterval(info.st_atimespec.tv_sec) + TimeInterval(info.st_atimespec.tv_nsec) / 1_000_000_000)
    }

    /// The creation (birth) date of a `stat` result.
    static func creationDate(_ info: Darwin.stat) -> Date {
        Date(timeIntervalSince1970: TimeInterval(info.st_birthtimespec.tv_sec) + TimeInterval(info.st_birthtimespec.tv_nsec) / 1_000_000_000)
    }

    /// Sets the creation (birth) time of an item to an exact `timespec` (`setattrlist`
    /// `ATTR_CMN_CRTIME`, a final symbolic link is not followed). Restoring a creation date
    /// through a `Date` loses nanoseconds (a `Double` of seconds since 1970 resolves about
    /// 240 ns), so rewritten items would not keep their creation date exactly.
    static func setCreationTime(_ time: timespec, of url: URL) throws(ExplorerError) {
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_CRTIME)
        var value = time
        guard setattrlist(url.path, &list, &value, MemoryLayout<timespec>.size, UInt32(FSOPT_NOFOLLOW)) == 0 else {
            throw ExplorerError.posix(errno, url: url)
        }
    }

    /// The target of a symbolic link.
    static func readLink(_ url: URL) throws(ExplorerError) -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        let count = readlink(url.path, &buffer, buffer.count - 1)
        guard count >= 0 else { throw ExplorerError.posix(errno, url: url) }
        return String(decoding: buffer[0..<count].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// `realpath` of an existing item.
    static func realPath(_ url: URL) throws(ExplorerError) -> String {
        guard let resolved = Darwin.realpath(url.path, nil) else { throw ExplorerError.posix(errno, url: url) }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Renames without replacing an existing item (`RENAME_EXCL`); `false` when the destination exists.
    static func renameExclusive(_ source: URL, to destination: URL) throws(ExplorerError) -> Bool {
        if renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return true }
        let code = errno
        if code == EEXIST { return false }
        throw ExplorerError.posix(code, url: destination)
    }

    /// Creates a folder (`mkdir`, the umask applies); `false` when something exists there.
    static func makeDirectory(_ url: URL, mode: mode_t = 0o777) throws(ExplorerError) -> Bool {
        if mkdir(url.path, mode) == 0 { return true }
        let code = errno
        if code == EEXIST { return false }
        throw ExplorerError.posix(code, url: url)
    }

    /// Creates a folder and its missing parents.
    static func makeDirectories(_ url: URL) throws(ExplorerError) {
        do {
            try FileManager().createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    /// Removes an item and everything below it; missing items are ignored. Locked (`uchg`)
    /// items inside are unlocked first, because this is only used for the job's own temporary
    /// and staging items.
    static func removeTree(_ url: URL) {
        let manager = FileManager()
        guard exists(url) else { return }
        if (try? manager.removeItem(at: url)) != nil { return }
        if let enumerator = manager.enumerator(at: url, includingPropertiesForKeys: nil) {
            for case let item as URL in enumerator { _ = lchflags(item.path, 0) }
        }
        _ = lchflags(url.path, 0)
        _ = chmod(url.path, 0o700)
        try? manager.removeItem(at: url)
    }

    /// Flushes a file's data to the device (`F_FULLFSYNC`, falling back to `fsync`; OPS-G008).
    static func fullSync(_ descriptor: Int32) {
        if fcntl(descriptor, F_FULLFSYNC) != 0 { _ = fsync(descriptor) }
    }

    /// Flushes the file at `url` to the device.
    static func fullSync(_ url: URL) {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return }
        fullSync(descriptor)
        close(descriptor)
    }

    /// Sets the modification and access dates of an item without following a final symbolic link.
    static func setTimes(_ url: URL, modification: Date, access: Date? = nil) {
        var times = [timeSpec(access ?? modification), timeSpec(modification)]
        _ = utimensat(AT_FDCWD, url.path, &times, AT_SYMLINK_NOFOLLOW)
    }

    static func timeSpec(_ date: Date) -> timespec {
        let seconds = date.timeIntervalSince1970.rounded(.down)
        return timespec(tv_sec: Int(seconds), tv_nsec: Int((date.timeIntervalSince1970 - seconds) * 1_000_000_000))
    }

    /// Reads a whole (small) file.
    static func readFile(_ url: URL, limit: Int = 256 * 1_024 * 1_024) throws(ExplorerError) -> Data {
        let info = try status(url)
        guard info.st_size <= limit else { throw ExplorerError(.fileTooLarge, url: url) }
        do {
            return try Data(contentsOf: url, options: [.uncached])
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    /// Writes `data` to a new file (`O_EXCL`) and flushes it.
    static func writeNewFile(_ url: URL, data: Data, mode: mode_t = 0o644) throws(ExplorerError) {
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode)
        guard descriptor >= 0 else { throw ExplorerError.posix(errno, url: url) }
        var failure: Int32 = 0
        data.withUnsafeBytes { buffer in
            var written = 0
            while written < buffer.count {
                let result = Darwin.write(descriptor, buffer.baseAddress! + written, buffer.count - written)
                if result < 0 {
                    if errno == EINTR { continue }
                    failure = errno
                    return
                }
                written += result
            }
        }
        if failure == 0 { fullSync(descriptor) }
        close(descriptor)
        if failure != 0 {
            unlink(url.path)
            throw ExplorerError.posix(failure, url: url)
        }
    }

    /// The BSD flags of an item (`st_flags`).
    static func flags(_ url: URL) throws(ExplorerError) -> UInt32 {
        try linkStatus(url).st_flags
    }

    /// Sets the BSD flags of an item without following a final symbolic link.
    static func setFlags(_ flags: UInt32, on url: URL) throws(ExplorerError) {
        guard lchflags(url.path, flags) == 0 else { throw ExplorerError.posix(errno, url: url) }
    }
}

/// Extended attributes (`getxattr`/`setxattr`), used for Finder comments, ratings, quarantine,
/// Finder info and the metadata round trips of archives (D-26, DEV-090, DEV-091).
enum WriterXattr {
    /// Reads an attribute; `nil` when it does not exist.
    static func get(_ name: String, of url: URL, followLinks: Bool = true) throws(ExplorerError) -> Data? {
        let options: Int32 = followLinks ? 0 : XATTR_NOFOLLOW
        let size = getxattr(url.path, name, nil, 0, 0, options)
        if size < 0 {
            if errno == ENOATTR { return nil }
            throw ExplorerError.posix(errno, url: url)
        }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(url.path, name, $0.baseAddress, size, 0, options) }
        if read < 0 {
            if errno == ENOATTR { return nil }
            throw ExplorerError.posix(errno, url: url)
        }
        return data.prefix(read)
    }

    /// Writes an attribute (created or replaced).
    static func set(_ name: String, _ value: Data, on url: URL, followLinks: Bool = true) throws(ExplorerError) {
        let options: Int32 = followLinks ? 0 : XATTR_NOFOLLOW
        let result = value.withUnsafeBytes { setxattr(url.path, name, $0.baseAddress, value.count, 0, options) }
        guard result == 0 else { throw ExplorerError.posix(errno, url: url) }
    }

    /// Removes an attribute; a missing attribute is not an error.
    static func remove(_ name: String, from url: URL, followLinks: Bool = true) throws(ExplorerError) {
        let options: Int32 = followLinks ? 0 : XATTR_NOFOLLOW
        guard removexattr(url.path, name, options) == 0 || errno == ENOATTR else { throw ExplorerError.posix(errno, url: url) }
    }

    /// Writes `value`, or removes the attribute when `value` is `nil`.
    static func assign(_ name: String, _ value: Data?, on url: URL, followLinks: Bool = true) throws(ExplorerError) {
        if let value {
            try set(name, value, on: url, followLinks: followLinks)
        } else {
            try remove(name, from: url, followLinks: followLinks)
        }
    }

    /// The names of all attributes of an item.
    static func names(of url: URL, followLinks: Bool = true) throws(ExplorerError) -> [String] {
        let options: Int32 = followLinks ? 0 : XATTR_NOFOLLOW
        let size = listxattr(url.path, nil, 0, options)
        guard size >= 0 else { throw ExplorerError.posix(errno, url: url) }
        guard size > 0 else { return [] }
        var buffer = [CChar](repeating: 0, count: size)
        let read = listxattr(url.path, &buffer, size, options)
        guard read >= 0 else { throw ExplorerError.posix(errno, url: url) }
        return buffer[0..<read].split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
    }

    /// A binary property list value (Spotlight-style metadata attributes).
    static func propertyListData(_ value: Any) throws(ExplorerError) -> Data {
        do {
            return try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
        } catch {
            throw ExplorerError(.writeFailed, underlyingDescription: String(describing: error))
        }
    }

    /// Decodes a property-list attribute value.
    static func propertyListValue(_ data: Data) -> Any? {
        try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
    }
}
