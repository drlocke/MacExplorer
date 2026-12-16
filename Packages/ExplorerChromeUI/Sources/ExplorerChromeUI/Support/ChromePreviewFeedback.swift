import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import Foundation

/// The chrome's connection of ExplorerPreview's host contract to the app (A11Y-G020, A11Y-G121):
/// ExplorerPreview cannot import ExplorerModel, so the hosts of its views (the preview pane, the
/// navigation pane's Quick Look panel) hand it these closures.
@MainActor
enum ChromePreviewFeedback {
    /// The feedback of the previews shown for a window: announcements go through the app's
    /// `AnnouncementCenter` (its gate, throttle, window scope and accessibility log; the
    /// `NSAccessibilityPriorityLevel` raw values 10/50/90 equal `AnnouncementPriority`), failure
    /// reports through `UserFeedback` (the window's status-bar message, a high-priority
    /// announcement and the user's alert sound).
    ///
    /// - Parameters:
    ///   - app: the app model (held weakly: a preview may outlive a closing window's model).
    ///   - windowID: the window whose status bar shows the failures and whose key state scopes
    ///     the announcements.
    ///   - key: the coalescing key of the announcements ("previewPane", "quickLook.navigationPane").
    static func make(app: AppModel, windowID: UUID, key: String) -> PreviewFeedback {
        PreviewFeedback(announce: { [weak app] text, level in
            let priority = AnnouncementPriority(rawValue: level.rawValue) ?? .medium
            app?.announcements.announce(text, category: .navigation, key: key, priority: priority, scope: .window(windowID))
        }, reportFailure: { [weak app] message in
            app?.feedback.report(message, category: .feedback, kind: .error, windowID: windowID, beep: true, priority: .high)
        })
    }

    /// The announcement of a name field's refusal balloon (OPS-086): high priority in the
    /// window's scope, through the app's `AnnouncementCenter` instead of a direct post.
    static func balloonAnnouncement(app: AppModel, windowID: UUID, key: String) -> @MainActor (String) -> Void {
        { [weak app] message in
            app?.announcements.announce(Announcement(category: .feedback, key: key, text: message, priority: .high, scope: .window(windowID)))
        }
    }
}
