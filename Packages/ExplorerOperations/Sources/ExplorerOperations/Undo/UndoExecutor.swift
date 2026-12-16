import Darwin
import ExplorerCore
import Foundation

/// Validates undo records against the file system and builds the jobs that run their inverses
/// (OPS-106 … OPS-110, DEVICES-G9). ExplorerModel's `UndoCoordinator` calls ``validate(_:)``
/// before `UndoManager.undo()`, shows the sheet for anything but `.ready`, then submits
/// ``job(for:onlyItems:)`` to the engine. The job's outcome carries the record that redoes the
/// undo (``UndoRecord/redoRecord(trashLocations:date:)``); executing that record's job redoes
/// the operation, and its outcome carries the undo record again.
public struct UndoExecutor: Sendable {
    public let services: OperationServices
    private let queue = JobQueue(label: "undo-validation")

    public init(services: OperationServices) {
        self.services = services
    }

    /// What is found at each item's current place (`observations[i]` for `record.items[i]`).
    public func observations(for record: UndoRecord) async -> [UndoRecord.Observation] {
        let services = services
        return await queue.run {
            record.items.map { item in
                guard let state = item.after.state else { return UndoRecord.Observation(found: nil) }
                return ItemStates.observe(state, services: services)
            }
        }
    }

    /// The validation of OPS-110 and DEVICES-G9.
    public func validate(_ record: UndoRecord) async -> UndoRecord.Validation {
        // Records without items (a New Folder with Selection whose moves were skipped) undo
        // their container only.
        if record.items.isEmpty, record.createdContainer != nil { return .ready }
        return record.validate(observations: await observations(for: record))
    }

    /// The job that undoes `record` (or only the items at `onlyItems`, after "Undo Remaining").
    /// Created items that changed since are confirmed in the job ("…was changed after it was
    /// copied. Do you want to move it to the Trash anyway?").
    public func job(for record: UndoRecord, onlyItems: [Int]? = nil) -> UndoJob {
        UndoJob(record: record, onlyItems: onlyItems, services: services)
    }
}

/// Runs the inverse steps of an undo record as one job with progress, conflicts and errors
/// (OPS-109): renames back (one two-phase batch), moves back, copies and created items to the
/// Trash (never deleted permanently), trashed items put back, metadata restored, the folder of
/// New Folder with Selection trashed when empty.
public struct UndoJob: OperationJob {
    public let record: UndoRecord
    public let onlyItems: [Int]?
    public let services: OperationServices
    private let id = UUID()

    public init(record: UndoRecord, onlyItems: [Int]? = nil, services: OperationServices) {
        self.record = record
        self.onlyItems = onlyItems
        self.services = services
    }

    /// The record limited to the items that are undone.
    public var effectiveRecord: UndoRecord {
        guard let onlyItems else { return record }
        let items = onlyItems.filter { $0 < record.items.count }.map { record.items[$0] }
        return UndoRecord(id: record.id, action: record.action, kind: record.kind, items: items, createdContainer: record.createdContainer, date: record.date)
    }

    /// The engine kind of the inverse (drives the row's headline and volume admission).
    public var kind: FileOperationKind {
        let steps = effectiveRecord.inverseSteps
        if steps.contains(where: { if case .rename = $0 { return true }; return false }) { return record.kind == .batchRename ? .batchRename : .rename }
        if steps.contains(where: { if case .move = $0 { return true }; return false }) { return .move }
        if steps.contains(where: { if case .putBack = $0 { return true }; return false }) { return .restoreFromTrash }
        if steps.contains(where: { if case .restoreMetadata = $0 { return true }; return false }) { return record.kind }
        return .moveToTrash
    }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, totalItems: effectiveRecord.items.count, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] {
        effectiveRecord.items.compactMap { ($0.before.state ?? $0.after.state).map { URL(fileURLWithPath: $0.path).deletingLastPathComponent() } }
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("undo", context: context) {
            try UndoWorker(job: job, context: context).run()
        }
    }
}

final class UndoWorker {
    let job: UndoJob
    let record: UndoRecord
    let runtime: JobRuntime
    let services: OperationServices
    lazy var mover = TrashMover(runtime: runtime)
    var trashLocations: [String: UndoRecord.ItemState] = [:]
    var affected: [URL] = []
    var skipped: [URL] = []
    var failures: [OperationFailure] = []
    var notes: [OperationNote] = []
    var cancelled = false

    init(job: UndoJob, context: any OperationContext) {
        self.job = job
        record = job.effectiveRecord
        services = job.services
        runtime = JobRuntime(context: context, services: job.services, kind: job.kind, initial: job.initialProgress)
    }

    func run() throws -> OperationOutcome {
        let steps = Self.ordered(record.inverseSteps)
        runtime.setTotals(items: steps.count, bytes: 0)
        let containers = Self.containerPutBacks(steps)
        do {
            // A folder that items move into comes back first (redo of New Folder with Selection).
            if !containers.isEmpty { try moveBack(containers, fromTrash: true) }
            let renames = steps.compactMap { step -> (UndoRecord.ItemState, UndoRecord.ItemState)? in
                if case .rename(let from, let to) = step { return (from, to) }
                return nil
            }
            if !renames.isEmpty { try renameBack(renames) }
            let moves = steps.compactMap { step -> (UndoRecord.ItemState, UndoRecord.ItemState)? in
                if case .move(let from, let to) = step { return (from, to) }
                return nil
            }
            if !moves.isEmpty { try moveBack(moves, fromTrash: false) }
            for step in steps {
                try runtime.checkpoint()
                switch step {
                case .rename, .move, .putBack:
                    continue
                case .moveToTrash(let state, let confirm):
                    try trash(state, confirmIfModified: confirm)
                case .restoreMetadata(let state, let values):
                    try restoreMetadata(state, values)
                case .trashFolderIfEmpty(let state):
                    try trashFolderIfEmpty(state)
                }
            }
            let putBacks = steps.compactMap { step -> (UndoRecord.ItemState, UndoRecord.ItemState)? in
                if case .putBack(let from, let to) = step, !containers.contains(where: { $0.1 == to }) { return (from, to) }
                return nil
            }
            if !putBacks.isEmpty { try moveBack(putBacks, fromTrash: true) }
        } catch is CancellationError {
            cancelled = true
        }
        mover.flush()
        var outcome = OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: cancelled, notes: notes)
        if !cancelled || !affected.isEmpty {
            outcome.undo = record.redoRecord(trashLocations: trashLocations, date: services.now())
        }
        return outcome
    }

    /// Items leave their current places before replaced originals come back (OPS-G007, OPS-109).
    static func ordered(_ steps: [UndoRecord.InverseStep]) -> [UndoRecord.InverseStep] {
        func rank(_ step: UndoRecord.InverseStep) -> Int {
            switch step {
            case .rename: 0
            case .move: 1
            case .moveToTrash, .restoreMetadata: 2
            case .putBack: 3
            case .trashFolderIfEmpty: 4
            }
        }
        return steps.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    /// The put-backs of folders that other steps move or rename items into: they run before
    /// those steps (the folder of New Folder with Selection when the operation is redone).
    static func containerPutBacks(_ steps: [UndoRecord.InverseStep]) -> [(UndoRecord.ItemState, UndoRecord.ItemState)] {
        let destinations = steps.compactMap { step -> String? in
            switch step {
            case .move(_, let to), .rename(_, let to): to.path
            default: nil
            }
        }
        return steps.compactMap { step in
            guard case .putBack(let from, let to) = step, destinations.contains(where: { $0.hasPrefix(to.path + "/") }) else { return nil }
            return (from, to)
        }
    }

    // MARK: Steps

    private func renameBack(_ renames: [(UndoRecord.ItemState, UndoRecord.ItemState)]) throws {
        let requests = renames.map { (URL(fileURLWithPath: $0.0.path), FileNameCodec.display(fromPOSIX: $0.1.name)) }
        let nested = JobRuntime(context: runtime.context, services: services, kind: runtime.kind, initial: runtime.progress, operationID: UUID())
        let outcome = try RenameBatch(runtime: nested).run(requests, kind: renames.count > 1 ? .batchRename : .rename)
        absorb(outcome)
        if outcome.wasCancelled { throw CancellationError() }
    }

    private func moveBack(_ moves: [(UndoRecord.ItemState, UndoRecord.ItemState)], fromTrash: Bool) throws {
        var items: [TransferItem] = []
        var records: [URL: UUID] = [:]
        for (from, to) in moves {
            let source = URL(fileURLWithPath: from.path)
            let destination = URL(fileURLWithPath: to.path)
            items.append(TransferItem(source: source, destinationFolder: destination.deletingLastPathComponent(),
                                      destinationName: FileNameCodec.display(fromPOSIX: destination.lastPathComponent)))
            if fromTrash, let record = RestorePlanner.record(for: RestoreItem(trashedURL: source), services: services) {
                records[source.standardizedFileURL] = record.id
            }
        }
        let options = TransferJob.Options(isUndoStep: true, skipsWarnings: true, createsMissingFolders: true,
                                          kind: fromTrash ? .restoreFromTrash : .move, restoredLedgerRecords: records, restoresFromTrash: fromTrash)
        let transfer = TransferJob(mode: .move, items: items, services: services, options: options)
        let outcome = try TransferWorker(job: transfer, context: runtime.context, nested: true).run()
        absorb(outcome)
        if outcome.wasCancelled { throw CancellationError() }
    }

    private func trash(_ state: UndoRecord.ItemState, confirmIfModified: Bool) throws {
        let url = URL(fileURLWithPath: state.path)
        let current = ItemStates.capture(url, services: services)
        var info = stat()
        guard lstat(state.path, &info) == 0 else {
            skipped.append(url)
            return
        }
        if confirmIfModified, state.wasModified(comparedTo: current), !info.isDirectory {
            let answer = try runtime.ask(OperationQuestion(.undoModifiedItem(name: FileNameCodec.displayName(of: url)), items: [url]))
            guard answer.choice == .moveToTrash else {
                skipped.append(url)
                return
            }
        }
        let result = try runtime.attempt(AttemptSubject(source: url, isFolder: info.isDirectory)) { _ -> URL in
            do {
                return try mover.moveToTrash(url)
            } catch let error as ExplorerError where error.kind == .accessDenied {
                throw dropBoxFailure(url, error: error)
            } catch let error as EngineIOError where error.code == EACCES {
                throw dropBoxFailure(url, error: ExplorerError.posix(EACCES, url: url))
            }
        }
        switch result {
        case .done(let trashed):
            trashLocations[state.path] = ItemStates.capture(trashed, services: services)
            affected.append(trashed)
            runtime.advance(items: 1, current: url.lastPathComponent)
        case .elevated:
            break
        case .skipped(let failure):
            skipped.append(url)
            failures.append(failure)
        }
    }

    /// "Can’t undo because the items are in a drop box." for `EACCES` in a write-only folder
    /// (NAV-G025).
    private func dropBoxFailure(_ url: URL, error: ExplorerError) -> any Error {
        let folder = url.deletingLastPathComponent().path
        guard access(folder, R_OK) != 0, access(folder, W_OK | X_OK) == 0 else { return error }
        var context = FailureContext(phase: .trash, operation: .moveToTrash)
        context.special = .undoInDropBox
        return OperationFailure(error: error, item: url, isRetryable: false, context: context)
    }

    /// Writes the old values back: attributes and tags directly, every other value through the
    /// injected restorer's job (property writes, permissions, archive entries …).
    private func restoreMetadata(_ state: UndoRecord.ItemState, _ values: [String: SettingValue]) throws {
        let url = URL(fileURLWithPath: state.path)
        let own = values.filter { AttributeChange.Key.all.contains($0.key) }
        let others = values.filter { !AttributeChange.Key.all.contains($0.key) }
        if !own.isEmpty {
            let result = try runtime.attempt(AttemptSubject(source: url)) { _ in try AttributeWriter.restore(own, on: url) }
            if case .skipped(let failure) = result {
                skipped.append(url)
                failures.append(failure)
                return
            }
        }
        if !others.isEmpty {
            guard let job = services.metadataRestorer?.restorationJob(for: others, at: url) else {
                // Nothing can write these values back: the step fails visibly.
                let result = try runtime.attempt(AttemptSubject(source: url)) { _ -> Void in throw ExplorerError(.unsupported, url: url) }
                if case .skipped(let failure) = result {
                    skipped.append(url)
                    failures.append(failure)
                }
                return
            }
            let context = NestedJobContext(runtime.context)
            let outcome = try runtime.waitFor { try await job.run(in: context) }
            skipped += outcome.skippedItems
            failures += outcome.failures
            notes += outcome.notes
            if outcome.wasCancelled { throw CancellationError() }
            guard outcome.failures.isEmpty, outcome.skippedItems.isEmpty else { return }
        }
        affected.append(url)
        runtime.advance(items: 1, current: url.lastPathComponent)
    }

    private func trashFolderIfEmpty(_ state: UndoRecord.ItemState) throws {
        let url = URL(fileURLWithPath: state.path, isDirectory: true)
        let entries = ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? ["?"]).filter { $0 != ".DS_Store" }
        guard entries.isEmpty else { return }
        try trash(state, confirmIfModified: false)
    }

    private func absorb(_ outcome: OperationOutcome) {
        affected += outcome.affectedItems + outcome.createdItems
        skipped += outcome.skippedItems
        failures += outcome.failures
        notes += outcome.notes
    }
}

/// The context of a job that runs as one step of another job (a metadata restoration inside an
/// undo): conflicts, errors, questions, pause and cancel go through the outer job; progress
/// reports are dropped, so the row keeps showing the outer job.
final class NestedJobContext: OperationContext {
    let outer: any OperationContext

    init(_ outer: any OperationContext) {
        self.outer = outer
    }

    var jobID: UUID { outer.jobID }
    var settings: AppSettings { outer.settings }
    var isCancellationRequested: Bool { outer.isCancellationRequested }
    var descriptorAllowance: Int? { outer.descriptorAllowance }

    func report(_ progress: OperationProgress) {}
    func checkpoint() async throws { try await outer.checkpoint() }
    func resolve(_ conflict: FileConflict) async throws -> ConflictResolution { try await outer.resolve(conflict) }
    func resolve(batch conflicts: [FileConflict]) async throws -> [ConflictResolution] { try await outer.resolve(batch: conflicts) }
    func recover(from failure: OperationFailure) async throws -> ErrorRecovery { try await outer.recover(from: failure) }
    func decideRecovery(for failure: OperationFailure) async throws -> ErrorRecoveryDecision { try await outer.decideRecovery(for: failure) }
    func ask(_ question: OperationQuestion) async throws -> OperationAnswer { try await outer.ask(question) }
    func performAsAdministrator(_ description: String, _ body: @Sendable () async throws -> Void) async throws {
        try await outer.performAsAdministrator(description, body)
    }
    func waitWhilePausedBlocking() throws { try outer.waitWhilePausedBlocking() }
    func noteAdministratorRightsUsed() { outer.noteAdministratorRightsUsed() }
    func setStatusDetail(_ detail: OperationStatusDetail?) { outer.setStatusDetail(detail) }
    func setWaitingPhase(_ phase: OperationProgress.Phase?) { outer.setWaitingPhase(phase) }
    func requestCancellation() { outer.requestCancellation() }
    func runPrivileged(_ primitive: PrivilegedPrimitive, reason: String) async throws { try await outer.runPrivileged(primitive, reason: reason) }
}
