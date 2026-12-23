import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

/// A fixed screen arrangement.
final class FixedScreens: ScreenProviding {
    var screens: [WindowPlacer.ScreenSnapshot]
    /// "Displays have separate Spaces" (TABS-G8): fixed at the macOS default, so placements do
    /// not depend on the machine's setting; tests of shared Spaces turn it off.
    var screensHaveSeparateSpaces = true

    init(frame: NSRect) {
        let rect = WindowPlacer.Rect(origin: WindowPlacer.Point(x: frame.minX, y: frame.minY), size: WindowPlacer.Size(width: frame.width, height: frame.height))
        screens = [WindowPlacer.ScreenSnapshot(uuid: "main", name: "Main", frame: rect, visibleFrame: rect, safeAreaInsets: .init(top: 0, left: 0, bottom: 0, right: 0),
                                               backingScale: 2, isPrimary: true)]
    }

    /// Several displays; the first is the primary one.
    init(displays: [(uuid: String, frame: NSRect)]) {
        screens = displays.enumerated().map { index, display in
            let rect = WindowPlacer.Rect(x: display.frame.minX, y: display.frame.minY, width: display.frame.width, height: display.frame.height)
            return WindowPlacer.ScreenSnapshot(uuid: display.uuid, name: display.uuid, frame: rect, visibleFrame: rect,
                                               safeAreaInsets: .init(top: 0, left: 0, bottom: 0, right: 0), backingScale: 2, isPrimary: index == 0)
        }
    }

    func snapshot(of screen: NSScreen) -> WindowPlacer.ScreenSnapshot? { screens.first }
    var pointerScreenUUID: String? { screens.first?.uuid }
}

extension AppE2E {
    /// Reopen, termination, quit protection and display changes (TAB-059, DEV-196, OPS-049,
    /// TABS-G4).
    @Suite(.timeLimit(.minutes(2))) struct LifecycleE2ETests {
        @Test func aDockClickWithoutWindowsOpensAWindowAtTheStartLocation() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.adoptInDelegate()
            let delegate = try #require(NSApp.delegate as? AppDelegate)
            #expect(!delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false))
            try await eventuallyOnMain(timeout: .seconds(5), "a window opens") { fixture.app.windows.count == 1 }
            #expect(fixture.app.windows.first?.activeTab?.location == .home)
            #expect(!delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true))
            await settle(100)
            #expect(fixture.app.windows.count == 1)
        }

        @Test func aDockClickUnminimizesTheMostRecentWindow() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.adoptInDelegate()
            let window = try await fixture.openWindow(at: fixture.home)
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            nsWindow.miniaturize(nil)
            try await eventuallyOnMain(timeout: .seconds(5), "minimized") { nsWindow.isMiniaturized }
            let delegate = try #require(NSApp.delegate as? AppDelegate)
            _ = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
            try await eventuallyOnMain(timeout: .seconds(5), "restored") { !nsWindow.isMiniaturized }
            #expect(fixture.app.windows.count == 1)
        }

        @Test func theLastWindowFollowsKeepRunning() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.adoptInDelegate()
            let delegate = try #require(NSApp.delegate as? AppDelegate)
            #expect(!delegate.applicationShouldTerminateAfterLastWindowClosed(NSApp), "hosted tests never terminate after the last window")
            #expect(fixture.app.settings[AppSettings.Keys.generalKeepRunningWithoutWindows])
            #expect(fixture.app.onTerminationRequested != nil)
        }

        @Test func quittingWithoutRunningOperationsIsImmediate() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            var replies: [Bool] = []
            #expect(QuitProtection.terminateReply(for: fixture.environment) { replies.append($0) } == .terminateNow)
            #expect(replies.isEmpty)
            #expect(!fixture.environment.operationActivity.isHoldingActivity)
        }

        /// Records the quit question's answers.
        final class QuitRecorder {
            var questions: [AlertRequest] = []
            var stops = 0
            var replies: [Bool] = []
        }

        @Test func quittingWithRunningOperationsAsksFirst() async throws {
            for (answer, quits) in [(AlertButton.cancel.id, false), (QuitProtection.quitButtonID, true)] {
                let recorder = QuitRecorder()
                let reply = QuitProtection.terminateReply(
                    activeJobCount: 2,
                    ask: { request in
                        recorder.questions.append(request)
                        return AlertResponse(buttonID: answer)
                    },
                    stopJobs: { recorder.stops += 1 },
                    reply: { recorder.replies.append($0) }
                )
                #expect(reply == .terminateLater)
                try await eventuallyOnMain(timeout: .seconds(5), "the question is answered") { !recorder.replies.isEmpty }
                #expect(recorder.replies == [quits])
                #expect(recorder.stops == (quits ? 1 : 0), "only Quit Anyway stops the jobs")
                #expect(recorder.questions.count == 1)
            }
        }

        @Test func theQuitQuestionNamesTheRunningOperations() {
            let english = LocalizationOverride.withLanguage("en") { QuitProtection.alert(runningJobs: 2) }
            #expect(english.message == "2 file operations are still in progress. If you quit now, they will be stopped.")
            #expect(english.buttons.first?.id == AlertButton.cancel.id, "Cancel is the default (rightmost) button")
            #expect(english.buttons.last?.title == "Quit Anyway")
            #expect(english.style == .warning)
            let german = LocalizationOverride.withLanguage("de") { QuitProtection.alert(runningJobs: 1) }
            #expect(german.message == "1 Dateivorgang läuft noch. Wenn du MacExplorer jetzt beendest, wird er gestoppt.")
            #expect(german.buttons.last?.title == "Trotzdem beenden")
        }

        @Test func aWindowOutsideTheScreensIsMovedBack() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            let screens = FixedScreens(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
            // A third of the width stays visible. 900 gives a whole number: a real 1x display rounds the
            // half points that the 2x display of the test allows, and the window would never settle.
            nsWindow.setFrame(NSRect(x: 5000, y: 3000, width: 900, height: 500), display: false)
            let scheduler = ManualScheduler()
            let coordinator = WindowPlacementCoordinator(windows: { [nsWindow] }, screens: screens, session: fixture.app.stores.session, scheduler: scheduler)
            coordinator.screenParametersChanged()
            coordinator.screenParametersChanged()
            #expect(!fixture.app.stores.session.acceptsPlacementRecording, "recording pauses after a display change")
            scheduler.advance(by: WindowPlacementCoordinator.settleDelay + 0.1)
            #expect(coordinator.handledCount == 1, "a burst is handled once")
            #expect(NSRect(x: 0, y: 0, width: 1440, height: 900).intersects(nsWindow.frame))
            let settled = nsWindow.frame
            #expect(!WindowPlacementCoordinator.moveOntoScreenIfNeeded(nsWindow, screens: screens, session: fixture.app.stores.session),
                    "the window stays where it was put: \(settled) → \(nsWindow.frame), minimum \(nsWindow.minSize), screen \(String(describing: nsWindow.screen?.frame))")
        }

        @Test func theFactoryRoutesActivationRequests() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            var activations = 0
            fixture.environment.windowFactory.activateApplication = { activations += 1 }
            let window = try await fixture.openWindow(at: fixture.home)
            fixture.app.onWindowActivationRequested?(window)
            #expect(activations == 1)
            #expect(fixture.app.keyWindowID == window.id)
        }
    }

    /// Session restore at launch (TAB-070 … TAB-072).
    @Suite(.timeLimit(.minutes(2))) struct SessionRestoreE2ETests {
        @Test func windowsAndTabsComeBackAfterAQuit() async throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerSessionTests")
            let home = directory.url.appending(components: "Users", "alex", directoryHint: .isDirectory)
            for name in ["Desktop", "Documents", "Downloads", "Music"] {
                try FileManager.default.createDirectory(at: home.appending(component: name, directoryHint: .isDirectory), withIntermediateDirectories: true)
            }
            let pasteboard = TestPasteboard()
            func configuration() -> AppConfiguration {
                AppConfiguration.testing(root: directory.url, home: home, pasteboard: pasteboard.pasteboard,
                                         accessibility: AccessibilityEnvironmentFactory.fixed(), menuPopper: RecordingMenuPopper())
            }
            let first = await AppEnvironment.make(configuration())
            first.windowFactory.activateApplication = {}
            let window = await first.app.openWindow(at: .appFolder(home.appending(component: "Documents", directoryHint: .isDirectory)))
            window.openTab(at: .appFolder(home.appending(component: "Music", directoryHint: .isDirectory)))
            await first.app.openWindow(at: .appFolder(home.appending(component: "Downloads", directoryHint: .isDirectory)))
            _ = first.app.stores.session.recordLaunch(version: "1")
            first.app.applicationWillTerminate()
            let closing = first.windowFactory.assemblies.values.compactMap(\.window)
            first.app.tearDown()
            for nsWindow in closing { nsWindow.close() }

            let second = await AppEnvironment.make(configuration())
            second.windowFactory.activateApplication = {}
            defer {
                let windows = second.windowFactory.assemblies.values.compactMap(\.window)
                second.tearDown()
                for nsWindow in windows { nsWindow.close() }
            }
            let offers = await second.app.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1")
            #expect(!offers)
            #expect(second.app.windows.count == 2)
            let tabNames = second.app.windows.map { $0.tabs.compactMap { $0.location.folderURL?.lastPathComponent } }
            #expect(Set(tabNames) == [["Documents", "Music"], ["Downloads"]])
            #expect(second.windowFactory.assemblies.count == 2)
        }

        @Test func holdingShiftSkipsTheRestoreOnce() async throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerSessionTests")
            let home = directory.url.appending(components: "Users", "alex", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: home.appending(component: "Documents", directoryHint: .isDirectory), withIntermediateDirectories: true)
            let pasteboard = TestPasteboard()
            func configuration() -> AppConfiguration {
                AppConfiguration.testing(root: directory.url, home: home, pasteboard: pasteboard.pasteboard,
                                         accessibility: AccessibilityEnvironmentFactory.fixed(), menuPopper: RecordingMenuPopper())
            }
            let first = await AppEnvironment.make(configuration())
            first.windowFactory.activateApplication = {}
            await first.app.openWindow(at: .appFolder(home.appending(component: "Documents", directoryHint: .isDirectory)))
            await first.app.openWindow(at: .appFolder(home))
            first.app.applicationWillTerminate()
            let closing = first.windowFactory.assemblies.values.compactMap(\.window)
            first.app.tearDown()
            for nsWindow in closing { nsWindow.close() }

            let second = await AppEnvironment.make(configuration())
            second.windowFactory.activateApplication = {}
            defer {
                let windows = second.windowFactory.assemblies.values.compactMap(\.window)
                second.tearDown()
                for nsWindow in windows { nsWindow.close() }
            }
            _ = await second.app.restoreSession(launch: .normal, shiftHeld: true, appVersion: "1")
            #expect(second.app.windows.count == 1, "one window at the start location")
            #expect(second.app.windows.first?.activeTab?.location == .home)
        }
    }
}

/// Accessibility environments for tests.
@MainActor
enum AccessibilityEnvironmentFactory {
    static func fixed() -> AccessibilityEnvironment { AccessibilityEnvironment(source: FixedAccessibilitySource()) }
}
