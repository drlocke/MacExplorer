import Foundation

/// The one rule that converts between the names users see and the names stored on disk
/// (NAV-G001 … NAV-G003).
///
/// macOS stores a `:` in a file name that the user sees as `/` (the classic Mac path separator
/// was `:`). MacExplorer follows the same convention everywhere:
///
/// - every **name** shown to the user is in *display form* (`AC/DC.txt`),
/// - every **path** string (edit text, Copy as Path, Terminal, logs) is in *POSIX form*
///   (`/Users/alex/Music/AC:DC.txt`),
/// - every name that comes from the UI passes ``posix(fromDisplay:)`` before a URL is built.
///
/// On a single component the two conversions are exact inverses. A display name never contains
/// `:` and a POSIX component never contains `/`.
///
/// `FileNameCodec` is a pure value type without I/O. The static functions and the instance
/// methods are equivalent; the instance form reads naturally where a codec is injected
/// (`codec.posix(fromDisplay: name)`).
public struct FileNameCodec: Hashable, Sendable {
    /// The separator placed between display names in a *display path*, which joins names for
    /// reading only (NAV-G001 rule 2).
    public static let displayPathSeparator = " › "

    /// A codec (the instance form of the static functions).
    public init() {}

    // MARK: - Single components

    /// Converts one POSIX name component to its display form: every `:` becomes `/`.
    public static func display(fromPOSIX name: String) -> String {
        guard name.contains(":") else { return name }
        return String(name.map { $0 == ":" ? "/" : $0 })
    }

    /// Converts one display name to its POSIX component: every `/` becomes `:`.
    public static func posix(fromDisplay name: String) -> String {
        guard name.contains("/") else { return name }
        return String(name.map { $0 == "/" ? ":" : $0 })
    }

    /// The base display name of an on-disk name (NAV-G001 rule 5).
    public static func display(_ name: String) -> String { display(fromPOSIX: name) }

    /// Instance form of ``display(fromPOSIX:)``.
    public func display(fromPOSIX name: String) -> String { Self.display(fromPOSIX: name) }

    /// Instance form of ``posix(fromDisplay:)``.
    public func posix(fromDisplay name: String) -> String { Self.posix(fromDisplay: name) }

    /// Instance form of ``display(_:)``.
    public func display(_ name: String) -> String { Self.display(fromPOSIX: name) }

    // MARK: - URLs and paths

    /// The display name of the last component of a file URL (`…/AC:DC.txt` → `AC/DC.txt`).
    /// The root folder `/` yields `/`.
    public static func displayName(of url: URL) -> String {
        let path = url.path(percentEncoded: false)
        if path == "/" { return "/" }
        return display(fromPOSIX: url.lastPathComponent)
    }

    /// The POSIX path of a file URL (`url.path(percentEncoded: false)`), the only lossless form
    /// that can be pasted into Terminal (NAV-G003).
    public static func posixPath(of url: URL) -> String {
        url.path(percentEncoded: false)
    }

    /// Appends a display name as one component to a folder URL. The display name is converted to
    /// its POSIX form first, so `AC/DC.txt` becomes the single component `AC:DC.txt` and never the
    /// nested path `AC/DC.txt` (NAV-G001 rule 4).
    public static func appending(displayName: String, to folder: URL, isDirectory: Bool = false) -> URL {
        folder.appending(component: posix(fromDisplay: displayName), directoryHint: isDirectory ? .isDirectory : .notDirectory) // posix-name: converted just here
    }

    /// Joins display names with ``displayPathSeparator`` for reading (`Music › AC/DC`).
    public static func displayPath(_ displayNames: [String]) -> String {
        displayNames.joined(separator: displayPathSeparator)
    }

    /// The display names of the components of a POSIX path, root excluded
    /// (`/Users/alex/Q1:Q2 Folder` → `["Users", "alex", "Q1/Q2 Folder"]`).
    public static func displayComponents(ofPOSIXPath path: String) -> [String] {
        path.split(separator: "/", omittingEmptySubsequences: true).map { display(fromPOSIX: String($0)) }
    }
}
