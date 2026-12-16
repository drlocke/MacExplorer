import Darwin
import ExplorerCore
import Foundation

/// A remembered folder that can be found again after it was renamed or moved while nobody
/// watched it (cold tabs, TABS-G11 rule 3, TABS-G13 step 2, NAV-152).
///
/// It stores the logical path, the (device, inode) identity and, when the system can create
/// one, bookmark data. If `bookmarkData()` fails (for example below a traverse-only ancestor,
/// NAV-G024), the path and identity alone are used.
public struct FolderReference: Sendable, Hashable, Codable {
    /// The path the user sees (logical, symlinks kept).
    public var path: String
    public var identity: FileIdentity?
    public var bookmark: Data?

    public init(path: String, identity: FileIdentity?, bookmark: Data?) {
        self.path = Location.normalizedPath(path)
        self.identity = identity
        self.bookmark = bookmark
    }

    /// Captures the folder at `url` (blocking).
    public static func capture(_ url: URL) -> FolderReference {
        BlockingCallGuard.check()
        let path = Location.normalizedPath(POSIX.path(url))
        let identity = try? FileIdentity.of(path: path, followsLinks: true)
        let bookmark = try? URL(filePath: path, directoryHint: .isDirectory).bookmarkData(options: [.minimalBookmark])
        return FolderReference(path: path, identity: identity, bookmark: bookmark)
    }

    /// Where the folder is now (blocking): ``Resolution/unchanged`` when it is still at
    /// ``path``, ``Resolution/moved(_:)`` with its new path, or ``Resolution/gone``.
    public func resolve(firmlinks: FirmlinkTable = .current) -> Resolution {
        BlockingCallGuard.check()
        if let current = try? FileIdentity.of(path: path, followsLinks: true) {
            if identity == nil || current == identity { return .unchanged }
        }
        if let bookmark {
            var isStale = false
            if let resolved = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil,
                                       bookmarkDataIsStale: &isStale) {
                let resolvedPath = firmlinks.userFacingPath(Location.normalizedPath(POSIX.path(resolved)))
                let candidate = FolderReference.logicalPath(forReal: resolvedPath, originalLogical: path, firmlinks: firmlinks)
                if let found = try? FileIdentity.of(path: candidate, followsLinks: true), identity == nil || found == identity {
                    return candidate == path ? .unchanged : .moved(candidate)
                }
            }
        }
        return .gone
    }

    /// The outcome of ``resolve(firmlinks:)``.
    public enum Resolution: Sendable, Hashable {
        case unchanged
        case moved(String)
        case gone
    }

    /// Maps a new real path back to the logical form of the original path: when the original
    /// logical path reached its folder through a differing prefix (`/tmp` → `/private/tmp`,
    /// a symbolic link), a new real path below the real prefix gets the logical prefix again.
    static func logicalPath(forReal newReal: String, originalLogical: String, firmlinks: FirmlinkTable) -> String {
        let logical = Location.normalizedPath(originalLogical)
        guard let originalReal = (try? POSIX.realPath(POSIX.parent(logical))).map({ firmlinks.userFacingPath(Location.normalizedPath($0)) }) else {
            return newReal
        }
        let logicalParent = POSIX.parent(logical)
        guard originalReal != logicalParent else { return newReal }
        if Location.path(newReal, isInside: originalReal) {
            return Location.normalizedPath(logicalParent + newReal.dropFirst(originalReal.count))
        }
        return newReal
    }
}
