import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerPreview
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation

/// The protocol-typed services the model works with, built by the app from the service packages
/// (``live(stores:applicationSupportDirectory:descriptorBudget:privileged:)``) or from fakes in
/// tests (`AppServices.fake(…)` in the test-support part of this package).
public struct AppServices {
    /// Stat, volume facts, extended attributes (VIEWS-G275: every file-system call of the model).
    public var fileSystem: any FileSystemAccess
    /// Folder listing.
    public var lister: any FolderListing
    /// Folder watching.
    public var watcher: any FolderWatching
    /// T2 details of single items (localized names, tags, link targets).
    public var details: any ItemDetailsLoading
    /// Alias and link resolution for opening.
    public var links: any LinkResolving
    /// Folder access classes (drop boxes).
    public var folderAccess: any FolderAccessChecking
    /// Cloud roots of the breadcrumb.
    public var cloudRoots: any CloudRootProviding
    /// The file-system and app probe of the address resolver (NAV-040 … NAV-053).
    public var addressProbe: any AddressResolver.FileSystemProbe
    /// Cloud facts for operations (`nil` without cloud support).
    public var cloud: (any CloudStatusProviding)?
    /// Volume events (`nil` = no volume monitoring).
    public var volumes: (any VolumeEventSource)?
    /// Remounting network shares (`nil` = Reconnect is not offered).
    public var networkMounter: (any NetworkMounting)?
    /// The saved passwords of the servers (SRV-011; `nil` = none are saved).
    public var serverPasswords: ServerPasswords?
    /// The file operation engine.
    public var operations: any FileOperationRunning
    /// Job construction.
    public var jobs: any OperationJobBuilding
    /// Undo validation and inverse jobs.
    public var undo: any UndoExecuting
    /// The engine's dialog bridge (connected to ``AppModel/dialogs``).
    public var dialogBridge: OperationDialogBridge
    /// Opening files and apps.
    public var applications: any ApplicationOpening
    /// Sounds.
    public var sounds: any UISoundPlaying
    /// System hot keys.
    public var systemShortcuts: any SystemShortcutProviding
    /// Privacy settings.
    public var privacy: any PrivacyServicing
    /// Searches.
    public var search: any SearchRunning
    /// Extended properties of visible items.
    public var metadata: any MetadataLoading
    /// Quick Look file preparation.
    public var quickLook: any QuickLookFilePreparing
    /// The keyboard layout (effective shortcuts, MENUS-G2).
    public var keyboardLayouts: any KeyboardLayoutProviding
    /// User App Shortcuts (MENUS-G22).
    public var userKeyEquivalents: any UserKeyEquivalentsProviding
    /// AppKit's key-equivalent matching for the reachability probe (MENUS-G3).
    public var keyEquivalents: any KeyEquivalentMatching
    /// The general pasteboard (tests use a private one).
    public var pasteboard: any PasteboardAccessing
    /// The VoiceOver state.
    public var screenReader: any ScreenReaderStatusProviding
    /// Where announcements are posted.
    public var announcementSink: any AnnouncementSink
    /// The model's clock and timers.
    public var scheduler: any ModelScheduling
    /// The user's home folder.
    public var homeDirectory: URL
    /// The computer name (This Mac label, `%COMPUTERNAME%`).
    public var computerName: String?
    /// The known folders for folder type detection.
    public var knownFolders: FolderTypeDetector.KnownFolders
    /// The services of the virtual locations and the navigation tree (Trash, network, devices,
    /// archives, Spotlight facts, subfolder probes).
    public var locations: LocationServices
    /// Pauses the live updates of the search engine's Spotlight queries while no search, tag
    /// view or Gallery tab is visible (TABS-G12); `nil` = never paused (tests).
    public var spotlightControl: SpotlightQueryControl?
    /// The persisted capacity cache of the volumes (VIEWS-G261); `nil` = the volume list's
    /// values only (tests).
    public var capacityCache: VolumeCapacityCache?
    /// Content snippets of search hits (SRCH-024, the Content layout's snippet line); `nil` =
    /// no snippets.
    public var snippets: (any ContentSnippetExtracting)?
    /// The volume monitor behind ``volumes`` (DEVICES-G10: services that hold handles on
    /// volumes register with it, and the eject releases them first); `nil` = no monitor (tests).
    public var volumeMonitor: VolumeMonitor?
    /// Runs search connectors (SRCH-094); `nil` = connectors cannot run.
    public var searchConnectors: (any SearchConnectorRunning)?
    /// MacExplorer's name index for locations Spotlight does not index (SRCH-106), shared with
    /// ``search``; `nil` = no name index.
    public var nameIndex: NameIndex?
    /// Translates natural-language queries into AQS (SRCH-065, Foundation Models); `nil` = no
    /// natural-language search (tests without one, Macs without the framework).
    public var naturalLanguage: NaturalLanguageQueryTranslator?
    /// Recursive folder and package sizes of the Size column (VIEW-029); `nil` = sizes are never
    /// calculated.
    public var folderSizes: (any FolderSizeMeasuring)?
    /// Git status and last-commit columns (DEV-125); `nil` = no Git data.
    public var git: (any GitStatusProviding)?
    /// The temp names of running and journaled operations, hidden from every listing
    /// (OPS-G011); `nil` = none.
    public var temporaryNames: (any OperationTemporaryNames)?
    /// Other apps' file progress in the visible folders (MAC-G050); `nil` = not observed.
    public var foreignProgress: (any ForeignProgressObserving)?
    /// Compares two folders (CMP-002); it keeps the contents results of unchanged files.
    public var folderComparer = FolderComparer()

    /// Measures disk space on request (DEV-206).
    public var storageAnalyzer = StorageAnalyzer()
    /// Finds files with the same contents on request (DEV-208).
    public var duplicateFinder = DuplicateFinder()
    /// Change signals, shortcuts and scripts of the automatic rules (RULE-002, RULE-005). The
    /// default does nothing; only the live services watch and run.
    public var rules: any RuleServicing = InactiveRuleServices()
    /// The reachability check and the SSH configuration of the server list (SRV-008, SRV-009).
    public var servers = ServerServices()

    /// Frees the local copies of cloud files (DEV-210 … DEV-212); `nil` = never.
    public var cloudSpace: (any CloudSpaceServicing)?

    /// Services from explicit instances (tests and the composition root).
    public init(
        fileSystem: any FileSystemAccess, lister: any FolderListing, watcher: any FolderWatching, details: any ItemDetailsLoading,
        links: any LinkResolving, folderAccess: any FolderAccessChecking, cloudRoots: any CloudRootProviding,
        addressProbe: any AddressResolver.FileSystemProbe, cloud: (any CloudStatusProviding)?,
        volumes: (any VolumeEventSource)?, networkMounter: (any NetworkMounting)?, operations: any FileOperationRunning,
        jobs: any OperationJobBuilding, undo: any UndoExecuting, dialogBridge: OperationDialogBridge, applications: any ApplicationOpening,
        sounds: any UISoundPlaying, systemShortcuts: any SystemShortcutProviding, privacy: any PrivacyServicing, search: any SearchRunning,
        metadata: any MetadataLoading, quickLook: any QuickLookFilePreparing, keyboardLayouts: any KeyboardLayoutProviding,
        userKeyEquivalents: any UserKeyEquivalentsProviding, keyEquivalents: any KeyEquivalentMatching, pasteboard: any PasteboardAccessing, screenReader: any ScreenReaderStatusProviding,
        announcementSink: any AnnouncementSink, scheduler: any ModelScheduling, homeDirectory: URL, computerName: String?,
        knownFolders: FolderTypeDetector.KnownFolders, locations: LocationServices = LocationServices(),
        spotlightControl: SpotlightQueryControl? = nil, capacityCache: VolumeCapacityCache? = nil,
        snippets: (any ContentSnippetExtracting)? = nil, volumeMonitor: VolumeMonitor? = nil,
        searchConnectors: (any SearchConnectorRunning)? = nil, nameIndex: NameIndex? = nil
    ) {
        self.volumeMonitor = volumeMonitor
        self.searchConnectors = searchConnectors
        self.nameIndex = nameIndex
        self.fileSystem = fileSystem
        self.lister = lister
        self.watcher = watcher
        self.details = details
        self.links = links
        self.folderAccess = folderAccess
        self.cloudRoots = cloudRoots
        self.addressProbe = addressProbe
        self.cloud = cloud
        self.volumes = volumes
        self.networkMounter = networkMounter
        self.operations = operations
        self.jobs = jobs
        self.undo = undo
        self.dialogBridge = dialogBridge
        self.applications = applications
        self.sounds = sounds
        self.systemShortcuts = systemShortcuts
        self.privacy = privacy
        self.search = search
        self.metadata = metadata
        self.quickLook = quickLook
        self.keyboardLayouts = keyboardLayouts
        self.userKeyEquivalents = userKeyEquivalents
        self.keyEquivalents = keyEquivalents
        self.pasteboard = pasteboard
        self.screenReader = screenReader
        self.announcementSink = announcementSink
        self.scheduler = scheduler
        self.homeDirectory = homeDirectory
        self.computerName = computerName
        self.knownFolders = knownFolders
        self.locations = locations
        self.spotlightControl = spotlightControl
        self.capacityCache = capacityCache
        self.snippets = snippets
    }

    /// The production services. The engine reads the settings from `stores` when a job is
    /// submitted; its questions go through the returned ``dialogBridge``.
    ///
    /// - Parameters:
    ///   - stores: the opened stores.
    ///   - applicationSupportDirectory: `~/Library/Application Support/MacExplorer` (Trash ledger,
    ///     operation journals).
    ///   - descriptorBudget: the app's descriptor budget (TABS-G11, OPS-G019).
    ///   - privileged: the administrator path of the engine (D-55), when available.
    public static func live(
        stores: StoreSet,
        applicationSupportDirectory: URL,
        descriptorBudget: DescriptorBudget? = nil,
        privileged: (any PrivilegedPrimitiveExecuting)? = nil
    ) -> AppServices {
        let home = stores.environment.homeDirectory
        let fileSystem = FileSystemService()
        let hub = DirectoryWatchHub(budget: descriptorBudget)
        let passwords = ArchivePasswordStore()
        let processRunner = ProcessRunner()
        var operationServices = OperationServices.standard(applicationSupportDirectory: applicationSupportDirectory, homeDirectory: home,
                                                           descriptorBudget: descriptorBudget)
        // Undoing property, permission, compression, icon and ZIP changes runs the writers'
        // restoration jobs (OPS-109).
        operationServices.metadataRestorer = WriterUndoRestorer(dependencies: WriterUndo.Dependencies(passwords: passwords, processRunner: processRunner))
        // MAC-G045: the declared rules of third-party File Provider domains (Google Drive,
        // OneDrive …) are evaluated before an operation changes any item.
        operationServices.providerRules = LiveFileProviderRules(evaluator: FileProviderRuleEvaluator(runner: processRunner), homeDirectory: home)
        let spotlightControl = SpotlightQueryControl()
        // The Spotlight state of volumes is cached per volume and invalidated when volumes
        // mount, unmount or are renamed (the request of wp2g).
        let indexStatus = IndexStatusService()
        Task { await indexStatus.observeMountChanges() }
        let bridge = OperationDialogBridge()
        let settingsStore = stores.settings
        let engine = FileOperationEngine(services: operationServices, interaction: bridge.interaction(privileged: privileged),
                                         settings: { settingsStore.settings })
        let archives = ArchiveReader(processRunner: processRunner)
        let detector = CloudProviderDetector(homeDirectory: home)
        let cloudService = CloudStatusService(detector: detector)
        let uploads = CloudUploadMonitor(detector: detector)
        let diskArbitration = DiskArbitrationSession()
        let volumeService = VolumeService(dependencies: VolumeService.Dependencies(diskArbitration: diskArbitration))
        let monitor = VolumeMonitor(service: volumeService, notificationSource: WorkspaceVolumeNotificationSource(), diskArbitration: diskArbitration)
        let mounter = NetworkMounter(unmounter: SystemVolumeUnmounter(runner: processRunner), mountedShares: { await volumeService.volumes().mountedShares })
        let serverPasswords = ServerPasswords()
        // SRCH-106: opened and fed by the model's NameIndexController while the setting is on.
        let nameIndex = NameIndex(directory: applicationSupportDirectory.appending(component: "NameIndex", directoryHint: .isDirectory),
                                  enumerator: fileSystem)
        var services = AppServices(
            fileSystem: fileSystem,
            lister: fileSystem.lister,
            watcher: DirectoryWatchHubAdapter(hub: hub),
            details: fileSystem,
            links: LiveLinkResolver(),
            folderAccess: LiveFolderAccess(),
            cloudRoots: LiveCloudRoots(homeDirectory: home),
            addressProbe: LiveAddressProbe(fileSystem: fileSystem, lister: fileSystem.lister, details: fileSystem),
            cloud: LiveCloudStatus(service: cloudService, monitor: uploads),
            volumes: monitor,
            networkMounter: LiveNetworkMounter(mounter: mounter, passwords: serverPasswords),
            operations: engine,
            jobs: LiveJobFactory(services: operationServices, archiveReader: archives, processRunner: processRunner, passwords: passwords),
            undo: LiveUndoExecutor(services: operationServices),
            dialogBridge: bridge,
            applications: ApplicationService(),
            sounds: LiveSoundPlayer(),
            systemShortcuts: SystemShortcutService(),
            privacy: PermissionsService(homeDirectory: home),
            search: SearchEngine(dependencies: SearchEngine.Dependencies(directoryEnumerator: fileSystem, archiveListing: archives,
                                                                         volumes: MountedVolumeProvider(indexStatus: indexStatus),
                                                                         nameIndex: nameIndex, spotlightControl: spotlightControl,
                                                                         homeDirectory: home)),
            metadata: MetadataProvider(),
            quickLook: LiveQuickLookFiles(temporaryDirectory: URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true), archives: archives,
                                          fileSystem: fileSystem),
            keyboardLayouts: SystemKeyboardLayouts(),
            userKeyEquivalents: SystemUserKeyEquivalents(),
            keyEquivalents: AppKitKeyEquivalentMatcher(),
            pasteboard: SystemPasteboard(.general),
            screenReader: WorkspaceScreenReaderStatus(),
            announcementSink: AccessibilityAnnouncementSink(),
            scheduler: SystemScheduler.shared,
            homeDirectory: home,
            computerName: Host.current().localizedName,
            knownFolders: .standard(),
            locations: .live(homeDirectory: home, ledger: operationServices.ledger, archives: archives, processRunner: processRunner,
                             indexStatus: indexStatus),
            spotlightControl: spotlightControl,
            capacityCache: VolumeCapacityCache(fileURL: VolumeCapacityCache.fileURL(inSupportDirectory: applicationSupportDirectory)),
            snippets: LiveContentSnippets(),
            volumeMonitor: monitor,
            searchConnectors: OpenSearchProvider(),
            nameIndex: nameIndex
        )
        // SRCH-065: Foundation Models on Macs with Apple Intelligence.
        services.naturalLanguage = NaturalLanguageQueryTranslator()
        // VIEW-029: the sizes lane of the shared I/O scheduler.
        services.folderSizes = FolderSizeCalculator()
        // DEV-038: the burn folders of drives with blank media.
        services.locations.burnFolderRoot = applicationSupportDirectory.appending(component: "Burn Folders", directoryHint: .isDirectory)
        // MAC-G050: other apps' progress (browser downloads, AirDrop) in the visible folders.
        services.foreignProgress = ForeignProgressMonitor()
        // OPS-G011: the engine's temps never appear in listings.
        services.temporaryNames = operationServices.temporaryNames
        // DEV-125: per-file Git columns (the app shares the service with the status bar).
        services.git = LiveGitStatus(service: GitStatusService(processRunner: processRunner))
        // RULE-002, RULE-005: nothing is watched or run before a rule is on.
        services.rules = LiveRuleServices()
        // DEV-210: nothing is freed before a cloud's setting, a rule or the user asks for it.
        services.cloudSpace = LiveCloudSpace(status: cloudService)
        // SRV-008, SRV-009: both work only when the user opens a server or the import.
        services.serverPasswords = serverPasswords
        services.servers = ServerServices(checker: ServerProber(), sshConfig: SSHConfigReader(homeDirectory: home))
        return services
    }
}

/// The engine's ``UndoMetadataRestoring`` over ExplorerOperations' writer jobs: undoing a
/// property, tag, permission, compression, custom-icon or ZIP change runs
/// `WriterUndo.restorationJob(values:at:dependencies:)` (OPS-109).
public nonisolated struct WriterUndoRestorer: UndoMetadataRestoring {
    /// What the restoration jobs need (the archive passwords of the session).
    public let dependencies: WriterUndo.Dependencies

    /// A restorer.
    public init(dependencies: WriterUndo.Dependencies) {
        self.dependencies = dependencies
    }

    public func restorationJob(for values: [String: SettingValue], at url: URL) -> (any OperationJob)? {
        WriterUndo.restorationJob(values: values, at: url, dependencies: dependencies)
    }
}

extension AppServices {
    /// The services with a natural-language translator (SRCH-065).
    public func withNaturalLanguage(_ translator: NaturalLanguageQueryTranslator?) -> AppServices {
        var copy = self
        copy.naturalLanguage = translator
        return copy
    }
}
