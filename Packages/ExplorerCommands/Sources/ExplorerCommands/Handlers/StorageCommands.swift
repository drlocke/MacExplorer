import ExplorerCore
import ExplorerModel
import Foundation

/// Analyze Disk Space (DEV-206): starts the analysis of the selected folder or drive, or of the
/// folder shown, and opens its page in the tab. The lists of the page (largest files, duplicates)
/// are reached from there.
final class StorageCommands: CommandHandler {
    let commandIDs: [CommandID] = [.toolsAnalyzeDiskSpace]

    /// The folder to analyse: the one selected folder or drive, the clicked folder, else the
    /// folder shown (also inside an analysis).
    static func folder(in context: CommandContext) -> URL? {
        if !context.items.isEmpty {
            guard let item = context.singleItem, item.kind == .folder || item.kind == .volume, !VirtualItems.isVirtual(item) else { return nil }
            return item.url
        }
        return context.locationFolder ?? context.tab?.storageView?.folder
    }

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        .enabledIf(Self.folder(in: context) != nil)
    }

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        guard let folder = Self.folder(in: context) else { return .unavailable }
        if let tab = context.tab {
            await tab.analyzeDiskSpace(of: folder)
        } else {
            context.app.storage.analysis(of: folder).start()
            await context.app.openWindow(at: .storage(StorageView(root: folder)))
        }
        return .performed
    }
}
