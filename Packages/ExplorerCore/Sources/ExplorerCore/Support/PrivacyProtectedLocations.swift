import Foundation

/// The locations that macOS privacy protection (TCC) guards, as pure path rules (NAV-151,
/// OPS-072): Desktop, Documents, Downloads, iCloud Drive, File Provider storage, other apps' data
/// in the Library, and removable and network volumes under `/Volumes`.
///
/// Touching a path inside one of these roots (listing it, reading its attributes, resolving a
/// bookmark to it) can show the system's consent prompt. Explicit navigations may do that; the
/// background work of NAV-151 (frequent-folder refresh, chevron menus, AutoSuggest, thumbnail
/// prefetch) asks ``BackgroundAccess`` first and leaves protected paths alone unless Full Disk
/// Access is granted or the user opened that root in this session.
public enum PrivacyProtectedLocations {
    /// The protected folders inside the home folder, relative to it.
    public static let homeRelativeRoots: [String] = [
        "Desktop", "Documents", "Downloads", "Library/Mobile Documents", "Library/CloudStorage",
        "Library/Mail", "Library/Messages", "Library/Safari", "Library/Containers", "Library/Group Containers",
        "Pictures/Photos Library.photoslibrary", "Library/Application Support/AddressBook",
        "Library/Calendars", "Library/Reminders",
    ]

    /// The protected root that contains `path` ("/Users/alex/Documents", "/Volumes/USB"), `nil`
    /// when the path is not protected. Both paths are compared in their canonical form
    /// (``canonicalPath(_:)``).
    public static func protectedRoot(of path: String, homeDirectory: String) -> String? {
        let canonical = canonicalPath(path)
        let home = canonicalPath(homeDirectory)
        for relative in homeRelativeRoots {
            let root = home == "/" ? "/" + relative : home + "/" + relative
            if canonical == root || canonical.hasPrefix(root + "/") { return root }
        }
        let components = canonical.split(separator: "/", omittingEmptySubsequences: true)
        if components.count >= 2, components[0] == "Volumes" { return "/Volumes/" + components[1] }
        return nil
    }

    /// Whether `path` lies inside a protected root.
    public static func isProtected(_ path: String, homeDirectory: String) -> Bool {
        protectedRoot(of: path, homeDirectory: homeDirectory) != nil
    }

    /// A path without `.`/`..` components and trailing slashes, with the `/private` prefix of
    /// `/var`, `/tmp` and `/etc` removed (`URL.standardizedFileURL` drops it for existing paths,
    /// so both spellings of one folder compare equal).
    public static func canonicalPath(_ path: String) -> String {
        let normalized = Location.normalizedPath(path)
        for short in ["/var", "/tmp", "/etc"] {
            let long = "/private" + short
            if normalized == long || normalized.hasPrefix(long + "/") { return String(normalized.dropFirst("/private".count)) }
        }
        return normalized
    }

    /// What background work may touch (NAV-151): everything with Full Disk Access; otherwise
    /// every unprotected path and the protected roots the user opened explicitly in this session
    /// (the system asked for consent then).
    public struct BackgroundAccess: Hashable, Sendable {
        /// Full Disk Access is granted: every protected location may be touched.
        public var hasFullDiskAccess: Bool
        /// The protected roots the user opened explicitly (canonical paths, ``canonicalPath(_:)``).
        public private(set) var openedRoots: Set<String>

        /// An access policy; `openedRoots` may name the roots or any folder inside them.
        public init(hasFullDiskAccess: Bool = false, openedRoots: Set<String> = []) {
            self.hasFullDiskAccess = hasFullDiskAccess
            self.openedRoots = Set(openedRoots.map(PrivacyProtectedLocations.canonicalPath))
        }

        /// Only unprotected paths may be touched (the state before the Full Disk Access probe answers).
        public static let unprotectedOnly = BackgroundAccess()
        /// Full Disk Access is granted.
        public static let fullDiskAccess = BackgroundAccess(hasFullDiskAccess: true)

        /// Whether background work may touch `path`.
        public func allows(_ path: String, homeDirectory: String) -> Bool {
            guard !hasFullDiskAccess, let root = PrivacyProtectedLocations.protectedRoot(of: path, homeDirectory: homeDirectory) else { return true }
            return openedRoots.contains { opened in
                opened == root || opened.hasPrefix(root + "/")
            }
        }
    }
}
