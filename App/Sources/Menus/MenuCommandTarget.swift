import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import Foundation

/// What a menu-bar or Dock-menu item performs: a command, the title form the layout asks for,
/// the payload of a dynamic entry and the item's role.
class MenuItemCommand: NSObject {
    /// The role of the item.
    enum Role: Hashable {
        /// The item of a layout element.
        case base
        /// The ⌥ alternate of the preceding item.
        case alternate
        /// A hidden item carrying a further key equivalent (`[H]` bindings, MENUS-G4).
        case hiddenAlternate
        /// An entry of a dynamic list.
        case dynamic
    }

    /// The command.
    let command: CommandID
    /// The layout's title selection.
    let layoutTitle: CommandDescriptor.TitleSelection?
    /// The payload of a dynamic entry.
    let payload: CommandPayload?
    /// The role.
    let role: Role
    /// The layout condition that hides the item while false.
    let condition: MenuLayout.Condition?
    /// The title a dynamic entry brings (kept unless the handler overrides it).
    let entryTitle: String?
    /// Keeps the target of a context-menu entry alive (`NSMenuItem.target` is weak).
    var retainedTarget: AnyObject?

    init(command: CommandID, layoutTitle: CommandDescriptor.TitleSelection? = nil, payload: CommandPayload? = nil, role: Role = .base,
         condition: MenuLayout.Condition? = nil, entryTitle: String? = nil) {
        self.command = CommandCatalog.canonicalID(for: command)
        self.layoutTitle = layoutTitle
        self.payload = payload
        self.role = role
        self.condition = condition
        self.entryTitle = entryTitle
    }
}

/// The target of the menu-bar and Dock-menu items: validates every item through the
/// ``ExplorerModel/CommandDispatcher`` (enabled state, check mark, title) and performs the chosen
/// command in the context of the key browser window (plan §4.5).
///
/// Items for the Mac standard actions keep their standard selectors (`hide:`,
/// `hideOtherApplications:`, `unhideAllApplications:`, `terminate:`, `performMiniaturize:`,
/// `miniaturizeAll:`, `performZoom:`, `toggleFullScreen:`, `arrangeInFront:`; CMD-377), so
/// AppKit's menu heuristics recognize them; the target implements those selectors by performing
/// the command. The clipboard, undo and select-all items are nil-targeted (MENUS-G10) and are
/// validated by the responder chain (``StandardEditActions``).
class MenuCommandTarget: NSObject, NSMenuItemValidation {
    private weak var app: AppModel?
    /// The surface performed commands report (`.menuBar` or `.dockMenu`).
    let surface: CommandSurface
    /// The number of menus currently tracking (key equivalents fire while it is 0).
    private(set) var openMenuCount = 0
    /// Resolves the chrome of the key window (focus scope of the first responder).
    var chromeLookup: (WindowModel) -> ExplorerWindowController? = { ExplorerWindowController.controller(for: $0) }
    /// The modifier keys now (tests inject them).
    var modifierFlags: () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }
    /// The event being handled (tests inject key events).
    var currentEvent: () -> NSEvent? = { NSApp.currentEvent }
    /// Called after a command was dispatched (tests await it).
    var onDispatch: ((CommandID, CommandSurface) -> Void)?
    /// Runs a dispatch; the default starts a task (tests may await the returned task).
    private(set) var lastDispatch: Task<CommandResult, Never>?
    /// The key event whose key equivalent dispatched the last command (`nil` when it was chosen
    /// with the pointer). The command runs after the event was handled, so the handlers that
    /// forward the key to a field editor (MENUS-G9) read it here instead of `NSApp.currentEvent`.
    private(set) var dispatchedKeyEvent: NSEvent?

    /// A target for `app`'s commands.
    init(app: AppModel, surface: CommandSurface = .menuBar) {
        self.app = app
        self.surface = surface
    }

    // MARK: Tracking

    /// A menu opened (validation now serves a displayed menu, not a key equivalent).
    func menuDidBeginTracking() { openMenuCount += 1 }

    /// A menu closed.
    func menuDidEndTracking() { openMenuCount = max(openMenuCount - 1, 0) }

    /// Whether AppKit validates or performs an item for a key equivalent right now.
    var isHandlingKeyEquivalent: Bool {
        openMenuCount == 0 && currentEvent()?.type == .keyDown
    }

    /// The key event a command comes from: the key-down being handled, else the one that
    /// dispatched the last command (the command runs after its event).
    var keyEventInFlight: NSEvent? {
        if isHandlingKeyEquivalent { return currentEvent() }
        return dispatchedKeyEvent
    }

    /// Whether an event is a digit key pressed on the numeric keypad (TAB-014: arrow keys carry
    /// the keypad flag too, so the character must be a digit).
    static func isNumericKeypadDigit(_ event: NSEvent?) -> Bool {
        guard let event, event.type == .keyDown, event.modifierFlags.contains(.numericPad),
              let characters = event.charactersIgnoringModifiers, characters.count == 1 else { return false }
        return characters.unicodeScalars.allSatisfy { ("0"..."9").contains($0) }
    }

    // MARK: Context

    /// The context of a menu command: the key browser window's active tab and its selection,
    /// the modifier keys, the focus scope of the first responder and the item's payload.
    /// Context-menu targets override it with the menu's own context.
    func context(payload: CommandPayload? = nil, surface: CommandSurface? = nil) -> CommandContext? {
        guard let app else { return nil }
        let window = app.keyWindow ?? app.targetWindowModel
        return app.dispatcher.context(for: window, surface: surface ?? self.surface, modifiers: CommandModifiers(modifierFlags()),
                                      payload: payload, focus: focusScope(in: window))
    }

    /// The focus scope of the key window's first responder: the address, search or rename field
    /// while one edits, else the window scope of the menu key equivalents.
    func focusScope(in window: WindowModel?) -> KeyShortcut.Scope {
        guard let window, let chrome = chromeLookup(window), let nsWindow = chrome.window,
              let editor = nsWindow.firstResponder as? NSTextView, editor.isFieldEditor else { return .window }
        guard let field = editor.delegate as? NSView else { return .renameField }
        if field.isDescendant(of: chrome.navigationBar.addressBar) { return .addressField }
        if field is NSSearchField || field.isDescendant(of: chrome.navigationBar) { return .searchField }
        return .renameField
    }

    // MARK: Validation

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let command = menuItem.representedObject as? MenuItemCommand, let app, let context = context(payload: command.payload) else { return false }
        if menuItem.hasSubmenu, !app.commands.isHandled(command.command) {
            // A container without a handler of its own: its entries are validated one by one.
            return true
        }
        let state = app.dispatcher.state(of: command.command, in: context)
        apply(state, of: command, to: menuItem, context: context)
        if let entry = command as? DynamicEntryCommand {
            return state.isEnabled && entry.isEntryEnabled
        }
        if !state.isEnabled, isHandlingKeyEquivalent, state.unavailableMessage != nil {
            // A disabled command pressed by key reports why (A11Y-G121): let it through to the dispatcher.
            return true
        }
        return state.isEnabled
    }

    /// Applies a handler state to an item: check mark and title (the enabled state is the
    /// validation result).
    func apply(_ state: CommandState, of command: MenuItemCommand, to item: NSMenuItem, context: CommandContext) {
        guard let app else { return }
        let check = state.checkState == .off ? ((command as? DynamicEntryCommand)?.entryCheck ?? .off) : state.checkState
        item.state = switch check {
        case .off: .off
        case .on: .on
        case .mixed: .mixed
        }
        let title: String
        if command.role == .dynamic, state.title == nil, let entryTitle = command.entryTitle {
            title = entryTitle
        } else {
            title = app.dispatcher.title(of: command.command, selection: command.layoutTitle, state: state, context: context)
        }
        if item.title != title {
            if item.attributedTitle != nil {
                let font = item.attributedTitle?.attribute(.font, at: 0, effectiveRange: nil)
                item.attributedTitle = font.map { NSAttributedString(string: title, attributes: [.font: $0]) }
            }
            item.title = title
        }
    }

    // MARK: Performing

    /// Performs the item's command in the key window's context.
    @objc func performCommand(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let command = item.representedObject as? MenuItemCommand else { return }
        perform(command.command, payload: command.payload)
    }

    /// Performs a command: key equivalents report as `.keyboard` (disabled commands give feedback,
    /// A11Y-G121), chosen items as the target's surface.
    @discardableResult
    func perform(_ command: CommandID, payload: CommandPayload? = nil) -> Task<CommandResult, Never>? {
        let invokedSurface: CommandSurface = isHandlingKeyEquivalent && surface == .menuBar ? .keyboard : surface
        guard let app, let context = context(payload: payload, surface: invokedSurface) else { return nil }
        dispatchedKeyEvent = isHandlingKeyEquivalent ? currentEvent() : nil
        let dispatcher = app.dispatcher
        let task = Task { await dispatcher.perform(command, in: context) }
        lastDispatch = task
        onDispatch?(command, invokedSurface)
        return task
    }

    // MARK: Standard selectors (CMD-377)

    @objc func hide(_ sender: Any?) { performCommand(sender) }
    @objc func hideOtherApplications(_ sender: Any?) { performCommand(sender) }
    @objc func unhideAllApplications(_ sender: Any?) { performCommand(sender) }
    @objc func terminate(_ sender: Any?) { performCommand(sender) }
    @objc func performMiniaturize(_ sender: Any?) { performCommand(sender) }
    @objc func miniaturizeAll(_ sender: Any?) { performCommand(sender) }
    @objc func performZoom(_ sender: Any?) { performCommand(sender) }
    @objc func toggleFullScreen(_ sender: Any?) { performCommand(sender) }
    @objc func arrangeInFront(_ sender: Any?) { performCommand(sender) }

    /// The standard selector of a command (CMD-377), `nil` for the generic action.
    static func standardSelector(for command: CommandID) -> Selector? {
        switch command {
        case .appHide: #selector(hide(_:))
        case .appHideOthers: #selector(hideOtherApplications(_:))
        case .appShowAll: #selector(unhideAllApplications(_:))
        case .appQuit: #selector(terminate(_:))
        case .windowMinimize: #selector(performMiniaturize(_:))
        case .windowMinimizeAll: #selector(miniaturizeAll(_:))
        case .windowZoom: #selector(performZoom(_:))
        case .windowFullScreen: #selector(toggleFullScreen(_:))
        case .windowBringAllToFront: #selector(arrangeInFront(_:))
        default: nil
        }
    }
}

/// The target of the dynamic entries of a context menu: every command runs in the menu's own
/// context (the clicked item or the selection it was opened for).
final class FixedContextMenuTarget: MenuCommandTarget {
    private let fixedContext: CommandContext

    /// A target for a context menu's context.
    init(context: CommandContext) {
        fixedContext = context
        super.init(app: context.app, surface: .contextMenu)
    }

    override func context(payload: CommandPayload? = nil, surface: CommandSurface? = nil) -> CommandContext? {
        var context = fixedContext
        if let payload { context.payload = payload }
        if let surface { context.surface = surface }
        return context
    }
}

extension AppModel {
    /// The window a menu command acts on without a key browser window: the frontmost one.
    var targetWindowModel: WindowModel? { keyWindow ?? windows.first }
}
