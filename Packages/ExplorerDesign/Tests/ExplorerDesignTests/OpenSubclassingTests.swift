import AppKit
import ExplorerDesign
import Foundation
import Testing

// This file imports ExplorerDesign without @testable: it compiles only while the classes that
// other packages subclass stay `open`.

/// A chrome-style field editor: verbatim input plus its own completion behaviour.
private final class CompletingFieldEditor: FileNameFieldEditor {
    private(set) var completions = 0

    override func complete(_ sender: Any?) {
        completions += 1
    }

    override func paste(_ sender: Any?) {
        super.paste(sender)
    }
}

/// A bar button that is an F6 stop in every keyboard mode.
private final class BarButton: AccessibleButton {
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Wave 4 round 1 request: FileNameFieldEditor is open, so the chrome's field editors subclass
/// it instead of copying its verbatim configuration.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct OpenSubclassingTests {
    @Test func fieldEditorsCanBeSubclassedOutsideTheModule() {
        let editor = CompletingFieldEditor()
        #expect(editor.isFieldEditor)
        #expect(editor.verbatimConfigurationIssues.isEmpty)
        editor.complete(nil)
        #expect(editor.completions == 1)
        let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let shared = FileNameFieldEditor.sharedEditor(for: window) { CompletingFieldEditor() }
        #expect(FileNameFieldEditor.sharedEditor(for: window) { CompletingFieldEditor() } === shared)
        window.close()
    }

    @Test func buttonsCanBeSubclassedOutsideTheModule() {
        let button = BarButton(symbolName: "xmark", label: AccessibleControlLabel(label: "Close"))
        button.takesFocusWithoutKeyboardNavigation = true
        #expect(button.acceptsFirstResponder)
        #expect(!button.mouseDownCanMoveWindow)
    }
}
