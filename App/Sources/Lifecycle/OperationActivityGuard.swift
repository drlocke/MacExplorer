import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// Keeps the Mac awake and MacExplorer from being terminated automatically while file
/// operations run (OPS-049): a `ProcessInfo` activity with `.idleSystemSleepDisabled`,
/// `.suddenTerminationDisabled` and `.automaticTerminationDisabled` is held from the first
/// running job to the end of the last one.
final class OperationActivityGuard {
    private let center: FileOperationCenter
    private var tracker: ObservationTracker?
    private var activity: (any NSObjectProtocol)?

    /// The options of the activity.
    static let options: ProcessInfo.ActivityOptions = [.userInitiated, .idleSystemSleepDisabled, .suddenTerminationDisabled, .automaticTerminationDisabled]

    /// A guard over the app's operations.
    init(center: FileOperationCenter) {
        self.center = center
    }

    /// Whether the activity is held now.
    var isHoldingActivity: Bool { activity != nil }
    /// Called when the last running job ended (the app may quit without windows, OPS-049).
    var onAllJobsFinished: (() -> Void)?

    /// Starts following the operations.
    func start() {
        tracker = ObservationTracker.track { [weak self] in self?.update() }
    }

    /// Stops following them and releases the activity.
    func stop() {
        tracker?.invalidate()
        tracker = nil
        release()
    }

    private func update() {
        if center.hasActiveJobs {
            guard activity == nil else { return }
            activity = ProcessInfo.processInfo.beginActivity(options: Self.options, reason: loc("activity.fileOperations"))
        } else if activity != nil {
            release()
            onAllJobsFinished?()
        }
    }

    private func release() {
        guard let activity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        self.activity = nil
    }
}
