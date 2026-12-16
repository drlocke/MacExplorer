import ExplorerCore
import ExplorerOperations
import Foundation

/// The engine's conflict, error and question delegates, bridged to ``DialogPresenting`` on the
/// main actor.
///
/// The engine is created before the UI exists, so the bridge is created first, handed to the
/// engine's `OperationInteraction`, and connected to the dialog presenter later
/// (``AppModel/dialogs``). Without a presenter the bridge answers like ExplorerOperations'
/// `AutomaticInteraction` (skip, safe choices), which headless runs and tests rely on.
public nonisolated final class OperationDialogBridge: ConflictResolving, ErrorRecovering, OperationQuestionAnswering {
    /// The main-actor side: the presenter and the anchor of each job.
    let target = BridgeTarget()

    /// A bridge without a presenter.
    public init() {}

    /// The engine interaction over this bridge.
    public func interaction(privileged: (any PrivilegedPrimitiveExecuting)? = nil) -> OperationInteraction {
        OperationInteraction(conflicts: self, errors: self, questions: self, privileged: privileged)
    }

    public func resolve(_ conflicts: [FileConflict], in job: OperationProgress) async throws -> ConflictAnswer {
        try Task.checkCancellation()
        return await target.resolve(conflicts, job: job)
    }

    public func recover(from failure: OperationFailure, in job: OperationProgress) async throws -> ErrorRecoveryDecision {
        try Task.checkCancellation()
        return await target.recover(failure, job: job)
    }

    public func answer(_ question: OperationQuestion, in job: OperationProgress) async throws -> OperationAnswer {
        try Task.checkCancellation()
        return await target.answer(question, job: job)
    }
}

/// The main-actor state of an ``OperationDialogBridge``.
@MainActor
final class BridgeTarget {
    nonisolated init() {}

    weak var dialogs: (any DialogPresenting)?
    var anchorForJob: (UUID) -> DialogAnchor = { DialogAnchor(jobID: $0) }
    /// Called when a job starts waiting for the user and when it stops (the row shows it).
    var onWaitingChange: ((UUID, Bool) -> Void)?

    func resolve(_ conflicts: [FileConflict], job: OperationProgress) async -> ConflictAnswer {
        guard let dialogs else { return ConflictAnswer(resolutions: Array(repeating: .skip, count: conflicts.count)) }
        onWaitingChange?(job.id, true)
        defer { onWaitingChange?(job.id, false) }
        return await dialogs.resolveConflicts(conflicts, job: job, anchor: anchorForJob(job.id))
    }

    func recover(_ failure: OperationFailure, job: OperationProgress) async -> ErrorRecoveryDecision {
        guard let dialogs else { return ErrorRecoveryDecision(.skip) }
        onWaitingChange?(job.id, true)
        defer { onWaitingChange?(job.id, false) }
        return await dialogs.recover(from: failure, job: job, anchor: anchorForJob(job.id))
    }

    func answer(_ question: OperationQuestion, job: OperationProgress) async -> OperationAnswer {
        guard let dialogs else { return OperationAnswer(question.safeChoice) }
        onWaitingChange?(job.id, true)
        defer { onWaitingChange?(job.id, false) }
        return await dialogs.answer(question, job: job, anchor: anchorForJob(job.id))
    }
}
