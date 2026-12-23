import ExplorerCore
import Foundation

/// Runs a job without a person at the screen (automatic rules, RULE-006, RULE-008): nothing is
/// ever asked. Name conflicts follow the rule's policy, items that fail stay where they are, and
/// every question gets the answer that changes nothing irreversible.
///
/// The outcome is marked ``OperationOutcome/isAutomatic``; a failure that would end the job is
/// reported inside the outcome, so the caller always gets one.
public struct UnattendedJob: OperationJob {
    private let job: any OperationJob
    private let conflicts: RuleConflictPolicy

    /// Wraps a job.
    public init(_ job: any OperationJob, conflicts: RuleConflictPolicy = .keepBoth) {
        self.job = job
        self.conflicts = conflicts
    }

    public var kind: FileOperationKind { job.kind }
    public var initialProgress: OperationProgress { job.initialProgress }
    public var involvedVolumeURLs: [URL] { job.involvedVolumeURLs }
    public var admissionVolumeURL: URL? { job.admissionVolumeURL }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        var outcome: OperationOutcome
        do {
            outcome = try await job.run(in: UnattendedContext(base: context, conflicts: conflicts))
        } catch is CancellationError {
            outcome = OperationOutcome(wasCancelled: true)
        } catch let failure as OperationFailure {
            outcome = OperationOutcome(failures: [failure])
        } catch {
            outcome = OperationOutcome(failures: [OperationFailure(error: (error as? ExplorerError) ?? ExplorerError(error, url: nil))])
        }
        outcome.isAutomatic = true
        return outcome
    }
}

/// The context of an ``UnattendedJob``: progress, pause and cancel go to the engine, answers come
/// from the policy.
struct UnattendedContext: OperationContext {
    let base: any OperationContext
    let conflicts: RuleConflictPolicy

    var jobID: UUID { base.jobID }
    var settings: AppSettings { base.settings }
    var isCancellationRequested: Bool { base.isCancellationRequested }
    var descriptorAllowance: Int? { base.descriptorAllowance }

    func report(_ progress: OperationProgress) { base.report(progress) }
    func checkpoint() async throws { try await base.checkpoint() }
    func waitWhilePausedBlocking() throws { try base.waitWhilePausedBlocking() }
    func setStatusDetail(_ detail: OperationStatusDetail?) { base.setStatusDetail(detail) }
    func setWaitingPhase(_ phase: OperationProgress.Phase?) { base.setWaitingPhase(phase) }
    func requestCancellation() { base.requestCancellation() }
    func noteAdministratorRightsUsed() { base.noteAdministratorRightsUsed() }

    func resolve(_ conflict: FileConflict) async throws -> ConflictResolution {
        resolution(for: conflict)
    }

    func resolve(batch conflicts: [FileConflict]) async throws -> [ConflictResolution] {
        conflicts.map(resolution)
    }

    private func resolution(for conflict: FileConflict) -> ConflictResolution {
        switch conflicts {
        case .keepBoth: .keepBoth
        case .skip: .skip
        case .replace:
            switch conflict.kind {
            case .fileOntoFile: .replace
            case .folderOntoFolder: .merge
            // A file never takes the place of a folder with everything in it.
            case .typeMismatch: .keepBoth
            }
        }
    }

    func recover(from failure: OperationFailure) async throws -> ErrorRecovery { .skip }

    func decideRecovery(for failure: OperationFailure) async throws -> ErrorRecoveryDecision { ErrorRecoveryDecision(.skip) }

    func ask(_ question: OperationQuestion) async throws -> OperationAnswer {
        OperationAnswer(Self.choice(for: question))
    }

    /// The answers a rule gives by itself. The user already decided that their own items leave
    /// iCloud Drive or go to the Trash; everything about shared items stays undone.
    static func choice(for question: OperationQuestion) -> OperationChoice {
        switch question.kind {
        case .cloudRemoval(let warning):
            switch warning.kind {
            case .moveOut, .moveToTrash:
                warning.containsSharedItems || warning.includesDesktopAndDocumentsFolder ? .cancel : warning.confirmChoice
            case .deletePermanently, .sharedDelete, .sharedMoveOut, .sharedMoveInto: .cancel
            }
        default: question.safeChoice
        }
    }

    // Rules never ask for administrator rights.
    func performAsAdministrator(_ description: String, _ body: @Sendable () async throws -> Void) async throws {
        throw ExplorerError(.accessDenied)
    }

    func runPrivileged(_ primitive: PrivilegedPrimitive, reason: String) async throws {
        throw ExplorerError(.accessDenied)
    }
}
