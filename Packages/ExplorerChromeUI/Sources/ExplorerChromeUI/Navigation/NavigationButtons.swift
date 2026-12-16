import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// A navigation-bar button: Back, Forward, Up and Refresh/Stop (NAV-070 … NAV-075, NAV-G013).
///
/// Back and Forward are split buttons: a click performs the command, a 0.5 s press-and-hold or a
/// secondary click shows the recent-locations menu (NAV-074). During a drag, the buttons spring
/// (provisional Back, Forward or Up) when the model's spring rules allow it (NAV-G013).
@MainActor
final class NavigationButton: AccessibleButton, NSSpringLoadingDestination {
    /// Which button.
    enum Kind: String, CaseIterable {
        case back, forward, up, refresh
    }

    let kind: Kind
    /// The click action.
    var primaryAction: (() -> Void)?
    /// The history menu (Back and Forward); built when it opens.
    var menuProvider: (() -> NSMenu?)?
    /// Shows the menu (injectable for tests).
    var popper: any ContextMenuPresenter.MenuPopping = SystemMenuPopper()
    /// The spring-loading options while a drag hovers the button (the model's rules).
    var springOptions: (() -> NSSpringLoadingOptions)?
    /// The spring action (a provisional hop).
    var springActivate: (() -> Void)?
    /// The press-and-hold delay.
    var holdDelay: TimeInterval = 0.5
    /// The last menu shown (tests).
    private(set) var lastMenu: NSMenu?

    init(kind: Kind, label: AccessibleControlLabel, symbolName: String) {
        self.kind = kind
        super.init(symbolName: symbolName, label: label)
        image = SymbolCatalog.image(symbolName, accessibilityDescription: label.label, pointSize: ChromeTheme.buttonSymbolPointSize, weight: .medium)
        imageScaling = .scaleNone
        setAccessibilityIdentifier("navigationBar.\(kind.rawValue)")
        registerForDraggedTypes(ChromeDropSupport.registeredTypes)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override var mouseDownCanMoveWindow: Bool { false }

    /// Changes the glyph (Refresh ↔ Stop).
    func setSymbol(_ name: String) {
        image = SymbolCatalog.image(name, accessibilityDescription: controlLabel.label, pointSize: ChromeTheme.buttonSymbolPointSize, weight: .medium)
    }

    /// Opens the history menu below the button.
    @discardableResult
    func openMenu() -> Bool {
        guard isEnabled, let menu = menuProvider?(), menu.numberOfItems > 0 else { return false }
        lastMenu = menu
        popper.popUp(menu, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY + 4 : -4), in: self, highlightsFirstItem: false)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        highlight(true)
        guard menuProvider != nil else {
            let up = NSApp.nextEvent(matching: [.leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true)
            highlight(false)
            if let up, bounds.contains(convert(up.locationInWindow, from: nil)) { primaryAction?() }
            return
        }
        // Press-and-hold opens the menu (NAV-074); a release before the delay clicks.
        let deadline = Date(timeIntervalSinceNow: holdDelay)
        while true {
            guard let next = NSApp.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: deadline, inMode: .eventTracking, dequeue: true) else {
                highlight(false)
                openMenu()
                return
            }
            if next.type == .leftMouseUp {
                highlight(false)
                if bounds.contains(convert(next.locationInWindow, from: nil)) { primaryAction?() }
                return
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if !openMenu() { super.rightMouseDown(with: event) }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case ChromeKeyCode.space, ChromeKeyCode.returnKey, ChromeKeyCode.enter:
            if isEnabled { primaryAction?() }
        case ChromeKeyCode.downArrow:
            if !openMenu() { super.keyDown(with: event) }
        default:
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        primaryAction?()
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool { openMenu() }

    // MARK: Spring-loading (NAV-G013)

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { [] }

    func springLoadingActivated(_ activated: Bool, draggingInfo: any NSDraggingInfo) {
        if activated { springActivate?() }
    }

    func springLoadingHighlightChanged(_ draggingInfo: any NSDraggingInfo) {
        highlight(draggingInfo.springLoadingHighlight != .none)
    }

    func springLoadingEntered(_ draggingInfo: any NSDraggingInfo) -> NSSpringLoadingOptions {
        isEnabled ? (springOptions?() ?? []) : []
    }

    func springLoadingUpdated(_ draggingInfo: any NSDraggingInfo) -> NSSpringLoadingOptions {
        isEnabled ? (springOptions?() ?? []) : []
    }

    func springLoadingExited(_ draggingInfo: any NSDraggingInfo) {
        highlight(false)
    }
}

/// Back, Forward, Up and Refresh of one window, bound to the active tab (NAV-070 … NAV-075,
/// NAV-G013): states from the command handlers, tooltips with the destination and the effective
/// shortcut, history menus, Refresh ↔ Stop while a location loads (NAV-022).
@MainActor
final class NavigationButtonsController {
    let window: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    let commands: ChromeCommands
    let back: NavigationButton
    let forward: NavigationButton
    let up: NavigationButton
    let refresh: NavigationButton
    private var tracker: ObservationTracker?
    private let springLoading = SpringLoadingController()
    /// Whether Refresh currently shows Stop.
    private(set) var showsStop = false
    private var stopWork: ScheduledWork?
    private var stopTabID: UUID?
    private var iconTasks: [Task<Void, Never>] = []

    /// The delay after which Refresh turns into Stop (NAV-022).
    static let stopDelay: TimeInterval = 0.3
    /// The spacing between the buttons.
    static let spacing: CGFloat = 2

    init(window: WindowModel, dependencies: ChromeDependencies) {
        self.window = window
        app = window.app
        self.dependencies = dependencies
        commands = ChromeCommands(app: window.app, window: window)
        back = NavigationButton(kind: .back, label: .back, symbolName: "chevron.backward")
        forward = NavigationButton(kind: .forward, label: .forward, symbolName: "chevron.forward")
        up = NavigationButton(kind: .up, label: .up(parentName: nil), symbolName: "arrow.up")
        refresh = NavigationButton(kind: .refresh, label: .refresh, symbolName: "arrow.clockwise")
        for button in buttons {
            button.popper = dependencies.menuPopper
            button.environment = dependencies.environment
        }
        back.primaryAction = { [weak self] in self?.perform(.goBack) }
        forward.primaryAction = { [weak self] in self?.perform(.goForward) }
        up.primaryAction = { [weak self] in self?.perform(.goUp) }
        refresh.primaryAction = { [weak self] in
            guard let self else { return }
            self.perform(self.showsStop ? .viewStop : .viewRefresh)
        }
        back.menuProvider = { [weak self] in self?.historyMenu(.back) }
        forward.menuProvider = { [weak self] in self?.historyMenu(.forward) }
        for (button, destination) in [(back, SpringDestination.HistoryButton.back), (forward, .forward), (up, .up)] {
            button.springOptions = { [weak self] in self?.springOptions(for: destination) ?? [] }
            button.springActivate = { [weak self] in self?.springActivate(destination) }
        }
        tracker = ObservationTracker.track { [weak self] in self?.update() }
    }

    isolated deinit {
        tracker?.invalidate()
        stopWork?.cancel()
        for task in iconTasks { task.cancel() }
    }

    /// The buttons in order.
    var buttons: [NavigationButton] { [back, forward, up, refresh] }

    private func perform(_ command: CommandID) {
        commands.start(command, surface: .navigationBar, modifiers: CommandModifiers.ofCurrentEvent)
    }

    // MARK: State (NAV-075)

    /// Re-reads the active tab (observed).
    func update() {
        let tab = window.activeTab
        _ = tab?.history
        _ = tab?.location
        _ = app.keyBindings.revision
        let formatter = dependencies.functionKeys
        let context = app.breadcrumbContext
        func name(of location: Location?) -> String? {
            guard let location else { return nil }
            return app.titles.info(for: location, cachedTitle: nil).baseTitle
        }
        let backName = tab.flatMap { $0.history.back.last.map { NavigationHistory.defaultMenuText(for: $0, context: context).title } }
        let forwardName = tab.flatMap { $0.history.forward.first.map { NavigationHistory.defaultMenuText(for: $0, context: context).title } }
        let upTarget = tab.flatMap { NavigationHistory.upTarget(from: $0.location, in: app.volumeSnapshot, serversUnderNetwork: app.serversUnderNetwork) }
        let upName = name(of: upTarget?.location)
        let currentName = tab.map { $0.titleInfo.baseTitle }
        configure(back, command: .goBack, label: .back, destination: backName, destinationKey: locKey("navigation.back.toolTip"))
        configure(forward, command: .goForward, label: .forward, destination: forwardName, destinationKey: locKey("navigation.forward.toolTip"))
        configure(up, command: .goUp, label: .up(parentName: upName), destination: upName, destinationKey: locKey("navigation.up.toolTip"))
        updateStopState(tab)
        if showsStop {
            refresh.controlLabel = AccessibleControlLabel(label: CommandCatalog.title(of: .viewStop))
            refresh.setSymbol("xmark")
            refresh.isEnabled = commands.state(of: .viewStop, surface: .navigationBar).isEnabled
            refresh.toolTip = commands.toolTip(title: CommandCatalog.title(of: .viewStop), command: .viewStop, formatter: formatter)
        } else {
            configure(refresh, command: .viewRefresh, label: .refresh, destination: currentName, destinationKey: locKey("navigation.refresh.toolTip"))
            refresh.setSymbol("arrow.clockwise")
        }
    }

    private func configure(_ button: NavigationButton, command: CommandID, label: AccessibleControlLabel, destination: String?, destinationKey: String) {
        var label = label
        label.help = destination
        button.controlLabel = label
        button.isEnabled = commands.state(of: command, surface: .navigationBar).isEnabled
        let shortcut = commands.shortcutText(for: command, formatter: dependencies.functionKeys)
        button.toolTip = Self.toolTip(title: label.label, destination: destination, destinationKey: destinationKey, shortcut: shortcut)
    }

    /// "Back to “Downloads” (⌘[)"; without a destination "Back (⌘[)" (NAV-075).
    static func toolTip(title: String, destination: String?, destinationKey: String, shortcut: String?) -> String {
        guard let destination, !destination.isEmpty else { return CommandBarLayout.tooltip(title: title, shortcut: shortcut) }
        let text = locDynamicFormat(destinationKey, destination)
        guard let shortcut, !shortcut.isEmpty else { return text }
        return loc("navigation.toolTip.withShortcut \(text) \(shortcut)")
    }

    /// Whether a tab is busy: navigating, streaming its listing in, or running a search (the
    /// search's first, empty batch ends the navigation long before the search finishes,
    /// SRCH-020). The rule of the Stop command's state.
    static func isBusy(_ tab: TabModel) -> Bool {
        tab.isNavigating || (tab.directory?.loadState.isLoading ?? false) || tab.search.isRunning
    }

    private func updateStopState(_ tab: TabModel?) {
        let loading = tab.map(Self.isBusy) ?? false
        guard loading, let tab else {
            stopWork?.cancel()
            stopWork = nil
            stopTabID = nil
            showsStop = false
            return
        }
        guard stopTabID != tab.id || (stopWork == nil && !showsStop) else { return }
        stopTabID = tab.id
        showsStop = false
        stopWork?.cancel()
        stopWork = app.scheduler.schedule(after: Self.stopDelay) { [weak self, weak tab] in
            guard let self, let tab, Self.isBusy(tab), self.window.activeTab === tab else { return }
            self.stopWork = nil
            self.showsStop = true
            self.update()
        }
    }

    // MARK: History menus (NAV-074)

    /// The recent-locations menu of Back or Forward.
    func historyMenu(_ direction: HistoryDirection) -> NSMenu? {
        guard let tab = window.activeTab else { return nil }
        let context = app.breadcrumbContext
        let describe: (NavigationHistory.Entry) -> (title: String, toolTip: String) = { NavigationHistory.defaultMenuText(for: $0, context: context) }
        let entries = direction == .back ? tab.history.backMenuEntries(describe: describe) : tab.history.forwardMenuEntries(describe: describe)
        guard !entries.isEmpty else { return nil }
        let menu = NSMenu(title: direction == .back ? CommandCatalog.title(of: .goBack) : CommandCatalog.title(of: .goForward))
        menu.autoenablesItems = false
        for task in iconTasks { task.cancel() }
        iconTasks.removeAll()
        for entry in entries {
            let item = NSMenuItem(title: entry.title, action: #selector(HistoryMenuTarget.choose(_:)), keyEquivalent: "")
            item.target = HistoryMenuTarget.shared
            item.representedObject = HistoryMenuTarget.Choice(entryID: entry.id, location: entry.location, tabID: tab.id, windowID: window.id)
            item.toolTip = entry.toolTip
            item.setVisibleImage(dependencies.icons.immediateIcon(for: entry.location, pointSize: ChromeTheme.locationIconSize))
            if entry.isCurrent { item.state = .on }
            if LocationSymbols.usesFolderIcon(entry.location), let url = LocationSymbols.iconURL(for: entry.location) {
                let icons = dependencies.icons
                let appearance = back.effectiveAppearance
                iconTasks.append(Task { [weak item] in
                    let image = await icons.folderIcon(for: url, pointSize: ChromeTheme.locationIconSize, appearance: appearance, badges: [])
                    if let image { item?.setVisibleImage(image) }
                })
            }
            menu.addItem(item)
        }
        HistoryMenuTarget.shared.app = app
        return menu
    }

    /// Shows the history menu of a direction below its button (`ChromeControlling`).
    func showHistoryMenu(_ direction: HistoryDirection) {
        (direction == .back ? back : forward).openMenu()
    }

    // MARK: Spring-loading (NAV-G013)

    private func springTarget(for button: SpringDestination.HistoryButton) -> Location? {
        guard let tab = window.activeTab else { return nil }
        switch button {
        case .back: return tab.history.back.last?.location
        case .forward: return tab.history.forward.first?.location
        case .up: return NavigationHistory.upTarget(from: tab.location, in: app.volumeSnapshot, serversUnderNetwork: app.serversUnderNetwork)?.location
        }
    }

    func springOptions(for button: SpringDestination.HistoryButton) -> NSSpringLoadingOptions {
        guard let target = springTarget(for: button), window.spring.isSpringTarget(target) else { return [] }
        guard window.spring.action(for: .historyButton(button)).isEnabled else { return [] }
        springLoading.configuration = SpringLoadingController.Configuration(settings: app.settings, environment: dependencies.environment)
        return springLoading.options(for: .navigationButton)
    }

    func springActivate(_ button: SpringDestination.HistoryButton) {
        guard let target = springTarget(for: button), window.spring.isSpringTarget(target) else { return }
        let spring = window.spring
        let action = spring.action(for: .historyButton(button), isSpaceBar: true)
        Task { await spring.activate(action, in: nil) }
    }
}

/// The target of history menu items: jumps to the entry, ⌘ opens it in a new tab (NAV-074).
@MainActor
final class HistoryMenuTarget: NSObject {
    /// What an item stands for.
    final class Choice: NSObject {
        let entryID: UUID
        let location: Location
        let tabID: UUID
        let windowID: UUID

        init(entryID: UUID, location: Location, tabID: UUID, windowID: UUID) {
            self.entryID = entryID
            self.location = location
            self.tabID = tabID
            self.windowID = windowID
        }
    }

    static let shared = HistoryMenuTarget()
    weak var app: AppModel?

    @objc func choose(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? Choice else { return }
        perform(choice, modifiers: CommandModifiers.ofCurrentEvent)
    }

    /// Performs a choice (tests call it with explicit modifiers).
    func perform(_ choice: Choice, modifiers: CommandModifiers) {
        guard let app, let tab = app.tab(withID: choice.tabID) else { return }
        if modifiers.contains(.command) {
            tab.window?.openTab(at: choice.location, activate: app.openIntents.activatesBackgroundGesture(modifiers))
        } else {
            Task { await tab.jump(toEntry: choice.entryID) }
        }
    }
}

/// Resolves a key declared elsewhere with one `%@` argument.
func locDynamicFormat(_ key: String, _ argument: String) -> String {
    String(format: locDynamic(key), locale: LocalizationOverride.formattingLocale, argument)
}
