import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation

/// The Help menu (MAC-G071 … MAC-G084, MENUS-G2 … MENUS-G6, D-70): MacExplorer Help, Keyboard
/// Shortcuts, Shortcut Diagnostics…, Coming from Windows, What's New, Set Up MacExplorer…,
/// Collect Diagnostics… and Uninstall MacExplorer….
final class HelpCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .helpMacExplorerHelp, .helpKeyboardShortcuts, .helpShortcutDiagnostics, .helpComingFromWindows, .helpWhatsNew, .helpSetUp,
        .helpCollectDiagnostics, .helpUninstall,
    ]

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        switch command {
        case .helpMacExplorerHelp, .helpKeyboardShortcuts, .helpComingFromWindows, .helpWhatsNew, .helpCollectDiagnostics:
            return .enabledIf(environment.panels != nil)
        case .helpShortcutDiagnostics, .helpSetUp:
            return .enabledIf(context.app.dialogs != nil)
        case .helpUninstall:
            return .enabledIf(environment.tools != nil && context.app.dialogs != nil)
        default:
            return .disabled
        }
    }

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .helpMacExplorerHelp:
            // MAC-G084: a "?" button names its topic (`.string(anchor)`, ContextHelp.payload(for:));
            // the Help menu opens the start page.
            environment.panels?.showHelp(anchor: Self.helpAnchor(in: context))
        case .helpKeyboardShortcuts:
            environment.panels?.showKeyboardShortcuts()
        case .helpShortcutDiagnostics:
            app.dialogs?.showShortcutDiagnostics()
        case .helpComingFromWindows:
            environment.panels?.showComingFromWindows()
        case .helpWhatsNew:
            environment.panels?.showWhatsNew()
        case .helpSetUp:
            return await setUp(in: context)
        case .helpCollectDiagnostics:
            environment.panels?.showCollectDiagnostics()
        case .helpUninstall:
            return await uninstall(in: context)
        default:
            return .unhandled
        }
        return .performed
    }

    /// The help topic a "?" button asks for (its `.string` payload), `nil` for the start page.
    static func helpAnchor(in context: CommandContext) -> String? {
        guard case .string(let anchor)? = context.payload else { return nil }
        let trimmed = anchor.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The uninstall steps (MAC-G076, D-70): the integration resets always; with "Also remove my
    /// data" also the user's data and the passwords MacExplorer saved in the Keychain itself (disk
    /// image and volume passwords; network passwords are shared with Finder and stay).
    nonisolated static func uninstallOptions(removesData: Bool) -> IntegrationResetOptions {
        IntegrationResetOptions(removesUserData: removesData, removesKeychainItems: removesData, movesAppToTrash: true)
    }

    /// Set Up MacExplorer… (DEV-199, MAC-G030): the onboarding with every step; the completed
    /// steps are remembered.
    private func setUp(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let dialogs = app.dialogs else { return .unavailable }
        let status = await app.services.privacy.fullDiskAccessStatus()
        let result = await dialogs.showOnboarding(OnboardingRequest(steps: OnboardingStep.allCases, fullDiskAccess: status))
        let completed = Set(app.settings[AppSettings.Keys.uiOnboardingCompletedSteps]).union(result.completedSteps.map(\.rawValue))
        app.set(completed.sorted(), for: AppSettings.Keys.uiOnboardingCompletedSteps)
        return .performed
    }

    /// Uninstall MacExplorer… (MAC-G076, D-70): the confirmation lists every step, those of "Also
    /// remove my data" (the check box) separately; the summary reports each step; the app then
    /// quits from the Trash.
    private func uninstall(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let tools = environment.tools, let dialogs = app.dialogs else { return .unavailable }
        let always = Self.uninstallOptions(removesData: false).steps
        let steps = always.map { "• " + $0.title }.joined(separator: "\n")
        let optional = Self.uninstallOptions(removesData: true).steps.filter { !always.contains($0) }.map { "• " + $0.title }.joined(separator: "\n")
        let detail = steps + "\n\n" + CommandTexts.alsoRemoveDataSteps + "\n" + optional
        let request = AlertRequest(message: CommandTexts.uninstallQuestion, informativeText: detail, buttons: [
            AlertButton(id: "cancel", title: AlertButton.cancel.title, role: .default),
            AlertButton(id: "uninstall", title: CommandTexts.uninstallButton, role: .destructive),
        ], style: .warning, suppressionTitle: CommandTexts.alsoRemoveDataTitle)
        let answer = await dialogs.showAlert(request, anchor: context.dialogAnchor)
        guard answer.buttonID == "uninstall" else { return .cancelled }
        let options = Self.uninstallOptions(removesData: answer.suppressesFutureAlerts)
        let report = await tools.uninstall(options)
        let succeeded = report.succeeded
        let lines = report.summaryLines
        _ = await dialogs.showAlert(AlertRequest(message: succeeded ? CommandTexts.uninstallDone : CommandTexts.uninstallPartial,
                                                 informativeText: lines.joined(separator: "\n"), buttons: [.ok],
                                                 style: succeeded ? .informational : .warning), anchor: context.dialogAnchor)
        environment.application.terminate()
        return .performed
    }
}

/// The hidden debug menu (plan §4.7, VIEWS-G285, MAC-G074): Render Window Snapshot, Dump Model
/// State, Performance HUD and Reset All Settings…. The files go into `<stores directory>/Diagnostics`
/// and open with their default apps.
final class DebugCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [.debugRenderSnapshot, .debugDumpModelState, .debugPerformanceHUD, .debugResetAllSettings]

    /// The folder of the debug files.
    static func diagnosticsFolder(in app: AppModel) -> URL {
        app.stores.environment.directory.url.appending(component: "Diagnostics", directoryHint: .isDirectory)
    }

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        switch command {
        case .debugRenderSnapshot:
            return .enabledIf(context.window != nil)
        case .debugDumpModelState:
            return .enabled
        case .debugPerformanceHUD:
            guard let panels = environment.panels else { return .disabled }
            return .toggle(panels.isPerformanceHUDVisible)
        case .debugResetAllSettings:
            return .enabledIf(context.app.dialogs != nil)
        default:
            return .disabled
        }
    }

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .debugRenderSnapshot:
            guard let window = context.window, let data = environment.application.snapshotPNG(windowID: window.id) else { return .unavailable }
            return await writeAndOpen(data, name: CommandTexts.snapshotFileName, pathExtension: "png", in: context)
        case .debugDumpModelState:
            return await writeAndOpen(Data(Self.modelStateDump(of: app).utf8), name: CommandTexts.modelStateFileName, pathExtension: "txt", in: context)
        case .debugPerformanceHUD:
            guard let panels = environment.panels else { return .unavailable }
            panels.setPerformanceHUDVisible(!panels.isPerformanceHUDVisible)
        case .debugResetAllSettings:
            return await resetAllSettings(in: context)
        default:
            return .unhandled
        }
        return .performed
    }

    /// A text dump of the windows, tabs, jobs, volumes and changed settings (diagnostics only;
    /// paths are included because the file stays on this Mac).
    static func modelStateDump(of app: AppModel) -> String {
        var lines = ["MacExplorer model state", ""]
        lines.append("Windows: \(app.windows.count), key: \(app.keyWindowID?.uuidString ?? "-")")
        for window in app.windows {
            lines.append("Window \(window.id.uuidString): \(window.tabs.count) tabs, active \(window.activeTab?.id.uuidString ?? "-")")
            for tab in window.tabs {
                let state = tab.directory.map { String(describing: $0.loadState) } ?? "released"
                lines.append("  Tab \(tab.id.uuidString): \(app.editText(for: tab.location)) · \(tab.contents.snapshot.items.count) items · "
                             + "\(tab.selection.count) selected · history \(tab.history.back.count)/\(tab.history.forward.count) · \(state)")
            }
        }
        lines.append("")
        lines.append("Jobs: \(app.operations.jobs.count), active: \(app.operations.activeJobs.count)")
        for job in app.operations.jobs { lines.append("  \(job.id.uuidString): \(job.progress.kind.rawValue) · \(job.statusText)") }
        lines.append("")
        lines.append("Volumes: \(app.volumes.volumes.count)")
        for volume in app.volumes.volumes { lines.append("  \(volume.name) at \(volume.mountPoint.commandPath) (\(volume.kind.rawValue))") }
        lines.append("")
        lines.append("Stored settings:")
        for (key, value) in app.stores.settings.storedSettings.values.sorted(by: { $0.key < $1.key }) {
            lines.append("  \(key) = \(value)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Writes a debug file off the main actor and opens it.
    private func writeAndOpen(_ data: Data, name: String, pathExtension: String, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let folder = Self.diagnosticsFolder(in: app)
        let stamp = Self.timestamp(Date())
        let url = FileNameCodec.appending(displayName: "\(name) \(stamp).\(pathExtension)", to: folder)
        let written: Result<Void, ExplorerError> = await Task.detached {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
                return .success(())
            } catch {
                return .failure(ExplorerError(error, url: url))
            }
        }.value
        if case .failure(let error) = written {
            context.report(error)
            return .performed
        }
        Log.app.info("Wrote \(name, privacy: .public) to \(url.path, privacy: .private)")
        await app.openIntents.openFiles([url], window: context.window)
        return .performed
    }

    /// "2026-09-29 14.03.07" (file-name safe).
    nonisolated static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return formatter.string(from: date)
    }

    /// Reset All Settings… (MAC-G074): the default rows (settings and shortcuts, folder views)
    /// after a confirmation; backups are written first and the app relaunches.
    private func resetAllSettings(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let dialogs = app.dialogs else { return .unavailable }
        let request = AlertRequest(message: CommandTexts.resetAllSettingsQuestion, informativeText: CommandTexts.resetAllSettingsDetail, buttons: [
            AlertButton(id: "cancel", title: AlertButton.cancel.title, role: .default),
            AlertButton(id: "reset", title: CommandTexts.resetButton, role: .destructive),
        ], style: .warning)
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "reset" else { return .cancelled }
        _ = app.stores.resetAll(.defaultSelection)
        environment.application.relaunch()
        return .performed
    }
}
