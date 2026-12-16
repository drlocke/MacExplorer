import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation
import Observation

/// The state of the File Operations window over the model's `FileOperationCenter` (OPS-041 …
/// OPS-047, OPS-G034, A11Y-G012): which jobs are shown, the rows' texts, the sticky "More
/// details" state and the actions of the rows and keys.
///
/// Shown are the running jobs and the finished jobs that keep a row: a summary of skipped or
/// failed items (OPS-G034) or a cloud upload state (OPS-G024). Finished jobs without either
/// disappear at once, like in Windows.
@Observable
public final class FileOperationsModel {
    /// The operations.
    @ObservationIgnored public let center: FileOperationCenter
    @ObservationIgnored private let environment: DialogEnvironment
    private var storedShowsMoreDetails: Bool
    /// Summaries the user closed.
    public private(set) var dismissedSummaries: Set<UUID> = []
    /// The row that ⎋ and Space act on (the row with keyboard focus, else the first running one).
    public var focusedJobID: UUID?
    /// The errors jobs wait on, shown in their rows (A11Y-G012).
    public private(set) var pendingErrors: [UUID: FileOperationRow.PendingError] = [:]
    /// The recent status-bar messages, newest first, at most ``activityLimit`` (A11Y-G065:
    /// transient messages stay readable after they left the status bar).
    public private(set) var activity: [ActivityEntry] = []
    @ObservationIgnored private var seenMessages: [UUID] = []

    /// How many messages the activity section keeps.
    public static let activityLimit = 20

    /// One message of the activity section.
    public struct ActivityEntry: Hashable, Sendable, Identifiable {
        /// The message's identity.
        public var id: UUID
        /// The text.
        public var text: String
        /// Information or a refused action.
        public var kind: TransientMessage.Kind
        /// When it appeared.
        public var date: Date
    }
    @ObservationIgnored private var errorAnswers: [UUID: (String) -> Void] = [:]

    /// A model over `center`.
    public init(center: FileOperationCenter, environment: DialogEnvironment) {
        self.center = center
        self.environment = environment
        storedShowsMoreDetails = environment.settings()[AppSettings.Keys.uiFileOperationsShowMoreDetails]
    }

    /// "More details" / "Fewer details" (`ui.fileOperations.showMoreDetails`, sticky across
    /// operations and launches, OPS-042).
    public var showsMoreDetails: Bool {
        get { storedShowsMoreDetails }
        set {
            guard newValue != storedShowsMoreDetails else { return }
            storedShowsMoreDetails = newValue
            environment.setBool(AppSettings.Keys.uiFileOperationsShowMoreDetails, newValue)
        }
    }

    /// The jobs with a row, oldest first.
    public var displayedJobs: [OperationJobState] {
        center.jobs.filter(isDisplayed)
    }

    /// Whether a job keeps a row.
    public func isDisplayed(_ state: OperationJobState) -> Bool {
        guard state.isFinished else { return true }
        guard !dismissedSummaries.contains(state.id) else { return false }
        if state.cloudStatus != nil { return true }
        return OperationSummary(state: state) != nil || canResumeCopy(state)
    }

    /// Whether a finished job is a cancelled copy that can be resumed (OPS-G012, OPS-044).
    public func canResumeCopy(_ state: OperationJobState) -> Bool {
        guard environment.resumeCopy != nil, state.isFinished, state.progress.phase == .cancelled else { return false }
        return state.progress.kind == .copy || state.progress.kind == .duplicate
    }

    /// [Resume] of a cancelled copy: the copy restarts from its journal; the cancelled row
    /// goes away when it did.
    public func resumeCopy(_ id: UUID) async {
        guard let state = center.job(id), canResumeCopy(state), let resume = environment.resumeCopy else { return }
        if await resume(id) { dismissedSummaries.insert(id) }
    }

    // MARK: Recovered summaries (OPS-G034)

    /// Summaries rebuilt from journals at launch (a crash ended their jobs), by operation.
    public private(set) var recoveredSummaries: [UUID: (state: OperationJobState, summary: OperationSummary)] = [:]
    /// The order of the recovered summaries.
    @ObservationIgnored private var recoveredOrder: [UUID] = []

    /// Shows a summary rebuilt from a journal as a finished row (Copy List, Save Report… and
    /// Show in MacExplorer work as for live jobs).
    public func addRecovered(_ summary: OperationSummary, kind: FileOperationKind, sourceName: String?, destinationName: String?, itemCount: Int) {
        let progress = OperationProgress(id: summary.jobID, kind: kind, phase: .failed, sourceName: sourceName, destinationName: destinationName,
                                         totalItems: itemCount, completedItems: max(itemCount - summary.entries.count, 0), startedAt: Date())
        let state = OperationJobState(id: summary.jobID, progress: progress, origin: .none, isWaitingForUser: false, providerRenames: [],
                                      submittedAt: 0, itemCount: itemCount, finishedAt: 0)
        if recoveredSummaries[summary.jobID] == nil { recoveredOrder.append(summary.jobID) }
        recoveredSummaries[summary.jobID] = (state, summary)
    }

    /// Records status-bar messages that appeared since the last call (each once).
    public func recordFeedback(_ messages: [TransientMessage], at date: Date) {
        let new = messages.filter { !seenMessages.contains($0.id) }
        guard !new.isEmpty else { return }
        seenMessages = Array((seenMessages + new.map(\.id)).suffix(Self.activityLimit * 4))
        let entries = new.map { ActivityEntry(id: $0.id, text: $0.text, kind: $0.kind, date: date) }
        activity = Array((entries + activity).prefix(Self.activityLimit))
    }

    /// The rows.
    public var rows: [FileOperationRow] {
        let formatter = environment.formatter
        let sourceFolder = environment.sourceFolderOfJob
        let live = displayedJobs.map { state in
            var row = FileOperationRow(state: state, formatter: formatter, sourceFolder: sourceFolder?(state), pendingError: pendingErrors[state.id])
            row.canResumeCopy = canResumeCopy(state)
            return row
        }
        let recovered = recoveredOrder.compactMap { id -> FileOperationRow? in
            guard !dismissedSummaries.contains(id), let entry = recoveredSummaries[id] else { return nil }
            var row = FileOperationRow(state: entry.state, formatter: formatter)
            row.summary = entry.summary
            return row
        }
        return recovered + live
    }

    /// Shows an error in its job's row while the error sheet waits; `answer` presses a sheet
    /// button (A11Y-G012).
    public func showError(_ error: FileOperationRow.PendingError, for jobID: UUID, answer: @escaping (String) -> Void) {
        pendingErrors[jobID] = error
        errorAnswers[jobID] = answer
    }

    /// Removes a row's error (the sheet was answered).
    public func clearError(for jobID: UUID) {
        pendingErrors[jobID] = nil
        errorAnswers[jobID] = nil
    }

    /// Presses a button of a row's error (Skip, Try Again).
    public func answerError(of jobID: UUID, buttonID: String) {
        errorAnswers[jobID]?(buttonID)
    }

    /// Whether the window has anything to show.
    public var hasRows: Bool {
        center.jobs.contains(where: isDisplayed) || recoveredOrder.contains { !dismissedSummaries.contains($0) }
    }

    /// The window subtitle: "45% complete" or "2 operations – 37% complete" (OPS-041).
    public var subtitle: String? {
        OperationProgress.windowSubtitle(for: center.activeJobs.map(\.progress), formatPercent: environment.formatter.percentFormat)
    }

    /// The job that ⎋ and Space act on.
    public var effectiveFocusedJobID: UUID? {
        if let focusedJobID, center.job(focusedJobID)?.isFinished == false { return focusedJobID }
        return center.activeJobs.first?.id
    }

    // MARK: Actions

    /// Pauses a job.
    public func pause(_ id: UUID) { center.pause(id) }
    /// Resumes a job.
    public func resume(_ id: UUID) { center.resume(id) }
    /// Cancels a job at once (the row's Cancel button never asks, OPS-044).
    public func cancel(_ id: UUID) { center.cancel(id) }
    /// Admits a waiting job now (OPS-047).
    public func startNow(_ id: UUID) { center.startNow(id) }
    /// Removes a finished row's summary.
    public func dismissSummary(_ id: UUID) { dismissedSummaries.insert(id) }

    /// Pauses a running job or resumes a paused one (Space, Appendix A §3.3).
    public func togglePause(_ id: UUID) {
        guard let state = center.job(id), !state.isFinished else { return }
        if state.progress.phase == .paused { resume(id) } else { pause(id) }
    }

    /// What ⎋ on a job does: copies are cancelled at once, moves ask first (OPS-044).
    public nonisolated enum EscapeAction: Hashable, Sendable {
        /// Nothing to cancel.
        case none
        /// Cancelled.
        case cancelled(UUID)
        /// Ask "Stop moving?" first; the destination is named in the question.
        case confirmStopMoving(UUID, destinationName: String)
    }

    /// ⎋ on the focused job.
    public func escapeFocusedJob() -> EscapeAction {
        guard let id = effectiveFocusedJobID, let state = center.job(id) else { return .none }
        if state.progress.kind == .move {
            let destination = state.destinationFolder.map { FileNameCodec.displayName(of: $0) } ?? state.progress.destinationName ?? ""
            return .confirmStopMoving(id, destinationName: destination)
        }
        cancel(id)
        return .cancelled(id)
    }

    /// The "Stop moving?" alert (OPS-044).
    public static func stopMovingContent(destinationName: String) -> AlertContent {
        AlertContent(
            message: loc("ops.progress.stopMoving.message"),
            informativeText: loc("ops.progress.stopMoving.informative \(destinationName)"),
            style: .warning,
            buttons: [
                DialogButtonSpec(id: "stop", title: loc("ops.progress.stopMoving.stop"), role: .default),
                DialogButtonSpec(id: "continue", title: loc("ops.progress.stopMoving.continue"), role: .cancel),
            ]
        )
    }

    /// Copies a summary as text (Copy List, OPS-G034).
    public func copyList(of summary: OperationSummary, rows: IndexSet? = nil) {
        let pasteboard = environment.pasteboard
        pasteboard.clearContents()
        pasteboard.setString(summary.listText(rows: rows), forType: .string)
    }
}
