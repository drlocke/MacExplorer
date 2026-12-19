import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// Check for Updates… and the automatic daily check (MAC-G070).
///
/// Nothing is contacted before the user allowed it: at the first normal launch (after the
/// first-run assistant) one question asks whether MacExplorer may check once a day
/// (`advanced.checkForUpdates`, also in Settings ▸ Advanced). A newer release is offered in an
/// alert with Install and Relaunch, Remind Me Later (no automatic offer for a day) and Skip This
/// Version (automatic checks never offer it again; Check for Updates… still does). Installing
/// downloads, verifies and stages the new copy while the app keeps running, then quits; a helper
/// replaces the app (or runs Homebrew for a cask installation) and opens it again.
final class UpdateCommands: CommandHandler {
    let environment: CommandEnvironment
    /// The time between automatic checks, and how long Remind Me Later waits.
    static let checkInterval: TimeInterval = 24 * 60 * 60
    /// How often the scheduler looks whether a check is due.
    static let schedulerTick: Duration = .seconds(60 * 60)
    /// The longest release notes shown in the offer.
    static let releaseNotesLimit = 1_200

    /// Whether a check or an installation is running (they never overlap).
    private(set) var isBusy = false
    /// The automatic checks of ``startAutomaticChecks(in:)``.
    private var scheduler: Task<Void, Never>?
    /// The clock; tests inject it.
    var now: () -> Date = { Date() }

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [.appCheckForUpdates]

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        guard command == .appCheckForUpdates else { return .disabled }
        guard let updates = environment.updates, updates.supportsUpdates else {
            var state = CommandState.disabled
            state.isHidden = true
            return state
        }
        return .enabledIf(context.app.dialogs != nil && !isBusy)
    }

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        guard command == .appCheckForUpdates else { return .unhandled }
        guard environment.updates?.supportsUpdates == true, context.app.dialogs != nil, !isBusy else { return .unavailable }
        await check(in: context.app, manual: true)
        return .performed
    }

    // MARK: Automatic checks

    /// Asks once whether MacExplorer may check automatically, then checks whenever a check is
    /// due (daily) while the app runs. Both wait for a browser window, so a launch at login
    /// without one shows no alert. Only the app calls it, for a normal launch.
    func startAutomaticChecks(in app: AppModel) {
        guard scheduler == nil, environment.updates?.supportsUpdates == true else { return }
        scheduler = Task { [weak self, weak app] in
            while !Task.isCancelled {
                guard let self, let app else { return }
                await self.tick(in: app)
                try? await Task.sleep(for: Self.schedulerTick)
            }
        }
    }

    /// One look of the scheduler: the question first, then a due check, each with a window.
    func tick(in app: AppModel) async {
        guard app.targetWindow != nil, !isBusy else { return }
        if !app.settings[AppSettings.Keys.uiUpdatesAsked] {
            await askForConsentIfNeeded(in: app)
            await app.settle(AppSettings.Keys.uiUpdatesAsked, at: true)
        }
        if isDue(in: app) { await check(in: app, manual: false) }
    }

    /// Stops the automatic checks.
    func stopAutomaticChecks() {
        scheduler?.cancel()
        scheduler = nil
    }

    /// The one-time question about automatic checks (`ui.updates.asked`).
    func askForConsentIfNeeded(in app: AppModel) async {
        guard !app.settings[AppSettings.Keys.uiUpdatesAsked], let dialogs = app.dialogs else { return }
        let request = AlertRequest(message: CommandTexts.updateConsentQuestion, informativeText: CommandTexts.updateConsentDetail,
                                   buttons: [AlertButton(id: "allow", title: CommandTexts.updateConsentAllow, role: .default),
                                             AlertButton(id: "cancel", title: CommandTexts.updateConsentDeny, role: .cancel)])
        let answer = await dialogs.showAlert(request, anchor: anchor(in: app))
        app.set(true, for: AppSettings.Keys.uiUpdatesAsked)
        app.set(answer.buttonID == "allow", for: AppSettings.Keys.advancedCheckForUpdates)
        Log.app.notice("Automatic update checks \(answer.buttonID == "allow" ? "allowed" : "declined", privacy: .public)")
    }

    /// Whether an automatic check is due: allowed, a day after the last one and after Remind Me Later.
    func isDue(in app: AppModel) -> Bool {
        let settings = app.settings, time = now().timeIntervalSince1970
        return settings[AppSettings.Keys.advancedCheckForUpdates]
            && time >= settings[AppSettings.Keys.uiUpdatesLastCheck] + Self.checkInterval
            && time >= settings[AppSettings.Keys.uiUpdatesRemindAfter]
    }

    // MARK: Checking and installing

    /// Checks GitHub and offers a newer release. A manual check also offers a skipped version
    /// and tells when the copy is up to date or the check failed; an automatic one stays silent
    /// then.
    func check(in app: AppModel, manual: Bool) async {
        guard let updates = environment.updates, updates.supportsUpdates, let dialogs = app.dialogs, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        if !manual {
            let time = now().timeIntervalSince1970
            app.set(time, for: AppSettings.Keys.uiUpdatesLastCheck)
            await app.settle(AppSettings.Keys.uiUpdatesLastCheck, at: time)
        }
        let current = updates.currentVersion ?? "?"
        let found: AvailableUpdate?
        do throws(UpdateFailure) {
            found = try await updates.availableUpdate()
        } catch {
            Log.app.error("Update check failed: \(String(describing: error.reason), privacy: .public) \(error.detail ?? "", privacy: .public)")
            if manual { await showFailure(error, message: CommandTexts.updateCheckFailed, update: nil, in: app) }
            return
        }
        guard let update = found else {
            if manual {
                let request = AlertRequest(message: CommandTexts.updateUpToDate, informativeText: CommandTexts.updateUpToDateDetail(current))
                _ = await dialogs.showAlert(request, anchor: anchor(in: app))
            }
            return
        }
        let version = update.version.description
        if !manual, app.settings[AppSettings.Keys.uiUpdatesSkippedVersion] == version { return }
        Log.app.notice("Update \(version, privacy: .public) available (running \(current, privacy: .public))")
        let installation = await updates.installation()
        let answer = await dialogs.showAlert(offer(update, current: current, installation: installation), anchor: anchor(in: app))
        switch answer.buttonID {
        case "install":
            await install(update, with: updates, in: app)
        case "skip":
            app.set(version, for: AppSettings.Keys.uiUpdatesSkippedVersion)
        default:
            app.set(now().timeIntervalSince1970 + Self.checkInterval, for: AppSettings.Keys.uiUpdatesRemindAfter)
        }
    }

    /// The offer: the versions, how the update installs and the release notes.
    func offer(_ update: AvailableUpdate, current: String, installation: UpdateInstallation) -> AlertRequest {
        var detail: String
        switch installation {
        case .homebrew: detail = CommandTexts.updateAvailableHomebrew(current: current)
        case .diskImage: detail = CommandTexts.updateAvailableDiskImage(current: current)
        }
        let notes = Self.plainReleaseNotes(update.releaseNotes)
        if !notes.isEmpty { detail += "\n\n" + CommandTexts.updateWhatsNew + "\n" + notes }
        return AlertRequest(message: CommandTexts.updateAvailable(update.version.description), informativeText: detail,
                            buttons: [AlertButton(id: "install", title: CommandTexts.updateInstall, role: .default),
                                      AlertButton(id: "later", title: CommandTexts.updateRemindLater, role: .cancel),
                                      AlertButton(id: "skip", title: CommandTexts.updateSkip)])
    }

    /// The release notes as plain text: Markdown headings and emphasis removed, list items as
    /// bullets, shortened to ``releaseNotesLimit`` characters.
    static func plainReleaseNotes(_ markdown: String) -> String {
        var lines: [String] = []
        for raw in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("---") { break }
            if line.hasPrefix("#") { continue }
            if line.hasPrefix("- ") || line.hasPrefix("* ") { line = "• " + line.dropFirst(2) }
            line = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            if line.isEmpty, lines.last?.isEmpty ?? true { continue }
            lines.append(line)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        let text = lines.joined(separator: "\n")
        guard text.count > releaseNotesLimit else { return text }
        let cut = text.prefix(releaseNotesLimit)
        return String(cut[..<(cut.lastIndex(of: "\n") ?? cut.endIndex)]) + "\n…"
    }

    /// Downloads, verifies and stages the update, starts the installer and quits.
    private func install(_ update: AvailableUpdate, with updates: any UpdateControlling, in app: AppModel) async {
        app.feedback.report(CommandTexts.updateDownloading(update.version.description), category: .navigation, kind: .information,
                            windowID: app.targetWindow?.id, beep: false)
        do throws(UpdateFailure) {
            try await updates.install(update)
        } catch {
            Log.app.error("Update failed: \(String(describing: error.reason), privacy: .public) \(error.detail ?? "", privacy: .public)")
            await showFailure(error, message: CommandTexts.updateInstallFailed, update: update, in: app)
            return
        }
        Log.app.notice("Quitting to install \(update.version.description, privacy: .public)")
        environment.application.terminate()
    }

    /// An error alert; with a release, it offers the release page.
    private func showFailure(_ failure: UpdateFailure, message: String, update: AvailableUpdate?, in app: AppModel) async {
        guard let dialogs = app.dialogs else { return }
        var buttons = [AlertButton.ok]
        if update != nil { buttons.append(AlertButton(id: "releasePage", title: CommandTexts.updateOpenReleasePage)) }
        let request = AlertRequest(message: message, informativeText: CommandTexts.updateFailure(failure), buttons: buttons, style: .warning)
        let answer = await dialogs.showAlert(request, anchor: anchor(in: app))
        if answer.buttonID == "releasePage", let update { environment.updates?.openReleasePage(update) }
    }

    /// A sheet on the front window, or an app-modal alert without one.
    private func anchor(in app: AppModel) -> DialogAnchor {
        DialogAnchor(windowID: app.targetWindow?.id)
    }
}
