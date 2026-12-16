import AppKit
import ExplorerCore
import Foundation
import SwiftUI

/// A text-field cell that edits with the window's ``FileNameFieldEditor`` (OPS-G001).
@MainActor
public final class FileNameTextFieldCell: NSTextFieldCell {
    /// What the field accepts (name rules, a path or search text).
    public var inputPolicy: FileNameFieldEditor.InputPolicy = .search

    public override func fieldEditor(for controlView: NSView) -> NSTextView? {
        guard let window = controlView.window else { return super.fieldEditor(for: controlView) }
        let editor = FileNameFieldEditor.editor(for: window)
        editor.inputPolicy = inputPolicy
        return editor
    }

    public override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let text = super.setUpFieldEditorAttributes(textObj)
        if let editor = text as? FileNameFieldEditor {
            editor.inputPolicy = inputPolicy
            editor.reassertVerbatimConfiguration()
        }
        return text
    }
}

/// A search-field cell that edits with the window's ``FileNameFieldEditor`` (search text is
/// never corrected, OPS-G001).
@MainActor
public final class FileNameSearchFieldCell: NSSearchFieldCell {
    public override func fieldEditor(for controlView: NSView) -> NSTextView? {
        guard let window = controlView.window else { return super.fieldEditor(for: controlView) }
        let editor = FileNameFieldEditor.editor(for: window)
        editor.inputPolicy = .search
        return editor
    }

    public override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let text = super.setUpFieldEditorAttributes(textObj)
        if let editor = text as? FileNameFieldEditor {
            editor.inputPolicy = .search
            editor.reassertVerbatimConfiguration()
        }
        return text
    }
}

/// A combo-box cell that edits with the window's ``FileNameFieldEditor`` (address history, Go
/// to Folder, Connect to Server; paths are never corrected, OPS-G001).
@MainActor
public final class FileNameComboBoxCell: NSComboBoxCell {
    public override func fieldEditor(for controlView: NSView) -> NSTextView? {
        guard let window = controlView.window else { return super.fieldEditor(for: controlView) }
        let editor = FileNameFieldEditor.editor(for: window)
        editor.inputPolicy = .path
        return editor
    }

    public override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let text = super.setUpFieldEditorAttributes(textObj)
        if let editor = text as? FileNameFieldEditor {
            editor.inputPolicy = .path
            editor.reassertVerbatimConfiguration()
        }
        return text
    }
}

/// What ended an inline rename.
public enum FileNameEditEnd: Hashable, Sendable {
    /// ↩ or a click elsewhere: commit the typed name.
    case commit
    /// ⇥: commit and rename the next item (OPS-085).
    case commitAndMoveNext
    /// ⇧⇥: commit and rename the previous item.
    case commitAndMovePrevious
    /// ⎋: keep the old name.
    case cancel
}

/// The owner of an inline rename.
@MainActor
public protocol FileNameTextFieldDelegate: AnyObject {
    /// The rename ended; `name` is the typed display name (unchanged for ``FileNameEditEnd/cancel``).
    func fileNameTextField(_ field: FileNameTextField, didEndEditing name: String, with end: FileNameEditEnd)
}

/// The inline rename editor of every layout, the tree and the dialogs (VIEW area rename,
/// OPS-085, OPS-086, OPS-G001–G003).
///
/// - ``beginEditing(name:selecting:)`` selects the stem (the name without its extension; the
///   whole name for folders or hidden extensions — Core's `DisplayNameFormatter.editableRange`).
/// - Characters the destination rejects are refused while typing; the Mac beeps and a balloon
///   below the field explains ("A file name can't contain a colon (:)."), closing after 5 s or
///   on the next valid key (``ValidationBalloon``). VoiceOver announces the message.
/// - ⇥ / ⇧⇥ commit and move to the next/previous item, ↩ commits, ⎋ closes an open balloon and
///   otherwise cancels, clicking elsewhere
///   commits (Windows); no completion is ever accepted by these keys; ⌥↩, ⌃↩ and ⌥⇥ insert
///   nothing and keep editing.
/// - ⌘Z undoes typing only: the field editor keeps a private text undo history per session, so
///   nothing reaches the window's undo manager (the file history, OPS-111).
@MainActor
public final class FileNameTextField: NSTextField, NSTextFieldDelegate {
    /// The owner of the rename.
    public weak var fileNameDelegate: (any FileNameTextFieldDelegate)?

    /// The name rules of the destination volume.
    public var nameRules: NameValidator.NameRules = .apfs {
        didSet {
            fileNameCell?.inputPolicy = .name(nameRules)
            fileNameEditor?.inputPolicy = .name(nameRules)
        }
    }

    /// The name when editing began (restored on ⎋).
    public private(set) var originalName = ""

    /// The balloon that explains refused characters.
    public let balloon = ValidationBalloon()

    private var hasEnded = false

    private var fileNameCell: FileNameTextFieldCell? { cell as? FileNameTextFieldCell }

    /// A rename field.
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    public override class var cellClass: AnyClass? {
        get { FileNameTextFieldCell.self }
        set {}
    }

    private func configure() {
        if !(cell is FileNameTextFieldCell) { cell = FileNameTextFieldCell(textCell: "") }
        fileNameCell?.inputPolicy = .name(nameRules)
        isEditable = true
        isSelectable = true
        isBezeled = true
        bezelStyle = .squareBezel
        usesSingleLineMode = true
        cell?.wraps = false
        cell?.isScrollable = true
        cell?.lineBreakMode = .byClipping
        delegate = self
    }

    /// Starts editing `name` with `selection` selected (the stem by default: everything before
    /// the last extension).
    public func beginEditing(name: String, selecting selection: Range<String.Index>? = nil) {
        balloon.close()
        let range = NSRange(selection ?? Self.stemRange(of: name), in: name)
        if let editor = currentEditor() {
            // Already editing (rename of the next item): restart in place.
            originalName = name
            hasEnded = false
            editor.string = name
            editor.selectedRange = range
            // The next item's rename starts a text undo history of its own.
            (editor as? FileNameFieldEditor)?.textUndoHistory.removeAllActions()
            return
        }
        // The responder change must not report the end of an earlier session.
        hasEnded = true
        stringValue = name
        guard let window, window.makeFirstResponder(self), let editor = currentEditor() else { return }
        originalName = name
        hasEnded = false
        editor.selectedRange = range
    }

    /// Starts renaming `item`: its display name as Core's `DisplayNameFormatter` shows it (a
    /// hidden extension stays hidden) with `DisplayNameFormatter.editableRange(for:)` selected —
    /// the base name, or the whole name for folders, packages and hidden extensions.
    public func beginEditing(item: FileItem, formatter: DisplayNameFormatter = DisplayNameFormatter()) {
        let name = formatter.displayName(for: item)
        let whole = name.startIndex..<name.endIndex
        beginEditing(name: name, selecting: formatter.editableRange(for: item).clamped(to: whole))
    }

    /// The part of `name` selected when editing begins: the name before its extension, or the
    /// whole name when it has none (``beginEditing(item:formatter:)`` uses Core's rules for items).
    public nonisolated static func stemRange(of name: String, isFolder: Bool = false) -> Range<String.Index> {
        let ext = (name as NSString).pathExtension
        guard !isFolder, !ext.isEmpty, name.count > ext.count + 1 else { return name.startIndex..<name.endIndex }
        return name.startIndex..<name.index(name.endIndex, offsetBy: -(ext.count + 1))
    }

    /// The validation of the typed name for the commit (reserved names, extension change,
    /// leading dot …, Core's `NameValidator`).
    public func validation(isFolder: Bool) -> NameValidator.Validation {
        NameValidator.validate(stringValue, rules: nameRules, isFolder: isFolder, originalName: originalName)
    }

    /// The field editor while editing.
    public var fileNameEditor: FileNameFieldEditor? { currentEditor() as? FileNameFieldEditor }

    // MARK: NSTextFieldDelegate

    public override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        // The editor must know the rules before the first key: a refused first key never
        // starts the editing session (no controlTextDidBeginEditing).
        if became { configureEditor() }
        return became
    }

    public func controlTextDidBeginEditing(_ notification: Notification) {
        fileNameEditor?.reassertVerbatimConfiguration()
    }

    private func configureEditor() {
        guard let editor = fileNameEditor else { return }
        editor.inputPolicy = .name(nameRules)
        editor.reassertVerbatimConfiguration()
        editor.onRejection = { [weak self] rejection in self?.showRejection(rejection) }
        editor.onAcceptedInput = { [weak self] in self?.balloon.close() }
    }

    public func controlTextDidEndEditing(_ notification: Notification) {
        balloon.close()
        if let editor = notification.userInfo?["NSFieldEditor"] as? FileNameFieldEditor {
            editor.onRejection = nil
            editor.onAcceptedInput = nil
        }
        finish(.commit)
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertTab(_:)):
            finish(.commitAndMoveNext)
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            finish(.commitAndMovePrevious)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            // ⎋ closes an open balloon first and the edit goes on (A11Y-G049: a popover closes
            // with ⎋ and the focus stays with the control that opened it); the next ⎋ cancels.
            if balloon.isShown {
                balloon.close()
                return true
            }
            finish(.cancel)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            finish(.commit)
            return true
        case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)),
             #selector(NSResponder.insertTabIgnoringFieldEditor(_:)), #selector(NSResponder.insertParagraphSeparator(_:)):
            // ⌥↩, ⌃↩ and ⌥⇥ are rejected: no line break or tab ever enters a name, and the edit
            // goes on (OPS-085, Appendix A §3.2).
            return true
        case #selector(NSResponder.complete(_:)):
            return true
        default:
            return false
        }
    }

    /// Ends the rename (also callable by the owner, for example when the item disappears).
    public func finish(_ end: FileNameEditEnd) {
        guard !hasEnded else { return }
        hasEnded = true
        balloon.close()
        if end == .cancel { stringValue = originalName }
        let name = stringValue
        fileNameDelegate?.fileNameTextField(self, didEndEditing: name, with: end)
    }

    private func showRejection(_ rejection: FileNameFieldEditor.Rejection) {
        guard let message = rejection.message else { return }
        balloon.show(message, below: self)
    }
}

/// A name or path field for SwiftUI sheets (never a plain `TextField` for names or paths,
/// OPS-G001): an `NSTextField` with ``FileNameTextFieldCell`` bound to a string.
public struct NameField: NSViewRepresentable {
    /// The edited text.
    @Binding public var text: String
    /// What the field accepts.
    public var policy: FileNameFieldEditor.InputPolicy
    /// The placeholder.
    public var placeholder: String?
    /// Called on ↩.
    public var onSubmit: (@MainActor () -> Void)?

    /// A name field.
    public init(text: Binding<String>, policy: FileNameFieldEditor.InputPolicy, placeholder: String? = nil, onSubmit: (@MainActor () -> Void)? = nil) {
        _text = text
        self.policy = policy
        self.placeholder = placeholder
        self.onSubmit = onSubmit
    }

    public func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        let cell = FileNameTextFieldCell(textCell: text)
        cell.isEditable = true
        cell.isBezeled = true
        cell.isScrollable = true
        cell.wraps = false
        cell.inputPolicy = policy
        field.cell = cell
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        field.stringValue = text
        return field
    }

    public func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        (field.cell as? FileNameTextFieldCell)?.inputPolicy = policy
        if field.stringValue != text, field.currentEditor() == nil { field.stringValue = text }
        field.placeholderString = placeholder
    }

    public func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    /// Forwards edits to the binding.
    @MainActor
    public final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: NameField

        init(parent: NameField) {
            self.parent = parent
        }

        public func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)), let onSubmit = parent.onSubmit {
                parent.text = control.stringValue
                onSubmit()
                return true
            }
            return commandSelector == #selector(NSResponder.complete(_:))
        }
    }
}
