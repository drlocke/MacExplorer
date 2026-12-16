import Darwin
import ExplorerCore
import Foundation

/// Thin, throwing wrappers around the POSIX calls this package uses. They map `errno` to
/// ``ExplorerError`` through Core's single mapping point and never follow a final symbolic link
/// unless the name says so.
enum POSIX {
    /// The POSIX path of a file URL (lossless, colon form).
    static func path(_ url: URL) -> String {
        url.path(percentEncoded: false)
    }

    /// `lstat(2)`.
    static func lstat(_ path: String) throws(ExplorerError) -> Darwin.stat {
        var info = Darwin.stat()
        guard systemLstat(path, &info) == 0 else { throw error(path: path) }
        return info
    }

    /// `stat(2)` (follows symbolic links).
    static func stat(_ path: String) throws(ExplorerError) -> Darwin.stat {
        var info = Darwin.stat()
        guard systemStat(path, &info) == 0 else { throw error(path: path) }
        return info
    }

    /// Whether an item exists at `path` without following a final symbolic link.
    static func exists(_ path: String) -> Bool {
        var info = Darwin.stat()
        return systemLstat(path, &info) == 0
    }

    /// `realpath(3)`.
    static func realPath(_ path: String) throws(ExplorerError) -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        guard Darwin.realpath(path, &buffer) != nil else { throw error(path: path) }
        return POSIX.string(fromCString: buffer)
    }

    /// A string from a NUL-terminated C buffer (UTF-8).
    static func string(fromCString buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// `readlink(2)`: the destination of a symbolic link as stored.
    static func readLink(_ path: String) throws(ExplorerError) -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        let count = Darwin.readlink(path, &buffer, Int(PATH_MAX))
        guard count >= 0 else { throw error(path: path) }
        return String(decoding: buffer[0..<count].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The current path of an open descriptor (`fcntl(F_GETPATH)`).
    static func path(ofDescriptor descriptor: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
        guard fcntl(descriptor, F_GETPATH, &buffer) != -1 else { return nil }
        return POSIX.string(fromCString: buffer)
    }

    /// The error for the current `errno` concerning `path`.
    static func error(path: String, code: Int32 = errno) -> ExplorerError {
        ExplorerError.posix(code, url: URL(fileURLWithPath: path))
    }

    /// Converts a `timespec` into a date (`nil` for the zero value some file systems report).
    static func date(_ time: timespec) -> Date? {
        if time.tv_sec == 0, time.tv_nsec == 0 { return nil }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000)
    }

    /// The names in a directory through `opendir`/`readdir` (works with read permission alone),
    /// with the `d_type` of each entry; `.` and `..` are skipped.
    static func directoryEntries(_ path: String) throws(ExplorerError) -> [(name: String, type: UInt8)] {
        guard let directory = opendir(path) else { throw error(path: path) }
        defer { closedir(directory) }
        var result: [(String, UInt8)] = []
        while true {
            errno = 0
            guard let entry = readdir(directory) else {
                if errno != 0 { throw error(path: path) }
                break
            }
            let name = withUnsafeBytes(of: entry.pointee.d_name) { raw -> String in
                let length = Int(entry.pointee.d_namlen)
                return String(decoding: raw.prefix(length), as: UTF8.self)
            }
            if name == "." || name == ".." { continue }
            result.append((name, entry.pointee.d_type))
        }
        return result
    }

    /// `access(2)` with the effective user and ACLs (`accessx_np` semantics through `faccessat`).
    static func access(_ path: String, _ mode: Int32) -> Bool {
        faccessat(AT_FDCWD, path, mode, AT_EACCESS) == 0
    }

    /// A child path: `parent` + "/" + `name` (a POSIX component, never a display name).
    static func child(_ parent: String, _ name: String) -> String {
        parent == "/" ? "/" + name : parent + "/" + name
    }

    /// The parent of a POSIX path ("/" stays "/").
    static func parent(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/"), path != "/" else { return "/" }
        let parent = String(path[..<slash])
        return parent.isEmpty ? "/" : parent
    }

    /// The last component of a POSIX path.
    static func lastComponent(_ path: String) -> String {
        guard path != "/" else { return "/" }
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        return trimmed.split(separator: "/").last.map(String.init) ?? trimmed
    }
}

/// Extended attributes (`getxattr(2)`, `listxattr(2)`), never following a final symbolic link.
enum ExtendedAttributes {
    /// The value of `name`, `nil` when the item has no such attribute.
    static func value(_ name: String, atPath path: String, followsLinks: Bool = false) throws(ExplorerError) -> Data? {
        let options: Int32 = followsLinks ? 0 : XATTR_NOFOLLOW
        let size = getxattr(path, name, nil, 0, 0, options)
        if size < 0 {
            if errno == ENOATTR { return nil }
            throw POSIX.error(path: path)
        }
        if size == 0 { return Data() }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, size, 0, options) }
        if read < 0 {
            if errno == ENOATTR { return nil }
            throw POSIX.error(path: path)
        }
        return data.prefix(read)
    }

    /// The attribute names of an item.
    static func names(atPath path: String) throws(ExplorerError) -> [String] {
        let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        if size < 0 { throw POSIX.error(path: path) }
        if size == 0 { return [] }
        var buffer = [CChar](repeating: 0, count: size)
        let read = listxattr(path, &buffer, size, XATTR_NOFOLLOW)
        if read < 0 { throw POSIX.error(path: path) }
        return buffer[0..<read].split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
    }

    /// Whether the item has an attribute `name` (a cheap existence probe).
    static func exists(_ name: String, atPath path: String) -> Bool {
        getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    /// The attributes that every item may carry without the user noticing; the X attribute
    /// letter (DEV-172) is set only for others.
    static let standardNames: Set<String> = [
        "com.apple.FinderInfo", "com.apple.lastuseddate#PS", "com.apple.provenance", "com.apple.macl",
        "com.apple.TextEncoding", "com.apple.decmpfs", "com.apple.ResourceFork", "com.apple.rootless",
        "com.apple.fileprovider.fpfs#P", "com.apple.fileprovider.dir#N",
    ]
}

/// BSD file flags (`chflags(2)`) as stored in `st_flags` and `ATTR_CMN_FLAGS`.
enum FileFlags {
    static let userNoDump = UInt32(UF_NODUMP)
    static let userImmutable = UInt32(UF_IMMUTABLE)
    static let userAppend = UInt32(UF_APPEND)
    static let userCompressed = UInt32(UF_COMPRESSED)
    static let userHidden = UInt32(UF_HIDDEN)
    static let systemImmutable = UInt32(SF_IMMUTABLE)
    static let systemAppend = UInt32(SF_APPEND)
    static let systemRestricted = UInt32(SF_RESTRICTED)
    static let systemNoUnlink = UInt32(SF_NOUNLINK)
    static let systemFirmlink = UInt32(SF_FIRMLINK)
    static let systemDataless = UInt32(SF_DATALESS)
}

extension ExtendedAttributes {
    /// Attributes that have their own column or letter, or that the system adds to every
    /// item, and therefore do not set the X attribute letter (DEV-172).
    static func isStandardName(_ name: String) -> Bool {
        name.hasPrefix("com.apple.fileprovider.") || name == QuarantineInfo.attributeName || name == TagReader.attributeName
            || name == WhereFrom.attributeName || name.hasPrefix("com.apple.metadata:kMDItemDownloadedDate")
            || name.hasPrefix("com.apple.metadata:kMDLabel_") || name.hasPrefix("com.apple.lastuseddate")
    }
}

// Unqualified wrappers of the C calls whose names clash with the Darwin structs of the same
// name (`Darwin.stat(…)` resolves to the struct initializer).

/// `stat(2)`.
func systemStat(_ path: String, _ info: inout stat) -> Int32 { stat(path, &info) }
/// `lstat(2)`.
func systemLstat(_ path: String, _ info: inout stat) -> Int32 { lstat(path, &info) }
/// `statfs(2)`.
func systemStatfs(_ path: String, _ info: inout statfs) -> Int32 { statfs(path, &info) }
