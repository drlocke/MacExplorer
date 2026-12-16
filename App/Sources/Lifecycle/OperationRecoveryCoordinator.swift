import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation

/// The engine side of recovery the coordinator needs (``ExplorerOperations/OperationRecovery``;
/// tests may wrap it).
protocol OperationRecovering: AnyObject, Sendable {
    /// Processes every journal at launch.
    func scan() async -> RecoveryReport
    /// Processes the journals that waited for a volume.
    func volumeDidMount(uuid: String) async -> RecoveryReport
    /// Carries out a choice; `.resumeCopy` returns the job that resumes the copy.
    func perform(_ action: RecoveryAction, on operationID: UUID) async throws -> TransferJob?
}

extension OperationRecovery: OperationRecovering {}

/// Recovery of interrupted file operations at relaunch (OPS-G010): after the windows are
/// restored, the journals without an end are processed in the background (ExplorerOperations'
/// `OperationRecovery` removes only journaled temps, placeholders and backups and finishes
/// interrupted rename batches silently), and everything that needs a decision appears in
/// ExplorerDialogsUI's window-modal "Interrupted Operations" / „Unterbrochene Vorgänge“ sheet
/// (`RecoveryDialogs`) on the frontmost window, or, when MacExplorer was launched in the
/// background, as a notification first and the sheet once the app is active. Journals of volumes
/// that are not mounted wait for `didMountNotification`; journals older than 30 days are offered
/// for deletion in the same sheet (`RecoveryAction.discard`). The undo history is not rebuilt.
///
/// The sheet answers one decision per job (undecided jobs count as Decide Later); the
/// coordinator carries them out afterwards: a resumed copy runs as a normal job in File
/// Operations, Show reveals the items, and a failure is reported in the window.
@MainActor // explicit: the isolated deinit needs it in optimized (whole-module) builds
final class OperationRecoveryCoordinator {
    private weak var app: AppModel?
    /// The engine's recovery.
    let recovery: any OperationRecovering
    /// Posts the notification of a background launch (`nil` = none).
    var notifier: (any DeviceNotificationPosting)?
    /// Whether the app is active (tests: always).
    var isApplicationActive: () -> Bool = { NSApp.isActive }
    /// Shows the sheet for a report on a window (`nil` = no browser window) and returns the
    /// decisions; the default is ExplorerDialogsUI's `RecoveryDialogs` of the app's dialog
    /// coordinator (tests record the reports and answer themselves).
    var presentRecovery: (RecoveryReport, WindowModel?) async -> [UUID: RecoveryAction]
    /// Shows the end-of-operation summaries rebuilt from crashed journals in File Operations
    /// (OPS-G034) and returns the number of rows; the default is ExplorerDialogsUI's
    /// `FileOperationDialogs.showRecoveredSummaries` of the app's dialog coordinator.
    var presentRecoveredSummaries: ([ParsedJournal]) -> Int
    /// The summaries rebuilt at launch so far (tests, diagnostics).
    private(set) var recoveredSummaryCount = 0
    /// The reports processed so far (tests, diagnostics).
    private(set) var reports: [RecoveryReport] = []
    /// The decisions carried out so far, in order (tests, diagnostics).
    private(set) var carriedOut: [(operation: UUID, action: RecoveryAction)] = []
    /// Whether a sheet is shown now.
    private(set) var isPresenting = false
    /// The jobs of the sheet shown now (a second report of the same journal adds nothing).
    private var presentedIDs: Set<UUID> = []
    /// The jobs that arrived while a sheet was shown; they get the next sheet.
    private var queuedReport: RecoveryReport?
    private var tokens: [ObserverToken] = []
    private var activationObserver: (any NSObjectProtocol)?
    private var deferredReport: RecoveryReport?

    /// The identifier of the background-launch notification.
    static let notificationID = "de.macexplorer.recovery"

    /// A coordinator over the engine's recovery.
    init(app: AppModel, recovery: any OperationRecovering) {
        self.app = app
        self.recovery = recovery
        presentRecovery = { [weak app] report, window in
            guard let dialogs = app?.dialogs as? DialogCoordinator else {
                Log.ops.error("No dialog coordinator for the Interrupted Operations sheet; the jobs are left for the next launch")
                return [:]
            }
            return await dialogs.recovery.showRecovery(report, anchor: DialogAnchor(windowID: window?.id))
        }
        presentRecoveredSummaries = { [weak app] journals in
            guard let dialogs = app?.dialogs as? DialogCoordinator else { return 0 }
            return dialogs.fileOperations.showRecoveredSummaries(journals)
        }
    }

    isolated deinit {
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
    }

    /// Follows volume mounts (journals that waited for a volume).
    func start() {
        guard tokens.isEmpty, let app else { return }
        tokens.append(app.addObserver { [weak self] event in
            guard case .volume(.mounted(let volume)) = event else { return }
            Task { await self?.volumeMounted(volume) }
        })
    }

    /// Stops following mounts and activation (a shown sheet stays until answered).
    func stop() {
        for token in tokens { token.cancel() }
        tokens.removeAll()
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
    }

    /// The launch's scan, after the session restore: the summaries of crashed operations with
    /// skipped items appear in File Operations (OPS-G034, rebuilt from the journals the scan
    /// keeps for them), and what needs a decision is offered. Returns the report.
    @discardableResult
    func runAtLaunch() async -> RecoveryReport {
        let report = await recovery.scan()
        reports.append(report)
        Log.ops.notice("""
            Recovery at launch: \(report.interrupted.count, privacy: .public) interrupted, \(report.removedLeftovers, privacy: .public) leftovers removed, \
            \(report.finishedRenameBatches, privacy: .public) rename batches finished
            """)
        showRecoveredSummaries(of: report)
        await offer(report)
        return report
    }

    /// A volume mounted: its waiting journals are processed. Returns the report (`nil` without a
    /// volume UUID).
    @discardableResult
    func volumeMounted(_ volume: VolumeRecord) async -> RecoveryReport? {
        guard let uuid = volume.uuid else { return nil }
        let report = await recovery.volumeDidMount(uuid: uuid)
        reports.append(report)
        showRecoveredSummaries(of: report)
        await offer(report)
        return report
    }

    /// The end-of-operation summaries of operations a crash ended after they had skipped items
    /// (OPS-G034): File Operations shows them as finished rows with their summary.
    private func showRecoveredSummaries(of report: RecoveryReport) {
        guard !report.unfinishedSummaries.isEmpty else { return }
        let shown = presentRecoveredSummaries(report.unfinishedSummaries)
        recoveredSummaryCount += shown
        Log.ops.notice("Recovery: \(shown, privacy: .public) summaries of crashed operations rebuilt")
    }

    /// The jobs of a report that need a decision now (not those still waiting for a volume).
    private static func decisions(in report: RecoveryReport) -> RecoveryReport? {
        var shown = report
        shown.interrupted = report.interrupted.filter { $0.waitingForVolumeName == nil }
        return shown.interrupted.isEmpty ? nil : shown
    }

    /// Adds the jobs of `report` that `base` does not have yet.
    private static func merging(_ report: RecoveryReport, into base: RecoveryReport?) -> RecoveryReport {
        guard var merged = base else { return report }
        merged.interrupted += report.interrupted.filter { operation in !merged.interrupted.contains { $0.id == operation.id } }
        return merged
    }

    /// Shows what needs a decision: in a new sheet, after the sheet shown now, or after a
    /// notification when the app is in the background.
    private func offer(_ report: RecoveryReport) async {
        guard var shown = Self.decisions(in: report) else { return }
        shown.interrupted.removeAll { presentedIDs.contains($0.id) }
        guard !shown.interrupted.isEmpty else { return }
        if isPresenting {
            queuedReport = Self.merging(shown, into: queuedReport)
            return
        }
        guard isApplicationActive() else {
            await notifyAndDefer(shown)
            return
        }
        await present(shown)
    }

    /// Shows one sheet and carries out its decisions; jobs that arrived meanwhile get the next
    /// sheet.
    private func present(_ report: RecoveryReport) async {
        guard let app else { return }
        isPresenting = true
        presentedIDs = Set(report.interrupted.map(\.id))
        let window = app.openRouter.frontmostWindowOnActiveSpace() ?? app.keyWindow ?? app.windows.first
        let decisions = await presentRecovery(report, window)
        for operation in report.interrupted {
            guard let action = decisions[operation.id], action != .decideLater, operation.actions.contains(action) else { continue }
            await carryOut(action, on: operation)
        }
        isPresenting = false
        presentedIDs.removeAll()
        if let next = queuedReport {
            queuedReport = nil
            await present(next)
        }
    }

    private func notifyAndDefer(_ report: RecoveryReport) async {
        deferredReport = Self.merging(report, into: deferredReport)
        if activationObserver == nil {
            activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    Task { await self.applicationBecameActive() }
                }
            }
        }
        let notification = DeviceNotification(id: Self.notificationID, title: RecoveryReport.title, body: report.message, categoryIdentifier: "recovery")
        do {
            try await notifier?.post(notification)
        } catch {
            Log.ops.error("Posting the recovery notification failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    /// [Resume] of a cancelled copy in File Operations (OPS-G012): the copy restarts from its
    /// journal as a new job (committed items that still match are skipped). Returns whether a
    /// job was submitted; a journal that is gone or unreadable is reported in the window.
    func resumeCancelledCopy(_ operationID: UUID) async -> Bool {
        guard let app else { return false }
        let job: TransferJob?
        do {
            job = try await recovery.perform(.resumeCopy, on: operationID)
        } catch {
            let explorerError = error.asExplorerError
            Log.ops.error("Resuming the cancelled copy failed: \(ExplorerError.logDescription(of: explorerError), privacy: .public)")
            app.feedback.report(explorerError.message, category: .operation, kind: .error, windowID: app.keyWindowID, beep: true, priority: .high)
            return false
        }
        guard let job else { return false }
        carriedOut.append((operationID, .resumeCopy))
        _ = await app.operations.submit(job: job, origin: .none, destination: job.items.first?.destinationFolder, itemCount: job.items.count)
        return true
    }

    /// The app became active after a background launch: the deferred sheet appears.
    func applicationBecameActive() async {
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
        guard let report = deferredReport else { return }
        deferredReport = nil
        await offer(report)
    }

    /// Carries out a decision: Resume Copy submits the resuming job to the engine (it appears in
    /// File Operations), Show reveals the items; a failure is reported in the key window.
    private func carryOut(_ action: RecoveryAction, on operation: InterruptedOperation) async {
        guard let app else { return }
        let job: TransferJob?
        do {
            job = try await recovery.perform(action, on: operation.id)
        } catch {
            let explorerError = error.asExplorerError
            Log.ops.error("Recovery \(action.rawValue, privacy: .public) failed: \(ExplorerError.logDescription(of: explorerError), privacy: .public)")
            app.feedback.report(explorerError.message, category: .operation, kind: .error, windowID: app.keyWindowID, beep: true, priority: .high)
            return
        }
        carriedOut.append((operation.id, action))
        switch action {
        case .show:
            if !operation.items.isEmpty { _ = await app.showItems(operation.items, in: app.keyWindow) }
        case .resumeCopy:
            if let job {
                _ = await app.operations.submit(job: job, origin: .none, destination: job.items.first?.destinationFolder, itemCount: operation.itemCount)
            }
        default:
            break
        }
    }
}
