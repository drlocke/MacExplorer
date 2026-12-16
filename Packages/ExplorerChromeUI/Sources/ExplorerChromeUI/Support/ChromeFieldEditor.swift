import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// The base of the chrome's field editors (address field, search field): verbatim input like
/// ExplorerDesign's `FileNameFieldEditor` (OPS-G001: no substitutions, correction, completion,
/// checking or rich text; control characters are never inserted), plus the behaviour each field
/// adds in a subclass. `FileNameFieldEditor` is final, so the chrome keeps its own copy of the
/// verbatim configuration.
@MainActor
class ChromeFieldEditor: NSTextView {
    /// The pasteboard ⌘V reads (tests inject a private one).
    var pasteboardProvider: () -> NSPasteboard = { .general }
    /// The undo stack of the text being edited (⌘Z undoes typing, SRCH-009, NAV-034). It is the
    /// editor's own, so text edits never mix with the window's file-operation undo stack
    /// (OPS-106), and it starts empty with every editing session.
    let textUndoManager: UndoManager = {
        let manager = UndoManager()
        manager.groupsByEvent = true
        return manager
    }()

    init() {
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        let layoutManager = NSLayoutManager()
        layoutManager.addTextContainer(container)
        let storage = NSTextStorage()
        storage.addLayoutManager(layoutManager)
        super.init(frame: NSRect(x: 0, y: 0, width: 100, height: 20), textContainer: container)
        isFieldEditor = true
        applyVerbatimConfiguration()
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        isFieldEditor = true
        applyVerbatimConfiguration()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// Turns off every substitution, completion, checking and rich-text feature (OPS-G001).
    func applyVerbatimConfiguration() {
        isRichText = false
        importsGraphics = false
        allowsImageEditing = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        smartInsertDeleteEnabled = false
        enabledTextCheckingTypes = 0
        inlinePredictionType = .no
        mathExpressionCompletionType = .no
        writingToolsBehavior = .none
        usesFindBar = false
        isIncrementalSearchingEnabled = false
        usesInspectorBar = false
        allowsCharacterPickerTouchBarItem = false
        displaysLinkToolTips = false
        allowsUndo = true
    }

    override var undoManager: UndoManager? { textUndoManager }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        // A new editing session (the editor is shared by the window's fields of one kind).
        if accepted { textUndoManager.removeAllActions() }
        return accepted
    }

    // MARK: Undo and Redo (SRCH-009, NAV-034)

    /// Edit ▸ Undo (⌘Z) while the field edits. The menu sends a nil-targeted `undo:`, which
    /// `NSWindow` implements with the window's undo manager (the file operations, OPS-106) and
    /// which `NSTextView` does not implement. The editor is first responder, so it answers first
    /// and undoes the typing on its own stack; the file operations stay untouched while a field
    /// edits.
    @objc func undo(_ sender: Any?) {
        guard textUndoManager.canUndo else { return }
        textUndoManager.undo()
    }

    /// Edit ▸ Redo (⇧⌘Z) while the field edits.
    @objc func redo(_ sender: Any?) {
        guard textUndoManager.canRedo else { return }
        textUndoManager.redo()
    }

    /// Whether Undo or Redo has something to do in the field; menu items take the undo
    /// manager's title ("Undo Typing").
    private func validateUndo(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        switch item.action {
        case #selector(undo(_:))?:
            if textUndoManager.canUndo { (item as? NSMenuItem)?.title = textUndoManager.undoMenuItemTitle }
            return textUndoManager.canUndo
        case #selector(redo(_:))?:
            if textUndoManager.canRedo { (item as? NSMenuItem)?.title = textUndoManager.redoMenuItemTitle }
            return textUndoManager.canRedo
        default:
            return nil
        }
    }

    /// Whether the verbatim configuration still holds (tests).
    var isVerbatim: Bool {
        !isRichText && !isAutomaticQuoteSubstitutionEnabled && !isAutomaticDashSubstitutionEnabled && !isAutomaticTextReplacementEnabled
            && !isAutomaticSpellingCorrectionEnabled && !isContinuousSpellCheckingEnabled && !isGrammarCheckingEnabled
            && !isAutomaticTextCompletionEnabled && enabledTextCheckingTypes == 0 && inlinePredictionType == .no && isFieldEditor && allowsUndo
    }

    override func checkText(in range: NSRange, types checkingTypes: NSTextCheckingTypes, options: [NSSpellChecker.OptionKey: Any] = [:]) {}

    override func handleTextCheckingResults(_ results: [NSTextCheckingResult], forRange range: NSRange, types checkingTypes: NSTextCheckingTypes,
                                            options: [NSSpellChecker.OptionKey: Any] = [:], orthography: NSOrthography, wordCount: Int) {}

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if let action = item.action, FileNameFieldEditor.disabledTextServiceActions.contains(action) {
            (item as? NSMenuItem)?.state = .off
            return false
        }
        if let undoable = validateUndo(item) { return undoable }
        return super.validateUserInterfaceItem(item)
    }

    override func complete(_ sender: Any?) {}

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [.string] }

    override func paste(_ sender: Any?) { pastePlainText(from: pasteboardProvider()) }
    override func pasteAsPlainText(_ sender: Any?) { pastePlainText(from: pasteboardProvider()) }
    override func pasteAsRichText(_ sender: Any?) { pastePlainText(from: pasteboardProvider()) }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        pastePlainText(from: pboard)
        return true
    }

    /// The text a paste inserts (subclasses decide how line breaks are handled).
    func pastedText(from text: String) -> String {
        FileNameFieldEditor.sanitizedPaste(text)
    }

    /// Inserts the plain text of a pasteboard at the selection.
    func pastePlainText(from pasteboard: NSPasteboard) {
        guard let text = pasteboard.string(forType: .string) else { return }
        let inserted = pastedText(from: text)
        guard !inserted.isEmpty else { return }
        insertText(inserted, replacementRange: selectedRange())
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard let replacement = replacementString, !replacement.isEmpty, !hasMarkedText() else {
            return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        }
        let cleaned = String(replacement.unicodeScalars.filter { $0.properties.generalCategory != .control || $0 == "\t" }.map(Character.init))
        guard cleaned != replacement else { return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString) }
        if !cleaned.isEmpty, super.shouldChangeText(in: affectedCharRange, replacementString: cleaned) {
            replaceCharacters(in: affectedCharRange, with: cleaned)
            didChangeText()
        }
        return false
    }
}

// MARK: - Address field editor (NAV-034, NAV-061)

/// The field editor of the address field: `/` is a word boundary, so ⌥⌫ deletes one path
/// component at a time (`/Users/me/Documents` → `/Users/me/`) and a double-click selects one
/// component; pasted text keeps its first line (paths from chat apps end with `\n`).
@MainActor
final class AddressFieldEditor: ChromeFieldEditor {
    /// The path-component range around `index` in `text` (double-click selection).
    static func componentRange(in text: String, around index: Int) -> NSRange {
        let ns = text as NSString
        guard ns.length > 0 else { return NSRange(location: 0, length: 0) }
        let position = min(max(index, 0), ns.length - 1)
        if ns.character(at: position) == 0x2F { return NSRange(location: position, length: 1) }
        var start = position
        while start > 0, ns.character(at: start - 1) != 0x2F { start -= 1 }
        var end = position
        while end < ns.length, ns.character(at: end) != 0x2F { end += 1 }
        return NSRange(location: start, length: end - start)
    }

    /// The location ⌥⌫ deletes back to: the start of the previous path component, keeping the
    /// separator before it (`/Users/me/Documents|` → `/Users/me/|`).
    static func componentDeletionStart(in text: String, from caret: Int) -> Int {
        let ns = text as NSString
        var index = min(max(caret, 0), ns.length)
        guard index > 0 else { return 0 }
        // Skip separators directly before the caret, then the component itself.
        while index > 0, ns.character(at: index - 1) == 0x2F { index -= 1 }
        while index > 0, ns.character(at: index - 1) != 0x2F, ns.character(at: index - 1) != 0x20 { index -= 1 }
        return index
    }

    override func deleteWordBackward(_ sender: Any?) {
        let range = selectedRange()
        guard range.length == 0 else {
            super.deleteWordBackward(sender)
            return
        }
        let start = Self.componentDeletionStart(in: string, from: range.location)
        let deletion = NSRange(location: start, length: range.location - start)
        guard deletion.length > 0, shouldChangeText(in: deletion, replacementString: "") else { return }
        replaceCharacters(in: deletion, with: "")
        didChangeText()
        setSelectedRange(NSRange(location: start, length: 0))
    }

    override func selectionRange(forProposedRange proposedCharRange: NSRange, granularity: NSSelectionGranularity) -> NSRange {
        guard granularity == .selectByWord else { return super.selectionRange(forProposedRange: proposedCharRange, granularity: granularity) }
        let first = Self.componentRange(in: string, around: proposedCharRange.location)
        guard proposedCharRange.length > 0 else { return first }
        let last = Self.componentRange(in: string, around: NSMaxRange(proposedCharRange) - 1)
        return NSUnionRange(first, last)
    }
}

// MARK: - Search field editor (SRCH-008, SRCH-009)

/// The field editor of the search field: pasted line breaks and tabs are flattened to one line
/// (each run becomes one space, SRCH-009), and recognized AQS keywords and Boolean operators are
/// drawn in the link colour, unknown `word:` prefixes in the secondary colour (SRCH-008). The
/// colours are temporary layout attributes, so the text stays plain and copyable.
@MainActor
final class SearchFieldEditor: ChromeFieldEditor, NSTextStorageDelegate {
    /// `search.colorFilters`.
    var colorsFilters = true { didSet { rehighlight() } }
    /// The keyword language (English is always recognized; German adds `größe:`, `UND` …).
    var language: AQSKeywordTable.Language = .current { didSet { rehighlight() } }

    override init() {
        super.init()
        textStorage?.delegate = self
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        textStorage?.delegate = self
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// Flattens a pasted text: every run of line breaks and tabs becomes one space.
    static func flattened(_ text: String) -> String {
        var result = ""
        var inBreak = false
        for scalar in text.unicodeScalars {
            let isBreak = scalar == "\n" || scalar == "\r" || scalar == "\t" || scalar == "\u{2028}" || scalar == "\u{2029}"
            if isBreak {
                if !inBreak { result.append(" ") }
                inBreak = true
                continue
            }
            inBreak = false
            if scalar.properties.generalCategory == .control { continue }
            result.unicodeScalars.append(scalar)
        }
        return result
    }

    override func pastedText(from text: String) -> String {
        Self.flattened(text)
    }

    /// The highlight ranges of a text (pure; tests).
    static func highlightedRanges(in text: String, language: AQSKeywordTable.Language) -> [(range: NSRange, style: AQSLexer.HighlightStyle)] {
        AQSLexer(language: language).highlights(in: text).map { highlight in
            (NSRange(highlight.range, in: text), highlight.style)
        }
    }

    nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange,
                                 changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.rehighlight() }
        }
    }

    /// Recolours the keywords (after edits and setting changes).
    func rehighlight() {
        guard let layoutManager else { return }
        let text = string
        let full = NSRange(location: 0, length: (text as NSString).length)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
        guard colorsFilters, !text.isEmpty else { return }
        for (range, style) in Self.highlightedRanges(in: text, language: language) {
            let color: NSColor = style == .recognized ? .linkColor : .secondaryLabelColor
            layoutManager.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: range)
        }
    }

    /// The colour drawn at a character index (tests).
    func highlightColor(at index: Int) -> NSColor? {
        layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: index, effectiveRange: nil) as? NSColor
    }
}
