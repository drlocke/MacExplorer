import AppKit
import ExplorerDesign
import Foundation

/// The field editors of one window: the address field's, the search field's, and ExplorerDesign's
/// verbatim editor for every other name or path field. The window delegate returns them from
/// `windowWillReturnFieldEditor(_:to:)` (NAV-034, SRCH-008, OPS-G001).
@MainActor
enum ChromeFieldEditors {
    private final class Entry {
        weak var window: NSWindow?
        let address = AddressFieldEditor()
        let search = SearchFieldEditor()
        init(_ window: NSWindow) { self.window = window }
    }

    private static var entries: [ObjectIdentifier: Entry] = [:]

    private static func entry(for window: NSWindow) -> Entry {
        entries = entries.filter { $0.value.window != nil }
        let key = ObjectIdentifier(window)
        if let entry = entries[key], entry.window === window { return entry }
        let entry = Entry(window)
        entries[key] = entry
        return entry
    }

    /// The address field editor of a window.
    static func addressEditor(for window: NSWindow) -> AddressFieldEditor { entry(for: window).address }

    /// The search field editor of a window.
    static func searchEditor(for window: NSWindow) -> SearchFieldEditor { entry(for: window).search }

    /// The editor for a client: the chrome's fields get theirs, MacExplorer's name fields get
    /// the verbatim editor, everything else the default (`nil`).
    static func fieldEditor(for window: NSWindow, client: Any?) -> NSText? {
        if client is AddressField { return addressEditor(for: window) }
        if client is ChromeSearchField { return searchEditor(for: window) }
        return FileNameFieldEditor.fieldEditor(for: window, client: client)
    }
}

/// The text-field cell of the address field: edits with the window's ``AddressFieldEditor``.
@MainActor
final class AddressFieldCell: NSTextFieldCell {
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        guard let window = controlView.window else { return super.fieldEditor(for: controlView) }
        return ChromeFieldEditors.addressEditor(for: window)
    }

    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let text = super.setUpFieldEditorAttributes(textObj)
        (text as? ChromeFieldEditor)?.applyVerbatimConfiguration()
        return text
    }
}

/// The search-field cell: edits with the window's ``SearchFieldEditor``.
@MainActor
final class ChromeSearchFieldCell: NSSearchFieldCell {
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        guard let window = controlView.window else { return super.fieldEditor(for: controlView) }
        return ChromeFieldEditors.searchEditor(for: window)
    }

    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let text = super.setUpFieldEditorAttributes(textObj)
        (text as? ChromeFieldEditor)?.applyVerbatimConfiguration()
        return text
    }
}
