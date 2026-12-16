import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The Help menu (MAC-G071 … MAC-G084, D-70).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct HelpCommandsTests {
    private func setup() async throws -> CommandFixture {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        return fixture
    }

    @Test func theHelpPanelsOpen() async throws {
        let fixture = try await setup()
        for command: CommandID in [.helpMacExplorerHelp, .helpKeyboardShortcuts, .helpComingFromWindows, .helpWhatsNew, .helpCollectDiagnostics] {
            #expect(fixture.state(command).isEnabled, "\(command)")
            #expect(await fixture.perform(command) == .performed)
        }
        #expect(fixture.panels.calls == ["help:-", "keyboardShortcuts", "comingFromWindows", "whatsNew", "diagnostics"])
        await fixture.perform(.helpShortcutDiagnostics)
        #expect(fixture.dialogs.callNames == ["showShortcutDiagnostics"])
        fixture.environment.panels = nil
        #expect(!fixture.state(.helpMacExplorerHelp).isEnabled)
    }

    /// MAC-G084: a "?" button sends its topic as `.string(anchor)` (ContextHelp.payload(for:))
    /// and Help opens on that topic; the Help menu (no payload) opens the start page.
    @Test func aQuestionMarkButtonOpensItsTopic() async throws {
        let fixture = try await setup()
        #expect(fixture.state(.helpMacExplorerHelp, payload: .string("settings-view")).isEnabled)
        #expect(await fixture.perform(.helpMacExplorerHelp, payload: .string("settings-view")) == .performed)
        #expect(await fixture.perform(.helpMacExplorerHelp, payload: .string("properties-security")) == .performed)
        #expect(await fixture.perform(.helpMacExplorerHelp) == .performed)
        #expect(await fixture.perform(.helpMacExplorerHelp, payload: .string("  ")) == .performed)
        #expect(fixture.panels.calls == ["help:settings-view", "help:properties-security", "help:-", "help:-"])
    }

    @Test func setUpShowsEveryStepAndRemembersTheCompletedOnes() async throws {
        let fixture = try await setup()
        fixture.dialogs.onboardingResult = OnboardingResult(completedSteps: [.welcome, .fullDiskAccess])
        #expect(await fixture.perform(.helpSetUp) == .performed)
        guard case .showOnboarding(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the onboarding")
            return
        }
        #expect(request.steps == OnboardingStep.allCases)
        try await fixture.waitForSetting(AppSettings.Keys.uiOnboardingCompletedSteps, ["fullDiskAccess", "welcome"])
    }

    @Test func uninstallListsTheStepsAndQuitsAfterTheSummary() async throws {
        let fixture = try await setup()
        fixture.dialogs.alertResponse = { request in
            request.buttons.contains { $0.id == "uninstall" } ? AlertResponse(buttonID: "uninstall", suppressesFutureAlerts: true) : AlertResponse(buttonID: "ok")
        }
        #expect(await fixture.perform(.helpUninstall) == .performed)
        #expect(fixture.tools.calls == ["uninstall:true:true"], "“Also remove my data” was checked")
        let options = try #require(fixture.tools.state.current.uninstallOptions.first)
        #expect(options.removesKeychainItems, "D-70: with “Also remove my data” MacExplorer's own saved passwords go too")
        #expect(options.steps.contains(.removeKeychainItems) && options.steps.contains(.removeUserData))
        guard case .showAlert(let confirmation)? = fixture.dialogs.calls.first, case .showAlert(let summary)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation and the summary")
            return
        }
        #expect(confirmation.message == CommandTexts.uninstallQuestion)
        #expect(confirmation.buttons.first?.id == "cancel", "Cancel is the default")
        #expect(confirmation.suppressionTitle == CommandTexts.alsoRemoveDataTitle)
        #expect(confirmation.informativeText?.contains("•") == true)
        // The steps of the check box are listed separately, after the steps that always run.
        let detail = try #require(confirmation.informativeText)
        let optionalHeader = try #require(detail.range(of: CommandTexts.alsoRemoveDataSteps))
        #expect(detail[..<optionalHeader.lowerBound].contains(IntegrationResetStep.restoreFolderHandler.title))
        #expect(!detail[..<optionalHeader.lowerBound].contains(IntegrationResetStep.removeKeychainItems.title))
        #expect(detail[optionalHeader.upperBound...].contains(IntegrationResetStep.removeUserData.title))
        #expect(detail[optionalHeader.upperBound...].contains(IntegrationResetStep.removeKeychainItems.title))
        #expect(summary.message == CommandTexts.uninstallDone)
        #expect(fixture.actions.calls == ["terminate"])
    }

    @Test func cancellingUninstallChangesNothing() async throws {
        let fixture = try await setup()
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.helpUninstall) == .cancelled)
        #expect(fixture.tools.calls.isEmpty && fixture.actions.calls.isEmpty)
    }

    /// D-70: without "Also remove my data" the saved passwords stay, like the data.
    @Test func uninstallWithoutRemovingDataKeepsTheKeychainItems() async throws {
        let fixture = try await setup()
        fixture.dialogs.alertResponse = { request in
            request.buttons.contains { $0.id == "uninstall" } ? AlertResponse(buttonID: "uninstall", suppressesFutureAlerts: false) : AlertResponse(buttonID: "ok")
        }
        #expect(await fixture.perform(.helpUninstall) == .performed)
        let options = try #require(fixture.tools.state.current.uninstallOptions.first)
        #expect(!options.removesUserData && !options.removesKeychainItems)
        #expect(!options.steps.contains(.removeKeychainItems))
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.alsoRemoveDataSteps == "Mit „Auch meine Daten entfernen“:")
        }
    }
}

/// The debug menu (VIEWS-G285, MAC-G074).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct DebugCommandsTests {
    @Test func renderSnapshotAndModelStateWriteIntoTheDiagnosticsFolder() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        #expect(await fixture.perform(.debugRenderSnapshot) == .performed)
        #expect(await fixture.perform(.debugDumpModelState) == .performed)
        #expect(fixture.actions.calls == ["snapshot:\(window.id)"])
        let folder = DebugCommands.diagnosticsFolder(in: fixture.app)
        #expect(folder.commandPath.hasPrefix(fixture.temp.url.commandPath), "inside the test store directory")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
        #expect(files.count == 2)
        #expect(files.contains { $0.hasSuffix(".png") } && files.contains { $0.hasSuffix(".txt") })
        try await eventuallyOnMain("both files open") { fixture.fakes.applications.opened.count == 2 }
        let dump = DebugCommands.modelStateDump(of: fixture.app)
        #expect(dump.contains("Windows: 1"))
        #expect(dump.contains(window.id.uuidString))
    }

    @Test func timestampsAreFileNameSafe() {
        let date = Date(timeIntervalSince1970: 0)
        let stamp = DebugCommands.timestamp(date)
        #expect(!stamp.contains(":") && !stamp.contains("/"))
        #expect(stamp.count == "1970-01-01 00.00.00".count)
    }

    @Test func performanceHUDToggles() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        #expect(!fixture.state(.debugPerformanceHUD).isChecked)
        await fixture.perform(.debugPerformanceHUD)
        #expect(fixture.state(.debugPerformanceHUD).isChecked)
        #expect(fixture.panels.calls == ["hud:true"])
    }

    @Test func resetAllSettingsConfirmsAndRelaunches() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        try await fixture.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.debugResetAllSettings) == .cancelled)
        #expect(fixture.actions.calls.isEmpty)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "reset") }
        #expect(await fixture.perform(.debugResetAllSettings) == .performed)
        #expect(fixture.actions.calls == ["relaunch"])
        try await fixture.waitForSetting(AppSettings.Keys.viewShowHiddenItems, AppSettings.Keys.viewShowHiddenItems.defaultValue)
    }
}
