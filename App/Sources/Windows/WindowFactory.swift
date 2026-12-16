import AppKit
import ExplorerBrowserUI
import ExplorerChromeUI
import ExplorerCommands
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// One assembled browser window: the model, the chrome (`ExplorerWindowController`) and the
/// adapters the window owns. The factory keeps it alive until the window closes.
final class WindowAssembly {
    /// The window's model.
    let windowModel: WindowModel
    /// The chrome and the `NSWindow`.
    let controller: ExplorerWindowController
    /// Quick Look of the window's active browser view (the chrome's `ChromeDependencies.quickLook`
    /// hands it to the window controller, which is the window's `PreviewControlling`).
    let preview: BrowserPreviewRouter
    /// The tabs seen at the last observation pass.
    fileprivate var knownTabIDs: Set<UUID> = []
    fileprivate var tabTracker: ObservationTracker?

    fileprivate init(windowModel: WindowModel, controller: ExplorerWindowController, preview: BrowserPreviewRouter) {
        self.windowModel = windowModel
        self.controller = controller
        self.preview = preview
    }

    /// The `NSWindow`.
    var window: NSWindow? { controller.window }
}

/// Builds and tracks the browser windows (TAB-047, plan §4.2 `WindowFactory`): for every
/// `WindowModel` the app model opens it creates an `ExplorerWindowController` synchronously,
/// shows it (applying the zoomed, full-screen or minimized state of a restored placement), and
/// supplies the per-tab `BrowserViewController`s through the app-wide `BrowserViewCache`
/// (VIEWS-G283). Closed tabs release their views; tabs moved between windows keep them.
///
/// The window controller installs the command bar, the navigation pane, the details and preview
/// panes and the status bar itself (their services come from `ChromeDependencies`), restoring
/// the window model's pane widths and the global pane visibility.
///
/// Extension points: ``windowDidAssemble`` runs for every new window before it is shown,
/// ``windowWillClose`` before a window's views go away.
@MainActor // explicit: the isolated deinit needs it in optimized (whole-module) builds
final class WindowFactory {
    /// The app model.
    let app: AppModel
    /// The shared browser environment.
    let browserEnvironment: BrowserEnvironment
    /// The shared chrome dependencies.
    let chromeDependencies: ChromeDependencies
    /// Called after a window was assembled, before it is shown.
    var windowDidAssemble: [(WindowAssembly) -> Void] = []
    /// Called when a window closes, before its views are released.
    var windowWillClose: [(WindowAssembly) -> Void] = []
    /// Whether new windows are ordered on screen (tests may assemble without showing).
    var showsWindows = true
    /// Whether windows are restorable through AppKit, so macOS returns them to their Spaces
    /// (TABS-G8; only the running app: AppKit's saved state is keyed by the bundle identifier).
    var makesWindowsRestorable = false
    /// Activates the app for external requests (tests replace it).
    var activateApplication: () -> Void = { NSApplication.shared.activate() }

    /// The assembled windows by window-model identity.
    private(set) var assemblies: [UUID: WindowAssembly] = [:]
    /// The observers of window-order changes.
    private var orderObservers: [any NSObjectProtocol] = []
    /// Whether a window was already assembled in the current main-queue turn (a session restore
    /// opens all its windows in one, TABS-G14).
    private var assembledInThisTurn = false
    /// The windows of the current burst whose content waits until their first frames are shown.
    private var pendingContent: [WindowAssembly] = []

    /// A factory for `app`.
    init(app: AppModel, browserEnvironment: BrowserEnvironment, chromeDependencies: ChromeDependencies) {
        self.app = app
        self.browserEnvironment = browserEnvironment
        self.chromeDependencies = chromeDependencies
    }

    /// Connects the factory to the app model's window callbacks and the open-request routing.
    func install() {
        app.onWindowOpened = { [weak self] window in self?.assemble(window) }
        app.onWindowClosed = { [weak self] window in self?.windowClosed(window) }
        app.onWindowActivationRequested = { [weak self] window in self?.activate(window) }
        app.openRouter.frontmostWindowOnActiveSpace = { [weak self] in self?.frontmostWindowOnActiveSpace }
        observeWindowOrder()
    }

    isolated deinit {
        for observer in orderObservers { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: Assembly

    /// Builds the chrome of a window model and shows it.
    ///
    /// TABS-G14: when several windows open in one main-queue turn (a restored session opens all
    /// its windows at once), only the first builds its browser view before it is shown; the
    /// others show their chrome — the tab strip with every tab's cached title and icon — right
    /// away and get their browser views once these first frames are on screen, so all windows
    /// appear together instead of one after another.
    @discardableResult
    func assemble(_ windowModel: WindowModel) -> WindowAssembly {
        if let existing = assemblies[windowModel.id] { return existing }
        let started = ContinuousClock.now
        let token = PerformanceSignposts.begin(.windowOpen)
        let assembly = makeAssembly(windowModel)
        assemblies[windowModel.id] = assembly
        if assembledInThisTurn {
            deferContent(of: assembly)
        } else {
            assembledInThisTurn = true
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.assembledInThisTurn = false }
            }
            connectContent(of: assembly)
        }
        for hook in windowDidAssemble { hook(assembly) }
        if showsWindows {
            assembly.controller.showWindow(nil)
            // VIEWS-G222: assembly to the first frame of the window.
            LaunchInstrumentation.measureWindowOpen(assembly.window, started: started, token: token)
        } else {
            PerformanceSignposts.end(token, "not shown")
        }
        return assembly
    }

    /// The chrome of a window model (not shown, without content yet).
    private func makeAssembly(_ windowModel: WindowModel) -> WindowAssembly {
        let isRestored = !windowModel.placements.entries.isEmpty
        let controller = ExplorerWindowController(windowModel: windowModel, dependencies: chromeDependencies, isRestored: isRestored)
        controller.window?.identifier = AppKitApplicationActions.windowIdentifier(for: windowModel.id)
        controller.window?.isExcludedFromWindowsMenu = false
        if makesWindowsRestorable, let window = controller.window { WindowRestorationBroker.makeRestorable(window) }
        let preview = BrowserPreviewRouter(window: windowModel, cache: browserEnvironment.viewCache)
        return WindowAssembly(windowModel: windowModel, controller: controller, preview: preview)
    }

    /// Connects a window's content after the first frames of the current burst: the flush runs
    /// after a run-loop pass, so the windows of the burst are drawn and committed first.
    private func deferContent(of assembly: WindowAssembly) {
        pendingContent.append(assembly)
        guard pendingContent.count == 1 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(1)) { [weak self] in
            MainActor.assumeIsolated { self?.connectPendingContent() }
        }
    }

    /// Connects the content of the windows that wait for it (still open ones only).
    private func connectPendingContent() {
        let pending = pendingContent
        pendingContent.removeAll()
        for assembly in pending where assemblies[assembly.windowModel.id] === assembly && assembly.controller.contentProvider == nil {
            connectContent(of: assembly)
        }
    }

    /// Gives a window its per-tab browser views, rotors and tab tracking.
    private func connectContent(of assembly: WindowAssembly) {
        assembly.controller.contentProvider = { [weak self, weak assembly] tab in
            guard let self, let assembly else { return nil }
            return self.browserController(for: tab, in: assembly)
        }
        installRotors(of: assembly)
        assembly.knownTabIDs = Set(assembly.windowModel.tabs.map(\.id))
        assembly.tabTracker = ObservationTracker.track { [weak self, weak assembly] in
            guard let self, let assembly else { return }
            self.tabsChanged(in: assembly)
        }
    }

    // MARK: Spare window (VIEWS-G221)

    /// Builds the window of a spare window model in slices (the chrome; the browser view of its
    /// tab; layout and drawing), yielding between them so no slice holds the main thread long.
    /// The window is never ordered front and is not among ``assemblies``: the Window and Dock
    /// menus, AppleScript, the display handling and every lookup of this factory ignore it until
    /// ``adoptSpare(_:)``.
    func assembleSpare(_ windowModel: WindowModel) async -> WindowAssembly {
        let assembly = makeAssembly(windowModel)
        assembly.controller.window?.isRestorable = false
        assembly.controller.window?.isExcludedFromWindowsMenu = true
        await Task.yield()
        connectContent(of: assembly)
        await Task.yield()
        assembly.controller.prepareHidden()
        return assembly
    }

    /// A spare window becomes an ordinary browser window (before it is revealed): it joins
    /// ``assemblies`` and the ``windowDidAssemble`` hooks run for it.
    func adoptSpare(_ assembly: WindowAssembly) {
        assemblies[assembly.windowModel.id] = assembly
        if makesWindowsRestorable, let window = assembly.window { WindowRestorationBroker.makeRestorable(window) }
        for hook in windowDidAssemble { hook(assembly) }
    }

    /// Releases a spare window that was never shown: its window closes and its tab's browser view
    /// goes.
    func discardSpare(_ assembly: WindowAssembly) {
        assembly.tabTracker?.invalidate()
        assembly.tabTracker = nil
        let tabIDs = assembly.knownTabIDs.union(assembly.windowModel.tabs.map(\.id))
        assembly.controller.contentProvider = nil
        assembly.controller.setContentViewController(PlaceholderContentViewController())
        assembly.controller.close()
        let cache = browserEnvironment.viewCache
        for id in tabIDs where app.tab(withID: id) == nil { cache.tabClosed(id) }
    }

    /// VoiceOver's rotors (A11Y-G009): the content area's headings (Home sections, Gallery months,
    /// group headers) come from the active tab's browser view, and a chosen Selected or Cut item
    /// is scrolled into view and focused through the browser view's element for it.
    private func installRotors(of assembly: WindowAssembly) {
        let cache = browserEnvironment.viewCache
        let rotors = assembly.controller.rotorProvider
        let windowModel = assembly.windowModel
        rotors.setHeadings(for: .content) { [weak windowModel] in
            guard let tab = windowModel?.activeTab, let browser = cache.cachedController(for: tab.id) else { return [] }
            return browser.accessibilityHeadings.map { heading in RotorEntry(id: heading.id, label: heading.label, resolve: heading.resolve) }
        }
        rotors.itemElement = { tab, id in cache.cachedController(for: tab.id)?.accessibilityElement(for: id) }
    }

    /// The browser view of a tab for a window: the cached one (moved away from another window
    /// that still shows it) or a new one.
    private func browserController(for tab: TabModel, in assembly: WindowAssembly) -> NSViewController {
        let started = ContinuousClock.now
        let token = PerformanceSignposts.begin(.tabOpen)
        defer {
            // VIEWS-G222: the tab's view is installed; its first frame ends the interval.
            if showsWindows, assembly.window?.isVisible == true {
                LaunchInstrumentation.measureTabOpen(assembly.window, started: started, token: token)
            } else {
                PerformanceSignposts.end(token, "not shown")
            }
        }
        let cache = browserEnvironment.viewCache
        let controller = cache.controller(for: tab, environment: browserEnvironment)
        if controller.parent != nil, controller.parent !== assembly.controller.bodySplitViewController {
            for other in assemblies.values where other !== assembly && other.controller.currentContentViewController === controller {
                other.controller.setContentViewController(PlaceholderContentViewController())
            }
        }
        cache.activate(tab)
        return controller
    }

    /// Tabs were added, removed or activated: closed tabs release their views (after the window
    /// shows another tab), moved tabs keep theirs.
    private func tabsChanged(in assembly: WindowAssembly) {
        let windowModel = assembly.windowModel
        let current = Set(windowModel.tabs.map(\.id))
        _ = windowModel.activeTabID
        let removed = assembly.knownTabIDs.subtracting(current)
        assembly.knownTabIDs = current
        guard !removed.isEmpty else { return }
        if let active = windowModel.activeTab {
            assembly.controller.setContentViewController(browserController(for: active, in: assembly))
        }
        releaseViews(of: removed)
    }

    /// Releases the views of tabs that are in no window any more.
    private func releaseViews(of tabIDs: Set<UUID>) {
        let cache = browserEnvironment.viewCache
        for id in tabIDs where app.tab(withID: id) == nil {
            if let controller = cache.cachedController(for: id) {
                for assembly in assemblies.values where assembly.controller.currentContentViewController === controller {
                    assembly.controller.setContentViewController(PlaceholderContentViewController())
                }
            }
            cache.tabClosed(id)
        }
    }

    /// A window model closed: its window closes and the views of its tabs are released.
    ///
    /// The close button already closes the window (`windowShouldClose` records its placement and
    /// reports the close to the model first). Other closes happen here, one turn later, by their
    /// ``ExplorerModel/CloseReason``: a user's close (⇧⌘W, Close All Windows) goes through
    /// `performClose`, so the window's frame is recorded as for the close button (TAB-053); a
    /// window emptied by dragging its last tab out, closed by quitting or replaced by the
    /// previous session closes without recording, because its frame is not the user's choice.
    private func windowClosed(_ windowModel: WindowModel) {
        guard let assembly = assemblies.removeValue(forKey: windowModel.id) else { return }
        for hook in windowWillClose { hook(assembly) }
        assembly.tabTracker?.invalidate()
        assembly.tabTracker = nil
        let tabIDs = assembly.knownTabIDs.union(windowModel.tabs.map(\.id))
        let recordsPlacement = Self.recordsPlacement(for: windowModel.closeReason)
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                if let window = assembly.window, window.isVisible || window.isMiniaturized {
                    if recordsPlacement, window.isVisible, !window.isMiniaturized {
                        window.performClose(nil)
                    }
                    if window.isVisible || window.isMiniaturized { assembly.controller.close() }
                }
                assembly.controller.setContentViewController(PlaceholderContentViewController())
                self?.releaseViews(of: tabIDs)
            }
        }
    }

    /// Whether closing a window for a reason records its placement (only the user's closes).
    static func recordsPlacement(for reason: CloseReason?) -> Bool {
        switch reason {
        case .user?, nil: true
        case .tabsMovedOut?, .appQuit?, .system?: false
        }
    }

    // MARK: Activation (TAB-034, TAB-059)

    /// Brings a window to the front (external requests, reopen): un-minimizes it, moves it back
    /// onto a screen when its display is gone, and activates the app.
    func activate(_ windowModel: WindowModel) {
        guard let assembly = assemblies[windowModel.id] ?? (app.windows.contains { $0 === windowModel } ? assemble(windowModel) : nil),
              let window = assembly.window else { return }
        WindowPlacementCoordinator.moveOntoScreenIfNeeded(window, screens: chromeDependencies.screens, session: app.stores.session)
        if window.isMiniaturized { window.deminiaturize(nil) }
        if showsWindows { window.makeKeyAndOrderFront(nil) }
        app.keyWindowID = windowModel.id
        activateApplication()
    }

    // MARK: Lookup

    /// The assembly of a window model identity.
    func assembly(for windowID: UUID?) -> WindowAssembly? {
        guard let windowID else { return nil }
        return assemblies[windowID]
    }

    /// The `NSWindow` of a window model identity (`nil` = the key browser window).
    func nsWindow(for windowID: UUID?) -> NSWindow? {
        if let windowID { return assemblies[windowID]?.window }
        return app.keyWindowID.flatMap { assemblies[$0]?.window } ?? frontmostAssembly?.window
    }

    /// The assembly of an `NSWindow`.
    func assembly(of window: NSWindow?) -> WindowAssembly? {
        guard let window else { return nil }
        return assemblies.values.first { $0.window === window }
    }

    /// The frontmost browser window in AppKit's window order.
    var frontmostAssembly: WindowAssembly? {
        for window in NSApplication.shared.orderedWindows {
            if let assembly = assembly(of: window) { return assembly }
        }
        return nil
    }

    /// The frontmost browser window on the active Space (TAB-034): `nil` when every window is on
    /// another Space or minimized.
    var frontmostWindowOnActiveSpace: WindowModel? {
        for window in NSApplication.shared.orderedWindows where window.isOnActiveSpace && window.isVisible && !window.isMiniaturized {
            if let assembly = assembly(of: window) { return assembly.windowModel }
        }
        return nil
    }

    // MARK: Window order (TAB-046, TAB-070)

    /// The browser windows front to back in AppKit's window order (minimized windows and windows
    /// AppKit does not list keep their relative order behind these).
    var windowIDsFrontToBack: [UUID] {
        var ids: [UUID] = []
        for window in NSApplication.shared.orderedWindows {
            if let assembly = assembly(of: window), !ids.contains(assembly.windowModel.id) { ids.append(assembly.windowModel.id) }
        }
        return ids
    }

    /// Reports AppKit's window order to the model, so the session restores the windows in
    /// z-order and Close All / reopen work front to back. The key window is reported by the
    /// chrome; this covers ordering without a key change (a window ordered back or minimized,
    /// and the order at quit).
    func reportWindowOrder() {
        let ids = windowIDsFrontToBack
        guard !ids.isEmpty else { return }
        app.updateWindowOrder(frontToBack: ids)
    }

    /// Reports the window order whenever a browser window becomes main, is minimized or comes
    /// back from the Dock.
    private func observeWindowOrder() {
        guard orderObservers.isEmpty else { return }
        for name in [NSWindow.didBecomeMainNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
            orderObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.object as? NSWindow).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self, let id, self.assemblies.values.contains(where: { $0.window.map(ObjectIdentifier.init) == id }) else { return }
                    self.reportWindowOrder()
                }
            })
        }
    }

    /// The most recently used minimized browser window (TAB-059).
    var mostRecentMiniaturizedWindow: WindowModel? {
        let ordered = NSApplication.shared.orderedWindows.compactMap { assembly(of: $0) }
        let candidates = ordered.isEmpty ? Array(assemblies.values) : ordered
        return candidates.first { $0.window?.isMiniaturized == true }?.windowModel
    }
}

/// The empty content shown while a window's tab view moves to another window or is released.
final class PlaceholderContentViewController: NSViewController {
    override func loadView() {
        view = NSView()
    }
}
