import ExplorerCore
import Foundation

/// The result of resolving a ``StoredBookmark`` (PANE-006, OPS-019, TAB-070).
public struct BookmarkResolution: Hashable, Sendable {
    /// Whether the target can be used.
    public enum Status: Hashable, Sendable {
        /// The target exists at ``BookmarkResolution/url``.
        case available
        /// The target no longer exists (deleted, or moved away beyond what the bookmark tracks).
        case missing
        /// The target's volume is not mounted (an ejected disk or a disconnected server). Nothing
        /// is mounted to find out (`.withoutMounting`, VIEWS-G260).
        case volumeUnavailable
    }

    /// The status.
    public var status: Status
    /// The resolved URL when available; otherwise the last known location.
    public var url: URL
    /// The replacement to store when the bookmark was stale, the target moved, or the reference
    /// had no bookmark data yet; `nil` when the stored bookmark is still current.
    public var updatedBookmark: StoredBookmark?
    /// The name of the target's volume (for "unavailable" rows of unmounted volumes).
    public var volumeName: String?
    /// The URL that remounts the target's network volume (`volumeURLForRemounting`, NAV-150).
    public var remountURL: URL?
    /// Whether the target is a directory (when known).
    public var isDirectory: Bool?

    public init(status: Status, url: URL, updatedBookmark: StoredBookmark? = nil, volumeName: String? = nil, remountURL: URL? = nil, isDirectory: Bool? = nil) {
        self.status = status
        self.url = url
        self.updatedBookmark = updatedBookmark
        self.volumeName = volumeName
        self.remountURL = remountURL
        self.isDirectory = isDirectory
    }

    /// Whether the target can be opened.
    public var isAvailable: Bool { status == .available }
}

/// Creates and resolves bookmarks. The production implementation is ``SystemBookmarkResolver``;
/// tests may inject a fake to count or refuse resolutions.
///
/// Implementations perform file-system I/O; the stores call them on their private queues, never
/// on the main actor.
public protocol BookmarkResolving: Sendable {
    /// A bookmark for `url` (bookmark data plus the POSIX path). When no bookmark can be created
    /// (the item does not exist yet), the reference carries the path only.
    func bookmark(for url: URL) -> StoredBookmark
    /// Resolves `bookmark` without user interaction and without mounting anything. A leading
    /// `~` in the path is expanded against `homeDirectory`.
    func resolve(_ bookmark: StoredBookmark, homeDirectory: URL) -> BookmarkResolution
}

/// Bookmark creation and resolution with Foundation's bookmark APIs (no security scope: the app
/// is not sandboxed, Appendix B §B.0.2). Nothing is downloaded (DEV-067): pins, recent items,
/// libraries and sessions are resolved without the user asking for their contents.
public struct SystemBookmarkResolver: BookmarkResolving {
    /// The resolution options: never show UI and never mount a volume, so reading settings, pins
    /// or the session never mounts a server (VIEWS-G260, TAB-070, §6.10.12 R4).
    public static let resolutionOptions: URL.BookmarkResolutionOptions = [.withoutUI, .withoutMounting]

    /// The resource values stored inside every bookmark (PANE-006): name, volume, volume name
    /// and the remount URL of network volumes (NAV-150).
    public static let includedResourceKeys: Set<URLResourceKey> = [.nameKey, .volumeURLKey, .volumeNameKey, .volumeURLForRemountingKey]

    public init() {}

    public func bookmark(for url: URL) -> StoredBookmark {
        let path = url.standardizedFileURL.path
        do {
            let data = try withIOPolicy(.doNotMaterialize) {
                try url.bookmarkData(options: [], includingResourceValuesForKeys: Self.includedResourceKeys, relativeTo: nil)
            }
            return StoredBookmark(data: data, path: path)
        } catch {
            return StoredBookmark(path: path)
        }
    }

    public func resolve(_ bookmark: StoredBookmark, homeDirectory: URL) -> BookmarkResolution {
        withIOPolicy(.doNotMaterialize) { resolveOnThisMac(bookmark, homeDirectory: homeDirectory) }
    }

    private func resolveOnThisMac(_ bookmark: StoredBookmark, homeDirectory: URL) -> BookmarkResolution {
        let fallback = URL(fileURLWithPath: bookmark.expandedPath(homeDirectory: homeDirectory))
        var volumeURL: URL?
        var volumeName: String?
        var remountURL: URL?
        if bookmark.hasBookmarkData {
            if let values = URL.resourceValues(forKeys: Self.includedResourceKeys, fromBookmarkData: bookmark.data) {
                volumeURL = values.volume
                volumeName = values.volumeName
                remountURL = values.volumeURLForRemounting
            }
            var isStale = false
            if let resolved = try? URL(resolvingBookmarkData: bookmark.data, options: Self.resolutionOptions, relativeTo: nil, bookmarkDataIsStale: &isStale),
               Self.exists(resolved) {
                let standardized = resolved.standardizedFileURL
                var updated: StoredBookmark?
                if isStale || standardized.path != fallback.standardizedFileURL.path && !bookmark.isHomeRelative {
                    updated = self.bookmark(for: standardized)
                    if updated?.hasBookmarkData == false { updated = StoredBookmark(data: bookmark.data, path: standardized.path) }
                }
                return BookmarkResolution(status: .available, url: standardized, updatedBookmark: updated, volumeName: volumeName, remountURL: remountURL, isDirectory: Self.presence(of: standardized).isDirectory)
            }
            if let volumeURL, !Self.exists(volumeURL) {
                return BookmarkResolution(status: .volumeUnavailable, url: fallback, volumeName: volumeName, remountURL: remountURL)
            }
        } else if Self.isOnUnmountedVolume(fallback) {
            return BookmarkResolution(status: .volumeUnavailable, url: fallback, volumeName: Self.volumeNameFromPath(fallback))
        }
        if Self.exists(fallback) {
            // The bookmark no longer resolves but something exists at the stored path (or the
            // reference had no bookmark data yet): use the path and refresh the bookmark.
            let refreshed = self.bookmark(for: fallback)
            // No bookmark can be made below a folder that is only in the cloud: the stored one stays.
            let keepsStored = bookmark.isHomeRelative && !bookmark.hasBookmarkData || !refreshed.hasBookmarkData
            let updated = keepsStored ? nil : refreshed
            return BookmarkResolution(status: .available, url: fallback.standardizedFileURL, updatedBookmark: updated, volumeName: volumeName, remountURL: remountURL, isDirectory: Self.presence(of: fallback).isDirectory)
        }
        return BookmarkResolution(status: .missing, url: fallback, volumeName: volumeName, remountURL: remountURL)
    }

    static func exists(_ url: URL) -> Bool { presence(of: url).exists }

    static func isDirectory(_ url: URL) -> Bool { presence(of: url).isDirectory == true }

    /// Whether an item is there and is a folder (links are followed), asked without downloading
    /// anything.
    private static func presence(of url: URL) -> (exists: Bool, isDirectory: Bool?) {
        withIOPolicy(.doNotMaterialize) {
            var info = stat()
            let code = url.withUnsafeFileSystemRepresentation { path -> Int32 in
                guard let path else { return ENOENT }
                return stat(path, &info) == 0 ? 0 : errno
            }
            return presence(statError: code, mode: info.st_mode)
        }
    }

    /// The answer of `stat`: `EDEADLK` means that a folder on the way is only in the cloud. The
    /// item counts as there, so a pin or a restored tab does not vanish (DEV-067).
    static func presence(statError code: Int32, mode: mode_t) -> (exists: Bool, isDirectory: Bool?) {
        guard code == 0 else { return (code == EDEADLK, nil) }
        return (true, mode & S_IFMT == S_IFDIR)
    }

    /// Whether a path below `/Volumes/<name>` belongs to a volume that is not mounted.
    static func isOnUnmountedVolume(_ url: URL) -> Bool {
        let components = url.standardizedFileURL.pathComponents
        guard components.count >= 3, components[1] == "Volumes" else { return false }
        return !exists(URL(fileURLWithPath: "/Volumes/" + components[2], isDirectory: true))
    }

    static func volumeNameFromPath(_ url: URL) -> String? {
        let components = url.standardizedFileURL.pathComponents
        guard components.count >= 3, components[1] == "Volumes" else { return nil }
        return components[2]
    }
}

extension StoredBookmark {
    /// The display name of the last known path (its last component; `~` for the home folder).
    var lastKnownName: String {
        let name = (path as NSString).lastPathComponent
        return name.isEmpty ? path : name
    }

    /// The standardized last known path with `~` expanded, used as the identity for duplicate
    /// checks. Computed without touching the disk (no directory check), so asking for the
    /// identity of an entry in a privacy-protected folder never reads that folder (NAV-151).
    func comparablePath(homeDirectory: URL) -> String {
        URL(fileURLWithPath: expandedPath(homeDirectory: homeDirectory), isDirectory: false).standardizedFileURL.path
    }
}
