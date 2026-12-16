import AppKit
import Foundation

/// How ExplorerPreview's views reach the app's announcement service and user feedback
/// (A11Y-G020, A11Y-G121).
///
/// ExplorerPreview cannot import ExplorerModel, so the host connects these closures:
/// ``announce`` to `AnnouncementCenter.announce` (its gate, scope, throttle and accessibility log
/// apply) and ``reportFailure`` to `UserFeedback.report(_:category: .feedback, kind: .error,
/// beep: true, priority: .high)` (the window's status-bar message, its announcement and the
/// user's alert sound). ExplorerPreview never posts `announcementRequested` and never calls
/// `NSSound.beep()` itself; every failure it reports is also shown in the preview itself, so
/// without a host (``none``) the message is still visible.
@MainActor
public struct PreviewFeedback {
    /// Posts an announcement with a priority (`NSAccessibilityPriorityLevel` raw values low 10,
    /// medium 50, high 90 match ExplorerModel's `AnnouncementPriority`).
    public var announce: (String, NSAccessibilityPriorityLevel) -> Void
    /// Reports a failed or refused action: the host shows the message in the status bar,
    /// announces it and plays the alert sound.
    public var reportFailure: (String) -> Void

    /// Feedback from closures.
    public init(announce: @escaping (String, NSAccessibilityPriorityLevel) -> Void, reportFailure: @escaping (String) -> Void) {
        self.announce = announce
        self.reportFailure = reportFailure
    }

    /// Feedback without a host: nothing is announced and nothing beeps (tests, standalone views).
    public static var none: PreviewFeedback { PreviewFeedback(announce: { _, _ in }, reportFailure: { _ in }) }
}
