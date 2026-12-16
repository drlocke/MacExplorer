import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// The file-operation part of `DialogPresenting` (round 1 of ExplorerDialogsUI): the decisions
/// of running jobs — conflicts, errors and questions — and the File Operations window. The
/// DialogCoordinator of a later round forwards `resolveConflicts`, `recover`, `answer` and
/// `showFileOperations` here.
///
/// Job sheets appear on the File Operations window while it is visible, else on the browser
/// window of the job, else on the File Operations window, which is shown first (§5.4,
/// ``DialogPlacementResolver``). Each sheet pauses only its job; sheets of several jobs queue on
/// the same window. When the job is cancelled from its row, the calling task is cancelled and
/// the sheet disappears with the cancel answer.
public final class FileOperationDialogs {
    /// The environment.
    public let environment: DialogEnvironment
    /// Shows the windows.
    public let host: any DialogPresentationHost
    /// Resolves anchors.
    public let placement: DialogPlacementResolver
    /// The File Operations window.
    public let operationsWindow: FileOperationsWindowController
    /// Disk Utility's localized name (installed by the composition root, OPS-G030).
    public var diskUtilityName: String?
    /// The dialogs currently open, by job (tests drive them).
    public private(set) var openConflictFlows: [UUID: ConflictResolutionFlow] = [:]
    public private(set) var openErrorDialogs: [UUID: OperationErrorDialog] = [:]
    public private(set) var openQuestionDialogs: [UUID: OperationQuestionDialog] = [:]
    /// The "Password needed" sheet shown last (tests).
    public private(set) var currentArchivePasswordSheet: ArchivePasswordSheet?
    /// The session's archive passwords: extract and ZIP update jobs that need a password ask with
    /// "Password needed" instead of the error sheet (DEV-085). Set by the coordinator from the
    /// jobs' factory; without a store the error sheet appears.
    public var archivePasswords: ArchivePasswordStore? {
        get { archivePasswordRecovery?.passwords }
        set { archivePasswordRecovery = newValue.map(ArchivePasswordRecovery.init(passwords:)) }
    }
    private var archivePasswordRecovery: ArchivePasswordRecovery?
    private let center: FileOperationCenter

    /// The dialogs over `center`; the File Operations window is created here and registered as
    /// the job sheets' parent in `placement`.
    public init(center: FileOperationCenter, environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver,
                windowPresenter: any WindowPresenting = AppKitWindowPresenter()) {
        self.center = center
        self.environment = environment
        self.host = host
        self.placement = placement
        operationsWindow = FileOperationsWindowController(center: center, environment: environment, host: host, windowPresenter: windowPresenter)
        placement.operationsWindow = operationsWindow
    }

    private func jobAnchor(_ anchor: DialogAnchor, job: OperationProgress) -> DialogAnchor {
        DialogAnchor(windowID: anchor.windowID, jobID: anchor.jobID ?? job.id)
    }

    /// "Replace or Skip Files", "File Conflicts", "Confirm Folder Replace" and type mismatches for
    /// one batch (OPS-059 … OPS-063, D-41).
    public func resolveConflicts(_ conflicts: [FileConflict], job: OperationProgress, anchor: DialogAnchor) async -> ConflictAnswer {
        let anchor = jobAnchor(anchor, job: job)
        let flow = ConflictResolutionFlow(conflicts: conflicts, job: job, environment: environment, host: host) { [placement] in
            placement.placement(for: anchor)
        }
        openConflictFlows[job.id] = flow
        defer { openConflictFlows[job.id] = nil }
        return await flow.run()
    }

    /// The error sheet (OPS-065 … OPS-074, OPS-G030 … OPS-G033, DEV-161); "Password needed" for
    /// an archive whose password is missing or wrong (DEV-085).
    public func recover(from failure: OperationFailure, job: OperationProgress, anchor: DialogAnchor) async -> ErrorRecoveryDecision {
        let anchor = jobAnchor(anchor, job: job)
        if let recovery = archivePasswordRecovery, let request = recovery.request(for: failure, job: job.id) {
            let answer = await ArchivePasswordSheet.ask(request, environment: environment, host: host, placement: placement.placement(for: anchor)) {
                [weak self] sheet in self?.currentArchivePasswordSheet = sheet
            }
            return recovery.decision(for: answer, request: request, job: job.id)
        }
        let dialog = OperationErrorDialog(failure: failure, job: job, environment: environment, diskUtilityName: diskUtilityName)
        openErrorDialogs[job.id] = dialog
        let model = operationsWindow.model
        let jobID = job.id
        model.showError(dialog.rowError, for: jobID) { [weak dialog] buttonID in dialog?.sheet.press(buttonID) }
        operationsWindow.update()
        defer {
            openErrorDialogs[jobID] = nil
            model.clearError(for: jobID)
            operationsWindow.update()
        }
        return await dialog.run(host: host, placement: placement.placement(for: anchor))
    }

    /// A question of a running job (OPS-078, OPS-081, OPS-G015 …, MAC-G041 …).
    public func answer(_ question: OperationQuestion, job: OperationProgress, anchor: DialogAnchor) async -> OperationAnswer {
        let anchor = jobAnchor(anchor, job: job)
        let dialog = OperationQuestionDialog(question: question, job: job, environment: environment)
        let jobID = job.id
        dialog.cancelJob = { [center] in center.cancel(jobID) }
        openQuestionDialogs[job.id] = dialog
        defer { openQuestionDialogs[job.id] = nil }
        return await dialog.run(host: host, placement: placement.placement(for: anchor))
    }

    /// Shows the summaries rebuilt from the journals of operations a crash ended (OPS-G034):
    /// one finished row per journal with skipped items; the window appears without taking the
    /// focus. Returns the number of rows shown.
    @discardableResult
    public func showRecoveredSummaries(_ journals: [ParsedJournal]) -> Int {
        showRecoveredSummaries(journals.map { ($0.header, $0.entries) })
    }

    /// The same from journal headers and records.
    @discardableResult
    public func showRecoveredSummaries(_ journals: [(header: JournalHeader, entries: [JournalEntry])]) -> Int {
        var shown = 0
        for journal in journals {
            guard let summary = OperationSummary(journalHeader: journal.header, entries: journal.entries) else { continue }
            operationsWindow.model.addRecovered(summary, kind: journal.header.kind, sourceName: journal.header.sourceName,
                                                destinationName: journal.header.destinationName, itemCount: journal.header.itemCount)
            shown += 1
        }
        guard shown > 0 else { return 0 }
        operationsWindow.update()
        operationsWindow.windowPresenter.orderFront(operationsWindow.panel, makeKey: false)
        return shown
    }

    /// Shows the File Operations window (the status bar activity item, PANE-104; Window ▸ File
    /// Operations).
    public func showFileOperations() {
        operationsWindow.showWindowFromCommand()
    }
}
