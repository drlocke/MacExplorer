import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import Foundation

/// The standard edit actions of the menu bar (MENUS-G10): Cut, Copy, Paste, Move Item Here,
/// Select All, Undo and Redo are nil-targeted with the standard selectors, so the same items and
/// chords act on text while a field editor is first responder and on files while a browser view
/// is.
///
/// When no responder of a browser window implements the action (the item list, the tab strip,
/// the breadcrumb and the panes do not), the action reaches the application delegate, which
/// forwards it here: the command runs through the dispatcher in the key browser window.
/// `undo:`/`redo:` are implemented by `NSWindow` through the window's undo manager, the app's
/// `FileUndoManager` (OPS-106). Move Item Here has no text meaning and is disabled while a text
/// field edits.
final class StandardEditActions {
    /// `pasteAsMove:`, the action of Move Item Here (⌥⌘V).
    static let pasteAsMove = #selector(StandardEditResponding.pasteAsMove(_:))
    /// `undo:` (implemented by `NSWindow` and the text views).
    static let undo = #selector(StandardEditResponding.undo(_:))
    /// `redo:`.
    static let redo = #selector(StandardEditResponding.redo(_:))

    /// The nil-targeted selector of a command, `nil` for commands with an own target.
    static func selector(for command: CommandID) -> Selector? {
        switch command {
        case .editCut: #selector(NSText.cut(_:))
        case .editCopy: #selector(NSText.copy(_:))
        case .editPaste: #selector(NSText.paste(_:))
        case .editMoveItemHere: pasteAsMove
        case .selectAll: #selector(NSText.selectAll(_:))
        case .editUndo: undo
        case .editRedo: redo
        default: nil
        }
    }

    /// The command of a standard selector.
    static func command(for selector: Selector) -> CommandID? {
        let table: [Selector: CommandID] = [
            #selector(NSText.cut(_:)): .editCut, #selector(NSText.copy(_:)): .editCopy, #selector(NSText.paste(_:)): .editPaste,
            pasteAsMove: .editMoveItemHere, #selector(NSText.selectAll(_:)): .selectAll, undo: .editUndo, redo: .editRedo,
        ]
        return table[selector]
    }

    private let target: MenuCommandTarget
    /// Whether an `NSWindow` is a browser window of the app (the actions act only there).
    var isBrowserWindow: (NSWindow?) -> Bool = { $0 is ExplorerWindow }
    /// The key window now (tests inject one).
    var keyWindow: () -> NSWindow? = { NSApp.keyWindow }

    /// Actions performed through the menu target's dispatcher context.
    init(target: MenuCommandTarget) {
        self.target = target
    }

    /// Whether the action of `item` can run on the files of the key browser window.
    func validate(_ item: NSMenuItem) -> Bool {
        guard let action = item.action, let command = Self.command(for: action) else { return false }
        guard isBrowserWindow(keyWindow()) || keyWindow() == nil else { return false }
        guard let context = target.context() else { return false }
        if command == .editMoveItemHere, context.focus.map(Self.textScopes.contains) ?? false { return false }
        let state = context.app.dispatcher.state(of: command, in: context)
        if let represented = item.representedObject as? MenuItemCommand {
            target.apply(state, of: represented, to: item, context: context)
        }
        return state.isEnabled || (target.isHandlingKeyEquivalent && state.unavailableMessage != nil)
    }

    /// Performs a standard action that no responder of the browser window handled.
    func perform(_ selector: Selector, sender: Any?) {
        guard let command = Self.command(for: selector), isBrowserWindow(keyWindow()) || keyWindow() == nil else { return }
        let payload = ((sender as? NSMenuItem)?.representedObject as? MenuItemCommand)?.payload
        target.perform(command, payload: payload)
    }

    /// The focus scopes of text fields.
    static let textScopes: Set<KeyShortcut.Scope> = [.addressField, .searchField, .renameField]
}

/// The selectors of the standard edit actions that AppKit does not declare in Swift.
@objc protocol StandardEditResponding {
    /// Move Item Here (⌥⌘V): pastes files as a move.
    func pasteAsMove(_ sender: Any?)
    /// Undo.
    func undo(_ sender: Any?)
    /// Redo.
    func redo(_ sender: Any?)
}
