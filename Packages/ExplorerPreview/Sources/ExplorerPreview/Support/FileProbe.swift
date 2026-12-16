import Darwin
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// Cheap, synchronous facts about one file that previews and thumbnails need before they read
/// any content. Every probe is metadata only (`lstat`, `getxattr`, `open`), so it never
/// downloads a dataless file. Call it on a ``BlockingWorkQueue``, never on the main thread.
public enum FileProbe {
    /// The `SF_DATALESS` flag of `st_flags` (a cloud placeholder without local contents).
    static let datalessFlag: UInt32 = 0x4000_0000

    /// The name of the quarantine extended attribute (PANE-095, MAC-G010).
    public static let quarantineAttribute = "com.apple.quarantine"
    /// The text encoding hint written by TextEdit and other apps (PANE-083).
    public static let textEncodingAttribute = "com.apple.TextEncoding"

    /// Why a file cannot be read.
    public enum ReadAccess: Sendable, Hashable {
        case readable
        /// POSIX permissions or ACLs deny reading (`EACCES`).
        case permissionDenied
        /// Privacy protection (TCC) or SIP denies reading (`EPERM`): the Privacy settings help.
        case privacyDenied
        case missing
    }

    /// Whether the item is a dataless cloud placeholder (`SF_DATALESS`), without following links.
    public static func isDataless(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return false }
        return info.st_flags & datalessFlag != 0
    }

    /// Whether the item carries a quarantine attribute (it was downloaded from the internet).
    public static func isQuarantined(_ url: URL) -> Bool {
        getxattr(url.path, quarantineAttribute, nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    /// The raw value of an extended attribute, `nil` when it does not exist.
    public static func extendedAttribute(_ name: String, of url: URL, followsLinks: Bool = false) -> Data? {
        let options: Int32 = followsLinks ? 0 : XATTR_NOFOLLOW
        let length = getxattr(url.path, name, nil, 0, 0, options)
        guard length >= 0 else { return nil }
        guard length > 0 else { return Data() }
        var data = Data(count: length)
        let read = data.withUnsafeMutableBytes { buffer in
            getxattr(url.path, name, buffer.baseAddress, length, 0, options)
        }
        guard read >= 0 else { return nil }
        return data.prefix(read)
    }

    /// Whether the current user may read the file, and why not. Opening the file tells TCC
    /// denials (`EPERM`) from permission denials (TCC is only enforced on open, not by `access`).
    public static func openAccess(_ url: URL) -> ReadAccess {
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        if descriptor >= 0 {
            close(descriptor)
            return .readable
        }
        switch errno {
        case ENOENT, ENOTDIR: return .missing
        case EPERM: return .privacyDenied
        default: return .permissionDenied
        }
    }

    /// The logical size of a regular file (`st_size`), `nil` when it cannot be stat'ed.
    public static func fileSize(_ url: URL) -> Int64? {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        return Int64(info.st_size)
    }

    /// The modification date (`st_mtimespec`).
    public static func modificationDate(_ url: URL) -> Date? {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        let spec = info.st_mtimespec
        return Date(timeIntervalSince1970: TimeInterval(spec.tv_sec) + TimeInterval(spec.tv_nsec) / 1_000_000_000)
    }

    /// Reads at most `maximumLength` bytes from the start of a file without locking it, and
    /// closes the descriptor before returning (PANE-099). Throws ``ExplorerError``.
    public static func readPrefix(of url: URL, maximumLength: Int, cancellation: BlockingWorkQueue.CancellationFlag? = nil) throws(ExplorerError) -> Data {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw ExplorerError.posix(errno, url: url) }
        defer { close(descriptor) }
        // No caching of pages that will not be reused: the file may be large and is read once.
        _ = fcntl(descriptor, F_NOCACHE, 1)
        var data = Data(count: max(0, maximumLength))
        var total = 0
        let chunk = 256 * 1024
        while total < maximumLength {
            if let cancellation, cancellation.isCancelled { throw ExplorerError(.cancelled, url: url) }
            let wanted = min(chunk, maximumLength - total)
            let count = data.withUnsafeMutableBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return 0 }
                return read(descriptor, base.advanced(by: total), wanted)
            }
            if count < 0 {
                if errno == EINTR { continue }
                throw ExplorerError.posix(errno, url: url)
            }
            if count == 0 { break }
            total += count
        }
        data.count = total
        return data
    }

    /// Reads a whole file (bounded by `maximumLength`, throwing `fileTooLarge` beyond it).
    public static func readAll(of url: URL, maximumLength: Int, cancellation: BlockingWorkQueue.CancellationFlag? = nil) throws(ExplorerError) -> Data {
        let data = try readPrefix(of: url, maximumLength: maximumLength + 1, cancellation: cancellation)
        guard data.count <= maximumLength else { throw ExplorerError(.fileTooLarge, url: url) }
        return data
    }

    /// The content type of a URL from its resource values, falling back to the extension.
    public static func contentType(of url: URL) -> UTType? {
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType { return type }
        let ext = url.pathExtension
        return ext.isEmpty ? nil : UTType(filenameExtension: ext)
    }
}
