import Darwin
import ExplorerCore
import Foundation

/// Moves items to the Trash of their volume and records each one in the Trash ledger
/// (DEV-095). Records are written in batches (every 64 items and when the job ends), so a large
/// trash job writes the ledger a few times, not once per item. Confined to the job's queue.
final class TrashMover {
    let runtime: JobRuntime
    private var pending: [TrashRecord] = []
    private var pendingNames: [String: String] = [:]
    /// The records written so far by this mover.
    private(set) var recorded: [TrashRecord] = []

    static let batchSize = 64

    init(runtime: JobRuntime) {
        self.runtime = runtime
    }

    deinit { flush() }

    /// Moves `url` to the Trash and records it; `recordingOriginal` is the location recorded as
    /// the original (a replaced original moved through a holder folder, OPS-G007). Returns the
    /// item's URL in the Trash.
    @discardableResult
    func moveToTrash(_ url: URL, recordingOriginal: URL? = nil) throws -> URL {
        let services = runtime.services
        try services.hooks?.check(.trash, path: url.path)
        let original = recordingOriginal ?? url
        let info = try runtime.posix.status(path: url.path)
        let originalVolume = try services.volumes.capability(for: original.deletingLastPathComponent())
        let size = info.map { Self.size(of: url, status: $0) } ?? nil
        let trashed = try services.trash.moveToTrash(url)
        let trashVolume = (try? services.volumes.capability(for: trashed.deletingLastPathComponent())) ?? originalVolume
        let fileID: UInt64? = trashVolume.supportsPersistentIDs ? (try? runtime.posix.status(path: trashed.path))?.map { UInt64($0.st_ino) } : nil
        let record = TrashLedger.makeRecord(
            original: original, trashed: trashed, originalVolume: originalVolume, trashVolume: trashVolume,
            date: services.now(), size: size, isDirectory: info?.isDirectory ?? false, fileID: fileID
        )
        pending.append(record)
        pendingNames[record.trashVolumeUUID] = trashVolume.name
        pendingNames[record.originalVolumeUUID] = originalVolume.name
        var entry = JournalEntry(.trashed)
        entry.item = original.path
        entry.trashedPath = trashed.path
        runtime.journal?.append(entry)
        if pending.count >= Self.batchSize { flush() }
        return trashed
    }

    /// Writes the pending ledger records.
    func flush() {
        guard !pending.isEmpty else { return }
        runtime.services.ledger.add(pending, volumeNames: pendingNames)
        recorded.append(contentsOf: pending)
        pending.removeAll()
        pendingNames.removeAll()
    }

    /// The size recorded at deletion: files directly, folders summed (bounded, like the Recycle
    /// Bin's size column).
    static func size(of url: URL, status: stat) -> Int64? {
        guard status.isDirectory else { return Int64(status.st_size) }
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [], errorHandler: { _, _ in true }) else {
            return nil
        }
        var total: Int64 = 0
        var visited = 0
        for case let item as URL in enumerator {
            visited += 1
            if visited > 100_000 { return nil }
            let values = try? item.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true { total += Int64(values?.fileSize ?? 0) }
        }
        return total
    }
}
