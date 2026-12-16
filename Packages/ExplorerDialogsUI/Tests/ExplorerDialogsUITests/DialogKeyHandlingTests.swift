import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// CMD-458 across every alert of round 1: ↩ chooses the default button, ⎋ and ⌘. the cancel
/// answer; "Replace or Skip Files" is the one exception (no default button).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DialogKeyHandlingTests {
    static var alerts: [(name: String, content: AlertContent)] {
        let conflict = conflict("a.txt", kind: .folderOntoFolder)
        return [
            ("permanent delete", ConfirmationContent.delete(DeleteConfirmation(kind: .deletePermanently, names: ["a"]))),
            ("trash", ConfirmationContent.delete(DeleteConfirmation(kind: .moveToTrash, names: ["a"]))),
            ("empty trash", ConfirmationContent.delete(DeleteConfirmation(kind: .emptyTrash, names: [], count: 3))),
            ("extension", ConfirmationContent.extensionChange(ExtensionChangeRequest(item: URL(filePath: "/a.txt"), oldExtension: "txt", newExtension: "md",
                                                                                   message: "M", useTitle: "Use", keepTitle: "Keep"))),
            ("dot", ConfirmationContent.leadingDot(LeadingDotRequest(name: ".a", message: "M", informativeText: nil, useTitle: "Use"))),
            ("unavailable", ConfirmationContent.locationUnavailable(LocationUnavailableRequest(location: .home, title: "T", message: "M",
                                                                                               offersReconnect: true, remountURL: nil))),
            ("access", ConfirmationContent.accessDenied(AccessDeniedRequest(blockingFolder: URL(filePath: "/x"), message: "M"), offersFullDiskAccess: true)),
            ("alias", ConfirmationContent.brokenAlias(BrokenAliasRequest(alias: URL(filePath: "/x"), rawTarget: nil, message: "M", isAlias: true))),
            ("connect", ConfirmationContent.connect(server: "s", itemName: "i")),
            ("drop box", ConfirmationContent.dropBox(DropBoxWarningRequest(destination: URL(filePath: "/x"), message: "M", itemCount: 1))),
            ("open many", ConfirmationContent.openMany(count: 20, verb: .open)),
            ("metadata", ConfirmationContent.metadataRead(MetadataReadConfirmation(property: .dimensions, itemCount: 2_000, volumeName: "v", message: "M"))),
            ("undo", ConfirmationContent.undoProblem(UndoProblemRequest(kind: .partial, message: "M", actionName: "Move", isRedo: false))),
            ("folder merge", FolderMergeAlert.content(for: conflict, offersApplyToAll: true)),
            ("type mismatch", TypeMismatchAlert.content(for: conflict, offersApplyToAll: false)),
            ("stop moving", FileOperationsModel.stopMovingContent(destinationName: "Archive")),
        ]
    }

    @Test func returnChoosesTheDefaultAndEscapeOrCommandPeriodTheCancelAnswer() async {
        let host = RecordingDialogHost()
        for (name, content) in Self.alerts {
            let primary = content.buttons.first { $0.role == .default }?.id
            for (event, expected) in [(Keys.returnKey, primary), (Keys.escape, content.escapeID), (Keys.commandPeriod, content.escapeID)] {
                let dialog = AlertDialog(content: content)
                host.onPresent = { _ in _ = dialog.handleKeyEquivalent(event) }
                let result = await dialog.run(host: host, placement: .applicationModal)
                #expect(result.buttonID == expected, "\(name): \(event.charactersIgnoringModifiers ?? "")")
            }
            #expect(content.buttons.count { $0.role == .default } == 1, "\(name) has one default button")
        }
    }

    @Test func destructiveButtonsNeverHaveReturn() {
        for (name, content) in Self.alerts {
            let dialog = AlertDialog(content: content)
            for button in dialog.buttons where button.hasDestructiveAction {
                #expect(button.keyEquivalent != "\r", "\(name)")
            }
        }
    }

    @Test func spaceOnAFocusedCheckboxNeverPressesTheDefaultButton() async throws {
        let fixture = try await DialogFixture.make()
        let failure = OperationFailure(error: ExplorerError(.readFailed, url: URL(filePath: "/a")), item: URL(filePath: "/a"))
        let dialog = OperationErrorDialog(failure: failure, job: progress(items: 5), environment: fixture.environment)
        let window = dialog.sheet.window
        #expect(!window.performKeyEquivalent(with: Keys.space), "Space is left to the focused control")
        #expect(dialog.sheet.checkbox != nil)
    }
}
