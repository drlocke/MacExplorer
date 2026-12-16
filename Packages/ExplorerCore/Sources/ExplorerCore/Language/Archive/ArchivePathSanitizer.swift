import Foundation

/// Path and size checks that keep archive extraction inside its destination (DEV-090, zip-slip
/// protection) and bound the work of archive search (SRCH-017).
///
/// The checks are pure. ExplorerOperations' `ExtractJob` additionally resolves the real parent
/// folder (`realpath`) before creating each item and checks it with ``isInside(_:destination:)``.
public enum ArchivePathSanitizer {
    /// Why an entry is skipped.
    public enum Rejection: Error, Hashable, Sendable {
        /// No name is left after removing `.` and empty components.
        case empty
        /// An absolute path (`/etc/evil`).
        case absolutePath
        /// A `..` component (`../../x`).
        case parentTraversal
        /// A NUL character in the name.
        case containsNUL
        /// A Windows drive-letter prefix (`C:\x`).
        case driveLetter
        /// The path passes through a symbolic link entry that points outside the destination.
        case throughSymbolicLink
        /// A symbolic link entry whose target lies outside the destination.
        case symbolicLinkOutside
    }

    /// A safe relative path inside the destination.
    public struct SanitizedPath: Hashable, Sendable {
        /// The components (NFC-normalized), never empty, never `.` or `..`.
        public var components: [String]

        /// A path from already sanitized components.
        public init(components: [String]) {
            self.components = components
        }

        /// The components joined with `/`.
        public var relativePath: String { components.joined(separator: "/") }

        /// The destination URL of the entry.
        public func url(in destination: URL) -> URL {
            components.reduce(destination) { $0.appending(component: $1) } // posix-name: components the sanitizer produced
        }
    }

    /// "“../../x” was skipped because it points outside the destination folder." (DEV-090).
    public static func skippedMessage(for entryPath: String) -> String {
        loc("archive.skipped.outsideDestination \(entryPath)")
    }

    /// Normalizes an entry path and rejects unsafe forms: `\` counts as a separator, empty and
    /// `.` components are dropped, `..`, absolute paths, drive letters and NUL are rejected.
    public static func sanitize(_ entryPath: String) -> Result<SanitizedPath, Rejection> {
        if entryPath.contains("\u{0}") { return .failure(.containsNUL) }
        let unified = entryPath.replacingOccurrences(of: "\\", with: "/")
        if unified.hasPrefix("/") { return .failure(.absolutePath) }
        // `C:/x` and `C:` are Windows drive paths; `a:b.txt` is a name with a colon.
        let scalars = Array(unified.unicodeScalars.prefix(3))
        if scalars.count >= 2, scalars[1] == ":", CharacterSet.letters.contains(scalars[0]), scalars[0].isASCII,
           scalars.count == 2 || scalars[2] == "/" {
            return .failure(.driveLetter)
        }
        var components: [String] = []
        for part in unified.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." { return .failure(.parentTraversal) }
            components.append(String(part).precomposedStringWithCanonicalMapping)
        }
        guard !components.isEmpty else { return .failure(.empty) }
        return .success(SanitizedPath(components: components))
    }

    /// Whether `path` is `destination` or lies below it (both absolute POSIX paths, compared
    /// after standardization; use the `realpath` of both).
    public static func isInside(_ path: String, destination: String) -> Bool {
        let child = URL(fileURLWithPath: path).standardizedFileURL.path(percentEncoded: false)
        var root = URL(fileURLWithPath: destination).standardizedFileURL.path(percentEncoded: false)
        if root.count > 1, root.hasSuffix("/") { root.removeLast() }
        if child == root { return true }
        return child.hasPrefix(root == "/" ? "/" : root + "/")
    }

    /// Resolves a symbolic link target relative to the link's folder; `nil` when the target is
    /// absolute or climbs above the destination.
    public static func resolvedTarget(of link: SanitizedPath, target: String) -> [String]? {
        let unified = target.replacingOccurrences(of: "\\", with: "/")
        guard !unified.hasPrefix("/"), !unified.contains("\u{0}") else { return nil }
        var components = Array(link.components.dropLast())
        for part in unified.split(separator: "/", omittingEmptySubsequences: true) {
            switch part {
            case ".": continue
            case "..":
                guard !components.isEmpty else { return nil }
                components.removeLast()
            default:
                components.append(String(part).precomposedStringWithCanonicalMapping)
            }
        }
        return components
    }

    /// Tracks the symbolic links of one extraction so that later entries cannot write through
    /// a link to a place outside the destination (`link → /tmp` followed by `link/evil`).
    public struct ExtractionGuard: Sendable {
        /// Link path → resolved target inside the destination (`nil` = outside).
        private var links: [[String]: [String]?] = [:]

        /// A guard for a new extraction.
        public init() {}

        /// Checks one entry; symbolic link entries are recorded (and rejected when they point
        /// outside the destination).
        public mutating func check(_ entryPath: String, isSymbolicLink: Bool = false, linkTarget: String? = nil) -> Result<SanitizedPath, Rejection> {
            let sanitized: SanitizedPath
            switch sanitize(entryPath) {
            case .failure(let rejection): return .failure(rejection)
            case .success(let path): sanitized = path
            }
            guard let resolvedParent = resolveThroughLinks(Array(sanitized.components.dropLast())) else {
                return .failure(.throughSymbolicLink)
            }
            let effective = SanitizedPath(components: resolvedParent + [sanitized.components[sanitized.components.count - 1]])
            if isSymbolicLink {
                let target = linkTarget.flatMap { resolvedTarget(of: effective, target: $0) }
                // `updateValue` keeps a `nil` target (outside) as a stored value.
                links.updateValue(target, forKey: sanitized.components)
                links.updateValue(target, forKey: effective.components)
                if target == nil { return .failure(.symbolicLinkOutside) }
            }
            return .success(sanitized)
        }

        /// Replaces recorded link prefixes by their targets (bounded to avoid link loops).
        private func resolveThroughLinks(_ components: [String]) -> [String]? {
            var current = components
            var hops = 0
            var changed = true
            while changed {
                changed = false
                for length in stride(from: current.count, through: 1, by: -1) {
                    let prefix = Array(current.prefix(length))
                    if let entry = links[prefix] {
                        guard let target = entry else { return nil }
                        current = target + current.dropFirst(length)
                        changed = true
                        hops += 1
                        if hops > 32 { return nil }
                        break
                    }
                }
            }
            return current
        }
    }

    // MARK: - Zip bombs and search limits

    /// The declared uncompressed/compressed ratio above which extraction asks first (1:1000).
    public static let maximumSafeRatio: Double = 1_000
    /// Extraction also asks when the declared total exceeds this multiple of the free space.
    public static let freeSpaceFactor: UInt64 = 10
    /// Archive search skips archives with more entries (SRCH-017).
    public static let maximumSearchableEntries = 100_000

    /// The pre-extraction check of DEV-090.
    public struct ExpansionAssessment: Hashable, Sendable {
        /// The declared uncompressed total of the entries to extract.
        public var uncompressedTotal: UInt64
        /// The compressed total of those entries.
        public var compressedTotal: UInt64
        /// The free space of the destination volume, when known.
        public var availableCapacity: UInt64?

        /// Declared uncompressed / compressed size.
        public var ratio: Double {
            guard compressedTotal > 0 else { return uncompressedTotal > 0 ? .infinity : 1 }
            return Double(uncompressedTotal) / Double(compressedTotal)
        }

        /// Whether the ratio exceeds 1:1,000.
        public var exceedsRatio: Bool { ratio > ArchivePathSanitizer.maximumSafeRatio }

        /// Whether the declared total exceeds ten times the free space.
        public var exceedsFreeSpace: Bool {
            guard let availableCapacity else { return false }
            let (limit, overflow) = availableCapacity.multipliedReportingOverflow(by: ArchivePathSanitizer.freeSpaceFactor)
            return !overflow && uncompressedTotal > limit
        }

        /// "“X” would expand to 2.40 TB. Extract anyway?" is needed.
        public var needsConfirmation: Bool { exceedsRatio || exceedsFreeSpace }
    }

    /// Assesses an extraction before it starts.
    public static func assessExpansion(uncompressedTotal: UInt64, compressedTotal: UInt64, availableCapacity: UInt64?) -> ExpansionAssessment {
        ExpansionAssessment(uncompressedTotal: uncompressedTotal, compressedTotal: compressedTotal, availableCapacity: availableCapacity)
    }

    /// The confirmation text; `formattedSize` comes from the app's size formatter ("2.40 TB").
    public static func expansionWarning(archiveName: String, formattedSize: String) -> String {
        loc("archive.expansion.confirm \(archiveName) \(formattedSize)")
    }

    /// Whether archive search may list an archive (SRCH-017): at most 100,000 entries and a
    /// declared ratio of at most 1,000.
    public static func isSearchable(entryCount: Int, uncompressedTotal: UInt64, compressedTotal: UInt64) -> Bool {
        guard entryCount <= maximumSearchableEntries else { return false }
        return !assessExpansion(uncompressedTotal: uncompressedTotal, compressedTotal: compressedTotal, availableCapacity: nil).exceedsRatio
    }

    /// Aborts an entry whose data grows beyond its declared size during extraction.
    public struct EntrySizeGuard: Hashable, Sendable {
        /// The size the archive declares for the entry.
        public let declaredSize: UInt64
        /// The bytes written so far.
        public private(set) var writtenBytes: UInt64 = 0

        /// A guard for one entry.
        public init(declaredSize: UInt64) {
            self.declaredSize = declaredSize
        }

        /// Records written bytes; returns `false` when the entry exceeds its declared size and
        /// must be aborted.
        public mutating func record(_ count: Int) -> Bool {
            writtenBytes += UInt64(max(0, count))
            return writtenBytes <= declaredSize
        }
    }
}
