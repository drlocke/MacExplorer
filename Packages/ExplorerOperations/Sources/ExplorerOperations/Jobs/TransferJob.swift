import ExplorerCore
import Foundation

/// One item of a transfer: a source and where it goes.
public struct TransferItem: Hashable, Sendable {
    /// The source item.
    public var source: URL
    /// The folder that receives the item.
    public var destinationFolder: URL
    /// The name at the destination (display form); `nil` keeps the source's name (or, for a
    /// copy into the source's own folder, the copy name "Name - Copy", OPS-005).
    public var destinationName: String?

    public init(source: URL, destinationFolder: URL, destinationName: String? = nil) {
        self.source = source
        self.destinationFolder = destinationFolder
        self.destinationName = destinationName
    }
}

/// Copy, move and duplicate with Windows semantics (OPS-005, OPS-046, OPS-053 … OPS-064,
/// OPS-117 … OPS-121, OPS-G005 … OPS-G016, DEV-013, DEV-055, MAC-G041, MAC-G043, NAV-G025).
///
/// - A move within a volume is an exclusive rename (instant, never overwrites); across volumes
///   it is copy, durability barrier, delete source, per item, and a source folder is removed
///   only when all its contents moved (OPS-053, OPS-G008).
/// - A copy clones on APFS and otherwise copies data and metadata into a hidden temp that is
///   published atomically (OPS-G005); folders are merged, never replaced (OPS-062); a Replace
///   moves the original to the Trash (OPS-G007).
/// - Copying into the source's own folder produces "Name - Copy" without a conflict (OPS-005);
///   moving into the own folder does nothing (OPS-064).
/// - Discovery and pre-flight run before anything is written (OPS-046): free space, maximum file
///   size, names invalid on the destination, destination inside a source, busy items, cloud
///   warnings; conflicts are asked in one batch (OPS-059).
public struct TransferJob: OperationJob {
    /// What the job does.
    public enum Mode: String, Hashable, Sendable, Codable {
        case copy
        case move
        /// ⌘D: copies into the source's own folder with copy names (OPS-021, OPS-005).
        case duplicate
    }

    /// Options for jobs that the engine builds itself (undo, restore, resume).
    public struct Options: Hashable, Sendable {
        /// Undo and redo steps: no cloud warnings (undoing a move out of iCloud Drive never warns,
        /// MAC-G041) and no busy-item questions.
        public var isUndoStep: Bool
        /// The caller already showed the pre-flight warnings (cloud, busy items).
        public var skipsWarnings: Bool
        /// Create missing destination folders (Restore, DEV-099; undo of moves, OPS-109).
        public var createsMissingFolders: Bool
        /// The kind reported to the engine (`.restoreFromTrash` for Restore); `nil` derives it
        /// from the mode.
        public var kind: FileOperationKind?
        /// The operation whose journal this job resumes (OPS-G012).
        public var resumedOperationID: UUID?
        /// Trash ledger records to remove once their items were restored (DEV-099).
        public var restoredLedgerRecords: [URL: UUID]
        /// For restores: the items' current places in the Trash for the undo record.
        public var restoresFromTrash: Bool
        /// Existing files the user already agreed to replace, by path (the copy preview of a
        /// comparison, CMP-008). A file that changed since then is asked about like any conflict.
        public var approvedReplacements: [String: ApprovedReplacement]

        public init(
            isUndoStep: Bool = false, skipsWarnings: Bool = false, createsMissingFolders: Bool = false, kind: FileOperationKind? = nil,
            resumedOperationID: UUID? = nil, restoredLedgerRecords: [URL: UUID] = [:], restoresFromTrash: Bool = false,
            approvedReplacements: [String: ApprovedReplacement] = [:]
        ) {
            self.isUndoStep = isUndoStep
            self.skipsWarnings = skipsWarnings
            self.createsMissingFolders = createsMissingFolders
            self.kind = kind
            self.resumedOperationID = resumedOperationID
            self.restoredLedgerRecords = restoredLedgerRecords
            self.restoresFromTrash = restoresFromTrash
            self.approvedReplacements = approvedReplacements
        }
    }

    /// The state of an existing file when the user agreed to replace it.
    public struct ApprovedReplacement: Hashable, Sendable {
        /// The size in bytes; `nil` for symbolic links.
        public var size: Int64?
        /// The modification date.
        public var modified: Date

        /// The state the user saw.
        public init(size: Int64?, modified: Date) {
            self.size = size
            self.modified = modified
        }
    }

    public var mode: Mode
    public var items: [TransferItem]
    public var options: Options
    public let services: OperationServices
    private let id: UUID

    /// A transfer of several items.
    public init(mode: Mode, items: [TransferItem], services: OperationServices, options: Options = Options()) {
        self.mode = mode
        self.items = items
        self.options = options
        self.services = services
        id = UUID()
    }

    /// Copies or moves `sources` into `destination` (a folder).
    public init(mode: Mode, sources: [URL], destination: URL, services: OperationServices, options: Options = Options()) {
        self.init(mode: mode, items: sources.map { TransferItem(source: $0, destinationFolder: destination) }, services: services, options: options)
    }

    /// Duplicates items in their own folders (⌘D).
    public static func duplicate(_ sources: [URL], services: OperationServices) -> TransferJob {
        TransferJob(mode: .duplicate, items: sources.map { TransferItem(source: $0, destinationFolder: $0.deletingLastPathComponent()) }, services: services)
    }

    public var kind: FileOperationKind {
        if let kind = options.kind { return kind }
        switch mode {
        case .copy: return .copy
        case .move: return .move
        case .duplicate: return .duplicate
        }
    }

    public var initialProgress: OperationProgress {
        let sourceFolders = Set(items.map { $0.source.deletingLastPathComponent().standardizedFileURL })
        let destinationFolders = Set(items.map { $0.destinationFolder.standardizedFileURL })
        return OperationProgress(
            id: id, kind: kind, phase: .discovering,
            sourceName: sourceFolders.count == 1 ? sourceFolders.first.map(FileNameCodec.displayName(of:)) : nil,
            destinationName: destinationFolders.count == 1 ? destinationFolders.first.map(FileNameCodec.displayName(of:)) : nil,
            startedAt: services.now()
        )
    }

    public var involvedVolumeURLs: [URL] {
        var urls: [URL] = []
        for item in items where !urls.contains(item.source.deletingLastPathComponent()) { urls.append(item.source.deletingLastPathComponent()) }
        if let destination = items.last?.destinationFolder { urls.append(destination) }
        return urls
    }

    public var admissionVolumeURL: URL? { items.first?.destinationFolder }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let queue = JobQueue(label: "transfer.\(context.jobID.uuidString)")
        let job = self
        return try await queue.run {
            try TransferWorker(job: job, context: context).run()
        }
    }
}
