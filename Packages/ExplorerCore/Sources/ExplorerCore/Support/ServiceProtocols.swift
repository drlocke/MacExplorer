import Foundation

// Cross-service protocols of D-37 and plan §4.1 rule 3. Service packages never import each
// other; a capability that several of them need is declared here, implemented in exactly one
// service package and injected by AppEnvironment:
//
// - FileSystemAccess / DirectoryEnumerating: ExplorerFileSystem (VIEWS-G275, SRCH-011, SRCH-033)
// - ArchiveReading / ArchiveListing: ExplorerFileSystem ArchiveReader (DEV-092, SRCH-017, SRCH-072)
// - ProcessRunning: ExplorerSystem ProcessRunner (DEV-092, 08-devices §6.8.20)

// MARK: - Volumes

/// The performance class of a volume (VIEWS-G270); it drives the loading and detection policy.
public enum VolumeClass: String, Sendable, Hashable, Codable, CaseIterable {
    /// Internal or external SSD (APFS, HFS+).
    case localFast
    /// A spinning disk.
    case localRotational
    /// FAT/exFAT flash media, user-space file systems (FSKit, macFUSE).
    case localSlow
    /// smbfs, afpfs, nfs, webdav, ftp, or a local volume with a slow median metadata latency.
    case network
    /// iCloud Drive and File Provider domains (local APFS, possibly dataless).
    case cloud

    /// Whether automatic folder type detection may sniff contents (B.4.4: local fast and rotational only).
    public var allowsContentSniffing: Bool { self == .localFast || self == .localRotational }

    /// Whether the network and slow-volume policy applies (VIEWS-G273).
    public var usesNetworkPolicy: Bool { self == .network || self == .localSlow }
}

/// Facts about the volume that holds an item.
public struct VolumeInfo: Sendable, Hashable {
    /// The mount point ("/", "/Volumes/USB").
    public var mountPoint: URL
    /// The volume name.
    public var name: String
    /// The `statfs` file-system type name ("apfs", "msdos", "exfat", "smbfs").
    public var fileSystemType: String
    /// `volumeUUIDStringKey`, when the volume has one.
    public var volumeUUID: String?
    /// Whether the volume is a local disk (not a network share).
    public var isLocal: Bool
    /// Whether the volume is mounted read-only.
    public var isReadOnly: Bool
    /// Whether the medium is removable (USB sticks, SD cards).
    public var isRemovable: Bool
    /// Whether the volume can be ejected.
    public var isEjectable: Bool
    /// Whether the volume is on an internal device.
    public var isInternal: Bool
    /// Whether names differing only in case are distinct.
    public var isCaseSensitive: Bool
    /// The largest file size the file system accepts (FAT32: 4 GiB − 1), when known.
    public var maximumFileSize: Int64?
    /// The longest name component in bytes (`_PC_NAME_MAX`), when known.
    public var maximumNameLength: Int?
    /// The performance class that drives loading and detection (VIEWS-G270).
    public var volumeClass: VolumeClass

    /// Volume facts; only the mount point, the name and the file-system type are required.
    public init(
        mountPoint: URL, name: String, fileSystemType: String, volumeUUID: String? = nil, isLocal: Bool = true,
        isReadOnly: Bool = false, isRemovable: Bool = false, isEjectable: Bool = false, isInternal: Bool = true,
        isCaseSensitive: Bool = false, maximumFileSize: Int64? = nil, maximumNameLength: Int? = nil,
        volumeClass: VolumeClass = .localFast
    ) {
        self.mountPoint = mountPoint
        self.name = name
        self.fileSystemType = fileSystemType
        self.volumeUUID = volumeUUID
        self.isLocal = isLocal
        self.isReadOnly = isReadOnly
        self.isRemovable = isRemovable
        self.isEjectable = isEjectable
        self.isInternal = isInternal
        self.isCaseSensitive = isCaseSensitive
        self.maximumFileSize = maximumFileSize
        self.maximumNameLength = maximumNameLength
        self.volumeClass = volumeClass
    }
}

/// The capacity of a volume (DEV-002).
public struct VolumeCapacity: Sendable, Hashable {
    /// `volumeTotalCapacityKey`.
    public var total: Int64
    /// `volumeAvailableCapacityKey` (strict available space).
    public var available: Int64
    /// `volumeAvailableCapacityForImportantUsageKey` (local volumes; includes purgeable space).
    public var availableForImportantUsage: Int64?
    /// When the values were read (`nil` when unknown). A cached value older than
    /// ``staleAge`` shows "Updated 7 minutes ago" in its info tip (VIEW-172, VIEWS-G261). The
    /// time is not part of the value: two capacities with the same numbers are equal.
    public var measuredAt: Date?

    /// Values older than this (five minutes) are stale.
    public static let staleAge: TimeInterval = 5 * 60

    /// A capacity from the volume resource values.
    public init(total: Int64, available: Int64, availableForImportantUsage: Int64? = nil, measuredAt: Date? = nil) {
        self.total = total
        self.available = available
        self.availableForImportantUsage = availableForImportantUsage
        self.measuredAt = measuredAt
    }

    /// The free space shown to the user: important-usage capacity where known.
    public var free: Int64 { availableForImportantUsage ?? available }

    /// Purgeable space: important-usage capacity minus the strict available space.
    public var purgeable: Int64? { availableForImportantUsage.map { max(0, $0 - available) } }

    /// The used fraction 0…1 (`percentFull`).
    public var fractionUsed: Double { total > 0 ? Double(max(0, total - free)) / Double(total) : 0 }

    /// Whether the values were read more than five minutes before `now` (`false` when the time
    /// is unknown).
    public func isStale(now: Date) -> Bool {
        guard let measuredAt else { return false }
        return now.timeIntervalSince(measuredAt) > Self.staleAge
    }

    /// "Updated 7 minutes ago" / „Vor 7 Minuten aktualisiert“ (hours after two hours, days after
    /// two days) for stale values, `nil` for fresh values and unknown times.
    public func updatedText(now: Date) -> String? {
        guard let measuredAt, isStale(now: now) else { return nil }
        let minutes = Int64(now.timeIntervalSince(measuredAt) / 60)
        if minutes < 120 { return loc("format.capacity.updatedMinutesAgo \(minutes)") }
        let hours = minutes / 60
        if hours < 48 { return loc("format.capacity.updatedHoursAgo \(hours)") }
        return loc("format.capacity.updatedDaysAgo \(hours / 24)")
    }

    public static func == (lhs: VolumeCapacity, rhs: VolumeCapacity) -> Bool {
        lhs.total == rhs.total && lhs.available == rhs.available && lhs.availableForImportantUsage == rhs.availableForImportantUsage
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(total)
        hasher.combine(available)
        hasher.combine(availableForImportantUsage)
    }
}

// MARK: - Directory enumeration

/// Options of a bulk directory enumeration.
public struct DirectoryEnumerationOptions: Sendable, Hashable {
    /// Report hidden items (dot files, `UF_HIDDEN`).
    public var includesHiddenItems: Bool
    /// Descend into subfolders (crawler) instead of listing direct children only.
    public var isRecursive: Bool
    /// Descend into packages when recursive.
    public var descendsIntoPackages: Bool
    /// Cross mount points when recursive (only for the This Mac scope, SRCH-033).
    public var crossesMountPoints: Bool
    /// POSIX paths that are not entered when recursive (`/Volumes`, `.Spotlight-V100` …).
    public var excludedPaths: Set<String>
    /// The size of the first batch (fast first paint) and of the following batches (§4.4).
    public var firstBatchSize: Int
    /// The size of every batch after the first.
    public var batchSize: Int
    /// Read the Finder tags of every item (tag scans, SEARCH-G013): ``FileItem/tags`` gets the
    /// names and colours of the `_kMDItemUserTags` attribute (one extended-attribute read per
    /// item, a T2 cost), and label-only files (a Finder label without the attribute) carry the
    /// label number in `extra[.legacyFinderLabel]`. Off by default (T0 data only).
    public var includesTags: Bool

    /// Options; batch sizes below 1 are raised to 1.
    public init(
        includesHiddenItems: Bool = true, isRecursive: Bool = false, descendsIntoPackages: Bool = false,
        crossesMountPoints: Bool = false, excludedPaths: Set<String> = [], firstBatchSize: Int = 500, batchSize: Int = 2_000,
        includesTags: Bool = false
    ) {
        self.includesHiddenItems = includesHiddenItems
        self.isRecursive = isRecursive
        self.descendsIntoPackages = descendsIntoPackages
        self.crossesMountPoints = crossesMountPoints
        self.excludedPaths = excludedPaths
        self.firstBatchSize = max(1, firstBatchSize)
        self.batchSize = max(1, batchSize)
        self.includesTags = includesTags
    }

    /// The paths a crawl of `/` never enters (SRCH-033).
    public static let crawlerExclusions: Set<String> = [
        "/System/Volumes/Data", "/Volumes", "/dev", "/.Spotlight-V100", "/.fseventsd", "/.DocumentRevisions-V100",
    ]
}

/// Bulk enumeration of directories (`getattrlistbulk`), used by the model and the search crawler.
///
/// Implementations deliver T0 data only (VIEWS-G271), never follow symbolic links or aliases,
/// report each item at most once (volume + file ID), run off the cooperative pool with the
/// dataless policy off (DEV-067) and stop promptly when the consuming task is cancelled.
public protocol DirectoryEnumerating: Sendable {
    /// Streams the items of `directory` in batches.
    func enumerate(_ directory: URL, options: DirectoryEnumerationOptions) -> AsyncThrowingStream<[FileItem], any Error>
}

/// Changes reported by a directory watcher (§4.4, coalesced FSEvents).
public struct DirectoryChangeSet: Sendable, Hashable {
    /// Items that appeared.
    public var added: [URL]
    /// Items that disappeared.
    public var removed: [URL]
    /// Items whose attributes or contents changed.
    public var modified: [URL]
    /// The watcher lost events (overflow, remount) and the folder must be listed again.
    public var requiresRescan: Bool

    /// A change set.
    public init(added: [URL] = [], removed: [URL] = [], modified: [URL] = [], requiresRescan: Bool = false) {
        self.added = added
        self.removed = removed
        self.modified = modified
        self.requiresRescan = requiresRescan
    }

    /// Whether nothing changed and no rescan is needed.
    public var isEmpty: Bool { added.isEmpty && removed.isEmpty && modified.isEmpty && !requiresRescan }
}

/// Every file-system call of view and model code (VIEWS-G275). Debug builds of the production
/// implementation trap on calls from the main thread; the test implementation injects latency
/// and counts calls per class.
public protocol FileSystemAccess: DirectoryEnumerating {
    /// Stats one item (T0 data).
    func item(at url: URL) async throws -> FileItem
    /// Reads an extended attribute, `nil` when it does not exist (T2).
    func extendedAttribute(_ name: String, of url: URL) async throws -> Data?
    /// The names of the extended attributes of an item (T2).
    func extendedAttributeNames(of url: URL) async throws -> [String]
    /// Reads bytes of a file (T3); never materializes dataless files unless the caller runs
    /// with ``DatalessIOPolicy/materialize``.
    func readBytes(of url: URL, in range: Range<Int64>) async throws -> Data
    /// The volume of an item (`statfs` and volume resource keys).
    func volumeInfo(for url: URL) async throws -> VolumeInfo
    /// The capacity of the volume of an item.
    func capacity(of url: URL) async throws -> VolumeCapacity
    /// Watches a folder; the stream ends when the consumer cancels.
    func watch(_ directory: URL) -> AsyncStream<DirectoryChangeSet>
    /// Resolves an alias file (`.withoutUI`; mounting only when `allowsMounting`).
    func resolveAlias(at url: URL, allowsMounting: Bool) async throws -> URL
    /// The destination of a symbolic link (`readlink`, POSIX form).
    func destinationOfSymbolicLink(at url: URL) async throws -> String
}

// MARK: - Archives

/// Archive formats (D-53: bsdtar and the own ZIP code).
public enum ArchiveFormat: String, Sendable, Hashable, Codable, CaseIterable {
    /// ZIP (`.zip`), read and written in-process.
    case zip
    /// 7-Zip (`.7z`).
    case sevenZip
    /// Uncompressed tar (`.tar`).
    case tar
    /// gzip-compressed tar (`.tar.gz`, `.tgz`).
    case tarGzip
    /// bzip2-compressed tar (`.tar.bz2`, `.tbz2`).
    case tarBzip2
    /// xz-compressed tar (`.tar.xz`, `.txz`).
    case tarXz
    /// Zstandard-compressed tar (`.tar.zst`), where the system bsdtar supports it.
    case tarZstandard
    /// A single gzip-compressed file (`.gz`).
    case gzip
    /// A single bzip2-compressed file (`.bz2`).
    case bzip2
    /// A single xz-compressed file (`.xz`).
    case xz
    /// RAR (`.rar`, read only).
    case rar
    /// ISO 9660 images (`.iso`, read only).
    case iso
    /// Microsoft Cabinet (`.cab`, read only).
    case cab

    /// The format implied by a file name, `nil` when the name is not an archive name.
    public init?(fileName: String) {
        let lower = fileName.lowercased()
        let table: [(String, ArchiveFormat)] = [
            (".tar.gz", .tarGzip), (".tgz", .tarGzip), (".tar.bz2", .tarBzip2), (".tbz2", .tarBzip2), (".tbz", .tarBzip2),
            (".tar.xz", .tarXz), (".txz", .tarXz), (".tar.zst", .tarZstandard), (".tzst", .tarZstandard), (".zip", .zip),
            (".7z", .sevenZip), (".tar", .tar), (".gz", .gzip), (".bz2", .bzip2), (".xz", .xz), (".rar", .rar),
            (".iso", .iso), (".cab", .cab),
        ]
        guard let match = table.first(where: { lower.hasSuffix($0.0) && lower.count > $0.0.count }) else { return nil }
        self = match.1
    }
}

/// A password for an encrypted archive. It is passed to tools only through standard input and
/// never appears in descriptions or logs.
public struct ArchivePassword: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible {
    /// The password in clear text; pass it to tools through standard input only.
    public let value: String

    /// Wraps a password.
    public init(_ value: String) { self.value = value }

    public var description: String { "••••" }
    public var debugDescription: String { "ArchivePassword(••••)" }
}

/// One entry of an archive (DEV-078, DEV-079).
public struct ArchiveEntry: Sendable, Hashable {
    /// The "/"-separated path inside the archive, without leading or trailing slash.
    public var path: String
    /// Whether the entry is a folder.
    public var isDirectory: Bool
    /// Whether the entry is a symbolic link.
    public var isSymbolicLink: Bool
    /// The target of a symbolic link entry, as stored.
    public var linkTarget: String?
    /// The uncompressed size, when listed.
    public var size: Int64?
    /// The compressed size, when the format lists it.
    public var compressedSize: Int64?
    /// The modification date, when listed.
    public var dateModified: Date?
    /// The POSIX permission bits, when listed.
    public var posixPermissions: UInt16?
    /// Whether the entry's data is encrypted.
    public var isEncrypted: Bool
    /// The compression method name (Stored, Deflate, …) or the libarchive filter name.
    public var compressionMethod: String?
    /// The CRC-32 of the uncompressed data, when the format lists it.
    public var crc32: UInt32?

    /// An entry; only the path is required.
    public init(
        path: String, isDirectory: Bool = false, isSymbolicLink: Bool = false, linkTarget: String? = nil, size: Int64? = nil,
        compressedSize: Int64? = nil, dateModified: Date? = nil, posixPermissions: UInt16? = nil, isEncrypted: Bool = false,
        compressionMethod: String? = nil, crc32: UInt32? = nil
    ) {
        self.path = path
        self.isDirectory = isDirectory
        self.isSymbolicLink = isSymbolicLink
        self.linkTarget = linkTarget
        self.size = size
        self.compressedSize = compressedSize
        self.dateModified = dateModified
        self.posixPermissions = posixPermissions
        self.isEncrypted = isEncrypted
        self.compressionMethod = compressionMethod
        self.crc32 = crc32
    }

    /// The last path component.
    public var name: String { path.split(separator: "/").last.map(String.init) ?? path }

    /// The path of the containing folder ("" for entries at the root).
    public var parentPath: String {
        let components = path.split(separator: "/")
        return components.dropLast().joined(separator: "/")
    }
}

/// The listing of an archive.
public struct ArchiveContents: Sendable, Hashable {
    /// The archive file.
    public var archiveURL: URL
    /// The archive format.
    public var format: ArchiveFormat
    /// Every entry in archive order.
    public var entries: [ArchiveEntry]
    /// Entry names are encrypted (7z/RAR header encryption): nothing can be listed without a password.
    public var hasEncryptedNames: Bool

    /// A listing.
    public init(archiveURL: URL, format: ArchiveFormat, entries: [ArchiveEntry], hasEncryptedNames: Bool = false) {
        self.archiveURL = archiveURL
        self.format = format
        self.entries = entries
        self.hasEncryptedNames = hasEncryptedNames
    }

    /// The declared uncompressed total (zip-bomb check, DEV-090), `nil` when a size is unknown.
    public var declaredUncompressedSize: Int64? {
        var total: Int64 = 0
        for entry in entries where !entry.isDirectory {
            guard let size = entry.size else { return nil }
            total = total.addingReportingOverflow(size).overflow ? Int64.max : total + size
        }
        return total
    }

    /// The compressed total of the entries that list one.
    public var compressedSize: Int64? {
        let sizes = entries.compactMap(\.compressedSize)
        return sizes.isEmpty ? nil : sizes.reduce(0, +)
    }
}

/// Read-only archive access (listing and entry streams), used by search (SRCH-017, SRCH-072).
public protocol ArchiveListing: Sendable {
    /// Lists every entry of an archive.
    func contents(of archive: URL, password: ArchivePassword?) async throws -> ArchiveContents
    /// Streams the uncompressed bytes of one entry; stops with an error beyond `maximumSize`.
    func entryData(_ entryPath: String, in archive: URL, password: ArchivePassword?, maximumSize: Int64?) -> AsyncThrowingStream<Data, any Error>
}

/// The stored form of a ZIP entry, for rewriting archives without recompression.
public struct ArchiveRawEntry: Sendable, Hashable {
    /// The listed entry.
    public var entry: ArchiveEntry
    /// The ZIP compression method number (0 stored, 8 deflate, 99 AES …).
    public var methodCode: UInt16
    /// The CRC-32 of the uncompressed data.
    public var crc32: UInt32
    /// The number of stored bytes.
    public var compressedSize: Int64
    /// The number of bytes after decompression.
    public var uncompressedSize: Int64
    /// The general-purpose flag bits of the local header.
    public var flags: UInt16

    /// A raw entry with the values of its local header.
    public init(entry: ArchiveEntry, methodCode: UInt16, crc32: UInt32, compressedSize: Int64, uncompressedSize: Int64, flags: UInt16) {
        self.entry = entry
        self.methodCode = methodCode
        self.crc32 = crc32
        self.compressedSize = compressedSize
        self.uncompressedSize = uncompressedSize
        self.flags = flags
    }
}

/// Options of an extraction (DEV-083, DEV-084, DEV-090).
public struct ArchiveExtractionOptions: Sendable, Hashable {
    /// The entries to extract (paths inside the archive); `nil` extracts everything.
    public var entries: [String]?
    /// The password of an encrypted archive.
    public var password: ArchivePassword?
    /// Copy this quarantine value (the archive's `com.apple.quarantine`) onto every extracted item.
    public var quarantineValue: Data?
    /// Replace existing items in the destination.
    public var replacesExistingItems: Bool

    /// Extraction options; the defaults extract everything and keep existing items.
    public init(entries: [String]? = nil, password: ArchivePassword? = nil, quarantineValue: Data? = nil, replacesExistingItems: Bool = false) {
        self.entries = entries
        self.password = password
        self.quarantineValue = quarantineValue
        self.replacesExistingItems = replacesExistingItems
    }
}

/// Progress of an archive operation (reported at most 10 times per second, DEV-092).
public struct ArchiveProgress: Sendable, Hashable {
    /// The bytes processed so far.
    public var completedBytes: Int64
    /// The total bytes, when known.
    public var totalBytes: Int64?
    /// The entries processed so far.
    public var completedEntries: Int
    /// The total number of entries, when known.
    public var totalEntries: Int?
    /// The path of the entry being processed.
    public var currentEntry: String?

    /// A progress snapshot.
    public init(completedBytes: Int64, totalBytes: Int64? = nil, completedEntries: Int, totalEntries: Int? = nil, currentEntry: String? = nil) {
        self.completedBytes = completedBytes
        self.totalBytes = totalBytes
        self.completedEntries = completedEntries
        self.totalEntries = totalEntries
        self.currentEntry = currentEntry
    }

    /// The completed fraction 0…1, `nil` when the total is unknown.
    public var fractionCompleted: Double? {
        guard let totalBytes, totalBytes > 0 else { return nil }
        return min(1, Double(completedBytes) / Double(totalBytes))
    }
}

/// The result of an extraction.
public struct ArchiveExtractionResult: Sendable, Hashable {
    /// The top-level items created in the destination.
    public var extractedItems: [URL]
    /// Entries that were skipped, with the reason (unsafe paths, DEV-090).
    public var skippedEntries: [SkippedEntry]

    /// An entry that was not extracted.
    public struct SkippedEntry: Sendable, Hashable {
        /// The entry path inside the archive.
        public var path: String
        /// Why the entry was skipped.
        public var reason: ExplorerError

        /// A skipped entry.
        public init(path: String, reason: ExplorerError) {
            self.path = path
            self.reason = reason
        }
    }

    /// An extraction result.
    public init(extractedItems: [URL], skippedEntries: [SkippedEntry] = []) {
        self.extractedItems = extractedItems
        self.skippedEntries = skippedEntries
    }
}

/// Full archive access for the extract and update jobs of ExplorerOperations (DEV-092).
public protocol ArchiveReading: ArchiveListing {
    /// The stored (compressed) bytes of a ZIP entry with its header data, for rewriting.
    func rawEntry(_ entryPath: String, in archive: URL) async throws -> (ArchiveRawEntry, AsyncThrowingStream<Data, any Error>)
    /// Extracts entries into `destination`; cancellation stops writing within 250 ms.
    func extract(
        _ archive: URL, to destination: URL, options: ArchiveExtractionOptions,
        progress: @escaping @Sendable (ArchiveProgress) -> Void
    ) async throws -> ArchiveExtractionResult
}

// MARK: - Processes

/// A request to run a command-line tool (08-devices §6.8.20): absolute tool path, argument
/// array (never a shell string), secrets only through standard input, per-call timeout.
public struct ProcessRequest: Sendable, Hashable, CustomStringConvertible {
    /// The absolute path of the tool ("/usr/bin/tar").
    public var executable: URL
    /// The argument array, passed to the tool without a shell.
    public var arguments: [String]
    /// Extra environment variables; `nil` inherits a minimal environment chosen by the runner.
    public var environment: [String: String]?
    /// The working directory of the tool; `nil` keeps the runner's default.
    public var currentDirectory: URL?
    /// Data written to standard input (passwords and other secrets).
    public var standardInput: Data?
    /// The time after which the process is terminated (`nil` = no timeout).
    public var timeout: Duration?
    /// The time between `terminate()` and SIGKILL when cancelling or timing out.
    public var terminationGracePeriod: Duration

    /// A request; the default timeout is 60 s with a 2 s grace period.
    public init(
        executable: URL, arguments: [String] = [], environment: [String: String]? = nil, currentDirectory: URL? = nil,
        standardInput: Data? = nil, timeout: Duration? = .seconds(60), terminationGracePeriod: Duration = .seconds(2)
    ) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.currentDirectory = currentDirectory
        self.standardInput = standardInput
        self.timeout = timeout
        self.terminationGracePeriod = terminationGracePeriod
    }

    /// Whether the tool path is absolute (required).
    public var hasAbsoluteExecutablePath: Bool { executable.isFileURL && executable.path.hasPrefix("/") }

    /// Throws ``ExplorerError`` (`unsupported`) when the request violates the runner rules.
    public func validate() throws(ExplorerError) {
        guard hasAbsoluteExecutablePath else {
            throw ExplorerError(.unsupported, url: executable, itemName: executable.lastPathComponent)
        }
    }

    /// The tool name and arguments; standard input is never included.
    public var description: String {
        ([executable.path] + arguments).joined(separator: " ") + (standardInput == nil ? "" : " <stdin>")
    }
}

/// The outcome of a finished process.
public struct ProcessResult: Sendable, Hashable {
    /// The exit status (or the signal number when terminated by a signal).
    public var exitStatus: Int32
    /// Everything the tool wrote to standard output.
    public var standardOutput: Data
    /// Everything the tool wrote to standard error.
    public var standardError: Data
    /// The process ended by a signal (timeout, cancellation, crash).
    public var wasTerminatedBySignal: Bool

    /// A result.
    public init(exitStatus: Int32, standardOutput: Data = Data(), standardError: Data = Data(), wasTerminatedBySignal: Bool = false) {
        self.exitStatus = exitStatus
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.wasTerminatedBySignal = wasTerminatedBySignal
    }

    /// Whether the process exited normally with status 0.
    public var succeeded: Bool { exitStatus == 0 && !wasTerminatedBySignal }

    /// Standard output decoded as UTF-8 (invalid sequences replaced).
    public var standardOutputText: String { String(decoding: standardOutput, as: UTF8.self) }

    /// Standard error decoded as UTF-8 (invalid sequences replaced).
    public var standardErrorText: String { String(decoding: standardError, as: UTF8.self) }

    /// Returns the result when the process succeeded, otherwise throws
    /// ``ExplorerError/Kind/processFailed(exitStatus:)`` naming `tool`.
    public func checked(tool: String) throws(ExplorerError) -> ProcessResult {
        guard succeeded else {
            throw ExplorerError(.processFailed(exitStatus: exitStatus), itemName: tool, domain: "de.macexplorer.Process",
                                code: Int(exitStatus), underlyingDescription: standardErrorText)
        }
        return self
    }
}

/// Streamed output of a running process.
public enum ProcessOutput: Sendable, Hashable {
    /// A chunk of standard output.
    case standardOutput(Data)
    /// A chunk of standard error.
    case standardError(Data)
    /// The last element: the exit status (output data already streamed).
    case exited(status: Int32, terminatedBySignal: Bool)
}

/// Runs command-line tools for the service packages (implemented by ExplorerSystem `ProcessRunner`).
///
/// Implementations run tools off the cooperative pool, enforce ``ProcessRequest/timeout``,
/// terminate on task cancellation (`terminate()`, then SIGKILL after the grace period) and map
/// failures to ``ExplorerError`` (`timeout`, `cancelled`, `processFailed`).
public protocol ProcessRunning: Sendable {
    /// Runs a tool to completion and collects its output.
    func run(_ request: ProcessRequest) async throws -> ProcessResult
    /// Runs a tool and streams its output as it arrives.
    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error>
}
