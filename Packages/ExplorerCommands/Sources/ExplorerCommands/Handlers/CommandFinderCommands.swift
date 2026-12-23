import ExplorerCore
import ExplorerModel
import Foundation

/// Find Command or Folder… (PAL-001, PAL-005): shows the panel over the active window. The panel
/// comes back through the same command with what was chosen as the payload: a folder, an open tab,
/// a favorite or a saved search. Commands, typed paths and searches run as the commands they are.
final class CommandFinderCommands: CommandHandler {
    private let folders: GoCommands

    init(environment: CommandEnvironment) {
        folders = GoCommands(environment: environment)
    }

    var commandIDs: [CommandID] { [.goFindCommandOrFolder] }

    func state(for command: CommandID, in context: CommandContext) -> CommandState { .enabled }

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch context.payload {
        case .location(let location)?:
            await folders.go(to: location, in: context)
        case .tab(let id)?:
            guard let tab = app.tab(withID: id), let window = tab.window else { return .unavailable }
            TabCommands.commitPendingRename(in: window)
            if window.activeStripTab !== tab.stripTab { window.select(tab) }
            app.onWindowActivationRequested?(window)
            if let active = window.activeTab { TabCommands.focusItemList(of: active, in: window) }
        case .url(let url)?:
            // A saved search re-runs in the active tab; every other file opens with its app.
            let item = FileItem(url: url, kind: .file)
            if await app.openIntents.performSpecialOpening(of: item, gesture: .primary, surface: .goMenu, in: context.tab) { break }
            await app.openIntents.openFiles([url], window: context.window)
        default:
            // Without a window (the Dock menu, all windows closed) a window opens first.
            let window: WindowModel = if let window = context.window ?? app.targetWindow { window } else { await app.openWindow() }
            guard let chrome = await Self.chrome(of: window) else { return .unavailable }
            chrome.toggleCommandFinder(text: "")
        }
        return .performed
    }

    /// The window controller of a window; that of a new window exists a moment after the model.
    private static func chrome(of window: WindowModel) async -> (any ChromeControlling)? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: TabCommands.itemListFocusTimeout)
        while window.chrome == nil, clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return window.chrome
    }
}
