import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// MAC-G032: turning on `integrations.finder.addPinsToFinderSidebar` runs the Finder sidebar
/// self-test (insert a temporary item, re-read, remove it). When it fails, the setting turns
/// itself off again and "Finder’s sidebar can’t be changed on this Mac." is shown. The test runs
/// only when the user turns the setting on, not at launch.
final class FinderSidebarSetting {
    private let environment: CommandEnvironment
    private weak var app: AppModel?
    private var token: ObserverToken?
    private var lastValue = false
    /// The running self-test, if any (tests wait for it).
    private(set) var selfTestTask: Task<Void, Never>?

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// Starts following the setting; the value at launch is trusted (its test passed before).
    func start(in app: AppModel) {
        self.app = app
        lastValue = app.settings[AppSettings.Keys.integrationsFinderAddPinsToFinderSidebar]
        token = app.observeSettings([AppSettings.Keys.integrationsFinderAddPinsToFinderSidebar.name]) { [weak self] in
            self?.settingChanged()
        }
    }

    private func settingChanged() {
        guard let app else { return }
        let isOn = app.settings[AppSettings.Keys.integrationsFinderAddPinsToFinderSidebar]
        defer { lastValue = isOn }
        guard isOn, !lastValue else { return }
        selfTestTask = Task { [weak self] in await self?.runSelfTest() }
    }

    private func runSelfTest() async {
        guard let app else { return }
        let passed = await environment.finderSidebar?.selfTest() ?? false
        guard !passed else { return }
        Log.app.notice("Finder sidebar self-test failed; the pin mirroring stays off")
        app.set(false, for: AppSettings.Keys.integrationsFinderAddPinsToFinderSidebar)
        let message = FinderSidebarWriter.selfTestFailedMessage
        if let dialogs = app.dialogs {
            _ = await dialogs.showAlert(AlertRequest(message: message, buttons: [.ok], style: .warning), anchor: .window(app.keyWindow?.id))
        } else {
            app.feedback.report(message, category: .feedback, kind: .error, windowID: app.keyWindow?.id, beep: true)
        }
    }
}
