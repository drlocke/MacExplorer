import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation

/// The content view of a browser window: flipped, lays out the chrome rows and the body.
@MainActor
final class ChromeRootView: NSView {
    weak var controller: ExplorerWindowController?

    nonisolated override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        controller?.layoutChrome()
    }

    override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
        controller?.accessibilityRotors() ?? []
    }

    /// ⇥ and ⇧⇥ that no view of the window handled (they travel up the responder chain to the
    /// content view) follow the window's ⇥ order (A11Y-G047), whether or not the window is key.
    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.chromeRelevant
        guard event.keyCode == ChromeKeyCode.tab, flags.subtracting(.shift).isEmpty, let window else {
            super.keyDown(with: event)
            return
        }
        let responder = window.firstResponder as? NSView
        if flags.contains(.shift) { window.selectPreviousKeyView(responder) } else { window.selectNextKeyView(responder) }
    }

    /// The window's regions in the visual reading order of §5.2 (A11Y-G001): tab strip,
    /// navigation bar, command bar (and the search scope bar), the banner, the body (navigation
    /// pane, content, details/preview pane) and the status bar. The subviews are stacked for
    /// drawing (the body below the glass chrome), so AppKit's own order would read the body first.
    override func accessibilityChildren() -> [Any]? {
        guard let children = super.accessibilityChildren() else { return nil }
        return controller?.inReadingOrder(children) ?? children
    }
}

/// The view on the glass surface (rows 1–3).
@MainActor
final class ChromeTopView: NSView {
    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// The window chrome of one browser window (§5.2): the `NSWindow` with the Liquid Glass top
/// chrome (tab strip, navigation bar, the command-bar slot), the body split view that hosts the
/// content view controller supplied by the app, the status-bar slot, window titles, placement,
/// full screen, focus cycling and the ``ExplorerModel/ChromeControlling`` contract.
///
/// Extension points for round 2 (the command bar, the navigation pane, the details and preview
/// panes, the status bar): ``setCommandBar(_:height:)``, ``setStatusBar(_:height:)``,
/// ``bodySplitViewController`` (insert the sidebar item before and the right pane item after
/// ``contentItem``), ``registerFocusArea(_:responder:isVisible:focus:)`` for F6, and
/// ``rotorProvider`` for VoiceOver (headings of each area, item elements).
@MainActor
public final class ExplorerWindowController: NSWindowController, NSWindowDelegate, ChromeControlling, PreviewControlling {
    /// The window's model.
    public let windowModel: WindowModel
    /// The app model.
    public let app: AppModel
    /// The injected dependencies.
    public let dependencies: ChromeDependencies
    /// The tab strip (row 1).
    public let tabStrip: TabStripView
    /// The navigation bar (row 2; row 1 while the tab bar is hidden).
    public let navigationBar: NavigationBarView
    /// The body: round 2 adds the navigation pane before and the right pane after the content item.
    public let bodySplitViewController = NSSplitViewController()
    /// The body's content item. It never leaves the split view: its controller hosts the shown
    /// content controller (``currentContentViewController``) as its only child, so a tab switch
    /// swaps one subview and the split view, the navigation pane and the details/preview pane
    /// keep their layout (TABS-G16).
    public let contentItem: NSSplitViewItem
    /// The controller of ``contentItem`` that hosts the shown content.
    let contentHost: ContentHostViewController
    /// Per-tab content: when set, the active tab's view controller replaces the content item's
    /// controller on every tab switch (VIEWS-G283 keeps the per-tab browser views).
    public var contentProvider: ((TabModel) -> NSViewController?)? {
        didSet { updateContentForActiveTab() }
    }
    /// The window's four VoiceOver rotors (Headings, Selected Items, Cut Items, Tabs; A11Y-G009).
    /// Areas register their headings and the app the item elements there.
    public let rotorProvider: WindowRotorProvider
    /// Further VoiceOver rotors after the four standard ones (none by default; A11Y-G009 asks
    /// for exactly four, so areas extend ``rotorProvider`` instead).
    public var additionalRotors: [NSAccessibilityCustomRotor] = []
    /// The command bar, the navigation pane, the details / preview pane and the status bar.
    public let panes: WindowPanesController

    let rootView = ChromeRootView()
    let chromeSurface: GlassSurfaceView
    let chromeContent = ChromeTopView()
    let chromeSeparator = NSBox()
    private(set) var commandBarView: NSView?
    private(set) var commandBarHeight: CGFloat = 0
    private(set) var statusBarView: NSView?
    private(set) var statusBarHeight: CGFloat = 0
    private(set) var scopeBarView: NSView?
    private(set) var scopeBarHeight: CGFloat = 0
    /// Whether the last show or hide of the scope bar slid (off with Reduce Motion; tests).
    private(set) var lastScopeBarTransitionAnimated = false
    private var scopeBarKeyViews: [NSView] = []
    /// The active tab's banner (NAV-084, NAV-152), floating at the top of the content area.
    let bannerView: NavigationBannerView
    let placement: WindowPlacementController
    let commands: ChromeCommands
    private var tracker: ObservationTracker?
    private var environmentTracker: ObservationTracker?
    private var textScaleTracker: ObservationTracker?
    private(set) var layout: WindowChromeLayout?
    private var focusAreas: [FocusStop: (responder: () -> NSResponder?, isVisible: () -> Bool, focus: (() -> Bool)?)] = [:]
    private var fullScreenTrackingArea: NSTrackingArea?
    /// The folders shown in the content area, leading side first.
    private var shownContentTabIDs: [UUID] = []
    /// The two sides of a tab with two folders (TAB-083), built when first needed.
    private(set) lazy var splitContent = SplitContentViewController(windowModel: windowModel, dependencies: dependencies)
    /// Find Command or Folder… (PAL-001), built when first needed.
    private(set) var commandFinder: CommandFinderPanelController?
    /// The active tab the key-view loop was last chained for.
    private var keyLoopTabID: UUID?
    private var snapshotView: NSImageView?

    /// Whether the window is in full screen.
    public private(set) var isFullScreen = false
    /// Whether rows 1–3 are hidden in full screen (`general.windows.alwaysShowToolbarInFullScreen`
    /// off and the pointer away from the top edge, TAB-055).
    public private(set) var isChromeHiddenInFullScreen = false

    // MARK: Registry

    private final class WeakController {
        weak var controller: ExplorerWindowController?
        init(_ controller: ExplorerWindowController) { self.controller = controller }
    }

    private static var registry: [UUID: WeakController] = [:]

    /// The controller of a window model (tab drags find the window of a torn-out tab).
    public static func controller(for windowModel: WindowModel) -> ExplorerWindowController? {
        registry[windowModel.id]?.controller
    }

    /// Every live controller.
    public static var controllers: [ExplorerWindowController] {
        registry = registry.filter { $0.value.controller != nil }
        return registry.values.compactMap(\.controller)
    }

    /// The frames a new window of `app` cascades from (TAB-053): every other window of the app
    /// except a hidden spare window, which is never on screen (VIEWS-G221).
    static func cascadeFrames(excluding controller: ExplorerWindowController?, app: AppModel) -> [NSRect] {
        controllers.filter { $0 !== controller && $0.app === app && !$0.windowModel.isSpare }.compactMap { $0.window?.frame }
    }

    // MARK: Creation

    /// The chrome of a window model with the app's content view controller.
    ///
    /// - Parameters:
    ///   - windowModel: the window.
    ///   - dependencies: icons, screens, menus and the other injected services.
    ///   - contentViewController: the browser view controller (the content area).
    ///   - isRestored: the window comes from the session (its own placement record) rather than
    ///     being new (the new-window placement of the target display, TAB-053).
    public init(windowModel: WindowModel, dependencies: ChromeDependencies, contentViewController: NSViewController? = nil, isRestored: Bool = false) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        tabStrip = TabStripView(windowModel: windowModel, dependencies: dependencies)
        navigationBar = NavigationBarView(windowModel: windowModel, dependencies: dependencies)
        chromeSurface = GlassSurfaceView(material: .chrome, environment: dependencies.environment)
        bannerView = NavigationBannerView(environment: dependencies.environment)
        contentHost = ContentHostViewController(content: contentViewController ?? EmptyContentViewController())
        contentItem = NSSplitViewItem(viewController: contentHost)
        contentItem.minimumThickness = Self.contentMinimumWidth
        placement = WindowPlacementController(windowModel: windowModel, screens: dependencies.screens)
        commands = ChromeCommands(app: windowModel.app, window: windowModel)
        panes = WindowPanesController(windowModel: windowModel, dependencies: dependencies)
        rotorProvider = WindowRotorProvider(windowModel: windowModel)
        let window = ExplorerWindow(contentRect: NSRect(x: 0, y: 0, width: WindowPlacer.defaultSize.width, height: WindowPlacer.defaultSize.height))
        super.init(window: window)
        Self.registry[windowModel.id] = WeakController(self)
        window.delegate = self
        window.minSize = WindowPlacementController.minimumSize
        window.screenProvider = dependencies.screens
        window.onNavigationGesture = { [weak self] forward in
            self?.commands.start(forward ? .goForward : .goBack, surface: .navigationBar)
        }
        window.tabNavigator = { [weak self] forward, responder in self?.moveTabFocus(forward: forward, from: responder) ?? false }
        window.onMouseDown = { [weak self] point in self?.activateSide(at: point) }
        window.onFocusEntered = { [weak self] view in self?.activateSide(containing: view) }
        window.tabInterceptor = { [weak self] event in self?.interceptsTab(event) ?? false }
        placement.attach(window)
        buildViews(in: window)
        rotorProvider.tabElement = { [weak self] tabID in self?.tabStrip.view(for: tabID) }
        rotorProvider.fallbackElement = { [weak self] in self?.currentContentViewController.view }
        panes.install(in: self)
        windowModel.chrome = self
        // A hidden spare window (VIEWS-G221) is never on screen: it does not push a new window
        // down the cascade.
        let existing = Self.cascadeFrames(excluding: self, app: app)
        let keyFrame = NSApp?.keyWindow.flatMap { $0 is ExplorerWindow ? $0.frame : nil }
        let initial = placement.placement(isRestored: isRestored, keyWindowFrame: keyFrame, existingFrames: existing)
        placement.apply(initial)
        pendingPlacementState = (initial.isZoomed, initial.isFullScreen, initial.isMiniaturized)
        tracker = ObservationTracker.track { [weak self] in self?.modelChanged() }
        environmentTracker = ObservationTracker.track { [weak self] in self?.environmentChanged() }
        textScaleTracker = ObservationTracker.track { [weak self] in self?.textScaleChanged() }
        updateContentForActiveTab()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        tracker?.invalidate()
        environmentTracker?.invalidate()
        textScaleTracker?.invalidate()
        placement.cancel()
    }

    /// The zoom, full-screen and minimized state of the placement, applied when the window is
    /// first shown (TABS-G7).
    private var pendingPlacementState: (isZoomed: Bool, isFullScreen: Bool, isMiniaturized: Bool)?

    /// Shows the window and applies the zoomed, full-screen or minimized state of its placement.
    public override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        updateKeyViewLoop()
        guard let state = pendingPlacementState, let window else { return }
        pendingPlacementState = nil
        if state.isZoomed, !window.isZoomed { window.zoom(nil) }
        if state.isFullScreen, !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        if state.isMiniaturized { window.miniaturize(nil) }
    }

    /// The browser window.
    public var explorerWindow: ExplorerWindow? { window as? ExplorerWindow }

    // MARK: Display changes (TABS-G4)

    /// The display configuration changed (a display was added or removed, resolution or
    /// arrangement changed; the app's placement coordinator calls it for every browser window):
    /// a tab drag in progress ends at its last valid position, its floating window clamped onto
    /// a current screen, and frozen tab widths (TAB-007) are recomputed even without a resize.
    public func displayConfigurationChanged() {
        tabStrip.dragController.endForDisplayChange()
        tabStrip.resetFrozenTabWidths()
    }

    // MARK: Spare window (VIEWS-G221)

    /// Builds the chrome, the split view and the content (Details) and lays them out and draws
    /// them without ordering the window front, so a later ⌘N shows a ready window. The spare
    /// window is not restorable and not in the Window menu until it is revealed; its alpha stays
    /// 1 (it is simply never on screen).
    public func prepareHidden() {
        guard let window else { return }
        window.isRestorable = false
        window.isExcludedFromWindowsMenu = true
        window.contentView?.layoutSubtreeIfNeeded()
        layoutChrome()
        panes.visibilityChanged()
        bodySplitViewController.view.layoutSubtreeIfNeeded()
        window.contentView?.displayIfNeeded()
        updateKeyViewLoop()
    }

    /// Shows a prepared spare window at `frame` (not recorded as a user move), puts it into the
    /// Window menu, makes it key and restorable.
    public func revealSpare(frame: NSRect) {
        guard let window else { return }
        placement.applyFrame(frame)
        window.isExcludedFromWindowsMenu = false
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        window.isRestorable = true
    }

    private func buildViews(in window: NSWindow) {
        rootView.controller = self
        rootView.wantsLayer = true
        window.contentView = rootView
        bodySplitViewController.splitView = BodySplitView()
        let splitView = bodySplitViewController.splitView
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        bodySplitViewController.addSplitViewItem(contentItem)
        rootView.addSubview(bodySplitViewController.view)
        chromeSurface.contentView = chromeContent
        rootView.addSubview(chromeSurface)
        chromeContent.addSubview(tabStrip)
        chromeContent.addSubview(navigationBar)
        chromeSeparator.boxType = .separator
        rootView.addSubview(chromeSeparator)
        rootView.addSubview(bannerView, positioned: .above, relativeTo: bodySplitViewController.view)
        bannerView.onClose = { [weak self] in self?.windowModel.activeTab?.dismissBanner() }
        // A banner's buttons (TAB-072 Reopen Windows / Ignore) run the tab's banner handler.
        bannerView.onAction = { [weak self] id in
            guard let tab = self?.windowModel.activeTab else { return }
            Task { await tab.performBannerAction(id) }
        }
        // The banner is centred over the content item, which moves when a pane is resized.
        (splitView as? BodySplitView)?.onLayout = { [weak self] in self?.layoutBanner() }
        rootView.setAccessibilityIdentifier("browserWindow")
        registerStandardFocusAreas()
    }

    // MARK: Model

    private func modelChanged() {
        let title = windowModel.title
        let representedURL = windowModel.representedURL
        let showsTabBar = windowModel.showsTabBar
        let activeTabID = windowModel.activeTabID
        // Only real changes reach the window: each one makes AppKit update the title bar, the
        // proxy icon and the Window menu.
        if window?.title != title {
            window?.title = title
            window?.setAccessibilityTitle(title)
        }
        if window?.representedURL != representedURL { window?.representedURL = representedURL }
        updateContentForActiveTab()
        updateBanner(windowModel.activeTab)
        // The ⇥ loop starts at the active tab.
        if activeTabID != keyLoopTabID {
            keyLoopTabID = activeTabID
            updateKeyViewLoop()
        }
        // The rows change only with the tab bar (a tab switch keeps them: the hosted content and
        // the banner place themselves, TABS-G16).
        if layout.map({ ($0.tabStrip != nil) != showsTabBar }) ?? true { rootView.needsLayout = true }
    }

    // MARK: Banner (NAV-084, NAV-152)

    /// Shows the active tab's banner with its buttons; a new one is announced to VoiceOver.
    private func updateBanner(_ tab: TabModel?) {
        let banner = tab?.banner
        let isNew = banner != nil && banner?.id != bannerView.content?.id
        bannerView.environment = dependencies.environment
        bannerView.show(banner.map { banner in
            NavigationBannerView.Content(banner, actions: banner.actions.map { .init(id: $0.id, title: $0.title, isDefault: $0.isDefault) })
        })
        guard isNew, let banner else { return }
        layoutBanner()
        app.announcements.announce(banner.text, category: .navigation, key: "banner", priority: .medium, scope: .window(windowModel.id))
    }

    /// Places the banner at the top of the content area, centred over the content item.
    func layoutBanner() {
        guard let layout, !bannerView.isHidden || bannerView.content != nil else { return }
        let contentView = activeContentView
        var area = layout.body
        if contentView.superview != nil, !contentView.frame.isEmpty {
            let frame = rootView.convert(contentView.bounds, from: contentView)
            area = CGRect(x: frame.minX, y: layout.body.minY, width: frame.width, height: layout.body.height)
        }
        let size = bannerView.preferredSize(forAreaWidth: area.width)
        bannerView.frame = CGRect(x: (area.midX - size.width / 2).rounded(), y: area.minY + NavigationBannerView.topMargin, width: size.width, height: size.height)
    }

    private func environmentChanged() {
        chromeSurface.environment = dependencies.environment
        rootView.needsLayout = true
    }

    // MARK: Text size (A11Y-G081)

    /// The app's text scale (1 without one).
    var textScaleFactor: Double { TextScale.clamped(dependencies.textScale?.factor ?? 1) }

    /// The app's text size changed: the tab strip and the navigation bar take the scaled fonts
    /// and heights and the rows are laid out again at once, without a restart (A11Y-G081,
    /// A11Y-G083). The command and status bars follow through the panes.
    func textScaleChanged() {
        let scale = textScaleFactor
        tabStrip.applyTextScale(scale)
        navigationBar.applyTextScale(scale)
        bannerView.applyTextScale(scale)
        rootView.needsLayout = true
    }

    private func updateContentForActiveTab() {
        guard let contentProvider, let tab = windowModel.activeStripTab else { return }
        let sides = tab.sides
        guard sides.map(\.id) != shownContentTabIDs else { return }
        let contents = sides.compactMap { side in contentProvider(side).map { (tab: side, controller: $0) } }
        guard contents.count == sides.count, let first = contents.first else { return }
        shownContentTabIDs = sides.map(\.id)
        if contents.count == 1 {
            if contentHost.content === splitContent { splitContent.clear() }
            setContentViewController(first.controller)
        } else {
            splitContent.show(contents)
            setContentViewController(splitContent)
            updateKeyViewLoop()
        }
    }

    /// Shows the active tab's content again (the app calls it after closed tabs left the strip).
    public func refreshContent() {
        shownContentTabIDs = []
        updateContentForActiveTab()
    }

    /// Whether a browser view controller is on screen in this window, alone or as one side.
    public func showsContent(_ controller: NSViewController) -> Bool {
        contentHost.content === controller || (contentHost.content === splitContent && splitContent.shows(controller))
    }

    // MARK: Two folders (TAB-083)

    /// The views of the content area in reading order: one, or both sides.
    var contentViews: [NSView] {
        guard contentHost.content is SplitContentViewController else { return [currentContentViewController.view] }
        return splitContent.sides.compactMap { $0.controller?.view }
    }

    /// The view of the active folder.
    private var activeContentView: NSView {
        guard contentHost.content is SplitContentViewController else { return currentContentViewController.view }
        return splitContent.sides.first { $0.tab === windowModel.activeTab }?.contentView ?? currentContentViewController.view
    }

    /// A press anywhere in a side makes it the active one, before the view under the pointer
    /// gets the event: commands and menus then act on the folder that was clicked.
    private func activateSide(at point: NSPoint) {
        guard contentHost.content is SplitContentViewController else { return }
        // The divider belongs to neither side; a view above the content (a banner) hides it.
        guard let hit = rootView.hitTest(rootView.convert(point, from: nil)), let side = splitContent.side(containing: hit) else { return }
        windowModel.focusSide(side.tab)
    }

    private func activateSide(containing view: NSView) {
        guard contentHost.content is SplitContentViewController, let side = splitContent.side(containing: view) else { return }
        windowModel.focusSide(side.tab)
    }

    /// The content view controller shown in the body (the app's browser view controller of the
    /// active tab; a placeholder until the app supplies one).
    public var currentContentViewController: NSViewController { contentHost.content }

    /// A split item that names the shown content controller (its `viewController`). It is not
    /// part of the split view: the body keeps ``contentItem`` and swaps only its content.
    @available(*, deprecated, renamed: "currentContentViewController", message: "the body keeps one content item; use currentContentViewController")
    public var currentContentItem: NSSplitViewItem {
        if let item = contentDescriptor, item.viewController === contentHost.content { return item }
        let item = NSSplitViewItem(viewController: contentHost.content)
        item.minimumThickness = Self.contentMinimumWidth
        contentDescriptor = item
        return item
    }

    private var contentDescriptor: NSSplitViewItem?

    /// Replaces the content view controller (the app's browser view controller) in place: the
    /// stable ``contentItem`` swaps its hosted view; a controller that another window shows moves
    /// here (AppKit removes it from its old parent first).
    public func setContentViewController(_ controller: NSViewController) {
        guard contentHost.content !== controller else { return }
        contentHost.show(controller)
        contentDescriptor = nil
        if let window, let initial = window.initialFirstResponder, initial.window !== window { window.initialFirstResponder = controller.view }
        updateKeyViewLoop()
    }

    /// The narrowest the content area gets: the navigation pane and the details or preview pane
    /// give way first (down to their own minimums), so a small window with both panes still
    /// shows the items (window minimum 560 = 150 + 160 + 220 + dividers and slack).
    public static let contentMinimumWidth: CGFloat = 160

    // MARK: Slots (round 2)

    /// Places the command bar (row 3) on the glass chrome; `nil` removes it. Passing the bar
    /// shown already only changes its height (text size changes keep its focus).
    public func setCommandBar(_ view: NSView?, height: CGFloat) {
        if view == nil || view !== commandBarView {
            commandBarView?.removeFromSuperview()
            if let view { chromeContent.addSubview(view) }
        }
        commandBarView = view
        commandBarHeight = view == nil ? 0 : height
        rootView.needsLayout = true
    }

    /// Shows the search scope bar below the command bar (SRCH-073) or removes it (`nil`); it
    /// slides in and out unless motion is reduced.
    public func setScopeBar(_ view: NSView?, height: CGFloat, animated: Bool) {
        let newHeight = view == nil ? 0 : height
        guard view !== scopeBarView || newHeight != scopeBarHeight else { return }
        let level = Motion.level(in: dependencies.environment)
        let animates = animated && Motion.animates(SearchScopeBarView.slide, level: level) && window?.isVisible == true
        lastScopeBarTransitionAnimated = animates
        if let view, view !== scopeBarView {
            scopeBarView?.removeFromSuperview()
            chromeContent.addSubview(view)
        }
        let removed = view == nil ? scopeBarView : nil
        scopeBarView = view
        scopeBarHeight = newHeight
        guard animates else {
            removed?.removeFromSuperview()
            rootView.needsLayout = true
            return
        }
        Motion.animate(SearchScopeBarView.slide, level: level) { _ in
            let layout = WindowChromeLayout.compute(self.layoutInput())
            self.chromeSurface.animator().frame = layout.chrome
            self.bodySplitViewController.view.animator().frame = layout.body
            removed?.animator().alphaValue = 0
        } completion: { [weak self] in
            removed?.removeFromSuperview()
            removed?.alphaValue = 1
            self?.rootView.needsLayout = true
        }
    }

    /// The key views of the scope bar (after the command bar's).
    func setScopeBarKeyViews(_ views: [NSView]) {
        scopeBarKeyViews = views
        updateKeyViewLoop()
    }

    /// Registers an F6 stop of the chrome's own (the search scope bar).
    func registerFocusStop(_ stop: FocusStop, responder: @escaping () -> NSResponder?, isVisible: @escaping () -> Bool, focus: (() -> Bool)? = nil) {
        focusAreas[stop] = (responder, isVisible, focus)
    }

    /// Places the status bar below the body; `nil` removes it. Passing the bar shown already
    /// only changes its height.
    public func setStatusBar(_ view: NSView?, height: CGFloat) {
        if view == nil || view !== statusBarView {
            statusBarView?.removeFromSuperview()
            if let view { rootView.addSubview(view) }
        }
        statusBarView = view
        statusBarHeight = view == nil ? 0 : height
        rootView.needsLayout = true
    }

    /// Registers a focus area for F6 cycling (the panes and bars): the view that takes focus (and
    /// contains the area's first responder), whether the area is visible now, and optionally the
    /// action that focuses it (for areas that choose their control, such as the command bar).
    public func registerFocusArea(_ area: ChromeArea, responder: @escaping () -> NSResponder?, isVisible: @escaping () -> Bool,
                                  focus: (() -> Bool)? = nil) {
        focusAreas[FocusStop(area: area)] = (responder, isVisible, focus)
    }

    private func registerStandardFocusAreas() {
        focusAreas[.tabStrip] = ({ [weak self] in self?.tabStrip.windowModel.activeTabID.flatMap { self?.tabStrip.view(for: $0) } },
                                 { [weak self] in !(self?.tabStrip.isHidden ?? true) }, nil)
        focusAreas[.addressBar] = ({ [weak self] in self?.navigationBar.addressBar.field }, { true }, nil)
        focusAreas[.searchField] = ({ [weak self] in self?.navigationBar.search.field }, { true }, nil)
        focusAreas[.content] = ({ nil }, { [weak self] in self?.windowModel.activeTab != nil }, nil)
    }

    // MARK: Layout

    /// The input of the chrome layout now.
    func layoutInput() -> WindowChromeLayout.Input {
        let window = explorerWindow
        return WindowChromeLayout.Input(
            size: rootView.bounds.size, titleBarHeight: isFullScreen ? 38 : (window?.titleBarHeight ?? 40),
            trafficLights: isFullScreen ? nil : window?.trafficLightExtent, showsTabBar: windowModel.showsTabBar, isFullScreen: isFullScreen,
            chromeHidden: isChromeHiddenInFullScreen, navigationBarHeight: NavigationBarView.height(forTextScale: textScaleFactor),
            tabHeight: TabStripView.tabHeight(forTextScale: textScaleFactor), commandBarHeight: commandBarHeight, scopeBarHeight: scopeBarHeight, statusBarHeight: statusBarHeight,
            isRightToLeft: rootView.userInterfaceLayoutDirection == .rightToLeft
        )
    }

    /// Lays out rows, body and slots.
    func layoutChrome() {
        let layout = WindowChromeLayout.compute(layoutInput())
        self.layout = layout
        // Unchanged frames are left alone: setting them again would relayout and redraw rows on
        // every pass.
        chromeSurface.setFrameIfChanged(layout.chrome)
        let chromeOrigin = layout.chrome.origin
        func local(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: -chromeOrigin.x, dy: -chromeOrigin.y) }
        if let strip = layout.tabStrip {
            tabStrip.isHidden = false
            tabStrip.setFrameIfChanged(local(strip))
            if tabStrip.leadingInset != layout.titleRowLeadingInset { tabStrip.leadingInset = layout.titleRowLeadingInset }
        } else {
            tabStrip.isHidden = true
        }
        navigationBar.setFrameIfChanged(local(layout.navigationBar))
        navigationBar.isInTitleBarRow = layout.navigationBarInTitleRow
        navigationBar.leadingInset = layout.navigationBarInTitleRow ? layout.titleRowLeadingInset : NavigationBarView.gap
        commandBarView?.setFrameIfChanged(local(layout.commandBar))
        scopeBarView?.setFrameIfChanged(local(layout.scopeBar))
        chromeSeparator.setFrameIfChanged(CGRect(x: 0, y: layout.chrome.maxY, width: layout.chrome.width, height: 1))
        chromeSeparator.isHidden = isChromeHiddenInFullScreen
        bodySplitViewController.view.setFrameIfChanged(layout.body)
        statusBarView?.setFrameIfChanged(layout.statusBar)
        snapshotView?.setFrameIfChanged(layout.body)
        layoutBanner()
        panes.bodyDidLayout()
        updateKeyViewLoop()
    }

    // MARK: Key-view loop (A11Y-G047, NAV-092)

    /// Extra key views of round-2 areas, in area order (command bar, navigation pane, right pane,
    /// status bar), inserted by ``setKeyViews(_:for:)``.
    private var areaKeyViews: [ChromeArea: [NSView]] = [:]

    /// Sets the key views of an area (round 2: the command bar buttons, the navigation pane's
    /// outline, the details pane controls, the status bar buttons).
    public func setKeyViews(_ views: [NSView], for area: ChromeArea) {
        areaKeyViews[area] = views
        updateKeyViewLoop()
    }

    /// The key-view order: the active tab, the navigation buttons, the address field, the search
    /// field, the command bar, the navigation pane, the content, the right pane, the status bar.
    /// With Keyboard navigation off AppKit skips the controls that do not take focus then.
    var keyViewOrder: [NSView] {
        var views: [NSView] = []
        if !tabStrip.isHidden, let active = windowModel.activeTabID.flatMap(tabStrip.view(for:)) {
            views.append(active)
            views.append(tabStrip.newTabButton)
        }
        views += navigationBar.keyViews()
        views += areaKeyViews[.commandBar] ?? []
        views += scopeBarKeyViews
        views += areaKeyViews[.navigationPane] ?? []
        views += contentViews
        views += areaKeyViews[.rightPane] ?? []
        views += areaKeyViews[.statusBar] ?? []
        return views
    }

    /// Chains the key views explicitly (`autorecalculatesKeyViewLoop` is off).
    func updateKeyViewLoop() {
        guard let window else { return }
        window.autorecalculatesKeyViewLoop = false
        let views = keyViewOrder
        guard let first = views.first else { return }
        for (index, view) in views.enumerated() {
            view.nextKeyView = index + 1 < views.count ? views[index + 1] : first
        }
        if window.initialFirstResponder == nil { window.initialFirstResponder = contentViews.first }
    }

    // MARK: ⇥ order (A11Y-G047, A11Y-G133)

    /// One ⇥ stop of the window.
    struct TabStop {
        /// A name for diagnostics and tests ("tab", "back", "addressBar", "commandBar" …).
        let name: String
        /// Whether the stop is part of the loop with Keyboard navigation off (the address edit
        /// field, the search field, the navigation pane and the content view).
        let withoutKeyboardNavigation: Bool
        /// Whether a view belongs to the stop.
        let contains: (NSView) -> Bool
        /// Focuses the stop; `false` when it cannot take focus now (hidden, disabled).
        let focus: () -> Bool
    }

    /// The ⇥ stops in the A11Y-G047 order: 1 the active tab, then `+`; 2 Back, Forward, Up,
    /// Refresh; 3 the address bar; 4 the search field; 5 the command bar (one stop, ←/→ between
    /// its buttons) and the search scope bar; 6 the navigation pane; 7 the content view; 8 the
    /// details/preview pane; 9 the status bar's controls. With Keyboard navigation off only the
    /// address edit field, the search field, the navigation pane and the content view are stops
    /// (``TabStop/withoutKeyboardNavigation``).
    var tabStops: [TabStop] {
        func focusView(_ view: NSView?) -> Bool {
            guard let view, !view.isHiddenOrHasHiddenAncestor, let window else { return false }
            return window.makeFirstResponder(view) && window.firstResponder === view
        }
        func area(_ stop: FocusStop) -> Bool { focusAreas[stop]?.isVisible() ?? false }
        func focusArea(_ stop: FocusStop) -> Bool {
            guard area(stop) else { return false }
            focus(stop: stop)
            return currentFocusStop == stop
        }
        var stops: [TabStop] = []
        let strip = tabStrip
        stops.append(TabStop(name: "tab", withoutKeyboardNavigation: false,
                             contains: { [weak strip] view in
                                 guard let strip else { return false }
                                 return view.isDescendant(of: strip) && !view.isDescendant(of: strip.newTabButton)
                             },
                             focus: { [weak self] in
                                 guard let self, !self.tabStrip.isHidden, self.tabStrip.window != nil else { return false }
                                 return self.tabStrip.focusActiveTab()
                             }))
        let newTab = tabStrip.newTabButton
        stops.append(TabStop(name: "newTab", withoutKeyboardNavigation: false, contains: { [weak newTab] view in newTab.map { view.isDescendant(of: $0) } ?? false },
                             focus: { [weak self] in
                                 guard let self, !self.tabStrip.isHidden else { return false }
                                 return focusView(self.tabStrip.newTabButton)
                             }))
        for button in navigationBar.buttons.buttons {
            stops.append(TabStop(name: button.kind.rawValue, withoutKeyboardNavigation: false,
                                 contains: { [weak button] view in button.map { view.isDescendant(of: $0) } ?? false },
                                 focus: { [weak button] in
                                     guard let button, button.isEnabled else { return false }
                                     return focusView(button)
                                 }))
        }
        let addressBar = navigationBar.addressBar
        stops.append(TabStop(name: "addressBar", withoutKeyboardNavigation: true,
                             contains: { [weak addressBar] view in addressBar.map { view.isDescendant(of: $0) } ?? false },
                             focus: { [weak self] in
                                 guard let self else { return false }
                                 self.showChromeTemporarily()
                                 _ = self.navigationBar.addressBar.focus(preferEditing: false)
                                 return self.navigationBar.addressBar.hasKeyboardFocus
                             }))
        let search = navigationBar.search
        stops.append(TabStop(name: "naturalLanguage", withoutKeyboardNavigation: false,
                             contains: { [weak search] view in search.map { view.isDescendant(of: $0.naturalLanguageButton) } ?? false },
                             focus: { [weak search] in
                                 guard let search, search.showsNaturalLanguageButton else { return false }
                                 return focusView(search.naturalLanguageButton)
                             }))
        stops.append(TabStop(name: "searchField", withoutKeyboardNavigation: true,
                             contains: { [weak search] view in search.map { view === $0.field || view.isDescendant(of: $0.field) } ?? false },
                             focus: { [weak self] in
                                 guard let self else { return false }
                                 self.showChromeTemporarily()
                                 self.navigationBar.search.focus()
                                 return self.currentFocusStop == .searchField
                             }))
        let regions: [(String, FocusStop, Bool, () -> NSView?)] = [
            ("commandBar", .commandBar, false, { [weak self] in self?.commandBarView }),
            ("scopeBar", .scopeBar, false, { [weak self] in self?.scopeBarView }),
            ("navigationPane", .navigationPane, true, { [weak self] in self?.focusAreas[.navigationPane]?.responder() as? NSView }),
            (Self.contentStopName, .content, true, { [weak self] in self?.currentContentViewController.view }),
            ("rightPane", .rightPane, false, { [weak self] in self?.focusAreas[.rightPane]?.responder() as? NSView }),
        ]
        for (name, stop, withoutKeyboardNavigation, container) in regions {
            stops.append(TabStop(name: name, withoutKeyboardNavigation: withoutKeyboardNavigation,
                                 contains: { view in container().map { view === $0 || view.isDescendant(of: $0) } ?? false },
                                 focus: { focusArea(stop) }))
        }
        if let statusBar = statusBarView as? StatusBarView, area(.statusBar) {
            for control in statusBar.keyViews {
                stops.append(TabStop(name: "statusBar." + (control.accessibilityIdentifier().split(separator: ".").last.map(String.init) ?? "control"),
                                     withoutKeyboardNavigation: false,
                                     contains: { [weak control] view in control.map { view.isDescendant(of: $0) } ?? false },
                                     focus: { [weak control] in
                                         guard let control, control.canBecomeKeyView else { return false }
                                         return focusView(control)
                                     }))
            }
        }
        return stops
    }

    /// The view a responder stands for: the client of a field editor, else the view itself.
    private static func focusedView(of responder: NSResponder?) -> NSView? {
        if let editor = responder as? NSTextView, editor.isFieldEditor, let client = editor.delegate as? NSView { return client }
        return responder as? NSView
    }

    /// ⇥ (`forward`) or ⇧⇥ from a responder: focuses the next stop of the current mode that takes
    /// focus, wrapping around; hidden and disabled stops are skipped, so the loop never traps
    /// (A11Y-G133). A responder outside every stop (the window itself) starts at either end.
    /// With Keyboard navigation on, the content view's own key views (the bars' buttons, the
    /// Details column headers, the item list) are visited in their order before ⇥ leaves the
    /// content area, and ⇥ enters it at the first of them, ⇧⇥ at the last
    /// (``contentKeyViews``; help rows K13 and K15). Returns whether the key was handled
    /// (always, while the window has stops).
    @discardableResult
    func moveTabFocus(forward: Bool, from responder: NSResponder?) -> Bool {
        let stops = tabStops
        guard !stops.isEmpty else { return false }
        let keyboardNavigation = ChromeFocus.tabReachesControls(dependencies.environment)
        let view = Self.focusedView(of: responder ?? window?.firstResponder)
        let position = view.flatMap { view in stops.firstIndex { $0.contains(view) } }
        if keyboardNavigation, let view, let position, stops[position].name == Self.contentStopName,
           moveWithinContent(forward: forward, from: view) {
            return true
        }
        let count = stops.count
        let start = position ?? (forward ? count - 1 : 0)
        for step in 1...count {
            let index = ((start + (forward ? step : -step)) % count + count) % count
            if index == position { break }
            let stop = stops[index]
            guard keyboardNavigation || stop.withoutKeyboardNavigation else { continue }
            if keyboardNavigation, stop.name == Self.contentStopName, let entered = enterContent(forward: forward) {
                if entered { return true }
                continue
            }
            if stop.focus() { return true }
        }
        return true
    }

    /// The name of the content view's ⇥ stop.
    static let contentStopName = "content"

    // MARK: The content area's own key views (A11Y-G047, A11Y-G133)

    /// The content view's own key views in ⇥ order: the chain that starts at the content view's
    /// `nextKeyView` and runs through its descendants (the browser view links its bars' buttons,
    /// the empty state's buttons, the Details column headers and the item list there and hands
    /// the chain back to the next area). Hidden views and disabled controls are left out. A
    /// content view without such a chain has none: it is one stop. Two folders are two chains, the
    /// leading side first.
    var contentKeyViews: [NSView] {
        let contents = contentViews
        guard contents.count > 1 else { return contents.first.map(keyViews(inContent:)) ?? [] }
        return contents.flatMap { content in
            let chain = keyViews(inContent: content)
            return chain.isEmpty ? [content] : chain
        }
    }

    private func keyViews(inContent content: NSView) -> [NSView] {
        var views: [NSView] = []
        var seen: Set<ObjectIdentifier> = [ObjectIdentifier(content)]
        var next = content.nextKeyView
        while let view = next, view.isDescendant(of: content), seen.insert(ObjectIdentifier(view)).inserted, seen.count <= Self.contentKeyViewLimit {
            let isDisabled = (view as? NSControl).map { !$0.isEnabled } ?? false
            if !view.isHiddenOrHasHiddenAncestor, !isDisabled { views.append(view) }
            next = view.nextKeyView
        }
        return views
    }

    /// The longest content chain followed (a broken chain never loops).
    private static let contentKeyViewLimit = 64

    /// ⇥ or ⇧⇥ inside the content area: the next (previous) of its own key views that takes
    /// the focus; `false` when the focus leaves the content area (or it has one stop only).
    private func moveWithinContent(forward: Bool, from view: NSView) -> Bool {
        let inner = contentKeyViews
        guard inner.count > 1, let index = inner.firstIndex(where: { view === $0 || view.isDescendant(of: $0) }) else { return false }
        let candidates: [NSView] = forward ? Array(inner[(index + 1)...]) : Array(inner[..<index].reversed())
        return candidates.contains { focusContentKeyView($0) }
    }

    /// ⇥ (`forward`) enters the content area at its first own key view, ⇧⇥ at its last; `nil`
    /// when the content view has one stop only (it is then focused like any other stop).
    private func enterContent(forward: Bool) -> Bool? {
        let inner = contentKeyViews
        guard inner.count > 1 else { return nil }
        return (forward ? inner : inner.reversed()).contains { focusContentKeyView($0) }
    }

    /// Focuses one of the content area's key views. The item list itself (a view that is no
    /// control and no column header) is focused the way F6 focuses it, so it shows its keyboard
    /// focus (A11Y-G048); other views simply become first responder.
    private func focusContentKeyView(_ view: NSView) -> Bool {
        guard let window, !view.isHiddenOrHasHiddenAncestor else { return false }
        if !(view is NSControl), !(view is NSTableHeaderView) {
            focus(stop: .content)
            if let focused = Self.focusedView(of: window.firstResponder), focused === view || focused.isDescendant(of: view) { return true }
        }
        return window.makeFirstResponder(view) && window.firstResponder === view
    }

    /// Takes a plain ⇥ / ⇧⇥ for the ⇥ order (A11Y-G047) while a browser view of the window has
    /// the focus: the item list, the tree, the tab strip, the bars. Their key bindings give ⇥ the
    /// browser-scope binding of Move Focus to Next/Previous Pane (Appendix A), which would jump
    /// by areas like F6 and skip the stops of NAV-092/A11Y-G047. Text views (the address, search
    /// and rename fields, a text preview) and the details/preview pane's own content (web, PDF
    /// and media views, the details controls) keep ⇥; a user binding of ⇥ to another command
    /// wins.
    func interceptsTab(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.chromeRelevant
        guard event.keyCode == ChromeKeyCode.tab, flags.subtracting(.shift).isEmpty, let window,
              let view = window.firstResponder as? NSView, !(view is NSTextView) else { return false }
        if let rightPane = focusAreas[.rightPane]?.responder() as? NSView, view === rightPane || view.isDescendant(of: rightPane) { return false }
        let scope: KeyShortcut.Scope
        if view.isDescendant(of: tabStrip) {
            scope = .tabStrip
        } else if let tree = focusAreas[.navigationPane]?.responder() as? NSView, view.isDescendant(of: tree) {
            scope = .navigationTree
        } else if view.isDescendant(of: currentContentViewController.view) {
            scope = .itemList
        } else {
            scope = .browser
        }
        if let chord = KeyChord(keyEvent: event) {
            let inTrash: Bool = if case .trash? = windowModel.activeTab?.location { true } else { false }
            if let command = app.keyBindings.command(for: chord, focus: scope, inTrash: inTrash),
               command != .windowFocusNextArea, command != .windowFocusPreviousArea { return false }
        }
        return moveTabFocus(forward: !flags.contains(.shift), from: view)
    }

    /// The name of the ⇥ stop that has the keyboard focus (tests and diagnostics).
    var currentTabStopName: String? {
        guard let view = Self.focusedView(of: window?.firstResponder) else { return nil }
        return tabStops.first { $0.contains(view) }?.name
    }

    // MARK: ChromeControlling

    public func focusAddressBar(editing: Bool, text: String?) {
        showChromeTemporarily()
        if editing {
            navigationBar.addressBar.beginEditing(text: text)
        } else {
            navigationBar.addressBar.focus(preferEditing: false)
        }
    }

    public func focusSearchField(query: String?) {
        showChromeTemporarily()
        navigationBar.search.focus(query: query)
    }

    public func showHistoryMenu(_ direction: HistoryDirection) {
        navigationBar.buttons.showHistoryMenu(direction)
    }

    /// Find Command or Folder… (`go.findCommandOrFolder`, PAL-001); a second time closes it.
    public func toggleCommandFinder(text: String) {
        if let commandFinder, commandFinder.isShown {
            commandFinder.close()
        } else if let window {
            let finder = commandFinder ?? CommandFinderPanelController(windowModel: windowModel, dependencies: dependencies)
            commandFinder = finder
            finder.show(over: window, text: text)
        }
    }

    /// F4 (`address.showHistory`): the address history (NAV-063).
    public func showAddressHistory() {
        showChromeTemporarily()
        navigationBar.addressBar.toggleHistory()
    }

    public func moveFocus(forward: Bool) {
        let available = Set(FocusStop.allCases.filter { stop in
            guard let area = focusAreas[stop] else { return false }
            return area.isVisible()
        })
        guard let next = FocusCycle.next(from: currentFocusStop, forward: forward, available: available) else { return }
        focus(stop: next)
    }

    public func focus(_ area: ChromeArea) {
        focus(stop: FocusStop(area: area))
    }

    /// Focuses one stop (F6 cycling).
    func focus(stop: FocusStop) {
        showChromeTemporarily()
        switch stop {
        case .tabStrip:
            tabStrip.focusActiveTab()
        case .addressBar:
            navigationBar.addressBar.focus(preferEditing: false)
        case .searchField:
            navigationBar.search.focus()
        case .content:
            if let tab = windowModel.activeTab, let view = tab.browserView {
                view.focusItemList()
            } else if let responder = focusAreas[.content]?.responder() {
                window?.makeFirstResponder(responder)
            } else {
                window?.makeFirstResponder(currentContentViewController.view)
            }
        default:
            if let focus = focusAreas[stop]?.focus, focus() { return }
            if let responder = focusAreas[stop]?.responder() { window?.makeFirstResponder(responder) }
        }
    }

    /// The stop that holds keyboard focus.
    var currentFocusStop: FocusStop? {
        guard let window, let responder = window.firstResponder else { return nil }
        let view: NSView? = (responder as? NSTextView).flatMap { $0.isFieldEditor ? ($0.delegate as? NSView) : $0 } ?? (responder as? NSView)
        guard let view else { return nil }
        if view.isDescendant(of: tabStrip) { return .tabStrip }
        if view.isDescendant(of: navigationBar.addressBar) || view === navigationBar.addressBar.field { return .addressBar }
        if view === navigationBar.search.field || view.isDescendant(of: navigationBar.search.field) { return .searchField }
        if view.isDescendant(of: navigationBar) { return .addressBar }
        if let commandBarView, view.isDescendant(of: commandBarView) { return .commandBar }
        if let scopeBarView, view.isDescendant(of: scopeBarView) { return .scopeBar }
        if let statusBarView, view.isDescendant(of: statusBarView) { return .statusBar }
        for stop in [FocusStop.navigationPane, .rightPane] {
            if let target = focusAreas[stop]?.responder() as? NSView, view.isDescendant(of: target) || view === target { return stop }
        }
        if view.isDescendant(of: bodySplitViewController.view) { return .content }
        return nil
    }

    public var focusedArea: ChromeArea? { currentFocusStop?.area }

    public func revealTab(_ tabID: UUID) {
        tabStrip.revealTab(tabID)
    }

    public func showTabContextMenu(for tabID: UUID) {
        tabStrip.showContextMenu(for: tabID)
    }

    public func showTabOverflowMenu() {
        let menu = NSMenu()
        for tab in windowModel.tabs {
            let item = NSMenuItem(title: windowModel.displayedTitle(of: tab).title, action: #selector(TabListMenuTarget.choose(_:)), keyEquivalent: "")
            item.target = TabListMenuTarget.shared
            item.representedObject = TabListMenuTarget.Choice(tabID: tab.id, window: windowModel)
            item.state = tab.id == windowModel.activeTabID ? .on : .off
            item.setVisibleImage(dependencies.icons.immediateIcon(for: tab.location, pointSize: ChromeTheme.locationIconSize))
            menu.addItem(item)
        }
        let anchor = tabStrip.scrollForwardButton.isHidden ? tabStrip.newTabButton : tabStrip.scrollForwardButton
        dependencies.menuPopper.popUp(menu, at: NSPoint(x: 0, y: anchor.bounds.maxY + 4), in: anchor, highlightsFirstItem: true)
        lastTabListMenu = menu
    }

    /// The last tab list menu (tests).
    private(set) var lastTabListMenu: NSMenu?

    // MARK: PreviewControlling (MAC-G008, PANE-081)

    /// The Quick Look host of the active browser view (the app's adapter), if any.
    private var quickLookHost: (any PreviewControlling)? { dependencies.quickLook?(windowModel) }

    public func toggleQuickLook(_ snapshot: QuickLookSnapshot) {
        quickLookHost?.toggleQuickLook(snapshot)
    }

    public func openQuickLook(_ snapshot: QuickLookSnapshot, fullScreen: Bool) {
        quickLookHost?.openQuickLook(snapshot, fullScreen: fullScreen)
    }

    public func closeQuickLook() {
        quickLookHost?.closeQuickLook()
    }

    public var isQuickLookVisible: Bool { quickLookHost?.isQuickLookVisible ?? false }

    public func quickLookSelectionDidChange(_ snapshot: QuickLookSnapshot) {
        quickLookHost?.quickLookSelectionDidChange(snapshot)
    }

    public func refreshPreviewPane() {
        panes.rightPane.reloadPreview()
    }

    // MARK: Window delegate

    public func windowDidBecomeKey(_ notification: Notification) {
        app.keyWindowID = windowModel.id
    }

    public func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window else { return }
        windowModel.setVisibility(visible: window.occlusionState.contains(.visible), miniaturized: window.isMiniaturized)
    }

    public func windowDidMiniaturize(_ notification: Notification) {
        windowModel.setVisibility(visible: false, miniaturized: true)
        placement.recordNow()
    }

    public func windowDidDeminiaturize(_ notification: Notification) {
        windowModel.setVisibility(visible: true, miniaturized: false)
    }

    /// The red button and every other `performClose(_:)` (TAB-045): a window with several tabs
    /// asks first while `general.tabs.confirmClosingMultipleTabs` is on, exactly like ⇧⌘W —
    /// the close then goes through Close Window, which closes the window when confirmed. Once the
    /// model has closed the window (the command, the app quitting), the window just closes.
    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        placement.recordNow()
        guard app.windows.contains(where: { $0 === windowModel }) else { return true }
        if Self.asksBeforeClosing(windowModel) {
            commands.start(.windowCloseWindow, surface: .programmatic)
            return false
        }
        app.closeWindow(windowModel)
        return true
    }

    /// Whether closing a window asks first (several tabs, the setting on, a dialog presenter).
    static func asksBeforeClosing(_ window: WindowModel) -> Bool {
        window.tabs.count > 1 && window.app.settings[AppSettings.Keys.generalTabsConfirmClosingMultipleTabs] && window.app.dialogs != nil
    }

    public func windowWillClose(_ notification: Notification) {
        placement.cancel()
        commandFinder?.close(returnsFocus: false)
        panes.tearDown()
        if windowModel.preview === self { windowModel.preview = nil }
        navigationBar.addressBar.hideSuggestions()
        navigationBar.search.hidePanel()
        if windowModel.chrome === self { windowModel.chrome = nil }
        Self.registry[windowModel.id] = nil
    }

    public func windowDidMove(_ notification: Notification) {
        placement.windowFrameChanged()
    }

    public func windowDidEndLiveResize(_ notification: Notification) {
        placement.windowFrameChanged()
    }

    public func windowDidResize(_ notification: Notification) {
        rootView.needsLayout = true
        commandFinder?.windowDidResize()
        if window?.inLiveResize == false { placement.windowFrameChanged() }
    }

    public func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        ChromeFieldEditors.fieldEditor(for: sender, client: client)
    }

    public func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        app.undo.undoManager
    }

    /// Zoom fills the screen's visible frame (Windows maximize, TAB-054).
    public func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        window.screen?.visibleFrame ?? newFrame
    }

    public func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool {
        placement.willZoom()
        return true
    }

    public func window(_ window: NSWindow, shouldDragDocumentWith event: NSEvent, from dragImageLocation: NSPoint, with pasteboard: NSPasteboard) -> Bool {
        // The location icon of the address bar takes over the proxy icon (copy or link only, NAV-113).
        false
    }

    public func window(_ window: NSWindow, shouldPopUpDocumentPathMenu menu: NSMenu) -> Bool {
        false
    }

    // MARK: Full screen (TAB-055)

    public func window(_ window: NSWindow, willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions = []) -> NSApplication.PresentationOptions {
        [.fullScreen, .autoHideToolbar, .autoHideMenuBar]
    }

    public func windowWillEnterFullScreen(_ notification: Notification) {
        placement.willEnterFullScreen()
        explorerWindow?.removeTitleBarToolbar()
        isFullScreen = true
        applyFullScreenChromeSetting()
    }

    public func windowDidEnterFullScreen(_ notification: Notification) {
        rootView.needsLayout = true
    }

    public func windowWillExitFullScreen(_ notification: Notification) {
        isFullScreen = false
        isChromeHiddenInFullScreen = false
        removeFullScreenTracking()
        rootView.needsLayout = true
    }

    public func windowDidExitFullScreen(_ notification: Notification) {
        explorerWindow?.installTitleBarToolbar()
        placement.didExitFullScreen()
        rootView.needsLayout = true
    }

    /// Applies `general.windows.alwaysShowToolbarInFullScreen`: off hides rows 1–3 until the
    /// pointer reaches the top edge.
    func applyFullScreenChromeSetting() {
        guard isFullScreen else { return }
        let alwaysShows = app.settings[AppSettings.Keys.generalWindowsAlwaysShowToolbarInFullScreen]
        setChromeHidden(!alwaysShows)
        if alwaysShows { removeFullScreenTracking() } else { installFullScreenTracking() }
    }

    /// Hides or shows rows 1–3 in full screen (animated unless Reduce Motion).
    func setChromeHidden(_ hidden: Bool) {
        guard hidden != isChromeHiddenInFullScreen else { return }
        isChromeHiddenInFullScreen = hidden
        let level = Motion.level(in: dependencies.environment)
        let site = Motion.tabInsertRemove
        if Motion.animates(site, level: level), rootView.window != nil {
            Motion.animate(site, level: level) { _ in
                let layout = WindowChromeLayout.compute(self.layoutInput())
                self.chromeSurface.animator().frame = layout.chrome
                self.bodySplitViewController.view.animator().frame = layout.body
            } completion: { [weak self] in
                self?.rootView.needsLayout = true
            }
        } else {
            rootView.needsLayout = true
        }
    }

    private func installFullScreenTracking() {
        removeFullScreenTracking()
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        rootView.addTrackingArea(area)
        fullScreenTrackingArea = area
    }

    private func removeFullScreenTracking() {
        if let fullScreenTrackingArea { rootView.removeTrackingArea(fullScreenTrackingArea) }
        fullScreenTrackingArea = nil
    }

    public override func mouseMoved(with event: NSEvent) {
        guard isFullScreen, !app.settings[AppSettings.Keys.generalWindowsAlwaysShowToolbarInFullScreen] else { return }
        let point = rootView.convert(event.locationInWindow, from: nil)
        pointerMoved(toY: point.y)
    }

    /// The pointer moved in full screen with auto-hidden chrome: the top 4 pt reveal the rows,
    /// leaving them hides them again.
    func pointerMoved(toY y: CGFloat) {
        let chromeHeight = WindowChromeLayout.compute(WindowChromeLayout.Input(
            size: rootView.bounds.size, titleBarHeight: 38, trafficLights: nil, showsTabBar: windowModel.showsTabBar, isFullScreen: true,
            navigationBarHeight: layoutInput().navigationBarHeight, commandBarHeight: commandBarHeight, scopeBarHeight: scopeBarHeight
        )).chrome.height
        if y <= 4 {
            setChromeHidden(false)
        } else if y > chromeHeight + 8, !isEditingInChrome {
            setChromeHidden(true)
        }
    }

    private var isEditingInChrome: Bool {
        navigationBar.addressBar.isEditing || navigationBar.search.isEditing
    }

    /// Shows hidden full-screen chrome while it is used from the keyboard.
    private func showChromeTemporarily() {
        if isChromeHiddenInFullScreen { setChromeHidden(false) }
    }

    // MARK: Tear-out snapshot (TAB-017)

    /// Shows a snapshot of a tab's content over the body until the content has drawn once.
    func showContentSnapshot(_ image: NSImage) {
        snapshotView?.removeFromSuperview()
        let view = NSImageView(image: image)
        view.imageScaling = .scaleAxesIndependently
        view.frame = layout?.body ?? rootView.bounds
        rootView.addSubview(view, positioned: .above, relativeTo: bodySplitViewController.view)
        snapshotView = view
        DispatchQueue.main.async { [weak self, weak view] in
            MainActor.assumeIsolated {
                guard let self, let view, self.snapshotView === view else { return }
                view.removeFromSuperview()
                self.snapshotView = nil
            }
        }
    }

    // MARK: Reading order (A11Y-G001)

    /// The regions in reading order; an element belongs to the first region that contains it.
    private var readingOrderRegions: [NSView?] {
        [tabStrip, navigationBar, commandBarView, scopeBarView, chromeSurface, bannerView, bodySplitViewController.view, statusBarView]
    }

    /// Sorts accessibility elements of the root view by region (stable: elements of one region
    /// keep their order; elements of no region come last).
    func inReadingOrder(_ children: [Any]) -> [Any] {
        let regions = readingOrderRegions
        func rank(_ element: Any) -> Int {
            guard let view = Self.view(of: element) else { return regions.count }
            for (index, region) in regions.enumerated() {
                if let region, view === region || view.isDescendant(of: region) { return index }
            }
            return regions.count
        }
        return children.enumerated()
            .map { (rank: rank($0.element), index: $0.offset, element: $0.element) }
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
            .map(\.element)
    }

    /// The view an accessibility element belongs to: itself, or the view its parents lead to
    /// (cells and virtual elements report their view as an ancestor).
    static func view(of element: Any) -> NSView? {
        var current: Any? = element
        for _ in 0..<12 {
            guard let object = current else { return nil }
            if let view = object as? NSView { return view }
            current = (object as? any NSAccessibilityProtocol)?.accessibilityParent()
        }
        return nil
    }

    // MARK: VoiceOver rotors (A11Y-G009)

    /// The window's rotors: Headings, Selected Items, Cut Items, Tabs, then any additional ones.
    func accessibilityRotors() -> [NSAccessibilityCustomRotor] {
        rotorProvider.rotors + additionalRotors
    }
}

/// The body's split view: knows while the user drags a divider (pane widths are recorded only
/// for pointer drags, never for positions the window sets itself).
@MainActor
final class BodySplitView: NSSplitView {
    /// Whether a divider drag is in progress.
    private(set) var isDraggingDivider = false
    /// Called when a divider drag ended.
    var onDividerDragEnded: (() -> Void)?
    /// Called after every layout pass (the panes were resized or shown).
    var onLayout: (() -> Void)?

    override func layout() {
        super.layout()
        onLayout?()
    }

    override func mouseDown(with event: NSEvent) {
        isDraggingDivider = true
        super.mouseDown(with: event)
        isDraggingDivider = false
        onDividerDragEnded?()
    }
}

/// The placeholder content before the app supplies the browser view controller.
@MainActor
final class EmptyContentViewController: NSViewController {
    override func loadView() {
        view = NSView()
    }
}

/// The controller of the body's content item: hosts the shown content controller as its only
/// child and swaps it on a tab switch (TABS-G16). Removing and inserting a split item instead
/// made the split view controller rebuild its arranged views and constraints and lay out the
/// navigation pane and the details/preview pane again on every switch.
@MainActor
final class ContentHostViewController: NSViewController {
    /// The content shown.
    private(set) var content: NSViewController

    init(content: NSViewController) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func loadView() {
        let host = ContentHostView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        view = host
        install(content)
    }

    /// Shows another content controller in place of the current one.
    func show(_ controller: NSViewController) {
        guard controller !== content else { return }
        let old = content
        content = controller
        guard isViewLoaded else { return }
        // A controller that another window took over is no longer ours to remove.
        if old.parent === self {
            if old.isViewLoaded, old.view.superview === view { old.view.removeFromSuperview() }
            old.removeFromParent()
        }
        install(controller)
    }

    private func install(_ controller: NSViewController) {
        // AppKit removes the controller from another window's host first (a tab moved here).
        if controller.parent !== self { addChild(controller) }
        let contentView = controller.view
        contentView.translatesAutoresizingMaskIntoConstraints = true
        contentView.autoresizingMask = [.width, .height]
        contentView.frame = view.bounds
        if contentView.superview !== view { view.addSubview(contentView) }
    }
}

/// The view of ``ContentHostViewController``: the shown content fills it.
@MainActor
final class ContentHostView: NSView {
    override func layout() {
        super.layout()
        for subview in subviews where subview.frame != bounds { subview.frame = bounds }
    }
}

/// The target of the tab list menu (`ChromeControlling.showTabOverflowMenu`).
@MainActor
final class TabListMenuTarget: NSObject {
    final class Choice: NSObject {
        let tabID: UUID
        weak var window: WindowModel?
        init(tabID: UUID, window: WindowModel) {
            self.tabID = tabID
            self.window = window
        }
    }

    static let shared = TabListMenuTarget()

    @objc func choose(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? Choice, let window = choice.window, let tab = window.tab(withID: choice.tabID) else { return }
        window.selectAndAnnounce(tab)
    }
}
