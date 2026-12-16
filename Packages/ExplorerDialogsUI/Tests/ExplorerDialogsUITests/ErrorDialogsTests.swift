import AppKit
import Darwin
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The error sheets of running jobs (OPS-065 … OPS-074, OPS-G021, OPS-G030, OPS-G031, DEV-161):
/// texts from `FailurePresentation`, the Interrupted Action layout, keys, "Do this for all current
/// items", More details, Rename…, auxiliary buttons and cancellation.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ErrorDialogsTests {
    static let item = URL(filePath: "/Users/alex/Documents/report.docx")
    static let job = progress(items: 5, done: 1)

    static func accessDenied(admin: Bool = true) -> OperationFailure {
        OperationFailure(error: ExplorerError(.accessDenied, url: item, domain: NSPOSIXErrorDomain, code: Int(EACCES), posixCode: EACCES),
                         item: item, canRetryAsAdministrator: admin, context: FailureContext(phase: .destinationWrite, role: .destination))
    }

    static var readFailed: OperationFailure {
        OperationFailure(error: ExplorerError(.readFailed, url: item, domain: NSPOSIXErrorDomain, code: Int(EIO), posixCode: EIO),
                         item: item, context: FailureContext(phase: .sourceDataRead, role: .source, volumeName: "IMG", attempts: 1, failureOffset: 4_096))
    }

    static var nameTooLong: OperationFailure {
        OperationFailure(error: ExplorerError(.nameTooLong, url: item, posixCode: ENAMETOOLONG), item: item,
                         context: FailureContext(phase: .create, role: .destination, fileSystemType: "apfs"))
    }

    static var unexpected: OperationFailure {
        OperationFailure(error: ExplorerError(.underlying, url: item, domain: NSPOSIXErrorDomain, code: Int(ENOTSUP), posixCode: ENOTSUP,
                                              underlyingDescription: "Operation not supported"),
                         item: item, context: FailureContext(phase: .destinationWrite, operation: .copy))
    }

    private func dialog(_ failure: OperationFailure, job: OperationProgress = ErrorDialogsTests.job, fixture: DialogFixture) -> OperationErrorDialog {
        OperationErrorDialog(failure: failure, job: job, environment: fixture.environment)
    }

    // MARK: Layout and texts

    @Test func accessDeniedOffersContinueAsAdministratorSkipAndCancel() async throws {
        let fixture = try await DialogFixture.make()
        await inLanguage("en") {
            let dialog = dialog(Self.accessDenied(), fixture: fixture)
            let content = dialog.sheet.content
            #expect(content.title == "Destination Folder Access Denied")
            #expect(content.message == "You need permission to perform this action.")
            #expect(content.header == Self.job.headline)
            #expect(content.buttons.map(\.id) == ["continueAsAdministrator", "skip", "cancel"])
            #expect(content.buttons[0].symbolName == "lock.fill")
            #expect(content.effectiveEscapeButtonID == "cancel")
            #expect(content.checkboxTitle == "Do this for all current items")
            #expect(content.item?.name == "report.docx")
            #expect(dialog.sheet.initialFocusButton === dialog.sheet.buttons["cancel"])
            #expect(dialog.sheet.buttons["continueAsAdministrator"]?.title == "Continue as Administrator")
            #expect(dialog.sheet.window.title == "Destination Folder Access Denied")
        }
        await inLanguage("de") {
            let content = dialog(Self.accessDenied(), fixture: fixture).sheet.content
            #expect(content.title == "Zugriff auf den Zielordner verweigert")
            #expect(content.message == "Du benötigst die Berechtigung, um diesen Vorgang auszuführen.")
            #expect(content.checkboxTitle == "Für alle aktuellen Objekte wiederholen")
        }
    }

    @Test func tryAgainIsTheDefaultWithCommandTAndSkipIsCommandS() async throws {
        let fixture = try await DialogFixture.make()
        let failure = Self.readFailed
        for (event, expected) in [(Keys.returnKey, ErrorRecovery.retry), (Keys.commandT, .retry), (Keys.commandS, .skip), (Keys.escape, .cancel),
                                  (Keys.commandPeriod, .cancel)] {
            let dialog = dialog(failure, fixture: fixture)
            fixture.host.onPresent = { presentation in _ = deliver(event, to: presentation.window) }
            let decision = await dialog.run(host: fixture.host, placement: .applicationModal)
            #expect(decision.recovery == expected, "\(event.charactersIgnoringModifiers ?? "")")
        }
        let content = dialog(failure, fixture: fixture).sheet.content
        #expect(content.buttons.first { $0.role == .default }?.id == "tryAgain")
        #expect(content.commandShortcuts == ["t": "tryAgain", "s": "skip"])
    }

    @Test func applyToAllIsReportedAndOnlyOfferedWhileItemsRemain() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = dialog(Self.readFailed, fixture: fixture)
        dialog.sheet.checkbox?.state = .on
        fixture.host.onPresent = { _ in dialog.sheet.press("skip") }
        let decision = await dialog.run(host: fixture.host, placement: .applicationModal)
        #expect(decision == ErrorRecoveryDecision(.skip, appliesToAll: true))
        let last = OperationErrorDialog(failure: Self.readFailed, job: progress(items: 5, done: 4), environment: fixture.environment)
        #expect(last.sheet.checkbox == nil)
    }

    @Test func moreDetailsShowTheTechnicalDetailsAndCopyReadableParts() async throws {
        let fixture = try await DialogFixture.make()
        await inLanguage("en") {
            let dialog = dialog(Self.readFailed, fixture: fixture)
            let sheet = dialog.sheet
            #expect(sheet.content.title == "Interrupted Action")
            #expect(sheet.content.message.contains("“report.docx”"))
            #expect(sheet.content.message.contains("“IMG”"))
            #expect(sheet.detailsLabel?.stringValue.contains("Error 5 (EIO)") == true)
            #expect(sheet.detailsLabel?.stringValue.contains("/Users/alex/Documents/report.docx") == true)
            #expect(sheet.detailsLabel?.stringValue.contains("4096") == true || sheet.detailsLabel?.stringValue.contains("4,096") == true)
            #expect(!sheet.showsDetails)
            #expect(sheet.detailsTitleButton?.title == "More details")
            sheet.detailsTitleButton?.performClick(nil)
            #expect(sheet.showsDetails)
            #expect(sheet.detailsTitleButton?.title == "Fewer details")
            #expect(sheet.detailsDisclosure?.state == .on)
            #expect(sheet.buttons["copyReadableParts"] != nil)
            fixture.host.onPresent = { _ in sheet.press("copyReadableParts") }
            let decision = await dialog.run(host: fixture.host, placement: .applicationModal)
            #expect(decision == ErrorRecoveryDecision(.retry, appliesToAll: false, action: .copyReadableParts))
        }
    }

    @Test func openDiskUtilityKeepsTheSheetAndTheJobWaiting() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = dialog(Self.readFailed, fixture: fixture)
        #expect(dialog.sheet.content.buttons.first { $0.id == "openDiskUtility" }?.role == .auxiliary)
        let task = Task { await dialog.run(host: fixture.host, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        dialog.sheet.press("openDiskUtility")
        #expect(fixture.systemActions.actions == [.diskUtility])
        #expect(fixture.host.visible.count == 1)
        dialog.sheet.press("skip")
        #expect(await task.value.recovery == .skip)
    }

    @Test func privacyDenialsOpenTheMatchingPrivacyPane() async throws {
        let fixture = try await DialogFixture.make()
        let documents = URL(filePath: "/Users/alex/Documents/a.txt")
        let failure = OperationFailure(error: ExplorerError(.privacyDenied, url: documents, posixCode: EPERM), item: documents)
        let dialog = dialog(failure, fixture: fixture)
        #expect(dialog.presentation.buttons.contains(.openPrivacySettings))
        dialog.sheet.press("openPrivacySettings")
        let other = URL(filePath: "/Users/alex/Library/Mail/x")
        let second = OperationErrorDialog(failure: OperationFailure(error: ExplorerError(.privacyDenied, url: other), item: other),
                                          job: Self.job, environment: fixture.environment)
        second.sheet.press("openPrivacySettings")
        #expect(fixture.systemActions.actions == [.privacySettings(fullDiskAccess: false), .privacySettings(fullDiskAccess: true)])
    }

    /// OPS-066: App Management refused a change inside another developer's app. The sheet offers
    /// [Open Privacy & Security Settings] [Skip] [Cancel]; the first opens Privacy & Security ▸
    /// App Management and leaves the sheet and the job waiting.
    @Test func appManagementDenialsOpenAppManagementAndKeepTheJobWaiting() async throws {
        let fixture = try await DialogFixture.make()
        let inside = URL(filePath: "/Applications/Other.app/Contents/Resources/new.txt")
        let failure = ErrorClassifier.failure(errno: EPERM, phase: .create, url: inside, context: FailureContext(phase: .create, role: .destination))
        #expect(failure.context?.special == .appManagementDenied)
        let dialog = dialog(failure, fixture: fixture)
        #expect(dialog.presentation.buttons == [.openAppManagementSettings, .skip, .cancel])
        let button = try #require(dialog.sheet.content.buttons.first { $0.id == RecoveryButton.openAppManagementSettings.rawValue })
        #expect(button.role == .auxiliary, "it opens System Settings and decides nothing")
        let task = Task { await dialog.run(host: fixture.host, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        dialog.sheet.press(RecoveryButton.openAppManagementSettings.rawValue)
        #expect(fixture.systemActions.actions == [.appManagementSettings])
        #expect(fixture.host.visible.count == 1, "the sheet stays open")
        dialog.sheet.press("skip")
        #expect(await task.value.recovery == .skip)
        await inLanguage("de") {
            let german = OperationErrorDialog(failure: failure, job: Self.job, environment: fixture.environment)
            #expect(german.sheet.content.message == "MacExplorer wurde daran gehindert, Apps auf deinem Mac zu ändern.")
            #expect(german.sheet.content.buttons.first?.title == "Einstellungen für Datenschutz & Sicherheit öffnen")
        }
    }

    @Test func diskFullOffersStorageSettings() async throws {
        let fixture = try await DialogFixture.make()
        let failure = OperationFailure(error: ExplorerError(.diskFull, url: Self.item, posixCode: ENOSPC), item: Self.item,
                                       context: FailureContext(volumeName: "IMG", requiredBytes: 3_435_973_837))
        await inLanguage("en") {
            let dialog = dialog(failure, fixture: fixture)
            #expect(dialog.sheet.content.message.contains("3.20 GB"))
            dialog.sheet.press("openStorageSettings")
            #expect(fixture.systemActions.actions == [.storageSettings])
        }
    }

    @Test func protectedItemsHaveNoAdministratorButton() async throws {
        let fixture = try await DialogFixture.make()
        let failure = OperationFailure(error: ExplorerError(.protectedBySystem, url: URL(filePath: "/System/x")), item: URL(filePath: "/System/x"),
                                       isRetryable: false)
        let content = dialog(failure, fixture: fixture).sheet.content
        #expect(!content.buttons.contains { $0.id == "continueAsAdministrator" })
        #expect(content.buttons.map(\.id) == ["skip", "cancel"])
    }

    @Test func unexpectedErrorsShowTheErrorCode() async throws {
        let fixture = try await DialogFixture.make()
        await inLanguage("en") {
            let content = dialog(Self.unexpected, fixture: fixture).sheet.content
            #expect(content.message.hasPrefix("An unexpected error is keeping you from copying the file."))
            #expect(content.informativeText == "Error 45 (ENOTSUP): Operation not supported")
            #expect(content.buttons.map(\.id) == ["tryAgain", "skip", "cancel"])
        }
        await inLanguage("de") {
            let content = dialog(Self.unexpected, fixture: fixture).sheet.content
            #expect(content.message.hasPrefix("Ein unerwarteter Fehler verhindert das Kopieren der Datei."))
            #expect(content.message.contains("kannst du"))
        }
    }

    @Test func attributeErrorsOfferIgnoreAndIgnoreAll() async throws {
        let fixture = try await DialogFixture.make()
        let failure = OperationFailure(error: ExplorerError(.accessDenied, url: Self.item), item: Self.item,
                                       context: FailureContext(operation: .setAttributes))
        let dialog = dialog(failure, fixture: fixture)
        #expect(dialog.sheet.checkbox == nil)
        #expect(OperationErrorDialog.decision(for: DecisionSheetResult(buttonID: "ignoreAll")) == ErrorRecoveryDecision(.skipAll, appliesToAll: true))
        #expect(OperationErrorDialog.decision(for: DecisionSheetResult(buttonID: "ignore")).recovery == .skip)
    }

    // MARK: Rename… (OPS-068)

    @Test func renameShowsAFieldWithAByteCounterAndContinuesWithTheShorterName() async throws {
        let fixture = try await DialogFixture.make()
        try await inLanguage("en") {
            let dialog = dialog(Self.nameTooLong, fixture: fixture)
            let sheet = dialog.sheet
            #expect(sheet.content.title == "Destination Path Too Long")
            #expect(sheet.content.buttons.map(\.id) == ["rename", "tryAgain", "skip", "cancel"])
            #expect(sheet.buttons["rename"]?.title == "Rename…")
            #expect(!sheet.isRenaming)
            let task = Task { await dialog.run(host: fixture.host, placement: .applicationModal) }
            _ = try await fixture.waitForPresentation()
            sheet.press("rename")
            #expect(sheet.isRenaming)
            #expect(sheet.buttons["rename"]?.title == "Rename")
            #expect(sheet.renameField?.stringValue == "report.docx")
            #expect(sheet.renameCounter?.stringValue == "11 of 255 bytes")
            sheet.renameField?.stringValue = String(repeating: "a", count: 300)
            sheet.updateRenameCounter()
            #expect(sheet.renameCounter?.textColor == .systemRed)
            #expect(sheet.buttons["rename"]?.isEnabled == false)
            sheet.renameField?.stringValue = "short.docx"
            sheet.updateRenameCounter()
            #expect(sheet.buttons["rename"]?.isEnabled == true)
            #expect(fixture.host.visible.count == 1)
            sheet.press("rename")
            #expect(await task.value == ErrorRecoveryDecision(.retry, appliesToAll: false, action: .rename("short.docx")))
        }
    }

    @Test func returnInTheRenameFieldCommitsTheName() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = dialog(Self.nameTooLong, fixture: fixture)
        let task = Task { await dialog.run(host: fixture.host, placement: .applicationModal) }
        let presentation = try await fixture.waitForPresentation()
        dialog.sheet.press("rename")
        dialog.sheet.renameField?.stringValue = "b.docx"
        #expect(deliver(Keys.returnKey, to: presentation.window))
        #expect(await task.value.action == .rename("b.docx"))
    }

    // MARK: Presentation

    @Test func errorsPlayTheAlertSoundAndAreAnnouncedAtHighPriority() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = dialog(Self.accessDenied(), fixture: fixture)
        fixture.host.onPresent = { _ in dialog.sheet.press("skip") }
        _ = await dialog.run(host: fixture.host, placement: .applicationModal)
        #expect(fixture.alertSounds == 1)
        #expect(fixture.announcements.last?.1 == .high)
        #expect(fixture.announcements.last?.0.contains(dialog.presentation.message) == true)
    }

    @Test func cancellingTheJobEndsTheSheetWithCancel() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = dialog(Self.readFailed, fixture: fixture)
        let task = Task { await dialog.run(host: fixture.host, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        task.cancel()
        #expect(await task.value.recovery == .cancel)
        #expect(fixture.host.visible.isEmpty)
    }

    @Test func theItemBlockLoadsTypeSizeAndDate() async throws {
        let fixture = try await DialogFixture.make()
        let path = fixture.url("Documents/report.docx").path(percentEncoded: false)
        _ = fixture.fakes.fileSystem.addFolder(fixture.url("Documents").path(percentEncoded: false))
        _ = fixture.fakes.fileSystem.addFile(path, size: 14_336)
        let failure = OperationFailure(error: ExplorerError(.accessDenied, url: URL(filePath: path)), item: URL(filePath: path))
        try await inLanguage("en") {
            let dialog = OperationErrorDialog(failure: failure, job: Self.job, environment: fixture.environment)
            let view = try #require(dialog.sheet.itemView)
            await view.pendingLoad?.value
            #expect(view.nameLabel.stringValue == "report.docx")
            #expect(view.detailsLabel.stringValue.contains("Size: 14.0 KB"))
            #expect(view.accessibilityLabel()?.contains("report.docx") == true)
        }
    }
}
