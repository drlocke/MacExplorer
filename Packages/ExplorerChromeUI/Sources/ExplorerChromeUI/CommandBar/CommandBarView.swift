import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The command bar (row 3 of the window, §5.2, CMD-001, CMD-012, CMD-019, SRCH-083, D-14, D-17,
/// D-56): the base items of the user's layout (`ui.commandBar.items`, default Windows 11 order),
/// the contextual groups of Appendix A §6.2 for the location and the selection, the See more (…)
/// overflow, the Details toggle, labels that collapse to icons as the window narrows, and the
/// bar's context menu (§5.29).
///
/// Enablement, check marks and titles are the Model's `CommandState` for the window's
/// `CommandContext`, recomputed through Observation on every location, selection, pasteboard,
/// undo or settings change; commands run through the dispatcher with the `.commandBar` surface.
/// Disabled base items are dimmed, never removed; contextual items appear and disappear.
///
/// Keyboard: F6 reaches the bar (D-20); ←/→ move between buttons, Home/End jump to the ends,
/// Space/↩ activate, ↓ opens a ▾ menu. The bar is an accessibility toolbar.
@MainActor
public final class CommandBarView: NSView {
    /// A keyboard focus move inside the bar.
    public enum FocusMove: Hashable, Sendable {
        case previous, next, first, last
    }

    /// The window.
    public let windowModel: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    let commands: ChromeCommands
    let menus: ChromeContextMenus

    /// The buttons by command (base and contextual).
    private(set) var buttons: [CommandID: CommandBarButton] = [:]
    /// The base items in bar order.
    public private(set) var items: [CommandID] = []
    /// The contextual items shown now.
    public private(set) var contextualItems: [CommandBarLayout.ContextualItem] = []
    /// The label mode in effect.
    public private(set) var labelMode: CommandBarLayout.LabelMode = .automatic
    /// The layout of the last pass.
    public private(set) var arrangement: CommandBarArrangement.Result?
    /// The states of the last update, by command.
    private(set) var states: [CommandID: CommandState] = [:]
    /// The last pull-down menu opened (tests).
    private(set) var lastMenu: NSMenu?
    /// Called when the focusable buttons change (the window's key-view loop).
    var onKeyViewsChanged: (() -> Void)?

    private var separatorViews: [NSBox] = []
    private var tracker: ObservationTracker?
    private var menuTask: Task<Void, Never>?
    private var slots: [CommandBarArrangement.Slot] = []

    /// The height of the bar at 100 % text size (28-pt buttons with 4 pt above and below).
    public static let height: CGFloat = CommandBarButton.height + 8
    /// The text scale the bar is drawn at (A11Y-G081).
    public private(set) var textScale: Double = 1
    /// The height of the bar at its text scale.
    public var preferredHeight: CGFloat { CommandBarButton.height(forTextScale: textScale) + 8 }

    /// Draws the bar at a text scale (labels, symbols and heights grow; the window relayouts
    /// the chrome with ``preferredHeight``).
    public func applyTextScale(_ scale: Double) {
        let scale = TextScale.clamped(scale)
        guard scale != textScale else { return }
        textScale = scale
        for button in buttons.values { button.applyTextScale(scale) }
        needsLayout = true
    }
    /// The layout metrics.
    static let metrics = CommandBarArrangement.Metrics()

    /// A command bar for a window.
    public init(windowModel: WindowModel, dependencies: ChromeDependencies) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        commands = ChromeCommands(app: windowModel.app, window: windowModel)
        menus = ChromeContextMenus(app: windowModel.app, dependencies: dependencies)
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: Self.height))
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel(loc("commandBar.accessibility.label"))
        setAccessibilityIdentifier("commandBar")
        tracker = ObservationTracker.track { [weak self] in self?.update() }
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        tracker?.invalidate()
        menuTask?.cancel()
    }

    nonisolated public override var isFlipped: Bool { true }
    public override var mouseDownCanMoveWindow: Bool { false }

    // MARK: Model

    /// The command context of the bar (the window's active tab and its normalized selection).
    func context(modifiers: CommandModifiers = []) -> CommandContext {
        commands.context(surface: .commandBar, modifiers: modifiers)
    }

    /// Re-reads the items, the contextual groups and every state (observed).
    func update() {
        let settings = app.settings
        _ = app.keyBindings.revision
        let context = context()
        let stored = settings[AppSettings.Keys.uiCommandBarItems]
        let newItems = CommandBarLayout.sanitized(stored).items
        let newContextual = context.commandBarContext.map { CommandBarLayout.contextualItems(for: $0) } ?? []
        let newMode = CommandBarLabelPreference.mode(in: settings)
        let structureChanged = newItems != items || newContextual != contextualItems
        items = newItems
        contextualItems = newContextual
        labelMode = newMode
        if structureChanged { rebuildButtons() }
        var newStates: [CommandID: CommandState] = [:]
        for (command, button) in buttons {
            let state = app.dispatcher.state(of: Self.effectiveCommand(of: command, in: context), in: context)
            newStates[command] = state
            configure(button, state: state, context: context)
        }
        states = newStates
        if let filter = buttons[.viewFilterMenu] { filter.isPressed = context.tab?.contents.settings.isFiltered ?? false }
        needsLayout = true
        if structureChanged { onKeyViewsChanged?() }
    }

    private func rebuildButtons() {
        let wanted = Set(items).union(contextualItems.map(\.command))
        for (command, button) in buttons where !wanted.contains(command) {
            button.removeFromSuperview()
            buttons[command] = nil
        }
        for command in items where buttons[command] == nil {
            buttons[command] = makeButton(command, isContextual: false, label: CommandBarLayout.label(for: command))
        }
        for item in contextualItems {
            if let existing = buttons[item.command] {
                existing.isContextual = true
                existing.setLabel(CommandBarLayout.label(for: item.command, title: item.title))
            } else {
                buttons[item.command] = makeButton(item.command, isContextual: true, label: CommandBarLayout.label(for: item.command, title: item.title))
            }
        }
        slots = CommandBarArrangement.slots(items: items, contextual: contextualItems)
        // Subview order follows the bar order (VoiceOver reads toolbars in child order).
        let ordered = slots.compactMap { slot -> CommandBarButton? in
            if case .command(let id, _) = slot { return buttons[id] }
            return nil
        }
        for button in ordered {
            button.removeFromSuperview()
            addSubview(button)
        }
    }

    /// The command a button performs in a context: in the Trash, Delete deletes permanently
    /// (after the confirmation, CMD-001); Move to Trash is not available there.
    static func effectiveCommand(of command: CommandID, in context: CommandContext) -> CommandID {
        command == .fileMoveToTrash && context.isInTrash ? .fileDeletePermanently : command
    }

    static func behavior(of command: CommandID) -> CommandBarButton.Behavior {
        if command == .fileNewMenu { return .split }
        if command == .viewDetailsPane || command == .viewTwoFolders { return .toggle }
        if command == .viewSeeMore { return .pullDown }
        return CommandBarLayout.menu(for: command) != nil ? .pullDown : .action
    }

    private func makeButton(_ command: CommandID, isContextual: Bool, label: String) -> CommandBarButton {
        let symbol = command == .viewSeeMore ? "ellipsis" : SymbolCatalog.symbolName(for: command)
        let button = CommandBarButton(command: command, behavior: Self.behavior(of: command), isContextual: isContextual, label: label, symbolName: symbol)
        button.applyTextScale(textScale)
        button.environment = dependencies.environment
        button.primaryAction = { [weak self, weak button] modifiers in
            guard let self, let button else { return }
            self.performPrimary(of: button, modifiers: modifiers)
        }
        button.menuAction = { [weak self, weak button] in
            guard let self, let button else { return }
            self.openMenu(of: button)
        }
        button.focusNeighbour = { [weak self] button, move in self?.moveFocus(from: button, move) }
        button.contextMenuAction = { [weak self] event in self?.showContextMenu(event: event) }
        button.keyboardMenuAction = { [weak self] button in self?.showContextMenu(event: nil, at: button) }
        return button
    }

    private func configure(_ button: CommandBarButton, state: CommandState, context: CommandContext) {
        let command = button.command
        let effectiveCommand = Self.effectiveCommand(of: command, in: context)
        button.isEnabled = state.isEnabled
        if button.behavior == .toggle { button.isPressed = state.isChecked }
        // Handler titles ("Restore Selected Items", "Delete Permanently…") replace the label;
        // the command-bar label otherwise ("Sort", "View", "Details"). Delete keeps its label in
        // the Trash, where it deletes permanently.
        let contextualTitle = contextualItems.first { $0.command == command }?.title
        let label: String = if let override = state.title, effectiveCommand == command {
            override.text(for: command)
        } else {
            CommandBarLayout.label(for: command, title: contextualTitle)
        }
        button.setLabel(label)
        if command == .fileMoveToTrash {
            button.setSymbol(context.isInTrash ? SymbolCatalog.symbolName(for: .fileDeletePermanently) : SymbolCatalog.symbolName(for: command))
        }
        let transfers = CommandBarLayout.transfersToOtherSide.contains(command)
        if transfers { button.mirrorsSymbol = contextualTitle == .variant(.commandBarLeading) }
        // VoiceOver reads "Copy to Other Side" instead of the arrow.
        // … and "Next Difference" with the position as its value (CMP-012).
        let speaksTitle = transfers || command == .compareNextDifference
        let spokenTitle = AccessibleControlLabel.removingEllipsis(speaksTitle ? CommandCatalog.title(of: command) : label)
        let shortcut = commands.shortcutText(for: effectiveCommand, formatter: dependencies.functionKeys)
        var controlLabel = AccessibleControlLabel(label: spokenTitle, inputLabels: [spokenTitle, AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: command))],
                                                  help: shortcut)
        if command == .viewSeeMore { controlLabel = AccessibleControlLabel(label: spokenTitle, inputLabels: AccessibleControlLabel.seeMore.inputLabels, help: shortcut) }
        button.controlLabel = controlLabel
        let titleOverride = command == .compareNextDifference ? nil : state.title
        let tooltipTitle = AccessibleControlLabel.removingEllipsis(titleOverride?.text(for: effectiveCommand) ?? CommandCatalog.title(of: effectiveCommand))
        if !state.isEnabled, let reason = state.toolTip {
            button.toolTip = CommandBarLayout.tooltip(title: tooltipTitle, shortcut: shortcut) + "\n" + reason
        } else {
            button.toolTip = CommandBarLayout.tooltip(title: tooltipTitle, shortcut: shortcut)
        }
        button.setAccessibilityValue(menuValue(for: command, context: context))
    }

    /// The current choice a ▾ button reports as its value ("View, Details", A11Y-G011).
    private func menuValue(for command: CommandID, context: CommandContext) -> String? {
        let candidates: [CommandID]
        switch command {
        case .viewLayoutMenu: candidates = MenuLayout.commandIDs(in: CommandBarLayout.viewMenu, includingAlternates: false).filter { ViewLayoutCommands.all.contains($0) }
        case .sortMenu: candidates = MenuLayout.commandIDs(in: CommandBarLayout.sortMenu, includingAlternates: false).filter { $0.rawValue.hasPrefix("sort.by") }
        case .viewFilterMenu:
            return (context.tab?.contents.settings.isFiltered ?? false) ? loc("commandBar.filter.active") : nil
        case .compareNextDifference: return context.tab?.comparison?.differenceText
        default: return nil
        }
        for candidate in candidates where app.dispatcher.state(of: candidate, in: context).isChecked {
            return AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: candidate))
        }
        return nil
    }

    // MARK: Layout

    public override func layout() {
        super.layout()
        let result = CommandBarArrangement.layout(slots: slots, items: items, width: bounds.width, mode: labelMode, metrics: Self.metrics) { [buttons] command, presentation in
            buttons[command]?.width(for: presentation) ?? CommandBarButton.height
        }
        arrangement = result
        let overflowed = Set(result.overflowed)
        let buttonHeight = CommandBarButton.height(forTextScale: textScale)
        let buttonY = ((bounds.height - buttonHeight) / 2).rounded()
        for (command, button) in buttons {
            guard let span = result.frames[command], !overflowed.contains(command) else {
                button.isHidden = true
                continue
            }
            button.isHidden = false
            button.applyPresentation(result.presentations[command] ?? .iconOnly)
            button.frame = mirroredIfNeeded(NSRect(x: span.lowerBound, y: buttonY, width: span.upperBound - span.lowerBound, height: buttonHeight))
        }
        while separatorViews.count < result.separators.count {
            let box = NSBox()
            box.boxType = .separator
            box.setAccessibilityElement(false)
            addSubview(box)
            separatorViews.append(box)
        }
        for (index, box) in separatorViews.enumerated() {
            if index < result.separators.count {
                box.isHidden = false
                box.frame = mirroredIfNeeded(NSRect(x: result.separators[index] - 0.5, y: 8, width: 1, height: bounds.height - 16))
            } else {
                box.isHidden = true
            }
        }
    }

    /// The commands in See more (…) because the bar is too narrow.
    public var overflowedCommands: [CommandID] { arrangement?.overflowed ?? [] }

    /// The visible buttons in bar order (keyboard navigation, key-view loop).
    var visibleButtons: [CommandBarButton] {
        slots.compactMap { slot -> CommandBarButton? in
            guard case .command(let id, _) = slot, let button = buttons[id], !button.isHidden, !overflowedCommands.contains(id) else { return nil }
            return button
        }
    }

    /// The button of a command (tests, the Customize sheet anchor).
    public func button(for command: CommandID) -> NSButton? { buttons[command] }

    // MARK: Actions

    private func performPrimary(of button: CommandBarButton, modifiers: CommandModifiers) {
        var command = button.command
        if let primary = CommandBarLayout.primaryAction(of: command) { command = primary }
        if button.behavior == .pullDown {
            openMenu(of: button)
            return
        }
        var context = context(modifiers: modifiers)
        command = Self.effectiveCommand(of: command, in: context)
        if command == .shareShare, let window = button.window {
            context.anchorRect = button.convert(button.bounds, to: nil)
            _ = window
        }
        let dispatcher = app.dispatcher
        Task { await dispatcher.perform(command, in: context) }
    }

    /// Opens the ▾ menu of a button (See more, Sort, View, Filter, New ▸ and the contextual
    /// pull-downs). Dynamic sections are loaded first; the menu opens below the button.
    func openMenu(of button: CommandBarButton) {
        let context = context()
        let elements: [MenuLayout.Element]
        let title: String
        if button.command == .viewSeeMore {
            elements = context.commandBarContext.map { CommandBarLayout.seeMoreMenu(for: $0, overflowed: overflowedCommands) }
                ?? CommandBarLayout.seeMoreMenu(for: CommandBarLayout.Context(location: .folder), overflowed: overflowedCommands)
            title = CommandCatalog.title(of: .viewSeeMore)
        } else {
            elements = CommandBarLayout.menu(for: button.command) ?? []
            title = CommandBarLayout.label(for: button.command)
        }
        let highlightsFirst = !ChromeFocus.isPointerEvent(NSApp?.currentEvent)
        let sources = CommandMenuBuilder.dynamicSources(in: elements)
        let source = ChromeMenuCommandSource(app: app, context: context)
        let builder = CommandMenuBuilder(source: source) { [app] command in
            app.keyBindings.resolver.displayedShortcut(for: command, inTrash: context.isInTrash)
        }
        builder.dynamicEntries = localDynamicEntries(for: sources.map(\.source))
        menuTask?.cancel()
        if let provider = dependencies.commandMenuEntries, !sources.isEmpty {
            menuTask = Task { [weak self, weak button] in
                for (dynamicSource, parent) in sources where builder.dynamicEntries[dynamicSource] == nil {
                    builder.dynamicEntries[dynamicSource] = await provider(dynamicSource, parent ?? button?.command ?? .viewSeeMore, context)
                }
                guard let self, let button, !Task.isCancelled else { return }
                self.present(builder.makeMenu(title: title, elements: elements, context: context.menuContext), below: button, highlightsFirst: highlightsFirst)
            }
        } else {
            present(builder.makeMenu(title: title, elements: elements, context: context.menuContext), below: button, highlightsFirst: highlightsFirst)
        }
    }

    /// Waits until a menu that loads dynamic entries is shown (tests).
    func waitForMenu() async {
        await menuTask?.value
    }

    private func present(_ menu: NSMenu, below button: CommandBarButton, highlightsFirst: Bool) {
        lastMenu = menu
        let location = NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY + 4 : -4)
        dependencies.menuPopper.popUp(menu, at: location, in: button, highlightsFirstItem: highlightsFirst)
    }

    private func localDynamicEntries(for sources: [MenuLayout.DynamicSource]) -> [MenuLayout.DynamicSource: [ChromeMenuEntry]] {
        var entries: [MenuLayout.DynamicSource: [ChromeMenuEntry]] = [:]
        if sources.contains(.commandBarLabelModes) {
            entries[.commandBarLabelModes] = CommandBarLayout.LabelMode.allCases.map { mode in
                ChromeMenuEntry(command: .viewCommandBarLabels, title: mode.title, payload: .string(mode.rawValue), check: mode == labelMode ? .on : .off)
            }
        }
        return entries
    }

    // MARK: Context menu (§5.29)

    public override func rightMouseDown(with event: NSEvent) {
        showContextMenu(event: event)
    }

    public override func menu(for event: NSEvent) -> NSMenu? { nil }

    /// Shows Command Bar Labels ▸, Customize Command Bar…, Hide Command Bar: at the pointer for a
    /// secondary click, from the keyboard at `button`, else at the focused button or the bar
    /// (A11Y-G045).
    @discardableResult
    func showContextMenu(event: NSEvent?, at button: CommandBarButton? = nil) -> NSMenu {
        let focused = button ?? (window?.firstResponder as? CommandBarButton).flatMap { $0.isDescendant(of: self) ? $0 : nil }
        let context = app.dispatcher.contextMenuContext(tab: windowModel.activeTab, window: windowModel, targetKind: .commandBar)
        let mode = labelMode
        var sections = ContextMenuDynamicSections()
        sections.providers[.commandBarLabelModes] = { _ in
            CommandBarLayout.LabelMode.allCases.map { item in
                .item(DynamicMenuItem(title: item.title, payload: MenuPayload(identifier: item.rawValue), check: item == mode ? .on : .off))
            }
        }
        let invocation: ContextMenuPresenter.Invocation = if let event {
            .mouse(event)
        } else {
            .keyboard(anchorRect: focused.map { convert($0.bounds, from: $0) } ?? bounds, modifierFlags: dependencies.events.modifierFlags)
        }
        return menus.present(kind: .commandBar, context: context, sections: sections, invocation: invocation, in: self)
    }

    public override func accessibilityPerformShowMenu() -> Bool {
        showContextMenu(event: nil)
        return true
    }

    /// The toolbar's children: the visible buttons in bar order (the overflowed ones are in
    /// See more; separators are decoration).
    public override func accessibilityChildren() -> [Any]? {
        visibleButtons
    }

    // MARK: Keyboard

    /// Focuses the first enabled button (F6, D-20). Returns whether a button took focus.
    @discardableResult
    public func focusFirstButton() -> Bool {
        guard let window, let first = visibleButtons.first(where: \.isEnabled) ?? visibleButtons.first else { return false }
        return window.makeFirstResponder(first)
    }

    func moveFocus(from button: CommandBarButton, _ move: FocusMove) {
        let candidates = visibleButtons.filter(\.isEnabled)
        guard !candidates.isEmpty else { return }
        let target: CommandBarButton?
        switch move {
        case .first: target = candidates.first
        case .last: target = candidates.last
        case .next, .previous:
            let order = visibleButtons
            guard let index = order.firstIndex(where: { $0 === button }) else { return }
            let range = move == .next ? Array(order[(index + 1)...]) : Array(order[..<index].reversed())
            target = range.first(where: \.isEnabled)
        }
        if let target { window?.makeFirstResponder(target) }
    }

    /// The focusable buttons in order (the window's key-view loop).
    var keyViews: [NSView] { visibleButtons }
}

/// The eight layout commands (View ▾ value, status-bar buttons).
enum ViewLayoutCommands {
    static let all: Set<CommandID> = [
        .viewLayoutExtraLargeIcons, .viewLayoutLargeIcons, .viewLayoutMediumIcons, .viewLayoutSmallIcons, .viewLayoutList, .viewLayoutDetails,
        .viewLayoutTiles, .viewLayoutContent,
    ]
}
