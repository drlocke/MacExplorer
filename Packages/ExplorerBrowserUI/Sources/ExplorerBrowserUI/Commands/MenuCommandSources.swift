import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// A command the view implements itself because it needs the clicked view target (a column, a
/// group header, the focused row): its state and action (see ``DispatcherCommandSource``).
struct LocalCommand {
    /// The state for the menu.
    var state: @MainActor () -> MenuItemState
    /// Performs the command with the entry's payload; returns whether it ran.
    var perform: @MainActor (MenuPayload?) -> Bool
}

/// The ``MenuCommandSource`` adapter of Design's menus over the Model's ``CommandDispatcher``
/// (the request of wp3c-design): states come from the registered handlers for the menu's
/// ``CommandContext`` (the clicked item or the selection), and choosing an item performs the
/// command through the dispatcher with the entry's payload.
///
/// Commands that act on a view target the dispatcher cannot describe (the clicked column of the
/// header menu, the clicked group header) are ``LocalCommand``s of the surface.
@MainActor
final class DispatcherCommandSource: MenuCommandSource {
    /// The app.
    let app: AppModel
    /// The context of the menu's target.
    let context: CommandContext
    /// The view-implemented commands.
    var localCommands: [CommandID: LocalCommand]
    /// Called with every command that was performed (tests and the surfaces' own bookkeeping).
    var onPerform: (@MainActor (CommandID, MenuPayload?) -> Void)?

    /// A source for `context`.
    init(app: AppModel, context: CommandContext, localCommands: [CommandID: LocalCommand] = [:]) {
        self.app = app
        self.context = context
        self.localCommands = localCommands
    }

    func state(for command: CommandID) -> MenuItemState {
        let id = CommandCatalog.canonicalID(for: command)
        if let local = localCommands[id] { return local.state() }
        return Self.menuState(app.dispatcher.state(of: id, in: context))
    }

    @discardableResult
    func perform(_ command: CommandID, payload: MenuPayload?) -> Bool {
        let id = CommandCatalog.canonicalID(for: command)
        onPerform?(id, payload)
        if let local = localCommands[id] { return local.perform(payload) }
        let state = app.dispatcher.state(of: id, in: context)
        guard state.isEnabled else { return false }
        var invocation = context
        invocation.payload = payload.map(Self.commandPayload) ?? context.payload
        let dispatcher = app.dispatcher
        Task { await dispatcher.perform(id, in: invocation) }
        return true
    }

    /// The menu state of a handler state.
    static func menuState(_ state: CommandState) -> MenuItemState {
        let check: MenuItemState.Check = switch state.checkState {
        case .off: .off
        case .on: .on
        case .mixed: .mixed
        }
        var titleOverride: CommandDescriptor.TitleSelection?
        var titleText: String?
        switch state.title {
        case .selection(let selection)?: titleOverride = selection
        case .text(let text)?: titleText = text
        case nil: break
        }
        return MenuItemState(isHidden: state.isHidden, isEnabled: state.isEnabled && !state.isHidden, check: check,
                             titleOverride: titleOverride, titleText: titleText, tagColor: state.tagColor, toolTip: state.toolTip)
    }

    /// The command payload of a dynamic menu entry: its URL, else its identifier.
    static func commandPayload(_ payload: MenuPayload) -> CommandPayload {
        if let url = payload.url { return .url(url) }
        return .string(payload.identifier)
    }
}
