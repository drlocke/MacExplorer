import AppKit
import ExplorerCore
import Foundation
import Observation

/// The single entry point through which menus, the command bar, context menus, the Dock menu
/// and key handling validate and run commands (plan §4.5).
///
/// - ``state(of:in:)`` validates: commands that are not provided (D-56) are hidden, commands
///   without a handler are disabled, everything else asks the registered ``CommandHandler``.
/// - ``perform(_:in:)`` runs a command after validating it. A disabled command invoked by key
///   reports the handler's ``CommandState/unavailableMessage`` through ``UserFeedback`` with the
///   alert sound (A11Y-G121); from menus and buttons it does nothing.
/// - ``performKey(_:focus:in:modifiers:)`` resolves a key press through the
///   ``KeyBindingRegistry`` (dispatch order of Appendix A §1.4) and performs the command.
/// - The `context…` builders give every surface the same ``CommandContext`` fields.
@Observable
public final class CommandDispatcher {
    /// The commands performed in this session, newest last (at most 50; diagnostics and tests).
    public private(set) var recentCommands: [CommandID] = []

    /// Facts only the app knows (Apple Intelligence availability, Bluetooth File Exchange,
    /// Continuity Camera, burners, Photos Clean Up): merged into every context's facts.
    @ObservationIgnored public var environmentFacts: () -> Set<MenuLayout.Fact> = { [] }
    /// Called after a command was performed (the app re-validates its menus and toolbar).
    @ObservationIgnored public var onPerform: ((CommandID, CommandResult) -> Void)?

    @ObservationIgnored private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    private var registry: CommandRegistry { app.commands }

    // MARK: Contexts

    /// The context of the menu bar, the command bar and window-level keys: the key window's (or
    /// `window`'s) active tab and its normalized selection.
    public func context(for window: WindowModel?, surface: CommandSurface, modifiers: CommandModifiers = [], payload: CommandPayload? = nil,
                        focus: KeyShortcut.Scope? = nil) -> CommandContext {
        let window = window ?? app.keyWindow
        return CommandContext(app: app, window: window, tab: window?.activeTab, surface: surface, modifiers: modifiers, payload: payload, focus: focus)
    }

    /// The context of a context menu: the clicked target, its kind and the items the command
    /// acts on (the clicked item when it is not selected, else the normalized selection).
    public func contextMenuContext(tab: TabModel?, window: WindowModel? = nil, targetKind: ContextMenuLayout.TargetKind, clickedItem: FileItem? = nil,
                                   clickedLocation: Location? = nil, clickedTabID: UUID? = nil, modifiers: CommandModifiers = [],
                                   anchorRect: CGRect? = nil) -> CommandContext {
        let items: [FileItem]? = switch targetKind {
        case .folderBackground, .trashBackground, .homeBackground, .thisMacBackground, .networkBackground, .searchResultsBackground,
             .tagViewBackground, .navigationBackground, .serversHeader, .tabStripBackground, .statusBar, .commandBar, .columnHeader, .groupHeader:
            []
        default:
            nil
        }
        let targetTab = clickedTabID.flatMap(app.tab(withID:))?.focusedSide ?? tab
        return CommandContext(app: app, window: window ?? targetTab?.window, tab: targetKind == .tab ? targetTab : (tab ?? targetTab), surface: .contextMenu,
                              targetKind: targetKind, clickedItem: clickedItem, clickedLocation: clickedLocation, clickedTabID: clickedTabID,
                              items: items, modifiers: modifiers, anchorRect: anchorRect)
    }

    // MARK: Validation

    /// The state of a command in a context.
    public func state(of command: CommandID, in context: CommandContext) -> CommandState {
        let id = CommandCatalog.canonicalID(for: command)
        guard let descriptor = CommandCatalog.descriptor(for: id), descriptor.isProvided else { return .hidden }
        guard let handler = registry.handler(for: id) else { return .disabled }
        return handler.state(for: id, in: context)
    }

    /// Whether a command is enabled in a context.
    public func isEnabled(_ command: CommandID, in context: CommandContext) -> Bool {
        state(of: command, in: context).isEnabled
    }

    /// The title a surface shows: the handler's override, else the surface's selection, else the
    /// count-aware title ("Copy 3 Items") for several items in the menus that show counts
    /// (context menus and the menu bar, like Finder's Edit menu); the command bar, the panes and
    /// accessibility actions keep the short title.
    public func title(of command: CommandID, selection: CommandDescriptor.TitleSelection? = nil, state: CommandState,
                      context: CommandContext) -> String {
        let id = CommandCatalog.canonicalID(for: command)
        if let override = state.title { return override.text(for: id) }
        guard let descriptor = CommandCatalog.descriptor(for: id) else { return id.rawValue }
        if let selection { return descriptor.title(for: selection) }
        if Self.showsCountTitles(on: context.surface), context.itemCount > 1, ContextMenuLayout.targetCountCommands.contains(id) {
            return descriptor.title(count: context.itemCount)
        }
        return descriptor.title
    }

    /// Whether a surface shows count titles ("Move 3 Items to Trash"): context menus, the menu
    /// bar and the Dock menu.
    public nonisolated static func showsCountTitles(on surface: CommandSurface) -> Bool {
        switch surface {
        case .contextMenu, .menuBar, .dockMenu: true
        case .commandBar, .keyboard, .tabStrip, .navigationBar, .statusBar, .pane, .dialog, .external, .programmatic: false
        }
    }

    // MARK: Performing

    /// Validates and performs a command.
    @discardableResult
    public func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let id = CommandCatalog.canonicalID(for: command)
        guard let handler = registry.handler(for: id) else {
            Log.app.notice("No handler for \(id.rawValue, privacy: .public)")
            return .unhandled
        }
        let state = state(of: id, in: context)
        guard state.isEnabled else {
            if context.surface.isKeyboard, let message = state.unavailableMessage {
                app.feedback.report(message, category: .feedback, kind: .error, windowID: context.window?.id, beep: true, priority: .low)
            }
            return .unavailable
        }
        let performed = state.alternate ?? id
        let result = await handler.perform(performed, in: context)
        recentCommands.append(performed)
        if recentCommands.count > 50 { recentCommands.removeFirst(recentCommands.count - 50) }
        onPerform?(performed, result)
        return result
    }

    /// Performs a command in the key window's context (menu bar, Dock menu, tests).
    @discardableResult
    public func perform(_ command: CommandID, surface: CommandSurface = .menuBar, modifiers: CommandModifiers = [],
                        payload: CommandPayload? = nil) async -> CommandResult {
        await perform(command, in: context(for: nil, surface: surface, modifiers: modifiers, payload: payload))
    }

    /// Handles a key press: resolves the chord in the focus scope (global hot keys, the key
    /// window's scope, the menu, the responder chain; Appendix A §1.4) and performs the command.
    /// Returns whether the chord belongs to a command (then the key is consumed, also when the
    /// command is disabled).
    @discardableResult
    public func performKey(_ chord: KeyChord, focus: KeyShortcut.Scope, in window: WindowModel?, modifiers: CommandModifiers = []) async -> Bool {
        let window = window ?? app.keyWindow
        let inTrash: Bool = if case .trash? = window?.activeTab?.location { true } else { false }
        guard let command = app.keyBindings.command(for: chord, focus: focus, inTrash: inTrash) else { return false }
        _ = await perform(command, in: context(for: window, surface: .keyboard, modifiers: modifiers, focus: focus))
        return true
    }
}
