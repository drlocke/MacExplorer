import Darwin
import ExplorerCore
import Foundation

/// A choice of the "Interrupted Operations" sheet (OPS-G010).
public enum RecoveryAction: String, Hashable, Sendable, CaseIterable {
    /// Moves: delete the sources of committed copies after re-checking size and date.
    case finishMove
    /// Moves: delete the committed copies whose sources still exist.
    case undoMove
    /// Keep the journal and ask again at the next launch.
    case decideLater
    /// Copies: copy what is missing (OPS-G012).
    case resumeCopy
    /// Copies: keep what was copied and forget the operation.
    case keepPartialCopy
    /// Copies: move the partial copy to the Trash.
    case deletePartialCopy
    /// Trash, delete and rename reports: show the items.
    case show
    /// Trash, delete and rename reports: dismiss.
    case ok
    /// Journals older than 30 days: forget them (OPS-G009).
    case discard

    /// The button title.
    public var title: String {
        switch self {
        case .finishMove: loc("ops.recovery.button.finishMove")
        case .undoMove: loc("ops.recovery.button.undoMove")
        case .decideLater: loc("ops.recovery.button.decideLater")
        case .resumeCopy: loc("ops.recovery.button.resumeCopy")
        case .keepPartialCopy: loc("ops.recovery.button.keepPartialCopy")
        case .deletePartialCopy: loc("ops.recovery.button.deletePartialCopy")
        case .show: loc("ops.recovery.button.show")
        case .ok: loc("ops.button.ok")
        case .discard: loc("ops.recovery.button.discard")
        }
    }
}

/// One journaled operation that did not end cleanly (OPS-G010) or that can be resumed
/// (OPS-G012).
public struct InterruptedOperation: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: FileOperationKind
    public var createdAt: Date
    public var sourceName: String?
    public var destinationName: String?
    /// The files the job set out to transfer.
    public var itemCount: Int
    /// Copies published under their final names.
    public var committedCount: Int
    /// Sources of a move that were deleted.
    public var sourcesDeletedCount: Int
    /// Items moved to the Trash or deleted.
    public var removedCount: Int
    /// How the job ended, `nil` when it was interrupted.
    public var endStatus: JournalEndStatus?
    /// The journal waits for this volume to mount again.
    public var waitingForVolumeName: String?
    /// The journal is older than 30 days (offered for deletion).
    public var isExpired: Bool
    /// The top-level items the operation created or touched (for Show).
    public var items: [URL]

    /// The sheet's buttons for this operation, the default first.
    public var actions: [RecoveryAction] {
        if waitingForVolumeName != nil { return [.decideLater] }
        var actions: [RecoveryAction]
        switch kind {
        case .move, .newFolderWithSelection, .restoreFromTrash: actions = [.finishMove, .undoMove, .decideLater]
        case .copy, .duplicate: actions = [.resumeCopy, .keepPartialCopy, .deletePartialCopy]
        default: actions = [.show, .ok]
        }
        if isExpired { actions.append(.discard) }
        return actions
    }

    /// "Moving 120 items from “Downloads” to “Backup”: 80 moved, 40 still in “Downloads”."
    public var summaryLine: String {
        let headline = kind.headline(itemCount: itemCount, sourceName: sourceName, destinationName: destinationName)
        if let volume = waitingForVolumeName { return headline + ": " + loc("ops.recovery.waitingForVolume \(volume)") } // lint:allow summary line "headline: status" like the other cases
        let status: String
        switch kind {
        case .move, .newFolderWithSelection, .restoreFromTrash:
            status = loc("ops.recovery.status.move \(Int64(sourcesDeletedCount)) \(Int64(max(itemCount - sourcesDeletedCount, 0))) \(sourceName ?? "")")
        case .copy, .duplicate:
            status = loc("ops.recovery.status.copy \(Int64(committedCount)) \(Int64(itemCount))")
        default:
            status = loc("ops.recovery.status.stoppedAfter \(Int64(removedCount))")
        }
        return headline + ": " + status
    }
}

/// The result of scanning the journals at launch.
public struct RecoveryReport: Hashable, Sendable {
    /// Operations for the "Interrupted Operations" sheet.
    public var interrupted: [InterruptedOperation]
    /// Cancelled or stopped copies that can be resumed (a cancelled row's [Resume], the
    /// partial-copy badge).
    public var resumable: [InterruptedOperation]
    /// Temps, placeholders and backups removed silently.
    public var removedLeftovers: Int
    /// Rename batches that were finished automatically.
    public var finishedRenameBatches: Int
    /// Journals of operations a crash ended (no end status) that had skipped or failed items:
    /// the File Operations window rebuilds their end-of-operation summaries from them
    /// (OPS-G034, `FileOperationDialogs.showRecoveredSummaries(_:)`).
    public var unfinishedSummaries: [ParsedJournal] = []

    /// The sheet title "Interrupted Operations".
    public static var title: String { loc("ops.recovery.title") }

    /// "MacExplorer quit while 2 file operations were running."
    public var message: String { loc("ops.recovery.message \(interrupted.count)") }
}

/// Recovery of interrupted operations at relaunch (OPS-G010) and resume of interrupted copies
/// (OPS-G012). Removes silently only what cannot hold user data and is listed in a journal:
/// temps whose inode matches, 0-byte placeholders, and backups per OPS-G007. Temp cleanup never
/// deletes by name pattern alone (another Mac may write into the same SMB folder).
public final class OperationRecovery: Sendable {
    public let services: OperationServices
    private let queue = JobQueue(label: "recovery")

    public init(services: OperationServices) {
        self.services = services
    }

    // MARK: Scanning

    /// Processes every journal: silent cleanup, finishing interrupted rename batches, and the
    /// report of what needs a decision.
    public func scan() async -> RecoveryReport {
        await queue.run { self.scanBlocking(onlyVolumeUUID: nil) }
    }

    /// Processes the journals that waited for the volume `uuid` (after `didMountNotification`).
    public func volumeDidMount(uuid: String) async -> RecoveryReport {
        await queue.run { self.scanBlocking(onlyVolumeUUID: uuid) }
    }

    func scanBlocking(onlyVolumeUUID: String?) -> RecoveryReport {
        var report = RecoveryReport(interrupted: [], resumable: [], removedLeftovers: 0, finishedRenameBatches: 0)
        let posix = services.posix
        for url in services.journals.journalURLs() {
            guard let journal = services.journals.read(url) else { continue }
            if let onlyVolumeUUID, !journal.touchesVolume(onlyVolumeUUID) { continue }
            let expired = services.now().timeIntervalSince(journal.modificationDate) > OperationJournalStore.maximumAge
            if let missing = missingVolume(of: journal) {
                var operation = describe(journal, expired: expired)
                operation.waitingForVolumeName = missing
                if journal.endStatus == nil { report.interrupted.append(operation) }
                continue
            }
            let mapped = remapped(journal)
            // The summary of skipped items was never shown when the app crashed (OPS-G034); the
            // parsed journal keeps the records even when the file is removed below.
            if mapped.endStatus == nil, !mapped.entries(.skipped).isEmpty { report.unfinishedSummaries.append(mapped) }
            switch mapped.endStatus {
            case .completed:
                services.journals.remove(mapped.header.operationID)
            case .cancelled, .stopped:
                if mapped.header.kind == .copy || mapped.header.kind == .duplicate {
                    report.removedLeftovers += Self.removeLeftovers(of: mapped, posix: posix, temporaryNames: services.temporaryNames, trash: services.trash)
                    report.resumable.append(describe(mapped, expired: expired))
                    if expired { services.journals.remove(mapped.header.operationID) }
                } else {
                    report.removedLeftovers += Self.removeLeftovers(of: mapped, posix: posix, temporaryNames: services.temporaryNames, trash: services.trash)
                    services.journals.remove(mapped.header.operationID)
                }
            case .failed, nil:
                report.removedLeftovers += Self.removeLeftovers(of: mapped, posix: posix, temporaryNames: services.temporaryNames, trash: services.trash)
                if mapped.header.kind == .rename || mapped.header.kind == .batchRename {
                    finishRenameBatch(mapped)
                    report.finishedRenameBatches += 1
                    services.journals.remove(mapped.header.operationID)
                    continue
                }
                let operation = describe(mapped, expired: expired)
                if operation.committedCount == 0, operation.removedCount == 0, operation.sourcesDeletedCount == 0,
                   mapped.entries(.folderCreated).isEmpty, mapped.entries(.moved).isEmpty {
                    // Nothing happened that needs a decision.
                    services.journals.remove(mapped.header.operationID)
                    continue
                }
                report.interrupted.append(operation)
            }
        }
        return report
    }

    // MARK: Actions

    /// Carries out a choice of the sheet. `.resumeCopy` returns the job that resumes the copy
    /// (submit it to the engine); other actions return `nil`.
    @discardableResult
    public func perform(_ action: RecoveryAction, on operationID: UUID) async throws -> TransferJob? {
        let services = services
        return try await queue.run { () throws -> TransferJob? in
            guard let raw = services.journals.journal(for: operationID) else { throw ExplorerError(.notFound) }
            let journal = self.remapped(raw)
            switch action {
            case .finishMove:
                self.finishMove(journal)
                services.journals.remove(operationID)
            case .undoMove:
                self.undoMove(journal)
                services.journals.remove(operationID)
            case .decideLater, .show:
                break
            case .resumeCopy:
                return self.resumeJob(for: journal)
            case .keepPartialCopy:
                self.removePartialCopyMarkers(journal)
                services.journals.remove(operationID)
            case .deletePartialCopy:
                self.deletePartialCopy(journal)
                services.journals.remove(operationID)
            case .ok, .discard:
                services.journals.remove(operationID)
            }
            return nil
        }
    }

    /// The job that resumes a copy (OPS-G012): the same sources and destination; committed
    /// items that still match the journal are skipped, the rest restarts from byte 0.
    public func resumeJob(for operationID: UUID) -> TransferJob? {
        services.journals.journal(for: operationID).map { resumeJob(for: remapped($0)) } ?? nil
    }

    private func resumeJob(for journal: ParsedJournal) -> TransferJob? {
        guard let destination = journal.header.destination else { return nil }
        let sources = journal.header.sources.map { URL(fileURLWithPath: $0.path) }
        var options = TransferJob.Options()
        options.resumedOperationID = journal.header.operationID
        options.skipsWarnings = true
        return TransferJob(mode: .copy, sources: sources, destination: URL(fileURLWithPath: destination.path, isDirectory: true),
                           services: services, options: options)
    }

    /// The operation ID recorded on a partial copy's top-level folder, if any (the "Partial
    /// copy" badge and the Resume Copy command, OPS-G012).
    public static func partialCopyOperationID(of folder: URL) -> UUID? {
        var buffer = [UInt8](repeating: 0, count: 64)
        let size = getxattr(folder.path, TransferWorker.partialCopyAttribute, &buffer, buffer.count, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return nil }
        return UUID(uuidString: String(decoding: buffer.prefix(size), as: UTF8.self))
    }

    /// The badge text of a partial copy: "Partial copy" / "Partial copy (Finder)".
    public static func partialCopyBadge(isFinderCopy: Bool) -> String {
        isFinderCopy ? loc("ops.partialCopy.finder") : loc("ops.partialCopy")
    }

    // MARK: Silent cleanup

    /// Removes the temps, placeholders and backups a journal lists (OPS-G010, OPS-G007).
    /// Returns the number of removed items.
    ///
    /// The order matters: own 0-byte placeholders go first (a crash between claiming the final
    /// name and publishing leaves one), so a backup whose final name is free again is renamed
    /// back instead of being trashed; then backups, swapped originals and temps.
    @discardableResult
    static func removeLeftovers(of journal: ParsedJournal, posix: EnginePOSIX, temporaryNames: TemporaryNameRegistry, trash: (any TrashProviding)? = nil) -> Int {
        var removed = 0
        let committed = Set(journal.entries(.committed).compactMap(\.devIno))
        let swappedTemps = Set(journal.entries(.swap).compactMap { entry -> String? in
            guard let folder = entry.folder, let temp = entry.tempName else { return nil }
            return (folder as NSString).appendingPathComponent(temp) // posix-name: journal record
        })
        // 1. Own placeholders (OPS-G006): only 0-byte files or empty folders with the journaled inode.
        for entry in journal.entries(.placeholder) {
            guard let folder = entry.folder, let name = entry.name else { continue }
            let path = (folder as NSString).appendingPathComponent(name) // posix-name: journal record
            var info = stat()
            guard lstat(path, &info) == 0, !info.isDirectory || isEmptyDirectory(path) else { continue }
            guard info.isDirectory || info.st_size == 0 else { continue }
            if let identity = entry.devIno, !Self.isSameItem(info, identity), isPersistentIdentity(folder) { continue }
            if info.isDirectory ? rmdir(path) == 0 : unlink(path) == 0 { removed += 1 }
        }
        // 2. Backups (OPS-G007): final missing → rename back; final present → Trash (or delete).
        // A backup inside a holder folder (on its way to the Trash) takes the holder with it.
        for entry in journal.entries(.backup) {
            guard let folder = entry.folder, let name = entry.name, let backup = entry.backupName else { continue }
            let finalPath = (folder as NSString).appendingPathComponent(name) // posix-name: journal record
            let backupPath = (folder as NSString).appendingPathComponent(backup) // posix-name: journal record
            let holderPath = backup.contains("/") ? (backupPath as NSString).deletingLastPathComponent : nil
            defer { if let holderPath { _ = rmdir(holderPath) } }
            var info = stat()
            guard lstat(backupPath, &info) == 0 else { continue }
            if lstat(finalPath, &info) != 0 {
                if rename(backupPath, finalPath) == 0 { removed += 1 }
            } else if let trash, (try? trash.moveToTrash(URL(fileURLWithPath: backupPath))) != nil {
                removed += 1
            } else if removeItem(atPath: backupPath) {
                removed += 1
            }
        }
        // 3. After a completed swap the temp name holds the replaced original: to the Trash.
        for path in swappedTemps {
            var info = stat()
            guard lstat(path, &info) == 0 else { continue }
            if let trash, (try? trash.moveToTrash(URL(fileURLWithPath: path))) != nil {
                removed += 1
            } else if removeItem(atPath: path) {
                removed += 1
            }
        }
        // 4. Temps whose inode matches (never by name pattern alone).
        for entry in journal.entries(.begin) {
            guard let folder = entry.folder, let temp = entry.tempName else { continue }
            let path = (folder as NSString).appendingPathComponent(temp) // posix-name: journal record
            temporaryNames.unregister(temp, inFolder: folder)
            if swappedTemps.contains(path) { continue }
            var info = stat()
            guard lstat(path, &info) == 0 else { continue }
            if let identity = entry.devIno, !Self.isSameItem(info, identity), isPersistentIdentity(folder) { continue }
            if let identity = entry.devIno, committed.contains(where: { $0.inode == identity.inode }), Self.isSameItem(info, identity) { continue }
            if removeItem(atPath: path) { removed += 1 }
        }
        return removed
    }

    /// Whether the item found now is the journaled one. Only the inode is compared: the device
    /// number changes when a volume is mounted again (the volume itself is matched by UUID).
    static func isSameItem(_ info: stat, _ identity: FileIdentity) -> Bool {
        UInt64(info.st_ino) == identity.inode
    }

    /// Whether the item found now at a commit record's path is the copy the record describes
    /// (OPS-G009). The path is the record's folder and name, re-based onto the volume's current
    /// mount point (matched by `volumeUUIDString`). On volumes with persistent file IDs the size
    /// and the inode must match; FAT and exFAT synthesize inode numbers, so there the identity
    /// falls back to the relative path, the size and the modification time.
    static func matchesCommitted(_ info: stat, _ entry: JournalEntry, persistentIDs: Bool) -> Bool {
        if let size = entry.size, Int64(info.st_size) != size { return false }
        if persistentIDs {
            guard let identity = entry.devIno else { return true }
            return isSameItem(info, identity)
        }
        guard let recorded = entry.mtimeNs else { return entry.size != nil }
        return info.modificationNanoseconds == recorded
    }

    /// Whether the volume of `folder` keeps file IDs across remounts (`false` on FAT and exFAT).
    static func isPersistentIdentity(_ folder: String) -> Bool {
        var url = URL(fileURLWithPath: folder)
        defer { url.removeAllCachedResourceValues() }
        return (try? url.resourceValues(forKeys: [.volumeSupportsPersistentIDsKey]))?.volumeSupportsPersistentIDs ?? true
    }

    private static func isEmptyDirectory(_ path: String) -> Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? ["x"]).isEmpty
    }

    private static func removeItem(atPath path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        if info.isUserImmutable { _ = lchflags(path, info.st_flags & ~UInt32(UF_IMMUTABLE)) }
        return (try? FileManager.default.removeItem(atPath: path)) != nil
    }

    // MARK: Moves

    private func finishMove(_ journal: ParsedJournal) {
        let deleted = Set(journal.entries(.sourceDeleted).compactMap(\.item))
        var folders: Set<String> = []
        for entry in journal.entries(.committed) {
            guard let source = entry.item, !deleted.contains(source), let folder = entry.folder, let name = entry.name else { continue }
            let destination = (folder as NSString).appendingPathComponent(name) // posix-name: journal record
            var sourceInfo = stat()
            var destinationInfo = stat()
            guard lstat(source, &sourceInfo) == 0, lstat(destination, &destinationInfo) == 0 else { continue }
            // Keep both where the source changed after it was copied, or where the copy is not
            // the journaled one any more.
            guard Int64(sourceInfo.st_size) == entry.sourceSize, sourceInfo.modificationNanoseconds == entry.sourceMtimeNs,
                  Self.matchesCommitted(destinationInfo, entry, persistentIDs: Self.isPersistentIdentity(folder)) else { continue }
            if unlink(source) == 0 { folders.insert((source as NSString).deletingLastPathComponent) }
        }
        removeEmptyFolders(folders, stoppingAt: Set(journal.header.sources.map { ($0.path as NSString).deletingLastPathComponent }))
    }

    private func undoMove(_ journal: ParsedJournal) {
        // Items moved by renaming go back by renaming, when their old place is free.
        for entry in journal.entries(.moved).reversed() {
            guard let source = entry.item, let folder = entry.folder, let name = entry.name else { continue }
            let destination = (folder as NSString).appendingPathComponent(name) // posix-name: journal record
            var info = stat()
            guard lstat(destination, &info) == 0, entry.devIno.map({ Self.isSameItem(info, $0) }) ?? true else { continue }
            guard lstat(source, &info) != 0 else { continue }
            try? FileManager.default.createDirectory(atPath: (source as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            if renameatx_np(AT_FDCWD, destination, AT_FDCWD, source, UInt32(RENAME_EXCL)) != 0, errno == ENOTSUP {
                _ = rename(destination, source)
            }
        }
        let deleted = Set(journal.entries(.sourceDeleted).compactMap(\.item))
        var folders: Set<String> = []
        for entry in journal.entries(.committed) {
            guard let source = entry.item, !deleted.contains(source), let folder = entry.folder, let name = entry.name else { continue }
            let destination = (folder as NSString).appendingPathComponent(name) // posix-name: journal record
            var sourceInfo = stat()
            var destinationInfo = stat()
            // Only copies whose sources still exist and that still match the journal go.
            guard lstat(source, &sourceInfo) == 0, lstat(destination, &destinationInfo) == 0,
                  Self.matchesCommitted(destinationInfo, entry, persistentIDs: Self.isPersistentIdentity(folder)) else { continue }
            if unlink(destination) == 0 { folders.insert(folder) }
        }
        let created = journal.entries(.folderCreated).compactMap { entry -> String? in
            guard let folder = entry.folder, let name = entry.name else { return nil }
            return (folder as NSString).appendingPathComponent(name) // posix-name: journal record
        }
        folders.formUnion(created)
        removeEmptyFolders(folders, stoppingAt: Set([journal.header.destination?.path].compactMap { $0 }))
    }

    // MARK: Copies

    private func removePartialCopyMarkers(_ journal: ParsedJournal) {
        for path in topLevelCreatedFolders(journal) {
            _ = removexattr(path, TransferWorker.partialCopyAttribute, XATTR_NOFOLLOW)
            Self.clearBusyMarker(atPath: path)
        }
    }

    /// Clears Finder's "object is busy" flag that the interrupted copy left on a top-level
    /// folder (OPS-G013).
    static func clearBusyMarker(atPath path: String) {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return }
        defer { close(fd) }
        var info = [UInt8](repeating: 0, count: 32)
        guard fgetxattr(fd, "com.apple.FinderInfo", &info, 32, 0, 0) == 32 else { return }
        let flags = (UInt16(info[24]) << 8 | UInt16(info[25])) & ~FinderInfoFlags.objectIsBusy
        info[24] = UInt8(flags >> 8)
        info[25] = UInt8(flags & 0xFF)
        if info.allSatisfy({ $0 == 0 }) {
            _ = fremovexattr(fd, "com.apple.FinderInfo", 0)
        } else {
            _ = fsetxattr(fd, "com.apple.FinderInfo", info, 32, 0, 0)
        }
    }

    private func deletePartialCopy(_ journal: ParsedJournal) {
        let trash = services.trash
        var trashedFolders: Set<String> = []
        for path in topLevelCreatedFolders(journal) {
            if (try? trash.moveToTrash(URL(fileURLWithPath: path))) != nil { trashedFolders.insert(path) }
        }
        for entry in journal.entries(.committed) {
            guard let folder = entry.folder, let name = entry.name else { continue }
            if trashedFolders.contains(where: { folder == $0 || folder.hasPrefix($0 + "/") }) { continue }
            let path = (folder as NSString).appendingPathComponent(name) // posix-name: journal record
            var info = stat()
            guard lstat(path, &info) == 0, Self.matchesCommitted(info, entry, persistentIDs: Self.isPersistentIdentity(folder)) else { continue }
            _ = try? trash.moveToTrash(URL(fileURLWithPath: path))
        }
    }

    private func topLevelCreatedFolders(_ journal: ParsedJournal) -> [String] {
        guard let destination = journal.header.destination?.path else { return [] }
        return journal.entries(.folderCreated).compactMap { entry in
            guard let folder = entry.folder, let name = entry.name, folder == destination else { return nil }
            return (folder as NSString).appendingPathComponent(name) // posix-name: journal record
        }
    }

    // MARK: Renames

    /// Finishes an interrupted two-phase rename batch (OPS-091): staged items get their final
    /// names, or their original names when the final name is taken.
    private func finishRenameBatch(_ journal: ParsedJournal) {
        let finished = Set(journal.entries(.renamed).compactMap { entry -> String? in
            guard let folder = entry.folder, let temp = entry.tempName else { return nil }
            return (folder as NSString).appendingPathComponent(temp) // posix-name: journal record
        })
        for entry in journal.entries(.renameStaged) {
            guard let folder = entry.folder, let temp = entry.tempName, let original = entry.name else { continue }
            let tempPath = (folder as NSString).appendingPathComponent(temp) // posix-name: journal record
            guard !finished.contains(tempPath) else { continue }
            var info = stat()
            guard lstat(tempPath, &info) == 0 else { continue }
            if let final = entry.finalName,
               renameatx_np(AT_FDCWD, tempPath, AT_FDCWD, (folder as NSString).appendingPathComponent(final), UInt32(RENAME_EXCL)) == 0 { // posix-name: journal record
                continue
            }
            _ = renameatx_np(AT_FDCWD, tempPath, AT_FDCWD, (folder as NSString).appendingPathComponent(original), UInt32(RENAME_EXCL)) // posix-name: journal record
        }
    }

    // MARK: Helpers

    private func removeEmptyFolders(_ folders: Set<String>, stoppingAt limits: Set<String>) {
        for folder in folders.sorted(by: { $0.count > $1.count }) {
            var current = folder
            while !limits.contains(current), current != "/", Self.isEmptyDirectory(current) {
                guard rmdir(current) == 0 else { break }
                current = (current as NSString).deletingLastPathComponent
            }
        }
    }

    private func describe(_ journal: ParsedJournal, expired: Bool) -> InterruptedOperation {
        let header = journal.header
        let committed = journal.entries(.committed)
        let committedSources = Set(committed.compactMap(\.item))
        let deletedFiles = journal.entries(.sourceDeleted).filter { $0.item.map(committedSources.contains) ?? false }.count
        let moved = journal.entries(.moved).reduce(0) { $0 + max($1.count ?? 1, 1) }
        return InterruptedOperation(
            id: header.operationID, kind: header.kind, createdAt: header.createdAt, sourceName: header.sourceName,
            destinationName: header.destinationName, itemCount: header.itemCount, committedCount: committed.count,
            sourcesDeletedCount: deletedFiles + moved,
            removedCount: journal.entries(.trashed).count + journal.entries(.deleted).count,
            endStatus: journal.endStatus, waitingForVolumeName: nil, isExpired: expired,
            items: header.sources.map { URL(fileURLWithPath: $0.path) }
        )
    }

    /// The name of a volume the journal needs that is not mounted.
    private func missingVolume(of journal: ParsedJournal) -> String? {
        for location in [journal.header.destination].compactMap({ $0 }) + journal.header.sources {
            guard let uuid = location.volumeUUID, !uuid.hasPrefix("/") else { continue }
            if services.volumes.rootPath(forUUID: uuid) == nil {
                return ItemStates.volumeName(for: location.volumeRoot ?? location.path)
            }
        }
        return nil
    }

    /// The journal with paths re-based onto the current mount points of its volumes (OPS-G009:
    /// a volume is identified by its UUID, its items by their path relative to its root).
    func remapped(_ journal: ParsedJournal) -> ParsedJournal {
        var replacements: [(String, String)] = []
        for location in [journal.header.destination].compactMap({ $0 }) + journal.header.sources {
            guard let uuid = location.volumeUUID, let old = location.volumeRoot, let current = services.volumes.rootPath(forUUID: uuid), old != current else { continue }
            // The root is recorded canonically, the items as the job got them.
            for spelling in Self.spellings(of: old) where !replacements.contains(where: { $0.0 == spelling }) {
                replacements.append((spelling, current))
            }
        }
        guard !replacements.isEmpty else { return journal }
        func map(_ path: String?) -> String? {
            guard let path else { return nil }
            for (old, new) in replacements where path == old || path.hasPrefix(old + "/") {
                return new + path.dropFirst(old.count)
            }
            return path
        }
        var result = journal
        if var destination = result.header.destination {
            destination.path = map(destination.path) ?? destination.path
            result.header.destination = destination
        }
        result.header.sources = result.header.sources.map { var location = $0; location.path = map(location.path) ?? location.path; return location }
        result.entries = result.entries.map { entry in
            var mapped = entry
            mapped.folder = map(entry.folder)
            mapped.item = map(entry.item)
            mapped.trashedPath = map(entry.trashedPath)
            return mapped
        }
        return result
    }

    /// The spellings of a canonical path that a journal's records may use: `/private/var/…`,
    /// `/private/tmp/…` and `/private/etc/…` are also reached as `/var/…`, `/tmp/…` and `/etc/…`.
    static func spellings(of path: String) -> [String] {
        for alias in ["/var", "/tmp", "/etc"] {
            let canonical = "/private" + alias
            if path == canonical || path.hasPrefix(canonical + "/") { return [path, String(path.dropFirst("/private".count))] }
            if path == alias || path.hasPrefix(alias + "/") { return [path, "/private" + path] }
        }
        return [path]
    }
}

extension ParsedJournal {
    /// Whether the journal involves the volume `uuid`.
    func touchesVolume(_ uuid: String) -> Bool {
        header.destination?.volumeUUID == uuid || header.sources.contains { $0.volumeUUID == uuid }
    }
}
