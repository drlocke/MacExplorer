import ExplorerCore
import Foundation

/// Reads internet shortcuts: Windows `.url` (INI `[InternetShortcut] URL=`, `IconFile=`) and
/// Mac `.webloc` / `.inetloc` (property list key `URL`) (DEV-180).
///
/// Parsing is Core's `ShellLinkParser`; this type adds the file access, the size limit and the
/// scheme policy: `http`, `https`, `mailto`, `ftp`, `file`, `smb`, `afp` and `vnc` open without
/// asking; any other scheme asks first ("“X” wants to open “scheme:…”").
public enum InternetShortcutReader {
    /// A parsed shortcut.
    public struct Shortcut: Sendable, Hashable {
        /// The address the shortcut opens.
        public var url: URL
        /// `.url` files only: the icon file.
        public var iconFile: String?
        /// Whether opening the address asks the user first (scheme outside the allowlist).
        public var requiresConfirmation: Bool

        public init(url: URL, iconFile: String? = nil) {
            self.url = url
            self.iconFile = iconFile
            requiresConfirmation = !InternetShortcutReader.opensWithoutAsking(url)
        }
    }

    /// The file name extensions of internet shortcuts (lower case).
    public static let fileExtensions: Set<String> = ["url", "webloc", "inetloc"]

    /// The schemes that open without a confirmation (DEV-180).
    public static let allowedSchemes: Set<String> = ["http", "https", "mailto", "ftp", "file", "smb", "afp", "vnc"]

    /// The largest shortcut file that is read.
    static let maximumFileSize = 256 * 1024

    /// Whether a name is an internet shortcut name.
    public static func isInternetShortcut(name: String) -> Bool {
        fileExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// Whether a URL opens without asking.
    public static func opensWithoutAsking(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return allowedSchemes.contains(scheme)
    }

    /// Reads the shortcut at `url` (blocking, T2).
    public static func read(at url: URL) throws(ExplorerError) -> Shortcut {
        BlockingCallGuard.check()
        let path = POSIX.path(url)
        guard let handle = FileHandle(forReadingAtPath: path) else { throw POSIX.error(path: path) }
        defer { try? handle.close() }
        let data: Data
        do {
            data = try handle.read(upToCount: maximumFileSize + 1) ?? Data()
        } catch {
            throw ExplorerError(error, url: url)
        }
        guard data.count <= maximumFileSize else { throw ExplorerError(.fileTooLarge, url: url) }
        return try parse(data, fileExtension: url.pathExtension, url: url)
    }

    /// Parses shortcut data by extension.
    public static func parse(_ data: Data, fileExtension: String, url: URL? = nil) throws(ExplorerError) -> Shortcut {
        do {
            let parsed: ShellLinkParser.InternetShortcut
            switch fileExtension.lowercased() {
            case "url": parsed = try ShellLinkParser.parseInternetShortcut(data)
            case "webloc", "inetloc": parsed = try ShellLinkParser.parseWebLocation(data)
            default: throw ExplorerError(.unsupported, url: url)
            }
            return Shortcut(url: parsed.url, iconFile: parsed.iconFile)
        } catch let error as ExplorerError {
            throw error
        } catch {
            throw ExplorerError(.corrupt, url: url, domain: "de.macexplorer.InternetShortcut", code: 1,
                                underlyingDescription: String(describing: error))
        }
    }
}
