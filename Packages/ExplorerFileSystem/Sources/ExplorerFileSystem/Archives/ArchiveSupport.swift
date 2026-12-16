import CommonCrypto
import Darwin
import ExplorerCore
import Foundation

/// The command-line tools the archive reader uses (all ship with macOS except `zstd`).
public struct ArchiveTools: Sendable, Hashable {
    /// bsdtar (libarchive 3.7): 7z, tar, tar.gz/bz2/xz, rar, iso, cab, xar, cpio, lha, ar.
    public var bsdtar: URL
    /// Single-stream `.gz`.
    public var gzip: URL
    /// Single-stream `.bz2`.
    public var bzip2: URL
    /// Where a `zstd` executable is looked for (`.tar.zst`, DEV-079); the first executable wins.
    public var zstdCandidates: [URL]

    public init(
        bsdtar: URL = URL(filePath: "/usr/bin/tar"), gzip: URL = URL(filePath: "/usr/bin/gzip"), bzip2: URL = URL(filePath: "/usr/bin/bzip2"),
        zstdCandidates: [URL] = [URL(filePath: "/opt/homebrew/bin/zstd"), URL(filePath: "/usr/local/bin/zstd")]
    ) {
        self.bsdtar = bsdtar
        self.gzip = gzip
        self.bzip2 = bzip2
        self.zstdCandidates = zstdCandidates
    }

    /// The installed `zstd`, if any.
    public var zstd: URL? {
        zstdCandidates.first { POSIX.access(POSIX.path($0), X_OK) }
    }
}

/// User-facing archive texts of DEV-078…DEV-085 that belong to the read side.
public enum ArchiveMessages {
    /// "Read-only" / „Schreibgeschützt“ (badge of non-ZIP archives, DEV-079).
    public static var readOnlyBadge: String { loc("fs.archive.readOnly") }
    /// "Items can only be added to ZIP archives." (drop into a 7z, DEV-079).
    public static var onlyZipAcceptsItems: String { loc("fs.archive.onlyZipAcceptsItems") }
    /// "Zstandard archives need the “zstd” tool, which isn't installed on this Mac." (DEV-079).
    public static var zstandardToolMissing: String { loc("fs.archive.zstdMissing") }
    /// "This archive is encrypted with a method MacExplorer can't open." (DEV-085).
    public static var encryptionUnsupported: String { loc("fs.archive.encryptionUnsupported") }
    /// "Password needed" / „Kennwort erforderlich“.
    public static var passwordNeededTitle: String { loc("fs.archive.passwordNeeded.title") }
    /// "The file “X” is password protected. Enter the password below."
    public static func passwordPrompt(fileName: String) -> String { loc("fs.archive.passwordNeeded.message \(fileName)") }
    /// "Remember for this session" / „Für diese Sitzung merken“.
    public static var rememberPassword: String { loc("fs.archive.passwordNeeded.remember") }
    /// "The password is incorrect." / „Das Kennwort ist falsch.“
    public static var wrongPassword: String { loc("fs.archive.wrongPassword") }
    /// "This app might need other files in the archive. Extract all files first?" (DEV-080).
    public static var extractAllPrompt: String { loc("fs.archive.extractAll.prompt") }
    /// "Extract All" / „Alle extrahieren“.
    public static var extractAllButton: String { loc("fs.archive.extractAll.extractAll") }
    /// "Run Anyway" / „Trotzdem ausführen“.
    public static var runAnywayButton: String { loc("fs.archive.extractAll.runAnyway") }
    /// "Cancel" / „Abbrechen“.
    public static var cancelButton: String { loc("fs.archive.extractAll.cancel") }
    /// "Filename encoding" / „Dateinamencodierung“ (status bar pop-up, DEV-089).
    public static var filenameEncodingTitle: String { loc("fs.archive.filenameEncoding") }
}

/// The identity of an archive file for caches: path, modification date and size.
enum ArchiveIdentity {
    static func key(for archive: URL) -> String {
        let path = Location.normalizedPath(POSIX.path(archive))
        guard let info = try? POSIX.stat(path) else { return path }
        return "\(path)|\(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec)|\(info.st_size)"
    }

    /// A short stable hash of the identity (temporary folder names).
    static func hash(for archive: URL) -> String {
        let bytes = Array(key(for: archive).utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        _ = bytes.withUnsafeBufferPointer { CC_SHA256($0.baseAddress, CC_LONG($0.count), &digest) }
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

/// The session temporary folder for archive entries opened, previewed or dragged
/// (`NSTemporaryDirectory()/MacExplorer/archives/<hash>/`, DEV-078, DEV-080). The app removes
/// it at quit and at the next launch (``removeAll()``).
public final class ArchiveTemporaryStore: Sendable {
    /// The store below the system temporary directory.
    public static let shared = ArchiveTemporaryStore()

    /// The root folder.
    public let root: URL

    /// `NSTemporaryDirectory()/MacExplorer/archives/`.
    public static var defaultRoot: URL {
        URL(filePath: NSTemporaryDirectory(), directoryHint: .isDirectory)
            .appending(components: "MacExplorer", "archives", directoryHint: .isDirectory)
    }

    public init(root: URL = ArchiveTemporaryStore.defaultRoot) {
        self.root = root
    }

    /// The folder for one archive's extracted entries (created on demand).
    public func directory(for archive: URL) throws(ExplorerError) -> URL {
        let url = root.appending(component: ArchiveIdentity.hash(for: archive), directoryHint: .isDirectory) // posix-name: hex hash
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw ExplorerError(error, url: url)
        }
        return url
    }

    /// Removes every extracted entry (read-only copies are made writable first).
    public func removeAll() {
        BlockingCallGuard.check()
        let path = POSIX.path(root)
        guard POSIX.exists(path) else { return }
        Self.makeWritable(path)
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Log.fs.error("Could not remove the archive temporary folder: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    /// Restores the owner's write permission of `path` and everything below it (copies are
    /// read-only, DEV-080); folders also get the owner's read and search bits.
    static func makeWritable(_ path: String) {
        func restore(_ item: String) -> Bool {
            var info = Darwin.stat()
            guard systemLstat(item, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { return false }
            let isDirectory = info.st_mode & S_IFMT == S_IFDIR
            chmod(item, mode_t(info.st_mode & 0o7777) | S_IWUSR | (isDirectory ? S_IRWXU : 0))
            return isDirectory
        }
        // Folders are made writable before they are enumerated.
        guard restore(path), let enumerator = FileManager.default.enumerator(atPath: path) else { return }
        while let relative = enumerator.nextObject() as? String {
            _ = restore(POSIX.child(path, relative))
        }
    }
}

/// Throttles progress reports to at most 10 per second (DEV-092).
struct ProgressThrottle {
    private var last = ContinuousClock.now - .seconds(1)
    let interval: Duration

    init(interval: Duration = .milliseconds(100)) {
        self.interval = interval
    }

    /// Whether a report may be sent now (always true when `force` is set).
    mutating func allows(force: Bool = false) -> Bool {
        let now = ContinuousClock.now
        guard force || now - last >= interval else { return false }
        last = now
        return true
    }
}
