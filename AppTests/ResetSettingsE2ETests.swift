import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Reset All Settings when ⌥ is held at launch (MAC-G074).
    @Suite(.timeLimit(.minutes(2))) struct ResetSettingsE2ETests {
        /// Answers the app's alerts from a script and records the questions.
        final class ScriptedAlerts {
            var answers: [String]
            private(set) var questions: [AlertRequest] = []
            var relaunches = 0

            init(_ answers: [String] = []) {
                self.answers = answers
            }

            func install(in environment: AppEnvironment) {
                environment.alertOverride = { [unowned self] request, _ in
                    self.questions.append(request)
                    return AlertResponse(buttonID: self.answers.isEmpty ? AlertButton.cancel.id : self.answers.removeFirst())
                }
            }
        }

        @Test func holdingOptionAtLaunchOffersTheReset() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.viewShowHiddenItems, true)
            let alerts = ScriptedAlerts(["startNormally"])
            alerts.install(in: fixture.environment)
            #expect(!(await ResetSettingsFlow.askAtLaunch(in: fixture.environment) { alerts.relaunches += 1 }))
            #expect(alerts.questions.map(\.message) == [ResetSettingsFlow.launchQuestion().message], "Start Normally asks nothing more")

            alerts.answers = [ResetSettingsFlow.resetAtLaunchButtonID, AlertButton.cancel.id]
            #expect(!(await ResetSettingsFlow.askAtLaunch(in: fixture.environment) { alerts.relaunches += 1 }))
            #expect(alerts.questions.last?.message == ResetSettingsFlow.confirmation().message, "Reset… asks for confirmation")
            #expect(fixture.app.settings[AppSettings.Keys.viewShowHiddenItems], "Cancel changes nothing")
            #expect(alerts.relaunches == 0)

            alerts.answers = [ResetSettingsFlow.resetAtLaunchButtonID, ResetSettingsFlow.resetButtonID]
            #expect(await ResetSettingsFlow.askAtLaunch(in: fixture.environment) { alerts.relaunches += 1 })
            #expect(alerts.relaunches == 1)
            try await eventuallyOnMain(timeout: .seconds(5), "the settings are back to their defaults") {
                !fixture.app.settings[AppSettings.Keys.viewShowHiddenItems]
            }
        }

        @Test func theQuestionsAreLocalized() {
            let english = LocalizationOverride.withLanguage("en") { (ResetSettingsFlow.launchQuestion(), ResetSettingsFlow.confirmation()) }
            #expect(english.0.message == "Start with default settings?")
            #expect(english.0.buttons.map(\.title) == ["Start Normally", "Reset…"])
            #expect(english.0.buttons.first?.role == .default, "Start Normally is the default button")
            #expect(english.1.buttons.first?.id == AlertButton.cancel.id)
            let german = LocalizationOverride.withLanguage("de") { (ResetSettingsFlow.launchQuestion(), ResetSettingsFlow.confirmation()) }
            #expect(german.0.message == "Mit Standardeinstellungen starten?")
            #expect(german.0.buttons.map(\.title) == ["Normal starten", "Zurücksetzen\u{00A0}…"])
            #expect(german.1.message == "Alle Einstellungen zurücksetzen?")
            #expect(german.0.informativeText?.contains("Wahltaste") == true)
        }
    }
}
