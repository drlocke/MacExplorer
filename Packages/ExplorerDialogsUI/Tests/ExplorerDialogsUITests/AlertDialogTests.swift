import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The standard alerts: buttons in macOS order, key equivalents, ⎋ / ⌘., check box, escape
/// answers and task cancellation (CMD-458).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct AlertDialogTests {
    private func content(escape: String? = nil, checkbox: String? = nil) -> AlertContent {
        AlertContent(
            message: "Message",
            informativeText: "Details",
            style: .warning,
            buttons: [
                DialogButtonSpec(id: "delete", title: "Delete", role: .destructive),
                DialogButtonSpec(id: "cancel", title: "Cancel", role: .default),
                DialogButtonSpec(id: "skip", title: "Skip", role: .normal, keyEquivalent: .command("s")),
            ],
            checkboxTitle: checkbox,
            escapeResultID: escape
        )
    }

    @Test func buttonsAreAddedTrailingFirstWithExplicitKeyEquivalents() {
        let dialog = AlertDialog(content: content())
        #expect(dialog.buttons.map(\.title) == ["Cancel", "Skip", "Delete"])
        #expect(dialog.buttonIDsLeadingToTrailing == ["delete", "skip", "cancel"])
        #expect(dialog.button("cancel")?.keyEquivalent == "\r")
        #expect(dialog.button("skip")?.keyEquivalent == "s")
        #expect(dialog.button("skip")?.keyEquivalentModifierMask == .command)
        #expect(dialog.button("delete")?.keyEquivalent == "")
        #expect(dialog.button("delete")?.hasDestructiveAction == true)
        #expect(dialog.alert.alertStyle == .warning)
        #expect(dialog.alert.messageText == "Message")
        #expect(dialog.alert.informativeText == "Details")
        #expect(dialog.alert.window.title == "Message")
        #expect(dialog.checkbox == nil)
    }

    @Test func returnChoosesTheDefaultAndEscapeTheEscapeAnswer() async {
        let host = RecordingDialogHost()
        let dialog = AlertDialog(content: content())
        host.onPresent = { _ in _ = dialog.handleKeyEquivalent(Keys.returnKey) }
        #expect(await dialog.run(host: host, placement: .applicationModal).buttonID == "cancel")

        let second = AlertDialog(content: content(escape: "custom"))
        host.onPresent = { _ in _ = second.handleKeyEquivalent(Keys.escape) }
        #expect(await second.run(host: host, placement: .applicationModal).buttonID == "custom")

        let third = AlertDialog(content: content())
        host.onPresent = { _ in _ = third.handleKeyEquivalent(Keys.commandPeriod) }
        #expect(await third.run(host: host, placement: .applicationModal).buttonID == "cancel")

        let fourth = AlertDialog(content: content())
        host.onPresent = { _ in _ = fourth.handleKeyEquivalent(Keys.commandS) }
        #expect(await fourth.run(host: host, placement: .applicationModal).buttonID == "skip")
        #expect(host.dismissedWindows.count == 4)
    }

    @Test func escapePressesTheCancelButtonWhenThereIsOne() async {
        let alert = AlertContent(message: "M", buttons: [
            DialogButtonSpec(id: "ok", title: "OK", role: .default),
            DialogButtonSpec(id: "stop", title: "Stop", role: .cancel),
        ])
        #expect(alert.escapeID == "stop")
        let dialog = AlertDialog(content: alert)
        #expect(dialog.button("stop")?.keyEquivalent == "\u{1b}")
        let host = RecordingDialogHost()
        host.onPresent = { _ in _ = dialog.handleKeyEquivalent(Keys.escape) }
        #expect(await dialog.run(host: host, placement: .applicationModal).buttonID == "stop")
    }

    @Test func theCheckboxIsReported() async {
        let dialog = AlertDialog(content: content(checkbox: "Don’t ask again"))
        #expect(dialog.checkbox?.title == "Don’t ask again")
        dialog.checkbox?.state = .on
        let host = RecordingDialogHost()
        host.onPresent = { _ in dialog.choose("delete") }
        let result = await dialog.run(host: host, placement: .applicationModal)
        #expect(result == AlertResult(buttonID: "delete", isCheckboxOn: true))
    }

    @Test func cancellingTheTaskGivesTheEscapeAnswer() async throws {
        let host = RecordingDialogHost()
        let dialog = AlertDialog(content: content(escape: "back"))
        let task = Task { await dialog.run(host: host, placement: .applicationModal) }
        try await eventuallyOnMain { host.visible.count == 1 }
        task.cancel()
        #expect(await task.value.buttonID == "back")
        #expect(host.visible.isEmpty)
    }

    @Test func genericAlertsKeepTheGivenOrder() {
        let alert = AlertContent(message: "M", buttons: [
            DialogButtonSpec(id: "first", title: "First", role: .normal),
            DialogButtonSpec(id: "second", title: "Second", role: .default),
        ], keepsButtonOrder: true)
        let dialog = AlertDialog(content: alert)
        #expect(dialog.buttons.map(\.title) == ["First", "Second"])
    }

    @Test func keyMonitorRegistrationFollowsTheSessions() async {
        let before = DialogKeyMonitor.shared.registeredCount
        let host = RecordingDialogHost()
        let dialog = AlertDialog(content: content())
        var during = 0
        host.onPresent = { _ in
            during = DialogKeyMonitor.shared.registeredCount
            dialog.choose("cancel")
        }
        _ = await dialog.run(host: host, placement: .applicationModal)
        #expect(during == before + 1)
        #expect(DialogKeyMonitor.shared.registeredCount == before)
    }

    @Test func accessoryViewsAreSizedAndAttached() {
        let accessory = NSTextField(labelWithString: "Accessory")
        let dialog = AlertDialog(content: content(), accessoryView: accessory)
        #expect(dialog.alert.accessoryView === accessory)
        #expect(accessory.frame.width > 0)
    }

    @Test func alertRunnerAnnouncesAndPlaysTheSoundForErrors() async throws {
        let fixture = try await DialogFixture.make()
        let alert = AlertContent(message: "Broken", informativeText: "Details", buttons: [DialogButtonSpec(id: "ok", title: "OK", role: .default)],
                                 playsAlertSound: true)
        fixture.host.onPresent = { presentation in _ = deliver(Keys.returnKey, to: presentation.window) }
        let result = await AlertRunner.run(alert, environment: fixture.environment, host: fixture.host, placement: .applicationModal)
        #expect(result.buttonID == "ok")
        #expect(fixture.alertSounds == 1)
        #expect(fixture.announcements.last?.0 == "Broken, Details")
        #expect(fixture.announcements.last?.1 == .high)
    }
}
