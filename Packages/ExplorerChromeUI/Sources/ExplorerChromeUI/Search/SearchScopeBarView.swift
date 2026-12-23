import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The search scope bar (SRCH-073, Windows 10's Search Tools tab): shown between the command bar
/// and the content while a search or a tag view is shown.
///
/// Left to right: "Search:" · the location segments (SRCH-074: This Mac · “Folder” · “Folder”
/// only · Shared while a server volume is mounted, SEARCH-G005) · Search Again In ▾ (SRCH-013) ·
/// the Contents chip (SRCH-066) · Date Modified ▾, Kind ▾, Size ▾, Other Properties ▾
/// (SRCH-075 … SRCH-078) · Recent Searches ▾ (SRCH-079) · Advanced Options ▾ (SRCH-080) · Save
/// Search… and Open File Location (SRCH-081) · the "…" pop-up with the items that do not fit and
/// Copy Search Link (SRCH-092) · × Close Search (SRCH-030).
///
/// Every item is a command of Edit ▸ Find: states, titles and check marks come from the Model's
/// dispatcher, the pop-ups from the menu bar's layout (the same dynamic sections as the command
/// bar). Keyboard: an F6 stop after the command bar, ←/→ between the items, ↓ opens a pop-up.
/// VoiceOver: a toolbar "Search options" / „Suchoptionen“.
@MainActor
public final class SearchScopeBarView: NSView {
    /// The window.
    public let windowModel: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    let commands: ChromeCommands
    /// "Search:" / „Durchsuchen:“.
    let titleLabel = NSTextField(labelWithString: "")
    /// The location segments in display order.
    private(set) var segmentButtons: [CommandBarButton] = []
    /// The segments shown.
    public private(set) var segments: [SearchScopeResolver.Segment] = []
    /// The fixed items by command.
    private(set) var itemButtons: [CommandID: CommandBarButton] = [:]
    /// The "…" pop-up.
    let overflowButton: CommandBarButton
    /// The items moved into the "…" pop-up by the last layout, in bar order.
    public private(set) var overflowedItems: [Item] = []
    /// Whether the bar is shown now (a search or a tag view in the active tab).
    public private(set) var isShown = false
    /// Called when ``isShown`` changes (the window shows or hides the bar).
    var onVisibilityChange: (() -> Void)?
    /// Called when the focusable controls change (the window's key-view loop).
    var onKeyViewsChanged: (() -> Void)?
    /// The last pop-up shown (tests).
    private(set) var lastMenu: NSMenu?
    private var menuTask: Task<Void, Never>?
    private var tracker: ObservationTracker?

    /// One item of the bar.
    public enum Item: Hashable, Sendable {
        /// A location segment.
        case segment(SearchScopeResolver.Segment.Kind)
        /// A command item.
        case command(CommandID)
    }

    /// The command items after the segments, in bar order (SRCH-073; × Close Search stays last):
    /// Search Options ▾ holds Date Modified ▸ … Advanced Options ▸ and Search Syntax… (SRCH-082).
    public static let itemCommands: [CommandID] = [
        .searchSearchAgainIn, .searchIncludeFileContents, .searchDateModified, .searchKind, .searchSize, .searchOtherProperties,
        .searchRecentSearches, .searchOptionsMenu, .searchSave, .fileOpenFileLocation, .searchClose,
    ]

    /// The bar's height at 100 % (a command-bar row).
    public static var height: CGFloat { height(forTextScale: 1) }

    /// The bar's height at a text scale: a command-bar row, taller with bigger text (A11Y-G081).
    public static func height(forTextScale scale: Double) -> CGFloat { CommandBarButton.height(forTextScale: scale) + 8 }

    /// The app's text scale the bar is drawn at (A11Y-G081): its title, its buttons and its
    /// height grow with it.
    public private(set) var textScale: Double = 1

    /// The bar's height at its text scale.
    public var preferredHeight: CGFloat { Self.height(forTextScale: textScale) }

    /// The slide-in of the bar (no motion with Reduce Motion).
    static let slide = Motion.Site(id: "search.scopeBar", featureID: "SRCH-073", normal: .animate(duration: 0.2), reduced: .instant)

    /// A scope bar for a window.
    public init(windowModel: WindowModel, dependencies: ChromeDependencies) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        commands = ChromeCommands(app: windowModel.app, window: windowModel)
        overflowButton = CommandBarButton(command: .viewSeeMore, behavior: .pullDown, isContextual: false, label: AccessibleControlLabel.seeMore.label,
                                          symbolName: "ellipsis")
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: Self.height))
        titleLabel.font = Typography(scale: textScale).font(.body)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.setAccessibilityElement(false)
        addSubview(titleLabel)
        for command in Self.itemCommands {
            let button = makeButton(command, behavior: Self.behavior(of: command), label: Self.label(of: command),
                                    symbolName: SymbolCatalog.symbolName(for: command))
            button.setAccessibilityIdentifier("searchScopeBar.\(command.rawValue)")
            itemButtons[command] = button
            addSubview(button)
        }
        configure(overflowButton)
        overflowButton.menuAction = { [weak self] in self?.openOverflowMenu() }
        overflowButton.setAccessibilityIdentifier("searchScopeBar.more")
        overflowButton.controlLabel = .seeMore
        overflowButton.toolTip = AccessibleControlLabel.seeMore.label
        addSubview(overflowButton)
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityIdentifier("searchScopeBar")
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

    static func behavior(of command: CommandID) -> CommandBarButton.Behavior {
        switch command {
        case .searchIncludeFileContents: .toggle
        case .searchSave, .fileOpenFileLocation, .searchClose: .action
        default: .pullDown
        }
    }

    /// The label of an item: the catalog title, "Contents" for the chip.
    static func label(of command: CommandID) -> String {
        command == .searchIncludeFileContents ? loc("search.ui.scopeBar.contents") : CommandCatalog.title(of: command)
    }

    private func makeButton(_ command: CommandID, behavior: CommandBarButton.Behavior, label: String, symbolName: String) -> CommandBarButton {
        let button = CommandBarButton(command: command, behavior: behavior, isContextual: false, label: label, symbolName: symbolName)
        configure(button)
        button.primaryAction = { [weak self, weak button] modifiers in
            guard let self, let button else { return }
            self.perform(button, modifiers: modifiers)
        }
        button.menuAction = { [weak self, weak button] in
            guard let self, let button else { return }
            self.openMenu(of: button)
        }
        return button
    }

    private func configure(_ button: CommandBarButton) {
        button.environment = dependencies.environment
        button.focusNeighbour = { [weak self] button, move in self?.moveFocus(from: button, move) }
        button.applyTextScale(textScale)
    }

    /// Applies the app's text size live (A11Y-G081, A11Y-G083): the title and every button take
    /// the scaled body font, symbol and height; the window gives the bar its new
    /// ``preferredHeight``.
    public func applyTextScale(_ scale: Double) {
        let scale = TextScale.clamped(scale)
        guard scale != textScale else { return }
        textScale = scale
        titleLabel.font = Typography(scale: scale).font(.body)
        for button in segmentButtons + Array(itemButtons.values) + [overflowButton] { button.applyTextScale(scale) }
        needsLayout = true
    }

    // MARK: Model

    /// The active tab.
    var tab: TabModel? { windowModel.activeTab }

    /// Whether a tab shows a search or a tag view.
    static func showsBar(for tab: TabModel?) -> Bool {
        guard let tab else { return false }
        switch tab.location {
        case .search, .tag: return true
        default: return tab.search.isActive
        }
    }

    /// The location the scope segments refer to: the folder the search started in (the
    /// history's back entry of a search page), a tag view's tag, else the scope's location.
    static func baseLocation(of tab: TabModel) -> Location {
        switch tab.location {
        case .search(let request):
            if let back = tab.history.back.last?.location {
                switch back {
                case .search: break
                default: return back
                }
            }
            return request.scope
        default:
            return tab.location
        }
    }

    /// The segments of a tab's search (SRCH-074, SEARCH-G005).
    func segments(for tab: TabModel) -> [SearchScopeResolver.Segment] {
        var base = Self.baseLocation(of: tab)
        if case .storage(let view) = base { base = .folder(view.folder) }
        let name = app.titles.info(for: base, cachedTitle: nil).baseTitle
        let context = SearchScopeResolver.Context(locationName: name, hasSharedVolumes: !app.volumes.networkVolumes.isEmpty)
        return SearchScopeResolver.segments(for: base, context: context)
    }

    /// The scope command a segment runs (Edit ▸ Find ▸ Search In).
    static func command(for segment: SearchScopeResolver.Segment.Kind) -> CommandID {
        switch segment {
        case .thisMac: .searchScopeThisMac
        case .currentFolderOnly: .searchScopeCurrentFolder
        case .shared: .searchScopeShared
        case .currentFolder, .location: .searchScopeAllSubfolders
        }
    }

    /// The symbol of a segment.
    static func symbolName(for segment: SearchScopeResolver.Segment.Kind) -> String {
        switch segment {
        case .thisMac: "desktopcomputer"
        case .shared: "network"
        case .currentFolder, .currentFolderOnly, .location: "folder"
        }
    }

    /// Re-reads the tab's search, the scope, the volumes and every item's state (observed).
    func update() {
        let tab = self.tab
        _ = app.keyBindings.revision
        _ = app.settings
        _ = tab?.search.request
        _ = tab?.search.scope
        _ = tab?.selection.revision
        _ = tab?.history
        _ = app.volumes
        titleLabel.stringValue = loc("search.ui.scopeBar.title")
        setAccessibilityLabel(loc("search.ui.scopeBar.accessibility.label"))
        let shows = Self.showsBar(for: tab)
        // A hidden bar builds nothing (a tab switch outside a search costs it no buttons,
        // TABS-G16); it fills itself when a search shows it.
        guard shows else {
            if isShown {
                isShown = false
                onVisibilityChange?()
            }
            return
        }
        let newSegments = tab.map(segments(for:)) ?? []
        if newSegments != segments { rebuildSegments(newSegments) }
        let context = commands.context(surface: .commandBar)
        let current = tab.map { $0.search.scope ?? SearchScope(location: Self.baseLocation(of: $0)) }
        for (segment, button) in zip(segments, segmentButtons) {
            let state = app.dispatcher.state(of: Self.command(for: segment.kind), in: context)
            let selected = segment.scope == current
            button.isPressed = selected
            button.isEnabled = state.isEnabled || selected
            button.setAccessibilityValue(selected ? 1 : 0)
            button.toolTip = segment.toolTip ?? segment.title
            button.controlLabel = AccessibleControlLabel(label: segment.title, help: segment.toolTip)
        }
        for (command, button) in itemButtons {
            let state = app.dispatcher.state(of: command, in: context)
            button.isEnabled = state.isEnabled
            if button.behavior == .toggle { button.isPressed = state.isChecked }
            let title = AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: command))
            // The visible label follows the UI language like the accessibility label (SRCH-110).
            button.setLabel(Self.label(of: command))
            let shortcut = commands.shortcutText(for: command, formatter: dependencies.functionKeys)
            button.controlLabel = AccessibleControlLabel(label: AccessibleControlLabel.removingEllipsis(Self.label(of: command)), inputLabels: [title], help: shortcut)
            button.toolTip = CommandBarLayout.tooltip(title: title, shortcut: shortcut)
        }
        if shows != isShown {
            isShown = shows
            onVisibilityChange?()
        }
        needsLayout = true
    }

    private func rebuildSegments(_ newSegments: [SearchScopeResolver.Segment]) {
        for button in segmentButtons { button.removeFromSuperview() }
        segments = newSegments
        segmentButtons = newSegments.map { segment in
            let button = makeButton(Self.command(for: segment.kind), behavior: .action, label: segment.title, symbolName: Self.symbolName(for: segment.kind))
            button.setAccessibilityRole(.radioButton)
            button.setAccessibilityIdentifier("searchScopeBar.segment.\(segment.kind.rawValue)")
            addSubview(button)
            return button
        }
        onKeyViewsChanged?()
    }

    // MARK: Actions

    private func perform(_ button: CommandBarButton, modifiers: CommandModifiers) {
        commands.start(button.command, surface: .commandBar, modifiers: modifiers)
    }

    /// Chooses a location segment (SRCH-074): the query runs again in that scope at once.
    func chooseSegment(_ kind: SearchScopeResolver.Segment.Kind) {
        commands.start(Self.command(for: kind), surface: .commandBar)
    }

    /// The elements of an item's pop-up: its Edit ▸ Find submenu; Search Options ▾ is the
    /// command bar's menu (Date Modified ▸, Kind ▸, Size ▸, Other Properties ▸, Advanced
    /// Options ▸, --- Search Syntax…; SRCH-082).
    static func menuElements(of command: CommandID) -> [MenuLayout.Element] {
        if command == .searchOptionsMenu, let elements = CommandBarLayout.menu(for: .searchOptionsMenu) { return elements }
        return MenuLayout.children(of: command) ?? []
    }

    /// Opens the pop-up of a ▾ item below it.
    func openMenu(of button: CommandBarButton) {
        present(elements: Self.menuElements(of: button.command), title: CommandCatalog.title(of: button.command), below: button)
    }

    /// The "…" pop-up: the items that do not fit, in bar order, then Copy Search Link.
    func overflowElements() -> [MenuLayout.Element] {
        var elements: [MenuLayout.Element] = []
        for item in overflowedItems {
            switch item {
            case .segment(let kind):
                elements.append(.command(Self.command(for: kind)))
            case .command(let command) where Self.behavior(of: command) == .pullDown:
                elements.append(.submenu(command, Self.menuElements(of: command)))
            case .command(let command):
                elements.append(.command(command))
            }
        }
        if !elements.isEmpty { elements.append(.separator) }
        elements.append(.command(.searchCopyLink))
        return elements
    }

    func openOverflowMenu() {
        present(elements: overflowElements(), title: AccessibleControlLabel.seeMore.label, below: overflowButton)
    }

    private func present(elements: [MenuLayout.Element], title: String, below button: CommandBarButton) {
        let context = commands.context(surface: .commandBar)
        let highlightsFirst = !ChromeFocus.isPointerEvent(NSApp?.currentEvent)
        let sources = CommandMenuBuilder.dynamicSources(in: elements)
        let source = ChromeMenuCommandSource(app: app, context: context)
        let builder = CommandMenuBuilder(source: source) { [app] command in
            app.keyBindings.resolver.displayedShortcut(for: command, inTrash: context.isInTrash)
        }
        menuTask?.cancel()
        if let provider = dependencies.commandMenuEntries, !sources.isEmpty {
            menuTask = Task { [weak self, weak button] in
                for (dynamicSource, parent) in sources where builder.dynamicEntries[dynamicSource] == nil {
                    builder.dynamicEntries[dynamicSource] = await provider(dynamicSource, parent ?? button?.command ?? .searchOptionsMenu, context)
                }
                guard let self, let button, !Task.isCancelled else { return }
                self.show(builder.makeMenu(title: title, elements: elements, context: context.menuContext), below: button, highlightsFirst: highlightsFirst)
            }
        } else {
            show(builder.makeMenu(title: title, elements: elements, context: context.menuContext), below: button, highlightsFirst: highlightsFirst)
        }
    }

    private func show(_ menu: NSMenu, below button: CommandBarButton, highlightsFirst: Bool) {
        lastMenu = menu
        dependencies.menuPopper.popUp(menu, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button, highlightsFirstItem: highlightsFirst)
    }

    /// Waits until a pop-up that loads dynamic entries is shown (tests).
    func waitForMenu() async {
        await menuTask?.value
    }

    // MARK: Layout

    /// The leading padding and the space between items.
    static let padding: CGFloat = 12
    static let spacing: CGFloat = 2

    public override func layout() {
        super.layout()
        let buttonHeight = CommandBarButton.height(forTextScale: textScale)
        let y = ((bounds.height - buttonHeight) / 2).rounded()
        let close = itemButtons[.searchClose]
        close?.applyPresentation(.iconOnly)
        overflowButton.applyPresentation(.iconOnly)
        let closeWidth = close?.width(for: .iconOnly) ?? 0
        let overflowWidth = overflowButton.width(for: .iconOnly)
        var x = Self.padding
        let trailingLimit = bounds.width - Self.padding - closeWidth - Self.spacing - overflowWidth - Self.spacing
        let labelWidth = ceil(titleLabel.fittingTextWidth)
        let labelHeight = ceil(titleLabel.intrinsicContentSize.height)
        titleLabel.isHidden = labelWidth + x > trailingLimit
        if !titleLabel.isHidden {
            titleLabel.frame = mirroredIfNeeded(NSRect(x: x, y: ((bounds.height - labelHeight) / 2).rounded(), width: labelWidth, height: labelHeight))
            x += labelWidth + 6
        }
        var overflowed: [Item] = []
        var isFull = false
        func place(_ button: CommandBarButton, item: Item) {
            button.applyPresentation(.iconAndLabel)
            let width = button.width(for: .iconAndLabel)
            if isFull || x + width > trailingLimit {
                isFull = true
                button.isHidden = true
                overflowed.append(item)
                return
            }
            button.isHidden = false
            button.frame = mirroredIfNeeded(NSRect(x: x, y: y, width: width, height: buttonHeight))
            x += width + Self.spacing
        }
        for (segment, button) in zip(segments, segmentButtons) { place(button, item: .segment(segment.kind)) }
        x += 8
        for command in Self.itemCommands where command != .searchClose {
            guard let button = itemButtons[command] else { continue }
            place(button, item: .command(command))
        }
        overflowButton.isHidden = false
        overflowButton.frame = mirroredIfNeeded(NSRect(x: bounds.width - Self.padding - closeWidth - Self.spacing - overflowWidth, y: y,
                                                       width: overflowWidth, height: buttonHeight))
        if let close {
            close.isHidden = false
            close.frame = mirroredIfNeeded(NSRect(x: bounds.width - Self.padding - closeWidth, y: y, width: closeWidth, height: buttonHeight))
        }
        if overflowed != overflowedItems {
            overflowedItems = overflowed
            onKeyViewsChanged?()
        }
    }

    // MARK: Keyboard and accessibility

    /// The visible controls in bar order (←/→, the key-view loop, VoiceOver).
    var visibleButtons: [CommandBarButton] {
        let items = Self.itemCommands.filter { $0 != .searchClose }.compactMap { itemButtons[$0] }
        return (segmentButtons + items + [overflowButton] + [itemButtons[.searchClose]].compactMap { $0 }).filter { !$0.isHidden }
    }

    /// The focusable controls in order (the window's key-view loop).
    var keyViews: [NSView] { visibleButtons }

    /// Focuses the selected segment, else the first enabled item (F6). Returns whether a
    /// control took focus.
    @discardableResult
    public func focusFirstControl() -> Bool {
        guard let window else { return false }
        let candidates = visibleButtons
        let first = candidates.first { $0.isPressed && segmentButtons.contains($0) } ?? candidates.first(where: \.isEnabled)
        guard let first else { return false }
        return window.makeFirstResponder(first)
    }

    func moveFocus(from button: CommandBarButton, _ move: CommandBarView.FocusMove) {
        let order = visibleButtons.filter(\.isEnabled)
        guard !order.isEmpty else { return }
        let target: CommandBarButton?
        switch move {
        case .first: target = order.first
        case .last: target = order.last
        case .next, .previous:
            let all = visibleButtons
            guard let index = all.firstIndex(where: { $0 === button }) else { return }
            let range = move == .next ? Array(all[(index + 1)...]) : Array(all[..<index].reversed())
            target = range.first(where: \.isEnabled)
        }
        if let target { window?.makeFirstResponder(target) }
    }

    public override func accessibilityChildren() -> [Any]? {
        visibleButtons
    }
}
