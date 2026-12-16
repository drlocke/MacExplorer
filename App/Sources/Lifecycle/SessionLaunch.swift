import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// The session part of a launch (TAB-070 … TAB-072): the previous windows come back per
/// `general.reopenWindows` (⇧ held skips it once, a login launch follows the macOS restore
/// setting), and after an unclean exit that was not restored automatically the first window
/// shows the non-modal banner "MacExplorer quit unexpectedly…" with [Reopen Windows] and
/// [Ignore].
enum SessionLaunch {
    /// Restores the session and offers the crash recovery; returns whether the banner is shown.
    @discardableResult
    static func restore(in environment: AppEnvironment, context: LaunchContext, appVersion: String = AppIdentity.current.buildVersion) async -> Bool {
        let app = environment.app
        let offers = await app.restoreSession(launch: context.kind, shiftHeld: context.isShiftHeld, appVersion: appVersion)
        guard offers else { return false }
        let shown = app.offerReopenAfterCrash()
        Log.app.notice("The previous session ended unexpectedly; reopening is offered (banner shown: \(shown, privacy: .public))")
        return shown
    }
}
