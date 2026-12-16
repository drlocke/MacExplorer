import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerStores
import Foundation

/// Reset All Settings at launch (MAC-G074): the question when ⌥ is held while MacExplorer opens
/// and its confirmation. Confirming resets the default selection of the Settings sheet
/// (settings, keyboard shortcuts, command bar, folder views; a backup is written first) and
/// relaunches. Debug ▸ Reset All Settings… is ExplorerCommands' `DebugCommands`; the check-box
/// sheet of Settings ▸ Advanced belongs to the Settings window of DialogsUI.
enum ResetSettingsFlow {
    /// The identifier of the confirmation's Reset and Relaunch button.
    static let resetButtonID = "reset"
    /// The identifier of the launch question's Reset… button.
    static let resetAtLaunchButtonID = "resetAtLaunch"

    /// "Reset all settings?" with Cancel (default) and Reset and Relaunch.
    static func confirmation() -> AlertRequest {
        AlertRequest(message: loc("reset.question"), informativeText: loc("reset.detail"),
                     buttons: [.cancel, AlertButton(id: resetButtonID, title: loc("reset.button"), role: .destructive)], style: .warning)
    }

    /// "Start with default settings?" with Start Normally (default) and Reset….
    static func launchQuestion() -> AlertRequest {
        AlertRequest(message: loc("launch.defaultSettings.question"), informativeText: loc("launch.defaultSettings.detail"),
                     buttons: [AlertButton(id: "startNormally", title: loc("launch.defaultSettings.startNormally"), role: .default),
                               AlertButton(id: resetAtLaunchButtonID, title: loc("launch.defaultSettings.reset"), role: .normal)],
                     style: .informational)
    }

    /// Asks for confirmation; on Reset and Relaunch resets the default selection and relaunches.
    /// Returns whether the settings were reset.
    static func confirmAndReset(in environment: AppEnvironment, anchor: DialogAnchor, relaunch: () -> Void) async -> Bool {
        guard await environment.showAlert(confirmation(), anchor: anchor).buttonID == resetButtonID else { return false }
        environment.stores.resetAll(.defaultSelection)
        Log.app.notice("All settings were reset; relaunching")
        relaunch()
        return true
    }

    /// ⌥ held at launch: asks whether to start with default settings; Reset… leads to the
    /// confirmation. Returns whether the settings were reset (the app relaunches).
    static func askAtLaunch(in environment: AppEnvironment, relaunch: () -> Void) async -> Bool {
        guard await environment.showAlert(launchQuestion(), anchor: .window(nil)).buttonID == resetAtLaunchButtonID else { return false }
        return await confirmAndReset(in: environment, anchor: .window(nil), relaunch: relaunch)
    }
}

/// Relaunches the app (Reset All Settings, `--reset-settings`; MAC-G074).
enum Relauncher {
    /// Opens a new instance of this app without the reset argument, then quits this one.
    static func relaunch(arguments: [String] = CommandLine.arguments) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = Array(arguments.dropFirst()).filter { $0 != LaunchArguments.resetSettings } + [LaunchArguments.relaunchedAfterReset]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if let error { Log.app.error("Relaunching failed: \(error.localizedDescription, privacy: .public)") }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

/// Quit protection (OPS-049): quitting while file operations run asks first (Cancel is the
/// default button); Quit Anyway cancels the jobs cleanly (their journals end as cancelled) and
/// quits once they stopped or after ``cancelTimeout``.
enum QuitProtection {
    /// How long Quit Anyway waits for cancelled jobs to finish.
    static let cancelTimeout: Duration = .seconds(5)
    /// The identifier of the Quit Anyway button.
    static let quitButtonID = "quit"

    /// The reply of `applicationShouldTerminate(_:)` for the environment's operations.
    static func terminateReply(for environment: AppEnvironment, reply: @escaping (Bool) -> Void) -> NSApplication.TerminateReply {
        let app = environment.app
        return terminateReply(
            activeJobCount: app.operations.activeJobs.count,
            ask: { request in await environment.showAlert(request, anchor: .window(nil)) },
            stopJobs: {
                app.operations.cancelAll()
                let deadline = ContinuousClock.now.advanced(by: cancelTimeout)
                while app.operations.hasActiveJobs, ContinuousClock.now < deadline {
                    try? await Task.sleep(for: .milliseconds(50))
                }
            },
            reply: reply
        )
    }

    /// The reply for `activeJobCount` running jobs: now without jobs, later after the question
    /// otherwise; `reply` receives whether to quit.
    static func terminateReply(activeJobCount: Int, ask: @escaping (AlertRequest) async -> AlertResponse, stopJobs: @escaping () async -> Void,
                               reply: @escaping (Bool) -> Void) -> NSApplication.TerminateReply {
        guard activeJobCount > 0 else { return .terminateNow }
        Task {
            let answer = await ask(alert(runningJobs: activeJobCount))
            guard answer.buttonID == quitButtonID else {
                reply(false)
                return
            }
            await stopJobs()
            reply(true)
        }
        return .terminateLater
    }

    /// "2 file operations are still in progress. If you quit now, they will be stopped." with
    /// Cancel (default) and Quit Anyway.
    static func alert(runningJobs count: Int) -> AlertRequest {
        AlertRequest(message: loc("quit.runningOperations \(count)"),
                     buttons: [.cancel, AlertButton(id: quitButtonID, title: loc("quit.quitAnyway"), role: .destructive)], style: .warning)
    }
}
