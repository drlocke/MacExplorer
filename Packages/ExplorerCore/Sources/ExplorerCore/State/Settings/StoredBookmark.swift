import Foundation

/// A persisted reference to a folder or file: bookmark data plus the last known POSIX path
/// (Appendix B §B.0.2 `Bookmark`).
///
/// The app is not sandboxed, so the bookmark carries no security scope. Consumers resolve
/// `data` first with `.withoutUI` and `.withoutMounting` (reading settings never mounts a
/// server, VIEWS-G260) and fall back to `path`. An empty `data` means the reference is resolved
/// through `path` alone; a leading `~` in `path` stands for the user's home folder (used for
/// built-in defaults such as the Gallery collection, which Core cannot bookmark because it
/// performs no I/O).
public struct StoredBookmark: Hashable, Codable, Sendable, SettingRecord {
    /// The bookmark data (`URL.bookmarkData(options: [])`); empty when only the path is known.
    public var data: Data
    /// The last known POSIX path, for display and as the fallback.
    public var path: String

    /// A reference with bookmark data and its last known path.
    public init(data: Data = Data(), path: String) {
        self.data = data
        self.path = path
    }

    /// A reference that is resolved through its path only (no bookmark data yet).
    public static func path(_ path: String) -> StoredBookmark {
        StoredBookmark(path: path)
    }

    /// Whether bookmark data is present.
    public var hasBookmarkData: Bool { !data.isEmpty }

    /// Whether `path` is relative to the user's home folder (starts with `~`).
    public var isHomeRelative: Bool { path == "~" || path.hasPrefix("~/") }

    /// The path with a leading `~` expanded against `homeDirectory`.
    public func expandedPath(homeDirectory: URL) -> String {
        guard isHomeRelative else { return path }
        let home = homeDirectory.standardizedFileURL.path
        return path == "~" ? home : home + String(path.dropFirst())
    }

    /// The file URL of the fallback path.
    public func fallbackURL(homeDirectory: URL) -> URL {
        URL(fileURLWithPath: expandedPath(homeDirectory: homeDirectory), isDirectory: true)
    }
}
