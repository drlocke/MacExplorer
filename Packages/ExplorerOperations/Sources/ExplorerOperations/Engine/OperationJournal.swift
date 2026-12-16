import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// How a journaled job ended (`end{status}`, OPS-G009).
public enum JournalEndStatus: String, Codable, Hashable, Sendable {
    /// Finished normally (the journal is deleted).
    case completed
    /// Cancelled by the user; a copy stays resumable (OPS-G012).
    case cancelled
    /// Stopped after a device disconnected; the partial copy is kept (OPS-G032).
    case stopped
    /// Ended by a failure that stopped the job.
    case failed
}

/// A volume and path in a journal header.
public struct JournalLocation: Codable, Hashable, Sendable {
    public var path: String
    public var volumeUUID: String?
    /// The volume's root path when the journal was written (volumes can remount elsewhere).
    public var volumeRoot: String?

    public init(path: String, volumeUUID: String? = nil, volumeRoot: String? = nil) {
        self.path = path
        self.volumeUUID = volumeUUID
        self.volumeRoot = volumeRoot
    }
}

/// The header record of a journal.
public struct JournalHeader: Codable, Hashable, Sendable {
    public var operationID: UUID
    public var kind: FileOperationKind
    public var createdAt: Date
    public var appVersion: String
    public var host: String
    public var destination: JournalLocation?
    public var sources: [JournalLocation]
    /// Display names for the recovery sheet ("from “Downloads” to “Backup”").
    public var sourceName: String?
    public var destinationName: String?
    /// The number of top-level items of the job.
    public var itemCount: Int

    public init(
        operationID: UUID, kind: FileOperationKind, createdAt: Date, appVersion: String = JournalHeader.currentAppVersion,
        host: String = JournalHeader.currentHost, destination: JournalLocation?, sources: [JournalLocation],
        sourceName: String? = nil, destinationName: String? = nil, itemCount: Int
    ) {
        self.operationID = operationID
        self.kind = kind
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.host = host
        self.destination = destination
        self.sources = sources
        self.sourceName = sourceName
        self.destinationName = destinationName
        self.itemCount = itemCount
    }

    /// The running app's version.
    public static var currentAppVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// The host that wrote the journal (another Mac may write into the same SMB folder, OPS-G010).
    public static var currentHost: String {
        var buffer = [CChar](repeating: 0, count: 256)
        guard gethostname(&buffer, buffer.count) == 0 else { return "" }
        return stringFromCBuffer(buffer)
    }
}

/// One line of a journal (JSON Lines, OPS-G009).
public struct JournalEntry: Codable, Hashable, Sendable {
    /// The record types.
    public enum Kind: String, Codable, Hashable, Sendable {
        case header
        /// A temp item was created: `folder`, `tempName`, `devIno`, `item` (the source), `relPath`.
        case begin
        /// A 0-byte placeholder claims a final name (OPS-G006): `folder`, `name`, `devIno`.
        case placeholder
        /// An item was published under its final name: `folder`, `name`, `devIno`, `size`,
        /// `mtimeNs`, `item`, `sourceSize`, `sourceMtimeNs`, `sourceDevIno`, `relPath`.
        case committed
        /// A replaced original was renamed to a backup name (OPS-G007): `folder`, `name`
        /// (final), `backupName`.
        case backup
        /// A replaced original now lives under the temp name after `RENAME_SWAP`.
        case swap
        /// The copies up to here are durable (OPS-G008): `count`.
        case batchDurable
        /// The source of a moved item was deleted: `item`.
        case sourceDeleted
        /// An item was moved by renaming it within its volume: `item` (the source path),
        /// `folder`, `name`, `devIno`, `count` (the files it holds).
        case moved
        /// An item was skipped: `item`, `reason`.
        case skipped
        /// A folder was created under its final name: `folder`, `name`, `devIno`.
        case folderCreated
        /// Phase 1 of a two-phase rename: `folder`, `name` (original), `tempName` (OPS-091).
        case renameStaged
        /// Phase 2 of a two-phase rename: `folder`, `tempName`, `finalName`.
        case renamed
        /// An item went to the Trash: `item`, `trashedPath`.
        case trashed
        /// An item was deleted permanently: `item`.
        case deleted
        case end
    }

    public var type: Kind
    public var header: JournalHeader?
    public var item: String?
    public var relPath: String?
    public var folder: String?
    public var tempName: String?
    public var name: String?
    public var finalName: String?
    public var backupName: String?
    public var devIno: FileIdentity?
    public var size: Int64?
    public var mtimeNs: Int64?
    public var sourceSize: Int64?
    public var sourceMtimeNs: Int64?
    public var sourceDevIno: FileIdentity?
    public var count: Int?
    public var reason: String?
    public var trashedPath: String?
    public var status: JournalEndStatus?

    public init(_ type: Kind) {
        self.type = type
    }
}

/// The append-only journal of one running job (OPS-G009). Appends are cheap `write(2)` calls
/// (a killed process loses nothing that reached the kernel); ``barrier()`` issues
/// `F_BARRIERFSYNC` and ``makeDurable()`` `F_FULLFSYNC` at the durability points of OPS-G008.
public final class OperationJournal: Sendable {
    /// The operation.
    public let operationID: UUID
    /// The journal file.
    public let url: URL
    private let descriptor: Mutex<Int32>
    private let encoder: JSONEncoder

    init(operationID: UUID, url: URL, descriptor: Int32) {
        self.operationID = operationID
        self.url = url
        self.descriptor = Mutex(descriptor)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        self.encoder = encoder
    }

    deinit {
        descriptor.withLock { fd in
            if fd >= 0 { close(fd) }
        }
    }

    /// Appends one record.
    public func append(_ entry: JournalEntry) {
        guard var data = try? encoder.encode(entry) else { return }
        data.append(0x0A)
        descriptor.withLock { fd in
            guard fd >= 0 else { return }
            data.withUnsafeBytes { buffer in
                var offset = 0
                while offset < buffer.count {
                    let written = write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                    if written < 0 {
                        if errno == EINTR { continue }
                        Log.ops.error("Journal write failed: errno \(errno, privacy: .public)")
                        return
                    }
                    offset += written
                }
            }
        }
    }

    /// `F_BARRIERFSYNC` on the journal (after records that later steps depend on).
    public func barrier() {
        descriptor.withLock { fd in
            if fd >= 0, fcntl(fd, F_BARRIERFSYNC) != 0 { _ = fsync(fd) }
        }
    }

    /// `F_FULLFSYNC` on the journal (after commit and batch records).
    public func makeDurable() {
        descriptor.withLock { fd in
            if fd >= 0, fcntl(fd, F_FULLFSYNC) != 0 { _ = fsync(fd) }
        }
    }

    /// Writes the end record. A completed job's journal is deleted; other statuses keep it for
    /// recovery and resume.
    public func finish(_ status: JournalEndStatus) {
        var entry = JournalEntry(.end)
        entry.status = status
        append(entry)
        makeDurable()
        descriptor.withLock { fd in
            if fd >= 0 { close(fd) }
            fd = -1
        }
        if status == .completed { unlink(url.path) }
    }

    /// Deletes the journal without an end record (the job left nothing to recover).
    public func discard() {
        descriptor.withLock { fd in
            if fd >= 0 { close(fd) }
            fd = -1
        }
        unlink(url.path)
    }
}

/// A journal read back from disk.
public struct ParsedJournal: Hashable, Sendable {
    public var url: URL
    public var header: JournalHeader
    public var entries: [JournalEntry]
    /// When the file was last written.
    public var modificationDate: Date

    /// The end status, `nil` when the job was interrupted.
    public var endStatus: JournalEndStatus? { entries.last { $0.type == .end }?.status }

    /// Records of one type.
    public func entries(_ type: JournalEntry.Kind) -> [JournalEntry] { entries.filter { $0.type == type } }
}

/// The folder of the operation journals (`~/Library/Application Support/MacExplorer/Operations`,
/// injectable for tests).
public final class OperationJournalStore: Sendable {
    /// The folder holding `<operation-uuid>.journal` files.
    public let directory: URL
    /// Journals older than this are offered for deletion (OPS-G009).
    public static let maximumAge: TimeInterval = 30 * 24 * 3600

    public init(directory: URL) {
        self.directory = directory
    }

    /// The store in the application support folder.
    public convenience init(applicationSupportDirectory: URL) {
        self.init(directory: applicationSupportDirectory.appending(component: "Operations", directoryHint: .isDirectory))
    }

    /// Creates the journal of a job and writes its header.
    public func create(_ header: JournalHeader) throws(ExplorerError) -> OperationJournal {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw ExplorerError(error, url: directory)
        }
        let url = journalURL(for: header.operationID)
        let fd = open(url.path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw ExplorerError.posix(errno, url: url) }
        let journal = OperationJournal(operationID: header.operationID, url: url, descriptor: fd)
        var entry = JournalEntry(.header)
        entry.header = header
        journal.append(entry)
        journal.barrier()
        return journal
    }

    /// The file of an operation's journal.
    public func journalURL(for operationID: UUID) -> URL {
        directory.appending(component: "\(operationID.uuidString).journal") // posix-name: generated file name
    }

    /// Every journal file.
    public func journalURLs() -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasSuffix(".journal") }.sorted().map { directory.appending(component: $0) } // posix-name: readdir names
    }

    /// Reads a journal; `nil` when it has no readable header.
    public func read(_ url: URL) -> ParsedJournal? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var entries: [JournalEntry] = []
        for line in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            // A torn last line (the process died while writing it) is ignored.
            if let entry = try? decoder.decode(JournalEntry.self, from: Data(line)) { entries.append(entry) }
        }
        guard let header = entries.first(where: { $0.type == .header })?.header else { return nil }
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? header.createdAt
        return ParsedJournal(url: url, header: header, entries: entries, modificationDate: date)
    }

    /// Reads the journal of an operation.
    public func journal(for operationID: UUID) -> ParsedJournal? {
        read(journalURL(for: operationID))
    }

    /// Deletes an operation's journal.
    public func remove(_ operationID: UUID) {
        unlink(journalURL(for: operationID).path)
    }
}
