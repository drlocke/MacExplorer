import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation
@testable import ExplorerCommands

/// An ``OperationContext`` that runs a job outside the engine: it records the progress reports,
/// skips conflicts and failures, and can be cancelled.
nonisolated final class RecordingOperationContext: OperationContext, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var reports: [OperationProgress] = []
    private var cancelled = false
    private var asked: [OperationQuestion] = []
    private let answer: OperationChoice?
    private let cancelsAfterItems: Int?
    let jobID = UUID()

    /// A context; `answer` answers every question (`nil`: the question's safe choice).
    /// `cancelsAfterItems` cancels the job once it reported that many finished items (an
    /// interrupted copy).
    init(answer: OperationChoice? = nil, cancelsAfterItems: Int? = nil) {
        self.answer = answer
        self.cancelsAfterItems = cancelsAfterItems
    }

    /// The questions the job asked, in order.
    var questions: [OperationQuestion] { lock.withLock { asked } }

    func ask(_ question: OperationQuestion) async throws -> OperationAnswer {
        lock.withLock { asked.append(question) }
        return OperationAnswer(answer ?? question.safeChoice)
    }

    /// The progress snapshots in order.
    var progress: [OperationProgress] { lock.withLock { reports } }

    /// Cancels the job: the next checkpoint throws.
    func cancel() { lock.withLock { cancelled = true } }

    var isCancellationRequested: Bool { lock.withLock { cancelled } }

    func report(_ progress: OperationProgress) {
        lock.withLock {
            reports.append(progress)
            if let limit = cancelsAfterItems, progress.completedItems >= limit { cancelled = true }
        }
    }

    func checkpoint() async throws {
        if isCancellationRequested { throw CancellationError() }
    }

    func resolve(_ conflict: FileConflict) async throws -> ConflictResolution { .skip }

    func recover(from failure: OperationFailure) async throws -> ErrorRecovery { .skip }

    func performAsAdministrator(_ description: String, _ body: @Sendable () async throws -> Void) async throws {
        throw ExplorerError(.accessDenied)
    }
}

extension CommandFixture {
    /// The jobs submitted as `.job(_:)` intents, in order.
    var submittedJobs: [any OperationJob] {
        jobs.intents.compactMap { intent in
            if case .job(let job) = intent { return job }
            return nil
        }
    }

    /// Runs the last submitted `.job(_:)` intent outside the engine.
    func runLastJob(context: RecordingOperationContext = RecordingOperationContext()) async throws -> OperationOutcome {
        guard let job = submittedJobs.last else { throw FixtureError.missingJob }
        return try await job.run(in: context)
    }
}
