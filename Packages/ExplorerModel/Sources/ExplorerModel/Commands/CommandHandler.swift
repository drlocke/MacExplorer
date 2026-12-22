import ExplorerCore
import Foundation

/// The check mark of a toggle or radio command.
public nonisolated enum CommandCheckState: String, Hashable, Sendable {
    /// Unchecked.
    case off
    /// Checked (radio items: the current choice).
    case on
    /// Mixed (a multi-selection where some items have the state, e.g. a tag).
    case mixed
}

/// The title a handler wants a surface to show instead of the surface's own choice.
public nonisolated enum CommandTitle: Hashable, Sendable {
    /// A catalog title form (a variant such as `.alternate`, a count, a name).
    case selection(CommandDescriptor.TitleSelection)
    /// A computed text ("Undo Rename", „„Umbenennen“ widerrufen“, a history entry's name).
    case text(String)

    /// The text for `command`.
    public func text(for command: CommandID) -> String {
        switch self {
        case .text(let text): text
        case .selection(let selection): CommandCatalog.descriptor(for: command)?.title(for: selection) ?? command.rawValue
        }
    }
}

/// The validation result of a command in a context (plan §4.5): enabled, checked, hidden, a
/// title override and an alternate. Menus, the command bar, context menus and key handling read
/// the same state, so a command is validated consistently everywhere.
public nonisolated struct CommandState: Hashable, Sendable {
    /// Whether the command can run.
    public var isEnabled: Bool
    /// The check mark (toggles and radio items).
    public var checkState: CommandCheckState
    /// Whether surfaces leave the item out (context menus drop hidden items; menu bars hide them).
    public var isHidden: Bool
    /// The title to show instead of the surface's own title choice.
    public var title: CommandTitle?
    /// The command that replaces this one (a toggle's second state implemented by another
    /// command, the Option alternate chosen by the handler).
    public var alternate: CommandID?
    /// The tooltip of disabled command-bar buttons ("Nothing to paste").
    public var toolTip: String?
    /// The message reported through ``UserFeedback`` when the disabled command is invoked by key
    /// (A11Y-G121: "Nothing to paste"); `nil` = no feedback.
    public var unavailableMessage: String?
    /// The colour of the tag the command stands for (the Tags colour row, MAC-G024).
    public var tagColor: TagColor?

    /// A state.
    public init(isEnabled: Bool = true, checkState: CommandCheckState = .off, isHidden: Bool = false, title: CommandTitle? = nil,
                alternate: CommandID? = nil, toolTip: String? = nil, unavailableMessage: String? = nil, tagColor: TagColor? = nil) {
        self.isEnabled = isEnabled
        self.checkState = checkState
        self.isHidden = isHidden
        self.title = title
        self.alternate = alternate
        self.toolTip = toolTip
        self.unavailableMessage = unavailableMessage
        self.tagColor = tagColor
    }

    /// Enabled, unchecked.
    public static let enabled = CommandState()
    /// Disabled.
    public static let disabled = CommandState(isEnabled: false)
    /// Hidden and disabled (not offered in this context).
    public static let hidden = CommandState(isEnabled: false, isHidden: true)

    /// An enabled toggle with its check mark.
    public static func toggle(_ isOn: Bool, isEnabled: Bool = true) -> CommandState {
        CommandState(isEnabled: isEnabled, checkState: isOn ? .on : .off)
    }

    /// Whether the check mark is on.
    public var isChecked: Bool { checkState == .on }
}

/// What a performed command did.
public nonisolated enum CommandResult: Hashable, Sendable {
    /// The command ran (or started a job).
    case performed
    /// The command was disabled in the context; nothing happened.
    case unavailable
    /// The user cancelled a question of the command.
    case cancelled
    /// No handler is registered for the command.
    case unhandled
}

/// Implements one or more commands (ExplorerCommands registers one handler per command area).
///
/// `state(for:in:)` must be cheap and side-effect free: menus call it on every validation, the
/// command bar on every observation pass. It may read observable model state (the command bar
/// re-validates through Observation) but never the pasteboard contents or the file system.
/// `perform(_:in:)` runs the command; long work goes through ``FileOperationCenter`` or the
/// services and never blocks the main actor.
public protocol CommandHandler: AnyObject {
    /// The canonical commands this handler implements.
    var commandIDs: [CommandID] { get }
    /// The state of `command` in `context`.
    func state(for command: CommandID, in context: CommandContext) -> CommandState
    /// Performs `command` in `context`.
    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult
}

/// A handler built from closures (the app's own commands, tests, small areas).
public final class BlockCommandHandler: CommandHandler {
    public let commandIDs: [CommandID]
    private let stateBlock: (CommandID, CommandContext) -> CommandState
    private let performBlock: (CommandID, CommandContext) async -> CommandResult

    /// A handler for `commands`.
    ///
    /// - Parameters:
    ///   - commands: the command identifiers.
    ///   - state: the validation (defaults to enabled).
    ///   - perform: the action.
    public init(_ commands: [CommandID], state: @escaping (CommandID, CommandContext) -> CommandState = { _, _ in .enabled },
                perform: @escaping (CommandID, CommandContext) async -> CommandResult) {
        commandIDs = commands.map(CommandCatalog.canonicalID(for:))
        stateBlock = state
        performBlock = perform
    }

    public func state(for command: CommandID, in context: CommandContext) -> CommandState {
        stateBlock(command, context)
    }

    public func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        await performBlock(command, context)
    }
}

/// Maps command identifiers to their handlers (plan §4.5). Aliases are canonicalized through
/// `CommandCatalog.canonicalID(for:)` (`search.copySearchLink` → `search.copyLink`), so every
/// command has exactly one implementation.
public final class CommandRegistry {
    private var handlers: [CommandID: any CommandHandler] = [:]
    private var order: [ObjectIdentifier] = []

    /// An empty registry.
    public init() {}

    /// Registers a handler for its commands; a later registration for the same command replaces
    /// the earlier one (the app's overrides, tests).
    public func register(_ handler: any CommandHandler) {
        for id in handler.commandIDs {
            handlers[CommandCatalog.canonicalID(for: id)] = handler
        }
        let identifier = ObjectIdentifier(handler)
        if !order.contains(identifier) { order.append(identifier) }
    }

    /// Removes the handler of commands.
    public func unregister(_ commands: [CommandID]) {
        for id in commands { handlers[CommandCatalog.canonicalID(for: id)] = nil }
    }

    /// The handler of a command (aliases resolved).
    public func handler(for command: CommandID) -> (any CommandHandler)? {
        handlers[CommandCatalog.canonicalID(for: command)]
    }

    /// Whether a command has a handler.
    public func isHandled(_ command: CommandID) -> Bool { handler(for: command) != nil }

    /// The commands with handlers.
    public var handledCommands: Set<CommandID> { Set(handlers.keys) }

    /// The provided catalog commands without a handler (the coverage check of the Commands
    /// package's tests: every offered command has exactly one implementation).
    public var unhandledCatalogCommands: [CommandID] {
        CommandCatalog.descriptors.filter { $0.isProvided && handlers[$0.id] == nil }.map(\.id)
    }
}
