import Darwin
import Foundation

/// The colon-name fixture of NAV-G007, shared by the package tests and the hosted app tests:
/// every item is created with POSIX calls from the exact byte form of its name (Foundation's
/// file-system representation would decompose names), in a temporary directory that is removed
/// with the fixture.
///
/// ```
/// AC:DC.txt
/// Q1:Q2 Folder/in:side.md
/// Q1:Q2 Folder/deeper:x/
/// :leading.txt   trailing:   a::b.txt   :
/// 12:30 Meeting.md   Ratio 16:9.png   Reports: 2025/Summary: Final.pdf
/// Notes: v2.rtf               (hasHiddenExtension)
/// nfc/Café:Menü.txt           (precomposed)
/// nfd/Café:Menü.txt           (decomposed; APFS does not allow both forms in one folder)
/// ```
///
/// Names are POSIX names (the on-disk form, `:`); MacExplorer displays them with `/`
/// ("AC/DC.txt").
///
/// ```swift
/// let fixture = try ColonNameFixture()
/// let folder = URL(filePath: fixture.path("Q1:Q2 Folder"), directoryHint: .isDirectory)
/// ```
public final class ColonNameFixture: Sendable {
    /// The files, as POSIX paths relative to the root.
    public static let files = [
        "AC:DC.txt", "Q1:Q2 Folder/in:side.md", ":leading.txt", "trailing:", "a::b.txt", ":", "12:30 Meeting.md", "Ratio 16:9.png",
        "Reports: 2025/Summary: Final.pdf", "Notes: v2.rtf",
    ]
    /// The folders that exist besides the parents of ``files``.
    public static let folders = ["Q1:Q2 Folder/deeper:x"]
    /// The name that exists once precomposed (in `nfc/`) and once decomposed (in `nfd/`).
    public static let unicodeName = "Café:Menü.txt"
    /// ``unicodeName`` in Unicode normalization form C (as typed on a Mac keyboard).
    public static var precomposedName: String { unicodeName.precomposedStringWithCanonicalMapping }
    /// ``unicodeName`` in Unicode normalization form D (as HFS+ stored names).
    public static var decomposedName: String { unicodeName.decomposedStringWithCanonicalMapping }
    /// The file whose Finder "Hide extension" bit is set.
    public static let hiddenExtensionFile = "Notes: v2.rtf"

    /// The temporary directory that holds the tree (or nothing, when it is built on a volume
    /// under test).
    public let directory: TemporaryDirectory

    /// The root folder (its real path, so that paths compare with listing results).
    public let root: URL

    private let cleanupRoot: URL?

    /// Builds the tree in a new folder inside `parent` (a volume under test) or in a new
    /// temporary directory.
    public init(in parent: URL? = nil) throws {
        directory = try TemporaryDirectory(prefix: "MacExplorerColonNames")
        let base = parent.map { $0.appendingPathComponent(UUID().uuidString, isDirectory: true) } ?? directory.url // posix-name: generated UUID
        try Self.makeDirectory(base.path)
        root = base.resolvingSymlinksInPath()
        cleanupRoot = parent == nil ? nil : base
        for folder in Self.folders { try Self.makeDirectories(root.path, folder) }
        for file in Self.files {
            let components = file.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            if components.count > 1 { try Self.makeDirectories(root.path, components.dropLast().joined(separator: "/")) }
            try Self.makeFile(root.path + "/" + file)
        }
        try Self.makeDirectory(root.path + "/nfc")
        try Self.makeDirectory(root.path + "/nfd")
        try Self.makeFile(root.path + "/nfc/" + Self.precomposedName)
        try Self.makeFile(root.path + "/nfd/" + Self.decomposedName)
        // Finder's "Hide extension" bit (kHasHiddenExtension, 0x0010 of the Finder flags).
        var finderInfo = [UInt8](repeating: 0, count: 32)
        finderInfo[9] = 0x10
        let result = finderInfo.withUnsafeBytes { raw in
            setxattr(root.path + "/" + Self.hiddenExtensionFile, "com.apple.FinderInfo", raw.baseAddress, raw.count, 0, XATTR_NOFOLLOW)
        }
        if result != 0 { throw Self.lastError() }
    }

    deinit {
        if let cleanupRoot { try? FileManager.default.removeItem(at: cleanupRoot) }
    }

    /// The absolute POSIX path of a relative POSIX path ("Q1:Q2 Folder/in:side.md").
    public func path(_ relative: String) -> String { root.path + "/" + relative }

    /// The file URL of a relative POSIX path, built from the path string (no component is
    /// converted).
    public func url(_ relative: String, isDirectory: Bool = false) -> URL {
        URL(filePath: path(relative), directoryHint: isDirectory ? .isDirectory : .notDirectory)
    }

    // MARK: POSIX

    private static func lastError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private static func makeDirectory(_ path: String) throws {
        guard mkdir(path, 0o755) == 0 || errno == EEXIST else { throw lastError() }
    }

    private static func makeDirectories(_ root: String, _ relative: String) throws {
        var current = root
        for component in relative.split(separator: "/") {
            current += "/" + component
            try makeDirectory(current)
        }
    }

    private static func makeFile(_ path: String) throws {
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else { throw lastError() }
        close(descriptor)
    }
}
