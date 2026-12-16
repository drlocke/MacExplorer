import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// The first-run assistant (DEV-199): at the first normal launch, after the windows are restored,
/// the onboarding opens once with the steps that are not completed yet (Full Disk Access, the
/// Finder sidebar import, the default file manager, launch at login, the global shortcut; the
/// welcome page leads them). Completed steps (`ui.onboarding.completedSteps`) are never shown
/// again by it; skipped ones stay available in Help ▸ Set Up MacExplorer…, which shows every
/// step. A login launch never opens it, and it opens at most once (`ui.dismissedTips`).
enum FirstRunAssistant {
    /// The identity in `ui.dismissedTips` once the assistant was shown.
    static let shownTipID = "onboarding.firstRun"

    /// The steps the assistant shows: every step not completed yet, the welcome page first;
    /// nothing when only the welcome page would be left.
    static func pendingSteps(completed: [String]) -> [OnboardingStep] {
        let done = Set(completed)
        let open = OnboardingStep.allCases.filter { $0 != .welcome && !done.contains($0.rawValue) }
        guard !open.isEmpty else { return [] }
        return done.contains(OnboardingStep.welcome.rawValue) ? open : [.welcome] + open
    }

    /// Whether the assistant opens at a launch.
    static func shouldRun(settings: AppSettings, launch: SessionState.LaunchKind) -> Bool {
        launch == .normal && !settings[AppSettings.Keys.uiDismissedTips].contains(shownTipID)
            && !pendingSteps(completed: settings[AppSettings.Keys.uiOnboardingCompletedSteps]).isEmpty
    }

    /// Opens the assistant when it applies; returns its result (`nil` = not shown).
    @discardableResult
    static func runIfNeeded(in app: AppModel, launch: SessionState.LaunchKind) async -> OnboardingResult? {
        guard shouldRun(settings: app.settings, launch: launch), let dialogs = app.dialogs else { return nil }
        let steps = pendingSteps(completed: app.settings[AppSettings.Keys.uiOnboardingCompletedSteps])
        var tips = app.settings[AppSettings.Keys.uiDismissedTips]
        tips.append(shownTipID)
        _ = app.stores.settings.set(tips, for: AppSettings.Keys.uiDismissedTips)
        Log.app.notice("First-run assistant with \(steps.count, privacy: .public) steps")
        let status = await app.services.privacy.fullDiskAccessStatus()
        let result = await dialogs.showOnboarding(OnboardingRequest(steps: steps, fullDiskAccess: status))
        let completed = Set(app.settings[AppSettings.Keys.uiOnboardingCompletedSteps]).union(result.completedSteps.map(\.rawValue))
        _ = app.stores.settings.set(completed.sorted(), for: AppSettings.Keys.uiOnboardingCompletedSteps)
        return result
    }
}
