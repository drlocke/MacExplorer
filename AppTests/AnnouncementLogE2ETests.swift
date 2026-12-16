import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// ExplorerPreview's views reach the app's announcement service and user feedback through the
    /// host connection the composition root installs (A11Y-G020, A11Y-G121, A11Y-G081, DEV-131):
    /// a failure in the preview pane becomes the window's status-bar message, an entry of the
    /// announcement log at high priority and the alert sound; Visual Look Up's outcome is
    /// announced app-wide; both follow View ▸ Text Size while they are open.
    @Suite(.timeLimit(.minutes(2))) struct AnnouncementLogE2ETests {
        /// A key window on a folder with a picture, the preview pane shown and announcements on.
        static func windowWithPreview(_ fixture: AppTestFixture) async throws -> (window: WindowModel, pane: PreviewPaneViewController, picture: URL) {
            try fixture.prepareKeyboard()
            try await fixture.set(AppSettings.Keys.accessibilityAnnounceForOtherScreenReaders, true)
            let picture = try fixture.picture("Pictures/Holiday/beach.png")
            let (window, tab) = try await fixture.openKeyWindow(at: picture.deletingLastPathComponent())
            let rightPane = try fixture.assembly(of: window).controller.panes.rightPane
            if !rightPane.mode.showsPreview { _ = await fixture.environment.menuTarget.perform(.viewPreviewPane)?.value }
            try await eventuallyOnMain(timeout: .seconds(5), "the preview pane is shown") { rightPane.mode.showsPreview && rightPane.preview != nil }
            let pane = try #require(rightPane.preview)
            try await fixture.select([picture], in: tab)
            try await eventuallyOnMain(timeout: .seconds(15), "the picture is previewed") { pane.contentController != nil }
            return (window, pane, picture)
        }

        /// A11Y-G121, A11Y-G020: a preview failure is shown in the window's status bar, announced at
        /// high priority (the log of what VoiceOver is asked to speak) and plays the alert sound.
        @Test func aPreviewFailureReachesTheStatusBarAndTheAnnouncementLog() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, pane, _) = try await Self.windowWithPreview(fixture)
            #expect(fixture.environment.previewPanes.allObjects.contains { $0 === pane }, "the window's pane is the environment's")
            let sounds = try #require(fixture.app.services.sounds as? FakeSounds)
            let beeps = sounds.sounds.filter { $0 == "beep" }.count
            let logged = fixture.app.announcements.log.count
            let message = "The picture can’t be rotated."
            let content = try #require(pane.contentController)
            content.showFailure(message)
            #expect(content.failureNotice != nil, "the preview shows the failure itself")
            try await eventuallyOnMain(timeout: .seconds(5), "the window's status bar shows the failure") {
                (try? fixture.statusBarSelectionText(of: window)) == message
            }
            #expect(fixture.app.feedback.message(for: window.id)?.kind == .error)
            try await eventuallyOnMain(timeout: .seconds(5), "the failure is announced at high priority") {
                fixture.app.announcements.log.dropFirst(logged).contains { $0.text == message && $0.priority == .high }
            }
            #expect(sounds.sounds.filter { $0 == "beep" }.count == beeps + 1, "the alert sound plays once with the message")
        }

        /// A11Y-G081: the preview pane follows View ▸ Text Size live.
        @Test func thePreviewPaneFollowsTheTextSize() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (_, pane, _) = try await Self.windowWithPreview(fixture)
            #expect(pane.textScale == fixture.environment.textScale.factor, "a new pane starts at the app's text size")
            try await fixture.set(AppSettings.Keys.accessibilityTextSize, 1.5)
            try await eventuallyOnMain(timeout: .seconds(5), "the pane takes the new size") { pane.textScale == 1.5 }
            try await fixture.set(AppSettings.Keys.accessibilityTextSize, nil)
            try await eventuallyOnMain(timeout: .seconds(5), "and the default size again") { pane.textScale == fixture.environment.textScale.factor }
        }

        /// DEV-131, A11Y-G020, A11Y-G081: Visual Look Up announces its outcome through the app's
        /// announcement center (app-wide: the viewer is the key window while it shows) and follows
        /// the text size.
        @Test func visualLookUpAnnouncesItsOutcomeAndFollowsTheTextSize() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            fixture.environment.panels.makeImageLookUpAnalyzer = { FakeImageLookUp() }
            try fixture.prepareKeyboard()
            try await fixture.set(AppSettings.Keys.accessibilityAnnounceForOtherScreenReaders, true)
            try await fixture.set(AppSettings.Keys.integrationsAiEnabled, true)
            let image = try fixture.picture("Pictures/Landmark.png")
            let (_, tab) = try await fixture.openKeyWindow(at: image.deletingLastPathComponent())
            try await fixture.select([image], in: tab)
            let logged = fixture.app.announcements.log.count
            _ = await fixture.environment.menuTarget.perform(.imageVisualLookUp)?.value
            let viewer = try #require(fixture.environment.panels.visualLookUpWindows.values.first)
            await viewer.waitForAnalysis()
            let outcome = try #require(viewer.lastAnnouncement, "the viewer has an outcome to announce")
            try await eventuallyOnMain(timeout: .seconds(5), "the outcome is in the announcement log") {
                fixture.app.announcements.log.dropFirst(logged).contains { $0.text == outcome }
            }
            #expect(viewer.textScale == fixture.environment.textScale.factor, "the viewer starts at the app's text size")
            try await fixture.set(AppSettings.Keys.accessibilityTextSize, 1.25)
            try await eventuallyOnMain(timeout: .seconds(5), "the viewer takes the new size") { viewer.textScale == 1.25 }
            viewer.close()
        }
    }
}
