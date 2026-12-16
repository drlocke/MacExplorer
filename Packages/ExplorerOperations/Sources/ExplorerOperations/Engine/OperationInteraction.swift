import ExplorerCore
import Foundation

// The engine's delegates for everything a running job asks the user (OPS-059 … OPS-074,
// OPS-G015 … OPS-G033, MAC-G041 … MAC-G044). ExplorerDialogsUI implements them through
// `DialogPresenting`; each call belongs to one job's row and pauses only that job (OPS-043).
// Delegates must honour task cancellation: when the user cancels the job from its row, the
// pending call's task is cancelled and its sheet should be dismissed.

/// The answer to a batch of name conflicts (the "Replace or Skip Files" and "File Conflicts"
/// sheets, OPS-059, OPS-060, OPS-062, OPS-063).
public struct ConflictAnswer: Hashable, Sendable {
    /// One resolution per conflict, in the order asked; missing entries count as skip (D-41).
    public var resolutions: [ConflictResolution]
    /// Standing answers for later conflicts of a kind in this job ("Do this for all current
    /// items"; a first-level Replace or Skip applies to every remaining file).
    public var standing: [ConflictResolution.Kind: ConflictResolution]
    /// "Skip N files with the same date and size" (OPS-060).
    public var skipsIdenticalFiles: Bool

    public init(resolutions: [ConflictResolution], standing: [ConflictResolution.Kind: ConflictResolution] = [:], skipsIdenticalFiles: Bool = false) {
        self.resolutions = resolutions
        self.standing = standing
        self.skipsIdenticalFiles = skipsIdenticalFiles
    }

    /// The same resolution for every conflict of the batch and for later ones of their kinds.
    public static func all(_ resolution: ConflictResolution, for conflicts: [FileConflict]) -> ConflictAnswer {
        var standing: [ConflictResolution.Kind: ConflictResolution] = [:]
        if resolution != .cancel {
            for kind in Set(conflicts.map(\.kind)) where ConflictResolution.choices(for: kind).contains(resolution) || resolution == .keepBoth {
                standing[kind] = resolution
            }
        }
        return ConflictAnswer(resolutions: Array(repeating: resolution, count: conflicts.count), standing: standing)
    }
}

/// Resolves name conflicts.
public protocol ConflictResolving: Sendable {
    /// Asks about `conflicts` found together (one sheet per batch). `job` is the row's snapshot.
    func resolve(_ conflicts: [FileConflict], in job: OperationProgress) async throws -> ConflictAnswer
}

/// Decides how a job continues after a failure (the error sheets of OPS-065 … OPS-074 and
/// OPS-G030 … OPS-G033; the texts come from ``FailurePresentation``).
public protocol ErrorRecovering: Sendable {
    /// Asks how to continue after `failure`.
    func recover(from failure: OperationFailure, in job: OperationProgress) async throws -> ErrorRecoveryDecision
}

/// Answers the questions of running jobs (``OperationQuestion``).
public protocol OperationQuestionAnswering: Sendable {
    /// Asks `question`.
    func answer(_ question: OperationQuestion, in job: OperationProgress) async throws -> OperationAnswer
}

/// A primitive that the administrator path runs with elevated rights (OPS-066, D-55). The
/// implementation (ExplorerOperations `PrivilegedExecutor`, wired by the app) shows the system
/// authentication prompt and runs only these primitives on validated paths.
public enum PrivilegedPrimitive: Hashable, Sendable {
    /// Copies an item with its metadata (`cp -pR`).
    case copy(source: URL, destination: URL)
    /// Moves or renames an item (`mv`).
    case move(source: URL, destination: URL)
    /// Removes an item recursively.
    case remove(URL)
    /// Creates a folder.
    case createFolder(URL)
    /// Sets the BSD flags of an item (`chflags`, for example to clear `uchg`).
    case setFlags(URL, flags: UInt32)
}

/// Runs privileged primitives after the user chose "Continue as Administrator" (D-55). The
/// composition root adapts the package's administrator executor (the `NSAppleScript` path of
/// D-55) to this protocol; tests inject fakes. The engine calls it only from
/// ``OperationContext/runPrivileged(_:reason:)``, i.e. after the explicit button (plan §4.10).
public protocol PrivilegedPrimitiveExecuting: Sendable {
    /// Runs one primitive with administrator rights; `reason` is shown in the prompt.
    func perform(_ primitive: PrivilegedPrimitive, reason: String) async throws
}

/// The delegates of a ``FileOperationEngine``.
public struct OperationInteraction: Sendable {
    public var conflicts: any ConflictResolving
    public var errors: any ErrorRecovering
    public var questions: any OperationQuestionAnswering
    /// `nil` when no administrator path exists (the recovery then offers no elevation).
    public var privileged: (any PrivilegedPrimitiveExecuting)?

    public init(
        conflicts: any ConflictResolving = AutomaticInteraction(),
        errors: any ErrorRecovering = AutomaticInteraction(),
        questions: any OperationQuestionAnswering = AutomaticInteraction(),
        privileged: (any PrivilegedPrimitiveExecuting)? = nil
    ) {
        self.conflicts = conflicts
        self.errors = errors
        self.questions = questions
        self.privileged = privileged
    }
}

/// The delegates used when no user can be asked (background work, tests): conflicts are
/// skipped, failures skipped (or cancel the job when nothing can be skipped), questions get the
/// choice that changes nothing irreversible.
public struct AutomaticInteraction: ConflictResolving, ErrorRecovering, OperationQuestionAnswering {
    public init() {}

    public func resolve(_ conflicts: [FileConflict], in job: OperationProgress) async throws -> ConflictAnswer {
        ConflictAnswer(resolutions: Array(repeating: .skip, count: conflicts.count))
    }

    public func recover(from failure: OperationFailure, in job: OperationProgress) async throws -> ErrorRecoveryDecision {
        ErrorRecoveryDecision(.skip)
    }

    public func answer(_ question: OperationQuestion, in job: OperationProgress) async throws -> OperationAnswer {
        OperationAnswer(question.safeChoice)
    }
}
