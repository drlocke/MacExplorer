import ExplorerCore
import ExplorerModel
import Foundation

/// Two folders side by side in one tab (TAB-083, TAB-084): Two Folders, Swap Sides, Go to Other
/// Side, and Copy and Move to the Other Side.
final class TwoFoldersCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [.viewTwoFolders, .viewSwapSides, .viewOtherSide, .editCopyToOtherSide, .editMoveToOtherSide]

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        guard let window = context.window else { return .disabled }
        switch command {
        case .viewTwoFolders:
            return .toggle(window.isSplit)
        case .viewSwapSides, .viewOtherSide:
            return .enabledIf(window.isSplit)
        case .editCopyToOtherSide, .editMoveToOtherSide:
            return transferState(moving: command == .editMoveToOtherSide, in: context)
        default:
            return .disabled
        }
    }

    /// Copy and Move stay enabled without a selection: they then say what to do first. They are
    /// disabled, with the reason, where the other side cannot take the items.
    private func transferState(moving: Bool, in context: CommandContext) -> CommandState {
        guard let tab = context.tab, let other = tab.otherSide else { return .disabled }
        guard let destination = other.pasteDestination else { return .unavailable(CommandTexts.otherSideTakesNoFiles) }
        if tab.folderURL?.commandPath == destination.commandPath { return .unavailable(CommandTexts.sidesShowSameFolder) }
        guard !context.items.isEmpty else { return .enabled }
        guard !context.fileItems.isEmpty, context.archiveFree else { return .disabled }
        return .enabledIf(!moving || (context.capabilities.canCutItems && !context.itemsOnReadOnlyVolume))
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        guard let window = context.window else { return .unavailable }
        switch command {
        case .viewTwoFolders:
            TabCommands.commitPendingRename(in: window)
            window.toggleSplit()
            if let tab = window.activeTab { TabCommands.focusItemList(of: tab, in: window) }
        case .viewSwapSides:
            window.swapSides()
        case .viewOtherSide:
            guard let other = window.inactiveSide else { return .unavailable }
            TabCommands.commitPendingRename(in: window)
            window.focusSide(other)
            TabCommands.focusItemList(of: other, in: window)
        case .editCopyToOtherSide, .editMoveToOtherSide:
            return await transfer(moving: command == .editMoveToOtherSide, in: context)
        default:
            return .unavailable
        }
        return .performed
    }

    private func transfer(moving: Bool, in context: CommandContext) async -> CommandResult {
        guard let tab = context.tab, let destination = tab.otherSide?.pasteDestination else { return .unavailable }
        let sources = context.fileItems.map(\.url)
        guard !sources.isEmpty else {
            context.app.feedback.report(CommandTexts.selectItemsForOtherSide(moving: moving), category: .clipboard, windowID: context.window?.id)
            return .performed
        }
        let intent: FileOperationIntent = moving ? .move(sources: sources, destination: destination) : .copy(sources: sources, destination: destination)
        let id = await context.app.operations.submit(intent, origin: context.origin(selects: false))
        // The next files can be picked at once.
        if id != nil { tab.selection.selectNone() }
        return .submitted(id)
    }
}
