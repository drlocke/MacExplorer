import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation

/// A button of the chrome (the `+` and chevron buttons of the strip, the navigation buttons):
/// forwards ←/→ to its container so keyboard focus moves between the strip's stops (TAB-015).
@MainActor
final class ChromeIconButton: AccessibleButton {
    /// Called for ←/→ while the button has keyboard focus; returns whether it was handled.
    var onArrowKey: ((_ forward: Bool) -> Bool)?
    /// Called for keys the button does not handle.
    var onOtherKey: ((NSEvent) -> Bool)?
    /// The window-drag behaviour: a button never moves the window.
    override var mouseDownCanMoveWindow: Bool { false }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case ChromeKeyCode.leftArrow, ChromeKeyCode.rightArrow:
            let visualRight = event.keyCode == ChromeKeyCode.rightArrow
            let forward = isRightToLeft ? !visualRight : visualRight
            if onArrowKey?(forward) == true { return }
        default:
            if onOtherKey?(event) == true { return }
        }
        super.keyDown(with: event)
    }
}

/// The scroll view of the tab area: hidden scrollers, horizontal only; a vertical mouse wheel
/// scrolls horizontally, trackpads scroll natively with momentum (TAB-024).
@MainActor
final class TabStripScrollView: NSScrollView {
    override var mouseDownCanMoveWindow: Bool { false }

    override func scrollWheel(with event: NSEvent) {
        if !event.hasPreciseScrollingDeltas, abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            let delta = event.scrollingDeltaY * 10
            (superview as? TabStripView)?.scrollTabs(by: isRightToLeft ? delta : -delta, animated: false)
            return
        }
        super.scrollWheel(with: event)
    }
}

/// The document view that holds the tab views.
@MainActor
final class TabContainerView: NSView {
    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        (enclosingScrollView?.superview as? TabStripView)?.emptyAreaMouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        (enclosingScrollView?.superview as? TabStripView)?.emptyAreaRightMouseDown(with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        (enclosingScrollView?.superview as? TabStripView)?.emptyAreaOtherMouseDown(with: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        (enclosingScrollView?.superview as? TabStripView)?.emptyAreaOtherMouseUp(with: event)
    }
}

/// The Windows 11 tab strip in the title-bar row (TAB-001 … TAB-029, TAB-076, TAB-077).
///
/// Left to right: the scroll-back chevron (only while the tabs overflow), the tabs, the
/// scroll-forward chevron, the `+` button, then free space that drags the window. Widths follow
/// WinUI's rules through Core's `TabStripMetrics`; the strip mirrors in right-to-left layouts.
/// Tabs are driven by the window's ``ExplorerModel/WindowModel`` (observed); reordering, tear-out
/// and merging are done by ``TabDragController``.
@MainActor
public final class TabStripView: NSView {
    /// The window's model.
    public let windowModel: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    let commands: ChromeCommands
    let menus: ChromeContextMenus
    let drops: ChromeDropSupport
    /// Drags of tabs (reorder, tear-out, merge, proxy drags).
    private(set) lazy var dragController = TabDragController(strip: self)

    /// The space at the leading edge (right of the traffic lights; none in full screen).
    public var leadingInset: CGFloat = 80 {
        didSet { if leadingInset != oldValue { needsLayout = true } }
    }

    let scrollView = TabStripScrollView()
    let container = TabContainerView()
    let scrollBackButton: ChromeIconButton
    let scrollForwardButton: ChromeIconButton
    let newTabButton: ChromeIconButton
    /// The thin scroll track under overflowing tabs with "Show scroll bars: Always" (A11Y-G102).
    let scrollTrack = TabScrollTrackView()

    /// The tab views by tab identity, for the realized tabs only (TABS-G16): the tabs in or near
    /// the visible part of the strip, the active, focused, dragged and drop-target tabs, and the
    /// ones asked for by ``view(for:)``. A cold tab far off-screen costs the strip no view, no
    /// icon and no presentation work on a tab switch.
    private(set) var tabViews: [UUID: TabView] = [:]
    /// Every tab keeps a view (assistive technology asked for the tab list).
    private(set) var realizesAllTabs = false
    /// Tabs whose views were asked for explicitly (``view(for:)``); they stay realized.
    private var requestedTabIDs: Set<UUID> = []
    /// A synchronization pass is running (realizing then needs no extra pass).
    private var isSynchronizing = false
    /// The previously active tabs with the scroll offset the strip had while they were active,
    /// most recent first (the parts of the strip shown then stay realized).
    private var recentActiveTabs: [(id: UUID, offset: CGFloat)] = []
    /// How many previously active tabs keep their neighbourhoods realized.
    static let recentActiveTabLimit = 2
    /// The scroll offset the strip had last while a tab was the active one (the Model reveals a
    /// newly active tab before the strip synchronizes, so the offset is noted when it changes).
    private var offsetShownWithTab: [UUID: CGFloat] = [:]
    /// The slot index of each tab in the last layout (the dragged tab has none), and the order
    /// it was built for.
    private var slotIndexes: [UUID: Int] = [:]
    private var slotIndexOrder: [UUID] = []

    /// The tabs in slot order: every tab but the one a reorder drags.
    private var visibleOrder: [UUID] {
        guard let dragged = reorderState?.tabID else { return order }
        return order.filter { $0 != dragged }
    }

    /// The slot index of a tab in the current order (rebuilt only when the order changes).
    private func slotIndex(of id: UUID) -> Int? {
        let current = visibleOrder
        if current != slotIndexOrder {
            slotIndexOrder = current
            slotIndexes = Dictionary(uniqueKeysWithValues: current.enumerated().map { ($1, $0) })
        }
        return slotIndexes[id]
    }
    /// A layout pass is running (it realizes the views itself).
    private var isLayingOutTabs = false
    /// The close button tooltip of every tab ("Close Tab (⌘W)"), computed once per pass.
    private var closeToolTip = ""
    /// The tab identities in strip order.
    private(set) var order: [UUID] = []
    /// The width kept while the pointer closes tabs in a row (TAB-007).
    private(set) var frozenTabWidth: CGFloat?
    /// The layout of the last pass.
    private(set) var currentLayout: TabStripMetrics.Layout?
    /// The logical scroll offset of the tab area (0 = the first tab at the leading edge).
    private(set) var scrollOffset: CGFloat = 0
    /// A reorder in progress: the dragged tab and the gap index among the other tabs.
    private(set) var reorderState: (tabID: UUID, gapIndex: Int, contentX: CGFloat)?
    /// The gap opened for a tab dragged in from another window (TAB-018).
    private(set) var externalGapIndex: Int?
    /// Tooltips are suppressed during drags (TAB-021).
    var suppressesToolTips = false { didSet { if suppressesToolTips != oldValue { applyToolTips() } } }
    /// Tab identities whose location took longer than 300 ms to load.
    private var loadingTabs: Set<UUID> = []
    private var loadingWork: [UUID: ScheduledWork] = [:]
    private var iconKeys: [UUID: IconKey] = [:]

    /// What a tab's icon depends on; an unchanged key keeps the icon (compared on every pass of
    /// the strip, so it avoids building the location's identity string, TABS-G16).
    private struct IconKey: Equatable {
        let location: Location
        let notConnected: Bool
        let loadsOwnIcon: Bool
        let symbolOverride: String?
        let appearance: NSAppearance.Name
    }
    private var iconTasks: [UUID: Task<Void, Never>] = [:]
    private var tracker: ObservationTracker?
    private var environmentTracker: ObservationTracker?
    private var stripTrackingArea: NSTrackingArea?
    private var pointerInside = false
    private var typeSelect = TypeSelectMatcher()
    private var dropHoverTabID: UUID?
    private var isSecondaryButtonDrag = false
    private let springLoading = SpringLoadingController()
    private var lastActiveTabID: UUID?
    /// Tabs closed with the pointer whose removal keeps the widths frozen.
    private var pointerClosedTabs: Set<UUID> = []
    /// The tab the middle button went down on (TAB-004).
    private var middlePressedTabID: UUID?
    /// The middle button went down on free strip space (TAB-026).
    private var middlePressedOnFreeSpace = false

    /// The loading delay after which a tab shows a spinner (TAB-020).
    static let loadingIndicatorDelay: TimeInterval = 0.3

    /// A strip for a window.
    public init(windowModel: WindowModel, dependencies: ChromeDependencies) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        commands = ChromeCommands(app: windowModel.app, window: windowModel)
        menus = ChromeContextMenus(app: windowModel.app, dependencies: dependencies)
        drops = ChromeDropSupport(app: windowModel.app, dependencies: dependencies, window: windowModel)
        scrollBackButton = ChromeIconButton(symbolName: "chevron.left", label: AccessibleControlLabel(label: loc("tabs.scroll.backward")))
        scrollForwardButton = ChromeIconButton(symbolName: "chevron.right", label: AccessibleControlLabel(label: loc("tabs.scroll.forward")))
        newTabButton = ChromeIconButton(symbolName: "plus", label: .newTab)
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 40))
        configureViews()
        TabStripRegistry.register(self)
        tracker = ObservationTracker.track { [weak self] in self?.synchronize() }
        environmentTracker = ObservationTracker.track { [weak self] in self?.applyEnvironment() }
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        tracker?.invalidate()
        environmentTracker?.invalidate()
        for task in iconTasks.values { task.cancel() }
        for work in loadingWork.values { work.cancel() }
    }

    nonisolated public override var isFlipped: Bool { true }
    public override var mouseDownCanMoveWindow: Bool { false }

    private func configureViews() {
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .none
        scrollView.borderType = .noBorder
        scrollView.contentView.drawsBackground = false
        // The strip lies in the title-bar row of a full-size content view, so AppKit would inset
        // the scroll view's content by the title-bar height. macOS 27's clip view ignores clicks
        // in that inset, which sent every click on a tab or its close button to the empty strip.
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.documentView = container
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(clipBoundsChanged(_:)), name: NSView.boundsDidChangeNotification,
                                               object: scrollView.contentView)
        addSubview(scrollView)
        scrollTrack.isHidden = true
        addSubview(scrollTrack)
        for button in [scrollBackButton, scrollForwardButton, newTabButton] {
            button.target = self
            button.imageScaling = .scaleNone
            addSubview(button)
        }
        scrollBackButton.image = SymbolCatalog.image("chevron.left", accessibilityDescription: scrollBackButton.controlLabel.label,
                                                     pointSize: ChromeTheme.buttonSymbolPointSize - 2, weight: .semibold)
        scrollForwardButton.image = SymbolCatalog.image("chevron.right", accessibilityDescription: scrollForwardButton.controlLabel.label,
                                                        pointSize: ChromeTheme.buttonSymbolPointSize - 2, weight: .semibold)
        newTabButton.image = SymbolCatalog.image("plus", accessibilityDescription: newTabButton.controlLabel.label,
                                                 pointSize: ChromeTheme.buttonSymbolPointSize, weight: .medium)
        scrollBackButton.action = #selector(scrollBackClicked(_:))
        scrollForwardButton.action = #selector(scrollForwardClicked(_:))
        newTabButton.action = #selector(newTabClicked(_:))
        scrollBackButton.setAccessibilityIdentifier("tabStrip.scrollBackward")
        scrollForwardButton.setAccessibilityIdentifier("tabStrip.scrollForward")
        newTabButton.setAccessibilityIdentifier("tabStrip.newTab")
        for button in [scrollBackButton, scrollForwardButton, newTabButton] {
            button.onArrowKey = { [weak self, weak button] forward in
                guard let self, let button else { return false }
                return self.moveKeyboardFocus(from: button, forward: forward)
            }
            button.onOtherKey = { [weak self] event in self?.commands.performKey(event, focus: .tabStrip) ?? false }
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel(loc("tabs.accessibility.label"))
        setAccessibilityIdentifier("tabStrip")
        registerForDraggedTypes([DragPasteboard.tabType])
    }

    private func applyEnvironment() {
        let environment = dependencies.environment
        let permanent = environment.showsHoverAffordancesPermanently
        let border = environment.increasesContrast
        for view in tabViews.values {
            view.showsAffordancesPermanently = permanent
            view.drawsBorder = border
            view.increasesContrast = border
            view.environment = environment
        }
        for button in [scrollBackButton, scrollForwardButton, newTabButton] { button.environment = environment }
        springLoading.configuration = SpringLoadingController.Configuration(settings: app.settings, environment: environment)
        // "Show scroll bars" (A11Y-G102) changes the overflow affordances live.
        _ = dependencies.scrollerStyle.style
        needsLayout = true
    }

    // MARK: Model synchronization

    /// Mirrors the window's tabs: creates and removes tab views, applies titles, icons, the
    /// active state and loading indicators, and lays out (observed; also called by tests).
    func synchronize() {
        isSynchronizing = true
        defer { isSynchronizing = false }
        let tabs = windowModel.tabs
        let activeID = windowModel.activeTabID
        _ = windowModel.displayedTitles
        _ = app.settings[AppSettings.Keys.viewFullPathInTitle]
        // The tooltips name the effective shortcuts ("New Tab (⌘T)", TAB-002, TAB-004).
        _ = app.keyBindings.revision
        let ids = tabs.map(\.id)
        // The common case of a switch: the same tabs in the same order (no set arithmetic).
        let unchanged = ids == order
        let removed = unchanged ? [] : Set(order).subtracting(ids)
        let inserted = unchanged ? [] : Set(ids).subtracting(order)
        // Widths stay frozen only while the pointer closes tabs (TAB-007): any other change
        // (keyboard or menu closes, new tabs) recomputes them.
        if !inserted.isEmpty || !removed.isSubset(of: pointerClosedTabs) { frozenTabWidth = nil }
        pointerClosedTabs.subtract(removed)
        requestedTabIDs.subtract(removed)
        for id in removed {
            unrealize(id)
            loadingWork[id]?.cancel()
            loadingWork[id] = nil
            loadingTabs.remove(id)
        }
        order = ids
        closeToolTip = commands.toolTip(title: CommandCatalog.title(of: .tabClose), command: .tabClose, formatter: dependencies.functionKeys)
        // The label in the current language, then "New Tab (⌘T)" with the effective shortcut (TAB-002).
        newTabButton.controlLabel = .newTab
        let newTabToolTip = commands.toolTip(title: newTabButton.controlLabel.label, command: .tabNew, formatter: dependencies.functionKeys)
        if newTabButton.toolTip != newTabToolTip { newTabButton.toolTip = newTabToolTip }
        let activeChanged = activeID != lastActiveTabID
        if activeChanged, let previous = lastActiveTabID {
            // The part of the strip shown with a recently active tab keeps its views, so
            // switching back and forth between distant tabs builds no views (TABS-G16).
            recentActiveTabs.removeAll { $0.id == previous || $0.id == activeID }
            recentActiveTabs.insert((previous, offsetShownWithTab[previous] ?? scrollOffset), at: 0)
            if recentActiveTabs.count > Self.recentActiveTabLimit { recentActiveTabs.removeLast(recentActiveTabs.count - Self.recentActiveTabLimit) }
        }
        recentActiveTabs.removeAll { removed.contains($0.id) }
        for id in removed { offsetShownWithTab[id] = nil }
        lastActiveTabID = activeID
        // Laying out realizes the views of the tabs that need one (new views get their
        // presentation, icon and loading state); the realized ones are refreshed below.
        layoutTabs(animated: !removed.isEmpty || !inserted.isEmpty)
        for tab in tabs {
            guard let view = tabViews[tab.id] else { continue }
            refresh(view, for: tab, activeID: activeID)
        }
        applyToolTips()
        if activeChanged || !inserted.isEmpty, let activeID { revealTab(activeID, animated: false) }
    }

    /// Applies a tab's presentation, close tooltip, loading state and icon to its view.
    private func refresh(_ view: TabView, for tab: TabModel, activeID: UUID?) {
        view.apply(presentation(for: tab, title: windowModel.displayedTitles[tab.id], isActive: tab.id == activeID))
        view.closeToolTip = closeToolTip
        updateLoadingState(of: tab)
        updateIcon(of: tab, view: view)
    }

    // MARK: Realized tab views (TABS-G16)

    /// The view of a tab, created on demand (and then kept) when the tab has none yet.
    @discardableResult
    private func realize(_ id: UUID) -> TabView? {
        if let existing = tabViews[id] { return existing }
        guard let tab = windowModel.tab(withID: id) else { return nil }
        let activeID = windowModel.activeTabID
        let view = TabView(tabID: id, presentation: presentation(for: tab, title: windowModel.displayedTitles[id], isActive: id == activeID))
        view.delegate = self
        view.allowsKeyboardFocus = { [weak self] in self?.tabsAcceptKeyboardFocus ?? false }
        view.showsAffordancesPermanently = dependencies.environment.showsHoverAffordancesPermanently
        view.drawsBorder = dependencies.environment.increasesContrast
        view.increasesContrast = dependencies.environment.increasesContrast
        view.environment = dependencies.environment
        view.titleFont = Typography(scale: textScale).font(.body)
        tabViews[id] = view
        createdTabViewCount += 1
        container.addSubview(view)
        refresh(view, for: tab, activeID: activeID)
        view.toolTip = suppressesToolTips ? nil : view.presentation.toolTip
        if let layout = currentLayout { placeRealized(view, of: id, in: layout) }
        return view
    }

    /// Releases a tab's view (it left the realized range or the strip).
    private func unrealize(_ id: UUID) {
        tabViews[id]?.removeFromSuperview()
        tabViews[id] = nil
        iconTasks[id]?.cancel()
        iconTasks[id] = nil
        iconKeys[id] = nil
    }

    /// The tabs that need a view for a layout at a scroll offset: those whose slot lies in the
    /// visible part of the tab area or within one visible width beyond either edge (and, while
    /// an animated scroll runs, beyond the old position too), plus the active, focused, dragged,
    /// drop-target and requested tabs.
    private func neededTabIDs(layout: TabStripMetrics.Layout, offsets: [CGFloat]) -> Set<UUID> {
        if realizesAllTabs { return Set(order) }
        let dragged = reorderState?.tabID
        let visibleOrder = self.visibleOrder
        let visibleWidth = CGFloat(layout.visibleWidth)
        let margin = max(visibleWidth / 2, 300)
        // The visible part (and the part an animated scroll starts from), the part the strip
        // scrolls to for the active tab (it is revealed after laying out) and the parts shown
        // with the recently active tabs, each with a margin on both sides.
        var shownOffsets = offsets + recentActiveTabs.map(\.offset)
        // The Model reveals a newly active tab before the strip synchronizes: until then the
        // tab active before it is not among the recent ones yet.
        if let previous = lastActiveTabID, previous != windowModel.activeTabID, let offset = offsetShownWithTab[previous] {
            shownOffsets.append(offset)
        }
        if let active = windowModel.activeTabID, let index = slotIndex(of: active), index < layout.tabs.count {
            let current = offsets.first ?? scrollOffset
            shownOffsets.append(CGFloat(TabStripMetrics.scrollOffset(toReveal: index, in: layout, currentOffset: Double(current))))
        }
        let ranges = shownOffsets.map { ($0 - margin, $0 + visibleWidth + margin) }
        var needed = Set<UUID>()
        let tabWidth = max(CGFloat(layout.tabWidth), 1)
        for (start, end) in ranges {
            // Slots are in order and of one width (the frozen width included; an open gap shifts
            // the later ones by one slot): only the indices around the range are looked at.
            let first = max(0, Int((start / tabWidth).rounded(.down)) - 2)
            let last = min(visibleOrder.count, layout.tabs.count) - 1
            guard first <= last else { continue }
            for index in first...last {
                let slot = layout.tabs[index]
                if CGFloat(slot.x) > end { break }
                if CGFloat(slot.x + slot.width) >= start { needed.insert(visibleOrder[index]) }
            }
        }
        let focused = (window?.firstResponder as? TabView)?.tabID
        let extras = [windowModel.activeTabID, dragged, dropHoverTabID, middlePressedTabID, focused].compactMap { $0 }
        needed.formUnion(extras)
        needed.formUnion(requestedTabIDs)
        return needed
    }

    /// Realizes and releases views for a layout; returns the tabs whose views were created.
    @discardableResult
    private func updateRealization(layout: TabStripMetrics.Layout, offsets: [CGFloat]) -> Set<UUID> {
        let needed = neededTabIDs(layout: layout, offsets: offsets)
        for id in Array(tabViews.keys) where !needed.contains(id) { unrealize(id) }
        var created = Set<UUID>()
        for id in needed where tabViews[id] == nil {
            if realize(id) != nil { created.insert(id) }
        }
        // Tabs realized outside a synchronization pass are observed from the next pass on.
        if !created.isEmpty, !isSynchronizing { scheduleSynchronize() }
        return created
    }

    private var synchronizeScheduled = false

    /// Runs a synchronization pass on the next main-queue turn (it observes the new tabs).
    private func scheduleSynchronize() {
        guard !synchronizeScheduled else { return }
        synchronizeScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.synchronizeScheduled = false
                self.tracker?.updateNow()
            }
        }
    }

    /// Places a realized view at its slot (without animation).
    private func placeRealized(_ view: TabView, of id: UUID, in layout: TabStripMetrics.Layout) {
        let tabHeight = self.tabHeight
        if let reorderState, reorderState.tabID == id {
            view.frame = containerRect(x: reorderState.contentX, width: CGFloat(layout.tabWidth), height: tabHeight)
            return
        }
        guard let index = slotIndex(of: id), index < layout.tabs.count else { return }
        let slot = layout.tabs[index]
        view.frame = containerRect(x: CGFloat(slot.x), width: CGFloat(slot.width), height: tabHeight)
    }

    /// The number of tab views that exist now (tests: cold tabs off-screen have none).
    var realizedTabCount: Int { tabViews.count }
    /// How many tab views were created so far (tests: switching between tabs builds none).
    private(set) var createdTabViewCount = 0

    /// Gives every tab a view (the full tab list of the accessibility tree, TAB-076).
    private func realizeAllTabs() {
        guard !realizesAllTabs else { return }
        realizesAllTabs = true
        if let layout = currentLayout { updateRealization(layout: layout, offsets: [scrollOffset]) }
    }

    private func presentation(for tab: TabModel, title: DisplayedTabTitle?, isActive: Bool) -> TabPresentation {
        let info = tab.titleInfo
        var toolTip = info.toolTip
        var tagName: String?
        if case .tag(let tag) = tab.location {
            tagName = info.baseTitle
            toolTip = loc("tag.tab.tooltip \(tag.name)")
        } else if info.toolTip != info.baseTitle, !info.toolTip.isEmpty {
            // Name, a line break and the full POSIX path (TAB-021); the suffix is never added.
            toolTip = info.baseTitle + "\n" + info.toolTip
        }
        var help = info.toolTip
        if tab.split != nil {
            // Both folders, leading side first (TAB-083).
            toolTip = tab.sides.map { $0.titleInfo.toolTip.isEmpty ? $0.titleInfo.baseTitle : $0.titleInfo.toolTip }.joined(separator: "\n")
            help = toolTip
            tagName = nil
        }
        var notConnected = false
        if case .notConnected? = tab.placeholder { notConnected = true }
        return TabPresentation(
            title: title ?? windowModel.displayedTitle(of: tab), toolTip: toolTip, accessibilityHelp: help,
            truncatesHead: info.truncatesHead, isActive: isActive, isLoading: loadingTabs.contains(tab.id), isNotConnected: notConnected,
            tagName: tagName
        )
    }

    private func applyToolTips() {
        for view in tabViews.values {
            let toolTip = suppressesToolTips ? nil : view.presentation.toolTip
            if view.toolTip != toolTip { view.toolTip = toolTip }
        }
    }

    private func updateLoadingState(of tab: TabModel) {
        let navigating = tab.sides.contains(where: \.isNavigating)
        if navigating {
            guard loadingWork[tab.id] == nil, !loadingTabs.contains(tab.id) else { return }
            loadingWork[tab.id] = app.scheduler.schedule(after: Self.loadingIndicatorDelay) { [weak self, weak tab] in
                guard let self, let tab else { return }
                self.loadingWork[tab.id] = nil
                guard tab.sides.contains(where: \.isNavigating) else { return }
                self.loadingTabs.insert(tab.id)
                if let view = self.tabViews[tab.id] {
                    var presentation = view.presentation
                    presentation.isLoading = true
                    view.apply(presentation)
                }
            }
        } else {
            loadingWork[tab.id]?.cancel()
            loadingWork[tab.id] = nil
            if loadingTabs.remove(tab.id) != nil, let view = tabViews[tab.id] {
                var presentation = view.presentation
                presentation.isLoading = false
                view.apply(presentation)
            }
        }
    }

    private func updateIcon(of tab: TabModel, view: TabView) {
        let location = tab.location
        let notConnected = view.presentation.isNotConnected
        let appearance = effectiveAppearance
        // TABS-G14: a restored tab that has not started (a background tab of a restored window)
        // and a "Not connected" tab show the icon cached in session.json and touch no file; the
        // folder's own icon is loaded when the tab starts.
        let loadsOwnIcon = tab.hasStarted && !notConnected
        // The Trash shows `trash.fill` while it holds items (TAB-020, like the tree's node).
        let symbolOverride = tab.split != nil ? SymbolCatalog.symbolName(for: .viewTwoFolders)
            : LocationSymbols.symbolOverride(for: location, trashIsEmpty: location == .trash ? dependencies.trashIsEmpty(app) : true)
        let key = IconKey(location: location, notConnected: notConnected, loadsOwnIcon: loadsOwnIcon, symbolOverride: symbolOverride, appearance: appearance.name)
        guard iconKeys[tab.id] != key else { return }
        iconKeys[tab.id] = key
        iconTasks[tab.id]?.cancel()
        iconTasks[tab.id] = nil
        let size = ChromeTheme.locationIconSize
        view.iconSymbolName = symbolOverride ?? LocationSymbols.symbolName(for: location)
        if let symbolOverride {
            view.icon = LocationSymbols.symbol(symbolOverride, pointSize: size)
        } else if loadsOwnIcon {
            view.icon = dependencies.icons.immediateIcon(for: location, pointSize: size)
        } else {
            view.icon = cachedIcon(of: tab, notConnected: notConnected, appearance: appearance)
        }
        guard loadsOwnIcon, symbolOverride == nil, LocationSymbols.usesFolderIcon(location), let url = LocationSymbols.iconURL(for: location) else { return }
        let icons = dependencies.icons
        let tabID = tab.id
        iconTasks[tab.id] = Task { [weak self] in
            let image = await icons.folderIcon(for: url, pointSize: size, appearance: appearance, badges: [])
            guard !Task.isCancelled, let self, self.iconKeys[tabID] == key, let image else { return }
            self.tabViews[tabID]?.icon = image
        }
    }

    /// The icon of a tab that may not touch the file system (TABS-G14): the SF Symbol cached in
    /// the session for virtual locations, else the generic folder icon (with the "not connected"
    /// badge, TAB-070), drawn without file access.
    private func cachedIcon(of tab: TabModel, notConnected: Bool, appearance: NSAppearance) -> NSImage {
        let size = ChromeTheme.locationIconSize
        if let cached = tab.titleInfo.cachedIcon, !cached.hasPrefix(TabStripView.cachedPathIconPrefix), LocationSymbols.symbolName(for: tab.location) == cached {
            return LocationSymbols.symbol(cached, pointSize: size)
        }
        if LocationSymbols.usesFolderIcon(tab.location),
           let placeholder = dependencies.icons.placeholderFolderIcon(pointSize: size, appearance: appearance, badges: notConnected ? [.disconnected] : []) {
            return placeholder
        }
        return dependencies.icons.immediateIcon(for: tab.location, pointSize: size)
    }

    /// The prefix of a cached folder icon reference in `TabState.cachedIcon` (`path:<path>`).
    static let cachedPathIconPrefix = "path:"

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        iconKeys.removeAll()
        synchronize()
    }

    // MARK: Layout (TAB-024, TAB-025, TAB-007)

    /// The width that the tabs, the chevrons and `+` may use.
    var stripWidth: CGFloat { max(0, bounds.width - leadingInset - ChromeTheme.minimumStripDragSpace) }

    /// The tab height (32 pt, larger with bigger text), within the strip's height.
    var tabHeight: CGFloat { min(Self.tabHeight(forTextScale: textScale), max(bounds.height - 4, 24)) }

    /// The tab height at a text scale: 32 pt, taller when the body font needs it (A11Y-G083).
    static func tabHeight(forTextScale scale: Double) -> CGFloat {
        max(CGFloat(TabStripMetrics.tabHeight), Metrics(scale: TextScale.clamped(scale)).tabHeight)
    }

    /// The narrowest tab at a text scale: WinUI's 100 pt, scaled with the text size so a tab
    /// keeps room for its title at large text sizes (A11Y-G083); more tabs overflow and scroll.
    static func minimumTabWidth(forTextScale scale: Double) -> CGFloat {
        Metrics(scale: TextScale.clamped(scale)).minimumTabWidth(base: CGFloat(TabStripMetrics.minimumTabWidth))
    }

    /// The narrowest tab at the strip's text scale.
    var minimumTabWidth: CGFloat { Self.minimumTabWidth(forTextScale: textScale) }

    // MARK: Text size (A11Y-G081)

    /// The app's text scale the tabs are drawn at.
    private(set) var textScale: Double = 1

    /// Applies the app's text size live: the tab titles take the scaled body font and the tabs
    /// the scaled height (the window grows the title-bar row to fit, A11Y-G083).
    func applyTextScale(_ scale: Double) {
        let scale = TextScale.clamped(scale)
        guard scale != textScale else { return }
        textScale = scale
        let font = Typography(scale: scale).font(.body)
        for view in tabViews.values { view.titleFont = font }
        // Widths kept while closing tabs in a row belong to the old minimum (TAB-007).
        frozenTabWidth = nil
        needsLayout = true
    }

    public override func layout() {
        super.layout()
        layoutTabs(animated: false)
    }

    public override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged {
            frozenTabWidth = nil
            if let active = windowModel.activeTabID { revealTab(active, animated: false) }
        }
    }

    /// Lays out the tabs and buttons; `animated` moves them with the tab insert/remove timing.
    func layoutTabs(animated: Bool) {
        isLayingOutTabs = true
        defer { isLayingOutTabs = false }
        let visibleOrder = self.visibleOrder
        let gap = reorderState?.gapIndex ?? externalGapIndex
        let layout = TabStripMetrics.layout(stripWidth: Double(stripWidth), count: visibleOrder.count, reserveGapAt: gap,
                                            frozenTabWidth: frozenTabWidth.map(Double.init), minimumTabWidth: Double(minimumTabWidth))
        currentLayout = layout
        let height = bounds.height
        let tabHeight = self.tabHeight
        let padding = CGFloat(TabStripMetrics.padding)
        let buttonWidth = CGFloat(TabStripMetrics.buttonWidth)
        let buttonHeight = CGFloat(TabStripMetrics.buttonHeight)
        let tabAreaX = leadingInset + padding + (layout.overflows ? buttonWidth : 0)
        // Without overflow the tab area ends at the last tab, so the free space belongs to the strip.
        let areaWidth = layout.overflows ? CGFloat(layout.visibleWidth) : min(CGFloat(layout.contentWidth), CGFloat(layout.visibleWidth))
        let tabArea = NSRect(x: tabAreaX, y: (height - tabHeight) / 2, width: areaWidth, height: tabHeight)
        scrollView.frame = mirroredIfNeeded(tabArea)
        container.frame = NSRect(x: 0, y: 0, width: max(CGFloat(layout.contentWidth), tabArea.width), height: tabHeight)
        let buttonY = (height - buttonHeight) / 2
        // The ◀ ▶ buttons show while the tabs overflow; "Show scroll bars: Always" adds a thin
        // track that shows the visible part (A11Y-G102).
        scrollBackButton.isHidden = !layout.overflows
        scrollForwardButton.isHidden = !layout.overflows
        scrollTrack.isHidden = !(layout.overflows && dependencies.scrollerStyle.showsScrollBarsAlways)
        scrollTrack.frame = mirroredIfNeeded(NSRect(x: tabArea.minX, y: min(tabArea.maxY + 1, height - TabScrollTrackView.height),
                                                    width: tabArea.width, height: TabScrollTrackView.height))
        scrollBackButton.frame = mirroredIfNeeded(NSRect(x: leadingInset + padding, y: buttonY, width: buttonWidth, height: buttonHeight))
        scrollForwardButton.frame = mirroredIfNeeded(NSRect(x: tabArea.maxX, y: buttonY, width: buttonWidth, height: buttonHeight))
        newTabButton.frame = mirroredIfNeeded(NSRect(x: leadingInset + CGFloat(layout.addButtonX), y: buttonY, width: buttonWidth, height: buttonHeight))
        // Only the tabs near the visible part keep views (TABS-G16); new ones appear in place.
        let created = updateRealization(layout: layout, offsets: [min(max(scrollOffset, 0), Self.maximumScrollOffset(of: layout))])
        let level = Motion.level(in: dependencies.environment)
        let site = reorderState != nil || externalGapIndex != nil ? Motion.tabReorder : Motion.tabInsertRemove
        let place = {
            for (index, id) in visibleOrder.enumerated() {
                guard let view = self.tabViews[id], index < layout.tabs.count else { continue }
                let slot = layout.tabs[index]
                let frame = self.containerRect(x: CGFloat(slot.x), width: CGFloat(slot.width), height: tabHeight)
                if animated, !created.contains(id), Motion.animates(site, level: level) {
                    view.animator().frame = frame
                } else if view.frame != frame {
                    view.frame = frame
                }
            }
        }
        if animated, Motion.animates(site, level: level) {
            Motion.animate(site, level: level) { _ in place() }
        } else {
            place()
        }
        if let reorderState, let view = tabViews[reorderState.tabID] {
            view.frame = containerRect(x: reorderState.contentX, width: CGFloat(layout.tabWidth), height: tabHeight)
            container.addSubview(view, positioned: .above, relativeTo: nil)
        }
        applyScrollOffset(scrollOffset, animated: false)
        updateSeparators()
    }

    /// A rectangle in the tab container, mirrored for right-to-left layouts.
    func containerRect(x: CGFloat, width: CGFloat, height: CGFloat) -> NSRect {
        let rect = NSRect(x: x, y: 0, width: width, height: height)
        guard isRightToLeft else { return rect }
        return NSRect(x: container.bounds.width - rect.maxX, y: 0, width: width, height: height)
    }

    /// The logical content x of a point in the container (mirrored back in RTL).
    func logicalContentX(ofContainerPoint point: NSPoint) -> CGFloat {
        isRightToLeft ? container.bounds.width - point.x : point.x
    }

    /// Separators between two adjacent inactive, unhovered tabs (Windows 11 style).
    func updateSeparators() {
        let views = order.compactMap { tabViews[$0] }.filter { !$0.isBeingDragged }
        for (index, view) in views.enumerated() {
            let next = index + 1 < views.count ? views[index + 1] : nil
            let plain = { (tab: TabView) in !tab.presentation.isActive && !tab.isHovered && !tab.isDropTarget }
            view.drawsTrailingSeparator = next.map { plain(view) && plain($0) } ?? false
        }
    }

    // MARK: Scrolling (TAB-024)

    /// The largest scroll offset.
    var maximumScrollOffset: CGFloat {
        currentLayout.map(Self.maximumScrollOffset(of:)) ?? 0
    }

    /// The largest scroll offset of a layout.
    static func maximumScrollOffset(of layout: TabStripMetrics.Layout) -> CGFloat {
        guard layout.overflows else { return 0 }
        return max(CGFloat(layout.contentWidth - layout.visibleWidth), 0)
    }

    /// Scrolls the tab area by `delta` points (positive = towards the end).
    func scrollTabs(by delta: CGFloat, animated: Bool) {
        applyScrollOffset(scrollOffset + delta, animated: animated)
    }

    private func applyScrollOffset(_ offset: CGFloat, animated: Bool) {
        let clamped = min(max(offset, 0), maximumScrollOffset)
        let previous = scrollOffset
        // The offset belongs to the tab active while it is shown; the tab active before a switch
        // the strip has not synchronized yet keeps the offset it had.
        if let shown = lastActiveTabID, shown != windowModel.activeTabID, offsetShownWithTab[shown] == nil { offsetShownWithTab[shown] = previous }
        scrollOffset = clamped
        if let active = windowModel.activeTabID { offsetShownWithTab[active] = clamped }
        // A jump of more than a visible width does not animate: the tabs it would pass would
        // all need views for a fraction of a second (TABS-G16). The tabs that scroll into view
        // get their views first; while a short animated scroll runs, the start keeps its views.
        let visibleWidth = CGFloat(currentLayout?.visibleWidth ?? 0)
        let animates = animated && abs(clamped - previous) <= visibleWidth
            && Motion.animates(Motion.tabOverflowScroll, level: Motion.level(in: dependencies.environment))
        if let layout = currentLayout { updateRealization(layout: layout, offsets: animates ? [previous, clamped] : [clamped]) }
        let visual = isRightToLeft ? max(container.bounds.width - scrollView.contentView.bounds.width - clamped, 0) : clamped
        let origin = NSPoint(x: visual, y: 0)
        let level = Motion.level(in: dependencies.environment)
        if animates {
            Motion.animate(Motion.tabOverflowScroll, level: level) { _ in
                self.scrollView.contentView.animator().setBoundsOrigin(origin)
            } completion: { [weak self] in
                guard let self else { return }
                self.scrollView.reflectScrolledClipView(self.scrollView.contentView)
                if let layout = self.currentLayout { self.updateRealization(layout: layout, offsets: [self.scrollOffset]) }
            }
        } else {
            scrollView.contentView.setBoundsOrigin(origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        updateChevrons()
    }

    @objc private func clipBoundsChanged(_ notification: Notification) {
        let visual = scrollView.contentView.bounds.origin.x
        let logical = isRightToLeft ? container.bounds.width - scrollView.contentView.bounds.width - visual : visual
        let offset = min(max(logical, 0), maximumScrollOffset)
        let moved = abs(offset - scrollOffset) > 0.5
        scrollOffset = offset
        if moved, let active = windowModel.activeTabID { offsetShownWithTab[active] = offset }
        // A trackpad scroll brings other tabs into view (TABS-G16).
        if moved, let layout = currentLayout, !isLayingOutTabs { updateRealization(layout: layout, offsets: [offset]) }
        updateChevrons()
    }

    private func updateChevrons() {
        scrollBackButton.isEnabled = scrollOffset > 0.5
        scrollForwardButton.isEnabled = scrollOffset < maximumScrollOffset - 0.5
        if let layout = currentLayout, layout.overflows, layout.contentWidth > 0 {
            let visibleFraction = min(1, layout.visibleWidth / layout.contentWidth)
            let maximum = maximumScrollOffset
            scrollTrack.setThumb(fraction: CGFloat(visibleFraction), position: maximum > 0 ? scrollOffset / maximum : 0, rightToLeft: isRightToLeft)
        }
    }

    @objc private func scrollBackClicked(_ sender: Any?) {
        scrollTabs(by: -CGFloat(TabStripMetrics.scrollStep), animated: true)
    }

    @objc private func scrollForwardClicked(_ sender: Any?) {
        scrollTabs(by: CGFloat(TabStripMetrics.scrollStep), animated: true)
    }

    /// Scrolls a tab fully into view (after selecting, opening, closing and resizing).
    public func revealTab(_ tabID: UUID, animated: Bool = true) {
        guard let layout = currentLayout, let index = slotIndex(of: tabID) else { return }
        let offset = TabStripMetrics.scrollOffset(toReveal: index, in: layout, currentOffset: Double(scrollOffset))
        applyScrollOffset(CGFloat(offset), animated: animated)
    }

    // MARK: Empty strip (TAB-026, D-18)

    func emptyAreaMouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            performTitleBarDoubleClick()
            return
        }
        window?.performDrag(with: event)
    }

    func emptyAreaRightMouseDown(with event: NSEvent) {
        showStripMenu(invocation: .mouse(event))
    }

    func emptyAreaOtherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return }
        middlePressedTabID = nil
        middlePressedOnFreeSpace = isFreeSpace(at: convert(windowPoint(of: event), from: nil))
    }

    /// A middle click opens a tab only when it starts and ends on free strip space, where a tab
    /// could be (after the tabs, the `+` button, the free space after it); a release over the
    /// chevrons or a tab, or a press that started there, opens nothing.
    func emptyAreaOtherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return }
        let pressed = middlePressedOnFreeSpace
        middlePressedOnFreeSpace = false
        guard pressed, isFreeSpace(at: convert(windowPoint(of: event), from: nil)) else { return }
        commands.start(.tabNew, surface: .tabStrip)
    }

    /// Whether a point in the strip's coordinates is free strip space (no tab, no chevron).
    func isFreeSpace(at point: NSPoint) -> Bool {
        guard bounds.contains(point), tabView(at: point) == nil else { return false }
        return ![scrollBackButton, scrollForwardButton].contains { !$0.isHidden && $0.frame.contains(point) }
    }

    public override func mouseDown(with event: NSEvent) {
        emptyAreaMouseDown(with: event)
    }

    public override func rightMouseDown(with event: NSEvent) {
        emptyAreaRightMouseDown(with: event)
    }

    public override func otherMouseDown(with event: NSEvent) {
        emptyAreaOtherMouseDown(with: event)
    }

    public override func otherMouseUp(with event: NSEvent) {
        emptyAreaOtherMouseUp(with: event)
    }

    /// The system title-bar double-click action (zoom, minimize or nothing; never a new tab).
    func performTitleBarDoubleClick() {
        switch dependencies.titleBarActions.doubleClickAction() {
        case .zoom: window?.zoom(nil)
        case .minimize: window?.miniaturize(nil)
        case .none: break
        }
    }

    /// Shows the empty-strip menu (Appendix A §5.21).
    @discardableResult
    func showStripMenu(invocation: ContextMenuPresenter.Invocation) -> NSMenu {
        let context = app.dispatcher.contextMenuContext(tab: windowModel.activeTab, window: windowModel, targetKind: .tabStripBackground)
        return menus.present(kind: .tabStripBackground, context: context, invocation: invocation, in: self)
    }

    @objc private func newTabClicked(_ sender: Any?) {
        commands.start(.tabNew, surface: .tabStrip)
    }

    // MARK: Pointer tracking (TAB-007)

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let stripTrackingArea { removeTrackingArea(stripTrackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .inVisibleRect, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        stripTrackingArea = area
    }

    public override func mouseEntered(with event: NSEvent) {
        pointerInside = true
    }

    public override func mouseExited(with event: NSEvent) {
        pointerInside = false
        pointerLeftStrip()
    }

    /// The display configuration changed (TABS-G4): frozen widths of a pointer close series
    /// are recomputed at once, also when the window keeps its size.
    func resetFrozenTabWidths() {
        pointerClosedTabs.removeAll()
        guard frozenTabWidth != nil else { return }
        frozenTabWidth = nil
        layoutTabs(animated: false)
    }

    /// The pointer left the strip: widths are recomputed (animated, TAB-007).
    func pointerLeftStrip() {
        guard frozenTabWidth != nil else { return }
        frozenTabWidth = nil
        layoutTabs(animated: true)
    }

    /// Closes a tab by pointer: while the pointer stays in the strip the widths freeze.
    func closeByPointer(_ tabID: UUID, closesOthers: Bool) {
        if closesOthers {
            commands.start(.tabCloseOthers, surface: .tabStrip, clickedTabID: tabID)
            return
        }
        if windowModel.tabs.count > 1, isPointerInside {
            frozenTabWidth = currentLayout.map { CGFloat($0.tabWidth) }
            pointerClosedTabs.insert(tabID)
        }
        commands.start(.tabClose, surface: .tabStrip, clickedTabID: tabID)
    }

    /// Whether the pointer is inside the strip (tracking area; tests set it).
    var isPointerInside: Bool {
        get { pointerInside || (window.map { bounds.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false) }
        set { pointerInside = newValue }
    }

    // MARK: Keyboard (TAB-015)

    /// Whether tabs take keyboard focus now: through focus cycling and arrows, never by a click.
    var tabsAcceptKeyboardFocus: Bool {
        FocusRingSupport.FocusOrigin.current() == .keyboard
    }

    /// Focuses the active tab (F6, ⌘L-less keyboard entry).
    @discardableResult
    public func focusActiveTab() -> Bool {
        guard let active = windowModel.activeTabID, let view = tabViews[active], let window else { return false }
        return window.makeFirstResponder(view)
    }

    /// One keyboard stop of the strip.
    enum KeyboardStop: Equatable {
        case scrollBack, tab(UUID), scrollForward, newTab
    }

    /// The keyboard stops in visual order: the chevrons (when shown), every tab and `+`.
    var keyboardStopOrder: [KeyboardStop] {
        var stops: [KeyboardStop] = []
        if !scrollBackButton.isHidden { stops.append(.scrollBack) }
        stops += order.map { .tab($0) }
        if !scrollForwardButton.isHidden { stops.append(.scrollForward) }
        stops.append(.newTab)
        return stops
    }

    /// The view of a stop (a tab's view is realized when it has none).
    private func view(of stop: KeyboardStop) -> NSView? {
        switch stop {
        case .scrollBack: scrollBackButton
        case .scrollForward: scrollForwardButton
        case .newTab: newTabButton
        case .tab(let id): view(for: id)
        }
    }

    /// The stop of a view.
    private func stop(of view: NSView) -> KeyboardStop? {
        if view === scrollBackButton { return .scrollBack }
        if view === scrollForwardButton { return .scrollForward }
        if view === newTabButton { return .newTab }
        if let tab = view as? TabView { return .tab(tab.tabID) }
        return nil
    }

    /// The keyboard stops in visual order, as views (realizes every tab's view; tests).
    var keyboardStops: [NSView] { keyboardStopOrder.compactMap(view(of:)) }

    /// Moves keyboard focus to the neighbouring stop without changing the active tab.
    @discardableResult
    func moveKeyboardFocus(from view: NSView, forward: Bool) -> Bool {
        let fullKeyboardAccess = dependencies.environment.snapshot.fullKeyboardAccessEnabled
        guard let current = stop(of: view) else { return false }
        let stops = keyboardStopOrder.filter { stop in
            if case .tab = stop { return true }
            return fullKeyboardAccess || stop == current
        }
        guard let index = stops.firstIndex(of: current) else { return false }
        let next = index + (forward ? 1 : -1)
        guard stops.indices.contains(next), let window, let target = self.view(of: stops[next]) else { return true }
        window.makeFirstResponder(target)
        if let tab = target as? TabView { revealTab(tab.tabID) }
        return true
    }

    // MARK: Drops on the strip (tab merge targets use TabDragController)

    public override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { [] }

    // MARK: Accessibility (TAB-076)

    /// The strip's children: every tab, whether its view was realized or not (TAB-076).
    public override func accessibilityChildren() -> [Any]? {
        realizeAllTabs()
        var children: [Any] = []
        if !scrollBackButton.isHidden { children.append(scrollBackButton) }
        children += order.compactMap { tabViews[$0] }
        if !scrollForwardButton.isHidden { children.append(scrollForwardButton) }
        children.append(newTabButton)
        return children
    }

    public override func accessibilityTabs() -> [Any]? {
        realizeAllTabs()
        return order.compactMap { tabViews[$0] }
    }

    public override func accessibilityValue() -> Any? {
        windowModel.activeTabID.flatMap { view(for: $0) }
    }

    // MARK: Reorder support (TabDragController)

    /// Starts a reorder preview: the dragged tab leaves the layout and follows the pointer.
    func beginReorder(tabID: UUID, contentX: CGFloat) {
        guard let index = order.firstIndex(of: tabID) else { return }
        reorderState = (tabID, index, contentX)
        tabViews[tabID]?.isBeingDragged = true
        suppressesToolTips = true
        layoutTabs(animated: false)
    }

    /// Moves the dragged tab; the gap follows the pointer's slot.
    func updateReorder(contentX: CGFloat) {
        guard var state = reorderState, let layout = currentLayout else { return }
        let width = CGFloat(layout.tabWidth)
        let count = order.count - 1
        let clampedX = min(max(contentX, 0), max(CGFloat(count) * width, 0))
        let index = TabStripMetrics.insertionIndex(forContentX: Double(clampedX + width / 2), count: count, tabWidth: Double(width))
        let gapChanged = index != state.gapIndex
        state.gapIndex = index
        state.contentX = clampedX
        reorderState = state
        layoutTabs(animated: gapChanged)
    }

    /// Ends the reorder: `commit` moves the tab in the model to the gap.
    func endReorder(commit: Bool) {
        guard let state = reorderState else { return }
        reorderState = nil
        tabViews[state.tabID]?.isBeingDragged = false
        suppressesToolTips = false
        if commit, let tab = windowModel.tab(withID: state.tabID), windowModel.tabs.firstIndex(where: { $0 === tab }) != state.gapIndex {
            windowModel.moveTab(tab, to: state.gapIndex)
        }
        layoutTabs(animated: true)
    }

    /// Opens an insertion gap for a tab dragged in from another window (`nil` closes it).
    func showExternalGap(at index: Int?) {
        guard externalGapIndex != index else { return }
        externalGapIndex = index.map { min(max($0, 0), order.count) }
        layoutTabs(animated: true)
    }

    /// The insertion index for a point in screen coordinates (merge targets).
    func insertionIndex(forScreenPoint point: NSPoint) -> Int {
        guard let window, let layout = currentLayout else { return order.count }
        let inWindow = window.convertPoint(fromScreen: point)
        let inContainer = container.convert(inWindow, from: nil)
        let x = logicalContentX(ofContainerPoint: inContainer)
        return TabStripMetrics.insertionIndex(forContentX: Double(x), count: order.count, tabWidth: layout.tabWidth)
    }

    /// The strip's rectangle on screen (merge detection).
    var screenFrame: NSRect? {
        guard let window, !isHiddenOrHasHiddenAncestor else { return nil }
        return window.convertToScreen(convert(bounds, to: nil))
    }

    /// Auto-scroll step while a drag is near an overflowed edge.
    func autoScrollIfNeeded(atContainerX x: CGFloat) -> Bool {
        guard let layout = currentLayout, layout.overflows else { return false }
        let visibleStart = scrollOffset
        let visibleEnd = scrollOffset + CGFloat(layout.visibleWidth)
        let edge = CGFloat(TabStripMetrics.autoScrollEdge)
        if x < visibleStart + edge, scrollOffset > 0 {
            scrollTabs(by: -8, animated: false)
            return true
        }
        if x > visibleEnd - edge, scrollOffset < maximumScrollOffset {
            scrollTabs(by: 8, animated: false)
            return true
        }
        return false
    }

    // MARK: Tab context menus (TAB-008)

    /// Shows the context menu of a tab (secondary click, ⇧F10, the Menu key, VoiceOver).
    @discardableResult
    public func showContextMenu(for tabID: UUID, event: NSEvent? = nil) -> NSMenu? {
        guard let tab = windowModel.tab(withID: tabID), let view = tabViews[tabID] else { return nil }
        suppressesToolTips = true
        defer { suppressesToolTips = false }
        let context = app.dispatcher.contextMenuContext(tab: windowModel.activeTab, window: windowModel, targetKind: .tab,
                                                        clickedLocation: tab.location, clickedTabID: tabID)
        var titles: [CommandID: String] = [:]
        if isRightToLeft { titles[.tabCloseToRight] = loc("tabs.menu.closeToLeft") }
        let invocation: ContextMenuPresenter.Invocation = event.map { .mouse($0) }
            ?? .keyboard(anchorRect: convert(view.bounds, from: view), modifierFlags: dependencies.events.modifierFlags)
        return menus.present(kind: .tab, context: context, titleTexts: titles, invocation: invocation, in: self)
    }

    // MARK: Hit testing

    /// The tab view under a point in the strip's coordinates. Only the visible tab area holds
    /// tabs: while the tabs overflow, tabs scrolled out of view keep frames under the ◀ ▶ and
    /// `+` buttons.
    func tabView(at point: NSPoint) -> TabView? {
        guard scrollView.frame.contains(point) else { return nil }
        let inContainer = container.convert(point, from: self)
        return order.compactMap { tabViews[$0] }.first { $0.frame.contains(inContainer) }
    }

    /// The tab view of a tab; a tab without a realized view gets one, which it then keeps.
    func view(for tabID: UUID) -> TabView? {
        if let existing = tabViews[tabID] { return existing }
        guard order.contains(tabID) else { return nil }
        requestedTabIDs.insert(tabID)
        return realize(tabID)
    }

    /// The realized view of a tab, `nil` when it has none (no realization).
    func realizedView(for tabID: UUID) -> TabView? { tabViews[tabID] }

    /// Updates the drop highlight of the tab a drag hovers.
    private func setDropHover(_ tabID: UUID?) {
        guard dropHoverTabID != tabID else { return }
        if let old = dropHoverTabID { tabViews[old]?.isDropTarget = false }
        dropHoverTabID = tabID
        if let tabID { tabViews[tabID]?.isDropTarget = true }
    }
}

// MARK: - Tab view delegate

extension TabStripView: TabViewDelegate {
    func tabViewMouseDown(_ tab: TabView, event: NSEvent) {
        guard let model = windowModel.tab(withID: tab.tabID) else { return }
        // Activation happens on mouse-down, so the same press can start a drag (TAB-012).
        if windowModel.activeTabID != tab.tabID {
            windowModel.select(model)
        }
        let started = dragController.track(mouseDown: event, on: tab)
        if !started, event.clickCount == 1 {
            model.focusedSide.browserView?.focusItemList()
        }
    }

    func tabViewCloseClicked(_ tab: TabView, event: NSEvent?) {
        let optionHeld = event?.modifierFlags.contains(.option) ?? false
        closeByPointer(tab.tabID, closesOthers: optionHeld)
    }

    func tabViewMiddleClicked(_ tab: TabView) {
        closeByPointer(tab.tabID, closesOthers: false)
    }

    func tabViewMiddlePressed(_ tab: TabView) {
        middlePressedTabID = tab.tabID
        middlePressedOnFreeSpace = false
    }

    func tabViewMiddleReleased(_ tab: TabView, event: NSEvent) {
        let pressed = middlePressedTabID
        middlePressedTabID = nil
        // TAB-004: a press on one tab released over another (or outside the tabs) closes nothing.
        guard let pressed, let released = tabView(at: convert(windowPoint(of: event), from: nil)), released.tabID == pressed else { return }
        tabViewMiddleClicked(released)
    }

    /// The window location of a mouse event (events without a window carry screen coordinates).
    private func windowPoint(of event: NSEvent) -> NSPoint {
        guard event.window == nil, let window else { return event.locationInWindow }
        return window.convertPoint(fromScreen: event.locationInWindow)
    }

    func tabViewShowMenu(_ tab: TabView, event: NSEvent?) {
        showContextMenu(for: tab.tabID, event: event)
    }

    func tabViewHoverChanged(_ tab: TabView) {
        updateSeparators()
    }

    func tabViewActivate(_ tab: TabView) {
        guard let model = windowModel.tab(withID: tab.tabID) else { return }
        windowModel.selectAndAnnounce(model)
    }

    func tabViewKeyDown(_ tab: TabView, event: NSEvent) -> Bool {
        let flags = event.modifierFlags.chromeRelevant
        // ⇧F10, the Menu key and ⌃↩ open the tab's menu at the tab (TAB-008, CMD-336).
        if ChromeKeyCode.opensContextMenu(event) {
            showContextMenu(for: tab.tabID)
            return true
        }
        switch event.keyCode {
        case ChromeKeyCode.leftArrow where flags.isEmpty, ChromeKeyCode.rightArrow where flags.isEmpty:
            let visualRight = event.keyCode == ChromeKeyCode.rightArrow
            return moveKeyboardFocus(from: tab, forward: isRightToLeft ? !visualRight : visualRight)
        case ChromeKeyCode.space where flags.isEmpty, ChromeKeyCode.returnKey where flags.isEmpty, ChromeKeyCode.enter where flags.isEmpty:
            tabViewActivate(tab)
            return true
        case ChromeKeyCode.home where flags.isEmpty, ChromeKeyCode.end where flags.isEmpty:
            guard let id = event.keyCode == ChromeKeyCode.home ? order.first : order.last, let target = view(for: id) else { return true }
            window?.makeFirstResponder(target)
            revealTab(target.tabID)
            return true
        default:
            break
        }
        if commands.performKey(event, focus: .tabStrip) { return true }
        if flags.subtracting(.shift).isEmpty, let characters = event.characters, !characters.isEmpty,
           characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
            typeSelect.delay = app.typeAheadDelay
            let names = order.compactMap { windowModel.tab(withID: $0)?.titleInfo.baseTitle }
            let focused = order.firstIndex(of: tab.tabID)
            if let index = typeSelect.handle(characters, at: ProcessInfo.processInfo.systemUptime, names: names, focusedIndex: focused),
               let view = view(for: order[index]) {
                window?.makeFirstResponder(view)
                revealTab(view.tabID)
            }
            return true
        }
        return false
    }

    func tabViewAccessibilityActions(_ tab: TabView) -> [CommandID] {
        [.tabClose, .tabDuplicate, .tabCloseOthers, .tabMoveToNewWindow, .tabMoveLeft, .tabMoveRight].filter { command in
            commands.state(of: command, surface: .tabStrip, clickedTabID: tab.tabID).isEnabled
        }
    }

    func tabViewPerform(_ command: CommandID, tab: TabView) -> Bool {
        guard commands.state(of: command, surface: .tabStrip, clickedTabID: tab.tabID).isEnabled else { return false }
        commands.start(command, surface: .tabStrip, clickedTabID: tab.tabID)
        return true
    }

    // Drops (TAB-029)

    private func location(of tab: TabView) -> Location? { windowModel.tab(withID: tab.tabID)?.location }

    private func dropOperation(for tab: TabView, info: any NSDraggingInfo) -> NSDragOperation {
        guard let location = location(of: tab) else { return [] }
        if dependencies.events.pressedMouseButtons & 0b10 != 0 { isSecondaryButtonDrag = true }
        let decision = drops.decision(for: info, location: location, isSecondaryButton: isSecondaryButtonDrag)
        suppressesToolTips = true
        if decision.isRefused {
            setDropHover(nil)
            drops.hideHUD()
            return []
        }
        setDropHover(tab.tabID)
        drops.updateHUD(for: decision, destinationName: tab.presentation.title.name)
        return decision.cursorOperation
    }

    func tabViewDraggingEntered(_ tab: TabView, info: any NSDraggingInfo) -> NSDragOperation {
        windowModel.spring.dragEnteredWindow()
        isSecondaryButtonDrag = dependencies.events.pressedMouseButtons & 0b10 != 0
        if !ChromeDropSupport.isTabDrag(info.draggingPasteboard), windowModel.activeTabID != tab.tabID {
            springLoading.dragEntered(.tab) { [weak self, weak tab] in
                guard let self, let tab else { return }
                self.tabViewSpringLoadingActivated(tab)
            }
        }
        return dropOperation(for: tab, info: info)
    }

    func tabViewDraggingUpdated(_ tab: TabView, info: any NSDraggingInfo) -> NSDragOperation {
        dropOperation(for: tab, info: info)
    }

    func tabViewDraggingExited(_ tab: TabView, info: (any NSDraggingInfo)?) {
        if dropHoverTabID == tab.tabID { setDropHover(nil) }
        springLoading.dragExited()
        drops.hideHUD()
        suppressesToolTips = false
    }

    func tabViewPerformDrop(_ tab: TabView, info: any NSDraggingInfo) -> Bool {
        defer {
            setDropHover(nil)
            drops.hideHUD()
            suppressesToolTips = false
        }
        guard let model = windowModel.tab(withID: tab.tabID) else { return false }
        let decision = drops.decision(for: info, location: model.location, isSecondaryButton: isSecondaryButtonDrag)
        isSecondaryButtonDrag = false
        guard !decision.isRefused else { return false }
        windowModel.spring.dragEnded(acceptedIn: model)
        return drops.acceptDrop(info, onto: model.location, decision: decision, in: self)
    }

    func tabViewSpringLoadingOptions(_ tab: TabView, info: any NSDraggingInfo) -> NSSpringLoadingOptions {
        guard !ChromeDropSupport.isTabDrag(info.draggingPasteboard), windowModel.activeTabID != tab.tabID else { return [] }
        guard windowModel.spring.action(for: .tab(tab.tabID)).isEnabled else { return [] }
        return springLoading.options(for: .tab)
    }

    func tabViewSpringLoadingActivated(_ tab: TabView) {
        let spring = windowModel.spring
        let action = spring.action(for: .tab(tab.tabID), isSpaceBar: true)
        Task { await spring.activate(action, in: nil) }
    }
}

/// Every tab strip of the app (merge targets of tab drags, TAB-018).
@MainActor
enum TabStripRegistry {
    private final class Box {
        weak var strip: TabStripView?
        init(_ strip: TabStripView) { self.strip = strip }
    }

    private static var boxes: [Box] = []

    static func register(_ strip: TabStripView) {
        boxes.removeAll { $0.strip == nil }
        boxes.append(Box(strip))
    }

    /// The live strips.
    static var strips: [TabStripView] {
        boxes.removeAll { $0.strip == nil }
        return boxes.compactMap(\.strip)
    }

    /// The strips of visible windows on the active Space, front to back (never the spare window).
    static func mergeCandidates(excluding window: NSWindow?) -> [TabStripView] {
        let ordered = NSApp.orderedWindows
        return strips.filter { strip in
            guard let stripWindow = strip.window, stripWindow !== window, stripWindow.isVisible, stripWindow.isOnActiveSpace,
                  !strip.isHiddenOrHasHiddenAncestor else { return false }
            return true
        }.sorted { lhs, rhs in
            (ordered.firstIndex { $0 === lhs.window } ?? Int.max) < (ordered.firstIndex { $0 === rhs.window } ?? Int.max)
        }
    }
}

/// The thin track of an overflowing tab strip with "Show scroll bars: Always" (A11Y-G102): a
/// 3-pt rail with a thumb for the visible part of the tabs; decoration only (the ◀ ▶ buttons and
/// the wheel scroll).
@MainActor
final class TabScrollTrackView: NSView {
    /// The track's height.
    static let height: CGFloat = 3
    /// The thumb's share of the track (0…1).
    private(set) var thumbFraction: CGFloat = 1
    /// The thumb's position (0 = start, 1 = end).
    private(set) var thumbPosition: CGFloat = 0
    private var rightToLeft = false

    nonisolated override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// Moves the thumb.
    func setThumb(fraction: CGFloat, position: CGFloat, rightToLeft: Bool) {
        let fraction = min(max(fraction, 0.05), 1)
        let position = min(max(position, 0), 1)
        guard fraction != thumbFraction || position != thumbPosition || rightToLeft != self.rightToLeft else { return }
        thumbFraction = fraction
        thumbPosition = position
        self.rightToLeft = rightToLeft
        needsDisplay = true
    }

    /// The thumb's rectangle in the view.
    var thumbRect: NSRect {
        let width = max(bounds.width * thumbFraction, 12)
        var x = (bounds.width - width) * thumbPosition
        if rightToLeft { x = bounds.width - width - x }
        return NSRect(x: x, y: 0, width: width, height: bounds.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        NSColor.tertiaryLabelColor.setFill()
        NSBezierPath(roundedRect: thumbRect, xRadius: radius, yRadius: radius).fill()
    }
}
