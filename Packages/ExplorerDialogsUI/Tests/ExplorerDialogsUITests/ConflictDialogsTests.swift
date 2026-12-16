import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// "Replace or Skip Files" (OPS-059, A11Y-G013), the conflict flow and the folder and type
/// alerts (OPS-062, OPS-063).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ConflictDialogsTests {
    static let job = progress(.copy, source: "Documents", destination: "Downloads", items: 3)

    // MARK: Texts

    @Test func oneConflictUsesTheSingularTextsWithFileDetails() async throws {
        let fixture = try await DialogFixture.make()
        try await inLanguage("en") {
            let dialog = ReplaceOrSkipDialog(conflicts: [conflict("report.docx", sourceSize: 14_336)], job: Self.job, environment: fixture.environment)
            #expect(dialog.instructionLabel.stringValue == "The destination already has a file named “report.docx”")
            #expect(dialog.replaceButton.titleLabel.stringValue == "Replace the file in the destination")
            #expect(dialog.skipButton.titleLabel.stringValue == "Skip this file")
            #expect(dialog.decideButton.titleLabel.stringValue == "Compare info for both files")
            #expect(dialog.replaceButton.detailLabel.stringValue.hasPrefix("14.0 KB, modified "))
            #expect(dialog.replaceButton.detailLabel.stringValue.hasSuffix("from “Documents”"))
            #expect(dialog.skipButton.detailLabel.stringValue.hasSuffix("in “Downloads”"))
            #expect(dialog.replaceButton.accessibilityLabel() == "Replace the file in the destination")
            let help = try #require(dialog.replaceButton.accessibilityHelp())
            #expect(help.hasPrefix("report.docx, 14.0 kilobytes, modified "))
            #expect(help.hasSuffix("from “Documents”"))
            #expect(dialog.window.title == "Replace or Skip Files")
            #expect(dialog.announcement == "Replace or Skip Files, The destination already has a file named “report.docx”")
            #expect(dialog.laterCheckbox == nil)
        }
    }

    @Test func severalConflictsUseThePluralTexts() async throws {
        let fixture = try await DialogFixture.make()
        await inLanguage("de") {
            let dialog = ReplaceOrSkipDialog(conflicts: [conflict("a.txt", remaining: 2), conflict("b.txt", remaining: 2)], job: Self.job,
                                             environment: fixture.environment)
            #expect(dialog.instructionLabel.stringValue == "Das Ziel enthält 2 Dateien mit denselben Namen")
            #expect(dialog.replaceButton.titleLabel.stringValue == "Die Dateien im Ziel ersetzen")
            #expect(dialog.skipButton.titleLabel.stringValue == "Diese Dateien überspringen")
            #expect(dialog.decideButton.titleLabel.stringValue == "Für jede Datei einzeln entscheiden")
            #expect(dialog.replaceButton.detailLabel.isHidden)
            #expect(dialog.replaceButton.accessibilityHelp() == "2 Dateien aus „Documents“")
            #expect(dialog.laterCheckbox?.title == "Für die nächsten 2 Konflikte übernehmen")
            #expect(dialog.stopButton.title == "Stoppen")
        }
        await inLanguage("en") {
            let dialog = ReplaceOrSkipDialog(conflicts: [conflict("a.txt", remaining: 2), conflict("b.txt", remaining: 2)], job: Self.job,
                                             environment: fixture.environment)
            #expect(dialog.instructionLabel.stringValue == "The destination has 2 files with the same names")
            #expect(dialog.laterCheckbox?.title == "Do this for the next 2 conflicts")
            #expect(dialog.laterCheckbox?.state == .on)
        }
    }

    // MARK: Keys and focus (A11Y-G013)

    @Test func commandKeysChooseAndReturnDoesNothing() async throws {
        let fixture = try await DialogFixture.make()
        let conflicts = [conflict("a.txt"), conflict("b.txt")]
        for (event, expected) in [(Keys.commandR, ReplaceOrSkipChoice.replace), (Keys.commandS, .skip), (Keys.commandL, .decide),
                                  (Keys.escape, .stop), (Keys.commandPeriod, .stop)] {
            let dialog = ReplaceOrSkipDialog(conflicts: conflicts, job: Self.job, environment: fixture.environment)
            fixture.host.onPresent = { presentation in
                #expect(deliver(Keys.returnKey, to: presentation.window))
                #expect(!dialog.window.isVisible)
                _ = deliver(event, to: presentation.window)
            }
            let result = await dialog.run(host: fixture.host, placement: .applicationModal)
            #expect(result.choice == expected)
        }
    }

    @Test func returnAloneNeverFinishesTheSheet() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = ReplaceOrSkipDialog(conflicts: [conflict("a.txt")], job: Self.job, environment: fixture.environment)
        let task = Task { await dialog.run(host: fixture.host, placement: .applicationModal) }
        let presentation = try await fixture.waitForPresentation()
        #expect(deliver(Keys.returnKey, to: presentation.window))
        await fixture.settle()
        #expect(fixture.host.visible.count == 1)
        dialog.choose(.skip)
        #expect(await task.value.choice == .skip)
    }

    @Test func initialFocusIsSkipAndTheTabOrderFollowsTheLayout() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = ReplaceOrSkipDialog(conflicts: [conflict("a.txt", remaining: 3), conflict("b.txt", remaining: 3)], job: Self.job,
                                         environment: fixture.environment)
        #expect(dialog.window.initialFirstResponder === dialog.skipButton)
        #expect(dialog.window.autorecalculatesKeyViewLoop)
        #expect(dialog.window.cancelButton === dialog.stopButton)
        let frames = [dialog.replaceButton, dialog.skipButton, dialog.decideButton].map { $0.convert($0.bounds, to: nil).minY }
        #expect(frames == frames.sorted(by: >), "Replace, Skip, Let me decide from top to bottom")
        #expect(dialog.replaceButton.accessibilityIdentifier() == "conflict.choice.replace")
        #expect(dialog.skipButton.accessibilityIdentifier() == "conflict.choice.skip")
        #expect(dialog.decideButton.accessibilityIdentifier() == "conflict.choice.decide")
        #expect(dialog.replaceButton.keyEquivalent == "r" && dialog.replaceButton.keyEquivalentModifierMask == .command)
    }

    @Test func theLaterConflictsCheckboxControlsTheStandingAnswer() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = ReplaceOrSkipDialog(conflicts: [conflict("a.txt", remaining: 2)], job: Self.job, environment: fixture.environment)
        dialog.laterCheckbox?.state = .off
        dialog.choose(.replace)
        #expect(await dialog.run(host: fixture.host, placement: .applicationModal) == ReplaceOrSkipResult(choice: .replace, appliesToLaterConflicts: false))
        let second = ReplaceOrSkipDialog(conflicts: [conflict("a.txt")], job: Self.job, environment: fixture.environment)
        second.choose(.skip)
        #expect(await second.run(host: fixture.host, placement: .applicationModal).appliesToLaterConflicts)
    }

    @Test func folderLinksOpenANewTab() async throws {
        let fixture = try await DialogFixture.make()
        fixture.installNavigation()
        let dialog = ReplaceOrSkipDialog(conflicts: [conflict("a.txt")], job: Self.job, environment: fixture.environment)
        let label = dialog.headerLabel
        let text = label.string as NSString
        let range = text.range(of: "Downloads", options: .backwards)
        #expect(range.location != NSNotFound)
        let link = label.textStorage?.attribute(.link, at: range.location, effectiveRange: nil) as? URL
        #expect(link?.path(percentEncoded: false).hasPrefix("/Users/alex/Downloads") == true)
        _ = label.delegate?.textView?(label, clickedOnLink: link as Any, at: range.location)
        #expect(fixture.openedFolders.map(\.standardizedFileURL.path) == ["/Users/alex/Downloads"])
    }

    // MARK: The flow

    @Test func replaceAndSkipAnswerTheBatchAndLaterConflicts() async throws {
        let fixture = try await DialogFixture.make()
        let conflicts = [conflict("a.txt", remaining: 4), conflict("b.txt", remaining: 4)]
        let flow = ConflictResolutionFlow(conflicts: conflicts, job: Self.job, environment: fixture.environment, host: fixture.host) { .applicationModal }
        fixture.host.onPresent = { presentation in _ = deliver(Keys.commandR, to: presentation.window) }
        let answer = await flow.run()
        #expect(answer.resolutions == [.replace, .replace])
        #expect(answer.standing == [.fileOntoFile: .replace])
        #expect(fixture.host.presentations.count == 1)
    }

    @Test func stoppingCancelsTheJob() async throws {
        let fixture = try await DialogFixture.make()
        let conflicts = [conflict("a.txt"), conflict("folder", kind: .folderOntoFolder)]
        let flow = ConflictResolutionFlow(conflicts: conflicts, job: Self.job, environment: fixture.environment, host: fixture.host) { .applicationModal }
        fixture.host.onPresent = { presentation in _ = deliver(Keys.escape, to: presentation.window) }
        let answer = await flow.run()
        #expect(answer.resolutions == [.cancel, .cancel])
        #expect(fixture.host.presentations.count == 1)
    }

    @Test func letMeDecideOpensTheDetailedDialogWithFileConflictsAndMismatches() async throws {
        let fixture = try await DialogFixture.make()
        let conflicts = [conflict("a.txt"), conflict("folder", kind: .folderOntoFolder), conflict("b.txt"),
                         conflict("x", kind: .typeMismatch, sourceSize: 10, destinationSize: nil)]
        let flow = ConflictResolutionFlow(conflicts: conflicts, job: Self.job, environment: fixture.environment, host: fixture.host) { .applicationModal }
        var step = 0
        fixture.host.onPresent = { presentation in
            step += 1
            switch step {
            case 1:
                _ = deliver(Keys.commandL, to: presentation.window)
            case 2:
                guard let details = flow.fileConflictsDialog else { return }
                #expect(details.model.rows.map(\.conflict.sourceName) == ["a.txt", "b.txt", "x"])
                details.set(.incoming, of: 0, to: true)
                details.set(.incoming, of: 1, to: true)
                details.set(.existing, of: 1, to: true)
                details.set(.incoming, of: 2, to: true)
                _ = deliver(Keys.returnKey, to: presentation.window)
            default:
                // Confirm Folder Replace: Yes.
                _ = deliver(Keys.returnKey, to: presentation.window)
            }
        }
        let answer = await flow.run()
        #expect(answer.resolutions == [.replace, .merge, .keepBoth, .replace])
        #expect(answer.standing.isEmpty)
        #expect(step == 3)
    }

    @Test func folderMergesAskPerFolderUntilApplyToAll() async throws {
        let fixture = try await DialogFixture.make()
        let conflicts = [conflict("A", kind: .folderOntoFolder), conflict("B", kind: .folderOntoFolder), conflict("C", kind: .folderOntoFolder)]
        let flow = ConflictResolutionFlow(conflicts: conflicts, job: Self.job, environment: fixture.environment, host: fixture.host) { .applicationModal }
        var step = 0
        fixture.host.onPresent = { presentation in
            step += 1
            let checkbox = presentation.window.button(identifier: "dialog.checkbox")
            #expect(checkbox != nil)
            if step == 1 {
                presentation.window.button(identifier: "dialog.button.skip")?.performClick(nil)
            } else {
                checkbox?.state = .on
                _ = deliver(Keys.returnKey, to: presentation.window)
            }
        }
        let answer = await flow.run()
        #expect(answer.resolutions == [.skip, .merge, .merge])
        #expect(answer.standing == [.folderOntoFolder: .merge])
        #expect(step == 2)
    }

    @Test func confirmFolderReplaceTexts() async throws {
        let fixture = try await DialogFixture.make()
        await inLanguage("de") {
            let content = FolderMergeAlert.content(for: conflict("Projekte", kind: .folderOntoFolder), offersApplyToAll: true)
            #expect(content.message == "Das Ziel enthält bereits einen Ordner namens „Projekte“.")
            #expect(content.accessibilityTitle == "Ersetzen des Ordners bestätigen")
            #expect(content.buttons.map(\.title) == ["Ja", "Überspringen", "Abbrechen"])
            #expect(content.checkboxTitle == "Für alle aktuellen Objekte wiederholen")
            let accessory = FolderMergeAlert.accessory(for: conflict("Projekte", kind: .folderOntoFolder), environment: fixture.environment)
            let texts = accessory.allSubviews.compactMap { ($0 as? NSTextField)?.stringValue }
            #expect(texts.contains("Diesen Ordner zusammenführen:"))
            #expect(texts.contains("mit diesem:"))
            #expect(texts.contains { $0.hasPrefix("Änderungsdatum: ") })
        }
    }

    @Test func typeMismatchesOfferSkipKeepBothAndCancel() async throws {
        let fixture = try await DialogFixture.make()
        let conflicts = [conflict("X", kind: .typeMismatch), conflict("Y", kind: .typeMismatch)]
        let flow = ConflictResolutionFlow(conflicts: conflicts, job: Self.job, environment: fixture.environment, host: fixture.host) { .applicationModal }
        fixture.host.onPresent = { presentation in
            presentation.window.button(identifier: "dialog.checkbox")?.state = .on
            presentation.window.button(identifier: "dialog.button.keepBoth")?.performClick(nil)
        }
        let answer = await flow.run()
        #expect(answer.resolutions == [.keepBoth, .keepBoth])
        #expect(answer.standing == [.typeMismatch: .keepBoth])
        await inLanguage("en") {
            let content = TypeMismatchAlert.content(for: conflict("X", kind: .typeMismatch), offersApplyToAll: false)
            #expect(content.buttons.map(\.title) == ["Skip", "Keep Both", "Cancel"])
            #expect(!content.buttons.contains { $0.title == "Replace" })
            #expect(content.checkboxTitle == nil)
        }
    }

    @Test func cancellingTheJobEndsTheFlow() async throws {
        let fixture = try await DialogFixture.make()
        let flow = ConflictResolutionFlow(conflicts: [conflict("a.txt")], job: Self.job, environment: fixture.environment, host: fixture.host) {
            .applicationModal
        }
        let task = Task { await flow.run() }
        _ = try await fixture.waitForPresentation()
        task.cancel()
        #expect(await task.value.resolutions == [.cancel])
        #expect(fixture.host.visible.isEmpty)
    }

    @Test func conflictSheetsGoToTheOperationsWindowAndPauseOnlyTheirJob() async throws {
        let fixture = try await DialogFixture.make()
        let placement = DialogPlacementResolver()
        let presenter = RecordingWindowPresenter()
        let dialogs = FileOperationDialogs(center: fixture.center, environment: fixture.environment, host: fixture.host, placement: placement,
                                           windowPresenter: presenter)
        let job = progress(items: 2)
        let task = Task { await dialogs.resolveConflicts([conflict("a.txt")], job: job, anchor: DialogAnchor(jobID: job.id)) }
        let presentation = try await fixture.waitForPresentation()
        #expect(presentation.placement == .sheet(parent: dialogs.operationsWindow.panel))
        #expect(presenter.calls == [.orderFront(makeKey: true)])
        #expect(dialogs.openConflictFlows[job.id] != nil)
        dialogs.openConflictFlows[job.id]?.replaceOrSkipDialog?.choose(.skip)
        #expect(await task.value.resolutions == [.skip])
        #expect(dialogs.openConflictFlows.isEmpty)
    }
}
