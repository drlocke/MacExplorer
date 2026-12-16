import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Questions of running jobs (OPS-078, OPS-081, OPS-G015, OPS-G016, OPS-G033, MAC-G040 …):
/// buttons, defaults, ⎋, check boxes and the answers.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct QuestionDialogTests {
    static let job = progress(items: 4, done: 1)

    @Test func lockedItemsDefaultToContinueWithStopOnEscape() async throws {
        let fixture = try await DialogFixture.make()
        await inLanguage("en") {
            let question = OperationQuestion(.lockedItem(name: "a.txt", action: .trash), items: [URL(filePath: "/tmp/a.txt")])
            let dialog = OperationQuestionDialog(question: question, job: Self.job, environment: fixture.environment)
            let content = dialog.sheet.content
            #expect(content.buttons.map(\.id) == ["continue", "stop"])
            #expect(content.buttons.first { $0.role == .default }?.id == "continue")
            #expect(content.effectiveEscapeButtonID == "stop")
            #expect(content.checkboxTitle == "Do this for all current items")
            #expect(content.item?.name == "a.txt")
            #expect(content.message.contains("“a.txt”"))
            fixture.host.onPresent = { presentation in _ = deliver(Keys.escape, to: presentation.window) }
            #expect(await dialog.run(host: fixture.host, placement: .applicationModal).choice == .stop)
        }
    }

    @Test func trashUnavailableDefaultsToCancelAndDeleteIsDestructive() async throws {
        let fixture = try await DialogFixture.make()
        let question = OperationQuestion(.trashUnavailable(names: ["a.txt", "b.txt"], count: 2))
        let dialog = OperationQuestionDialog(question: question, job: Self.job, environment: fixture.environment)
        let content = dialog.sheet.content
        #expect(content.buttons.first { $0.id == "delete" }?.role == .destructive)
        #expect(content.buttons.first { $0.id == "cancel" }?.role == .default)
        #expect(dialog.sheet.buttons["delete"]?.hasDestructiveAction == true)
        #expect(dialog.sheet.buttons["cancel"]?.keyEquivalent == "\r")
        #expect(content.item == nil)
        dialog.sheet.checkbox?.state = .on
        fixture.host.onPresent = { _ in dialog.sheet.press("delete") }
        let answer = await dialog.run(host: fixture.host, placement: .applicationModal)
        #expect(answer == OperationAnswer(.delete, appliesToAll: true))
    }

    @Test func fileChangedWhileCopyingCancelsTheJobWithEscape() async throws {
        let fixture = try await DialogFixture.make()
        await inLanguage("en") {
            let question = OperationQuestion(.sourceChanged(name: "log.txt", writer: nil), items: [URL(filePath: "/tmp/log.txt")])
            let dialog = OperationQuestionDialog(question: question, job: Self.job, environment: fixture.environment)
            #expect(dialog.sheet.content.title == "File Changed While Copying")
            #expect(dialog.sheet.content.buttons.map(\.id) == ["tryAgain", "skip", "keepCopy"])
            #expect(dialog.sheet.content.buttons.first { $0.role == .default }?.id == "tryAgain")
            #expect(dialog.sheet.content.effectiveEscapeButtonID == nil)
            var cancelled = 0
            dialog.cancelJob = { cancelled += 1 }
            fixture.host.onPresent = { presentation in _ = deliver(Keys.commandPeriod, to: presentation.window) }
            let answer = await dialog.run(host: fixture.host, placement: .applicationModal)
            #expect(cancelled == 1)
            #expect(answer.choice == question.safeChoice)
        }
    }

    @Test func openDiskUtilityKeepsTheFailingDiskQuestionOpen() async throws {
        let fixture = try await DialogFixture.make()
        let question = OperationQuestion(.failingDisk(volumeName: "IMG"))
        let dialog = OperationQuestionDialog(question: question, job: Self.job, environment: fixture.environment)
        #expect(dialog.sheet.content.buttons.first { $0.id == "openDiskUtility" }?.role == .auxiliary)
        let task = Task { await dialog.run(host: fixture.host, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        dialog.sheet.press("openDiskUtility")
        #expect(fixture.systemActions.actions == [.diskUtility])
        #expect(fixture.host.visible.count == 1)
        dialog.sheet.press("skipAllUnreadable")
        #expect(await task.value.choice == .skipAllUnreadable)
    }

    @Test func dontAskAgainTurnsTheICloudWarningOff() async throws {
        let fixture = try await DialogFixture.make()
        let warning = CloudRemovalWarning(kind: .moveOut, names: ["Report.pdf"])
        let question = OperationQuestion(.cloudRemoval(warning))
        #expect(question.offersSuppression)
        let dialog = OperationQuestionDialog(question: question, job: Self.job, environment: fixture.environment)
        #expect(dialog.sheet.checkbox != nil)
        dialog.sheet.checkbox?.state = .on
        let confirm = warning.confirmChoice.rawValue
        fixture.host.onPresent = { _ in dialog.sheet.press(confirm) }
        let answer = await dialog.run(host: fixture.host, placement: .applicationModal)
        #expect(answer.suppressesFutureWarnings)
        #expect(!answer.appliesToAll)
        try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.filesICloudWarnBeforeRemoving] == false }
    }

    @Test func cancellingTheJobAnswersTheSafeChoice() async throws {
        let fixture = try await DialogFixture.make()
        let question = OperationQuestion(.busyItems(names: ["a.crdownload"], count: 1))
        let dialog = OperationQuestionDialog(question: question, job: Self.job, environment: fixture.environment)
        let task = Task { await dialog.run(host: fixture.host, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        task.cancel()
        #expect(await task.value.choice == .skipThese)
        #expect(fixture.host.visible.isEmpty)
    }

    @Test func questionsAreAnnouncedButDoNotBeep() async throws {
        let fixture = try await DialogFixture.make()
        let question = OperationQuestion(.aliasDestinationNotWritable)
        let dialog = OperationQuestionDialog(question: question, job: Self.job, environment: fixture.environment)
        fixture.host.onPresent = { presentation in _ = deliver(Keys.returnKey, to: presentation.window) }
        let answer = await dialog.run(host: fixture.host, placement: .applicationModal)
        #expect(answer.choice == .yes)
        #expect(fixture.alertSounds == 0)
        #expect(fixture.announcements.last?.1 == .medium)
    }

    // MARK: MAC-G045 provider alerts

    @Test func providerAlertsKeepTheirOwnLabelsAndTheDestructiveStyle() async throws {
        let fixture = try await DialogFixture.make()
        let alert = FileProviderRuleAlert(title: "Delete from Dropbox?", continueTitle: "Delete Everywhere", dismissTitle: "Keep", isDestructive: true)
        let question = OperationQuestion(.providerRule(alert))
        let dialog = OperationQuestionDialog(question: question, job: Self.job, environment: fixture.environment)
        let content = dialog.sheet.content
        #expect(content.buttons.map(\.id) == ["continue", "cancel"])
        #expect(content.buttons.map(\.title) == ["Delete Everywhere", "Keep"], "the provider's labels, not Continue and Cancel")
        #expect(content.buttons.first { $0.id == "continue" }?.role == .destructive)
        #expect(content.buttons.first { $0.id == "cancel" }?.role == .default, "a destructive provider action defaults to its dismiss button")
        #expect(dialog.sheet.buttons["continue"]?.hasDestructiveAction == true)
        #expect(dialog.sheet.buttons["continue"]?.title == "Delete Everywhere")
        #expect(content.effectiveEscapeButtonID == "cancel")
        fixture.host.onPresent = { _ in dialog.sheet.press("continue") }
        #expect(await dialog.run(host: fixture.host, placement: .applicationModal).choice == .continue)
    }

    @Test func aBlockingProviderRuleShowsASingleButtonWithTheProvidersLabel() async throws {
        let fixture = try await DialogFixture.make()
        let alert = FileProviderRuleAlert(title: "Google Drive can't move this item.", continueTitle: nil, dismissTitle: "Understood")
        let dialog = OperationQuestionDialog(question: OperationQuestion(.providerRule(alert)), job: Self.job, environment: fixture.environment)
        let content = dialog.sheet.content
        #expect(content.buttons.map(\.id) == [OperationChoice.ok.rawValue])
        #expect(content.buttons.map(\.title) == ["Understood"])
        #expect(content.buttons.first?.role == .default)
        #expect(!(dialog.sheet.buttons["ok"]?.hasDestructiveAction ?? true))
        fixture.host.onPresent = { presentation in _ = deliver(Keys.returnKey, to: presentation.window) }
        #expect(await dialog.run(host: fixture.host, placement: .applicationModal).choice == .ok)
    }

    @Test func answersMapCheckboxesOnlyWhereOffered() {
        let locked = OperationQuestion(.lockedItem(name: "a", action: .delete))
        #expect(OperationQuestionDialog.answer(for: DecisionSheetResult(buttonID: "continue", isCheckboxOn: true), question: locked)
            == OperationAnswer(.continue, appliesToAll: true))
        let disconnected = OperationQuestion(.deviceDisconnected(volumeName: "USB"))
        #expect(OperationQuestionDialog.answer(for: DecisionSheetResult(buttonID: "keepResumableCopy", isCheckboxOn: true), question: disconnected)
            == OperationAnswer(.keepResumableCopy))
        #expect(OperationQuestionDialog.answer(for: DecisionSheetResult(buttonID: "nonsense"), question: disconnected).choice == .stop)
    }
}
