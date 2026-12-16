import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// The ledger of everything MacExplorer moved to the Trash (`trash-ledger.json`, plan §4.8,
/// DEV-095, DEV-098, DEV-099, DEVICES-G8): where each item came from, so Restore works even when
/// Finder's put-back data is missing, and the Original Location and Date Deleted columns can be
/// filled.
///
/// Records use volume-relative paths and volume UUIDs (mount points change); records of
/// disconnected volumes stay. The file is written atomically after every change; reads and
/// writes block, so callers on the main actor use the async accessors.
public final class TrashLedger: Sendable {
    /// The file format version.
    public static let formatVersion = 1

    private struct Document: Codable {
        var version: Int
        var records: [TrashRecord]
        /// The names of the volumes the records mention, by UUID ("The original location of “X”
        /// is on “KINGSTON”, which isn't connected.", DEV-099, DEVICES-G8).
        var volumeNames: [String: String]?
    }

    private struct State {
        var records: [TrashRecord] = []
        var volumeNames: [String: String] = [:]
        var isLoaded = false
        var generation = 0
    }

    /// The ledger file.
    public let fileURL: URL
    private let state = Mutex(State())
    private let writeLock = NSLock()
    private let queue = JobQueue(label: "trash-ledger")

    /// A ledger stored in `fileURL` (injectable: tests use a temporary folder).
    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// The ledger in the application support folder (`trash-ledger.json`).
    public convenience init(applicationSupportDirectory: URL) {
        self.init(fileURL: applicationSupportDirectory.appending(component: "trash-ledger.json"))
    }

    // MARK: Reading

    /// Every record. Blocking.
    public var records: [TrashRecord] {
        loadIfNeeded()
        return state.withLock { $0.records }
    }

    /// Every record, read off the caller's actor.
    public func allRecords() async -> [TrashRecord] {
        await queue.run { self.records }
    }

    /// The record of the item at `trashedPath` (volume-relative) in the Trash of `volumeUUID`.
    public func record(trashedPath: String, volumeUUID: String) -> TrashRecord? {
        let relative = TrashRecord(trashedPath: trashedPath, trashVolumeUUID: volumeUUID, originalPath: "", originalVolumeUUID: "", dateDeleted: Date()).trashedPath
        return records.last { $0.trashVolumeUUID == volumeUUID && $0.trashedPath == relative }
    }

    /// The record with `id`.
    public func record(id: UUID) -> TrashRecord? {
        records.first { $0.id == id }
    }

    /// The name of a volume that records mention, as it was when an item was trashed.
    public func volumeName(forUUID uuid: String) -> String? {
        loadIfNeeded()
        return state.withLock { $0.volumeNames[uuid] }
    }

    // MARK: Writing

    /// Appends records (one write for the whole batch), remembering the names of their volumes.
    public func add(_ newRecords: [TrashRecord], volumeNames: [String: String] = [:]) {
        guard !newRecords.isEmpty else { return }
        loadIfNeeded()
        state.withLock { state in
            state.records.append(contentsOf: newRecords)
            state.volumeNames.merge(volumeNames) { _, new in new }
            state.generation += 1
        }
        save()
    }

    /// Removes records (restored, emptied or deleted items).
    public func remove(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        loadIfNeeded()
        let changed = state.withLock { state -> Bool in
            let before = state.records.count
            state.records.removeAll { ids.contains($0.id) }
            guard state.records.count != before else { return false }
            // Names of volumes that no record mentions any more are forgotten.
            let mentioned = Set(state.records.flatMap { [$0.trashVolumeUUID, $0.originalVolumeUUID] })
            state.volumeNames = state.volumeNames.filter { mentioned.contains($0.key) }
            state.generation += 1
            return true
        }
        if changed { save() }
    }

    /// Removes the records for which `isGone` returns true (items that left the Trash). Records
    /// of volumes that are not mounted are kept (DEVICES-G8): `isGone` decides.
    @discardableResult
    public func prune(where isGone: (TrashRecord) -> Bool) -> [TrashRecord] {
        loadIfNeeded()
        let current = state.withLock { $0.records }
        let gone = current.filter(isGone)
        remove(ids: Set(gone.map(\.id)))
        return gone
    }

    /// Removes the records whose trashed item no longer exists on a mounted volume.
    @discardableResult
    public func pruneMissingItems(volumes: VolumeCapabilities) -> [TrashRecord] {
        var roots: [String: String?] = [:]
        return prune { record in
            let root: String? = roots[record.trashVolumeUUID] ?? {
                let resolved = volumes.rootPath(forUUID: record.trashVolumeUUID)
                roots[record.trashVolumeUUID] = .some(resolved)
                return resolved
            }()
            guard let root else { return false }
            var info = stat()
            return lstat(record.trashedAbsolutePath(volumeRoot: root), &info) != 0 && errno == ENOENT
        }
    }

    // MARK: Records for items

    /// A record for an item that was moved from `original` to `trashed` (absolute paths).
    static func makeRecord(
        original: URL, trashed: URL, originalVolume: VolumeCapability, trashVolume: VolumeCapability,
        date: Date, size: Int64?, isDirectory: Bool, fileID: UInt64?
    ) -> TrashRecord {
        TrashRecord(
            trashedAbsolutePath: Self.canonicalPath(trashed.path),
            trashVolumeRoot: trashVolume.rootPath,
            trashVolumeUUID: trashVolume.uuid ?? trashVolume.mountPoint,
            originalAbsolutePath: Self.canonicalPath(original.path),
            originalVolumeRoot: originalVolume.rootPath,
            originalVolumeUUID: originalVolume.uuid ?? originalVolume.mountPoint,
            dateDeleted: date,
            size: size,
            isDirectory: isDirectory,
            fileResourceIdentifier: fileID
        )
    }

    /// The path with symbolic links of its folders resolved (`/var` → `/private/var`), so the
    /// volume-relative form is stable.
    static func canonicalPath(_ path: String) -> String {
        let folder = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        guard let resolved = realpath(folder, nil) else { return path }
        defer { free(resolved) }
        return (String(cString: resolved) as NSString).appendingPathComponent(name) // posix-name: last component of a POSIX path
    }

    // MARK: Storage

    private func loadIfNeeded() {
        let loaded = state.withLock { $0.isLoaded }
        guard !loaded else { return }
        var records: [TrashRecord] = []
        var names: [String: String] = [:]
        if let data = try? Data(contentsOf: fileURL) {
            do {
                let document = try JSONDecoder.ledger.decode(Document.self, from: data)
                records = document.records
                names = document.volumeNames ?? [:]
            } catch {
                Log.stores.error("The trash ledger could not be read: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        }
        state.withLock { state in
            guard !state.isLoaded else { return }
            state.records = records + state.records
            state.volumeNames = names.merging(state.volumeNames) { _, new in new }
            state.isLoaded = true
        }
    }

    private func save() {
        writeLock.lock()
        defer { writeLock.unlock() }
        let (records, names) = state.withLock { ($0.records, $0.volumeNames) }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder.ledger.encode(Document(version: Self.formatVersion, records: records, volumeNames: names.isEmpty ? nil : names))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Log.stores.error("The trash ledger could not be written: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }
}

extension JSONEncoder {
    static var ledger: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

extension JSONDecoder {
    static var ledger: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
