import AppKit
import ExplorerBrowserUI
import ExplorerChromeUI
import ExplorerCommands
import ExplorerCore
import ExplorerDesign
import ExplorerDialogsUI
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerPreview
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation
import Synchronization

/// The composition root (plan §4.1 rule 8, §4.2 "App"): opens the stores, builds the live
/// services, the app model and every app-wide UI service, registers the command handlers and
/// wires the UI contracts between ChromeUI, BrowserUI and the model.
///
/// One environment exists in the running app. The snapshot mode and every hosted test build
/// their own on temporary roots (``AppConfiguration``). The system integration (Apple Events,
/// Services, the global hot key, the menu bar) is installed by ``AppDelegate``, not here.
final class AppEnvironment {
    /// The configuration it was built with.
    let configuration: AppConfiguration
    /// The stores.
    let stores: StoreSet
    /// The app model.
    let app: AppModel
    /// The accessibility state every UI package shares.
    let accessibility: AccessibilityEnvironment
    /// View ▸ Text Size (A11Y-G081).
    let textScale: TextScale
    /// The F-key display preference (MENUS-G12).
    let functionKeys: FunctionKeyPreference
    /// System and file icons.
    let iconService: IconService
    /// Thumbnails.
    let thumbnailService: ThumbnailService
    /// Icons and thumbnails for the item views.
    let imageProvider: PreviewImageProvider
    /// The Quick Look preview extensions (refreshed after launch, PANE-085).
    let quickLookCatalog: QuickLookExtensionCatalog
    /// The services of the preview pane's renderers (PANE-081 … PANE-099): the same icon and
    /// thumbnail services, archive listings through ExplorerFileSystem's `ArchiveReader`, the
    /// Quick Look catalog, the preview conditions of the item views and the Preview Anyway
    /// allow-list of the model's Quick Look resolver (MAC-G010).
    let previewDependencies: PreviewDependencies
    /// The file and tag suggestions of the search field (SRCH-088, SEARCH-G017).
    let searchSuggestions: SpotlightSearchSuggestions
    /// Folder and package sizes of the details pane and the status bar (PANE-077, PANE-102).
    let folderSizes: FolderSizeService
    /// Git summaries of the details pane and the status bar (DEV-124, DEV-126).
    let gitSummaries: GitSummaryService
    /// Folder icons with their contents in the icon layouts (VIEW-155).
    let folderPreviews: FolderThumbnailComposer
    /// The shared services of the browser views.
    let browserEnvironment: BrowserEnvironment
    /// The shared services of the window chrome.
    let chromeDependencies: ChromeDependencies
    /// The services of the command handlers.
    let commandEnvironment: CommandEnvironment
    /// The registered command handlers.
    let commandHandlers: CommandHandlerSet
    /// The dynamic menu lists.
    let dynamicMenus: DynamicMenuProvider
    /// The environment of the dialog controllers (the dialog coordinator and the Dock progress).
    let dialogEnvironment: DialogEnvironment
    /// The windows and panels of the command handlers that `DialogPresenting` has no method for
    /// (Help, Collect Diagnostics…, the Attach Files sheet, the performance HUD …).
    private(set) var panels: AppCommandPanels!
    /// Previous Versions of the Properties window (released before an eject, DEVICES-G10).
    let fileVersions: FileVersionService
    /// Reconnects mapped network drives (DEV-045; `nil` without a mounter).
    let networkReconnection: NetworkReconnection?
    /// The MetricKit reports of the running app (MAC-G071; `nil` elsewhere).
    let metricKit: MetricKitRecorder?
    /// The browser windows.
    let windowFactory: WindowFactory
    /// The prewarmed spare window of the next ⌘N (VIEWS-G220, VIEWS-G221; started by the app
    /// delegate after the launch, by tests on their own).
    let spareWindows: SpareWindowController
    /// The caches warmed with the spare window (VIEWS-G221).
    let cachePrewarmer: CachePrewarmer
    /// Share pickers.
    let sharing: SharingServicePresenter
    /// Completion notifications (`nil` without a notification center).
    let notifications: UserNotificationPresenter?
    /// The Dock tile progress (`nil` without a Dock tile).
    let dockProgress: DockProgressController?
    /// The Dock menu.
    private(set) var dockMenu: DockMenuBuilder?
    /// Keeps the Mac awake while file operations run (OPS-049).
    let operationActivity: OperationActivityGuard
    /// AutoPlay for drives, memory cards and cameras inserted while MacExplorer runs (DEV-025).
    let autoPlay: AutoPlayCoordinator
    /// Recovery of interrupted file operations at relaunch and on volume mounts (OPS-G010; `nil`
    /// without the live operation engine).
    private(set) var recovery: OperationRecoveryCoordinator?
    /// The preview panes of the windows (weak; released before an eject, DEV-014).
    let previewPanes = NSHashTable<PreviewPaneViewController>.weakObjects()
    /// Releases the previews of a volume before an eject (DEV-014).
    private(set) var previewVolumeUser: PreviewVolumeUser!
    /// The launch notices of the first window (MAC-G071, MAC-G077).
    let launchBanners = LaunchBannerQueue()
    /// What the integration health bars' buttons do (MAC-G077; tests inject recording actions, so
    /// no system default changes).
    var integrationHealthActions: IntegrationHealthNotice.Actions
    /// The target of the menu-bar items.
    let menuTarget: MenuCommandTarget
    /// The standard edit actions of the responder chain (MENUS-G10).
    let editActions: StandardEditActions

    private let reduceMotion: ReduceMotionSetting
    /// Follows View ▸ Text Size for the preview panes and the Visual Look Up viewers (A11Y-G081).
    private var textScaleTracker: ObservationTracker?
    private var settingsToken: ObserverToken?
    private var factsToken: ObserverToken?
    private var wakeObserver: (any NSObjectProtocol)?
    private var environmentFacts: Set<MenuLayout.Fact> = [.continuityCameraAvailable]
    /// The refresh of the environment facts in flight (a newer request replaces it).
    private var factsRefresh: Task<Void, Never>?
    /// The number of finished refreshes of the environment facts (tests wait for it).
    private(set) var environmentFactsGeneration = 0

    // MARK: Creation

    /// Opens the stores of `configuration` and builds the environment.
    static func make(_ configuration: AppConfiguration) async -> AppEnvironment {
        let stores = await StoreSet.open(configuration.storeEnvironment, options: configuration.storeOptions)
        return AppEnvironment(configuration: configuration, stores: stores)
    }

    private init(configuration: AppConfiguration, stores: StoreSet) {
        self.configuration = configuration
        self.stores = stores
        // One administrator helper (D-55) for the engine's Continue as Administrator and the
        // access-denied page's commands (DEV-162).
        let administratorHelper = configuration.privilegedExecutor ?? AppleScriptPrivilegedExecutor(confirmation: EnginePrivilegedExecutor.ChosenByUser())
        var services = AppServices.live(stores: stores, applicationSupportDirectory: configuration.applicationSupportDirectory,
                                        descriptorBudget: configuration.descriptorBudget, privileged: EnginePrivilegedExecutor(executor: administratorHelper))
        configuration.customizeServices(&services)
        if let folder = configuration.trashFolder {
            let settingsStore = stores.settings
            services.useFolderTrash(folder, settings: { settingsStore.settings })
        }
        if let decorate = configuration.decorateOperations { services.operations = decorate(services.operations) }
        let app = AppModel(services: services, stores: stores)
        self.app = app
        integrationHealthActions = configuration.purpose == .production ? .live : .inert
        fileVersions = FileVersionService()
        metricKit = configuration.purpose == .production ? MetricKitRecorder(directory: Self.metricKitDirectory(in: configuration)) : nil
        if let mounter = (services.networkMounter as? LiveNetworkMounter)?.mounter {
            networkReconnection = NetworkReconnection(
                mounter: mounter, passwords: services.serverPasswords, store: stores.networkLocations,
                mountedShares: { [weak app] in await MainActor.run { app?.volumes.mountedShares ?? [] } },
                notifiesFailures: { [weak app] in
                    await MainActor.run { app?.settings[AppSettings.Keys.generalNotificationsNetworkDrivesNotReconnected] ?? false }
                },
                notifier: configuration.deviceNotifier
            )
        } else {
            networkReconnection = nil
        }
        let settings = app.settings
        let accessibility = configuration.accessibility ?? AccessibilityEnvironment.shared
        accessibility.apply(settings: settings)
        self.accessibility = accessibility
        textScale = TextScale(customFactor: settings.accessibility.textSize)
        functionKeys = FunctionKeyPreference()
        reduceMotion = ReduceMotionSetting(settings[AppSettings.Keys.accessibilityReduceMotion])
        let conditions = Self.previewConditions(reduceMotion: reduceMotion)
        iconService = IconService(source: configuration.iconSource ?? WorkspaceIconSource())
        thumbnailService = ThumbnailService(conditions: conditions)
        imageProvider = PreviewImageProvider(iconService: iconService, thumbnailService: thumbnailService)
        let catalog = QuickLookExtensionCatalog()
        quickLookCatalog = catalog
        // One Preview Anyway allow-list for the preview pane and Quick Look (MAC-G010).
        previewDependencies = PreviewDependencies(thumbnailService: thumbnailService, iconService: iconService,
                                                  archiveListing: ArchiveReader(processRunner: ProcessRunner()),
                                                  quickLookSupport: QuickLookSupport(catalog: catalog), conditions: conditions,
                                                  permissions: app.quickLook.permissions)
        searchSuggestions = SpotlightSearchSuggestions(app: app, spotlight: configuration.spotlight, volumes: configuration.suggestionVolumes,
                                                       homeDirectory: services.homeDirectory)
        folderSizes = FolderSizeService()
        gitSummaries = GitSummaryService(service: configuration.gitStatus) { [weak app] in app?.settings ?? AppSettings() }
        folderPreviews = FolderThumbnailComposer(thumbnailService: thumbnailService)

        let browser = BrowserEnvironment(accessibility: accessibility, textScale: textScale, functionKeys: functionKeys, imageProvider: imageProvider,
                                         menuPopper: configuration.menuPopper, previewConditions: conditions)
        browser.folderPreviews = folderPreviews
        // DEV-162: another user's denied folder gets the "You don't currently have permission to
        // access this folder" page.
        browser.folderOwnership = configuration.folderOwnership ?? FolderOwnerLookup()
        browserEnvironment = browser
        let chrome = ChromeDependencies(environment: accessibility, icons: IconServiceLocationIcons(iconService: iconService),
                                        screens: configuration.screens ?? SystemScreens(), menuPopper: configuration.menuPopper,
                                        functionKeys: functionKeys.formatter, pasteboard: configuration.pasteboard, showsMenus: configuration.showsMenus)
        chrome.searchSuggestions = searchSuggestions
        chrome.textScale = textScale
        chrome.imageProvider = imageProvider
        chrome.folderSizes = folderSizes
        chrome.gitSummaries = gitSummaries
        chrome.networkSharing = configuration.networkSharing
        let preview = previewDependencies
        let panes = previewPanes
        chrome.previewPaneFactory = {
            let pane = PreviewPaneViewController(registry: .standard(preview), conditions: conditions)
            panes.add(pane)
            return pane
        }
        chromeDependencies = chrome

        let commands = CommandEnvironment.live(stores: stores, applications: services.applications, volumeReleaser: services.volumes as? VolumeMonitor,
                                               notifier: configuration.deviceNotifier,
                                               operationServices: (services.undo as? LiveUndoExecutor)?.executor.services)
        commands.textScale = textScale
        commands.archiveEncodings = services.locations.archives as? ArchiveReader
        commands.folderSharing = LiveFolderSharing(administrator: VettedAdministratorCommands())
        // Renaming the startup volume (DEV-016) and Turn On Indexing (SRCH-102) run through the
        // vetted administrator path (D-55).
        commands.administrator = VettedAdministratorCommands()
        commands.versionProbe = LivePreviousVersionProbe(service: fileVersions)
        // DEV-162: Get Access Permanently… hands the helper to `PermissionsJob`, Open as
        // Administrator (Read-Only) lists the folder through it.
        commands.privileged = administratorHelper
        commands.administratorFolders = AdministratorFolderBrowser(privileged: administratorHelper)
        // MAC-G070: only the running app on the user's data checks for updates (never snapshots
        // or hosted tests); the command stays hidden in builds without a signing certificate.
        if configuration.purpose == .production { commands.updates = LiveUpdater() }
        commandEnvironment = commands
        commandHandlers = ExplorerCommandHandlers.install(in: app, environment: commands)
        chrome.commandMenuEntries = ChromeMenuEntries.provider(commandHandlers.menus)
        app.commandFinder.menuItems = CommandFinderMenuItems.provider(commandHandlers.menus)
        dynamicMenus = DynamicMenuProvider(app: app, commandMenus: commandHandlers.menus, icons: chrome.icons)
        let menuTarget = MenuCommandTarget(app: app)
        self.menuTarget = menuTarget
        editActions = StandardEditActions(target: menuTarget)
        // MENUS-G9: a menu opened from the keyboard validates like one opened with the pointer;
        // only a key equivalent being matched counts as a key press.
        commands.isHandlingKeyEvent = { [weak menuTarget] in menuTarget?.isHandlingKeyEquivalent ?? false }
        // TAB-014: ⌘ with a keypad digit selects no tab; the key event is the one the menu target
        // validates (the event being handled, else the one that dispatched the command).
        commands.isNumericKeypadKeyEvent = { [weak menuTarget] in
            MenuCommandTarget.isNumericKeypadDigit(menuTarget?.keyEventInFlight)
        }

        let dialogEnvironment = DialogEnvironment(app: app, accessibility: accessibility, imageProvider: imageProvider,
                                                  systemActions: SystemDialogActions(homeDirectory: services.homeDirectory), pasteboard: configuration.pasteboard)
        self.dialogEnvironment = dialogEnvironment
        let factory = WindowFactory(app: app, browserEnvironment: browserEnvironment, chromeDependencies: chrome)
        factory.makesWindowsRestorable = configuration.purpose == .production
        windowFactory = factory
        spareWindows = SpareWindowController(app: app, factory: factory, screens: chrome.screens)
        cachePrewarmer = CachePrewarmer(iconService: iconService)
        spareWindows.prewarmer = cachePrewarmer
        commands.application = AppApplicationActions(windowIDs: { [weak app] in app?.windows.map(\.id) ?? [] },
                                                     windowLookup: { [weak factory] id in factory?.nsWindow(for: id) })
        // MENUS-G9: ⌘⌫ and ⌦ in an editing field go to the field editor of the key browser
        // window (found through the window factory, so it works while the app is not active).
        commands.forwardDeleteKeyToFieldEditor = { [weak app, weak factory, weak menuTarget] in
            Self.forwardDeleteKey(to: app?.keyWindowID.flatMap { factory?.nsWindow(for: $0) } ?? NSApp.keyWindow,
                                  event: menuTarget?.dispatchedKeyEvent ?? NSApp.currentEvent)
        }
        chrome.quickLook = { [weak factory] window in factory?.assembly(for: window.id)?.preview }
        sharing = SharingServicePresenter(windowLookup: { [weak factory] id in factory?.nsWindow(for: id) })
        if let center = configuration.notificationCenter {
            notifications = UserNotificationPresenter(center: center) { [weak app] action in
                guard let app else { return }
                Self.performNotificationAction(action, app: app)
            }
        } else {
            notifications = nil
        }
        if let tile = configuration.dockTile {
            dockProgress = DockProgressController(center: app.operations, environment: dialogEnvironment, tile: tile,
                                                  applicationIcon: NSApp.applicationIconImage, requestAttention: { NSApp.requestUserAttention(.informationalRequest) })
        } else {
            dockProgress = nil
        }
        operationActivity = OperationActivityGuard(center: app.operations)
        autoPlay = AutoPlayCoordinator(app: app, notifier: configuration.deviceNotifier)
        panels = AppCommandPanels(environment: self)
        previewVolumeUser = PreviewVolumeUser { [weak self] mountPoint in await self?.releasePreviews(onVolumeAt: mountPoint) }
        if let operationServices = (app.services.undo as? LiveUndoExecutor)?.executor.services {
            let coordinator = OperationRecoveryCoordinator(app: app, recovery: OperationRecovery(services: operationServices))
            coordinator.notifier = configuration.deviceNotifier
            recovery = coordinator
        }
        wire()
    }

    /// The folder of the MetricKit reports, `~/Library/Logs/MacExplorer/Diagnostics` (MAC-G071;
    /// read by Collect Diagnostics…).
    static func metricKitDirectory(in configuration: AppConfiguration) -> URL {
        configuration.resolvedLogsDirectory.appending(component: "Diagnostics", directoryHint: .isDirectory)
    }

    // MARK: Wiring

    private func wire() {
        app.dialogs = configuration.makeDialogs?(self) ?? DialogPresenterFactory.make(for: self)
        app.notifications = notifications
        // VIEW-203: Refresh drops the folder's cached thumbnails.
        app.thumbnails = thumbnailService
        notifications?.otherResponse = { [weak autoPlay] identifier, userInfo in
            Task { await autoPlay?.handleResponse(actionIdentifier: identifier, userInfo: userInfo) }
        }
        // DEV-101: a notification's model button (Delete Oldest Items) goes back to the model.
        notifications?.buttonChosen = { [weak app] buttonID, requestID in
            app?.notificationButtonChosen(buttonID, requestID: requestID)
        }
        app.sharing = sharing
        commandEnvironment.panels = panels
        connectPreviewPanes()
        // OPS-024: a drag over the content area shows its drop description in the window's status
        // bar, as the chrome's drop targets (tabs, breadcrumb, navigation pane) already do.
        browserEnvironment.dropStatusChanged = { [weak chrome = chromeDependencies] text, windowID in
            chrome?.dropStatus.set(text, windowID: windowID)
        }
        windowFactory.install()
        // VIEWS-G221: every new window (⌘N, the global shortcut, Services, reveal, Go and drive
        // commands, links) is the spare window when one is ready.
        app.spareWindowSource = { [weak spares = spareWindows] location, selecting, origin in
            await spares?.takeSpare(at: location, selecting: selecting, origin: origin)
        }
        browserEnvironment.contextMenuSections = { [weak self] _, context in
            self?.contextMenuSections(for: context) ?? ContextMenuDynamicSections()
        }
        chromeDependencies.addressResolutionHandler = ExplorerCommandHandlers.addressResolutionHandler(for: commandHandlers)
        dialogEnvironment.openFolder = { [weak app] url in
            guard let app else { return }
            Task { _ = await app.openRouter.route(.folders([url])) }
        }
        dialogEnvironment.openItem = { [weak app] url in
            guard let app else { return }
            Task { await app.openIntents.openFiles([url], window: app.keyWindow) }
        }
        dialogEnvironment.showItems = { [weak app] urls in
            guard let app, !urls.isEmpty else { return }
            Task { _ = await app.showItems(urls, in: app.keyWindow) }
        }
        // OPS-G012: a cancelled copy offers [Resume] in File Operations; it restarts from its
        // journal.
        if let recovery {
            dialogEnvironment.resumeCopy = { [weak recovery] id in await recovery?.resumeCancelledCopy(id) ?? false }
        }
        dockMenu = DockMenuBuilder(app: app, provider: dynamicMenus)
        dynamicMenus.differentiatesWithoutColor = { [weak accessibility] in accessibility?.differentiatesWithoutColor ?? false }
        app.dispatcher.environmentFacts = { [weak self] in self?.environmentFacts ?? [] }
        app.onHistoryCleared = { [weak self] in self?.historyCleared() }
        settingsToken = app.observeSettings([]) { [weak self] in self?.settingsChanged() }
        observeEnvironmentFactTriggers()
        refreshEnvironmentFacts()
        operationActivity.start()
    }

    // MARK: Preview feedback and text scale (A11Y-G020, A11Y-G121, A11Y-G081, DEV-131)

    /// Every preview pane the chrome creates announces through the app's announcement center,
    /// reports failures through the user feedback (the window's status-bar message, its
    /// announcement and the alert sound) and follows View ▸ Text Size live.
    private func connectPreviewPanes() {
        let makePane = chromeDependencies.previewPaneFactory
        chromeDependencies.previewPaneFactory = { [weak self] in
            let pane = makePane?() ?? PreviewPaneViewController(registry: PreviewProviderRegistry(providers: []))
            self?.connect(pane)
            return pane
        }
        textScaleTracker = ObservationTracker.track { [weak self] in self?.textScaleChanged() }
    }

    /// Connects a preview pane to the feedback and the text scale of the app.
    private func connect(_ pane: PreviewPaneViewController) {
        pane.feedback = previewFeedback(key: "preview", scope: nil) { [weak self, weak pane] in
            self?.windowID(of: pane?.view.window) ?? self?.app.keyWindowID
        }
        pane.textScale = textScale.factor
    }

    /// The text scale changed: every open preview pane and Visual Look Up viewer relayouts.
    private func textScaleChanged() {
        let factor = textScale.factor
        for pane in previewPanes.allObjects where pane.textScale != factor { pane.textScale = factor }
        panels?.applyTextScale(factor)
    }

    /// The browser window model of an `NSWindow` (`nil` for other windows).
    func windowID(of window: NSWindow?) -> UUID? {
        windowFactory.assembly(of: window)?.windowModel.id
    }

    /// ExplorerPreview's host connection: announcements go to the announcement center under
    /// `key` (`AnnouncementPriority` shares the raw values of `NSAccessibilityPriorityLevel`), in
    /// `scope` or, without one, in the scope of the window `windowID` names; a failure becomes the
    /// window's status-bar message with its announcement and the user's alert sound.
    func previewFeedback(key: String, scope: AnnouncementScope?, windowID: @escaping () -> UUID?) -> PreviewFeedback {
        PreviewFeedback(
            announce: { [weak app] text, level in
                let priority = AnnouncementPriority(rawValue: level.rawValue) ?? .medium
                let resolvedScope = scope ?? windowID().map(AnnouncementScope.window) ?? .global
                app?.announcements.announce(text, category: .navigation, key: key, priority: priority, scope: resolvedScope)
            },
            reportFailure: { [weak app] text in
                app?.feedback.report(text, category: .feedback, kind: .error, windowID: windowID(), beep: true, priority: .high)
            }
        )
    }

    /// Refreshes the environment facts when drives come and go, when the app becomes active and
    /// after wake (a disc burner connected meanwhile, CMD-282).
    private func observeEnvironmentFactTriggers() {
        factsToken = app.addObserver { [weak self] event in
            switch event {
            case .volumesChanged, .didBecomeActive: self?.refreshEnvironmentFacts()
            default: break
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshEnvironmentFacts() }
        }
    }

    /// Sends the delete key being handled to the field editor of `window` while a field edits:
    /// ⌘⌫ deletes to the start of the line, ⌦ and ⇧⌦ forward (MENUS-G9). Returns whether a field
    /// editor took it.
    static func forwardDeleteKey(to window: NSWindow?, event: NSEvent?) -> Bool {
        guard let editor = window?.firstResponder as? NSTextView, editor.isFieldEditor else { return false }
        let key = event?.charactersIgnoringModifiers?.unicodeScalars.first?.value
        let forward = key == UInt32(NSDeleteFunctionKey)
        editor.doCommand(by: forward ? #selector(NSResponder.deleteForward(_:)) : #selector(NSResponder.deleteToBeginningOfLine(_:)))
        return true
    }

    /// MacExplorer's history was cleared (Tools ▸ Clear History, Settings ▸ Privacy ▸ Clear):
    /// the Dock's recent documents go too (NAV-141, CMD-044).
    private func historyCleared() {
        configuration.clearDockRecents?()
        dockMenu?.refresh()
    }

    /// Starts the background services of a launch after the session restore: the volume users
    /// of an eject (DEVICES-G10), the reconnection of mapped drives (DEV-045), AutoPlay
    /// (DEV-025), the recovery of journals that wait for a volume (OPS-G010) and MetricKit
    /// (MAC-G071), and prepares the entries of Find Command or Folder… (PAL-002). The app model
    /// runs the name index itself (SRCH-106). The automatic rules (RULE-010) and freeing uploaded cloud files
    /// (DEV-210) start only in the production app, never in tests, snapshots or headless modes.
    func startBackgroundServices() {
        if configuration.purpose == .production {
            app.rules.start()
            app.cloudSpace.start()
        }
        autoPlay.start()
        recovery?.start()
        if let monitor = app.services.volumes as? VolumeMonitor {
            let users: [any VolumeUser] = [configuration.gitStatus, fileVersions, previewVolumeUser]
            Task { _ = await VolumeUsers.register(users, with: monitor) }
        }
        networkReconnection?.start(triggers: configuration.reconnectTriggers)
        metricKit?.start()
        app.commandFinder.prepare()
    }

    private func settingsChanged() {
        let settings = app.settings
        accessibility.apply(settings: settings)
        textScale.apply(settings: settings)
        reduceMotion.update(settings[AppSettings.Keys.accessibilityReduceMotion])
    }

    /// The facts only the app knows (menu conditions): Apple Intelligence, Bluetooth File
    /// Exchange and Continuity Camera (CMD-273: AppKit fills and hides the system's "Import from
    /// iPhone or iPad" items itself, depending on the devices nearby, so the fact only says that
    /// the system offers the feature: every Mac running macOS 26), merged with the facts of the
    /// command services: `burnerPresent` while a disc burner is connected (CMD-282). Runs at
    /// launch, when the volumes change, when the app becomes active and after wake.
    func refreshEnvironmentFacts() {
        factsRefresh?.cancel()
        let handlers = commandHandlers
        factsRefresh = Task { [weak self] in
            let system = await Task.detached { () -> Set<MenuLayout.Fact> in
                var facts: Set<MenuLayout.Fact> = [.continuityCameraAvailable]
                if SystemLanguageModelProvider().availability.isAvailable { facts.insert(.appleIntelligenceAvailable) }
                if FileManager.default.fileExists(atPath: "/System/Applications/Utilities/Bluetooth File Exchange.app") {
                    facts.insert(.bluetoothFileExchangeInstalled)
                }
                return facts
            }.value
            let services = await handlers.environmentFacts()
            guard !Task.isCancelled, let self else { return }
            self.environmentFacts = system.union(services)
            self.environmentFactsGeneration += 1
        }
    }

    /// The dynamic context-menu sections of the command lists (Open With, Move To / Copy To,
    /// Extract To, New ▸ templates, columns …); every section fills its submenu when it opens.
    private func contextMenuSections(for context: CommandContext) -> ContextMenuDynamicSections {
        var sections = ContextMenuDynamicSections()
        let sources = DynamicCommandMenus.supportedSources.subtracting([.tags, .history])
        for source in sources {
            sections.providers[source] = { [weak self] request in
                guard let self else { return [] }
                return AsyncMenuSection.entries(source: source, parent: request.parentCommand ?? .fileOpenWith, context: context, provider: self.dynamicMenus)
            }
        }
        return sections
    }

    /// Runs the Show action of a completion notification.
    static func performNotificationAction(_ action: UserNotificationRequest.Action, app: AppModel) {
        switch action {
        case .showFolder(let url):
            Task { _ = await app.openRouter.route(.folders([url])) }
        case .showSummary:
            app.dialogs?.showFileOperations()
        case .none:
            break
        }
    }

    // MARK: Alerts

    /// The alerts of the app itself (quit protection, Debug menu): through the dialog presenter,
    /// or DialogsUI's alert directly while no presenter is installed.
    private lazy var fallbackAlerts = ConfirmationDialogs(
        environment: dialogEnvironment, host: AppKitDialogHost(),
        placement: DialogPlacementResolver(browserWindow: { [weak factory = windowFactory] id in factory?.nsWindow(for: id) })
    )

    /// Answers the app's own alerts instead of showing them (tests).
    var alertOverride: ((AlertRequest, DialogAnchor) async -> AlertResponse)?

    /// Shows an alert and returns the answer.
    func showAlert(_ request: AlertRequest, anchor: DialogAnchor) async -> AlertResponse {
        if let alertOverride { return await alertOverride(request, anchor) }
        if let dialogs = app.dialogs { return await dialogs.showAlert(request, anchor: anchor) }
        return await fallbackAlerts.showAlert(request, anchor: anchor)
    }

    // MARK: Preview conditions

    private static func previewConditions(reduceMotion: ReduceMotionSetting) -> PreviewSystemConditions {
        var conditions = PreviewSystemConditions.live(reduceMotionSetting: .followSystem)
        let system = conditions.reduceMotion
        conditions.reduceMotion = { reduceMotion.forcesReducedMotion || system() }
        return conditions
    }

    // MARK: Teardown

    /// The app quits: the window order of the screen is reported first, so the session that
    /// `AppModel.applicationWillTerminate()` writes restores the windows in z-order (TAB-070).
    func willTerminate() {
        windowFactory.reportWindowOrder()
        app.applicationWillTerminate()
    }

    /// Closes every window and releases the model (tests; the app process ends instead).
    func tearDown() {
        settingsToken?.cancel()
        settingsToken = nil
        textScaleTracker?.invalidate()
        textScaleTracker = nil
        factsToken?.cancel()
        factsToken = nil
        factsRefresh?.cancel()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        spareWindows.stop()
        operationActivity.stop()
        autoPlay.stop()
        recovery?.stop()
        launchBanners.cancel()
        networkReconnection?.stop()
        metricKit?.stop()
        panels.tearDown()
        for window in app.windows { app.closeWindow(window) }
        app.tearDown()
        // The window factory releases the views of closed tabs one turn later; an environment
        // that goes away now releases them at once, so no browser view keeps following its
        // folder (whose temporary files a test removes next) after the environment.
        let cache = browserEnvironment.viewCache
        for id in cache.liveTabIDs { cache.tabClosed(id) }
    }
}

/// `accessibility.reduceMotion = always` for the preview conditions, readable off the main actor.
nonisolated final class ReduceMotionSetting: Sendable {
    private let value: Mutex<AppSettings.ReduceMotion>

    init(_ initial: AppSettings.ReduceMotion) {
        value = Mutex(initial)
    }

    /// Stores the setting.
    func update(_ setting: AppSettings.ReduceMotion) {
        value.withLock { $0 = setting }
    }

    /// Whether the setting forces reduced motion.
    var forcesReducedMotion: Bool { value.withLock { $0 == .always } }
}
