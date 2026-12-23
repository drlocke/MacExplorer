import ExplorerCore
import Foundation

/// Every store of MacExplorer, opened together on one ``StoreEnvironment`` (the entry point of
/// `AppEnvironment` and of ExplorerModel's `AppModel`).
///
/// The set keeps the stores consistent with the settings: the privacy switches reach
/// ``RecentItemsStore``, ``SearchHistoryStore``, ``CommandUsageStore`` and ``AddressHistoryStore``, and the folder-view
/// settings reach ``ViewSettingsStore`` whenever they change (managed values included). It also
/// implements the cross-store maintenance actions: Clear MacExplorer History (Appendix B §B.1.4)
/// and Reset All Settings (MAC-G074).
public final class StoreSet: Sendable {
    /// How the stores are wired.
    public struct Options: Sendable {
        /// Settings wiring (storage suite, managed values, launch arguments, Finder).
        public var settings: SettingsStore.Options
        /// The default pins.
        public var quickAccess: QuickAccessStore.Options
        /// Exclusions, scoring and limits of the history.
        public var recentItems: RecentItemsStore.Options
        /// Session write interval and placement quiet period.
        public var session: SessionStore.Options
        /// How tag colours are found while seeding the registry.
        public var tagColorResolver: any TagColorResolving
        /// The saved-search folder (`nil` = `~/Library/Saved Searches`).
        public var savedSearchDirectory: URL?

        public init(
            settings: SettingsStore.Options = SettingsStore.Options(),
            quickAccess: QuickAccessStore.Options = .standard,
            recentItems: RecentItemsStore.Options = RecentItemsStore.Options(),
            session: SessionStore.Options = SessionStore.Options(),
            tagColorResolver: any TagColorResolving = SystemTagColorProbe.standard,
            savedSearchDirectory: URL? = nil
        ) {
            self.settings = settings
            self.quickAccess = quickAccess
            self.recentItems = recentItems
            self.session = session
            self.tagColorResolver = tagColorResolver
            self.savedSearchDirectory = savedSearchDirectory
        }
    }

    /// The rows of the Reset All Settings sheet that concern the stores (MAC-G074). "Also restore
    /// Finder as the default file manager" is performed by the app (a `System` row).
    public struct ResetSelection: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        /// `settings.v1` including `ui.*`, `KeyBindings.json` and the command bar layout.
        public static let settingsAndShortcuts = ResetSelection(rawValue: 1 << 0)
        /// `view-settings.json`.
        public static let folderViews = ResetSelection(rawValue: 1 << 1)
        /// Quick access pins and favorites.
        public static let pinsAndFavorites = ResetSelection(rawValue: 1 << 2)
        /// The tag registry.
        public static let tagRegistry = ResetSelection(rawValue: 1 << 3)
        /// Custom actions.
        public static let customActions = ResetSelection(rawValue: 1 << 4)

        /// The rows checked by default (and performed by `--reset-settings`).
        public static let defaultSelection: ResetSelection = [.settingsAndShortcuts, .folderViews]
    }

    /// The roots and services every store was opened with.
    public let environment: StoreEnvironment
    /// `settings.v1` (Appendix B §B.5).
    public let settings: SettingsStore
    /// `KeyBindings.json` (Appendix A §1.1).
    public let keyBindings: KeyBindingsStore
    /// The command bar layout (CMD-048).
    public let commandBar: CommandBarLayoutStore
    /// Quick access pins (PANE-006).
    public let quickAccess: QuickAccessStore
    /// Favorite files (PANE-045).
    public let favorites: FavoritesStore
    /// Recent files, frequent and recent folders (PANE-042, PANE-046, NAV-141, NAV-142).
    public let recentItems: RecentItemsStore
    /// Move To / Copy To / Extract To destinations (OPS-019).
    public let recentDestinations: RecentDestinationsStore
    /// Typed address history (NAV-062).
    public let addressHistory: AddressHistoryStore
    /// Search history (SRCH-084).
    public let searchHistory: SearchHistoryStore
    /// What was used in Find Command or Folder… (PAL-006).
    public let commandUsage: CommandUsageStore
    /// `.savedSearch` files (SRCH-089).
    public let savedSearches: SavedSearchStore
    /// Per-folder view settings (VIEW-070).
    public let viewSettings: ViewSettingsStore
    /// Libraries (DEV-107).
    public let libraries: LibraryStore
    /// `session.json` (TAB-070).
    public let session: SessionStore
    /// Saved sets of tabs (TAB-085).
    public let workspaces: WorkspaceStore
    /// Servers and their groups (SRV-001).
    public let servers: ServerListStore
    /// Automatic rules and their activity (RULE-001).
    public let rules: RulesStore
    /// Cloud files whose space is freed after the upload (DEV-210).
    public let cloudSpace: CloudSpaceStore
    /// Mapped drives, network locations and servers (DEV-044, DEV-049).
    public let networkLocations: NetworkLocationStore
    /// The tag registry (MAC-G022).
    public let tags: TagRegistryStore
    /// Custom actions and enabled Shortcuts (CMD-195).
    public let customActions: CustomActionsStore
    /// Search connectors (SRCH-094).
    public let searchConnectors: SearchConnectorStore

    private init(
        environment: StoreEnvironment,
        settings: SettingsStore,
        keyBindings: KeyBindingsStore,
        commandBar: CommandBarLayoutStore,
        quickAccess: QuickAccessStore,
        favorites: FavoritesStore,
        recentItems: RecentItemsStore,
        recentDestinations: RecentDestinationsStore,
        addressHistory: AddressHistoryStore,
        searchHistory: SearchHistoryStore,
        commandUsage: CommandUsageStore,
        savedSearches: SavedSearchStore,
        viewSettings: ViewSettingsStore,
        libraries: LibraryStore,
        session: SessionStore,
        workspaces: WorkspaceStore,
        servers: ServerListStore,
        rules: RulesStore,
        cloudSpace: CloudSpaceStore,
        networkLocations: NetworkLocationStore,
        tags: TagRegistryStore,
        customActions: CustomActionsStore,
        searchConnectors: SearchConnectorStore
    ) {
        self.environment = environment
        self.settings = settings
        self.keyBindings = keyBindings
        self.commandBar = commandBar
        self.quickAccess = quickAccess
        self.favorites = favorites
        self.recentItems = recentItems
        self.recentDestinations = recentDestinations
        self.addressHistory = addressHistory
        self.searchHistory = searchHistory
        self.commandUsage = commandUsage
        self.savedSearches = savedSearches
        self.viewSettings = viewSettings
        self.libraries = libraries
        self.session = session
        self.workspaces = workspaces
        self.servers = servers
        self.rules = rules
        self.cloudSpace = cloudSpace
        self.networkLocations = networkLocations
        self.tags = tags
        self.customActions = customActions
        self.searchConnectors = searchConnectors
        applySettings(settings.settings, atLaunch: true)
        settings.addObserver { [weak self] change in self?.applySettings(change.settings, atLaunch: false) }
    }

    /// Opens every store (the files are read concurrently on the stores' own queues). The
    /// settings are read first so that no store starts with wrong privacy switches.
    public static func open(_ environment: StoreEnvironment, options: Options = Options()) async -> StoreSet {
        async let keyBindings = KeyBindingsStore.open(environment)
        async let commandBar = CommandBarLayoutStore.open(environment)
        async let quickAccess = QuickAccessStore.open(environment, options: options.quickAccess)
        async let favorites = FavoritesStore.open(environment)
        async let recentItems = RecentItemsStore.open(environment, options: options.recentItems)
        async let recentDestinations = RecentDestinationsStore.open(environment)
        async let addressHistory = AddressHistoryStore.open(environment)
        async let searchHistory = SearchHistoryStore.open(environment)
        async let commandUsage = CommandUsageStore.open(environment)
        async let viewSettings = ViewSettingsStore.open(environment)
        async let libraries = LibraryStore.open(environment)
        async let session = SessionStore.open(environment, options: options.session)
        async let workspaces = WorkspaceStore.open(environment)
        async let servers = ServerListStore.open(environment)
        async let rules = RulesStore.open(environment)
        async let cloudSpace = CloudSpaceStore.open(environment)
        async let networkLocations = NetworkLocationStore.open(environment)
        async let tags = TagRegistryStore.open(environment, colorResolver: options.tagColorResolver)
        async let customActions = CustomActionsStore.open(environment)
        async let searchConnectors = SearchConnectorStore.open(environment)
        let bindings = await keyBindings
        let bar = await commandBar
        let settings = await SettingsStore.open(environment, keyBindings: bindings, commandBar: bar, options: options.settings)
        return await StoreSet(
            environment: environment,
            settings: settings,
            keyBindings: bindings,
            commandBar: bar,
            quickAccess: quickAccess,
            favorites: favorites,
            recentItems: recentItems,
            recentDestinations: recentDestinations,
            addressHistory: addressHistory,
            searchHistory: searchHistory,
            commandUsage: commandUsage,
            savedSearches: SavedSearchStore(environment: environment, directory: options.savedSearchDirectory),
            viewSettings: viewSettings,
            libraries: libraries,
            session: session,
            workspaces: workspaces,
            servers: servers,
            rules: rules,
            cloudSpace: cloudSpace,
            networkLocations: networkLocations,
            tags: tags,
            customActions: customActions,
            searchConnectors: searchConnectors
        )
    }

    /// Every store with a file.
    public var persistentStores: [any PersistentStore] {
        [settings, keyBindings, commandBar, quickAccess, favorites, recentItems, recentDestinations, addressHistory, searchHistory,
         commandUsage, viewSettings, libraries, session, workspaces, servers, rules, cloudSpace, networkLocations, tags, customActions, searchConnectors]
    }

    /// Export and import of settings (MAC-G075).
    public func transfer(appVersion: String) -> SettingsTransfer {
        SettingsTransfer(
            settings: settings,
            keyBindings: keyBindings,
            quickAccess: quickAccess,
            tags: tags,
            customActions: customActions,
            networkLocations: networkLocations,
            servers: servers,
            savedSearches: savedSearches,
            appVersion: appVersion,
            clock: environment.clock
        )
    }

    /// Forwards the privacy switches and folder-view settings to the stores that depend on them.
    private func applySettings(_ settings: AppSettings, atLaunch: Bool) {
        recentItems.setPrivacy(RecentItemsStore.Privacy(settings: settings), isUserChange: !atLaunch)
        searchHistory.isRecordingEnabled = settings[AppSettings.Keys.privacySaveSearchHistory]
        commandUsage.isRecordingEnabled = settings[AppSettings.Keys.privacySaveSearchHistory]
        addressHistory.isRecordingEnabled = settings[AppSettings.Keys.privacySaveAddressHistory]
        viewSettings.update(ViewSettingsStore.Configuration(settings: settings))
    }

    // MARK: Maintenance

    /// Clear MacExplorer History (Appendix B §B.1.4, NAV-064): the recent-files baseline, frequent
    /// folders and their exclusions, the typed address history, the search history, the use of Find
    /// Command or Folder…, Go ▸ Recent Folders, the recent Move To / Copy To / Extract To
    /// destinations, the reopen stack and the activity list of the automatic rules (the rules stay).
    /// Pins, favorites, tags, saved searches and the history of open tabs are kept. (The Dock
    /// recents are cleared by the app with `NSDocumentController.clearRecentDocuments`.)
    public func clearHistory() {
        recentItems.clearHistory()
        addressHistory.removeAll()
        searchHistory.removeAll()
        commandUsage.removeAll()
        recentDestinations.removeAll()
        session.clearClosedItems()
        rules.clearActivity()
    }

    /// Reset All Settings (MAC-G074): writes backups of the selected data into `Backups/` first,
    /// then removes it. Returns the backups written. The app relaunches afterwards.
    @discardableResult
    public func resetAll(_ selection: ResetSelection) -> [URL] {
        var backups: [URL] = []
        let folder = BackupFolder(url: environment.directory.backupsURL, clock: environment.clock)
        func backUp(_ fileName: String) {
            let url = environment.directory.fileURL(fileName)
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            let stem = (fileName as NSString).deletingPathExtension
            do {
                backups.append(try folder.copy(url, named: folder.timestampedName("\(stem)-reset")))
            } catch {
                Log.stores.error("Could not back up \(fileName, privacy: .public) before the reset: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        }
        flushAllSynchronously()
        if selection.contains(.settingsAndShortcuts) {
            if let backup = settings.backupDocument() { backups.append(backup) }
            backUp(StoreFileName.keyBindings)
            backUp(StoreFileName.commandBar)
            settings.reset()
        }
        if selection.contains(.folderViews) {
            backUp(StoreFileName.viewSettings)
            viewSettings.reset()
        }
        if selection.contains(.pinsAndFavorites) {
            backUp(StoreFileName.quickAccess)
            backUp(StoreFileName.favorites)
            quickAccess.reset()
            favorites.reset()
        }
        if selection.contains(.tagRegistry) {
            backUp(StoreFileName.tags)
            tags.reset()
        }
        if selection.contains(.customActions) {
            backUp(StoreFileName.customActions)
            customActions.reset()
        }
        Log.stores.notice("Reset All Settings finished (\(backups.count) backups)")
        return backups
    }

    /// Writes every pending change and waits.
    public func flushAll() async {
        for store in persistentStores { await store.flush() }
    }

    /// Writes every pending change synchronously (`applicationWillTerminate`, power off, session
    /// resign, critical memory pressure).
    public func flushAllSynchronously() {
        for store in persistentStores { store.flushSynchronously() }
    }
}
