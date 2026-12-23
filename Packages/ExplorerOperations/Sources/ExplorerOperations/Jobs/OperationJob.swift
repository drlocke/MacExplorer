import ExplorerCore
import Foundation

// The contract between the FileOperationEngine (queue, progress, pause/cancel, conflict and
// error dialogs, undo registration) and the individual jobs (copy/move/trash/…, archives,
// extraction, metadata and permission changes). Every job runs through the engine, so all long
// operations get the same progress window, pause/resume, cancellation, conflict handling,
// error recovery and undo (PLAN.md §4.2, OPS area).

/// A name conflict found while a job runs ("The destination already has a file named …").
public struct FileConflict: Hashable, Sendable {
    public var kind: ConflictResolution.Kind
    /// The incoming item. For archive extraction it is the entry's future location; the display
    /// name is `sourceName`.
    public var source: URL
    /// The existing item at the destination.
    public var destination: URL
    public var sourceName: String
    public var sourceSize: Int64?
    public var sourceDateModified: Date?
    public var destinationSize: Int64?
    public var destinationDateModified: Date?
    /// Number of further conflicts of the same kind known in this job (for "Do this for the
    /// next N conflicts").
    public var remainingConflictsOfSameKind: Int
    /// The destination keeps modification times with 2 s resolution (FAT, exFAT): "same date"
    /// allows 2 s instead of 1 s (OPS-060).
    public var destinationHasCoarseTimestamps: Bool
    /// Both items are incoming sources with names that collide at the destination (search
    /// results, case-insensitive destinations; OPS-013, DEV-013).
    public var isSourceCollision: Bool
    /// The creation dates of both sides ("Created:" of the folder merge sheet, OPS-062).
    public var sourceDateCreated: Date?
    public var destinationDateCreated: Date?
    /// Whether the incoming item is a folder (packages count as files, OPS-119). Together with
    /// ``destinationIsFolder`` it tells which side of a type mismatch is the folder (OPS-063).
    public var sourceIsFolder: Bool
    /// Whether the existing item is a folder (packages count as files).
    public var destinationIsFolder: Bool

    /// Whether both sides have the same size and modification date (OPS-060 footer check box).
    public var hasSameDateAndSize: Bool {
        ConflictPolicy.haveSameDateAndSize(
            incomingSize: sourceSize, existingSize: destinationSize, incomingDate: sourceDateModified,
            existingDate: destinationDateModified, onFATVolume: destinationHasCoarseTimestamps
        )
    }

    public init(
        kind: ConflictResolution.Kind,
        source: URL,
        destination: URL,
        sourceName: String? = nil,
        sourceSize: Int64? = nil,
        sourceDateModified: Date? = nil,
        destinationSize: Int64? = nil,
        destinationDateModified: Date? = nil,
        remainingConflictsOfSameKind: Int = 0,
        destinationHasCoarseTimestamps: Bool = false,
        isSourceCollision: Bool = false,
        sourceDateCreated: Date? = nil,
        destinationDateCreated: Date? = nil,
        sourceIsFolder: Bool? = nil,
        destinationIsFolder: Bool? = nil
    ) {
        self.kind = kind
        self.source = source
        self.destination = destination
        self.sourceName = sourceName ?? source.lastPathComponent
        self.sourceSize = sourceSize
        self.sourceDateModified = sourceDateModified
        self.destinationSize = destinationSize
        self.destinationDateModified = destinationDateModified
        self.remainingConflictsOfSameKind = remainingConflictsOfSameKind
        self.destinationHasCoarseTimestamps = destinationHasCoarseTimestamps
        self.isSourceCollision = isSourceCollision
        self.sourceDateCreated = sourceDateCreated
        self.destinationDateCreated = destinationDateCreated
        // Without explicit sides, the kind decides; a type mismatch falls back to the sizes
        // (folders have none).
        switch kind {
        case .fileOntoFile:
            self.sourceIsFolder = sourceIsFolder ?? false
            self.destinationIsFolder = destinationIsFolder ?? false
        case .folderOntoFolder:
            self.sourceIsFolder = sourceIsFolder ?? true
            self.destinationIsFolder = destinationIsFolder ?? true
        case .typeMismatch:
            let incomingIsFolder = sourceIsFolder ?? destinationIsFolder.map { !$0 } ?? (sourceSize == nil && destinationSize != nil)
            self.sourceIsFolder = incomingIsFolder
            self.destinationIsFolder = destinationIsFolder ?? !incomingIsFolder
        }
    }
}

/// A failure of one item inside a job, offered to the user for recovery.
public struct OperationFailure: Error, Hashable, Sendable {
    public var error: ExplorerError
    /// The item the failure is about, if any.
    public var item: URL?
    /// Whether "Try Again" makes sense (the cause may go away).
    public var isRetryable: Bool
    /// Whether "Continue as Administrator" is offered (D-55).
    public var canRetryAsAdministrator: Bool

    /// Where and how the failure happened (phase, volume, process, sizes), used by
    /// `FailurePresentation` for the dialog texts and by `ErrorClassifier` for the handling.
    public var context: FailureContext?

    public init(
        error: ExplorerError,
        item: URL? = nil,
        isRetryable: Bool = true,
        canRetryAsAdministrator: Bool = false,
        context: FailureContext? = nil
    ) {
        self.error = error
        self.item = item
        self.isRetryable = isRetryable
        self.canRetryAsAdministrator = canRetryAsAdministrator
        self.context = context
    }
}

/// The user's answer to an `OperationFailure` (Windows: Try Again / Skip / Cancel, plus
/// "Do this for all current items" and the administrator path).
public enum ErrorRecovery: String, Hashable, Codable, Sendable {
    case retry
    case skip
    /// Skip this and every later failure of the same kind in the job.
    case skipAll
    case cancel
    /// Retry through the system administrator prompt (D-55).
    case retryAsAdministrator
}

/// The full answer to an `OperationFailure`: the recovery, whether it applies to every later
/// failure of the same class ("Do this for all current items", OPS-065), and a secondary action
/// chosen in the sheet (Rename… with the shorter name, OPS-068; Copy Readable Parts, OPS-G033).
public struct ErrorRecoveryDecision: Hashable, Sendable {
    /// A secondary action of the error sheet.
    public enum Action: Hashable, Sendable {
        /// Continue with this name instead of the original one (OPS-068).
        case rename(String)
        /// Copy what can be read, zero-filling unreadable blocks (OPS-G033).
        case copyReadableParts
    }

    public var recovery: ErrorRecovery
    /// Apply `recovery` to every later failure of the same class in this job.
    public var appliesToAll: Bool
    /// The secondary action, if the user chose one (the recovery is then `.retry`).
    public var action: Action?

    public init(_ recovery: ErrorRecovery, appliesToAll: Bool = false, action: Action? = nil) {
        self.recovery = recovery
        self.appliesToAll = appliesToAll
        self.action = action
    }
}

/// What a job reports back when it ends (completely, partially or after cancellation).
public struct OperationOutcome: Hashable, Sendable {
    /// Items the job created (copies, new folders, extracted items, archives …).
    public var createdItems: [URL]
    /// Items the job changed or moved (their new locations).
    public var affectedItems: [URL]
    /// Items the user chose to skip (conflicts or failures).
    public var skippedItems: [URL]
    /// Failures that were skipped or ended the job.
    public var failures: [OperationFailure]
    /// The undo record for the completed part, if the operation is undoable.
    public var undo: UndoRecord?
    /// Whether the job was cancelled before it finished.
    public var wasCancelled: Bool
    /// Lines for the end-of-operation summary and the status bar (OPS-G034, NAV-G025, DEV-095).
    public var notes: [OperationNote]
    /// The items should not be selected or revealed afterwards (drop boxes, NAV-G025).
    public var suppressesSelection: Bool
    /// An automatic rule ran the job (RULE-007): no sound, announcement or notification, and the
    /// undo record belongs to the activity list of the rules instead of Edit ▸ Undo.
    public var isAutomatic = false

    public init(
        createdItems: [URL] = [],
        affectedItems: [URL] = [],
        skippedItems: [URL] = [],
        failures: [OperationFailure] = [],
        undo: UndoRecord? = nil,
        wasCancelled: Bool = false,
        notes: [OperationNote] = [],
        suppressesSelection: Bool = false
    ) {
        self.createdItems = createdItems
        self.affectedItems = affectedItems
        self.skippedItems = skippedItems
        self.failures = failures
        self.undo = undo
        self.wasCancelled = wasCancelled
        self.notes = notes
        self.suppressesSelection = suppressesSelection
    }
}

/// The services the engine provides to a running job.
///
/// All methods may be called from any task. `checkpoint()` must be called regularly (at least per
/// item and per chunk of a large file) — it suspends while the job is paused and throws
/// `CancellationError` once the user cancels.
public protocol OperationContext: Sendable {
    /// The identifier of the job (equal to its progress snapshot's `id`).
    var jobID: UUID { get }

    /// Publishes a progress snapshot. The engine throttles delivery to the UI (≤ 10 per second)
    /// and appends speed samples.
    func report(_ progress: OperationProgress)

    /// Suspends while the job is paused; throws `CancellationError` when the job was cancelled.
    func checkpoint() async throws

    /// Resolves a name conflict: applies the job's `ConflictPolicy` and earlier "do this for all"
    /// answers, otherwise asks the user. Throws `CancellationError` if the user cancels the job.
    func resolve(_ conflict: FileConflict) async throws -> ConflictResolution

    /// Asks how to continue after a failure (applies earlier "skip all" answers).
    func recover(from failure: OperationFailure) async throws -> ErrorRecovery

    /// Runs `body` with administrator rights after the user confirmed (D-55); throws when the user
    /// declines or authentication fails.
    func performAsAdministrator(_ description: String, _ body: @Sendable () async throws -> Void) async throws

    // MARK: Extensions of the contract (default implementations below keep older contexts working)

    /// Resolves several conflicts found together (one batched "Replace or Skip Files" sheet,
    /// OPS-059, OPS-013): returns one resolution per conflict, in order. Standing answers of the
    /// job are applied first; `.cancel` in the result stops the job.
    func resolve(batch conflicts: [FileConflict]) async throws -> [ConflictResolution]

    /// Asks how to continue after a failure, with "Do this for all current items" and the
    /// secondary actions of the sheet (Rename…, Copy Readable Parts).
    func decideRecovery(for failure: OperationFailure) async throws -> ErrorRecoveryDecision

    /// Asks one of the operation questions (locked items, items that can't go to the Trash, busy
    /// sources, cloud warnings …). Throws `CancellationError` if the user cancels the job.
    func ask(_ question: OperationQuestion) async throws -> OperationAnswer

    /// The settings snapshot the job runs with.
    var settings: AppSettings { get }

    /// Whether the user cancelled the job (readable from blocking workers and C callbacks).
    var isCancellationRequested: Bool { get }

    /// Blocks the calling thread while the job is paused and throws `CancellationError` once it
    /// was cancelled. Only for blocking workers on the job's private queue (never on the
    /// cooperative pool).
    func waitWhilePausedBlocking() throws

    /// Records that part of the job ran with administrator rights (the job is then not undoable,
    /// OPS-111).
    func noteAdministratorRightsUsed()

    /// Shows a status line that the phase has no text for (downloading, finishing, waiting for
    /// busy items; `nil` clears it).
    func setStatusDetail(_ detail: OperationStatusDetail?)

    /// Shows a waiting phase while the job waits for a lost network share or a removed device
    /// (`.waitingForNetwork`, `.waitingForVolume`, OPS-048, OPS-G032); `nil` ends it.
    func setWaitingPhase(_ phase: OperationProgress.Phase?)

    /// Cancels the job from inside (another app cancelled its published progress, OPS-051).
    func requestCancellation()

    /// Runs one primitive with administrator rights through the injected privileged executor
    /// (D-55) after the user chose "Continue as Administrator"; records the elevation (OPS-111).
    /// Throws `ExplorerError` `.accessDenied` when no administrator path exists.
    func runPrivileged(_ primitive: PrivilegedPrimitive, reason: String) async throws

    /// The descriptors the job reserved from the copy pool (OPS-G019, OPS-G020); `nil` when no
    /// budget applies. Directory stacks shrink to fit a reservation below 35.
    var descriptorAllowance: Int? { get }
}

public extension OperationContext {
    var descriptorAllowance: Int? { nil }

    func resolve(batch conflicts: [FileConflict]) async throws -> [ConflictResolution] {
        var resolutions: [ConflictResolution] = []
        for conflict in conflicts {
            let resolution = try await resolve(conflict)
            resolutions.append(resolution)
            if resolution == .cancel { break }
        }
        return resolutions
    }

    func decideRecovery(for failure: OperationFailure) async throws -> ErrorRecoveryDecision {
        ErrorRecoveryDecision(try await recover(from: failure))
    }

    func ask(_ question: OperationQuestion) async throws -> OperationAnswer {
        OperationAnswer(question.safeChoice)
    }

    var settings: AppSettings { AppSettings() }

    var isCancellationRequested: Bool { false }

    func waitWhilePausedBlocking() throws {
        if isCancellationRequested { throw CancellationError() }
    }

    func noteAdministratorRightsUsed() {}

    func setStatusDetail(_ detail: OperationStatusDetail?) {}

    func setWaitingPhase(_ phase: OperationProgress.Phase?) {}

    func requestCancellation() {}

    func runPrivileged(_ primitive: PrivilegedPrimitive, reason: String) async throws {
        throw ExplorerError(.accessDenied)
    }
}

/// One unit of work executed by the `FileOperationEngine`.
public protocol OperationJob: Sendable {
    /// The operation kind (drives titles, undo behaviour and volume admission).
    var kind: FileOperationKind { get }
    /// The progress snapshot shown before the job starts (names, known totals).
    var initialProgress: OperationProgress { get }
    /// The volumes the job reads from and writes to (volume admission: at most N concurrent
    /// jobs per destination volume).
    var involvedVolumeURLs: [URL] { get }
    /// Runs the job. Returns the outcome also when some items were skipped; throws only for
    /// failures that end the whole job (cancellation is reported as `wasCancelled`).
    func run(in context: any OperationContext) async throws -> OperationOutcome

    /// The volume whose admission queue the job waits in (OPS-047): the destination. Defaults to
    /// the last of `involvedVolumeURLs`.
    var admissionVolumeURL: URL? { get }
}

public extension OperationJob {
    var admissionVolumeURL: URL? { involvedVolumeURLs.last }
}
