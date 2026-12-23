import ExplorerCore
import ExplorerModel
import Foundation

/// Automatic Rules and Create Rule for This Folder… (RULE-001, RULE-003): both open the window
/// of the rules, the second one with a new rule for the folder.
final class RuleCommands: CommandHandler {
    let commandIDs: [CommandID] = [.toolsAutomaticRules, .toolsCreateRuleForFolder]

    /// The folder of the new rule: the one selected folder or drive, else the folder shown.
    static func folder(in context: CommandContext) -> URL? {
        if !context.items.isEmpty {
            guard let item = context.singleItem, item.kind == .folder || item.kind == .volume, !VirtualItems.isVirtual(item) else { return nil }
            return item.url
        }
        return context.locationFolder
    }

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        guard context.app.dialogs != nil else { return .disabled }
        guard command == .toolsCreateRuleForFolder else { return .enabled }
        guard let folder = Self.folder(in: context) else { return .disabled }
        // System folders cannot be watched, so the command is not offered for them (RULE-008).
        return .enabledIf(!RuleFolderPolicy.isProtected(folder.path(percentEncoded: false), homeDirectory: context.app.homeDirectory.path(percentEncoded: false)))
    }

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        guard let dialogs = context.app.dialogs, state(for: command, in: context).isEnabled else { return .unavailable }
        dialogs.showAutomaticRules(newRuleFor: command == .toolsCreateRuleForFolder ? Self.folder(in: context) : nil)
        return .performed
    }
}
