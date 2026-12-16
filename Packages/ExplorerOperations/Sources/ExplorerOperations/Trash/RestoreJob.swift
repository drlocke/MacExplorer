import Darwin
import ExplorerCore
import Foundation

/// One item to restore from the Trash (DEV-099).
public struct RestoreItem: Hashable, Sendable {
    /// The item in the Trash.
    public var trashedURL: URL
    /// Where it came from, when known (ledger or Finder's put-back record); `nil` looks it up
    /// in the ledger.
    public var originalURL: URL?
    /// The ledger record, when known.
    public var ledgerRecordID: UUID?
    /// The `$I…` information file of an item in a Windows Recycle Bin (its `$R…` file is
    /// ``trashedURL``); it is removed with the restore (DEVICES-G11).
    public var windowsInfoURL: URL?
    /// The item was deleted by another user, on another Mac or on Windows (the "Items deleted on
    /// other computers" group, DEVICES-G11): the restore asks once for confirmation.
    public var isFromOtherComputer: Bool

    public init(trashedURL: URL, originalURL: URL? = nil, ledgerRecordID: UUID? = nil, windowsInfoURL: URL? = nil,
                isFromOtherComputer: Bool = false) {
        self.trashedURL = trashedURL
        self.originalURL = originalURL
        self.ledgerRecordID = ledgerRecordID
        self.windowsInfoURL = windowsInfoURL
        self.isFromOtherComputer = isFromOtherComputer || windowsInfoURL != nil
    }
}

/// What Restore can do with an item (DEV-099).
public enum RestoreAvailability: Hashable, Sendable {
    /// Restores to `destination`.
    case ready(destination: URL)
    /// The original volume isn't mounted: [Restore To…] [Cancel].
    case originalVolumeDisconnected(volumeName: String)
    /// Neither the ledger nor Finder knows where it came from: Restore To… only.
    case unknownOrigin

    /// "The original location of “X” is on “Disk”, which isn't connected."
    public func message(itemName: String) -> String? {
        switch self {
        case .originalVolumeDisconnected(let volume): loc("ops.restore.volumeDisconnected \(itemName) \(volume)")
        case .unknownOrigin: loc("ops.restore.unknownOrigin \(itemName)")
        case .ready: nil
        }
    }
}

/// Resolves where Trash items go back to (DEV-099, DEVICES-G8).
public enum RestorePlanner {
    /// The availability of each item. Blocking.
    public static func availability(of items: [RestoreItem], services: OperationServices) -> [RestoreAvailability] {
        items.map { availability(of: $0, services: services) }
    }

    /// The availability of one item.
    public static func availability(of item: RestoreItem, services: OperationServices) -> RestoreAvailability {
        if let original = item.originalURL { return .ready(destination: original) }
        guard let record = record(for: item, services: services) else { return .unknownOrigin }
        // Volumes without a UUID are recorded by their mount point, which must still be there.
        let mountPoint = record.originalVolumeUUID.hasPrefix("/") && FileManager.default.fileExists(atPath: record.originalVolumeUUID)
            ? record.originalVolumeUUID : nil
        guard let root = services.volumes.rootPath(forUUID: record.originalVolumeUUID) ?? mountPoint else {
            return .originalVolumeDisconnected(volumeName: services.ledger.volumeName(forUUID: record.originalVolumeUUID) ?? record.originalVolumeUUID)
        }
        return .ready(destination: URL(fileURLWithPath: record.originalAbsolutePath(volumeRoot: root)))
    }

    /// The ledger record of an item.
    public static func record(for item: RestoreItem, services: OperationServices) -> TrashRecord? {
        if let id = item.ledgerRecordID, let record = services.ledger.record(id: id) { return record }
        guard let capability = try? services.volumes.capability(for: item.trashedURL.deletingLastPathComponent()) else { return nil }
        let path = TrashLedger.canonicalPath(item.trashedURL.path)
        let relative = TrashRecord.volumeRelativePath(path, volumeRoot: capability.rootPath)
        return services.ledger.record(trashedPath: relative, volumeUUID: capability.uuid ?? capability.mountPoint)
    }
}

/// Restore and Restore All Items (DEV-099): moves Trash items back to their original folders
/// (missing parent folders are recreated), or into one folder (Restore To…, Cut + Paste out of
/// the Trash). Conflicts use the Replace or Skip dialog. Undo moves the items back to the Trash.
///
/// Items deleted on other computers (DEVICES-G11) ask once per restore "“x.jpg” was deleted
/// on another computer or by another user. Do you want to restore it?"; restoring a Windows
/// Recycle Bin item moves its `$R…` file to the origin and removes its `$I…` file.
public struct RestoreJob: OperationJob {
    public var items: [RestoreItem]
    /// Restore To…: restore everything into this folder instead.
    public var destinationFolder: URL?
    public let services: OperationServices
    private let id = UUID()

    public init(items: [RestoreItem], destinationFolder: URL? = nil, services: OperationServices) {
        self.items = items
        self.destinationFolder = destinationFolder
        self.services = services
    }

    public var kind: FileOperationKind { .restoreFromTrash }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .discovering, destinationName: destinationFolder.map(FileNameCodec.displayName(of:)), startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] {
        items.map { $0.trashedURL.deletingLastPathComponent() } + [destinationFolder ?? items.first?.originalURL?.deletingLastPathComponent()].compactMap { $0 }
    }

    public var admissionVolumeURL: URL? { destinationFolder ?? items.first?.trashedURL.deletingLastPathComponent() }

    /// The resolved destinations of a restore.
    struct Plan: Sendable {
        var transfers: [TransferItem] = []
        var records: [URL: UUID] = [:]
        var skipped: [URL] = []
        var failures: [OperationFailure] = []
    }

    /// Resolves the destinations (blocking: ledger and volume lookups).
    func makePlan() -> Plan {
        var plan = Plan()
        for item in items {
            let record = RestorePlanner.record(for: item, services: services)
            if let destinationFolder {
                plan.transfers.append(TransferItem(source: item.trashedURL, destinationFolder: destinationFolder,
                                                   destinationName: record.map { FileNameCodec.display(fromPOSIX: $0.originalName) }))
            } else {
                switch RestorePlanner.availability(of: item, services: services) {
                case .ready(let destination):
                    plan.transfers.append(TransferItem(source: item.trashedURL, destinationFolder: destination.deletingLastPathComponent(),
                                                       destinationName: FileNameCodec.display(fromPOSIX: destination.lastPathComponent)))
                case .originalVolumeDisconnected, .unknownOrigin:
                    plan.skipped.append(item.trashedURL)
                    plan.failures.append(OperationFailure(error: ExplorerError(.notFound, url: item.trashedURL), item: item.trashedURL, isRetryable: false))
                    continue
                }
            }
            if let id = record?.id ?? item.ledgerRecordID { plan.records[item.trashedURL.standardizedFileURL] = id }
        }
        return plan
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        let foreign = items.filter(\.isFromOtherComputer)
        if !foreign.isEmpty {
            let names = foreign.prefix(OperationQuestion.listedNameLimit).map { item in
                item.originalURL.map(FileNameCodec.displayName(of:)) ?? FileNameCodec.displayName(of: item.trashedURL)
            }
            let answer = try await context.ask(OperationQuestion(.restoreOtherUsersItems(names: Array(names), count: foreign.count),
                                                                 items: foreign.map(\.trashedURL)))
            guard answer.choice == .restore else {
                return OperationOutcome(skippedItems: items.map(\.trashedURL), wasCancelled: true)
            }
        }
        let plan = await JobQueue(label: "restore-plan.\(context.jobID.uuidString)").run { job.makePlan() }
        guard !plan.transfers.isEmpty else {
            return OperationOutcome(skippedItems: plan.skipped, failures: plan.failures)
        }
        let options = TransferJob.Options(skipsWarnings: true, createsMissingFolders: true, kind: .restoreFromTrash,
                                          restoredLedgerRecords: plan.records, restoresFromTrash: true)
        let transfer = TransferJob(mode: .move, items: plan.transfers, services: services, options: options)
        var outcome = try await transfer.run(in: context)
        outcome.skippedItems += plan.skipped
        outcome.failures += plan.failures
        let restoredWindowsItems = items.filter { $0.windowsInfoURL != nil }
        if !restoredWindowsItems.isEmpty {
            await JobQueue(label: "restore-recycle-bin.\(context.jobID.uuidString)").run { Self.removeWindowsInfoFiles(of: restoredWindowsItems) }
        }
        return outcome
    }

    /// Removes the `$I…` file of every Windows Recycle Bin item whose `$R…` file was moved out
    /// (restored items only; a skipped item keeps both files). Blocking.
    static func removeWindowsInfoFiles(of items: [RestoreItem]) {
        for item in items {
            guard let info = item.windowsInfoURL else { continue }
            var status = stat()
            guard lstat(item.trashedURL.path, &status) != 0, errno == ENOENT else { continue }
            guard unlink(info.path) != 0 else { continue }
            let code = errno
            if code != ENOENT { Log.ops.error("A Recycle Bin information file could not be removed: errno \(code, privacy: .public)") }
        }
    }
}
