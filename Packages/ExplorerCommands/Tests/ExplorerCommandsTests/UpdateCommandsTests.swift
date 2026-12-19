import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// A scripted ``UpdateControlling``.
final class FakeUpdater: UpdateControlling {
    var supportsUpdates = true
    var currentVersion: String? = "1.0.3"
    var installationKind: UpdateInstallation = .diskImage
    var result: Result<AvailableUpdate?, UpdateFailure> = .success(nil)
    var installError: UpdateFailure?
    private(set) var calls: [String] = []

    func installation() async -> UpdateInstallation { installationKind }

    func availableUpdate() async throws(UpdateFailure) -> AvailableUpdate? {
        calls.append("check")
        return try result.get()
    }

    func install(_ update: AvailableUpdate) async throws(UpdateFailure) {
        calls.append("install \(update.version)")
        if let installError { throw installError }
    }

    func openReleasePage(_ update: AvailableUpdate) { calls.append("releasePage") }

    static func release(_ version: String = "1.1.0", notes: String = "### Fixed\n\n- **One** fix.\n\n---\n\nRequires macOS 26.") -> AvailableUpdate {
        let base = URL(string: "https://example.invalid/")!
        return AvailableUpdate(version: AppVersion(version)!, releaseNotes: notes, releasePage: base.appending(component: "release"),
                               diskImage: base.appending(component: "a.dmg"), checksum: base.appending(component: "a.dmg.sha256"))
    }
}

/// Check for Updates… and the automatic checks (MAC-G070).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct UpdateCommandsTests {
    struct Setup {
        let fixture: CommandFixture
        let updater = FakeUpdater()
        let handler: UpdateCommands

        init() async throws {
            fixture = try await CommandFixture.make()
            fixture.environment.updates = updater
            handler = try #require(fixture.app.commands.handler(for: .appCheckForUpdates) as? UpdateCommands)
        }

        var alerts: [AlertRequest] {
            fixture.dialogs.calls.compactMap { if case .showAlert(let request) = $0 { request } else { nil } }
        }

        func answer(_ id: String) { fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: id) } }
    }

    @Test func theCommandIsHiddenWithoutASignedUpdater() async throws {
        let setup = try await Setup()
        #expect(setup.fixture.state(.appCheckForUpdates).isEnabled)
        #expect(!setup.fixture.state(.appCheckForUpdates).isHidden)
        setup.updater.supportsUpdates = false
        #expect(setup.fixture.state(.appCheckForUpdates).isHidden)
        setup.fixture.environment.updates = nil
        #expect(setup.fixture.state(.appCheckForUpdates).isHidden)
        #expect(await setup.fixture.perform(.appCheckForUpdates) == .unavailable)
    }

    @Test func aManualCheckSaysWhenTheCopyIsUpToDate() async throws {
        let setup = try await Setup()
        let result = await LocalizationOverride.withLanguage("en") { await setup.fixture.perform(.appCheckForUpdates) }
        #expect(result == .performed)
        #expect(setup.updater.calls == ["check"])
        LocalizationOverride.withLanguage("en") {
            #expect(setup.alerts.map(\.message) == [CommandTexts.updateUpToDate])
            #expect(setup.alerts.first?.informativeText == "Version 1.0.3 is the latest version.")
        }
    }

    @Test func theOfferInstallsAndQuits() async throws {
        let setup = try await Setup()
        setup.updater.result = .success(FakeUpdater.release())
        setup.answer("install")
        #expect(await setup.fixture.perform(.appCheckForUpdates) == .performed)
        #expect(setup.updater.calls == ["check", "install 1.1.0"])
        #expect(setup.fixture.actions.calls == ["terminate"])
        let offer = try #require(setup.alerts.first)
        #expect(offer.buttons.map(\.id) == ["install", "later", "skip"])
        #expect(offer.buttons.first { $0.id == "later" }?.role == .cancel, "⎋ reminds later")
        #expect(offer.informativeText?.contains("• One fix.") == true)
        #expect(offer.informativeText?.contains("Requires macOS") == false, "the installation notes after --- are left out")
    }

    @Test func homebrewInstallationsSayHomebrewInstallsTheUpdate() async throws {
        let setup = try await Setup()
        setup.updater.installationKind = .homebrew(brew: URL(fileURLWithPath: "/opt/homebrew/bin/brew"))
        setup.updater.result = .success(FakeUpdater.release())
        setup.answer("later")
        await LocalizationOverride.withLanguage("en") {
            _ = await setup.fixture.perform(.appCheckForUpdates)
        }
        LocalizationOverride.withLanguage("en") {
            #expect(setup.alerts.first?.informativeText?.hasPrefix(CommandTexts.updateAvailableHomebrew(current: "1.0.3")) == true)
        }
    }

    @Test func skipAndRemindLaterAreRemembered() async throws {
        let setup = try await Setup()
        let app = setup.fixture.app
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        setup.handler.now = { now }
        setup.updater.result = .success(FakeUpdater.release())
        setup.answer("skip")
        _ = await setup.fixture.perform(.appCheckForUpdates)
        await app.settle(AppSettings.Keys.uiUpdatesSkippedVersion, at: "1.1.0")
        #expect(app.settings[AppSettings.Keys.uiUpdatesSkippedVersion] == "1.1.0")
        setup.answer("later")
        _ = await setup.fixture.perform(.appCheckForUpdates)
        #expect(setup.alerts.count == 2, "a manual check offers a skipped version again")
        let remind = now.timeIntervalSince1970 + UpdateCommands.checkInterval
        await app.settle(AppSettings.Keys.uiUpdatesRemindAfter, at: remind)
        #expect(app.settings[AppSettings.Keys.uiUpdatesRemindAfter] == remind)
        #expect(setup.updater.calls == ["check", "check"], "nothing is installed")
    }

    @Test func automaticChecksStaySilentAndHonourSkip() async throws {
        let setup = try await Setup()
        let app = setup.fixture.app
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        setup.handler.now = { now }
        await setup.handler.check(in: app, manual: false)
        #expect(setup.alerts.isEmpty, "up to date: no alert")
        await app.settle(AppSettings.Keys.uiUpdatesLastCheck, at: now.timeIntervalSince1970)
        #expect(app.settings[AppSettings.Keys.uiUpdatesLastCheck] == now.timeIntervalSince1970)

        setup.updater.result = .failure(UpdateFailure(.network))
        await setup.handler.check(in: app, manual: false)
        #expect(setup.alerts.isEmpty, "a failed automatic check is only logged")

        setup.updater.result = .success(FakeUpdater.release())
        app.set("1.1.0", for: AppSettings.Keys.uiUpdatesSkippedVersion)
        await app.settle(AppSettings.Keys.uiUpdatesSkippedVersion, at: "1.1.0")
        await setup.handler.check(in: app, manual: false)
        #expect(setup.alerts.isEmpty, "a skipped version is not offered automatically")
        setup.updater.result = .success(FakeUpdater.release("1.2.0"))
        setup.answer("later")
        await setup.handler.check(in: app, manual: false)
        #expect(setup.alerts.count == 1, "a newer version is offered")
    }

    @Test func checksAreDueDailyWhenAllowed() async throws {
        let setup = try await Setup()
        let app = setup.fixture.app
        var time: TimeInterval = 2_000_000_000
        setup.handler.now = { Date(timeIntervalSince1970: time) }
        #expect(!setup.handler.isDue(in: app), "off by default: nothing is contacted")
        app.set(true, for: AppSettings.Keys.advancedCheckForUpdates)
        await app.settle(AppSettings.Keys.advancedCheckForUpdates, at: true)
        #expect(setup.handler.isDue(in: app))
        app.set(time - 3_600, for: AppSettings.Keys.uiUpdatesLastCheck)
        await app.settle(AppSettings.Keys.uiUpdatesLastCheck, at: time - 3_600)
        #expect(!setup.handler.isDue(in: app), "checked an hour ago")
        time += UpdateCommands.checkInterval
        #expect(setup.handler.isDue(in: app))
        app.set(time + 60, for: AppSettings.Keys.uiUpdatesRemindAfter)
        await app.settle(AppSettings.Keys.uiUpdatesRemindAfter, at: time + 60)
        #expect(!setup.handler.isDue(in: app), "Remind Me Later postpones")
    }

    @Test(arguments: [("allow", true), ("cancel", false)])
    func theLaunchQuestionDecidesOnce(_ button: String, allowed: Bool) async throws {
        let setup = try await Setup()
        let app = setup.fixture.app
        setup.answer(button)
        await setup.handler.askForConsentIfNeeded(in: app)
        await app.settle(AppSettings.Keys.uiUpdatesAsked, at: true)
        await app.settle(AppSettings.Keys.advancedCheckForUpdates, at: allowed)
        #expect(app.settings[AppSettings.Keys.uiUpdatesAsked])
        #expect(app.settings[AppSettings.Keys.advancedCheckForUpdates] == allowed)
        #expect(setup.alerts.map(\.buttons.count) == [2])
        await setup.handler.askForConsentIfNeeded(in: app)
        #expect(setup.alerts.count == 1, "asked only once")
        #expect(setup.updater.calls.isEmpty, "the question itself contacts nothing")
    }

    @Test func theSchedulerAsksFirstAndWaitsForAWindow() async throws {
        let setup = try await Setup()
        let app = setup.fixture.app
        setup.handler.now = { Date(timeIntervalSince1970: 2_000_000_000) }
        let windows = app.windows
        for window in windows { app.closeWindow(window) }
        await setup.handler.tick(in: app)
        #expect(setup.alerts.isEmpty, "no window: no question")
        _ = await app.openWindow()
        setup.answer("allow")
        await setup.handler.tick(in: app)
        #expect(setup.alerts.first?.buttons.map(\.id) == ["allow", "cancel"])
        #expect(setup.updater.calls == ["check"], "allowed: the first check follows right away")
        await setup.handler.tick(in: app)
        #expect(setup.updater.calls == ["check"], "the next check is due tomorrow")
    }

    @Test func aFailedInstallationOffersTheReleasePageAndKeepsRunning() async throws {
        let setup = try await Setup()
        setup.updater.result = .success(FakeUpdater.release())
        setup.updater.installError = UpdateFailure(.checksumMismatch)
        setup.fixture.dialogs.alertResponse = { $0.buttons.contains { $0.id == "install" } ? AlertResponse(buttonID: "install") : AlertResponse(buttonID: "releasePage") }
        _ = await LocalizationOverride.withLanguage("en") { await setup.fixture.perform(.appCheckForUpdates) }
        #expect(setup.updater.calls == ["check", "install 1.1.0", "releasePage"])
        #expect(setup.fixture.actions.calls.isEmpty, "the app keeps running")
        LocalizationOverride.withLanguage("en") {
            #expect(setup.alerts.last?.message == CommandTexts.updateInstallFailed)
            #expect(setup.alerts.last?.informativeText == CommandTexts.updateFailure(UpdateFailure(.checksumMismatch)))
        }
    }

    @Test func aFailedManualCheckIsExplained() async throws {
        let setup = try await Setup()
        setup.updater.result = .failure(UpdateFailure(.network))
        _ = await LocalizationOverride.withLanguage("de") { await setup.fixture.perform(.appCheckForUpdates) }
        #expect(setup.alerts.map(\.buttons.count) == [1], "no release page without a release")
        LocalizationOverride.withLanguage("de") {
            #expect(setup.alerts.first?.message == CommandTexts.updateCheckFailed)
            #expect(CommandTexts.updateFailure(UpdateFailure(.network)).contains("Internetverbindung"))
            #expect(CommandTexts.updateFailure(UpdateFailure(.notWritable(URL(fileURLWithPath: "/Volumes/Stick")))).contains("„Stick“"))
        }
    }

    @Test func releaseNotesBecomePlainText() {
        let notes = UpdateCommands.plainReleaseNotes("### Fixed\n\n- **Bold** and `code`.\n* Second.\n\n\n### Added\n\n- Third.\n\n---\n\n> [!IMPORTANT]\n> Not shown.")
        #expect(notes == "• Bold and code.\n• Second.\n\n• Third.")
        let long = UpdateCommands.plainReleaseNotes(String(repeating: "- A line of text that is fairly long.\n", count: 100))
        #expect(long.count <= UpdateCommands.releaseNotesLimit + 2 && long.hasSuffix("\n…"))
    }
}
