import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// DEV-085: "Password needed" of encrypted archives, for an opened entry and on the recovery path
/// of extract and ZIP update jobs (the password goes to the session's `ArchivePasswordStore`).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ArchivePasswordSheetTests {
    private func type(_ text: String, into sheet: ArchivePasswordSheet) {
        sheet.passwordField.stringValue = text
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.passwordField))
    }

    private func wrongPassword(_ archive: URL, entry: String? = "secret.txt") -> OperationFailure {
        OperationFailure(error: ExplorerError(.archiveError(.wrongPassword), url: archive, itemName: entry), item: archive)
    }

    @Test func anOpenedEntryAsksWithTheArchiveTexts() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let anchor = fixture.anchor
        let archive = URL(filePath: "/Users/alex/Downloads/Locked.zip")
        try await inLanguage("en") {
            let task = Task { await coordinator.askArchivePassword(ArchivePasswordRequest(archive: archive, fileName: "secret.txt"), anchor: anchor) }
            let presentation = try await fixture.base.waitForPresentation()
            #expect(presentation.placement == .sheet(parent: fixture.browser))
            let sheet = try #require(coordinator.archives.currentPasswordSheet)
            #expect(sheet.window.title == "Password needed")
            #expect(sheet.messageLabel.stringValue == "The file “secret.txt” is password protected. Enter the password below.")
            #expect(sheet.rememberBox.title == "Remember for this session")
            #expect(sheet.rememberBox.state == .off)
            #expect(sheet.problemLabel.isHidden)
            #expect(!sheet.okButton.isEnabled, "OK needs a password")
            type("correct horse", into: sheet)
            #expect(sheet.okButton.isEnabled)
            sheet.rememberBox.state = .on
            sheet.okButton.performClick(nil)
            let answer = try #require(await task.value)
            #expect(answer.password.value == "correct horse")
            #expect(answer.remembersForSession)
            #expect(String(describing: answer.password) == "••••", "the password never reaches logs")
        }
    }

    @Test func aWrongPasswordAsksAgainInGermanAndCancelReturnsNothing() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let anchor = fixture.anchor
        let archive = URL(filePath: "/Users/alex/Downloads/Geheim.zip")
        try await inLanguage("de") {
            let request = ArchivePasswordRequest(archive: archive, fileName: "Geheim.txt", isRetry: true)
            let task = Task { await coordinator.askArchivePassword(request, anchor: anchor) }
            _ = try await fixture.base.waitForPresentation()
            let sheet = try #require(coordinator.archives.currentPasswordSheet)
            #expect(sheet.window.title == "Kennwort erforderlich")
            #expect(sheet.messageLabel.stringValue == "Die Datei „Geheim.txt“ ist kennwortgeschützt. Gib unten das Kennwort ein.")
            #expect(sheet.rememberBox.title == "Für diese Sitzung merken")
            #expect(sheet.problemLabel.stringValue == "Das Kennwort ist falsch.")
            #expect(!sheet.problemLabel.isHidden)
            #expect(fixture.base.announcements.contains { $0.0 == "Das Kennwort ist falsch." && $0.1 == .high }, "the wrong password is announced")
            #expect(deliver(Keys.escape, to: sheet.window))
            #expect(await task.value == nil)
        }
    }

    /// The recovery path: a job's `wrongPassword` failure shows "Password needed" instead of the
    /// error sheet; OK offers the password to the store and retries, the next prompt of the same
    /// job says the password was wrong, Cancel cancels the job.
    @Test func aJobThatNeedsThePasswordAsksAndRetriesWithIt() async throws {
        let fixture = try await CoordinatorFixture.make()
        let dialogs = fixture.coordinator.fileOperations
        let passwords = ArchivePasswordStore()
        dialogs.archivePasswords = passwords
        let archive = try fixture.base.temp.createFile("Users/alex/Downloads/Locked.zip", contents: "zip")
        let job = progress(.extract, items: 2)
        let anchor = fixture.anchor
        try await inLanguage("en") {
            let failure = wrongPassword(archive)
            let first = Task { await dialogs.recover(from: failure, job: job, anchor: anchor) }
            _ = try await fixture.base.waitForPresentation()
            let sheet = try #require(dialogs.currentArchivePasswordSheet)
            #expect(dialogs.openErrorDialogs.isEmpty, "no error sheet")
            #expect(sheet.messageLabel.stringValue == "The file “secret.txt” is password protected. Enter the password below.")
            #expect(sheet.problemLabel.isHidden, "the first prompt is no retry")
            type("first", into: sheet)
            sheet.okButton.performClick(nil)
            #expect(await first.value == ErrorRecoveryDecision(.retry))
            #expect(passwords.password(for: archive) == ArchivePassword("first"), "the job reads the offered password")
            #expect(!passwords.hasRememberedPassword(for: archive), "without the check box it is used once")

            // The same job fails again: the password was wrong.
            let second = Task { await dialogs.recover(from: failure, job: job, anchor: anchor) }
            try await eventuallyOnMain { dialogs.currentArchivePasswordSheet !== sheet && fixture.base.host.visible.count == 1 }
            let again = try #require(dialogs.currentArchivePasswordSheet)
            #expect(again.problemLabel.stringValue == "The password is incorrect.")
            #expect(!again.problemLabel.isHidden)
            type("second", into: again)
            again.rememberBox.state = .on
            again.okButton.performClick(nil)
            #expect(await second.value == ErrorRecoveryDecision(.retry))
            #expect(passwords.hasRememberedPassword(for: archive), "Remember for this session keeps it")
            #expect(passwords.password(for: archive) == ArchivePassword("second"))

            // Cancel cancels the job.
            let third = Task { await dialogs.recover(from: failure, job: job, anchor: anchor) }
            try await eventuallyOnMain { dialogs.currentArchivePasswordSheet !== again && fixture.base.host.visible.count == 1 }
            let last = try #require(dialogs.currentArchivePasswordSheet)
            last.cancelButton.performClick(nil)
            #expect(await third.value == ErrorRecoveryDecision(.cancel))
        }
    }

    @Test func otherFailuresAndPresentersWithoutAStoreKeepTheErrorSheet() async throws {
        let fixture = try await CoordinatorFixture.make()
        let dialogs = fixture.coordinator.fileOperations
        #expect(dialogs.archivePasswords == nil, "the fixture's job factory has no password store")
        let archive = fixture.base.temp.url("Users/alex/Downloads/Locked.zip")
        let job = progress(.extract, items: 2)
        let anchor = fixture.anchor
        let withoutStore = Task { await dialogs.recover(from: wrongPassword(archive), job: job, anchor: anchor) }
        try await eventuallyOnMain { dialogs.openErrorDialogs[job.id] != nil }
        #expect(dialogs.currentArchivePasswordSheet == nil)
        withoutStore.cancel()
        _ = await withoutStore.value

        dialogs.archivePasswords = ArchivePasswordStore()
        let readFailed = OperationFailure(error: ExplorerError(.readFailed, url: archive), item: archive)
        let other = Task { await dialogs.recover(from: readFailed, job: job, anchor: anchor) }
        try await eventuallyOnMain { dialogs.openErrorDialogs[job.id] != nil }
        #expect(dialogs.currentArchivePasswordSheet == nil, "only password failures ask for the password")
        other.cancel()
        _ = await other.value
    }
}
