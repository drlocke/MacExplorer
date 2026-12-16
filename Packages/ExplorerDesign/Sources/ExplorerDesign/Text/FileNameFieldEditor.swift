import AppKit
import ExplorerCore
import Foundation

/// The field editor of every MacExplorer name, path and search field (OPS-G001, OPS-G002,
/// OPS-G003, OPS-086): it never changes what the user types.
///
/// - **Verbatim**: no smart quotes, dash substitution, text replacement, autocorrection,
///   capitalization, double-space period, inline prediction, math completion, spelling or
///   grammar underline, data or link detection, Writing Tools, find bar, rich text or images
///   (``applyVerbatimConfiguration()``). Text-checking results are never applied, whatever the
///   system settings say, and the Substitutions and Spelling items of the Edit menu are
///   disabled while a name field edits; Transformations stay available.
/// - **Paste, drop, dictation** (OPS-G002): pasting (⌘V, ⌥⇧⌘V) inserts plain text only, cut at
///   the first line break, with control characters removed; dropped files insert nothing.
/// - **Name rules** (OPS-086): with ``InputPolicy/name(_:)`` characters the destination volume
///   rejects are refused while typing (beep + ``onRejection`` for the balloon; dropped control
///   characters alone are silent) and stripped from pasted text; the UTF-8 form stays within the
///   volume's limit. IME composition is never
///   filtered before it is committed.
///
/// One editor per window (``editor(for:)``) is installed by ``FileNameTextFieldCell``,
/// ``FileNameSearchFieldCell`` and ``FileNameComboBoxCell``; windows may also return it from
/// `windowWillReturnFieldEditor(_:to:)` (``fieldEditor(for:client:)``). The editors live in an
/// associated object of their window, so asking for one is safe at any time, also while AppKit
/// deallocates a window whose field was editing (no weak reference is formed then).
///
/// The class is open: fields with behaviour of their own (the address bar's completion, the
/// search field's tokens) subclass it and keep the verbatim configuration, the paste rules and
/// the input policy; ``sharedEditor(for:make:)`` keeps one editor per window and subclass.
@MainActor
open class FileNameFieldEditor: NSTextView {
    /// What the edited field accepts.
    public enum InputPolicy: Hashable, Sendable {
        /// A file or folder name for a destination volume: its forbidden characters and length
        /// limit apply (OPS-086).
        case name(NameValidator.NameRules)
        /// A path (address bar, Go to Folder, Connect to Server): every character is allowed.
        case path
        /// Search text (including AQS): every character is allowed.
        case search
    }

    /// A refused input.
    public struct Rejection: Hashable, Sendable {
        /// The characters that were refused (control characters included).
        public var characters: [Character]
        /// The name would exceed the volume's length limit.
        public var isTooLong: Bool
        /// The balloon text: the colon message, the Windows character list, or "The name is too
        /// long."; `nil` when only control characters were dropped (silently, A11Y-G121).
        public var message: String?
    }

    /// The policy of the field being edited.
    public var inputPolicy: InputPolicy = .search

    /// The pasteboard ⌘V reads (tests inject a private pasteboard).
    public var pasteboardProvider: @MainActor () -> NSPasteboard = { .general }

    /// Called when input was refused (the owner shows the balloon).
    public var onRejection: (@MainActor (Rejection) -> Void)?

    /// Called when valid input was accepted (the balloon closes on the next valid key).
    public var onAcceptedInput: (@MainActor () -> Void)?

    /// The audible feedback of a refused key (`NSSound.beep()`; tests count it).
    public var feedback: @MainActor () -> Void = { NSSound.beep() } // lint:allow refused key: the owner's OPS-086 balloon shows and announces the message

    private var isComposing = false
    private var isInsertingSanitizedText = false
    /// The text undo of the current editing session (OPS-085, OPS-111).
    private let textUndoManager = UndoManager()

    // MARK: Creation

    /// A verbatim field editor.
    public init() {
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

    /// Unavailable; field editors are created in code.
    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        isFieldEditor = true
        applyVerbatimConfiguration()
    }

    public override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        isFieldEditor = true
        applyVerbatimConfiguration()
    }

    // MARK: Text undo (OPS-085, OPS-111)

    /// Typing, pasting and deleting register their undo here, never in the window's undo manager:
    /// ⌘Z in a rename, address or search field undoes text only and the file history (Edit ▸
    /// Undo of file operations) stays untouched.
    open override var undoManager: UndoManager? { textUndoManager }

    /// The text undo history of the field being edited (tests).
    public var textUndoHistory: UndoManager { textUndoManager }

    open override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        // Every editing session starts with an empty text undo history.
        if became { textUndoManager.removeAllActions() }
        return became
    }

    /// The editors of one window by editor class (the window's associated object).
    private final class EditorStore: NSObject {
        var editors: [ObjectIdentifier: FileNameFieldEditor] = [:]
    }

    private static let storeKey = UnsafeRawPointer(UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1))

    /// The shared editor of a window (one per window, created on first use).
    public static func editor(for window: NSWindow) -> FileNameFieldEditor {
        sharedEditor(for: window) { FileNameFieldEditor() }
    }

    /// The shared editor of a subclass for a window: one per window and class, created with
    /// `make` on first use and released with the window.
    public static func sharedEditor<Editor: FileNameFieldEditor>(for window: NSWindow, make: () -> Editor) -> Editor {
        let store: EditorStore
        if let existing = objc_getAssociatedObject(window, storeKey) as? EditorStore {
            store = existing
        } else {
            store = EditorStore()
            objc_setAssociatedObject(window, storeKey, store, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        let key = ObjectIdentifier(Editor.self)
        if let editor = store.editors[key] as? Editor { return editor }
        let editor = make()
        store.editors[key] = editor
        return editor
    }

    /// The fallback for `NSWindowDelegate.windowWillReturnFieldEditor(_:to:)`: the window's
    /// editor for MacExplorer's name, path and search fields, `nil` (the default editor) else.
    public static func fieldEditor(for window: NSWindow, client: Any?) -> FileNameFieldEditor? {
        guard let control = client as? NSControl else { return nil }
        switch control.cell {
        case is FileNameTextFieldCell, is FileNameSearchFieldCell, is FileNameComboBoxCell: return editor(for: window)
        default: return nil
        }
    }

    // MARK: Verbatim configuration (OPS-G001)

    /// Turns off every substitution, completion, checking and rich-text feature.
    open func applyVerbatimConfiguration() {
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
    }

    /// The flags that differ from the verbatim configuration (empty when verbatim).
    public var verbatimConfigurationIssues: [String] {
        var issues: [String] = []
        func check(_ value: Bool, _ name: String) { if value { issues.append(name) } }
        check(isRichText, "isRichText")
        check(importsGraphics, "importsGraphics")
        check(allowsImageEditing, "allowsImageEditing")
        check(isAutomaticQuoteSubstitutionEnabled, "isAutomaticQuoteSubstitutionEnabled")
        check(isAutomaticDashSubstitutionEnabled, "isAutomaticDashSubstitutionEnabled")
        check(isAutomaticTextReplacementEnabled, "isAutomaticTextReplacementEnabled")
        check(isAutomaticSpellingCorrectionEnabled, "isAutomaticSpellingCorrectionEnabled")
        check(isContinuousSpellCheckingEnabled, "isContinuousSpellCheckingEnabled")
        check(isGrammarCheckingEnabled, "isGrammarCheckingEnabled")
        check(isAutomaticDataDetectionEnabled, "isAutomaticDataDetectionEnabled")
        check(isAutomaticLinkDetectionEnabled, "isAutomaticLinkDetectionEnabled")
        check(isAutomaticTextCompletionEnabled, "isAutomaticTextCompletionEnabled")
        check(smartInsertDeleteEnabled, "smartInsertDeleteEnabled")
        check(enabledTextCheckingTypes != 0, "enabledTextCheckingTypes")
        check(inlinePredictionType != .no, "inlinePredictionType")
        check(mathExpressionCompletionType != .no, "mathExpressionCompletionType")
        check(writingToolsBehavior != .none, "writingToolsBehavior")
        check(usesFindBar, "usesFindBar")
        check(!isFieldEditor, "isFieldEditor")
        return issues
    }

    /// Re-asserts the configuration when an editing session begins; a changed flag is logged as
    /// a fault (something turned a substitution back on).
    public func reassertVerbatimConfiguration() {
        let issues = verbatimConfigurationIssues
        if !issues.isEmpty {
            Log.ui.fault("File name field editor lost its verbatim configuration: \(issues.joined(separator: ", "), privacy: .public)")
        }
        applyVerbatimConfiguration()
    }

    // MARK: Text checking and substitutions stay off (OPS-G001, OPS-G003)

    open override func checkText(in range: NSRange, types checkingTypes: NSTextCheckingTypes, options: [NSSpellChecker.OptionKey: Any] = [:]) {}

    open override func handleTextCheckingResults(_ results: [NSTextCheckingResult], forRange range: NSRange, types checkingTypes: NSTextCheckingTypes,
                                                   options: [NSSpellChecker.OptionKey: Any] = [:], orthography: NSOrthography, wordCount: Int) {}

    /// The Edit-menu actions that stay disabled while a name field edits (OPS-G003).
    public static let disabledTextServiceActions: Set<Selector> = [
        #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:)), #selector(NSTextView.toggleAutomaticDashSubstitution(_:)),
        #selector(NSTextView.toggleAutomaticTextReplacement(_:)), #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)),
        #selector(NSTextView.toggleContinuousSpellChecking(_:)), #selector(NSTextView.toggleGrammarChecking(_:)),
        #selector(NSTextView.toggleSmartInsertDelete(_:)), #selector(NSTextView.toggleAutomaticLinkDetection(_:)),
        #selector(NSTextView.toggleAutomaticDataDetection(_:)), #selector(NSTextView.toggleAutomaticTextCompletion(_:)),
        #selector(NSTextView.orderFrontSubstitutionsPanel(_:)), #selector(NSText.checkSpelling(_:)), #selector(NSText.showGuessPanel(_:)),
        #selector(NSTextView.checkTextInDocument(_:)), #selector(NSTextView.checkTextInSelection(_:)),
    ]

    open override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if let action = item.action, Self.disabledTextServiceActions.contains(action) {
            (item as? NSMenuItem)?.state = .off
            return false
        }
        return super.validateUserInterfaceItem(item)
    }

    open override func toggleAutomaticQuoteSubstitution(_ sender: Any?) {}
    open override func toggleAutomaticDashSubstitution(_ sender: Any?) {}
    open override func toggleAutomaticTextReplacement(_ sender: Any?) {}
    open override func toggleAutomaticSpellingCorrection(_ sender: Any?) {}
    open override func toggleContinuousSpellChecking(_ sender: Any?) {}
    open override func toggleGrammarChecking(_ sender: Any?) {}
    open override func toggleSmartInsertDelete(_ sender: Any?) {}
    open override func toggleAutomaticLinkDetection(_ sender: Any?) {}
    open override func toggleAutomaticDataDetection(_ sender: Any?) {}
    open override func toggleAutomaticTextCompletion(_ sender: Any?) {}
    open override func orderFrontSubstitutionsPanel(_ sender: Any?) {}
    open override func checkSpelling(_ sender: Any?) {}
    open override func showGuessPanel(_ sender: Any?) {}
    open override func checkTextInDocument(_ sender: Any?) {}
    open override func checkTextInSelection(_ sender: Any?) {}

    /// No completion is ever offered or accepted (⇥ and ↩ keep their meaning, OPS-G003).
    open override func complete(_ sender: Any?) {}

    // MARK: Paste, drop, dictation (OPS-G002)

    open override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    open override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [] }

    open override func paste(_ sender: Any?) { pastePlainText(from: pasteboardProvider()) }

    open override func pasteAsPlainText(_ sender: Any?) { pastePlainText(from: pasteboardProvider()) }

    open override func pasteAsRichText(_ sender: Any?) { pastePlainText(from: pasteboardProvider()) }

    open override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        pastePlainText(from: pboard)
        return true
    }

    open override func readSelection(from pboard: NSPasteboard) -> Bool {
        pastePlainText(from: pboard)
        return true
    }

    /// Inserts the plain text of a pasteboard: the first line, control characters removed, then
    /// the name rules.
    public func pastePlainText(from pasteboard: NSPasteboard) {
        guard let text = pasteboard.string(forType: .string) else { return }
        insertSanitized(Self.sanitizedPaste(text), isPaste: true)
    }

    /// The pasted text before the name rules: cut at the first line break (CR, LF, U+2028,
    /// U+2029), control characters (U+0000–U+001F incl. TAB, U+007F) removed.
    public nonisolated static func sanitizedPaste(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar == "\n" || scalar == "\r" || scalar == "\u{2028}" || scalar == "\u{2029}" { break }
            if scalar.value < 0x20 || scalar.value == 0x7F { continue }
            scalars.append(scalar)
        }
        return String(scalars)
    }

    // MARK: Filtering (OPS-086)

    /// The result of applying the input policy to replacement text.
    public struct FilterResult: Hashable, Sendable {
        /// The text that may be inserted.
        public var accepted: String
        /// The refusal, if any.
        public var rejection: Rejection?
    }

    /// Applies the policy to `replacement` replacing `range` of `current`.
    public nonisolated static func filter(_ replacement: String, replacing range: NSRange, in current: String, policy: InputPolicy,
                                          truncatesToFit: Bool) -> FilterResult {
        var rejected: [Character] = []
        var accepted = ""
        switch policy {
        case .path, .search:
            for character in replacement {
                if character.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .control }) {
                    if !rejected.contains(character) { rejected.append(character) }
                } else {
                    accepted.append(character)
                }
            }
            return FilterResult(accepted: accepted, rejection: rejected.isEmpty ? nil : Rejection(characters: rejected, isTooLong: false, message: nil))
        case .name(let rules):
            let filtered = NameValidator.filterTyped(replacement, rules: rules)
            accepted = filtered.accepted
            rejected = filtered.rejected
            var message: String?
            if rejected.contains(where: { rules.forbiddenCharacters.contains($0) }) {
                message = NameValidator.rejectionMessage(for: rules)
            }
            var isTooLong = false
            let nsCurrent = current as NSString
            let safeRange = NSRange(location: min(range.location, nsCurrent.length), length: min(range.length, max(0, nsCurrent.length - range.location)))
            func exceeds(_ candidate: String) -> Bool {
                let result = nsCurrent.replacingCharacters(in: safeRange, with: candidate)
                return rules.maximumLength.isExceeded(by: FileNameCodec.posix(fromDisplay: result))
            }
            if !accepted.isEmpty, exceeds(accepted) {
                isTooLong = true
                if truncatesToFit {
                    while !accepted.isEmpty, exceeds(accepted) { accepted.removeLast() }
                } else {
                    accepted = ""
                }
                message = NameValidator.Issue.tooLong.localizedDescription
            }
            guard !rejected.isEmpty || isTooLong else { return FilterResult(accepted: accepted, rejection: nil) }
            return FilterResult(accepted: accepted, rejection: Rejection(characters: rejected, isTooLong: isTooLong, message: message))
        }
    }

    open override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        isComposing = true
        defer { isComposing = false }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    open override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard let replacement = replacementString, !replacement.isEmpty, !isComposing, !isInsertingSanitizedText else {
            return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        }
        let result = Self.filter(replacement, replacing: affectedCharRange, in: string, policy: inputPolicy, truncatesToFit: false)
        guard let rejection = result.rejection else {
            onAcceptedInput?()
            return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        }
        reject(rejection)
        guard !result.accepted.isEmpty else { return false }
        replace(affectedCharRange, with: result.accepted)
        return false
    }

    private func insertSanitized(_ text: String, isPaste: Bool) {
        let range = selectedRange()
        let result = Self.filter(text, replacing: range, in: string, policy: inputPolicy, truncatesToFit: isPaste)
        if let rejection = result.rejection, rejection.message != nil || !isPaste { reject(rejection) }
        guard !result.accepted.isEmpty else { return }
        if result.rejection == nil { onAcceptedInput?() }
        replace(range, with: result.accepted)
    }

    private func replace(_ range: NSRange, with text: String) {
        isInsertingSanitizedText = true
        defer { isInsertingSanitizedText = false }
        guard super.shouldChangeText(in: range, replacementString: text) else { return }
        replaceCharacters(in: range, with: text)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
    }

    /// Refuses input: the beep comes only with the balloon's message, so no beep is ever left
    /// unexplained (A11Y-G121); dropped control characters alone are silent, like line breaks
    /// cut from a paste.
    private func reject(_ rejection: Rejection) {
        if rejection.message != nil { feedback() }
        onRejection?(rejection)
    }
}
