import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The volume password sheet of Encrypt, Decrypt, Unlock and Change Password (DEV-024).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct VolumePasswordSheetTests {
    static func content(_ purpose: VolumePasswordSheetContent.Purpose, problem: String? = nil) -> VolumePasswordSheetContent {
        VolumePasswordSheetContent(purpose: purpose, title: "Unlock “KINGSTON”", message: VolumeEncryptionService.unlockPrompt(volumeName: "KINGSTON"),
                                   confirmTitle: "Unlock", problem: problem)
    }

    /// Types into a field and lets the sheet react as to typing.
    static func type(_ text: String, into field: NSTextField?, of sheet: VolumePasswordSheet) {
        field?.stringValue = text
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
    }

    private func start(_ fixture: CoordinatorFixture, _ content: VolumePasswordSheetContent) async throws
        -> (Task<VolumePasswordSheetAnswer?, Never>, VolumePasswordSheet) {
        let coordinator = fixture.coordinator
        let anchor = fixture.anchor
        let task = Task { await coordinator.askVolumePassword(content, anchor: anchor) }
        let presentation = try await fixture.base.waitForPresentation()
        #expect(presentation.placement == .sheet(parent: fixture.browser))
        let sheet = try #require(coordinator.devices.currentVolumePasswordSheet)
        #expect(presentation.window === sheet.window)
        return (task, sheet)
    }

    @Test func eachPurposeAsksForItsOwnFields() {
        inLanguageSync("en") {
            let encrypt = VolumePasswordSheet(content: Self.content(.encrypt))
            #expect(encrypt.currentField == nil)
            #expect(encrypt.newField?.accessibilityLabel() == "Password")
            #expect(encrypt.verifyField?.accessibilityLabel() == "Verify")
            #expect(encrypt.hintField?.accessibilityLabel() == "Password hint")
            #expect(encrypt.hintField?.placeholderString == "Recommended")
            #expect(encrypt.keychainBox == nil)

            let decrypt = VolumePasswordSheet(content: Self.content(.decrypt))
            #expect(decrypt.currentField?.accessibilityLabel() == "Password")
            #expect(decrypt.newField == nil && decrypt.verifyField == nil && decrypt.hintField == nil && decrypt.keychainBox == nil)

            let unlock = VolumePasswordSheet(content: Self.content(.unlock))
            #expect(unlock.currentField != nil && unlock.newField == nil)
            #expect(unlock.keychainBox?.title == "Remember this password in my keychain")
            #expect(unlock.keychainBox?.state == .off)
            #expect(unlock.messageLabel.stringValue == "Enter the password to unlock “KINGSTON”.")

            let change = VolumePasswordSheet(content: Self.content(.changePassword))
            #expect(change.currentField?.accessibilityLabel() == "Old password")
            #expect(change.newField?.accessibilityLabel() == "New password")
            #expect(change.verifyField != nil && change.hintField != nil && change.keychainBox == nil)
            #expect(change.window.initialFirstResponder === change.currentField)
            #expect(change.window.cancelButton === change.cancelButton)
        }
        inLanguageSync("de") {
            let change = VolumePasswordSheet(content: Self.content(.changePassword))
            #expect(change.currentField?.accessibilityLabel() == "Altes Passwort")
            #expect(change.newField?.accessibilityLabel() == "Neues Passwort")
            #expect(change.verifyField?.accessibilityLabel() == "Bestätigen")
            #expect(change.hintField?.accessibilityLabel() == "Merkhilfe")
            #expect(change.cancelButton.title == "Abbrechen")
            let unlock = VolumePasswordSheet(content: Self.content(.unlock))
            #expect(unlock.keychainBox?.title == "Dieses Passwort im Schlüsselbund sichern")
            #expect(unlock.currentField?.accessibilityLabel() == "Passwort")
        }
    }

    @Test func everyPasswordFieldIsSecureAndTitledForVoiceOver() {
        let sheet = VolumePasswordSheet(content: Self.content(.changePassword))
        #expect(sheet.passwordFields.count == 3)
        for field in sheet.passwordFields {
            #expect(field.accessibilityTitleUIElement() != nil)
            #expect(field.canBecomeKeyView)
        }
        #expect(sheet.hintField.map { !($0 is NSSecureTextField) } == true, "the hint is readable text")
    }

    @Test func aMismatchingVerificationKeepsTheSheetOpenThenEncryptReturnsTheVerifiedPassword() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await inLanguage("en") {
            let content = VolumePasswordSheetContent(purpose: .encrypt, title: "Encrypt “KINGSTON”", message: "Choose a password for “KINGSTON”.",
                                                     confirmTitle: "Encrypt")
            let (task, sheet) = try await start(fixture, content)
            #expect(!sheet.confirmButton.isEnabled, "a password and its verification are needed")
            Self.type("correct horse", into: sheet.newField, of: sheet)
            #expect(!sheet.confirmButton.isEnabled)
            Self.type("correct hose", into: sheet.verifyField, of: sheet)
            #expect(sheet.confirmButton.isEnabled)
            sheet.confirmButton.performClick(nil)
            #expect(fixture.host.current?.window === sheet.window, "the sheet stays open")
            #expect(!sheet.problemLabel.isHidden)
            #expect(sheet.problemLabel.stringValue == "The passwords don’t match. Type the new password again in “Verify”.")
            #expect(fixture.base.refusals == ["The passwords don’t match. Type the new password again in “Verify”."])

            Self.type("correct horse", into: sheet.verifyField, of: sheet)
            sheet.hintField?.stringValue = "a CORRECT HORSE"
            sheet.confirm()
            #expect(sheet.problemLabel.stringValue == "The password hint can’t contain the password.")
            #expect(fixture.host.current?.window === sheet.window)

            sheet.hintField?.stringValue = "  the stable  "
            sheet.confirm()
            let answer = try #require(await task.value)
            #expect(answer.newPassword?.value == "correct horse")
            #expect(answer.currentPassword == nil)
            #expect(answer.hint == "the stable")
            #expect(!answer.remembersInKeychain)
            #expect(!String(describing: answer).contains("horse"), "passwords never reach descriptions or logs")
        }
    }

    @Test func unlockShowsThePreviousProblemAndReturnsTheKeychainChoice() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await inLanguage("de") {
            let (task, sheet) = try await start(fixture, Self.content(.unlock, problem: "Das Passwort ist falsch."))
            #expect(!sheet.problemLabel.isHidden)
            #expect(sheet.problemLabel.stringValue == "Das Passwort ist falsch.")
            #expect(fixture.base.announcements.contains { $0.0 == "Das Passwort ist falsch." && $0.1 == .high })
            Self.type("geheim", into: sheet.currentField, of: sheet)
            sheet.keychainBox?.state = .on
            #expect(deliver(Keys.returnKey, to: sheet.window), "↩ unlocks")
            let answer = try #require(await task.value)
            #expect(answer.currentPassword?.value == "geheim")
            #expect(answer.newPassword == nil)
            #expect(answer.remembersInKeychain)
        }
    }

    @Test func changePasswordReturnsBothPasswordsAndEscapeCancels() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await inLanguage("en") {
            let (task, sheet) = try await start(fixture, Self.content(.changePassword))
            Self.type("old", into: sheet.currentField, of: sheet)
            Self.type("new secret", into: sheet.newField, of: sheet)
            Self.type("new secret", into: sheet.verifyField, of: sheet)
            sheet.confirm()
            let answer = try #require(await task.value)
            #expect(answer.currentPassword?.value == "old")
            #expect(answer.newPassword?.value == "new secret")
            #expect(answer.hint == nil)

            let (cancelled, decrypt) = try await start(fixture, Self.content(.decrypt))
            Self.type("whatever", into: decrypt.currentField, of: decrypt)
            _ = deliver(Keys.escape, to: decrypt.window)
            #expect(await cancelled.value == nil)
        }
    }
}

/// The progress sheet of work the user waits for (NAV-049, DEV-044).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ProgressSheetTests {
    final class Counter {
        var count = 0
    }

    @Test func theSheetShowsTheMessageAndAnIndeterminateBarUntilClosed() async throws {
        let fixture = try await CoordinatorFixture.make()
        let counter = Counter()
        let sheet = inLanguageSync("en") {
            fixture.coordinator.showProgress(message: "Connecting to “nas”…", anchor: fixture.anchor) { counter.count += 1 }
        }
        let presentation = try #require(fixture.host.current)
        #expect(presentation.window === sheet.window)
        #expect(presentation.placement == .sheet(parent: fixture.browser))
        #expect(sheet.messageLabel.stringValue == "Connecting to “nas”…")
        #expect(sheet.progressIndicator.isIndeterminate)
        #expect(sheet.progressIndicator.style == .bar)
        #expect(sheet.progressIndicator.accessibilityLabel() == "Connecting to “nas”…")
        #expect(sheet.cancelButton.title == "Cancel")
        #expect(fixture.base.announcements.contains { $0.0 == "Connecting to “nas”…" })
        sheet.close()
        sheet.close()
        #expect(fixture.host.dismissedWindows.filter { $0 === sheet.window }.count == 1)
        #expect(counter.count == 0, "closing is not cancelling")
        sheet.cancel()
        #expect(counter.count == 0)
    }

    @Test(arguments: ["button", "escape", "commandPeriod"])
    func cancelCallsTheHandlerOnceAndRemovesTheSheet(_ way: String) async throws {
        let fixture = try await CoordinatorFixture.make()
        let counter = Counter()
        let sheet = fixture.coordinator.showProgress(message: "Ejecting “Stick”…", anchor: fixture.anchor) { counter.count += 1 }
        switch way {
        case "button": sheet.cancelButton.performClick(nil)
        case "escape": _ = deliver(Keys.escape, to: sheet.window)
        default: _ = deliver(Keys.commandPeriod, to: sheet.window)
        }
        #expect(counter.count == 1)
        #expect(sheet.isCancelled && sheet.isClosed)
        #expect(fixture.host.current == nil)
        sheet.cancelButton.performClick(nil)
        sheet.close()
        #expect(counter.count == 1, "the handler runs once")
    }
}

/// The checklist sheet (MAC-G030, MAC-G031).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ChecklistSheetTests {
    static let content = ChecklistSheetContent(
        title: "Bring your Finder favorites?",
        message: "These items are in Finder’s sidebar.",
        groups: [
            .init(id: "favorites", title: "Favorites", rows: [
                .init(id: "apps", title: "Applications", detail: "/Applications", symbolName: "folder"),
                .init(id: "projects", title: "Projects", detail: "~/Projects", isChecked: false),
            ]),
            .init(id: "empty", title: "Tags", rows: []),
            .init(id: "servers", title: "Server favorites (1)", rows: [.init(id: "smb", title: "smb://nas.local", symbolName: "server.rack")]),
        ],
        confirmTitle: "Import", cancelTitle: "Skip")

    @Test func groupsHaveHeadingsAndRowsStartAsRequested() {
        let sheet = ChecklistSheet(content: Self.content)
        #expect(sheet.groupHeadings.map(\.stringValue) == ["Favorites", "Server favorites (1)"], "empty groups are left out")
        #expect(sheet.groupHeadings.allSatisfy { $0.accessibilityRole() == HeadingLabel.headingRole })
        #expect(sheet.checkboxes.map(\.title) == ["Applications", "Projects", "smb://nas.local"])
        #expect(sheet.checkboxes.map(\.state) == [.on, .off, .on])
        #expect(sheet.checkbox(for: "apps")?.accessibilityHelp() == "/Applications")
        #expect(sheet.checkbox(for: "apps")?.toolTip == "/Applications")
        #expect(sheet.checkbox(for: "smb")?.accessibilityHelp() == nil)
        #expect(sheet.confirmButton.title == "Import")
        #expect(sheet.cancelButton.title == "Skip")
        #expect(sheet.window.initialFirstResponder === sheet.checkboxes.first)
        #expect(sheet.checkedIDs == ["apps", "smb"])
    }

    @Test func confirmReturnsTheCheckedRowsAndSkipReturnsNothing() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let anchor = fixture.anchor
        let task = Task { await coordinator.chooseChecklist(Self.content, anchor: anchor) }
        let presentation = try await fixture.base.waitForPresentation()
        let sheet = try #require(coordinator.currentChecklistSheet)
        #expect(presentation.window === sheet.window)
        #expect(presentation.placement == .sheet(parent: fixture.browser))
        sheet.checkbox(for: "projects")?.performClick(nil)
        sheet.checkbox(for: "smb")?.performClick(nil)
        #expect(deliver(Keys.returnKey, to: sheet.window), "↩ confirms")
        #expect(await task.value == ["apps", "projects"])

        let skipped = Task { await coordinator.chooseChecklist(Self.content, anchor: anchor) }
        _ = try await fixture.base.waitForPresentation()
        let second = try #require(coordinator.currentChecklistSheet)
        second.cancelButton.performClick(nil)
        #expect(await skipped.value == nil)
    }

    @Test func uncheckingEverythingStillConfirmsWithNoRows() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let anchor = fixture.anchor
        let task = Task { await coordinator.chooseChecklist(Self.content, anchor: anchor) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(coordinator.currentChecklistSheet)
        for box in sheet.checkboxes { box.state = .off }
        sheet.confirmButton.performClick(nil)
        #expect(await task.value == [])
    }
}
