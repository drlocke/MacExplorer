import ExplorerCore
import ExplorerModel
import Foundation

/// The `window.*` commands (TAB-045 … TAB-055, TABS-G9, D-20, CMD-336): Minimize, Zoom, Full
/// Screen, the window rescue commands, Bring All to Front, the window list, File Operations,
/// focus cycling (F6), Show Context Menu (⇧⌘M) and closing windows.
final class WindowCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .windowMinimize, .windowMinimizeAll, .windowZoom, .windowFullScreen, .windowMoveToMainDisplay, .windowGatherWindows,
        .windowBringAllToFront, .windowWindowList, .windowFileOperations, .windowFocusNextArea, .windowFocusPreviousArea,
        .windowShowContextMenu, .windowCloseWindow, .windowCloseAll,
    ]

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        switch command {
        case .windowMinimize, .windowZoom, .windowMoveToMainDisplay, .windowCloseWindow:
            return .enabledIf(context.window != nil)
        case .windowFullScreen:
            guard let window = context.window else { return .disabled }
            let isFullScreen = environment.application.isFullScreen(windowID: window.id)
            return CommandState(checkState: isFullScreen ? .on : .off, title: isFullScreen ? .selection(.variant(.alternate)) : nil)
        case .windowMinimizeAll, .windowGatherWindows, .windowBringAllToFront, .windowCloseAll:
            return .enabledIf(!app.windows.isEmpty)
        case .windowWindowList:
            guard case .string(let raw)? = context.payload else { return .enabledIf(!app.windows.isEmpty) }
            guard let id = UUID(uuidString: raw), app.window(withID: id) != nil else { return .disabled }
            return .toggle(app.keyWindowID == id)
        case .windowFileOperations:
            // Checked while the File Operations window is shown (OPS-041).
            guard let dialogs = app.dialogs else { return .disabled }
            return .toggle(dialogs.isFileOperationsShown)
        case .windowFocusNextArea, .windowFocusPreviousArea:
            return .enabledIf(context.window?.chrome != nil)
        case .windowShowContextMenu:
            guard let window = context.window else { return .disabled }
            switch window.chrome?.focusedArea {
            case .tabStrip?: return .enabledIf(window.chrome != nil)
            case let area? where ChromeArea.chromeMenuAreas.contains(area): return .enabled
            default: return .enabledIf(window.activeTab?.browserView != nil)
            }
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let actions = environment.application
        switch command {
        case .windowMinimize:
            guard let window = context.window else { return .unavailable }
            actions.minimize(windowID: window.id)
        case .windowMinimizeAll:
            actions.minimizeAll()
        case .windowZoom:
            guard let window = context.window else { return .unavailable }
            actions.zoom(windowID: window.id)
        case .windowFullScreen:
            guard let window = context.window else { return .unavailable }
            actions.toggleFullScreen(windowID: window.id)
        case .windowMoveToMainDisplay:
            guard let window = context.window else { return .unavailable }
            actions.moveToMainDisplay(windowID: window.id)
        case .windowGatherWindows:
            actions.gatherWindows()
        case .windowBringAllToFront:
            actions.bringAllToFront()
        case .windowWindowList:
            guard case .string(let raw)? = context.payload, let id = UUID(uuidString: raw), app.window(withID: id) != nil else { return .performed }
            actions.bringToFront(windowID: id)
        case .windowFileOperations:
            // Window ▸ File Operations shows the window, or hides it while it is shown.
            guard let dialogs = app.dialogs else { return .unavailable }
            if dialogs.isFileOperationsShown { dialogs.hideFileOperations() } else { dialogs.showFileOperations() }
        case .windowFocusNextArea, .windowFocusPreviousArea:
            context.window?.chrome?.moveFocus(forward: command == .windowFocusNextArea)
        case .windowShowContextMenu:
            return showContextMenu(in: context)
        case .windowCloseWindow:
            guard let window = context.window else { return .unavailable }
            return await close(window, in: context)
        case .windowCloseAll:
            // The frontmost window is closed last, so it is the first one ⇧⌘T reopens (TAB-046).
            for window in app.windows.reversed() { app.closeWindow(window) }
        default:
            return .unhandled
        }
        return .performed
    }

    /// Show Context Menu (⇧⌘M, CMD-336, MENUS-G20): the menu of the focused element. A focused
    /// tree node, the command bar, the status bar and the tab strip open their own menus through
    /// the chrome; the content opens the focused item's (or the background's) menu.
    private func showContextMenu(in context: CommandContext) -> CommandResult {
        guard let window = context.window else { return .unavailable }
        let area = window.chrome?.focusedArea
        if let area, ChromeArea.chromeMenuAreas.contains(area), window.chrome?.showContextMenuForFocusedElement() == true {
            return .performed
        }
        if area == .tabStrip, let tab = window.activeTab {
            window.chrome?.showTabContextMenu(for: tab.id)
            return .performed
        }
        guard let browser = window.activeTab?.browserView else { return .unavailable }
        browser.showContextMenuForFocusedItem()
        return .performed
    }

    /// Close Window (TAB-045): with `general.tabs.confirmClosingMultipleTabs` a window with
    /// several tabs asks first; running operations continue in the File Operations window.
    private func close(_ window: WindowModel, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if app.settings[AppSettings.Keys.generalTabsConfirmClosingMultipleTabs], window.tabs.count > 1, let dialogs = app.dialogs {
            let request = AlertRequest(message: CommandTexts.closeWindowQuestion(window.tabs.count),
                                       buttons: [AlertButton(id: "close", title: CommandTexts.closeButton, role: .default), .cancel], style: .warning)
            guard await dialogs.showAlert(request, anchor: .window(window.id)).buttonID == "close" else { return .cancelled }
        }
        app.closeWindow(window)
        return .performed
    }
}
