import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The round-2 areas of one browser window (§5.2): the command bar (row 3), the navigation pane
/// (a sidebar split item), the details / preview pane (a trailing inspector split item) and the
/// status bar, with their global visibility settings, the per-window pane widths and the F6
/// stops (PANE-001, PANE-069, PANE-081, PANE-100, CMD-001, D-20).
///
/// - Visibility is global: `ui.commandBar.visible`, `ui.navigationPane.visible`,
///   `ui.rightPane` (+ `view.preview.showWithDetailsPane`), `view.showStatusBar`.
/// - Widths are per window (`WindowModel.navigationPaneWidth`, `rightPaneWidth`); the last
///   width the user drags becomes the default for new windows (`ui.navigationPane.width`,
///   `ui.detailsPane.width`, `ui.previewPane.width`). Commands that step the widths change the
///   window model, which the pane follows.
/// - Hiding a pane that holds keyboard focus moves focus to the content (PANE-001).
@MainActor
public final class WindowPanesController {
    /// The window.
    public let windowModel: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    /// The chrome's own background work (shown by the status bar).
    public let activities = ChromeActivityCenter()
    /// The command bar.
    public let commandBar: CommandBarView
    /// The search scope bar (SRCH-073), shown while a search or tag view is shown.
    public let scopeBar: SearchScopeBarView
    /// The status bar.
    public let statusBar: StatusBarView
    /// The navigation pane.
    public let navigationPane: NavigationPaneViewController
    /// The details / preview pane host.
    public let rightPane: RightPaneViewController
    /// The navigation pane's split item.
    public let navigationItem: NSSplitViewItem
    /// The trailing split item.
    public let rightItem: NSSplitViewItem

    private weak var controller: ExplorerWindowController?
    private var tracker: ObservationTracker?
    private var widthTracker: ObservationTracker?
    private var resizeObserver: (any NSObjectProtocol)?
    private let widthDefaults: Debouncer
    private var appliedNavigationWidth: Double?
    private var appliedRightWidth: Double?
    private var isApplyingWidths = false
    private var hasLaidOut = false

    /// The navigation pane width range (PANE-001).
    public static let navigationPaneWidths: ClosedRange<Double> = 150...480

    init(windowModel: WindowModel, dependencies: ChromeDependencies) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        commandBar = CommandBarView(windowModel: windowModel, dependencies: dependencies)
        scopeBar = SearchScopeBarView(windowModel: windowModel, dependencies: dependencies)
        statusBar = StatusBarView(windowModel: windowModel, dependencies: dependencies, activities: activities)
        navigationPane = NavigationPaneViewController(windowModel: windowModel, dependencies: dependencies, activities: activities)
        rightPane = RightPaneViewController(windowModel: windowModel, dependencies: dependencies, activities: activities)
        navigationItem = NSSplitViewItem(sidebarWithViewController: navigationPane)
        rightItem = NSSplitViewItem(inspectorWithViewController: rightPane)
        widthDefaults = Debouncer(scheduler: windowModel.app.scheduler, delay: 0.3)
    }

    isolated deinit {
        tracker?.invalidate()
        widthTracker?.invalidate()
        widthDefaults.cancel()
        if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
    }

    // MARK: Installation

    /// Installs the areas in a window controller.
    func install(in controller: ExplorerWindowController) {
        self.controller = controller
        let split = controller.bodySplitViewController
        navigationItem.minimumThickness = Self.navigationPaneWidths.lowerBound
        navigationItem.maximumThickness = Self.navigationPaneWidths.upperBound
        navigationItem.canCollapse = true
        navigationItem.isCollapsed = true
        split.insertSplitViewItem(navigationItem, at: 0)
        rightItem.canCollapse = true
        rightItem.isCollapsed = true
        split.addSplitViewItem(rightItem)
        commandBar.onKeyViewsChanged = { [weak self] in self?.updateKeyViews() }
        scopeBar.onKeyViewsChanged = { [weak self] in self?.updateKeyViews() }
        scopeBar.onVisibilityChange = { [weak self] in self?.scopeBarVisibilityChanged(animated: true) }
        scopeBarVisibilityChanged(animated: false)
        registerFocusAreas(in: controller)
        controller.rotorProvider.setHeadings(for: .navigationPane) { [weak self] in
            guard let self, !self.navigationItem.isCollapsed else { return [] }
            return self.navigationPane.headingEntries
        }
        // Only divider drags with the pointer record widths (the split view reports positions the
        // window sets itself too).
        resizeObserver = NotificationCenter.default.addObserver(forName: NSSplitView.didResizeSubviewsNotification, object: split.splitView, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, (split.splitView as? BodySplitView)?.isDraggingDivider == true else { return }
                self.splitViewResized(userDragged: true)
            }
        }
        (split.splitView as? BodySplitView)?.onDividerDragEnded = { [weak self] in self?.recordWidthsFromLayout() }
        tracker = ObservationTracker.track { [weak self] in self?.visibilityChanged() }
        widthTracker = ObservationTracker.track { [weak self] in self?.windowWidthsChanged() }
        windowModel.preview = controller
    }

    /// Stops the panes (the window closes).
    func tearDown() {
        tracker?.invalidate()
        widthTracker?.invalidate()
        navigationPane.setActive(false)
        rightPane.setMode(.none)
    }

    // MARK: Visibility

    /// Applies the global visibility settings (observed).
    func visibilityChanged() {
        guard let controller else { return }
        let settings = app.settings
        let showsCommandBar = settings[AppSettings.Keys.uiCommandBarVisible]
        let showsStatusBar = settings[AppSettings.Keys.viewShowStatusBar]
        let showsNavigation = settings[AppSettings.Keys.uiNavigationPaneVisible]
        let mode = RightPaneMode(settings: settings)
        // The bars follow the app's text size (A11Y-G081).
        let scale = dependencies.textScale?.factor ?? 1
        let scaleChanged = scale != commandBar.textScale || scale != statusBar.textScale
        let scopeBarScaleChanged = TextScale.clamped(scale) != scopeBar.textScale
        commandBar.applyTextScale(scale)
        statusBar.applyTextScale(scale)
        scopeBar.applyTextScale(scale)
        if scopeBarScaleChanged, scopeBar.isShown { controller.setScopeBar(scopeBar, height: scopeBar.preferredHeight, animated: false) }
        if showsCommandBar != (controller.commandBarView === commandBar) || (showsCommandBar && scaleChanged) {
            if !showsCommandBar { moveFocusToContentIfInside(commandBar) }
            controller.setCommandBar(showsCommandBar ? commandBar : nil, height: commandBar.preferredHeight)
        }
        if showsStatusBar != (controller.statusBarView === statusBar) || (showsStatusBar && scaleChanged) {
            if !showsStatusBar { moveFocusToContentIfInside(statusBar) }
            controller.setStatusBar(showsStatusBar ? statusBar : nil, height: statusBar.preferredHeight)
        }
        if showsNavigation == navigationItem.isCollapsed {
            if !showsNavigation { moveFocusToContentIfInside(navigationPane.view) }
            setCollapsed(navigationItem, !showsNavigation)
            navigationPane.setActive(showsNavigation)
            if showsNavigation { applyWidths() }
        } else if showsNavigation, !navigationPane.isPaneActive {
            navigationPane.setActive(true)
        }
        if mode != rightPane.mode {
            if mode == .none { moveFocusToContentIfInside(rightPane.view) }
            let wasCollapsed = rightItem.isCollapsed
            rightPane.setMode(mode)
            let range = mode.widthRange
            rightItem.minimumThickness = CGFloat(range.lowerBound)
            rightItem.maximumThickness = CGFloat(range.upperBound)
            appliedRightWidth = nil
            if (mode == .none) != wasCollapsed { setCollapsed(rightItem, mode == .none) }
            if mode != .none { applyWidths() }
        }
        updateKeyViews()
    }

    /// Shows the scope bar while the active tab shows a search or a tag view (SRCH-073).
    func scopeBarVisibilityChanged(animated: Bool) {
        guard let controller else { return }
        let shows = scopeBar.isShown
        if !shows { moveFocusToContentIfInside(scopeBar) }
        controller.setScopeBar(shows ? scopeBar : nil, height: scopeBar.preferredHeight, animated: animated)
        updateKeyViews()
    }

    private func setCollapsed(_ item: NSSplitViewItem, _ collapsed: Bool) {
        let level = Motion.level(in: dependencies.environment)
        if Motion.animates(Motion.sidebarToggle, level: level), controller?.window?.isVisible == true {
            item.animator().isCollapsed = collapsed
        } else {
            item.isCollapsed = collapsed
        }
    }

    private func moveFocusToContentIfInside(_ view: NSView) {
        guard let window = controller?.window, let responder = window.firstResponder as? NSView,
              responder === view || responder.isDescendant(of: view) else { return }
        controller?.focus(.content)
    }

    // MARK: Widths (PANE-001, PANE-069, PANE-081)

    /// The navigation pane width of the window: its own, else the last width set.
    public var navigationPaneWidth: Double {
        let width = windowModel.navigationPaneWidth ?? app.settings[AppSettings.Keys.uiNavigationPaneWidth]
        return Self.clamped(width, to: Self.navigationPaneWidths)
    }

    /// The trailing pane width of the window for the mode shown.
    public var rightPaneWidth: Double {
        let mode = rightPane.mode
        let width = windowModel.rightPaneWidth ?? app.settings[mode.widthKey]
        return Self.clamped(width, to: mode.widthRange)
    }

    static func clamped(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    private func windowWidthsChanged() {
        _ = windowModel.navigationPaneWidth
        _ = windowModel.rightPaneWidth
        _ = app.settings[AppSettings.Keys.uiNavigationPaneWidth]
        guard !isApplyingWidths else { return }
        applyWidths()
    }

    /// The body was laid out (the split view has its frame).
    func bodyDidLayout() {
        guard !hasLaidOut, (controller?.bodySplitViewController.view.bounds.width ?? 0) > 0 else { return }
        hasLaidOut = true
        applyWidths()
    }

    /// Sets the divider positions to the window's widths.
    func applyWidths() {
        guard let split = controller?.bodySplitViewController, split.view.bounds.width > 0 else { return }
        split.view.layoutSubtreeIfNeeded()
        isApplyingWidths = true
        defer { isApplyingWidths = false }
        let splitView = split.splitView
        if !navigationItem.isCollapsed, let index = split.splitViewItems.firstIndex(of: navigationItem), index < split.splitViewItems.count - 1 {
            let width = navigationPaneWidth
            if appliedNavigationWidth != width || abs(Double(navigationPane.view.frame.width) - width) > 0.5 {
                appliedNavigationWidth = width
                splitView.setPosition(CGFloat(width), ofDividerAt: index)
            }
        }
        if !rightItem.isCollapsed, rightPane.mode != .none, let index = split.splitViewItems.firstIndex(of: rightItem), index > 0 {
            let width = rightPaneWidth
            if appliedRightWidth != width || abs(Double(rightPane.view.frame.width) - width) > 0.5 {
                appliedRightWidth = width
                splitView.setPosition(splitView.bounds.width - CGFloat(width) - splitView.dividerThickness, ofDividerAt: index - 1)
            }
        }
    }

    private func splitViewResized(userDragged: Bool) {
        guard userDragged, !isApplyingWidths else { return }
        recordWidthsFromLayout()
    }

    /// Stores the widths the user dragged: for this window at once, as the default of new
    /// windows after the drag settles.
    func recordWidthsFromLayout() {
        isApplyingWidths = true
        defer { isApplyingWidths = false }
        if !navigationItem.isCollapsed {
            let width = Self.clamped(Double(navigationPane.view.frame.width.rounded()), to: Self.navigationPaneWidths)
            if windowModel.navigationPaneWidth != width { windowModel.navigationPaneWidth = width }
            appliedNavigationWidth = width
        }
        let mode = rightPane.mode
        if !rightItem.isCollapsed, mode != .none {
            let width = Self.clamped(Double(rightPane.view.frame.width.rounded()), to: mode.widthRange)
            if windowModel.rightPaneWidth != width { windowModel.rightPaneWidth = width }
            appliedRightWidth = width
        }
        let navigationWidth = windowModel.navigationPaneWidth
        let rightWidth = windowModel.rightPaneWidth
        let app = app
        widthDefaults.call {
            if let navigationWidth { _ = app.stores.settings.set(navigationWidth, for: AppSettings.Keys.uiNavigationPaneWidth) }
            if let rightWidth, mode != .none { _ = app.stores.settings.set(rightWidth, for: mode.widthKey) }
            app.sessionDidChange()
        }
    }

    // MARK: Focus (D-20, A11Y-G047)

    private func registerFocusAreas(in controller: ExplorerWindowController) {
        controller.registerFocusArea(.commandBar, responder: { [weak self] in self?.commandBar.visibleButtons.first(where: \.isEnabled) },
                                     isVisible: { [weak self, weak controller] in
                                         guard let self, let controller else { return false }
                                         return controller.commandBarView === self.commandBar && !controller.isChromeHiddenInFullScreen
                                     },
                                     focus: { [weak self] in self?.commandBar.focusFirstButton() ?? false })
        controller.registerFocusStop(.scopeBar, responder: { [weak self] in self?.scopeBar.visibleButtons.first(where: \.isEnabled) },
                                     isVisible: { [weak self, weak controller] in
                                         guard let self, let controller else { return false }
                                         return controller.scopeBarView === self.scopeBar && !controller.isChromeHiddenInFullScreen
                                     },
                                     focus: { [weak self] in self?.scopeBar.focusFirstControl() ?? false })
        controller.registerFocusArea(.navigationPane, responder: { [weak self] in self?.navigationPane.view },
                                     isVisible: { [weak self] in self.map { !$0.navigationItem.isCollapsed } ?? false },
                                     focus: { [weak self] in self?.navigationPane.focusTree() ?? false })
        controller.registerFocusArea(.rightPane, responder: { [weak self] in self?.rightPane.view },
                                     isVisible: { [weak self] in self.map { !$0.rightItem.isCollapsed && $0.rightPane.mode != .none } ?? false },
                                     focus: { [weak self] in self?.rightPane.focusContent() ?? false })
        controller.registerFocusArea(.statusBar, responder: { [weak self] in self?.statusBar.viewButtons },
                                     isVisible: { [weak self, weak controller] in
                                         guard let self, let controller else { return false }
                                         return controller.statusBarView === self.statusBar
                                     },
                                     focus: { [weak self] in self?.statusBar.focusFirstControl() ?? false })
    }

    /// Updates the window's key-view loop with the areas' controls (A11Y-G047).
    func updateKeyViews() {
        guard let controller else { return }
        controller.setKeyViews(controller.commandBarView === commandBar ? commandBar.keyViews : [], for: .commandBar)
        controller.setScopeBarKeyViews(controller.scopeBarView === scopeBar ? scopeBar.keyViews : [])
        controller.setKeyViews(navigationItem.isCollapsed ? [] : [navigationPane.outlineView], for: .navigationPane)
        controller.setKeyViews(rightPane.mode == .none ? [] : [rightPane.view], for: .rightPane)
        controller.setKeyViews(controller.statusBarView === statusBar ? statusBar.keyViews : [], for: .statusBar)
    }
}
