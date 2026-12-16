import AppKit
import ExplorerCore
import Foundation
@testable import ExplorerPreview

/// Records what ExplorerPreview hands to the app's announcement service and user feedback
/// (A11Y-G020, A11Y-G121) instead of posting or beeping.
@MainActor
final class FeedbackRecorder {
    private(set) var announcements: [String] = []
    private(set) var priorities: [NSAccessibilityPriorityLevel] = []
    private(set) var failures: [String] = []

    /// The feedback to inject.
    var feedback: PreviewFeedback {
        PreviewFeedback(announce: { [weak self] text, priority in
            self?.announcements.append(text)
            self?.priorities.append(priority)
        }, reportFailure: { [weak self] message in
            self?.failures.append(message)
        })
    }
}

/// A font installer that always fails (A11Y-G121: the failure is shown and reported).
final class FailingFontInstaller: FontInstalling {
    func isInstalled(postScriptNames: [String]) -> Bool { false }
    func install(_ url: URL) async throws { throw ExplorerError(.accessDenied, url: url) }
}
