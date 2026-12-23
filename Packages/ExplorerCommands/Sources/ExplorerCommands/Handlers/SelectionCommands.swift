import ExplorerCore
import ExplorerModel
import Foundation

/// The `select.*` commands (OPS-112 … OPS-116, VIEW-186 … VIEW-190): Select All, Select None,
/// Invert Selection and Toggle Selection of Focused Item, acting on the tab's ``SelectionModel``.
/// While a text field has focus its field editor handles ⌘A itself.
final class SelectionCommands: CommandHandler {
    let commandIDs: [CommandID] = [.selectAll, .selectNone, .selectInvert, .selectToggleFocused]

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        guard let tab = context.tab else { return .disabled }
        if let comparison = tab.comparison { return comparisonState(for: command, comparison) }
        // The commands of servers act on one at a time (SRV-004).
        if case .servers = tab.location, command != .selectNone { return .disabled }
        let count = tab.contents.counts.visible
        switch command {
        case .selectAll:
            return .enabledIf(count > 0 && tab.selection.count < count)
        case .selectNone:
            return .enabledIf(!tab.selection.isEmpty)
        case .selectInvert:
            return .enabledIf(count > 0)
        case .selectToggleFocused:
            return .enabledIf(tab.selection.focusedID != nil)
        default:
            return .disabled
        }
    }

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        if let comparison = context.tab?.comparison {
            switch command {
            case .selectAll: comparison.selectAll()
            case .selectNone: comparison.select([])
            default: return .unavailable
            }
            return .performed
        }
        guard let selection = context.tab?.selection else { return .unavailable }
        switch command {
        case .selectAll: selection.selectAll()
        case .selectNone: selection.selectNone()
        case .selectInvert: selection.invert()
        case .selectToggleFocused: selection.toggleFocused()
        default: return .unhandled
        }
        return .performed
    }

    /// The pairs of a comparison are selected in its model (CMP-012).
    private func comparisonState(for command: CommandID, _ comparison: ComparisonModel) -> CommandState {
        switch command {
        case .selectAll: .enabledIf(!comparison.rows.isEmpty && comparison.selection.count < comparison.rows.count)
        case .selectNone: .enabledIf(!comparison.selection.isEmpty)
        default: .disabled
        }
    }
}
