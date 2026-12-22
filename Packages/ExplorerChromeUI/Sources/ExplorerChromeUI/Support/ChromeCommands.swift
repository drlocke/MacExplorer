import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// Runs commands from chrome surfaces through the Model's `CommandDispatcher` (plan §4.5): the
/// buttons, the tab strip gestures and the chrome context menus validate and perform exactly
/// like the menu bar.
@MainActor
final class ChromeCommands {
    let app: AppModel
    weak var window: WindowModel?

    init(app: AppModel, window: WindowModel?) {
        self.app = app
        self.window = window
    }

    /// The context of a chrome invocation.
    func context(surface: CommandSurface, modifiers: CommandModifiers = [], clickedTabID: UUID? = nil, clickedLocation: Location? = nil,
                 payload: CommandPayload? = nil, focus: KeyShortcut.Scope? = nil) -> CommandContext {
        var context = app.dispatcher.context(for: window, surface: surface, modifiers: modifiers, payload: payload, focus: focus)
        if let clickedTabID {
            context.clickedTabID = clickedTabID
            if let tab = window?.tab(withID: clickedTabID) { context.tab = tab }
        }
        context.clickedLocation = clickedLocation
        return context
    }

    /// The state of a command for a chrome surface.
    func state(of command: CommandID, surface: CommandSurface, clickedTabID: UUID? = nil) -> CommandState {
        app.dispatcher.state(of: command, in: context(surface: surface, clickedTabID: clickedTabID))
    }

    /// Performs a command; returns the dispatcher's result.
    @discardableResult
    func perform(_ command: CommandID, surface: CommandSurface, modifiers: CommandModifiers = [], clickedTabID: UUID? = nil,
                 clickedLocation: Location? = nil, payload: CommandPayload? = nil) async -> CommandResult {
        let context = context(surface: surface, modifiers: modifiers, clickedTabID: clickedTabID, clickedLocation: clickedLocation, payload: payload)
        return await app.dispatcher.perform(command, in: context)
    }

    /// Starts a command without waiting (button actions).
    func start(_ command: CommandID, surface: CommandSurface, modifiers: CommandModifiers = [], clickedTabID: UUID? = nil,
               clickedLocation: Location? = nil, payload: CommandPayload? = nil) {
        let context = context(surface: surface, modifiers: modifiers, clickedTabID: clickedTabID, clickedLocation: clickedLocation, payload: payload)
        let dispatcher = app.dispatcher
        Task { await dispatcher.perform(command, in: context) }
    }

    /// Handles a key press of a chrome scope (responder bindings such as ⌃⇧PgUp in the tab
    /// strip, Appendix A §1.4). Returns whether the chord belongs to a command.
    func performKey(_ event: NSEvent, focus: KeyShortcut.Scope) -> Bool {
        guard let chord = KeyChord(keyEvent: event) else { return false }
        let inTrash: Bool = if case .trash? = window?.activeTab?.location { true } else { false }
        guard app.keyBindings.command(for: chord, focus: focus, inTrash: inTrash) != nil else { return false }
        let dispatcher = app.dispatcher
        let window = window
        let modifiers = CommandModifiers(event.modifierFlags)
        Task { await dispatcher.performKey(chord, focus: focus, in: window, modifiers: modifiers) }
        return true
    }

    // MARK: Tooltips

    /// "Title (shortcut)" with the effective shortcut of the current keyboard layout; F-keys
    /// read "fn F4" while the standard function keys are off (NAV-075, MENUS-G12).
    func toolTip(title: String, command: CommandID, formatter: KeyEquivalentFormatter) -> String {
        CommandBarLayout.tooltip(title: title, shortcut: shortcutText(for: command, formatter: formatter))
    }

    /// The displayed shortcut of a command, `nil` when unbound.
    func shortcutText(for command: CommandID, formatter: KeyEquivalentFormatter) -> String? {
        guard let effective = app.keyBindings.effectiveShortcut(for: command) else { return nil }
        if effective.shortcut.chord.key.isFunctionKey { return formatter.string(for: effective.shortcut) }
        return effective.displayString
    }
}

/// The adapter of ExplorerDesign's menus over the Model's commands for one chrome target (a tab,
/// the empty tab strip, a breadcrumb segment, the address field).
@MainActor
final class ChromeMenuCommandSource: MenuCommandSource {
    private let app: AppModel
    /// The context the commands run in.
    let context: CommandContext
    /// Titles the chrome itself decides (RTL "Close Tabs to the Left", TAB-077).
    var titleTexts: [CommandID: String] = [:]
    /// Commands a chrome surface performs itself (the navigation pane's inline rename, New
    /// Folder and open gestures of a node).
    var overlay: ChromeCommandOverlay?
    /// Payloads for commands whose menu items carry none: the navigation pane sends its node
    /// (`.string(<node id>)`) with the `nav.*` commands, so validation and the command act on
    /// exactly that row.
    var defaultPayloads: [CommandID: CommandPayload] = [:]
    /// The commands performed through this source (diagnostics and tests).
    private(set) var performed: [CommandID] = []
    /// The payloads of the performed commands, in order (tests).
    private(set) var performedPayloads: [CommandPayload?] = []
    /// Called after a command was started (tests wait for it).
    var onPerform: ((CommandID) -> Void)?

    init(app: AppModel, context: CommandContext) {
        self.app = app
        self.context = context
    }

    /// The context of a command: ``context`` with the command's default payload.
    func context(for command: CommandID, payload: CommandPayload? = nil) -> CommandContext {
        var result = context
        if let payload = payload ?? defaultPayloads[CommandCatalog.canonicalID(for: command)] { result.payload = payload }
        return result
    }

    /// The overlay's state of a command it performs itself, else the Model's.
    func commandState(for command: CommandID) -> CommandState {
        if let overlay, let state = overlay.state(command) { return state }
        return app.dispatcher.state(of: command, in: context(for: command))
    }

    func state(for command: CommandID) -> MenuItemState {
        let state = commandState(for: command)
        var item = MenuItemState(isHidden: state.isHidden, isEnabled: state.isEnabled, check: Self.check(state.checkState), tagColor: state.tagColor)
        switch state.title {
        case .selection(let selection)?: item.titleOverride = selection
        case .text(let text)?: item.titleText = text
        case nil: break
        }
        if let text = titleTexts[CommandCatalog.canonicalID(for: command)] { item.titleText = text }
        return item
    }

    @discardableResult
    func perform(_ command: CommandID, payload: MenuPayload?) -> Bool {
        let commandPayload: CommandPayload? = payload.map { payload in payload.url.map { .url($0) } ?? .string(payload.identifier) }
        return perform(command, commandPayload: commandPayload)
    }

    /// Performs a command with a typed payload (dynamic entries of the command-bar menus).
    @discardableResult
    func perform(_ command: CommandID, commandPayload: CommandPayload?) -> Bool {
        if let overlay, let handled = overlay.perform(command, commandPayload) {
            if handled {
                performed.append(command)
                performedPayloads.append(commandPayload)
                onPerform?(command)
            }
            return handled
        }
        var context = context(for: command, payload: commandPayload)
        guard app.dispatcher.state(of: command, in: context).isEnabled else { return false }
        context.modifiers = CommandModifiers.ofCurrentEvent
        performed.append(command)
        performedPayloads.append(commandPayload)
        let dispatcher = app.dispatcher
        Task { await dispatcher.perform(command, in: context) }
        onPerform?(command)
        return true
    }

    static func check(_ state: CommandCheckState) -> MenuItemState.Check {
        switch state {
        case .off: .off
        case .on: .on
        case .mixed: .mixed
        }
    }
}

/// Builds and shows the context menus of chrome targets (TAB-008, TAB-026, NAV-017).
@MainActor
final class ChromeContextMenus {
    let app: AppModel
    let dependencies: ChromeDependencies
    /// The last menu shown (tests inspect it).
    private(set) var lastMenu: NSMenu?
    /// The command source of the last menu.
    private(set) var lastSource: ChromeMenuCommandSource?

    init(app: AppModel, dependencies: ChromeDependencies) {
        self.app = app
        self.dependencies = dependencies
    }

    /// The builder configured from the settings and the effective key bindings.
    func builder(inTrash: Bool) -> ContextMenuBuilder {
        ContextMenuBuilder(configuration: ContextMenuBuilder.Configuration(
            settings: app.settings, resolver: app.keyBindings.resolver, inTrash: inTrash, formatter: dependencies.functionKeys,
            differentiatesWithoutColor: dependencies.environment.differentiatesWithoutColor
        ))
    }

    /// Builds the menu of `kind` for `context` without showing it.
    func menu(kind: ContextMenuLayout.TargetKind, context: CommandContext, extraFacts: Set<MenuLayout.Fact> = [],
              sections: ContextMenuDynamicSections = .init()) -> NSMenu {
        let source = ChromeMenuCommandSource(app: app, context: context)
        var facts = context.facts
        facts.formUnion(extraFacts)
        let target = ContextMenuTarget(kind: kind, itemCount: 1, facts: facts, location: context.locationKind)
        lastSource = source
        let menu = builder(inTrash: context.isInTrash).makeMenu(for: target, commands: source, sections: merged(sections))
        Self.applyServicesPolicy(to: menu, macAdditions: app.settings[AppSettings.Keys.filesContextMenuMacAdditions])
        return menu
    }

    /// AppKit's Services in a context menu (MAC-G092, D-68): AppKit appends the services that
    /// apply to the requestor at the end of the menu unless the menu already has the layout's own
    /// Services ▸ submenu (no duplicates); hiding the Mac additions (`files.contextMenu.macAdditions`)
    /// removes them with the rest of the group.
    static func applyServicesPolicy(to menu: NSMenu, macAdditions: Bool) {
        let servicesTitle = CommandCatalog.title(of: .appServices)
        let hasOwnServices = menu.items.contains { $0.hasSubmenu && $0.title == servicesTitle }
        menu.allowsContextMenuPlugIns = macAdditions && !hasOwnServices
    }

    /// The app's sections with a surface's own sections on top.
    func merged(_ sections: ContextMenuDynamicSections) -> ContextMenuDynamicSections {
        var result = dependencies.contextMenuSections
        for (source, provider) in sections.providers { result.providers[source] = provider }
        return result
    }

    /// Shows the menu of `kind` for `context` in `view`.
    @discardableResult
    func present(kind: ContextMenuLayout.TargetKind, context: CommandContext, extraFacts: Set<MenuLayout.Fact> = [],
                 titleTexts: [CommandID: String] = [:], overlay: ChromeCommandOverlay? = nil, defaultPayloads: [CommandID: CommandPayload] = [:],
                 sections: ContextMenuDynamicSections = .init(), invocation: ContextMenuPresenter.Invocation, in view: NSView) -> NSMenu {
        let source = ChromeMenuCommandSource(app: app, context: context)
        source.titleTexts = titleTexts
        source.overlay = overlay
        source.defaultPayloads = defaultPayloads
        var facts = context.facts
        facts.formUnion(extraFacts)
        let target = ContextMenuTarget(kind: kind, itemCount: max(1, context.itemCount), facts: facts, location: context.locationKind)
        let popper = ServicesPolicyPopper(base: dependencies.menuPopper, macAdditions: app.settings[AppSettings.Keys.filesContextMenuMacAdditions])
        let presenter = ContextMenuPresenter(builder: builder(inTrash: context.isInTrash), popper: popper)
        let menu = presenter.present(ContextMenuPresenter.Request(target: target, commands: source, sections: merged(sections), invocation: invocation), in: view)
        lastMenu = menu
        lastSource = source
        return menu
    }
}

/// Applies the Services policy to a context menu right before it opens.
@MainActor
struct ServicesPolicyPopper: ContextMenuPresenter.MenuPopping {
    let base: any ContextMenuPresenter.MenuPopping
    let macAdditions: Bool

    func popUpContextMenu(_ menu: NSMenu, with event: NSEvent, for view: NSView) {
        ChromeContextMenus.applyServicesPolicy(to: menu, macAdditions: macAdditions)
        base.popUpContextMenu(menu, with: event, for: view)
    }

    func popUp(_ menu: NSMenu, at location: NSPoint, in view: NSView, highlightsFirstItem: Bool) {
        ChromeContextMenus.applyServicesPolicy(to: menu, macAdditions: macAdditions)
        base.popUp(menu, at: location, in: view, highlightsFirstItem: highlightsFirstItem)
    }
}

/// Commands a chrome surface performs itself because they are part of its own UI (the
/// navigation pane renames a node in place, creates New Folder inside the node and opens it with
/// the tree's gestures): `state` and `perform` return `nil` for the commands the overlay leaves to
/// the Model's dispatcher (ExplorerCommands).
@MainActor
struct ChromeCommandOverlay {
    /// The state of a command the overlay handles, `nil` for the others.
    var state: (CommandID) -> CommandState?
    /// Performs a command the overlay handles (returns whether it ran), `nil` for the others.
    var perform: (CommandID, CommandPayload?) -> Bool?
}

extension CommandState {
    /// Enabled when `condition` holds, else disabled (the chrome's own command states).
    static func chromeEnabled(_ condition: Bool) -> CommandState {
        condition ? .enabled : .disabled
    }
}
