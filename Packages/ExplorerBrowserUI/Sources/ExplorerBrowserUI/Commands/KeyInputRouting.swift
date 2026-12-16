import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The keys of the item list (Appendix A §1.4 and §3.1; MENUS-G9, MENUS-G11, CMD-349, CMD-366,
/// NAV-091).
///
/// Key presses reach the item view only when no text field is first responder, so the
/// responder-level bindings (⌦, ⌫, ↩, Space, ⌘↓, ⌥↩ …) never act while a rename, address or
/// search field edits (MENUS-G9). The order in ``handleKeyDown(_:)``:
///
/// 1. keys the view implements itself: arrows, Home/End, PgUp/PgDn (moves, ⇧ extends, ⌥ moves
///    the focus only; ⌥←/⌥→ only in grids and List); ←/→ and ⌥←/⌥→ on folder rows of Details
///    with disclosure triangles (expand and collapse, VIEWS-G231); ←/→, Space and ↩ on a focused
///    group header; ⎋ (cancel a pending cut,
///    dismiss the info tip, stop loading — CMD-349); the PC Menu key and ⇧F10 (context menu of
///    the focused item, CMD-366);
/// 2. Space while a type-ahead prefix is typed extends the prefix;
/// 3. the responder bindings of the focus scope from the ``KeyBindingRegistry`` (the item list,
///    or the group-header scope), performed through the ``CommandDispatcher``;
/// 4. everything else: typing goes to the text-input client for type-ahead.
///
/// ⌃Space and ⌃⌥Space are never bound (input sources, MENUS-G11); marked text and pending dead
/// keys are handled by the text-input client before any binding.
@MainActor
final class KeyInputRouting {
    private unowned let context: BrowserContext

    /// The commands the list performed by key (tests and diagnostics), newest last.
    private(set) var performedCommands: [CommandID] = []

    init(context: BrowserContext) {
        self.context = context
    }

    /// The outcome of a key press.
    enum Outcome: Equatable {
        /// The key was handled.
        case handled
        /// The key types text (type-ahead through the text-input client).
        case typing
        /// Not handled here (the view passes it on).
        case ignored
    }

    /// Handles a key-down event of the item view.
    func handleKeyDown(_ event: NSEvent) -> Outcome {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard let chord = KeyChordTranslation.chord(for: event) else {
            return KeyChordTranslation.isTypingEvent(event) ? .typing : .ignored
        }
        context.infoTips.hide()
        if handleViewKey(chord, flags: flags, isRepeat: event.isARepeat) { return .handled }
        if chord.key == .space, chord.modifiers.isEmpty, context.typeSelect.isTyping { return .typing }
        if let command = responderCommand(for: chord) {
            perform(command, modifiers: CommandModifiers(flags))
            return .handled
        }
        return KeyChordTranslation.isTypingEvent(event) && chord.key != .space ? .typing : .ignored
    }

    /// The command a responder binding assigns to `chord` in the current focus scope, `nil` for
    /// menu key equivalents (the menu handles those) and unbound chords.
    func responderCommand(for chord: KeyChord) -> CommandID? {
        let scope: KeyShortcut.Scope = context.surface?.focusedGroupID != nil ? .groupHeader : .itemList
        let registry = context.app.keyBindings
        guard let command = registry.command(for: chord, focus: scope, inTrash: context.isInTrash) else { return nil }
        let isResponderBinding = registry.shortcuts(for: command).contains { $0.chord == chord && $0.kind == .responder }
        return isResponderBinding ? command : nil
    }

    // MARK: View keys

    private func handleViewKey(_ chord: KeyChord, flags: NSEvent.ModifierFlags, isRepeat: Bool) -> Bool {
        let modifiers = chord.modifiers
        let movesFocusHorizontally = context.surface?.optionArrowsMoveFocusHorizontally ?? false
        let plain = modifiers.isDisjoint(with: [.command, .control])
        if let groupID = context.surface?.focusedGroupID, modifiers.isEmpty {
            switch chord.key {
            case .leftArrow:
                if !context.selection.isGroupCollapsed(groupID) { context.selection.setGroup(groupID, collapsed: true) }
                return true
            case .rightArrow:
                if context.selection.isGroupCollapsed(groupID) { context.selection.setGroup(groupID, collapsed: false) }
                return true
            case .space, .return, .enter:
                context.selection.selectGroup(groupID)
                return true
            default:
                break
            }
        }
        if context.surface?.handlesDisclosureKeys == true, chord.key == .leftArrow || chord.key == .rightArrow,
           modifiers.isEmpty || modifiers == [.option] {
            // Details with disclosure triangles (VIEWS-G231): → / ← expand and collapse the
            // selected folders (← on a child row selects its folder), ⌥→ / ⌥← recursively.
            let recursive = modifiers.contains(.option)
            let commandModifiers = CommandModifiers(flags)
            let handled = chord.key == .rightArrow
                ? context.expandSelectedFolders(recursive: recursive, modifiers: commandModifiers)
                : context.collapseSelectedFolders(recursive: recursive, modifiers: commandModifiers)
            if handled || recursive { return true }
        }
        let extending = modifiers.contains(.shift)
        let focusOnly = modifiers.contains(.option)
        switch chord.key {
        case .upArrow where plain, .downArrow where plain:
            context.selection.move(chord.key == .upArrow ? .up : .down, extending: extending, focusOnly: focusOnly)
            return true
        case .leftArrow where plain && !focusOnly, .rightArrow where plain && !focusOnly:
            context.selection.move(chord.key == .leftArrow ? .left : .right, extending: extending, focusOnly: false)
            return true
        case .leftArrow where plain && focusOnly && movesFocusHorizontally, .rightArrow where plain && focusOnly && movesFocusHorizontally:
            // Grids and List: ⌥← / ⌥→ move the focus ring (VIEW-186); Details keeps them for
            // recursive expansion (VIEWS-G231).
            context.selection.move(chord.key == .leftArrow ? .left : .right, extending: extending, focusOnly: true)
            return true
        case .home where plain, .end where plain, .pageUp where plain, .pageDown where plain:
            let move: ItemMove = switch chord.key {
            case .home: .home
            case .end: .end
            case .pageUp: .pageUp
            default: .pageDown
            }
            context.selection.move(move, extending: extending, focusOnly: focusOnly)
            return true
        case .escape where modifiers.isEmpty:
            cancelOperation()
            return true
        case .menu:
            context.menus.presentForFocusedItem(modifiers: flags)
            return true
        case .function(10) where modifiers == [.shift] || modifiers == [.shift, .option]:
            context.menus.presentForFocusedItem(modifiers: flags)
            return true
        default:
            return false
        }
    }

    /// ⎋ in the item list (CMD-349): cancels the innermost task only: a pending cut (the
    /// pasteboard keeps the items as a copy, D-45), else an open info tip, else a scheduled
    /// slow-click rename, else loading.
    func cancelOperation() {
        let clipboard = context.app.clipboard
        if clipboard.hasPendingCut {
            _ = clipboard.cancelCut(windowID: context.tab.window?.id)
            return
        }
        if context.infoTips.isShown {
            context.infoTips.hide()
            return
        }
        if context.selection.hasPendingRename {
            context.selection.cancelPendingRename()
            return
        }
        // A recursive expansion in Details stops with ⎋ too (VIEWS-G232).
        context.inlineExpansion?.cancelRecursiveExpansion()
        if context.tab.contents.isStreaming || context.tab.isNavigating || context.tab.search.isRunning {
            context.tab.stop()
        }
    }

    // MARK: Performing

    private func perform(_ command: CommandID, modifiers: CommandModifiers) {
        performedCommands.append(command)
        if performedCommands.count > 50 { performedCommands.removeFirst(performedCommands.count - 50) }
        switch command {
        case .windowShowContextMenu:
            context.menus.presentForFocusedItem(modifiers: [])
        case .selectToggleFocused:
            context.send(command, modifiers: modifiers) { [weak self] in self?.context.selection.toggleFocused() }
        case .viewStop:
            context.send(command, modifiers: modifiers) { [weak self] in self?.context.tab.stop() }
        case .viewExpandFolder, .viewExpandAllSubfolders:
            // A binding outside the arrow keys (customized shortcuts): the same as → / ⌥→.
            context.expandSelectedFolders(recursive: command == .viewExpandAllSubfolders, modifiers: modifiers)
        case .viewCollapseFolder, .viewCollapseAllFolders:
            context.collapseSelectedFolders(recursive: command == .viewCollapseAllFolders, modifiers: modifiers)
        default:
            context.send(command, modifiers: modifiers)
        }
    }
}
