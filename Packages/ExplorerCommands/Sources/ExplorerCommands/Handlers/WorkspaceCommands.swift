import ExplorerCore
import ExplorerModel
import ExplorerStores
import Foundation

/// Workspaces (TAB-085, TAB-086): saving the tabs of a window, switching to a saved set, and
/// managing the list (update, rename, symbol, order, delete).
///
/// A command acts on the clicked workspace of the navigation pane, else on the workspace the
/// window shows.
final class WorkspaceCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// The nine commands with shortcuts, in the order of the list.
    static let selections: [CommandID] = [
        .workspaceSelect1, .workspaceSelect2, .workspaceSelect3, .workspaceSelect4, .workspaceSelect5, .workspaceSelect6, .workspaceSelect7,
        .workspaceSelect8, .workspaceSelect9,
    ]

    var commandIDs: [CommandID] {
        [.workspaceMenu, .workspaceSaveTabs, .workspaceUpdate, .workspaceOpen, .workspaceOpenInNewWindow, .workspaceRename, .workspaceSymbol,
         .workspaceMoveUp, .workspaceMoveDown, .workspaceDelete] + Self.selections
    }

    /// The workspace a command acts on.
    static func target(in context: CommandContext) -> Workspace? {
        let store = context.app.stores.workspaces
        if let item = context.clickedItem { return WorkspaceItems.workspaceID(of: item).flatMap(store.workspace) }
        return context.window?.workspace
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let store = context.app.stores.workspaces
        if let index = Self.selections.firstIndex(of: command) {
            let list = store.workspaces
            guard list.indices.contains(index) else { return .hidden }
            var state = CommandState.toggle(context.window?.workspaceID == list[index].id)
            state.title = .text(list[index].name)
            return state
        }
        if command == .workspaceMenu { return .enabled }
        if command == .workspaceSaveTabs { return .enabledIf(context.window?.activeTab != nil) }
        guard let workspace = Self.target(in: context) else { return .disabled }
        switch command {
        case .workspaceUpdate:
            var state = CommandState.enabledIf(context.window != nil)
            state.title = .text(CommandTexts.updateWorkspace(workspace.name))
            return state
        case .workspaceOpen, .workspaceOpenInNewWindow:
            return .enabled
        case .workspaceRename:
            return .enabledIf(context.window != nil)
        case .workspaceSymbol:
            guard case .string(let symbol)? = context.payload else { return .enabled }
            return .toggle(workspace.symbolName == symbol)
        case .workspaceMoveUp:
            return .enabledIf(store.workspaces.first?.id != workspace.id)
        case .workspaceMoveDown:
            return .enabledIf(store.workspaces.last?.id != workspace.id)
        case .workspaceDelete:
            return .enabledIf(context.app.dialogs != nil)
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let store = app.stores.workspaces
        if let index = Self.selections.firstIndex(of: command) {
            let list = store.workspaces
            guard list.indices.contains(index) else { return .unavailable }
            return open(list[index], in: context)
        }
        if command == .workspaceMenu { return .performed }
        if command == .workspaceSaveTabs { return save(in: context) }
        guard let workspace = Self.target(in: context) else { return .unavailable }
        switch command {
        case .workspaceOpen:
            return open(workspace, in: context)
        case .workspaceOpenInNewWindow:
            app.openWorkspaceInNewWindow(workspace)
        case .workspaceUpdate:
            guard let window = context.window else { return .unavailable }
            window.updateWorkspace(workspace)
            context.report(CommandTexts.workspaceUpdated(workspace.name))
        case .workspaceRename:
            return await rename(workspace, in: context)
        case .workspaceSymbol:
            guard case .string(let symbol)? = context.payload, Workspace.symbolNames.contains(symbol) else { return .unavailable }
            store.setSymbol(symbol, for: workspace.id)
        case .workspaceMoveUp, .workspaceMoveDown:
            guard let index = store.move(workspace.id, by: command == .workspaceMoveUp ? -1 : 1) else { return .unavailable }
            app.announcements.announce(Announcement(category: .navigation, key: "workspace",
                                                    text: CommandTexts.itemMoved(workspace.name, position: index + 1, of: store.workspaces.count),
                                                    priority: .medium, scope: context.window.map { .window($0.id) } ?? .global))
        case .workspaceDelete:
            return await delete(workspace, in: context)
        default:
            return .unhandled
        }
        return .performed
    }

    private func open(_ workspace: Workspace, in context: CommandContext) -> CommandResult {
        guard let window = context.window else {
            context.app.openWorkspaceInNewWindow(workspace)
            return .performed
        }
        TabCommands.commitPendingRename(in: window)
        window.openWorkspace(workspace)
        if let tab = window.activeTab { TabCommands.focusItemList(of: tab, in: window) }
        return .performed
    }

    /// Saves the tabs under the active folder's name and lets the user type another name in the
    /// new row; without the navigation pane a message names the workspace.
    private func save(in context: CommandContext) -> CommandResult {
        guard let window = context.window else { return .unavailable }
        TabCommands.commitPendingRename(in: window)
        guard let workspace = window.saveWorkspace() else { return .unavailable }
        if window.chrome?.beginRenamingWorkspace(workspace.id) != true { context.report(CommandTexts.workspaceSaved(workspace.name)) }
        return .performed
    }

    /// With a name: renames. Without one: starts editing the row in the navigation pane, which is
    /// shown first when it is hidden.
    private func rename(_ workspace: Workspace, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if case .string(let name)? = context.payload {
            return app.stores.workspaces.rename(workspace.id, to: name) ? .performed : .unavailable
        }
        guard let chrome = context.window?.chrome else { return .unavailable }
        for key in [AppSettings.Keys.uiNavigationPaneVisible, AppSettings.Keys.navigationPaneShowWorkspaces] where !app.settings[key] {
            app.set(true, for: key)
            await app.settle(key, at: true)
        }
        return chrome.beginRenamingWorkspace(workspace.id) ? .performed : .unavailable
    }

    private func delete(_ workspace: Workspace, in context: CommandContext) async -> CommandResult {
        guard let dialogs = context.app.dialogs else { return .unavailable }
        let request = AlertRequest(message: CommandTexts.deleteWorkspaceQuestion(workspace.name), informativeText: CommandTexts.deleteWorkspaceDetail,
                                   buttons: [AlertButton(id: "delete", title: CommandTexts.deleteWorkspaceButton, role: .destructive), .cancel],
                                   style: .warning)
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "delete" else { return .cancelled }
        context.app.stores.workspaces.remove(workspace.id)
        return .performed
    }
}

extension DynamicCommandMenus {
    /// Symbol ▸ of a workspace: the offered symbols by name, the current one checked.
    func workspaceSymbolEntries(in context: CommandContext) -> [CommandMenuEntry] {
        let current = WorkspaceCommands.target(in: context)?.symbolName
        return zip(Workspace.symbolNames, CommandTexts.workspaceSymbolTitles).map { symbol, title in
            CommandMenuEntry(command: .workspaceSymbol, title: title, payload: .string(symbol), check: symbol == current ? .on : .off, symbolName: symbol)
        }
    }
}
