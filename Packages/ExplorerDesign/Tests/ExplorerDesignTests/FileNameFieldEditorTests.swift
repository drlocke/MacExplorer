import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import SwiftUI
import Testing
@testable import ExplorerDesign

/// Forces every macOS substitution setting on for this process (in memory: the volatile
/// argument domain, as the launch arguments `-NSAutomaticQuoteSubstitutionEnabled YES …` would)
/// and checks whether a plain `NSTextView` then changes typed text (the canary of OPS-G004).
@MainActor
enum VerbatimEnvironment {
    static let substitutionKeys = [
        "NSAutomaticQuoteSubstitutionEnabled", "NSAutomaticDashSubstitutionEnabled", "NSAutomaticTextReplacementEnabled",
        "NSAutomaticSpellingCorrectionEnabled", "NSAutomaticCapitalizationEnabled", "NSAutomaticPeriodSubstitutionEnabled",
    ]

    /// The samples of OPS-G004.
    static let samples = ["a--b 'c' \"d\"", "omw", "x -- y", "\"quoted\"", "It's"]

    private static var isForced = false

    static func forceSubstitutionsOn() {
        guard !isForced else { return }
        isForced = true
        let defaults = UserDefaults.standard
        var domain = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        for key in substitutionKeys { domain[key] = true }
        defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
    }

    /// Whether a plain text view substitutes at least one sample (the environment is conclusive).
    /// Substitutions are applied by the text checker, so each sample is checked and the main
    /// run loop gets time to deliver the results.
    static func canaryShowsSubstitution() async -> Bool {
        forceSubstitutionsOn()
        let window = makeWindow()
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 40))
        textView.isAutomaticQuoteSubstitutionEnabled = UserDefaults.standard.bool(forKey: "NSAutomaticQuoteSubstitutionEnabled")
        textView.isAutomaticDashSubstitutionEnabled = UserDefaults.standard.bool(forKey: "NSAutomaticDashSubstitutionEnabled")
        textView.isAutomaticTextReplacementEnabled = UserDefaults.standard.bool(forKey: "NSAutomaticTextReplacementEnabled")
        // Only the substitutions under test: data detection and spelling would consult the
        // user's contacts and dictionaries.
        textView.enabledTextCheckingTypes = NSTextCheckingResult.CheckingType.quote.rawValue | NSTextCheckingResult.CheckingType.dash.rawValue
            | NSTextCheckingResult.CheckingType.replacement.rawValue
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        window.contentView?.addSubview(textView)
        window.makeFirstResponder(textView)
        var changed = false
        for sample in samples {
            textView.string = ""
            for character in sample { textView.insertText(String(character), replacementRange: textView.selectedRange()) }
            textView.checkTextInDocument(nil)
            try? await Task.sleep(for: .milliseconds(300))
            if textView.string != sample { changed = true }
        }
        window.close()
        return changed
    }
}

/// OPS-G001, OPS-G002, OPS-G003, OPS-G004, OPS-086: the verbatim field editor.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct FileNameFieldEditorTests {
    func editingEditor(rules: NameValidator.NameRules = .apfs) throws -> (NSWindow, FileNameTextField, FileNameFieldEditor) {
        let window = makeWindow()
        let field = FileNameTextField(frame: NSRect(x: 20, y: 20, width: 240, height: 22))
        window.contentView?.addSubview(field)
        field.nameRules = rules
        field.beginEditing(name: "")
        let editor = try #require(field.fileNameEditor)
        editor.feedback = {}
        return (window, field, editor)
    }

    func type(_ text: String, into editor: FileNameFieldEditor) {
        for character in text { editor.insertText(String(character), replacementRange: editor.selectedRange()) }
    }

    @Test func everyEditorFlagIsOff() {
        let editor = FileNameFieldEditor()
        #expect(editor.verbatimConfigurationIssues.isEmpty, "\(editor.verbatimConfigurationIssues)")
        #expect(editor.isFieldEditor)
        #expect(!editor.isRichText && !editor.importsGraphics && !editor.allowsImageEditing)
        #expect(!editor.isAutomaticQuoteSubstitutionEnabled && !editor.isAutomaticDashSubstitutionEnabled)
        #expect(!editor.isAutomaticTextReplacementEnabled && !editor.isAutomaticSpellingCorrectionEnabled)
        #expect(!editor.isContinuousSpellCheckingEnabled && !editor.isGrammarCheckingEnabled)
        #expect(!editor.isAutomaticDataDetectionEnabled && !editor.isAutomaticLinkDetectionEnabled)
        #expect(!editor.isAutomaticTextCompletionEnabled && !editor.smartInsertDeleteEnabled)
        #expect(editor.enabledTextCheckingTypes == 0)
        #expect(editor.inlinePredictionType == .no && editor.mathExpressionCompletionType == .no)
        #expect(editor.writingToolsBehavior == .none)
        #expect(!editor.usesFindBar)
    }

    @Test func theFlagsStayOffWithEverySubstitutionForcedOn() throws {
        VerbatimEnvironment.forceSubstitutionsOn()
        let (window, _, editor) = try editingEditor()
        #expect(editor.verbatimConfigurationIssues.isEmpty)
        editor.isAutomaticQuoteSubstitutionEnabled = true
        editor.reassertVerbatimConfiguration()
        #expect(editor.verbatimConfigurationIssues.isEmpty)
        window.close()
    }

    @Test(.enabled("the canary text view shows substitutions (else the environment is inconclusive)") {
        await VerbatimEnvironment.canaryShowsSubstitution()
    })
    func typedNamesComeBackByteForByte() async throws {
        let (window, _, editor) = try editingEditor(rules: .forFileSystem("apfs"))
        for sample in VerbatimEnvironment.samples {
            editor.string = ""
            // `"` is allowed in APFS names; the samples contain no colon.
            type(sample, into: editor)
            editor.checkTextInDocument(nil)
            try? await Task.sleep(for: .milliseconds(300))
            #expect(Array(editor.string.utf8) == Array(sample.utf8), "\(sample) → \(editor.string)")
        }
        window.close()
    }

    @Test func textCheckingResultsAreNeverApplied() throws {
        let (window, _, editor) = try editingEditor()
        type("teh", into: editor)
        let correction = NSTextCheckingResult.correctionCheckingResult(range: NSRange(location: 0, length: 3), replacementString: "the")
        editor.handleTextCheckingResults([correction], forRange: NSRange(location: 0, length: 3), types: NSTextCheckingResult.CheckingType.correction.rawValue,
                                         options: [:], orthography: NSOrthography.defaultOrthography(forLanguage: "en"), wordCount: 1)
        #expect(editor.string == "teh")
        window.close()
    }

    // MARK: OPS-G002

    @Test func pastingInsertsTheFirstLineWithoutControlCharacters() throws {
        let pasteboard = TestPasteboard()
        pasteboard.pasteboard.clearContents()
        pasteboard.pasteboard.setString("line1\nline2\tx", forType: .string)
        let (window, _, editor) = try editingEditor()
        editor.pasteboardProvider = { pasteboard.pasteboard }
        editor.paste(nil)
        #expect(editor.string == "line1")
        editor.string = ""
        pasteboard.pasteboard.clearContents()
        pasteboard.pasteboard.setString("a\tb\u{7F}c\u{2028}d", forType: .string)
        editor.pasteAsPlainText(nil)
        #expect(editor.string == "abc")
        window.close()
    }

    @Test func richTextPastesAsPlainTextWithoutAddedSpaces() throws {
        let pasteboard = TestPasteboard()
        let rich = NSAttributedString(string: "Bold", attributes: [.font: NSFont.boldSystemFont(ofSize: 20)])
        pasteboard.pasteboard.clearContents()
        pasteboard.pasteboard.writeObjects([rich])
        let (window, _, editor) = try editingEditor()
        editor.pasteboardProvider = { pasteboard.pasteboard }
        type("x", into: editor)
        editor.pasteAsRichText(nil)
        #expect(editor.string == "xBold")
        window.close()
    }

    @Test func droppedFilesInsertNothing() {
        let editor = FileNameFieldEditor()
        #expect(editor.acceptableDragTypes.isEmpty)
        #expect(editor.readablePasteboardTypes == [.string])
    }

    @Test func sanitizedPasteRules() {
        #expect(FileNameFieldEditor.sanitizedPaste("line1\r\nline2") == "line1")
        #expect(FileNameFieldEditor.sanitizedPaste("a\u{0}b") == "ab")
        #expect(FileNameFieldEditor.sanitizedPaste("para\u{2029}graph") == "para")
        #expect(FileNameFieldEditor.sanitizedPaste("émoji 🙂") == "émoji 🙂")
    }

    // MARK: OPS-086

    @Test func aColonIsRejectedOnAPFSWithTheColonMessageAndASlashIsAccepted() throws {
        let (window, field, editor) = try editingEditor(rules: .apfs)
        var beeps = 0
        editor.feedback = { beeps += 1 }
        var rejections: [FileNameFieldEditor.Rejection] = []
        editor.onRejection = { rejections.append($0) }
        LocalizationOverride.withLanguage("en") { type("a:b/c", into: editor) }
        #expect(editor.string == "ab/c")
        #expect(beeps == 1)
        #expect(rejections.first?.message == "A file name can’t contain a colon (:).")
        #expect(rejections.first?.characters == [":"])
        _ = field
        window.close()
    }

    @Test func exFATRejectsTheWindowsSetWithItsList() throws {
        let (window, _, editor) = try editingEditor(rules: .exfat)
        var messages: [String?] = []
        editor.onRejection = { messages.append($0.message) }
        LocalizationOverride.withLanguage("en") { type("a?b", into: editor) }
        #expect(editor.string == "ab")
        let message = try #require(messages.first ?? nil)
        #expect(message.hasPrefix("A file name can’t contain any of the following characters:"))
        #expect(message.contains("\\ / : * ? \" < > |"))
        window.close()
    }

    @Test func windowsRulesEverywhereApplyOnAPFS() throws {
        let (window, _, editor) = try editingEditor(rules: .forFileSystem("apfs", windowsRulesEverywhere: true))
        type("x|y", into: editor)
        #expect(editor.string == "xy")
        window.close()
    }

    @Test func pastingStripsRejectedCharactersAndShowsTheMessage() throws {
        let pasteboard = TestPasteboard()
        pasteboard.pasteboard.clearContents()
        pasteboard.pasteboard.setString("a:b?c", forType: .string)
        let (window, _, editor) = try editingEditor(rules: .apfs)
        editor.pasteboardProvider = { pasteboard.pasteboard }
        var messages: [String?] = []
        editor.onRejection = { messages.append($0.message) }
        LocalizationOverride.withLanguage("en") { editor.paste(nil) }
        #expect(editor.string == "ab?c")
        #expect(messages == ["A file name can’t contain a colon (:)."])
        window.close()
    }

    @Test func imeCompositionIsNotFilteredBeforeCommit() throws {
        let (window, _, editor) = try editingEditor(rules: .apfs)
        var rejections = 0
        editor.onRejection = { _ in rejections += 1 }
        editor.setMarkedText(":", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(editor.hasMarkedText())
        #expect(editor.string == ":")
        #expect(rejections == 0)
        editor.insertText("ア", replacementRange: editor.markedRange())
        #expect(editor.string == "ア")
        #expect(rejections == 0)
        window.close()
    }

    @Test func namesLongerThan255BytesAreRefused() throws {
        let (window, _, editor) = try editingEditor(rules: .apfs)
        editor.string = String(repeating: "a", count: 254)
        var messages: [String?] = []
        editor.onRejection = { messages.append($0.message) }
        LocalizationOverride.withLanguage("en") {
            type("b", into: editor)
            type("c", into: editor)
        }
        #expect(editor.string.utf8.count == 255)
        #expect(messages == ["The name is too long."])
        // A multi-byte character that would cross the limit is refused too.
        editor.string = String(repeating: "a", count: 254)
        type("ü", into: editor)
        #expect(editor.string.utf8.count == 254)
        window.close()
    }

    @Test func pathAndSearchFieldsAcceptEveryCharacter() {
        let path = FileNameFieldEditor.filter("~/a:b/c?", replacing: NSRange(location: 0, length: 0), in: "", policy: .path, truncatesToFit: true)
        #expect(path.accepted == "~/a:b/c?" && path.rejection == nil)
        let search = FileNameFieldEditor.filter("kind:pdf\u{1}", replacing: NSRange(location: 0, length: 0), in: "", policy: .search, truncatesToFit: true)
        #expect(search.accepted == "kind:pdf")
        #expect(search.rejection?.message == nil)
    }

    // MARK: OPS-G003

    @Test func substitutionAndSpellingItemsAreDisabledTransformationsStayEnabled() throws {
        let (window, _, editor) = try editingEditor()
        for action in FileNameFieldEditor.disabledTextServiceActions {
            let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
            #expect(!editor.validateUserInterfaceItem(item), "\(action)")
        }
        #expect(editor.validateUserInterfaceItem(NSMenuItem(title: "", action: #selector(NSResponder.uppercaseWord(_:)), keyEquivalent: "")))
        editor.toggleAutomaticQuoteSubstitution(nil)
        editor.toggleContinuousSpellChecking(nil)
        #expect(editor.verbatimConfigurationIssues.isEmpty)
        type("make me", into: editor)
        editor.selectAll(nil)
        editor.uppercaseWord(nil)
        #expect(editor.string == "MAKE ME")
        window.close()
    }

    // MARK: Installation

    @Test func oneEditorPerWindowInstalledByTheCells() throws {
        let first = makeWindow(), second = makeWindow()
        #expect(FileNameFieldEditor.editor(for: first) === FileNameFieldEditor.editor(for: first))
        #expect(FileNameFieldEditor.editor(for: first) !== FileNameFieldEditor.editor(for: second))
        let search = NSSearchField(frame: NSRect(x: 0, y: 0, width: 100, height: 22))
        search.cell = FileNameSearchFieldCell(textCell: "")
        first.contentView?.addSubview(search)
        let searchEditor = try #require(search.cell?.fieldEditor(for: search) as? FileNameFieldEditor)
        #expect(searchEditor.inputPolicy == .search)
        let combo = NSComboBox(frame: NSRect(x: 0, y: 30, width: 100, height: 22))
        combo.cell = FileNameComboBoxCell(textCell: "")
        first.contentView?.addSubview(combo)
        #expect((combo.cell?.fieldEditor(for: combo) as? FileNameFieldEditor)?.inputPolicy == .path)
        #expect(FileNameFieldEditor.fieldEditor(for: first, client: combo) === FileNameFieldEditor.editor(for: first))
        #expect(FileNameFieldEditor.fieldEditor(for: first, client: NSTextField()) == nil)
        first.close()
        second.close()
    }
}

/// OPS-085, OPS-086: the inline rename field.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct FileNameTextFieldTests {
    @MainActor
    final class Recorder: FileNameTextFieldDelegate {
        var ends: [(String, FileNameEditEnd)] = []
        func fileNameTextField(_ field: FileNameTextField, didEndEditing name: String, with end: FileNameEditEnd) {
            ends.append((name, end))
        }
    }

    func editing(_ name: String, rules: NameValidator.NameRules = .apfs) throws -> (NSWindow, FileNameTextField, Recorder) {
        let window = makeWindow()
        let field = FileNameTextField(frame: NSRect(x: 20, y: 20, width: 240, height: 22))
        window.contentView?.addSubview(field)
        field.nameRules = rules
        let recorder = Recorder()
        field.fileNameDelegate = recorder
        field.balloon.announce = { _ in }
        field.beginEditing(name: name)
        try #require(field.fileNameEditor).feedback = {}
        return (window, field, recorder)
    }

    @Test func editingSelectsTheStem() throws {
        let (window, field, _) = try editing("Report.final.pdf")
        let editor = try #require(field.fileNameEditor)
        #expect(editor.selectedRange() == NSRange(location: 0, length: 12))
        #expect(FileNameTextField.stemRange(of: "Folder.v2", isFolder: true) == "Folder.v2".startIndex..<"Folder.v2".endIndex)
        #expect(FileNameTextField.stemRange(of: ".profile") == ".profile".startIndex..<".profile".endIndex)
        window.close()
    }

    @Test func editingAnItemSelectsCoresEditableRange() throws {
        let (window, field, _) = try editing("")
        let editor = try #require(field.fileNameEditor)
        field.beginEditing(item: TestItems.file("Quarterly Report.pdf"))
        #expect(editor.string == "Quarterly Report.pdf")
        #expect(editor.selectedRange() == NSRange(location: 0, length: 16))
        field.beginEditing(item: TestItems.folder("Archive.2026"))
        #expect(editor.string == "Archive.2026")
        #expect(editor.selectedRange() == NSRange(location: 0, length: 12))
        #expect(field.originalName == "Archive.2026")
        // A hidden extension stays hidden and the whole shown name is selected.
        field.beginEditing(item: TestItems.file("Quarterly Report.pdf"), formatter: DisplayNameFormatter(showsExtensions: false))
        #expect(editor.string == "Quarterly Report")
        #expect(editor.selectedRange() == NSRange(location: 0, length: 16))
        window.close()
    }

    @Test func tabShiftTabReturnAndEscapeEndTheRename() throws {
        let (window, field, recorder) = try editing("A.txt")
        let editor = try #require(field.fileNameEditor)
        #expect(field.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
        #expect(recorder.ends.last?.1 == .commitAndMoveNext)
        field.beginEditing(name: "B.txt")
        #expect(field.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertBacktab(_:))))
        #expect(recorder.ends.last?.1 == .commitAndMovePrevious)
        field.beginEditing(name: "C.txt")
        editor.insertText("X", replacementRange: editor.selectedRange())
        #expect(field.control(field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        #expect(recorder.ends.last?.0 == "C.txt")
        #expect(recorder.ends.last?.1 == .cancel)
        field.beginEditing(name: "D.txt")
        #expect(field.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        #expect(recorder.ends.last?.1 == .commit)
        #expect(field.control(field, textView: editor, doCommandBy: #selector(NSResponder.complete(_:))))
        #expect(!field.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveLeft(_:))))
        #expect(recorder.ends.count == 4)
        window.close()
    }

    @Test func optionReturnControlReturnAndOptionTabInsertNothingAndKeepEditing() throws {
        let (window, field, recorder) = try editing("Name.txt")
        let editor = try #require(field.fileNameEditor)
        for selector in [#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), #selector(NSResponder.insertLineBreak(_:)),
                         #selector(NSResponder.insertTabIgnoringFieldEditor(_:)), #selector(NSResponder.insertParagraphSeparator(_:))] {
            #expect(field.control(field, textView: editor, doCommandBy: selector), "\(selector)")
        }
        // A tab or line break that arrives as text (⌃⇥ with a single tab) is refused too.
        editor.insertText("\t", replacementRange: NSRange(location: editor.string.count, length: 0))
        editor.insertText("\n", replacementRange: NSRange(location: editor.string.count, length: 0))
        #expect(editor.string == "Name.txt")
        #expect(recorder.ends.isEmpty)
        #expect(field.currentEditor() != nil)
        window.close()
    }

    @Test func clickingElsewhereCommits() throws {
        let (window, field, recorder) = try editing("Name.txt")
        let editor = try #require(field.fileNameEditor)
        editor.insertText("Other", replacementRange: NSRange(location: 0, length: 4))
        let elsewhere = NSView(frame: NSRect(x: 0, y: 100, width: 50, height: 50))
        final class Focusable: NSView { override var acceptsFirstResponder: Bool { true } }
        let target = Focusable(frame: elsewhere.frame)
        window.contentView?.addSubview(target)
        #expect(window.makeFirstResponder(target))
        #expect(recorder.ends.count == 1)
        #expect(recorder.ends.last?.0 == "Other.txt")
        #expect(recorder.ends.last?.1 == .commit)
        window.close()
    }

    @Test func commandZUndoesTypingOnlyAndNeverTouchesTheWindowsUndoManager() throws {
        final class Delegate: NSObject, NSWindowDelegate {
            let fileHistory = UndoManager()
            func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { fileHistory }
        }
        let delegate = Delegate()
        delegate.fileHistory.groupsByEvent = false
        let (window, field, _) = try editing("Name.txt")
        window.delegate = delegate
        let editor = try #require(field.fileNameEditor)
        #expect(editor.undoManager !== delegate.fileHistory)
        #expect(editor.undoManager === editor.textUndoHistory)
        // The file history holds an earlier file operation (OPS-111: compared by its undo
        // action name before and after typing).
        final class Target: NSObject {}
        let target = Target()
        delegate.fileHistory.beginUndoGrouping()
        delegate.fileHistory.registerUndo(withTarget: target) { _ in }
        delegate.fileHistory.setActionName("Rename")
        delegate.fileHistory.endUndoGrouping()
        let actionName = delegate.fileHistory.undoActionName
        #expect(actionName == "Rename")
        editor.textUndoHistory.groupsByEvent = false
        editor.textUndoHistory.beginUndoGrouping()
        editor.insertText("Typed", replacementRange: NSRange(location: 0, length: 4))
        editor.textUndoHistory.endUndoGrouping()
        #expect(editor.string == "Typed.txt")
        #expect(delegate.fileHistory.undoActionName == actionName)
        #expect(editor.textUndoHistory.canUndo)
        editor.textUndoHistory.undo()
        #expect(editor.string == "Name.txt")
        // ⌘Z in the editor undid the typing only: the file operation is still the next undo.
        #expect(delegate.fileHistory.canUndo)
        #expect(delegate.fileHistory.undoActionName == actionName)
        // A new session starts with an empty text history.
        field.beginEditing(name: "Next.txt")
        #expect(!editor.textUndoHistory.canUndo)
        editor.textUndoHistory.groupsByEvent = true
        window.delegate = nil
        window.close()
    }

    @Test func refusedCharactersOpenTheBalloonAndTheNextValidKeyClosesIt() throws {
        let (window, field, _) = try editing("Name.txt")
        let editor = try #require(field.fileNameEditor)
        var announcements: [String] = []
        field.balloon.announce = { announcements.append($0) }
        LocalizationOverride.withLanguage("en") {
            editor.insertText(":", replacementRange: editor.selectedRange())
        }
        #expect(field.balloon.message == "A file name can’t contain a colon (:).")
        #expect(announcements == ["A file name can’t contain a colon (:)."])
        editor.insertText("x", replacementRange: editor.selectedRange())
        #expect(!field.balloon.isShown)
        window.close()
    }

    /// A11Y-G081, A11Y-G083: the balloon's message has the body size of the app's text scale and
    /// wraps to a width that grows with it; an open balloon follows a live change.
    @Test func theBalloonFollowsTheAppTextSize() throws {
        let (window, field, _) = try editing("Name.txt")
        let editor = try #require(field.fileNameEditor)
        field.balloon.typography = Typography(scale: 2.25)
        LocalizationOverride.withLanguage("de") {
            editor.insertText(":", replacementRange: editor.selectedRange())
        }
        #expect(field.balloon.isShown)
        let label = try #require(field.balloon.messageLabel)
        #expect(label.font?.pointSize == Typography(scale: 2.25).pointSize(.body))
        #expect(label.preferredMaxLayoutWidth == (BalloonViewController.textWidth * 2.25).rounded())
        let large = label.fittingSize
        field.balloon.typography = Typography(scale: 1)
        #expect(label.font?.pointSize == Typography.bodySize)
        #expect(label.preferredMaxLayoutWidth == BalloonViewController.textWidth)
        #expect(label.fittingSize.height < large.height || label.fittingSize.width < large.width)
        window.close()
    }

    @Test func theBalloonClosesAfterItsDurationOnlyWhenAskedTo() async throws {
        let balloon = ValidationBalloon()
        balloon.announce = { _ in }
        balloon.displayDuration = .milliseconds(30)
        balloon.closesAutomatically = true
        balloon.show("Message", below: NSView())
        #expect(balloon.isShown)
        let closed = await waitUntil { !balloon.isShown }
        #expect(closed)
    }

    @Test func theBalloonHasNoTimeLimitByDefault() async throws {
        // A11Y-G026: an error explanation never disappears on its own.
        let balloon = ValidationBalloon()
        balloon.announce = { _ in }
        #expect(!balloon.closesAutomatically)
        balloon.displayDuration = .milliseconds(10)
        balloon.show("Message", below: NSView())
        try await Task.sleep(for: .milliseconds(120))
        #expect(balloon.isShown)
        balloon.close()
        #expect(!balloon.isShown)
    }

    @Test func commitValidationUsesTheNameRules() throws {
        let (window, field, _) = try editing("Report.pdf")
        field.stringValue = "Report.txt"
        let validation = field.validation(isFolder: false)
        #expect(validation.warnings.contains { if case .extensionChange = $0 { true } else { false } })
        field.stringValue = "CON"
        field.nameRules = .exfat
        #expect(!field.validation(isFolder: false).isValid)
        window.close()
    }

    @Test func nameFieldsForwardEditsToTheirBinding() {
        var text = "Old"
        let binding = Binding(get: { text }, set: { text = $0 })
        var submitted = 0
        let nameField = NameField(text: binding, policy: .name(.apfs), placeholder: "Name") { submitted += 1 }
        let coordinator = nameField.makeCoordinator()
        let control = NSTextField(string: "New")
        coordinator.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: control))
        #expect(text == "New")
        #expect(coordinator.control(control, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:))))
        #expect(submitted == 1)
    }
}
