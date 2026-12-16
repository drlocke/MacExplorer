import ExplorerModel
import Foundation

/// How a sheet reports refused actions and announces its own changes.
///
/// A refused action (Connect with an invalid address, Go with an empty path, a command that is
/// not available) goes through ``DialogEnvironment/reportRefusal``, that is through the Model's
/// `UserFeedback`: the user's alert sound together with the message in the status bar and its
/// announcement (A11Y-G121). Announcements of a sheet (the result count of Go to Folder, the
/// step of a wizard) go through ``DialogEnvironment/announceNavigation``, that is through the
/// `AnnouncementCenter` with its gate, throttle and log (A11Y-G020). Sheets never call
/// `NSSound.beep()` or post `announcementRequested` themselves.
///
/// A sheet built without its dialog owner (a unit test that drives the sheet directly) uses
/// ``none``, which reports nothing.
@MainActor
public struct DialogFeedback {
    /// Reports a refused action with its message.
    public var refuse: (String) -> Void
    /// Announces a change of the sheet with a priority.
    public var post: (String, AnnouncementPriority) -> Void

    /// Feedback from closures.
    public init(refuse: @escaping (String) -> Void, post: @escaping (String, AnnouncementPriority) -> Void) {
        self.refuse = refuse
        self.post = post
    }

    /// The feedback of the dialogs of `environment`.
    public init(environment: DialogEnvironment) {
        refuse = { [weak environment] message in environment?.reportRefusal(message) }
        post = { [weak environment] text, priority in environment?.announceNavigation(text, priority) }
    }

    /// Feedback that reports nothing.
    public static var none: DialogFeedback { DialogFeedback(refuse: { _ in }, post: { _, _ in }) }

    /// Announces a change of the sheet.
    public func announce(_ text: String, priority: AnnouncementPriority = .medium) {
        post(text, priority)
    }

    /// The message of a command that did not run from a dialog (a missing handler, a disabled
    /// command), `nil` when the command ran or the user cancelled it.
    static func message(for result: CommandResult) -> String? {
        switch result {
        case .unavailable, .unhandled: loc("dialog.refusal.commandUnavailable")
        case .performed, .cancelled: nil
        }
    }
}
