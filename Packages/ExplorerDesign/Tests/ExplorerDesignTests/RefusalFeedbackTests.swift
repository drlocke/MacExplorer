import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

/// A11Y-G121: a refused key beeps only together with the balloon's message; control characters
/// that are dropped alone are silent. A11Y-G049: ⎋ closes the balloon first and the edit goes
/// on; the next ⎋ cancels.
@Suite(.limitedConcurrency, .timeLimit(.minutes(1)))
@MainActor
struct RefusalFeedbackTests {
    private func editing() throws -> (NSWindow, FileNameTextField, FileNameFieldEditor, FileNameTextFieldTests.Recorder) {
        let window = makeWindow()
        let field = FileNameTextField(frame: NSRect(x: 20, y: 20, width: 240, height: 22))
        window.contentView?.addSubview(field)
        field.nameRules = .apfs
        let recorder = FileNameTextFieldTests.Recorder()
        field.fileNameDelegate = recorder
        field.balloon.announce = { _ in }
        field.beginEditing(name: "")
        let editor = try #require(field.fileNameEditor)
        return (window, field, editor, recorder)
    }

    @Test func controlCharactersAloneAreDroppedWithoutABeep() throws {
        let (window, field, editor, _) = try editing()
        var beeps = 0
        editor.feedback = { beeps += 1 }
        // The field's own handler shows the balloon; record the refusals next to it.
        var rejections: [FileNameFieldEditor.Rejection] = []
        let showsBalloon = editor.onRejection
        editor.onRejection = { rejection in
            rejections.append(rejection)
            showsBalloon?(rejection)
        }
        editor.insertText("a\u{7}b", replacementRange: editor.selectedRange())
        #expect(editor.string == "ab")
        #expect(rejections.count == 1)
        #expect(rejections.first?.message == nil)
        #expect(beeps == 0, "nothing would explain the beep")
        #expect(!field.balloon.isShown)

        // A forbidden character beeps and the balloon explains it.
        LocalizationOverride.$language.withValue("en") { editor.insertText(":", replacementRange: editor.selectedRange()) }
        #expect(beeps == 1)
        #expect(field.balloon.isShown)
        #expect(field.balloon.message == "A file name can’t contain a colon (:).")
        window.close()
    }

    @Test func escapeClosesTheBalloonBeforeItCancelsTheEdit() throws {
        let (window, field, editor, recorder) = try editing()
        editor.feedback = {}
        editor.insertText("x:", replacementRange: editor.selectedRange())
        #expect(field.balloon.isShown)
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(!field.balloon.isShown)
        #expect(recorder.ends.isEmpty, "the edit goes on")
        #expect(field.currentEditor() === editor)
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(recorder.ends.map(\.1) == [.cancel])
        window.close()
    }
}
