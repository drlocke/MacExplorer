import ExplorerCore
import ExplorerFileSystem
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// The kind of cloud folder a folder lies in (``AppModel/cloudFolderKind(of:)``).
public nonisolated enum CloudFolderKind: Hashable, Sendable {
    /// iCloud Drive: `~/Library/Mobile Documents` or a home folder that iCloud Desktop &
    /// Documents stores there.
    case iCloudDrive
    /// Another File Provider domain (`~/Library/CloudStorage/<Provider>`).
    case providerDomain
}

/// The model of the application: the services and stores, the settings mirror, the windows and
/// every app-wide model object (clipboard, operations, undo, commands, key bindings,
/// announcements, resource policy). The app target creates one `AppModel`, injects the UI
/// contracts (``dialogs``, ``notifications``, ``sharing``) and calls the lifecycle hooks.
///
/// Settings (VIEW-076): ``settings`` mirrors `SettingsStore` and every window updates within
/// one run-loop turn of a change; view settings stay per folder (``ViewSettingsService``).
@Observable
public final class AppModel {
    // MARK: Services and stores

    /// The services.
    @ObservationIgnored public let services: AppServices
    /// The model's clock and timers (``AppServices/scheduler``).
    @ObservationIgnored public var scheduler: any ModelScheduling { services.scheduler }
    /// The user's home folder (``AppServices/homeDirectory``).
    @ObservationIgnored public var homeDirectory: URL { services.homeDirectory }
    /// The stores.
    @ObservationIgnored public let stores: StoreSet
    /// The effective settings (a mirror of `SettingsStore`).
    public private(set) var settings: AppSettings

    /// The location providers (plan §4.2 extension point).
    @ObservationIgnored public let locationProviders = LocationProviderRegistry()
    /// The shared directory models (VIEWS-G281).
    @ObservationIgnored public let directoryModels: DirectoryModelRegistry
    /// The folder provider.
    @ObservationIgnored public let folderProvider: FolderLocationProvider
    /// The search results provider.
    @ObservationIgnored public let searchProvider: SearchResultsProvider
    /// Per-folder view settings.
    @ObservationIgnored public let viewSettingsService: ViewSettingsService

    // MARK: Virtual locations

    /// The standard and special folders (DEV-113, DEV-114, DEV-116).
    @ObservationIgnored public let specialFolders: SpecialFolders
    /// The parsed trees of browsed archives (archive locations and the navigation tree).
    @ObservationIgnored public let archiveTrees: ArchiveTreeCache
    /// Opens `.savedSearch` files (SRCH-090).
    @ObservationIgnored public let savedSearches: SavedSearchProvider
    /// Keeps the name index in step with its settings (SRCH-106).
    @ObservationIgnored public private(set) var nameIndex: NameIndexController!
    /// The Home page (PANE-040 … PANE-050).
    public var home: HomeModel { storageHome }
    @ObservationIgnored private var storageHome: HomeModel!
    /// The Trash (DEV-094, DEV-106, DEVICES-G8).
    public var trash: TrashModel { storageTrash }
    @ObservationIgnored private var storageTrash: TrashModel!
    /// The network neighbourhood (DEV-041, DEV-043).
    public var network: NetworkModel { storageNetwork }
    @ObservationIgnored private var storageNetwork: NetworkModel!
    /// Cameras and phones (DEV-028).
    public var devices: DevicesModel { storageDevices }
    @ObservationIgnored private var storageDevices: DevicesModel!
    /// The Gallery (PANE-058, PANE-062).
    public var gallery: GalleryModel { storageGallery }
    @ObservationIgnored private var storageGallery: GalleryModel!
    /// The disk space analyses and duplicate searches (DEV-206 … DEV-209).
    public var storage: StorageCenter { storageStorage }
    @ObservationIgnored private var storageStorage: StorageCenter!
    /// The automatic rules (RULE-001). They run only after ``RulesCenter/start()``.
    public var rules: RulesCenter { rulesStorage }
    @ObservationIgnored private var rulesStorage: RulesCenter!
    /// Frees the space of uploaded cloud files (DEV-210), only after ``CloudSpaceCenter/start()``.
    public var cloudSpace: CloudSpaceCenter { cloudSpaceStorage }
    @ObservationIgnored private var cloudSpaceStorage: CloudSpaceCenter!
    /// The servers and their status (SRV-001).
    public var servers: ServerCenter { serversStorage }
    @ObservationIgnored private var serversStorage: ServerCenter!
    /// The providers of the virtual locations (registered with ``locationProviders``).
    @ObservationIgnored public private(set) var virtualProviders = VirtualLocationProviders()
    /// Model-to-model events (``addObserver(_:)``).
    @ObservationIgnored let modelEvents = ObserverList<AppModelEvent>()

    // MARK: App-wide models

    /// VoiceOver announcements (A11Y-G020).
    @ObservationIgnored public let announcements: AnnouncementCenter
    /// Status-bar messages with announcements and beeps (A11Y-G121).
    @ObservationIgnored public let feedback: UserFeedback
    /// Navigation, tab and view announcements (A11Y-G028).
    public var navigationAnnouncements: NavigationAnnouncements { storageNavigationAnnouncements }
    @ObservationIgnored private var storageNavigationAnnouncements: NavigationAnnouncements!
    /// External folder change announcements (A11Y-G022).
    public var folderChangeAnnouncer: FolderChangeAnnouncer { storageFolderChangeAnnouncer }
    @ObservationIgnored private var storageFolderChangeAnnouncer: FolderChangeAnnouncer!
    /// The file clipboard (OPS-001 … OPS-012).
    public var clipboard: FileClipboard { storageClipboard }
    @ObservationIgnored private var storageClipboard: FileClipboard!
    /// File operations.
    public var operations: FileOperationCenter { storageOperations }
    @ObservationIgnored private var storageOperations: FileOperationCenter!
    /// The undo history.
    public var undo: UndoCoordinator { storageUndo }
    @ObservationIgnored private var storageUndo: UndoCoordinator!
    /// Drag and drop contents (OPS-007, OPS-035, DEV-081).
    public var dragPasteboard: DragPasteboard { storageDragPasteboard }
    @ObservationIgnored private var storageDragPasteboard: DragPasteboard!
    /// The drop-box warning (NAV-G022).
    public var destinationPreflight: DestinationPreflight { storageDestinationPreflight }
    @ObservationIgnored private var storageDestinationPreflight: DestinationPreflight!
    /// The commands.
    @ObservationIgnored public let commands = CommandRegistry()
    /// Dispatches commands from every surface.
    public var dispatcher: CommandDispatcher { storageDispatcher }
    @ObservationIgnored private var storageDispatcher: CommandDispatcher!
    /// Canonical and effective shortcuts (MENUS-G2).
    public var keyBindings: KeyBindingRegistry { storageKeyBindings }
    @ObservationIgnored private var storageKeyBindings: KeyBindingRegistry! // lint:allow implicitly unwrapped "…Registry!", not try!
    /// The entries of Find Command or Folder… (PAL-002).
    public var commandFinder: CommandFinder { storageCommandFinder }
    @ObservationIgnored private var storageCommandFinder: CommandFinder!
    /// The start location (NAV-120, TAB-035).
    public var startLocations: StartLocationResolver { storageStartLocations }
    @ObservationIgnored private var storageStartLocations: StartLocationResolver!
    /// Reopen Closed Tab / Window (TAB-080).
    public var closedItems: ClosedItemStack { storageClosedItems }
    @ObservationIgnored private var storageClosedItems: ClosedItemStack!
    /// Tab titles (TAB-019).
    public var titles: TabTitleProvider { storageTitles }
    @ObservationIgnored private var storageTitles: TabTitleProvider!
    /// Window titles (TAB-048, TABS-G18).
    public var windowTitles: WindowTitleProvider { storageWindowTitles }
    @ObservationIgnored private var storageWindowTitles: WindowTitleProvider!
    /// Tab activity tiers (TABS-G10).
    public var activity: TabActivityController { storageActivity }
    @ObservationIgnored private var storageActivity: TabActivityController!
    /// Memory, thermal and power policy (TABS-G15, VIEWS-G284).
    public var resources: ResourcePolicy { storageResources }
    @ObservationIgnored private var storageResources: ResourcePolicy!
    /// The system observers of the resource policy.
    public var memoryMonitor: MemoryPressureMonitor { storageMemoryMonitor }
    @ObservationIgnored private var storageMemoryMonitor: MemoryPressureMonitor!
    /// The loading policy of network and slow volumes (VIEWS-G273).
    public var volumePolicy: VolumePolicy { storageVolumePolicy }
    /// The volumes' capacities and server responsiveness (DEV-002, VIEW-172, DEV-052).
    public var capacities: VolumeCapacities { storageCapacities }
    @ObservationIgnored private var storageCapacities: VolumeCapacities!
    @ObservationIgnored private var storageVolumePolicy: VolumePolicy!
    /// The remembered search scope (SEARCH-G002).
    public var searchScopeMemory: SearchScopeMemory { storageSearchScopeMemory }
    @ObservationIgnored private var storageSearchScopeMemory: SearchScopeMemory!
    /// Opening items (TAB-028, TAB-033).
    public var openIntents: OpenIntentResolver { storageOpenIntents }
    @ObservationIgnored private var storageOpenIntents: OpenIntentResolver!
    /// External open requests (TAB-034).
    public var openRouter: OpenRequestRouter { storageOpenRouter }
    @ObservationIgnored private var storageOpenRouter: OpenRequestRouter!
    /// Opening aliases and links (DEV-176, DEV-178).
    public var links: LinkOpening { storageLinks }
    @ObservationIgnored private var storageLinks: LinkOpening!
    /// Quick Look items (MAC-G008, MAC-G010).
    public var quickLook: QuickLookItemResolver { storageQuickLook }
    @ObservationIgnored private var storageQuickLook: QuickLookItemResolver!
    /// Menu facts of items that need settings or lookups (CMD-270, CMD-271, CMD-278, CMD-279).
    public var itemFacts: ItemFactsProvider { storageItemFacts }
    @ObservationIgnored private var storageItemFacts: ItemFactsProvider!
    /// The validation of restored background tabs (TABS-G14).
    var restoreValidator: SessionRestoreValidator { storageRestoreValidator }
    @ObservationIgnored private var storageRestoreValidator: SessionRestoreValidator!
    /// Other apps' file progress in the visible folders (MAC-G050).
    public var foreignProgress: ForeignProgressCenter { storageForeignProgress }
    @ObservationIgnored private var storageForeignProgress: ForeignProgressCenter!
    /// The burn folders of drives with blank media (DEV-038).
    public var burnFolders: BurnFolders { storageBurnFolders }
    @ObservationIgnored private var storageBurnFolders: BurnFolders!

    /// The item of Remember for Comparison (CMP-011); kept until the app quits.
    public var rememberedForComparison: FileItem?

    // MARK: UI contracts (injected by the app)

    /// Every dialog (ExplorerDialogsUI).
    public var dialogs: (any DialogPresenting)? {
        didSet { services.dialogBridge.target.dialogs = dialogs }
    }
    /// Local notifications.
    @ObservationIgnored public var notifications: (any NotificationPresenting)?
    /// Share pickers.
    @ObservationIgnored public var sharing: (any SharingPresenting)?
    /// The thumbnail cache of the item views (the app's `ThumbnailService`): Refresh drops the
    /// refreshed folder's thumbnails (VIEW-203); `nil` without thumbnails (tests).
    @ObservationIgnored public var thumbnails: (any ThumbnailInvalidating)?

    /// Called when a window model was created: the app creates its `NSWindow`.
    @ObservationIgnored public var onWindowOpened: ((WindowModel) -> Void)?
    /// Called when a window model closed: the app closes its `NSWindow`.
    @ObservationIgnored public var onWindowClosed: ((WindowModel) -> Void)?
    /// Called when a window should come to the front (external requests, reopen).
    @ObservationIgnored public var onWindowActivationRequested: ((WindowModel) -> Void)?
    /// Called with every navigation request of every tab, including the first navigation of a
    /// new tab (NAV-001; tests observe external requests, which open tabs and windows, with it).
    @ObservationIgnored var navigationRequestObserver: ((TabModel, Location) -> Void)?
    /// Called when the last window closed and `general.keepRunningWithoutWindows` is off.
    @ObservationIgnored public var onTerminationRequested: (() -> Void)?
    /// Called after Clear MacExplorer History (every path goes through ``clearHistory()``): the
    /// app clears the Dock's recent folders (`NSDocumentController.clearRecentDocuments`).
    @ObservationIgnored public var onHistoryCleared: (() -> Void)?
    /// Whether ``applicationWillTerminate()`` ran: windows closed from now on close with
    /// ``CloseReason/appQuit``.
    public private(set) var isTerminating = false

    // MARK: State

    /// The browser windows (never the spare window), front to back (TAB-046): a new window opens
    /// in front, the key window moves to the front, and the app reports other changes with
    /// ``updateWindowOrder(frontToBack:)``. Each window's ``WindowModel/zOrder`` is its index.
    public private(set) var windows: [WindowModel] = []
    /// The key browser window (it becomes the frontmost window).
    public var keyWindowID: UUID? {
        didSet {
            guard keyWindowID != oldValue else { return }
            announcements.keyWindowID = keyWindowID
            if let keyWindowID { bringToFront(keyWindowID) }
            foreignProgress.visibleFoldersChanged()
            activity.recompute()
        }
    }
    /// Whether the app is active.
    public private(set) var isApplicationActive = true
    /// The mounted volumes.
    public private(set) var volumes = VolumeList()
    /// The cloud roots of the breadcrumb (NAV-009).
    public private(set) var cloudRoots: [Location.VolumeSnapshot.CloudRoot] = []
    /// The home folders iCloud Desktop & Documents stores in iCloud Drive (DEV-075), re-read with
    /// the cloud roots and on every activation (the user toggles the option in System
    /// Settings). They are no cloud roots: the breadcrumb and the navigation pane stay as they
    /// are, but the folders and their contents count as cloud folders (Status column).
    public private(set) var iCloudSyncedHomeFolders: [URL] = []
    /// Localized display names of folders by normalized path (NAV-161, breadcrumbs and titles).
    public private(set) var folderDisplayNames: [String: String] = [:]
    /// The type-ahead delay (`accessibility.typeAheadDelay`, at least 3 s with Slow Keys).
    public var typeAheadDelay: TimeInterval {
        let base = settings[AppSettings.Keys.accessibilityTypeAheadDelay]
        return isSlowKeysEnabled ? max(base, 3) : base
    }
    /// Slow Keys (A11Y-G112), re-read on activation by the app.
    public var isSlowKeysEnabled = false
    /// The Full Disk Access state, re-read on every activation (DEV-199, NAV-151, DEV-106);
    /// `nil` before the first probe.
    public private(set) var fullDiskAccess: PrivacyAccessStatus?
    /// The login shell's environment (read once at launch by the app with the process runner);
    /// merged under the process environment for `%VARIABLES%` in typed paths (NAV-043).
    @ObservationIgnored public var loginShellEnvironment: [String: String] = [:]

    @ObservationIgnored private var settingsTask: Task<Void, Never>?
    @ObservationIgnored private var volumesTask: Task<Void, Never>?
    @ObservationIgnored private var viewSettingsTask: Task<Void, Never>?
    @ObservationIgnored private var gitTask: Task<Void, Never>?
    @ObservationIgnored private var sessionSave: Debouncer
    @ObservationIgnored private var localizedNameRequests: Set<String> = []
    @ObservationIgnored private var dateRefreshWork: ScheduledWork?
    @ObservationIgnored private var dateNotificationTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var cloudWatchTokens: [ObserverToken] = []
    @ObservationIgnored private var cloudRootsDebouncer: Debouncer

    /// The model over services and opened stores.
    public init(services: AppServices, stores: StoreSet) {
        self.services = services
        self.stores = stores
        let settings = stores.settings.settings
        self.settings = settings
        directoryModels = DirectoryModelRegistry(providers: locationProviders, scheduler: services.scheduler)
        folderProvider = FolderLocationProvider(dependencies: FolderLocationProvider.Dependencies(
            lister: services.lister, watcher: services.watcher, fileSystem: services.fileSystem, scheduler: services.scheduler
        ))
        searchProvider = SearchResultsProvider(runner: services.search, scheduler: services.scheduler, settings: { settings })
        searchProvider.connectorRunner = services.searchConnectors
        viewSettingsService = ViewSettingsService(store: stores.viewSettings, knownFolders: services.knownFolders,
                                                  autoDetect: settings[AppSettings.Keys.viewAutoDetectFolderType])
        specialFolders = SpecialFolders(homeDirectory: services.homeDirectory, knownFolders: services.knownFolders,
                                        unionRoots: services.locations.specialFolderRoots,
                                        applicationsDestination: services.locations.applicationsDestination,
                                        screenshots: services.locations.screenshots)
        archiveTrees = ArchiveTreeCache(listing: services.locations.archives, fileSystem: services.fileSystem)
        savedSearches = SavedSearchProvider(store: stores.savedSearches, homeDirectory: services.homeDirectory)
        cloudRootsDebouncer = Debouncer(scheduler: services.scheduler, delay: 0.5)
        announcements = AnnouncementCenter(scheduler: services.scheduler, sink: services.announcementSink, screenReader: services.screenReader,
                                           settings: settings)
        feedback = UserFeedback(announcements: announcements, sounds: services.sounds, scheduler: services.scheduler)
        sessionSave = Debouncer(scheduler: services.scheduler, delay: 0.5)
        storageNavigationAnnouncements = NavigationAnnouncements(app: self)
        storageFolderChangeAnnouncer = FolderChangeAnnouncer(app: self)
        storageTitles = TabTitleProvider(app: self)
        storageWindowTitles = WindowTitleProvider(app: self)
        storageActivity = TabActivityController(app: self)
        storageResources = ResourcePolicy(app: self)
        storageMemoryMonitor = MemoryPressureMonitor(policy: resources)
        storageVolumePolicy = VolumePolicy(app: self)
        storageCapacities = VolumeCapacities(app: self, cache: services.capacityCache)
        storageClosedItems = ClosedItemStack(store: stores.session)
        storageStartLocations = StartLocationResolver(app: self)
        storageSearchScopeMemory = SearchScopeMemory(app: self)
        storageUndo = UndoCoordinator(app: self, levels: settings[AppSettings.Keys.filesUndoLevels])
        storageOperations = FileOperationCenter(app: self)
        storageDestinationPreflight = DestinationPreflight(app: self)
        storageDragPasteboard = DragPasteboard(app: self)
        storageClipboard = FileClipboard(app: self)
        storageDispatcher = CommandDispatcher(app: self)
        storageKeyBindings = KeyBindingRegistry(app: self)
        storageCommandFinder = CommandFinder(app: self)
        storageOpenIntents = OpenIntentResolver(app: self)
        storageOpenRouter = OpenRequestRouter(app: self)
        storageLinks = LinkOpening(app: self)
        storageQuickLook = QuickLookItemResolver(app: self)
        storageItemFacts = ItemFactsProvider(app: self)
        storageRestoreValidator = SessionRestoreValidator(app: self)
        storageForeignProgress = ForeignProgressCenter(app: self)
        storageBurnFolders = BurnFolders(app: self)
        storageHome = HomeModel(app: self)
        storageTrash = TrashModel(app: self, inventory: services.locations.trash)
        storageNetwork = NetworkModel(app: self, browser: services.locations.network, shares: services.locations.shares)
        storageDevices = DevicesModel(app: self, browser: services.locations.devices)
        storageGallery = GalleryModel(app: self)
        storageStorage = StorageCenter(app: self)
        rulesStorage = RulesCenter(app: self)
        cloudSpaceStorage = CloudSpaceCenter(app: self)
        serversStorage = ServerCenter(app: self)
        folderProvider.dependencies.volumeLookup = { [weak self] url in self?.volumes.volume(containing: url) }
        searchProvider.settings = { [weak self] in self?.settings ?? AppSettings() }
        locationProviders.register(folderProvider, priority: 0)
        locationProviders.register(searchProvider, priority: 10)
        registerVirtualProviders()
        services.screenReader.onChange = { [weak self] in self?.objectWillChangeForScreenReader() }
        operations.start()
        foreignProgress.start()
        startObservingSettings()
        startObservingVolumes()
        startObservingViewSettings()
        startObservingGit()
        startDateRefresh()
        trash.start()
        network.start()
        gallery.start()
        storage.start()
        capacities.start()
        nameIndex = NameIndexController(app: self, index: services.nameIndex)
        nameIndex.start()
    }

    // MARK: Virtual locations

    private func registerVirtualProviders() {
        var providers = VirtualLocationProviders()
        providers.home = HomeLocationProvider(home: home, scheduler: scheduler)
        providers.thisMac = ThisMacLocationProvider(app: self)
        providers.network = NetworkLocationProvider(network: network, scheduler: scheduler)
        providers.networkHost = NetworkHostLocationProvider(network: network, app: self)
        providers.trash = TrashLocationProvider(trash: trash, scheduler: scheduler)
        let libraryProvider = LibraryLocationProvider(folders: folderProvider, store: stores.libraries, scheduler: scheduler, homeDirectory: homeDirectory)
        // DEV-110: metadata arrangements query the locations and their subfolders.
        libraryProvider.runner = services.search
        libraryProvider.settings = { [weak self] in self?.settings ?? AppSettings() }
        providers.library = libraryProvider
        providers.gallery = GalleryLocationProvider(gallery: gallery, runner: services.search, app: self)
        providers.archive = ArchiveLocationProvider(trees: archiveTrees, watcher: services.watcher, scheduler: scheduler,
                                                    settings: { [weak self] in self?.settings ?? AppSettings() })
        let tagProvider = TagLocationProvider(runner: services.search, store: stores.tags, usage: services.locations.tagUsage, scheduler: scheduler,
                                              settings: { [weak self] in self?.settings ?? AppSettings() })
        tagProvider.volumes = { [weak self] in self?.volumes ?? VolumeList() }
        tagProvider.indexState = services.locations.indexState
        tagProvider.homeDirectory = services.homeDirectory
        providers.tag = tagProvider
        providers.special = SpecialFolderLocationProvider(folders: folderProvider, specialFolders: specialFolders)
        providers.device = DeviceLocationProvider(devices: devices, scheduler: scheduler)
        providers.storage = StorageLocationProvider(app: self, folders: folderProvider)
        providers.servers = ServersLocationProvider(servers: servers, scheduler: scheduler)
        for provider in providers.all { locationProviders.register(provider, priority: 10) }
        locationProviders.register(ComparisonLocationProvider(), priority: 10)
        virtualProviders = providers
        searchProvider.locations = { [weak self] _ in self?.searchLocations() ?? SearchEngine.Locations() }
        let tags = stores.tags
        searchProvider.tagColor = { tags.entry(named: $0)?.color ?? .none }
        libraryProvider.tagColor = searchProvider.tagColor
        // SRCH-014: Home searches list Home's favourite and recent files first.
        searchProvider.homeItems = { [weak self] in
            guard let home = self?.home, home.hasLoaded else { return HomeSearchItems() }
            return HomeSearchItems(favorites: home.favorites.filter(\.isAvailable).map(\.item), recent: home.recent.filter(\.isAvailable).map(\.item))
        }
        // SRCH-018: Trash searches match the trashed items by their original names.
        searchProvider.trashItems = { [weak self] in self?.trash.snapshot?.items.map(\.item) ?? [] }
        // SRCH-001: the Network page and other listings filter what they list.
        searchProvider.listedItems = { [weak self] request in self?.listedSearchItems(for: request) }
    }

    /// The items a search filters in memory: what the scope's page lists, for the scopes the
    /// search engine does not search (the Network page without subfolders, a host's shares,
    /// the Libraries root, All Tags, a device). The page's model is alive while the tab still
    /// shows it; the Network page falls back to the discovered hosts.
    func listedSearchItems(for request: SearchRequest) -> [FileItem]? {
        switch request.scope {
        case .network:
            guard !request.options.includesSubfolders else { return nil }
            return directoryModels.existingModel(for: .network)?.table.items ?? network.hosts.map(network.item(for:))
        case .networkHost, .libraries, .allTags, .device:
            return directoryModels.existingModel(for: request.scope)?.table.items ?? []
        default:
            return nil
        }
    }

    /// The per-search roots owned by the virtual locations (SRCH-015, SRCH-018, DEV-114): library
    /// folders, the Trash folders, the Gallery collection and the union-folder roots.
    public func searchLocations() -> SearchEngine.Locations {
        var libraryRoots: [LibraryID: [URL]] = [:]
        for library in stores.libraries.libraries {
            libraryRoots[library.id] = library.locations.map { LibraryLocationProvider.url(of: $0, home: homeDirectory) }
        }
        let trashRoots = trash.snapshot.map { snapshot in snapshot.roots.filter { !$0.kind.isOtherComputer }.map(\.url) }
        return SearchEngine.Locations(libraryRoots: libraryRoots, trashRoots: trashRoots, galleryRoots: gallery.roots,
                                      specialFolderRoots: specialFolders.unionRoots)
    }

    /// A camera or phone disconnected: its tabs go to This Mac (like an unmounted volume, NAV-153).
    func deviceDisconnected(_ id: DeviceID) {
        for window in windows {
            for tab in window.allTabs {
                guard case .device(let device, _) = tab.location, device == id else { continue }
                Task { _ = await tab.replaceLocation(with: .thisMac) }
            }
        }
    }

    /// A tag was renamed in MacExplorer (`nav.renameTag`, SEARCH-G014): open tag views, their
    /// history entries and refinements follow the new name at once and re-run.
    public func tagRenamed(from old: TagRef, to new: TagRef) {
        for tab in allTabs {
            tab.retargetHistory { location in
                switch location {
                case .tag(let tag) where tag == old: return .tag(new)
                case .search(var request):
                    guard case .tag(let tag) = request.scope, tag == old else { return nil }
                    request.scope = .tag(new)
                    return .search(request)
                default: return nil
                }
            }
        }
        sessionDidChange()
    }

    // MARK: Dates (relative date words and buckets)

    private func startDateRefresh() {
        scheduleDateRefresh()
        for name in DateFormatterStyle.invalidatingNotifications {
            dateNotificationTasks.append(Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name) {
                    self?.datesDidChange()
                }
            })
        }
    }

    private func scheduleDateRefresh() {
        dateRefreshWork?.cancel()
        let now = scheduler.date
        let next = DateFormatterStyle.nextRefreshDate(after: now)
        dateRefreshWork = scheduler.schedule(after: max(1, next.timeIntervalSince(now)), tolerance: 1) { [weak self] in
            self?.datesDidChange()
        }
    }

    /// Midnight passed, the clock, time zone or locale changed: every tab recomputes its date
    /// groups and the views redraw relative dates (the request of wp1a); the next refresh is
    /// scheduled.
    public func datesDidChange() {
        for tab in allTabs where tab.contents.directory != nil {
            tab.contents.refreshArrangement()
        }
        scheduleDateRefresh()
    }

    private func objectWillChangeForScreenReader() {
        announcements.settings = settings
    }

    // MARK: Settings (VIEW-076)

    private func startObservingSettings() {
        let changes = stores.settings.changes()
        settingsTask = Task { [weak self] in
            for await change in changes {
                self?.apply(change.settings, changedKeys: change.changedKeys)
            }
        }
    }

    /// Applies new settings to every window (called for every settings change).
    public func apply(_ newSettings: AppSettings, changedKeys: Set<String>) {
        let old = settings
        settings = newSettings
        defer { modelEvents.send(.settingsChanged(changedKeys)) }
        announcements.settings = newSettings
        undo.levels = newSettings[AppSettings.Keys.filesUndoLevels]
        viewSettingsService.autoDetect = newSettings[AppSettings.Keys.viewAutoDetectFolderType]
        for window in windows {
            for tab in window.allTabs {
                var arrangement = tab.contents.settings
                arrangement.showsHiddenItems = newSettings[AppSettings.Keys.viewShowHiddenItems]
                arrangement.hidesProtectedSystemFiles = newSettings[AppSettings.Keys.viewHideProtectedSystemFiles]
                arrangement.showsFileNameExtensions = newSettings[AppSettings.Keys.viewShowFileNameExtensions]
                arrangement.keepsFoldersOnTop = newSettings[AppSettings.Keys.viewKeepFoldersOnTop]
                arrangement.usesNaturalOrder = newSettings[AppSettings.Keys.viewNaturalSort]
                arrangement.sizeUnits = newSettings[AppSettings.Keys.viewSizeUnits]
                arrangement.adapt(to: tab.location)
                tab.contents.settings = arrangement
                tab.selection.sizeUnits = arrangement.sizeUnits
                tab.selection.showsFileNameExtensions = arrangement.showsFileNameExtensions
                tab.selection.typeAheadDelay = typeAheadDelay
            }
        }
        let titleKeys: Set<String> = [
            AppSettings.Keys.viewFullPathInTitle.name, AppSettings.Keys.navigationAbbreviateHome.name,
            AppSettings.Keys.generalTabsShowParentFolderForSameNames.name, AppSettings.Keys.navigationPaneThisMacLabel.name,
            AppSettings.Keys.navigationAddressBarServersUnderNetwork.name,
        ]
        if !changedKeys.isDisjoint(with: titleKeys) || changedKeys.isEmpty { refreshAllTitles() }
        if changedKeys.contains(where: { $0.hasPrefix("keyboard.") }) { storageKeyBindings?.reload() }
        if old[AppSettings.Keys.viewShowHiddenItems] != newSettings[AppSettings.Keys.viewShowHiddenItems], !changedKeys.isEmpty {
            navigationAnnouncements.hiddenItemsChanged(shown: newSettings[AppSettings.Keys.viewShowHiddenItems])
            rerunShownSearches()
        }
        // Git columns follow Settings ▸ Integrations ▸ Source control (DEV-123, DEV-125).
        if changedKeys.contains(where: { $0.hasPrefix("integrations.git.") }) {
            for tab in windows.flatMap(\.allTabs) { tab.git.settingsChanged() }
        }
        if changedKeys.contains(where: { $0.hasPrefix("ui.comparison.") }) {
            for tab in windows.flatMap(\.allTabs) { tab.comparisons.settingsChanged() }
        }
        // "Calculate folder sizes" applies to every folder without its own choice (VIEW-029).
        if old[AppSettings.Keys.viewCalculateFolderSizes] != newSettings[AppSettings.Keys.viewCalculateFolderSizes] {
            for tab in windows.flatMap(\.allTabs) { tab.folderSizes.reconsider() }
        }
    }

    /// Search results and tag views filter hidden items in their backends, so a change of
    /// `view.showHiddenItems` re-runs every shown one: hidden matches appear (or go) without
    /// typing again (SRCH-031). Each shared model runs once.
    private func rerunShownSearches() {
        var rerun = Set<ObjectIdentifier>()
        for tab in windows.flatMap(\.allTabs) {
            switch tab.location {
            case .search, .tag: break
            default: continue
            }
            guard let model = tab.directory, rerun.insert(ObjectIdentifier(model)).inserted else { continue }
            model.reload(invalidatingCaches: false)
        }
    }

    /// The arrangement settings of a location for a new navigation.
    public func arrangementSettings(for location: Location, filters: [ColumnFilterSelection]) -> ArrangementSettings {
        var arrangement = ArrangementSettings(
            showsHiddenItems: settings[AppSettings.Keys.viewShowHiddenItems],
            hidesProtectedSystemFiles: settings[AppSettings.Keys.viewHideProtectedSystemFiles],
            showsFileNameExtensions: settings[AppSettings.Keys.viewShowFileNameExtensions],
            sizeUnits: settings[AppSettings.Keys.viewSizeUnits],
            columnFilters: filters.filter(\.isActive),
            breaksTiesByPath: locationProviders.capabilities(for: location).itemsComeFromSeveralFolders
        )
        arrangement.keepsFoldersOnTop = settings[AppSettings.Keys.viewKeepFoldersOnTop]
        arrangement.usesNaturalOrder = settings[AppSettings.Keys.viewNaturalSort]
        // This Mac keeps its fixed order while sorted by name (DEV-001).
        arrangement.keepsProviderOrder = location == .thisMac
        // Measured folder and package sizes take part in sorting by Size (VIEW-029).
        arrangement.readsFolderSizes = services.folderSizes != nil
        // Temps of running operations are never listed (OPS-G011).
        arrangement.operationTemporaries = operations.activeTemporaryItems
        arrangement.adapt(to: location)
        return arrangement
    }

    /// The time and locale facts of arrangements.
    public func arrangementContext() -> ContentsArranger.Context {
        // Fixed copies of the current calendar and locale: an arrangement asks them once per
        // item, and the autoupdating ones check for changes on every call (VIEWS-G286). The
        // next arrangement takes the then current ones.
        ContentsArranger.Context(now: services.scheduler.date, calendar: .current, locale: .current, homeDirectory: services.homeDirectory)
    }

    // MARK: Volumes (NAV-153, DEVICES-G9)

    /// Releases MacExplorer's own handles on volumes before an eject (the volume monitor;
    /// `nil` without volume monitoring). The eject flow of the drive commands uses it.
    public var volumeReleaser: (any VolumeReleasing)? { services.volumeMonitor }

    /// Registers a service that holds handles on volumes — Git status processes, mounted APFS
    /// snapshots of Previous Versions, previews — so an eject asks it to let go first
    /// (DEVICES-G10). Returns the token for ``unregisterVolumeUser(_:)``; `nil` without volume
    /// monitoring.
    @discardableResult
    public func registerVolumeUser(_ user: any VolumeUser) async -> VolumeUserToken? {
        await services.volumeMonitor?.register(user)
    }

    /// Removes a service registered with ``registerVolumeUser(_:)``.
    public func unregisterVolumeUser(_ token: VolumeUserToken) async {
        await services.volumeMonitor?.unregister(token)
    }

    /// The volumes as Core's snapshot (parent rules and breadcrumbs).
    public var volumeSnapshot: Location.VolumeSnapshot {
        volumes.snapshot(cloudRoots: cloudRoots, homeDirectory: services.homeDirectory.modelPath)
    }

    /// `navigation.addressBar.serversUnderNetwork`.
    public var serversUnderNetwork: Bool { settings[AppSettings.Keys.navigationAddressBarServersUnderNetwork] }

    /// The breadcrumb context (titles, edit texts).
    public var breadcrumbContext: BreadcrumbModel.Context {
        var context = BreadcrumbModel.Context(settings: settings, volumes: volumeSnapshot, computerName: services.computerName)
        context.folderDisplayNames = folderDisplayNames
        context.libraryNames = Dictionary(stores.libraries.libraries.map { ($0.id.rawValue, $0.displayName) }, uniquingKeysWith: { first, _ in first })
        context.deviceNames = devices.deviceNames
        context.serverGroupNames = Dictionary(stores.servers.list.groups.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return context
    }

    /// Whether any network volume is mounted (the Shared scope, SEARCH-G005).
    public var hasSharedVolumes: Bool { volumes.volumes.contains(where: \.isNetworkVolume) }

    /// Whether the first volume list arrived (which volumes are mounted, network or local).
    public private(set) var isVolumeListKnown = false
    @ObservationIgnored private var volumeListWaiters: [CheckedContinuation<Void, Never>] = []

    /// Waits until the first volume list arrived (at once without volume monitoring).
    func waitForVolumeList() async {
        guard !isVolumeListKnown else { return }
        await withCheckedContinuation { volumeListWaiters.append($0) }
    }

    private func volumeListArrived() {
        guard !isVolumeListKnown else { return }
        isVolumeListKnown = true
        let waiters = volumeListWaiters
        volumeListWaiters = []
        for waiter in waiters { waiter.resume() }
        // Restored background tabs waited for the list (TABS-G14): tabs on unmounted volumes
        // become "Not connected", tabs on local volumes start following their folders.
        restoreValidator.volumeListArrived()
        activity.recompute()
    }

    /// Whether background work (identity watches and validation of tabs that have not loaded)
    /// must leave `url` alone for now (TABS-G14): before the first volume list arrived nothing is
    /// known; folders on network volumes are touched only when shown, and a `/Volumes/<name>`
    /// path with nothing mounted there is not a local folder.
    func defersBackgroundAccess(to url: URL) -> Bool {
        guard isVolumeListKnown else { return true }
        if let name = SessionRestoreValidator.volumesComponent(of: url),
           volumes.volume(mountedAt: URL(filePath: "/Volumes/" + name, directoryHint: .isDirectory)) == nil {
            return true
        }
        return volumes.volume(containing: url)?.volumeClass.usesNetworkPolicy == true
    }

    private func startObservingVolumes() {
        refreshCloudRoots()
        startWatchingCloudRoots()
        guard let source = services.volumes else {
            volumeListArrived()
            return
        }
        let events = source.events()
        volumesTask = Task { [weak self] in
            let list = await source.start()
            if let self { self.volumes = self.capacities.overlay(list) }
            self?.updateVisibleVolumes()
            self?.volumeListArrived()
            self?.rememberRemountURLs(of: list)
            self?.refreshAllTitles()
            self?.modelEvents.send(.volumesChanged)
            for await event in events {
                self?.handle(event)
            }
        }
    }

    /// A refreshed capacity of the mounted volume with the cache key (``VolumeCapacities``):
    /// the record in ``volumes`` takes it, so everything that shows the volume's capacity updates
    /// through observation (DEV-002, VIEWS-G261). No ``AppModelEvent/volumesChanged``: the set
    /// of volumes did not change.
    func applyCapacity(_ capacity: VolumeCapacity, forKey key: String) {
        guard let index = volumes.volumes.firstIndex(where: { $0.cacheKey == key }), volumes.volumes[index].capacity != capacity else { return }
        volumes.volumes[index].capacity = capacity
    }

    /// Fills the cached capacities into ``volumes`` (the persisted values arrived after the list).
    func overlayCachedCapacities() {
        let overlaid = capacities.overlay(volumes)
        if overlaid != volumes { volumes = overlaid }
    }

    /// Every mounted volume counts as visible while a browser window is (VIEWS-G261): the
    /// capacity cache refreshes them every 60 s then, and never while the app is hidden, the
    /// displays sleep or every window is minimized or covered.
    func updateVisibleVolumes() {
        let shown = windows.contains { activity.isEffectivelyVisible($0) }
        capacities.setVisibleVolumes(shown ? volumes.volumes : [], for: "windows")
    }

    /// Handles a volume event (NAV-153: tabs on an unmounting volume go to This Mac; the
    /// watchers are released first so the eject is never blocked).
    public func handle(_ event: VolumeEvent) {
        modelEvents.send(.volume(event))
        switch event {
        case .volumesChanged(let list):
            volumes = capacities.overlay(list)
            rememberRemountURLs(of: list)
            refreshAllTitles()
            modelEvents.send(.volumesChanged)
            // Tabs that have not loaded follow their folders only on mounted local volumes.
            activity.recompute()
        case .mounted(let record):
            if let uuid = record.uuid { undo.volumeDidMount(uuid: uuid) }
        case .willUnmount(let record):
            let watcher = services.watcher
            Task { await watcher.volumeWillUnmount(record.mountPoint) }
            moveTabs(offVolume: record.mountPoint)
        case .unmounted(let record):
            moveTabs(offVolume: record.mountPoint)
            if let uuid = record.uuid { undo.volumeDidUnmount(uuid: uuid, name: record.name) }
        case .renamed, .didWake, .sessionDidBecomeActive:
            break
        }
    }

    private func moveTabs(offVolume mountPoint: URL) {
        let root = mountPoint.modelPath
        guard root != "/" else { return }
        for window in windows {
            for tab in window.allTabs {
                guard let path = tab.location.folderPath ?? tab.location.archivePath, path == root || path.hasPrefix(root + "/") else { continue }
                Task { _ = await tab.replaceLocation(with: .thisMac) }
            }
        }
    }

    /// The class of a location's volume.
    public func volumeClass(for location: Location) -> VolumeClass? {
        guard let url = location.folderURL ?? location.archiveURL else { return nil }
        return volumes.volume(containing: url)?.volumeClass
    }

    /// Whether a folder is inside iCloud Drive or a File Provider domain, or is (inside) a home
    /// folder that iCloud Desktop & Documents stores in iCloud Drive (DEV-075).
    public func isCloudFolder(_ url: URL) -> Bool {
        cloudFolderKind(of: url) != nil
    }

    /// The kind of cloud folder a folder lies in (DEV-072: the "…" menu offers iCloud Settings…
    /// in iCloud Drive and Open <Provider> in other File Provider domains), `nil` outside cloud
    /// folders.
    public func cloudFolderKind(of url: URL) -> CloudFolderKind? {
        let path = Location.normalizedPath(url.modelPath)
        func isInside(_ root: String) -> Bool { Location.path(path, isInside: Location.normalizedPath(root)) }
        let library = Location.normalizedPath(homeDirectory.modelPath) + "/Library"
        if isInside(library + "/Mobile Documents") { return .iCloudDrive }
        if path.hasPrefix(library + "/CloudStorage/") { return .providerDomain }
        if iCloudSyncedHomeFolders.contains(where: { isInside($0.modelPath) }) { return .iCloudDrive }
        guard let root = cloudRoots.first(where: { isInside($0.path) }) else { return nil }
        return root.path.contains("com~apple~CloudDocs") ? .iCloudDrive : .providerDomain
    }

    /// The cloud a path lies in: "iCloudDrive", or the folder name of `~/Library/CloudStorage`
    /// ("OneDrive-Personal"), as `CloudProvider.id`; `nil` outside cloud folders.
    public func cloudIdentifier(of path: String) -> String? {
        let url = URL(filePath: path)
        switch cloudFolderKind(of: url) {
        case nil: return nil
        case .iCloudDrive: return "iCloudDrive"
        case .providerDomain:
            let path = url.modelPath
            let storage = Location.normalizedPath(homeDirectory.modelPath) + "/Library/CloudStorage/"
            if path.hasPrefix(storage) { return path.dropFirst(storage.count).split(separator: "/").first.map(String.init) }
            return cloudRoots.first { Location.path(path, isInside: $0.path) }.map { ($0.path as NSString).lastPathComponent }
        }
    }

    /// The name of the cloud a path lies in ("OneDrive – Personal"), for messages; `nil` outside
    /// cloud folders.
    public func cloudName(of path: String) -> String? {
        guard let identifier = cloudIdentifier(of: path) else { return nil }
        if let root = cloudRoots.first(where: { cloudIdentifier(of: $0.path) == identifier }) { return root.name }
        return identifier == "iCloudDrive" ? "iCloud Drive" : identifier
    }

    /// The name rules of a folder's volume (OPS-086).
    public func nameRules(for folder: URL) -> NameValidator.NameRules {
        let volume = volumes.volume(containing: folder)
        return NameValidator.NameRules.forFileSystem(volume?.fileSystemType ?? "apfs",
                                       windowsRulesEverywhere: settings[AppSettings.Keys.filesWindowsNameRulesEverywhere],
                                       isCaseSensitive: volume?.isCaseSensitive, maximumNameLength: volume?.maximumNameLength)
    }

    /// The remount URLs of network volumes that were mounted during this session, by mount
    /// point, plus those that history bookmarks reported for unavailable volumes (NAV-084,
    /// NAV-150: a share that went away is still "a known network volume" with Reconnect).
    @ObservationIgnored private var knownRemountURLs: [String: URL] = [:]

    /// Remembers the remount URL of a folder on an unavailable volume (a history entry's
    /// bookmark knew it).
    func rememberRemountURL(_ url: URL, forPath path: String) {
        knownRemountURLs[Location.normalizedPath(path)] = url
    }

    private func rememberRemountURLs(of list: VolumeList) {
        for volume in list.volumes {
            guard let remount = volume.remountURL else { continue }
            knownRemountURLs[volume.mountPoint.modelPath] = remount
        }
    }

    /// The remount URL of a location on a known network volume (NAV-150 Reconnect): a mounted
    /// volume's, else one remembered for the location's path or its former mount point, else the
    /// one recorded in a tab's bookmark.
    public func remountURL(for location: Location) async -> URL? {
        if let url = location.folderURL, let remount = volumes.volume(containing: url)?.remountURL { return remount }
        if let path = location.folderPath {
            let known = knownRemountURLs.filter { Location.path(path, isInside: $0.key) }.max { $0.key.count < $1.key.count }
            if let known { return known.value }
        }
        guard let tab = windows.flatMap(\.allTabs).first(where: { $0.location.isSameLocation(as: location) }),
              let bookmark = tab.history.current.bookmark, let url = location.folderURL else { return nil }
        let resolver = bookmarks
        let home = services.homeDirectory
        let stored = StoredBookmark(data: bookmark, path: url.modelPath)
        return await Task.detached { resolver.resolve(stored, homeDirectory: home).remountURL }.value
    }

    // MARK: Cloud roots (PANE-005, DEV-061)

    /// Reads the cloud roots and the iCloud-synced home folders again (a File Provider domain
    /// was added or removed, the app became active).
    public func refreshCloudRoots() {
        let cloud = services.cloudRoots
        Task { [weak self] in
            let roots = await cloud.cloudRoots()
            let synced = await cloud.iCloudSyncedHomeFolders()
            guard let self else { return }
            let changed = roots != self.cloudRoots
            let syncedChanged = synced.map(\.modelPath) != self.iCloudSyncedHomeFolders.map(\.modelPath)
            self.cloudRoots = roots
            self.iCloudSyncedHomeFolders = synced
            if changed {
                self.refreshAllTitles()
                self.modelEvents.send(.cloudRootsChanged)
            }
            if syncedChanged { self.syncedHomeFoldersDidChange() }
        }
    }

    /// iCloud Desktop & Documents was turned on or off: the tabs inside Desktop or Documents
    /// resolve their views again (the Status column appears or goes, DEV-075).
    private func syncedHomeFoldersDidChange() {
        let folders = [homeDirectory.appending(component: "Desktop"), homeDirectory.appending(component: "Documents")]
            .map { Location.normalizedPath($0.modelPath) }
        for tab in windows.flatMap(\.allTabs) {
            guard let url = tab.location.folderURL, folders.contains(where: { Location.path(url.modelPath, isInside: $0) }) else { continue }
            tab.reloadView()
        }
    }

    /// Watches `~/Library/CloudStorage` and `~/Library/Mobile Documents`: domains that appear or
    /// disappear update the cloud roots within a second.
    private func startWatchingCloudRoots() {
        let library = homeDirectory.appending(component: "Library", directoryHint: .isDirectory)
        for name in ["CloudStorage", "Mobile Documents"] {
            let folder = library.appending(component: name, directoryHint: .isDirectory) // posix-name: the literal names CloudStorage and Mobile Documents
            cloudWatchTokens.append(.watchingContents(of: folder, watcher: services.watcher, tier: .warm) { [weak self] _ in
                self?.cloudRootsDebouncer.call { [weak self] in self?.refreshCloudRoots() }
            })
        }
    }

    // MARK: Names

    /// The firmlinks of the startup disk (NAV-008); tests inject their own table.
    @ObservationIgnored public var firmlinks: FirmlinkTable = .current

    /// The user-facing form of a URL that came from outside the address bar (an external open or
    /// reveal request, an alias target, a search result): `/System/Volumes/Data/Users/alex`
    /// becomes `/Users/alex` (NAV-008). `/System/Volumes/Data` itself and paths that are not
    /// firmlinked stay as they are; typed paths never go through this.
    public func userFacingURL(_ url: URL) -> URL {
        guard url.isFileURL else { return url }
        let path = Location.normalizedPath(url.path(percentEncoded: false))
        let facing = firmlinks.userFacingPath(path)
        guard facing != path else { return url }
        return URL(filePath: facing, directoryHint: url.hasDirectoryPath ? .isDirectory : .notDirectory)
    }

    /// The user-facing form of a location (``userFacingURL(_:)`` of its folder).
    public func userFacingLocation(_ location: Location) -> Location {
        guard case .folder(let url) = location else { return location }
        let facing = userFacingURL(url)
        return facing == url ? location : .folderLocation(facing)
    }

    /// The display name of a folder: the localized name when known, else the codec form.
    public func displayName(ofFolder url: URL) -> String {
        breadcrumbContext.displayName(ofFolder: url.modelPath)
    }

    /// The edit text of a location (address bar edit mode, NAV-031; the unavailable message).
    public func editText(for location: Location) -> String {
        BreadcrumbModel.editText(for: location, context: breadcrumbContext)
    }

    private func refreshAllTitles() {
        for window in windows {
            for tab in window.allTabs { tab.updateTitle() }
        }
        storageWindowTitles?.update()
    }

    /// Shows a folder under another name in titles and the address bar (a burn folder's "Files
    /// Ready to Be Written to the Disc", DEV-038).
    func setFolderDisplayName(_ name: String, for url: URL) {
        let path = url.modelPath
        guard folderDisplayNames[path] != name else { return }
        folderDisplayNames[path] = name
        refreshAllTitles()
    }

    /// Loads localized names of a folder and its ancestors (never on network volumes).
    func requestLocalizedNames(for url: URL) {
        guard volumes.volume(containing: url)?.volumeClass.usesNetworkPolicy != true else { return }
        var paths: [String] = []
        var current = url.modelPath
        while current != "/" && !current.isEmpty {
            if folderDisplayNames[current] == nil, !localizedNameRequests.contains(current) { paths.append(current) }
            current = (current as NSString).deletingLastPathComponent
        }
        guard !paths.isEmpty else { return }
        localizedNameRequests.formUnion(paths)
        let details = services.details
        Task { [weak self] in
            var names: [String: String] = [:]
            for path in paths {
                if let item = try? await details.item(at: URL(filePath: path, directoryHint: .isDirectory), details: .localizedName),
                   item.displayName != item.name {
                    names[path] = item.displayName
                }
            }
            guard let self, !names.isEmpty else { return }
            self.folderDisplayNames.merge(names) { _, new in new }
            self.refreshAllTitles()
        }
    }

    // MARK: Bookmarks and history

    /// The bookmark resolver of the stores.
    public var bookmarks: any BookmarkResolving { stores.environment.bookmarks }

    /// Bookmark data for a file-system location (history entries survive renames, NAV-084).
    public func bookmarkData(for location: Location) async -> Data? {
        guard let url = location.folderURL else { return nil }
        let resolver = bookmarks
        let stored = await Task.detached { resolver.bookmark(for: url) }.value
        return stored.data.isEmpty ? nil : stored.data
    }

    /// Checks a history entry before stepping to it (NAV-084).
    func validateHistoryEntry(_ entry: NavigationHistory.Entry) async -> HistoryEntryStatus {
        guard case .folder(let url) = entry.location else { return .exists }
        if let item = try? await services.fileSystem.item(at: url), item.isFolderLike || item.kind == .package { return .exists }
        if let data = entry.bookmark {
            let resolver = bookmarks
            let home = services.homeDirectory
            let stored = StoredBookmark(data: data, path: url.modelPath)
            let resolution = await Task.detached { resolver.resolve(stored, homeDirectory: home) }.value
            switch resolution.status {
            case .available:
                return .moved(.folderLocation(resolution.url), bookmark: resolution.updatedBookmark?.data)
            case .volumeUnavailable:
                return .volumeUnavailable(remountURL: resolution.remountURL)
            case .missing:
                break
            }
        }
        if let remount = knownUnmountedShare(containing: url) { return .volumeUnavailable(remountURL: remount) }
        if isOnUnmountedVolume(url) { return .volumeUnavailable(remountURL: nil) }
        return .missing
    }

    /// The remount URL of a network volume seen this session that contains `url` but is not
    /// mounted now (its history entries are kept, NAV-084).
    private func knownUnmountedShare(containing url: URL) -> URL? {
        let path = url.modelPath
        guard let known = knownRemountURLs.filter({ Location.path(path, isInside: $0.key) }).max(by: { $0.key.count < $1.key.count }) else {
            return nil
        }
        let mountPoint = URL(filePath: known.key, directoryHint: .isDirectory)
        return volumes.volume(mountedAt: mountPoint) == nil ? known.value : nil
    }

    private func isOnUnmountedVolume(_ url: URL) -> Bool {
        let components = url.modelPath.split(separator: "/")
        guard components.count >= 2, components[0] == "Volumes" else { return false }
        let root = "/Volumes/" + components[1]
        return volumes.volume(mountedAt: URL(filePath: root, directoryHint: .isDirectory)) == nil
    }

    /// The nearest existing ancestor of a deleted folder (NAV-152); This Mac when none exists.
    func nearestExistingAncestor(of location: Location) async -> Location {
        guard var url = location.folderURL else { return location.parent(in: volumeSnapshot) ?? .thisMac }
        while url.modelPath != "/" {
            url = url.deletingLastPathComponent()
            if let item = try? await services.fileSystem.item(at: url), item.isFolderLike { return .folderLocation(url) }
        }
        return .thisMac
    }

    // MARK: Navigation hooks

    /// A tab committed a navigation.
    func didCommitNavigation(of tab: TabModel, to location: Location, origin: NavigationOrigin) {
        foreignProgress.visibleFoldersChanged()
        if let url = location.folderURL { requestLocalizedNames(for: url) }
        tab.updateTitle()
        if origin == .user {
            services.sounds.playNavigationClick(enabled: settings[AppSettings.Keys.generalSoundsNavigationClick],
                                                sound: NavigationClickSound(settingValue: settings[AppSettings.Keys.generalSoundsNavigationClickSound]))
        }
        if origin == .user || origin == .external {
            Task { [weak self, weak tab] in
                guard let tab, let model = tab.directory else { return }
                _ = await model.firstResponse()
                await tab.contents.waitForArrangement()
                self?.navigationAnnouncements.navigationFinished(tab)
            }
        }
        sessionDidChange()
    }

    /// The arrangement of a library tab was resolved or changed (DEV-110): a metadata
    /// arrangement lists the files of every subfolder of the library's locations, Folder only
    /// their top level.
    func libraryArrangementChanged(_ id: LibraryID, settings: ViewSettings) {
        guard let provider = virtualProviders.library, let library = stores.libraries.library(id) else { return }
        provider.setListsSubfolders(LibraryLocationProvider.listsSubfolders(library, groupBy: settings.groupBy, bucketKind: settings.groupBucketKind), for: id)
    }

    /// The visible columns of a tab changed (metadata loading, listing extras).
    func metadataConfigurationChanged(for tab: TabModel) {
        let extras = Set(tab.viewSettings.columns.map(\.key)).intersection(FileItemFactory.listingExtraProperties)
        var configuration = directoryModels.configuration
        configuration.extraProperties = extras
        directoryModels.configuration = configuration
        tab.directory?.updateConfiguration(configuration)
    }

    /// A tab changed the view of its folder: other tabs on the folder re-resolve (VIEW-076).
    func viewSettingsDidChange(_ resolved: ResolvedViewSettings, from source: TabModel) {
        for window in windows {
            for tab in window.allTabs where tab !== source && tab.location.isSameLocation(as: source.location) {
                tab.reloadView()
            }
        }
    }

    /// Repositories whose Git status changed (HEAD, refs, index, working tree): the tabs inside
    /// them read it again (DEV-125).
    private func startObservingGit() {
        guard let git = services.git else { return }
        gitTask = Task { [weak self] in
            let changes = await git.changes()
            for await root in changes {
                guard let self else { return }
                for tab in self.windows.flatMap(\.allTabs) { tab.git.repositoryChanged(root: root) }
            }
        }
    }

    private func startObservingViewSettings() {
        let changes = viewSettingsService.changes()
        viewSettingsTask = Task { [weak self] in
            for await change in changes {
                guard let self else { return }
                switch change {
                case .all, .template:
                    for window in self.windows { for tab in window.allTabs { tab.reloadView() } }
                case .entry:
                    break
                }
            }
        }
    }

    /// Drops extended values of items that are not visible (memory pressure).
    func trimExtendedValuesToVisibleItems() {
        for model in directoryModels.models {
            let visible = windows.flatMap(\.allTabs).filter { $0.directory === model }.flatMap { $0.browserView?.visibleItemIDs ?? [] }
            model.trimExtendedValues(keeping: Set(visible))
        }
    }

    // MARK: Windows and tabs

    /// The key window.
    public var keyWindow: WindowModel? { windows.first { $0.id == keyWindowID } }

    /// A window by identity.
    public func window(withID id: UUID) -> WindowModel? { windows.first { $0.id == id } }

    /// A tab by identity.
    public func tab(withID id: UUID) -> TabModel? {
        for window in windows { if let tab = window.tab(withID: id) { return tab } }
        return nil
    }

    /// Every tab.
    public var allTabs: [TabModel] { windows.flatMap(\.allTabs) }

    /// Opens a window at a location (⌘N; `nil` = the start location or, with
    /// `general.newWindowOpens = currentFolder`, the key window's folder).
    @discardableResult
    public func openWindow(at location: Location? = nil, selecting: [ItemID] = [], origin: NavigationOrigin = .user) async -> WindowModel {
        let target: Location
        if let location {
            target = location
        } else if settings[AppSettings.Keys.generalNewWindowOpens] == .currentFolder, let current = keyWindow?.activeTab?.location {
            target = current
        } else {
            target = await startLocations.resolve().location
        }
        // A prepared spare window shows the target at once (VIEWS-G221): every way of opening a
        // window (⌘N, Services, reveal, Go and drive commands, links) gets it.
        if let source = spareWindowSource, !isTakingSpare {
            isTakingSpare = true
            let spare = await source(target, selecting, origin)
            isTakingSpare = false
            if let spare { return spare }
        }
        var state = TabState(location: target)
        if !selecting.isEmpty { state.history.updateCurrentViewState(NavigationHistory.ViewState(selection: selecting, focusedItem: selecting.first)) }
        return addWindow(WindowState(tabs: [state]), startingActiveTabWith: origin)
    }

    // MARK: Spare window (VIEWS-G220, VIEWS-G221)

    /// Hands out a prepared spare window for ``openWindow(at:selecting:origin:)``, already
    /// showing the resolved location with the selection (the app's spare-window controller,
    /// which adopts the spare with ``adoptSpare(_:at:selecting:origin:)``); `nil` from it opens
    /// a new window as usual. A window the source opens itself does not ask the source again.
    @ObservationIgnored public var spareWindowSource: ((Location, [ItemID], NavigationOrigin) async -> WindowModel?)?
    @ObservationIgnored private var isTakingSpare = false

    /// The prepared windows nobody has seen yet (``makeSpareWindow(at:)``).
    @ObservationIgnored public private(set) var spareWindows: [WindowModel] = []

    /// Prepares a window for the next ⌘N (VIEWS-G221): the location resolves like
    /// ``openWindow(at:selecting:origin:)`` and the active tab loads and stays current through
    /// the normal folder watching (warm tier), but the window is not registered: it is not in
    /// ``windows``, has no z-order, is not written to session.json, gets no activity,
    /// announcements or window titles, and ``onWindowOpened`` is not called.
    public func makeSpareWindow(at location: Location? = nil) async -> WindowModel {
        let target: Location
        if let location {
            target = location
        } else if settings[AppSettings.Keys.generalNewWindowOpens] == .currentFolder, let current = keyWindow?.activeTab?.location {
            target = current
        } else {
            target = await startLocations.resolve().location
        }
        let window = WindowModel(state: WindowState(tabs: [TabState(location: target)]), app: self)
        window.isSpare = true
        spareWindows.append(window)
        window.activeTab?.start(origin: .programmatic)
        activity.recompute()
        return window
    }

    /// Shows a spare window: it becomes an ordinary window in front of the others (without a
    /// second ``onWindowOpened``) and goes to `location` when that differs from the prepared one
    /// (replacing the prepared entry, so Back does not lead to it); at the prepared location the
    /// visit counts as the user's.
    public func adoptSpare(_ window: WindowModel, at location: Location? = nil, selecting: [ItemID] = [], origin: NavigationOrigin = .user) async {
        guard window.isSpare, let index = spareWindows.firstIndex(where: { $0 === window }) else { return }
        spareWindows.remove(at: index)
        window.isSpare = false
        register(window, notifiesOpening: false)
        guard let tab = window.activeTab else { return }
        if let location, !tab.location.isSameLocation(as: location) {
            let state = selecting.isEmpty ? nil : NavigationHistory.ViewState(selection: selecting, focusedItem: selecting.first)
            _ = await tab.replaceLocation(with: location, viewState: state, origin: origin)
        } else {
            if !selecting.isEmpty { tab.selection.expectSelection(of: selecting) }
            tab.spareWasAdopted(origin: origin)
        }
    }

    /// Discards a spare window that was never shown (memory pressure, settings changed): its tabs
    /// close without going onto the reopen stack and release their directory models.
    public func discardSpare(_ window: WindowModel) {
        guard let index = spareWindows.firstIndex(where: { $0 === window }) else { return }
        spareWindows.remove(at: index)
        window.closeReason = .system
        window.closeAllTabs(reason: .system)
        activity.recompute()
    }

    /// Adds a window model from a state (restore, reopen). With an origin, the active tab starts
    /// loading before the window is registered (so the origin is kept); other tabs load when they
    /// first become visible.
    @discardableResult
    func addWindow(_ state: WindowState, startingActiveTabWith origin: NavigationOrigin? = nil) -> WindowModel {
        let token = ModelSignposts.begin(.windowOpen, "\(state.tabs.count) tabs")
        defer { ModelSignposts.end(token) }
        let window = WindowModel(state: state, app: self)
        if let origin { window.activeTab?.start(origin: origin) }
        register(window)
        return window
    }

    /// The window order changed (the app reports `NSApp.orderedWindows`, front to back): windows
    /// keep this order, windows the list leaves out keep their relative order behind it.
    public func updateWindowOrder(frontToBack ids: [UUID]) {
        let rank = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = windows.enumerated().sorted { lhs, rhs in
            switch (rank[lhs.element.id], rank[rhs.element.id]) {
            case let (left?, right?): return left < right
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return lhs.offset < rhs.offset
            }
        }.map(\.element)
        guard ordered.map(\.id) != windows.map(\.id) else { return }
        windows = ordered
        renumberWindows()
    }

    /// Moves a window to the front of ``windows``.
    private func bringToFront(_ id: UUID) {
        guard let index = windows.firstIndex(where: { $0.id == id }), index != 0 else { return }
        let window = windows.remove(at: index)
        windows.insert(window, at: 0)
        renumberWindows()
    }

    /// Stores the front-to-back position of every window (restore order, TAB-070).
    private func renumberWindows() {
        for (index, window) in windows.enumerated() where window.zOrder != index { window.zOrder = index }
        sessionDidChange()
    }

    /// Registers a window model (its active tab becomes foreground and loads); it opens in front
    /// of the other windows. An adopted spare window was already handed to the app, so
    /// ``onWindowOpened`` is not called again for it.
    func register(_ window: WindowModel, notifiesOpening: Bool = true) {
        windows.insert(window, at: 0)
        for (index, other) in windows.enumerated() where other.zOrder != index { other.zOrder = index }
        if let tab = window.activeTab {
            announcements.activeTabs[window.id] = tab.id
            activity.tabActivated(tab.stripTab)
        }
        if notifiesOpening { onWindowOpened?(window) }
        windowTitles.update()
        activity.recompute()
        sessionDidChange()
    }

    /// A new window with existing tabs (Move Tab to New Window, tab drags).
    @discardableResult
    public func makeWindow(with tabs: [TabModel]) -> WindowModel {
        let window = addWindow(WindowState(tabs: []))
        for tab in tabs { window.insert(tab, policy: .end, activate: true) }
        return window
    }

    /// Moves a tab into another window (tab strip drag, TAB-018).
    public func move(_ tab: TabModel, to window: WindowModel, at index: Int) {
        let tab = tab.stripTab
        tab.window?.detach(tab)
        window.insert(tab, policy: .index(index), activate: true)
        closeEmptyWindows()
    }

    /// Closes a window; it goes onto the reopen stack (TAB-005, TAB-080). After
    /// ``applicationWillTerminate()`` the close counts as quitting (``CloseReason/appQuit``).
    public func closeWindow(_ window: WindowModel) {
        closeWindow(window, reason: isTerminating ? .appQuit : .user)
    }

    /// Closes a window for a reason (``WindowModel/closeReason`` tells ``onWindowClosed`` why):
    /// only a user's close goes onto the reopen stack; quitting leaves the session untouched (it
    /// was saved by ``applicationWillTerminate()``) and never requests termination again.
    public func closeWindow(_ window: WindowModel, reason: CloseReason) {
        guard let index = windows.firstIndex(where: { $0 === window }) else { return }
        window.closeReason = reason
        if reason == .user, !window.tabs.isEmpty { closedItems.push(.window(window.makeState())) }
        windows.remove(at: index)
        for (position, other) in windows.enumerated() where other.zOrder != position { other.zOrder = position }
        window.closeAllTabs(reason: reason)
        announcements.activeTabs[window.id] = nil
        feedback.clear(windowID: window.id)
        if keyWindowID == window.id { keyWindowID = nil }
        onWindowClosed?(window)
        windowTitles.update()
        guard reason != .appQuit else { return }
        stores.session.setWindows(windows.map { $0.makeState() })
        if windows.isEmpty, !settings[AppSettings.Keys.generalKeepRunningWithoutWindows] {
            stores.session.flushSynchronously()
            onTerminationRequested?()
        }
    }

    /// Closes the windows whose last tab was dragged into another window (their navigation
    /// tree and spring-loading session are released like any closed window's).
    private func closeEmptyWindows() {
        for window in windows where window.tabs.isEmpty {
            closeWindow(window, reason: .tabsMovedOut)
        }
    }

    /// Reopen Closed Tab / Window (⇧⌘T, TAB-080).
    @discardableResult
    public func reopenClosedItem() -> Bool {
        guard let item = closedItems.pop() else { return false }
        switch item {
        case .tab(let state, let windowID, let index):
            let window = self.window(withID: windowID) ?? addWindow(WindowState(tabs: []))
            let tab = window.insert(state: state, policy: .index(index), activate: true)
            tab.start()
            navigationAnnouncements.reopened(name: tab.titleInfo.baseTitle, window: window)
            onWindowActivationRequested?(window)
        case .tabs(let states, let windowID, let indices):
            let window = self.window(withID: windowID) ?? addWindow(WindowState(tabs: []))
            var last: TabModel?
            for (state, index) in zip(states, indices) {
                let tab = window.insert(state: state, policy: .index(index), activate: false)
                tab.start()
                last = tab
            }
            if let last { window.select(last) }
            onWindowActivationRequested?(window)
        case .window(let state):
            let window = addWindow(state, startingActiveTabWith: .restoration)
            navigationAnnouncements.reopened(name: window.activeTab?.titleInfo.baseTitle ?? "", window: window)
            onWindowActivationRequested?(window)
        }
        return true
    }

    // MARK: Session (TAB-070, TAB-072)

    /// Records the windows in `session.json` (debounced; the store coalesces again).
    public func sessionDidChange() {
        sessionSave.call { [weak self] in
            guard let self else { return }
            self.stores.session.setWindows(self.windows.map { $0.makeState() })
        }
    }

    /// Restores the previous session per `general.reopenWindows` (TAB-070 … TAB-072): moved
    /// folders follow their bookmarks, deleted ones fall back to their ancestor, tabs on
    /// unmounted volumes wait as "Not connected", background tabs load on activation. Returns
    /// whether the "reopen after crash" offer should be shown.
    @discardableResult
    public func restoreSession(launch: SessionState.LaunchKind, shiftHeld: Bool, appVersion: String) async -> Bool {
        let plan = stores.session.restorePlan(
            mode: settings[AppSettings.Keys.generalReopenWindows], launch: launch, shiftHeld: shiftHeld,
            restoreHistory: settings[AppSettings.Keys.generalRestoreTabHistory],
            offerReopenAfterCrash: settings[AppSettings.Keys.generalOfferReopenAfterCrash]
        )
        switch plan.action {
        case .restore(let states):
            await restoreWindows(states)
            if windows.isEmpty { await openWindow() }
        case .openStartLocationWindow:
            await openWindow()
        case .openNoWindow:
            break
        }
        stores.session.recordLaunch(version: appVersion)
        await services.quickLook.removeTemporaryFiles(olderThan: 24 * 3600)
        return plan.offersReopenAfterCrash
    }

    // MARK: Lifecycle hooks (requests of waves 1–2)

    /// `NSApplication.didBecomeActiveNotification`: re-reads Finder-mirrored and managed
    /// settings (VIEW-212), refreshes the key bindings (MENUS-G2) and checks the cut state
    /// (OPS-003).
    public func applicationDidBecomeActive() {
        isApplicationActive = true
        stores.settings.refreshFinderPreferences()
        stores.settings.refreshManagedValues()
        keyBindings.reload()
        clipboard.checkPasteboard(announcing: true)
        clipboard.updatePolling()
        let privacy = services.privacy
        Task { [weak self] in
            let status = await privacy.fullDiskAccessStatus()
            guard let self else { return }
            let changed = status != self.fullDiskAccess
            self.fullDiskAccess = status
            self.updateBackgroundAccess()
            if changed { self.modelEvents.send(.fullDiskAccessChanged) }
        }
        modelEvents.send(.didBecomeActive)
        refreshCloudRoots()
    }

    // MARK: Privacy-protected locations (NAV-151)

    /// The privacy-protected roots (Desktop, Documents, Downloads, iCloud Drive, volumes …) whose
    /// folders a tab listed in this session: the system asked for consent then, so background
    /// work may touch them from now on.
    public private(set) var openedProtectedRoots: Set<String> = []

    /// What background work may touch (NAV-151): everything with Full Disk Access, otherwise
    /// unprotected locations and the protected roots opened in this session.
    public var backgroundAccess: PrivacyProtectedLocations.BackgroundAccess {
        PrivacyProtectedLocations.BackgroundAccess(hasFullDiskAccess: fullDiskAccess == .granted, openedRoots: openedProtectedRoots)
    }

    /// A tab listed a folder (its first batch arrived): its protected root, if any, counts as
    /// opened from now on, and the recent-items refreshes (Go ▸ Recent Folders, frequent
    /// folders, Home ▸ Recent) may resolve their entries there again (NAV-141, NAV-151).
    func folderWasListed(_ url: URL) {
        guard let root = PrivacyProtectedLocations.protectedRoot(of: url.modelPath, homeDirectory: homeDirectory.modelPath),
              openedProtectedRoots.insert(PrivacyProtectedLocations.canonicalPath(root)).inserted else { return }
        updateBackgroundAccess()
    }

    /// Hands the background access to the stores whose refreshes resolve bookmarks.
    private func updateBackgroundAccess() {
        let access = backgroundAccess
        guard stores.recentItems.backgroundAccess != access else { return }
        stores.recentItems.setBackgroundAccess(access)
    }

    // MARK: Notification buttons

    @ObservationIgnored private var notificationHandlers: [UUID: (String) -> Void] = [:]

    /// Posts a notification whose ``UserNotificationRequest/buttons`` the model answers;
    /// `handler` gets the chosen button's identifier. A newer request with the same identifier
    /// replaces the handler.
    func postNotification(_ request: UserNotificationRequest, handler: @escaping (String) -> Void) {
        guard let presenter = notifications else { return }
        notificationHandlers[request.id] = handler
        Task { await presenter.post(request) }
    }

    /// The user clicked a button of a model notification (the presenter calls it).
    public func notificationButtonChosen(_ buttonID: String, requestID: UUID) {
        guard let handler = notificationHandlers.removeValue(forKey: requestID) else { return }
        handler(buttonID)
    }

    /// `NSApplication.didResignActiveNotification`.
    public func applicationDidResignActive() {
        isApplicationActive = false
        clipboard.updatePolling()
    }

    /// `NSApplication.didHideNotification` / `didUnhideNotification`.
    public func applicationHiddenChanged(_ hidden: Bool) {
        activity.applicationHiddenChanged(hidden)
    }

    /// `NSWorkspace.screensDidSleepNotification` / `screensDidWakeNotification`.
    public func screensAsleepChanged(_ asleep: Bool) {
        activity.screensAsleepChanged(asleep)
    }

    /// `NSWorkspace.sessionDidResignActiveNotification`: saves synchronously (TAB-070).
    public func sessionDidResignActive() {
        activity.sessionActiveChanged(false)
        saveSessionSynchronously()
    }

    /// `NSWorkspace.sessionDidBecomeActiveNotification`.
    public func sessionDidBecomeActive() {
        activity.sessionActiveChanged(true)
    }

    /// `NSWorkspace.willPowerOffNotification`: saves synchronously.
    public func willPowerOff() {
        saveSessionSynchronously()
    }

    /// `applicationWillTerminate`: saves the session, marks the clean exit and flushes every
    /// store synchronously (TAB-072); the pending cut ends with the process (OPS-003).
    public func applicationWillTerminate() {
        isTerminating = true
        saveSessionSynchronously()
        stores.session.markCleanExit()
        ModelSignposts.measure(.viewStateStoreFlush, "quit") { stores.viewSettings.flushSynchronously() }
        stores.flushAllSynchronously()
        memoryMonitor.stop()
        let capacities = self.capacities
        Task { await capacities.flush() }
        let quickLook = services.quickLook
        Task { await quickLook.removeTemporaryFiles(olderThan: nil) }
    }

    /// Writes the session now.
    public func saveSessionSynchronously() {
        sessionSave.cancel()
        stores.session.setWindows(windows.map { $0.makeState() })
        stores.session.flushSynchronously()
    }

    /// The input source changed (MENUS-G2: effective shortcuts are recomputed without relaunch).
    public func inputSourceDidChange() {
        keyBindings.reload()
    }

    /// Releases every window, tab and observation task without touching the session or the
    /// reopen stack (tests; in the app the process ends instead). The model must not be used
    /// afterwards.
    public func tearDown() {
        for window in windows + spareWindows {
            window.closeAllTabs()
        }
        windows.removeAll()
        spareWindows.removeAll()
        keyWindowID = nil
        settingsTask?.cancel()
        volumesTask?.cancel()
        volumeListArrived()
        viewSettingsTask?.cancel()
        gitTask?.cancel()
        restoreValidator.stop()
        foreignProgress.stop()
        for task in dateNotificationTasks { task.cancel() }
        dateNotificationTasks.removeAll()
        dateRefreshWork?.cancel()
        memoryMonitor.stop()
        nameIndex?.stop()
        sessionSave.cancel()
        rules.stop()
        cloudSpace.stop()
        servers.stop()
        operations.stopFollowingEngine()
        for token in cloudWatchTokens { token.cancel() }
        cloudWatchTokens.removeAll()
        cloudRootsDebouncer.cancel()
        home.deactivate()
        trash.stop()
        network.stop()
        devices.deactivate()
        gallery.stop()
        storage.stop()
        capacities.stop()
    }

    /// Clear MacExplorer History (B.1.4): the stores' history, the reopen stack and the undo history
    /// stay separate; this clears the stores and the reopen stack. Tools ▸ Clear History and
    /// Settings ▸ Privacy ▸ Clear both call it; ``onHistoryCleared`` and
    /// ``AppModelEvent/historyCleared`` follow.
    public func clearHistory() {
        stores.clearHistory()
        closedItems.clear()
        commandFinder.forgetHistory()
        onHistoryCleared?()
        modelEvents.send(.historyCleared)
    }

    // MARK: Crash recovery (TAB-072)

    /// The action identities of the crash-recovery banner.
    public nonisolated enum CrashRecoveryAction {
        /// [Reopen Windows].
        public static let reopen = "reopenWindows"
        /// [Ignore].
        public static let ignore = "ignore"
    }

    /// "MacExplorer quit unexpectedly. Do you want to reopen the windows from last time?"
    public nonisolated static var crashRecoveryMessage: String { loc("tab.crashRecovery.message") }

    /// Whether the session read at launch has windows to reopen (after an unclean exit that was
    /// not restored automatically).
    public var canReopenPreviousSession: Bool {
        !(stores.session.storedSession?.windowsForRestore(restoreHistory: settings[AppSettings.Keys.generalRestoreTabHistory]).isEmpty ?? true)
    }

    /// Shows the non-modal crash-recovery banner in the first window (TAB-072) with [Reopen
    /// Windows] (↩) and [Ignore]; call it when ``restoreSession(launch:shiftHeld:appVersion:)``
    /// returned `true`. Returns whether the banner is shown.
    @discardableResult
    public func offerReopenAfterCrash() -> Bool {
        guard canReopenPreviousSession, let tab = (keyWindow ?? windows.first)?.activeTab else { return false }
        let banner = NavigationBanner(text: Self.crashRecoveryMessage, actions: [
            NavigationBanner.Action(id: CrashRecoveryAction.reopen, title: loc("tab.crashRecovery.reopen"), isDefault: true),
            NavigationBanner.Action(id: CrashRecoveryAction.ignore, title: loc("tab.crashRecovery.ignore")),
        ])
        tab.showBanner(banner) { [weak self] action in
            guard action == CrashRecoveryAction.reopen else { return }
            await self?.reopenPreviousSession()
        }
        return true
    }

    /// [Reopen Windows] (TAB-072): opens the windows of the session read at launch (moved
    /// folders follow their bookmarks, tabs on unmounted volumes wait as "Not connected"), in
    /// addition to the windows open now; an untouched start window that shows the start
    /// location is replaced. Returns the number of windows opened.
    @discardableResult
    public func reopenPreviousSession() async -> Int {
        guard let stored = stores.session.storedSession else { return 0 }
        let states = stored.windowsForRestore(restoreHistory: settings[AppSettings.Keys.generalRestoreTabHistory])
        guard !states.isEmpty else { return 0 }
        let placeholder = windows.count == 1 && windows[0].tabs.count == 1 && !(windows[0].activeTab?.canGoBack ?? true) ? windows.first : nil
        let known = Set(windows.map(\.id))
        let opened = await restoreWindows(states.filter { !known.contains($0.id) })
        for window in opened { onWindowActivationRequested?(window) }
        if !opened.isEmpty, let placeholder { closeWindow(placeholder, reason: .system) }
        return opened.count
    }

    /// Opens stored windows (back to front) lazily (TABS-G14): the tab each window shows is
    /// resolved first (moved folders follow their bookmarks, deleted ones fall back to their
    /// ancestor, tabs on unmounted volumes wait as "Not connected"); background tabs appear with
    /// their cached titles and icons, load when first shown and are validated in the background
    /// (``SessionRestoreValidator``). Windows without a restorable tab are left out.
    @discardableResult
    private func restoreWindows(_ states: [WindowState]) async -> [WindowModel] {
        func shownTab(of state: WindowState) -> TabState? { state.tabs.first { $0.id == state.selectedTabID } ?? state.tabs.first }
        let shownFolders = states.compactMap(shownTab).flatMap { [$0, $0.split?.companion].compactMap { $0 } }
        let resolved = await restoreValidator.resolveShownTabs(shownFolders.filter { SessionRestoreValidator.fileURL(of: $0.location) != nil })
        var opened: [WindowModel] = []
        for state in states {
            var stored = state
            var notConnected: [UUID: (volumeName: String?, remountURL: URL?)] = [:]
            /// The folder as restored, `nil` when nothing of it exists any more.
            func restoredState(of tab: TabState) -> TabState? {
                guard let result = resolved[tab.id] else { return tab }
                if case .notConnected(let volumeName, let remountURL)? = result?.state { notConnected[tab.id] = (volumeName, remountURL) }
                return result?.tab
            }
            if let shown = shownTab(of: state), let index = stored.tabs.firstIndex(where: { $0.id == shown.id }) {
                let companion = shown.split.flatMap { restoredState(of: $0.companion) }
                if var restored = restoredState(of: shown) {
                    restored.split = shown.split
                    if let companion { restored.split?.companion = companion } else { restored.split = nil }
                    stored.tabs[index] = restored
                } else if let companion {
                    // Only the second folder is left: it becomes the tab.
                    stored.tabs[index] = companion
                    stored.selectedTabID = companion.id
                } else {
                    // Nothing of its folder exists any more: the window shows its next tab.
                    stored.tabs.removeAll { $0.id == shown.id }
                    stored.selectedTabID = stored.tabs.first?.id
                }
            }
            guard !stored.tabs.isEmpty else { continue }
            let window = WindowModel(state: stored, app: self)
            let shownIDs = Set(window.activeStripTab?.sides.map(\.id) ?? [])
            for tab in window.activeStripTab?.sides ?? [] {
                // Nothing is mounted until the user activates the tab (TAB-070).
                if let notConnected = notConnected[tab.id] { tab.start(notConnected: notConnected) }
            }
            restoreValidator.queue(window.allTabs.filter { !shownIDs.contains($0.id) })
            register(window)
            opened.append(window)
        }
        return opened
    }

    // MARK: Spotlight updates of hidden tabs (TABS-G12)

    /// Pauses the live updates of Spotlight queries while no tab that shows a search, a tag view
    /// or the Gallery is in the foreground (warm and cold tabs get no updates, TABS-G12); they
    /// resume when one becomes visible.
    func updateSpotlightUpdates() {
        guard let control = services.spotlightControl else { return }
        let needsUpdates = windows.contains { window in
            window.allTabs.contains { $0.activityTier == .foreground && $0.location.usesSpotlightQueries }
        }
        if needsUpdates, control.isPaused {
            control.resumeUpdates()
        } else if !needsUpdates, !control.isPaused {
            control.pauseUpdates()
        }
    }
}

extension Location {
    /// Whether the location's items come from Spotlight queries (searches, tag views, the
    /// Gallery).
    nonisolated var usesSpotlightQueries: Bool {
        switch self {
        case .search, .tag, .gallery: true
        default: false
        }
    }

    /// The archive file of an archive location.
    nonisolated var archiveURL: URL? {
        if case .archive(let url, _) = self { return url }
        return nil
    }

    /// The archive file's path of an archive location.
    nonisolated var archivePath: String? { archiveURL?.modelPath }
}
