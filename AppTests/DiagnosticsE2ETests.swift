import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension RecordingDialogPresenter {
    /// Whether an alert was shown (launch notices are never modal).
    var showedAlert: Bool {
        calls.contains { if case .showAlert = $0 { true } else { false } }
    }
}

/// The crash notice of a launch after a crash (MAC-G071): the session marker, a fake `.ips`
/// report or a MetricKit crash diagnostic newer than the previous launch, the non-modal info bar
/// with [Create Report…] and [Don't Show Again], and the MetricKit report folder. (Collect
/// Diagnostics…, MAC-G072, is in `HelpE2ETests.swift`.)
extension AppE2E.DiagnosticsE2ETests {
    /// Writes a fake crash report of MacExplorer with a modification date.
    @discardableResult
    func crashReport(in fixture: AppTestFixture, modified: Date) throws -> URL {
        let folder = fixture.environment.configuration.resolvedCrashReportsDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let report = folder.appending(component: "MacExplorer-2026-10-06-120000.ips")
        try Data(#"{"app_name":"MacExplorer","bug_type":"309"}"#.utf8).write(to: report)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: report.path)
        return report
    }

    /// The first window's active tab.
    func firstTab(_ fixture: AppTestFixture) async throws -> TabModel {
        let window = try await fixture.openWindow(at: fixture.home)
        return try #require(window.activeTab)
    }

    @Test func aCrashShowsTheNoticeAtTheNextLaunch() async throws {
        let fixture = try await AppTestFixture.make()
        defer { fixture.tearDown() }
        let base = Date().addingTimeInterval(-3600)
        let session = fixture.app.stores.session
        // The previous launch: the marker says "running" (no clean exit follows: the crash).
        let first = await LaunchNotices.gatherFacts(in: fixture.environment, health: nil, now: base)
        #expect(!first.crashReported, "no report yet")
        session.recordLaunch(version: "1")
        try crashReport(in: fixture, modified: base.addingTimeInterval(60))
        // The next launch.
        let facts = await LaunchNotices.gatherFacts(in: fixture.environment, health: nil, now: base.addingTimeInterval(120))
        #expect(!facts.previousExitWasClean)
        #expect(facts.crashReported)
        let tab = try await firstTab(fixture)
        let shown = LaunchNotices.show(facts, in: fixture.environment)
        #expect(shown.count == 1)
        try await eventuallyOnMain(timeout: .seconds(5), "the info bar is shown") { tab.banner != nil }
        let banner = try #require(tab.banner)
        #expect(banner.isPersistent, "non-modal and waits for an answer")
        #expect(!fixture.dialogs.showedAlert, "no modal alert")
        let english = LocalizationOverride.withLanguage("en") { CrashReportNotice.banner() }
        #expect(english.text == "MacExplorer quit unexpectedly last time.")
        #expect(english.actions.map(\.title) == ["Create Report…", "Don’t Show Again"])
        let german = LocalizationOverride.withLanguage("de") { CrashReportNotice.banner() }
        #expect(german.text == "MacExplorer wurde beim letzten Mal unerwartet beendet.")
        #expect(german.actions.map(\.title) == ["Bericht erstellen\u{00A0}…", "Nicht mehr anzeigen"])
        // [Create Report…] opens Collect Diagnostics….
        #expect(await tab.performBannerAction(CrashReportNotice.createReportAction))
        #expect(fixture.environment.panels.diagnosticsWindow != nil)
        // The launch after that one finds no newer report.
        let later = await LaunchNotices.gatherFacts(in: fixture.environment, health: nil, now: base.addingTimeInterval(180))
        #expect(!later.crashReported)
    }

    @Test func aNormalQuitShowsNoNotice() async throws {
        let fixture = try await AppTestFixture.make()
        defer { fixture.tearDown() }
        let session = fixture.app.stores.session
        session.recordLaunch(version: "1")
        try crashReport(in: fixture, modified: Date())
        session.markCleanExit()
        let facts = await LaunchNotices.gatherFacts(in: fixture.environment, health: nil)
        #expect(facts.previousExitWasClean)
        let tab = try await firstTab(fixture)
        #expect(LaunchNotices.show(facts, in: fixture.environment).isEmpty)
        await settle(100)
        #expect(tab.banner == nil)
    }

    @Test func dontShowAgainKeepsTheNoticeAway() async throws {
        let fixture = try await AppTestFixture.make()
        defer { fixture.tearDown() }
        let facts = LaunchNotices.Facts(previousExitWasClean: false, crashReported: true, health: nil)
        let tab = try await firstTab(fixture)
        #expect(LaunchNotices.show(facts, in: fixture.environment).count == 1)
        try await eventuallyOnMain(timeout: .seconds(5), "the info bar is shown") { tab.banner != nil }
        #expect(await tab.performBannerAction(CrashReportNotice.dontShowAgainAction))
        try await eventuallyOnMain(timeout: .seconds(5), "the tip is dismissed") {
            fixture.app.settings[AppSettings.Keys.uiDismissedTips].contains(CrashReportNotice.tipID)
        }
        #expect(fixture.environment.panels.diagnosticsWindow == nil)
        #expect(LaunchNotices.show(facts, in: fixture.environment).isEmpty, "never again")
    }

    /// A MetricKit crash diagnostic counts like a crash report; hang diagnostics do not.
    @Test func aMetricKitCrashDiagnosticCounts() async throws {
        let fixture = try await AppTestFixture.make()
        defer { fixture.tearDown() }
        let base = Date().addingTimeInterval(-3600)
        _ = await LaunchNotices.gatherFacts(in: fixture.environment, health: nil, now: base)
        let folder = AppEnvironment.metricKitDirectory(in: fixture.environment.configuration)
        MetricKitRecorder.write([Data(#"{"hangDiagnostics":[{}]}"#.utf8)], kind: "diagnostics", to: folder)
        #expect(!(await LaunchNotices.gatherFacts(in: fixture.environment, health: nil, now: base.addingTimeInterval(10))).crashReported)
        MetricKitRecorder.write([Data(#"{"crashDiagnostics":[{"exceptionType":1}]}"#.utf8)], kind: "diagnostics", to: folder)
        #expect(await LaunchNotices.gatherFacts(in: fixture.environment, health: nil, now: base.addingTimeInterval(20)).crashReported)
    }

    /// MetricKit payloads are kept in `~/Library/Logs/MacExplorer/Diagnostics/`, at most 20
    /// files, each payload once.
    @Test func metricKitReportsAreKeptInTheLogsFolder() throws {
        let directory = try TemporaryDirectory(prefix: "MetricKit")
        let folder = directory.url.appending(component: "Diagnostics", directoryHint: .isDirectory)
        let reports = (0..<25).map { Data(#"{"crashDiagnostics":[{"index":\#($0)}]}"#.utf8) }
        let written = MetricKitRecorder.write(reports, kind: "diagnostics", to: folder)
        #expect(written.count == 25)
        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }
        #expect(kept.count == MetricKitRecorder.limit)
        #expect(MetricKitRecorder.limit == 20)
        #expect(kept.allSatisfy { $0.hasPrefix(MetricKitRecorder.diagnosticsPrefix) })
        let again = MetricKitRecorder.write([reports[24]], kind: "diagnostics", to: folder)
        #expect(again.isEmpty, "a payload delivered twice is stored once")
        let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
        #expect(AppConfiguration.userLogsDirectory(home: home).path.hasSuffix("/Library/Logs"))
        var configuration = fixtureConfiguration(root: directory.url)
        configuration.logsDirectory = AppConfiguration.userLogsDirectory(home: home).appending(component: "MacExplorer", directoryHint: .isDirectory)
        #expect(AppEnvironment.metricKitDirectory(in: configuration).path.hasSuffix("/Library/Logs/MacExplorer/Diagnostics"))
    }

    /// The crash notice waits until the session's own offer (TAB-072) was answered.
    @Test func theNoticeWaitsForTheSessionsOffer() async throws {
        let fixture = try await AppTestFixture.make()
        defer { fixture.tearDown() }
        let tab = try await firstTab(fixture)
        // The session's "quit unexpectedly" offer (TAB-072) is shown first.
        let offer = NavigationBanner(text: "Reopen?", actions: [NavigationBanner.Action(id: "reopen", title: "Reopen Windows", isDefault: true)])
        tab.showBanner(offer) { _ in }
        let sessionBanner = try #require(tab.banner)
        let facts = LaunchNotices.Facts(previousExitWasClean: false, crashReported: true, health: nil)
        #expect(LaunchNotices.show(facts, in: fixture.environment).count == 1)
        await settle(100)
        #expect(tab.banner?.id == sessionBanner.id, "one banner at a time")
        #expect(fixture.environment.launchBanners.waiting.count == 1)
        tab.dismissBanner()
        try await eventuallyOnMain(timeout: .seconds(5), "the crash notice follows") {
            tab.banner?.actions.map(\.id) == [CrashReportNotice.createReportAction, CrashReportNotice.dontShowAgainAction]
        }
    }

    /// A configuration for path checks only (no environment is built).
    func fixtureConfiguration(root: URL) -> AppConfiguration {
        AppConfiguration.testing(root: root, home: root.appending(components: "Users", "alex", directoryHint: .isDirectory), pasteboard: TestPasteboard().pasteboard,
                                 accessibility: AccessibilityEnvironmentFactory.fixed(), menuPopper: RecordingMenuPopper())
    }
}

extension AppE2E {
    /// The launch-time integration health bars (MAC-G077): never a modal alert, nothing changes
    /// without a click, the buttons run the injected actions.
    @Suite(.timeLimit(.minutes(2))) struct IntegrationHealthE2ETests {
        /// Records the health bar actions instead of changing the system.
        final class RecordingHealthActions {
            var moved = 0
            var madeDefault = 0
            var quit = 0
            var failure: ExplorerError?

            var actions: IntegrationHealthNotice.Actions {
                IntegrationHealthNotice.Actions(
                    moveToApplications: { [self] () async throws(ExplorerError) in
                        if let failure { throw failure }
                        moved += 1
                    },
                    useThisCopy: { [self] () async throws(ExplorerError) in
                        if let failure { throw failure }
                        madeDefault += 1
                    },
                    quit: { [self] in quit += 1 })
            }
        }

        static let status = DefaultFileViewerStatus(folderHandler: .finder, fileViewer: nil, fileViewerIsMacExplorer: false)

        @Test func aCopyOnADiskImageOffersMoveToApplications() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let recorder = RecordingHealthActions()
            fixture.environment.integrationHealthActions = recorder.actions
            let tab = try #require(try await fixture.openWindow(at: fixture.home).activeTab)
            let health = IntegrationHealth(launchLocationIssue: .readOnlyVolume, otherRegisteredCopy: nil, status: Self.status, updatedDynamicServices: false)
            #expect(!health.canChangeSystemDefaults, "[Make Default] is disabled for this copy")
            let facts = LaunchNotices.Facts(previousExitWasClean: true, crashReported: false, health: health)
            #expect(LaunchNotices.show(facts, in: fixture.environment).count == 1)
            try await eventuallyOnMain(timeout: .seconds(5), "the info bar is shown") { tab.banner != nil }
            #expect(tab.banner?.actions.map(\.id) == [IntegrationHealthNotice.moveAction, IntegrationHealthNotice.notNowAction])
            #expect(!fixture.dialogs.showedAlert, "no modal alert at launch")
            #expect(recorder.moved == 0, "nothing changes without the click")
            let english = LocalizationOverride.withLanguage("en") { IntegrationHealthNotice.banners(for: health) }
            #expect(english.first?.actions.map(\.title) == ["Move to Applications", "Not Now"])
            let german = LocalizationOverride.withLanguage("de") { IntegrationHealthNotice.banners(for: health) }
            #expect(german.first?.actions.map(\.title) == ["In den Ordner „Programme“ bewegen", "Jetzt nicht"])
            #expect(await tab.performBannerAction(IntegrationHealthNotice.moveAction))
            #expect(recorder.moved == 1)
            #expect(recorder.quit == 1, "the copy relaunches, this one quits")
        }

        @Test func anotherRegisteredCopyAsksToUseThisCopy() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let recorder = RecordingHealthActions()
            fixture.environment.integrationHealthActions = recorder.actions
            let tab = try #require(try await fixture.openWindow(at: fixture.home).activeTab)
            let other = URL(fileURLWithPath: "/Applications/Old/MacExplorer.app", isDirectory: true)
            let status = DefaultFileViewerStatus(folderHandler: .otherCopy(other), fileViewer: "de.macexplorer.MacExplorer", fileViewerIsMacExplorer: true)
            let health = IntegrationHealth(launchLocationIssue: nil, otherRegisteredCopy: other, status: status, updatedDynamicServices: false)
            let english = LocalizationOverride.withLanguage("en") { IntegrationHealthNotice.banners(for: health) }
            #expect(english.first?.text == "Another copy of MacExplorer at \(other.path) is set as the default file manager. Use this copy?")
            let german = LocalizationOverride.withLanguage("de") { IntegrationHealthNotice.banners(for: health) }
            #expect(german.first?.text.hasPrefix("Eine andere Kopie von MacExplorer unter \(other.path)") == true)
            #expect(german.first?.actions.map(\.title) == ["Diese Kopie verwenden", "Jetzt nicht"])
            LaunchNotices.show(LaunchNotices.Facts(previousExitWasClean: true, crashReported: false, health: health), in: fixture.environment)
            try await eventuallyOnMain(timeout: .seconds(5), "the info bar is shown") { tab.banner != nil }
            #expect(!fixture.dialogs.showedAlert)
            // [Not Now] changes nothing.
            #expect(await tab.performBannerAction(IntegrationHealthNotice.notNowAction))
            #expect(recorder.madeDefault == 0)
            // Next launch: [Use This Copy] makes this copy the default; a failure is reported.
            LaunchNotices.show(LaunchNotices.Facts(previousExitWasClean: true, crashReported: false, health: health), in: fixture.environment)
            try await eventuallyOnMain(timeout: .seconds(5), "the info bar is shown again") { tab.banner != nil }
            #expect(await tab.performBannerAction(IntegrationHealthNotice.useThisCopyAction))
            #expect(recorder.madeDefault == 1)
        }

        @Test func aFailedActionIsReportedInTheWindow() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let recorder = RecordingHealthActions()
            recorder.failure = ExplorerError(.accessDenied, itemName: "MacExplorer")
            let window = try await fixture.openWindow(at: fixture.home)
            fixture.app.keyWindowID = window.id
            await IntegrationHealthNotice.handle(IntegrationHealthNotice.moveAction, app: fixture.app, actions: recorder.actions)
            #expect(recorder.quit == 0, "a failed move does not quit")
            #expect(fixture.app.feedback.message(for: window.id)?.kind == .error, "the failure is reported")
        }

        @Test func aHealthyCopyShowsNothing() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let tab = try #require(try await fixture.openWindow(at: fixture.home).activeTab)
            let health = IntegrationHealth(launchLocationIssue: nil, otherRegisteredCopy: nil, status: Self.status, updatedDynamicServices: true)
            #expect(LaunchNotices.show(LaunchNotices.Facts(previousExitWasClean: true, crashReported: false, health: health), in: fixture.environment).isEmpty)
            await settle(100)
            #expect(tab.banner == nil)
        }
    }
}
