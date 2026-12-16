import Foundation
import UniformTypeIdentifiers

/// Path rules of the search engine: firmlink canonicalization (SRCH-012), package and Trash
/// detection (SRCH-031, SEARCH-G007) and the system folders of the *System Files* option
/// (SRCH-067). Pure string logic, no I/O.
public enum SearchPaths {
    /// The data volume of the boot volume group; its firmlinked folders appear under `/`.
    public static let dataVolumePrefix = "/System/Volumes/Data"

    /// The top-level folders that `/usr/share/firmlinks` links from the data volume into `/`.
    static let firmlinkedRoots: [String] = [
        "/AppleInternal", "/Applications", "/Library", "/System/Library/Caches", "/System/Library/Assets",
        "/System/Library/PreinstalledAssets", "/System/Library/AssetsV2", "/System/Library/PreinstalledAssetsV2",
        "/System/Library/CoreServices/CoreTypes.bundle/Contents/Library", "/System/Library/Speech", "/Users", "/Volumes",
        "/cores", "/opt", "/private", "/usr/local", "/usr/libexec/cups", "/usr/share/snmp",
    ]

    /// The path under which an item appears to the user: `/System/Volumes/Data/Users/a` → `/Users/a`
    /// for firmlinked folders, so that items reached through both views appear once (SRCH-012).
    public static func canonicalPath(_ path: String) -> String {
        var standardized = (path as NSString).standardizingPath
        if standardized.isEmpty { standardized = "/" }
        guard standardized.hasPrefix(dataVolumePrefix + "/") else { return standardized }
        let rest = String(standardized.dropFirst(dataVolumePrefix.count))
        for root in firmlinkedRoots where rest == root || rest.hasPrefix(root + "/") {
            return rest
        }
        return standardized
    }

    /// The canonical POSIX path of a file URL: standardized, without a trailing slash, firmlinks
    /// folded (see ``canonicalPath(_:)``).
    public static func path(of url: URL) -> String {
        canonicalPath(url.path(percentEncoded: false))
    }

    /// The canonical file URL of `url` (see ``canonicalPath(_:)``).
    public static func canonicalURL(_ url: URL) -> URL {
        let path = canonicalPath(url.path(percentEncoded: false))
        return URL(fileURLWithPath: path, isDirectory: url.hasDirectoryPath)
    }

    /// Whether `path` equals `ancestor` or lies below it (component-wise, no trailing-slash confusion).
    public static func isPath(_ path: String, inside ancestor: String) -> Bool {
        let base = ancestor.count > 1 && ancestor.hasSuffix("/") ? String(ancestor.dropLast()) : ancestor
        if base == "/" { return path.hasPrefix("/") }
        return path == base || path.hasPrefix(base + "/")
    }

    /// The path components of a POSIX path without the leading "/".
    static func components(_ path: String) -> [Substring] {
        path.split(separator: "/", omittingEmptySubsequences: true)
    }

    /// Whether a name is a package extension (`.app`, `.bundle`, `.rtfd`, `.photoslibrary` …).
    static func isPackageName(_ name: Substring) -> Bool {
        let ext = (String(name) as NSString).pathExtension
        guard !ext.isEmpty else { return false }
        // Package types are directories: look the extension up below `package`/`bundle`
        // (the default lookup only finds `public.data` types).
        for base in [UTType.package, UTType.bundle] {
            if let type = UTType(filenameExtension: ext, conformingTo: base), !type.isDynamic { return true }
        }
        return false
    }

    /// Whether an item lies inside a package (an ancestor folder has a package extension), so it
    /// is hidden while *System Files* is off (SRCH-010, SRCH-067).
    public static func isInsidePackage(_ path: String) -> Bool {
        let parts = components(path)
        guard parts.count > 1 else { return false }
        return parts.dropLast().contains(where: isPackageName)
    }

    /// Whether an item or one of its ancestors is a dot file (hidden by name, SRCH-031).
    public static func hasHiddenComponent(_ path: String) -> Bool {
        components(path).contains { $0.hasPrefix(".") }
    }

    /// Whether an item lies in a Trash folder (`~/.Trash`, `/.Trashes`, `<volume>/.Trashes`):
    /// Trash items never appear in other scopes (SRCH-018, SEARCH-G007).
    public static func isInTrash(_ path: String, homeDirectory: URL) -> Bool {
        let homeTrash = Self.path(of: homeDirectory) + "/.Trash"
        if isPath(path, inside: homeTrash) { return true }
        return components(path).contains { $0 == ".Trashes" || $0 == ".Trash" }
    }

    /// The temporary folders of macOS (`/var/folders` with each user's `TMPDIR`, `/tmp`,
    /// `/var/tmp`, with and without the `/private` prefix). Spotlight never indexes them, so
    /// searches there crawl (SRCH-022).
    public static let temporaryRoots = ["/private/var/folders", "/var/folders", "/private/tmp", "/tmp", "/private/var/tmp", "/var/tmp"]

    /// Whether a path lies in one of the ``temporaryRoots``.
    public static func isTemporary(_ path: String) -> Bool {
        temporaryRoots.contains { isPath(path, inside: $0) }
    }

    /// Folder names that no crawl enters (SRCH-033): Spotlight and FSEvents stores, versions.
    public static let alwaysExcludedNames: Set<String> = [".Spotlight-V100", ".fseventsd", ".DocumentRevisions-V100"]

    /// The volume-relative system folders that *System Files* off skips (SRCH-067).
    public static let systemFolderNames: [String] = ["System", "Library", "usr", "bin", "sbin", "private", "opt"]

    /// The absolute system folders of a volume and of the home folder (SRCH-067).
    public static func systemFolders(volumeRoot: String, homeDirectory: URL) -> [String] {
        let root = volumeRoot == "/" ? "" : (volumeRoot.hasSuffix("/") ? String(volumeRoot.dropLast()) : volumeRoot)
        var folders = systemFolderNames.map { root + "/" + $0 }
        folders.append(Self.path(of: homeDirectory) + "/Library")
        return folders
    }
}
