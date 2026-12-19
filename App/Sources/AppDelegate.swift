import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerDialogsUI
import ExplorerFileSystem
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation

/// The application delegate: the launch sequence, the lifecycle, the system integration and
/// the responder-chain fallbacks of the menu bar.
///
/// Launch sequence (normal mode):
/// 1. `applicationWillFinishLaunching`: window tabbing off, the Apple Event handlers (the launch's
///    own open-documents event is queued), the launch context (login launch, ⇧ and ⌥ held).
/// 2. `applicationDidFinishLaunching`: the stores open, `--reset-settings` resets and relaunches,
///    the environment is built, ⌥ held at launch asks "Start with default settings?" (MAC-G074),
///    the menu bar, the Services provider, the global hot keys, the lifecycle and display
///    observers are installed, the integration health check runs, the
///    session is restored (TAB-070 … TAB-072), the queued external requests are performed and
///    the background maintenance starts (``LaunchMaintenance``: login-shell environment, tag
///    registry merge, Quick Look extensions, temporary remote-desktop files).
/// 3. `applicationWillTerminate`: the session, the clean-exit marker and every store are written
///    synchronously; the hot keys are unregistered.
///
/// In the hosted-test mode nothing of this runs: every test builds its own environment and may
/// ``adopt(_:)`` it, so the responder-chain fallbacks and the Dock menu act on it.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    /// The mode of this process.
    let runMode: RunMode
    /// The launch arguments.
    let arguments: LaunchArguments
    /// The environment the delegate serves.
    private(set) var environment: AppEnvironment?
    /// External requests (queued until the environment exists).
    let externalRequests = ExternalRequests()
    /// The `macexplorer://` scheme.
    private(set) lazy var urlHandler = URLSchemeHandler(requests: externalRequests)
    /// The Apple Event handlers.
    private(set) lazy var appleEvents = AppleEventHandler(requests: externalRequests, urls: urlHandler) { [weak self] hasVisibleWindows in
        _ = self?.handleReopen(hasVisibleWindows: hasVisibleWindows)
    }
    /// The Services provider.
    private(set) lazy var services = ServicesProvider(requests: externalRequests)
    /// The menu bar.
    private(set) var mainMenu: MainMenuBuilder?
    /// The global shortcuts.
    var hotKeys: GlobalHotKeyController?
    /// The lifecycle observer.
    private(set) var lifecycle: LifecycleObserver?
    /// The display reconfiguration handling.
    private(set) var placement: WindowPlacementCoordinator?
    #if !DISTRIBUTION
    /// The snapshot mode's session.
    private(set) var snapshot: SnapshotSession?
    #endif
    /// The launch facts.
    private(set) var launchContext = LaunchContext()
    /// The Help menu's topic search (MAC-G084).
    private(set) var helpSearch: HelpSearchHandler?
    /// Whether the first window offers to reopen the windows of a crashed session (TAB-072).
    private(set) var offersReopenAfterCrash = false
    /// AppKit's restoration requests for the Spaces of the restored windows (TABS-G8).
    let windowRestorations = WindowRestorationBroker()

    /// A delegate for the process's mode and arguments.
    init(runMode: RunMode = .current(), arguments: LaunchArguments = .current) {
        self.runMode = runMode
        self.arguments = arguments
        super.init()
    }

    // MARK: Launch

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        guard runMode == .normal else { return }
        launchContext = LaunchContext.current()
        appleEvents.install()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        switch runMode {
        case .hostedTests:
            Log.app.notice("Hosting tests: no environment at launch")
        case .snapshot(let request):
            #if DISTRIBUTION
            // Distribution builds never parse `--snapshot` (LaunchArguments), so this is unreachable.
            _ = request
            NSApp.terminate(nil)
            #else
            runSnapshot(request)
            #endif
        case .normal:
            Task { await launch() }
        }
    }

    /// The normal launch after AppKit finished launching.
    private func launch() async {
        await Self.removeArchiveCopies()
        await launchFully()
    }

    /// The full launch: the environment, the menu bar, the system integration and the session.
    private func launchFully() async {
        let configuration = AppConfiguration.production(arguments: arguments)
        let environment = await AppEnvironment.make(configuration)
        if arguments.requestsSettingsReset {
            environment.stores.resetAll(.defaultSelection)
            Log.app.notice("--reset-settings: settings reset, relaunching")
            Relauncher.relaunch()
            return
        }
        adopt(environment)
        if launchContext.isOptionHeld, await ResetSettingsFlow.askAtLaunch(in: environment, relaunch: { Relauncher.relaunch() }) {
            return
        }
        let builder = MainMenuBuilder(app: environment.app, target: environment.menuTarget, dynamic: environment.dynamicMenus,
                                      showsDebugMenu: arguments.showsDebugMenu)
        builder.install()
        mainMenu = builder
        services.install()
        self.hotKeys?.stop()
        let hotKeys = GlobalHotKeyController(app: environment.app, registrar: CarbonHotKeyRegistrar())
        hotKeys.start()
        self.hotKeys = hotKeys
        let lifecycle = LifecycleObserver(environment: environment)
        lifecycle.start()
        self.lifecycle = lifecycle
        let placement = WindowPlacementCoordinator(windows: { [weak environment] in environment?.windowFactory.assemblies.values.compactMap(\.window) ?? [] },
                                                   screens: environment.chromeDependencies.screens, session: environment.stores.session,
                                                   scheduler: environment.app.scheduler, settings: { [weak environment] in environment?.app.settings ?? AppSettings() },
                                                   placementMemory: { [weak environment] window in environment?.windowFactory.assembly(of: window)?.windowModel.placements },
                                                   changeSource: SystemDisplayChangeSource())
        placement.start()
        environment.windowFactory.windowDidAssemble.append { [weak placement] assembly in
            if let window = assembly.window { placement?.noteWindow(window) }
        }
        self.placement = placement
        let panels = environment.panels
        let helpSearch = HelpSearchHandler(library: panels?.helpLibrary ?? .bundled) { [weak panels] topic in panels?.showHelp(topic: topic) }
        helpSearch.register()
        self.helpSearch = helpSearch
        environment.refreshSystemPreferences()
        let facts = await LaunchNotices.gatherFacts(in: environment, health: await runHealthCheck(environment))
        offersReopenAfterCrash = await SessionLaunch.restore(in: environment, context: launchContext)
        let firstWindow = environment.windowFactory.frontmostAssembly?.window ?? environment.windowFactory.assemblies.values.first?.window
        LaunchInstrumentation.launchWindowShown(firstWindow)
        // VIEWS-G221: the spare window of the next ⌘N, after the first window and 2 s of idle
        // time (5 s after a launch that showed no window).
        let spares = environment.spareWindows
        spares.start(firstDelay: firstWindow?.isVisible == true ? spares.timing.idle : spares.timing.hiddenLaunch)
        externalRequests.spareWindows = spares
        windowRestorations.sessionRestored { [weak environment] in environment?.windowFactory.assemblies.values.compactMap(\.window) ?? [] }
        LaunchNotices.show(facts, in: environment)
        externalRequests.connect(environment.app)
        environment.startBackgroundServices()
        environment.operationActivity.onAllJobsFinished = { [weak self, weak environment] in
            guard let self, let environment else { return }
            self.operationsFinished(environment)
        }
        let launchKind = launchContext.kind
        let checksForUpdates = runMode == .normal
        Task { [weak environment] in
            // OPS-G010: after the windows are restored, without delaying them; then the
            // first-run assistant (DEV-199), then the update checks (MAC-G070: the one-time
            // question, then daily while allowed).
            await environment?.recovery?.runAtLaunch()
            guard let app = environment?.app else { return }
            await FirstRunAssistant.runIfNeeded(in: app, launch: launchKind)
            if checksForUpdates { environment?.commandHandlers.startUpdateChecks(in: app) }
        }
        await environment.notifications?.refreshAuthorization()
        environment.dockMenu?.refresh()
        environment.app.applicationDidBecomeActive()
        if let maintenance = environment.configuration.launchMaintenance {
            Task { await maintenance.run(in: environment) }
        }
    }

    /// Makes an environment the one the delegate serves (launch, tests).
    func adopt(_ environment: AppEnvironment) {
        self.environment = environment
        environment.app.onTerminationRequested = { NSApplication.shared.terminate(nil) }
    }

    /// Stops serving an environment (a test that adopted it tears it down).
    func detach(_ environment: AppEnvironment) {
        guard self.environment === environment else { return }
        environment.app.onTerminationRequested = nil
        self.environment = nil
    }

    /// MAC-G077: the integration health check (read-only; runs Launch Services' dynamic-services
    /// update on a new build). Its info bars appear after the session restore.
    private func runHealthCheck(_ environment: AppEnvironment) async -> IntegrationHealth {
        let lastBuild = environment.stores.session.lastLaunchedVersion
        let health = await DefaultFileViewerService().healthCheck(lastLaunchedBuild: lastBuild)
        if let issue = health.launchLocationIssue { Log.app.notice("Launch location issue: \(issue.rawValue, privacy: .public)") }
        if health.otherRegisteredCopy != nil { Log.app.notice("Another copy of MacExplorer is the default file manager") }
        return health
    }

    #if !DISTRIBUTION
    private func runSnapshot(_ request: LaunchArguments.SnapshotRequest) {
        let session = SnapshotSession(request: request, arguments: arguments)
        snapshot = session
        Task {
            let file = await session.run()
            if let environment = session.environment { adopt(environment) }
            let text = (file.map { "Snapshot: \($0.path)" } ?? "Snapshot failed") + "\n"
            FileHandle.standardError.write(Data(text.utf8))
            SnapshotSession.removeFixture()
            exit(file == nil ? 1 : 0)
        }
    }
    #endif

    // MARK: Termination

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let environment, runMode == .normal else { return .terminateNow }
        return QuitProtection.terminateReply(for: environment) { quit in
            NSApplication.shared.reply(toApplicationShouldTerminate: quit)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard runMode == .normal else { return }
        hotKeys?.stop()
        guard let environment else { return }
        lifecycle?.stop()
        environment.willTerminate()
        Self.removeArchiveCopiesBeforeExit()
    }

    /// Removes the preview copies of archive items (DEV-078, at launch; off the main thread, the
    /// store blocks on the disk).
    static func removeArchiveCopies(store: ArchiveTemporaryStore = .shared) async {
        await Task.detached(priority: .utility) { store.removeAll() }.value
    }

    /// Removes the preview copies before the process ends (DEV-078): on a private queue, waiting
    /// at most `timeout` (the next launch removes what is left). Returns whether it finished.
    @discardableResult
    nonisolated static func removeArchiveCopiesBeforeExit(store: ArchiveTemporaryStore = .shared, timeout: TimeInterval = 2) -> Bool {
        let done = DispatchSemaphore(value: 0)
        DispatchQueue(label: "de.macexplorer.app.archiveCleanup").async {
            store.removeAll()
            done.signal()
        }
        guard done.wait(timeout: .now() + timeout) == .success else {
            Log.app.notice("Removing the archive preview copies timed out at quit")
            return false
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        guard runMode == .normal, let environment else { return false }
        return Self.terminatesWithoutWindows(environment)
    }

    /// Whether MacExplorer quits once no browser window is left: only with
    /// `general.keepRunningWithoutWindows` off, and never while file operations run (OPS-049:
    /// closing windows never stops operations; the app quits after the last one ends).
    static func terminatesWithoutWindows(_ environment: AppEnvironment) -> Bool {
        !environment.app.settings[AppSettings.Keys.generalKeepRunningWithoutWindows] && !environment.app.operations.hasActiveJobs
    }

    /// The last file operation ended: without browser windows and with
    /// `general.keepRunningWithoutWindows` off, MacExplorer quits now (the close of the last
    /// window was deferred while the operations ran).
    private func operationsFinished(_ environment: AppEnvironment) {
        guard environment.app.windows.isEmpty, Self.terminatesWithoutWindows(environment) else { return }
        Log.app.notice("The last file operation ended without windows; quitting")
        NSApplication.shared.terminate(nil)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: Reopen and Dock (TAB-059, DEV-196, TAB-051)

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        handleReopen(hasVisibleWindows: flag)
    }

    /// The Dock-click rule (TAB-059): without visible windows the most recently used minimized
    /// window comes back, else a new window opens at the start location (the spare window when
    /// one is ready, VIEWS-G221); every window is first moved onto a screen. Returns `false`
    /// (handled).
    @discardableResult
    func handleReopen(hasVisibleWindows: Bool) -> Bool {
        guard let environment else { return true }
        let factory = environment.windowFactory
        for window in factory.assemblies.values.compactMap(\.window) {
            WindowPlacementCoordinator.moveOntoScreenIfNeeded(window, screens: environment.chromeDependencies.screens, session: environment.stores.session)
        }
        guard !hasVisibleWindows else { return false }
        if let minimized = factory.mostRecentMiniaturizedWindow {
            factory.activate(minimized)
        } else {
            let app = environment.app
            let spares = environment.spareWindows
            Task {
                if app.windows.isEmpty, let window = await spares.takeSpare(origin: .user) {
                    app.onWindowActivationRequested?(window)
                    return
                }
                _ = await app.openRouter.route(.reopen)
            }
        }
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        return environment?.dockMenu?.makeMenu()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        let links = urls.filter { !$0.isFileURL }
        if !files.isEmpty { externalRequests.open(files) }
        for link in links { urlHandler.handle(link.absoluteString) }
    }

    // MARK: Standard edit actions (MENUS-G10)

    @objc func cut(_ sender: Any?) { environment?.editActions.perform(#selector(NSText.cut(_:)), sender: sender) }
    @objc func copy(_ sender: Any?) { environment?.editActions.perform(#selector(NSText.copy(_:)), sender: sender) }
    @objc func paste(_ sender: Any?) { environment?.editActions.perform(#selector(NSText.paste(_:)), sender: sender) }
    @objc func pasteAsMove(_ sender: Any?) { environment?.editActions.perform(StandardEditActions.pasteAsMove, sender: sender) }
    @objc func selectAll(_ sender: Any?) { environment?.editActions.perform(#selector(NSText.selectAll(_:)), sender: sender) }
    // Undo and Redo reach the delegate only while no window's undo manager answers (no key
    // browser window, for example while the app is not active): the file history still acts.
    @objc func undo(_ sender: Any?) { environment?.editActions.perform(StandardEditActions.undo, sender: sender) }
    @objc func redo(_ sender: Any?) { environment?.editActions.perform(StandardEditActions.redo, sender: sender) }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let environment, let action = menuItem.action, StandardEditActions.command(for: action) != nil else { return false }
        return environment.editActions.validate(menuItem)
    }
}
