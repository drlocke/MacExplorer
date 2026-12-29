import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation

/// Every service fake of ``AppServices`` in one place (test-support API). ``makeAppServices()``
/// assembles them; tests script the fakes directly.
public final class FakeServices {
    /// The in-memory file system (listing, stat, details, access classes).
    public let fileSystem = FakeFileSystem()
    /// Folder watching.
    public let watcher = FakeFolderWatcher()
    /// Link resolution.
    public let links = FakeLinkResolver()
    /// Cloud roots.
    public let cloudRoots = FakeCloudRoots()
    /// Cloud facts of operations.
    public let cloud = FakeCloudStatus()
    /// Freeing the space of cloud files.
    public let cloudSpace = FakeCloudSpace()
    /// Volume events.
    public let volumes = FakeVolumeEvents()
    /// Network mounting.
    public let mounter = FakeNetworkMounter()
    /// The operation engine.
    public let runner = FakeOperationRunner()
    /// Job construction.
    public let jobs = FakeJobBuilder()
    /// Undo validation.
    public let undo = FakeUndoExecutor()
    /// Opening files and apps.
    public let applications = FakeApplications()
    /// Sounds.
    public let sounds = FakeSounds()
    /// System hot keys.
    public let systemShortcuts = FakeSystemShortcuts()
    /// Privacy settings.
    public let privacy = FakePrivacy()
    /// Searches.
    public let search = FakeSearchRunner()
    /// Extended properties.
    public let metadata = FakeMetadataLoader()
    /// Quick Look preparation.
    public let quickLook = FakeQuickLookFiles()
    /// The keyboard layout.
    public let keyboardLayouts = FakeKeyboardLayouts()
    /// App Shortcuts.
    public let userKeyEquivalents = FakeUserKeyEquivalents()
    /// The probe's key matching (the US table of the Windows preset).
    public let keyEquivalents: TableKeyEquivalentMatcher
    /// A private pasteboard that records content reads (OPS-012).
    public let pasteboard: SpyPasteboard
    /// VoiceOver on by default, so announcements are posted.
    public let screenReader = FakeScreenReader(isVoiceOverRunning: true)
    /// The posted announcements.
    public let announcements = RecordingAnnouncementSink()
    /// The clock.
    public let scheduler = ManualScheduler()
    /// The engine's dialog bridge.
    public let dialogBridge = OperationDialogBridge()
    /// The home folder of the fake user.
    public var homeDirectory: URL
    /// Network discovery.
    public let networkBrowser = FakeNetworkBrowser()
    /// The reachability checks of the server list.
    public let serverChecker = FakeServerChecker()
    /// The keychain of the server passwords (SRV-011).
    public let passwordStore = FakePasswordStore()
    /// The hosts of the SSH configuration.
    public let sshConfig = FakeSSHConfig()
    /// Share lists.
    public let shareLister = FakeShareLister()
    /// Cameras and phones.
    public let deviceBrowser = FakeDeviceBrowser()
    /// Archive listings.
    public let archiveListing = FakeArchiveListing()
    /// Spotlight recents of other apps.
    public let recentFiles = FakeRecentFiles()
    /// Tag item counts.
    public let tagUsage = FakeTagUsage()
    /// Subfolder probes over the fake file system.
    public let subfolderProbe: FakeSubfolderProbe
    /// The screenshot folder preference.
    public let screenshots = FakeScreenshotLocation()
    /// Spotlight's activity for Home's Recommended and Shared sections.
    public let homeActivity = FakeHomeActivity()
    /// The Spotlight state of volumes (every volume indexed unless set).
    public let indexState = FakeSpotlightIndexState()
    /// Content snippets of search hits.
    public let snippets = FakeContentSnippets()
    /// Search connectors (SRCH-094).
    public let searchConnectors = FakeSearchConnectors()
    /// The name index (SRCH-106; `nil`: none — tests create one over a temporary folder).
    public var nameIndex: NameIndex?
    /// The natural-language translator (SRCH-065); `nil` = none.
    public var naturalLanguage: NaturalLanguageQueryTranslator?
    /// The optical drives (DEV-040); `nil` = none.
    public var opticalDrives: (any OpticalDriveProviding)?
    /// The folder of burn folders (DEV-038); `nil` = none.
    public var burnFolderRoot: URL?
    /// Folder and package sizes over the fake file system (VIEW-029).
    public let folderSizes: FakeFolderSizes
    /// Git repositories, statuses and last commits (DEV-125).
    public let git = FakeGitStatus()
    /// The temps of running operations (OPS-G011).
    public let temporaryNames = FakeTemporaryNames()
    /// Other apps' progress (MAC-G050); `nil` = not observed (tests that need it set one).
    public var foreignProgress: FakeForeignProgress?
    /// The pause switch of live Spotlight queries (TABS-G12).
    public let spotlightControl = SpotlightQueryControl()
    /// The volumes' capacity cache (`nil`: the volume list's values only).
    public var capacityCache: VolumeCapacityCache?
    /// The Trash inventory (tests inject a `TrashInventory` over temporary trash roots).
    public var trash: (any TrashInventoryReading)?
    /// The union-folder roots (`nil`: Finder's system folders).
    public var specialFolderRoots: [SpecialFolderID: [URL]]?
    /// The folder that receives pastes in Applications.
    public var applicationsDestination = URL(filePath: "/Applications", directoryHint: .isDirectory)
    /// The system root node's folder.
    public var systemRoot = URL(filePath: "/", directoryHint: .isDirectory)

    /// Fakes over a private pasteboard (create it with `NSPasteboard(name:)` and release it after
    /// the test; ExplorerTestSupport's `TestPasteboard` does both).
    public init(homeDirectory: URL = URL(filePath: "/Users/alex", directoryHint: .isDirectory), pasteboard: NSPasteboard) {
        self.homeDirectory = homeDirectory
        self.pasteboard = SpyPasteboard(pasteboard)
        subfolderProbe = FakeSubfolderProbe(fileSystem: fileSystem)
        folderSizes = FakeFolderSizes(fileSystem: fileSystem)
        keyEquivalents = TableKeyEquivalentMatcher(table: Self.usMenuTable)
    }

    /// The US probe table of the Windows preset's menu bindings, computed once per process: one
    /// resolver for every descriptor (building a resolver per descriptor cost about 170 ms of
    /// main-actor time per fixture and made large parallel suites time out).
    public nonisolated static let usMenuTable: [PhysicalChord: [KeyChord]] = {
        let resolver = EffectiveShortcutResolver()
        let menuBindings = CommandCatalog.descriptors.flatMap { resolver.shortcuts(for: $0.id) }.filter(\.isMenuKeyEquivalent)
        return TableKeyEquivalentMatcher.usTable(for: menuBindings)
    }()

    /// The services over the fakes.
    public func makeAppServices() -> AppServices {
        var services = AppServices(
            fileSystem: fileSystem, lister: fileSystem, watcher: watcher, details: fileSystem, links: links, folderAccess: fileSystem,
            cloudRoots: cloudRoots,
            addressProbe: LiveAddressProbe(fileSystem: fileSystem, lister: fileSystem, details: fileSystem, searchPath: ["/usr/bin"], applicationFolders: []),
            cloud: cloud, volumes: volumes, networkMounter: mounter, operations: runner, jobs: jobs, undo: undo, dialogBridge: dialogBridge,
            applications: applications, sounds: sounds, systemShortcuts: systemShortcuts, privacy: privacy, search: search, metadata: metadata,
            quickLook: quickLook, keyboardLayouts: keyboardLayouts, userKeyEquivalents: userKeyEquivalents, keyEquivalents: keyEquivalents,
            pasteboard: pasteboard, screenReader: screenReader, announcementSink: announcements, scheduler: scheduler, homeDirectory: homeDirectory,
            computerName: "Test Mac",
            knownFolders: FolderTypeDetector.KnownFolders(
                home: homeDirectory, desktop: homeDirectory.appending(component: "Desktop", directoryHint: .isDirectory),
                documents: homeDirectory.appending(component: "Documents", directoryHint: .isDirectory),
                downloads: homeDirectory.appending(component: "Downloads", directoryHint: .isDirectory),
                pictures: homeDirectory.appending(component: "Pictures", directoryHint: .isDirectory),
                music: homeDirectory.appending(component: "Music", directoryHint: .isDirectory),
                movies: homeDirectory.appending(component: "Movies", directoryHint: .isDirectory)
            ),
            locations: LocationServices(
                trash: trash, network: networkBrowser, shares: shareLister, devices: deviceBrowser, archives: archiveListing,
                recentFiles: recentFiles, tagUsage: tagUsage, subfolders: subfolderProbe, screenshots: screenshots,
                specialFolderRoots: specialFolderRoots, applicationsDestination: applicationsDestination, systemRoot: systemRoot,
                homeActivity: homeActivity, indexState: indexState
            ),
            spotlightControl: spotlightControl, capacityCache: capacityCache, snippets: snippets, searchConnectors: searchConnectors,
            nameIndex: nameIndex
        )
        .withNaturalLanguage(naturalLanguage)
        services.locations.opticalDrives = opticalDrives
        services.locations.burnFolderRoot = burnFolderRoot
        services.folderSizes = folderSizes
        services.git = git
        services.serverPasswords = ServerPasswords(store: passwordStore)
        services.servers = ServerServices(checker: serverChecker, sshConfig: sshConfig)
        services.temporaryNames = temporaryNames
        services.foreignProgress = foreignProgress
        services.cloudSpace = cloudSpace
        return services
    }
}

/// Builds models for tests (test-support API): stores in a temporary folder with in-memory
/// settings, the fake services and an ``AppModel`` over both.
public enum ModelTestHarness {
    /// Opens every store in `directory` with in-memory settings (no user defaults, no managed
    /// preferences, no Finder seeding) and short coalescing intervals.
    public static func makeStores(directory: URL, homeDirectory: URL, settings: [String: SettingValue] = [:],
                                  bookmarks: (any BookmarkResolving)? = nil) async -> StoreSet {
        let environment = StoreEnvironment(directory: StoreDirectory(url: directory), homeDirectory: homeDirectory,
                                           bookmarks: bookmarks ?? SystemBookmarkResolver(), coalescingInterval: .milliseconds(10))
        let storage = InMemorySettingsStorage()
        let options = StoreSet.Options(
            settings: SettingsStore.Options(storage: storage, managedPreferences: StaticManagedPreferences(), launchArguments: [],
                                            finderPreferences: FinderPreferencesReader(domains: StaticPreferenceDomains([:])),
                                            seedsFromFinder: false, coalescingInterval: .milliseconds(10)),
            quickAccess: .defaults(inHome: homeDirectory),
            recentItems: RecentItemsStore.Options(excludedRoots: []),
            session: SessionStore.Options(coalescingInterval: .milliseconds(10)),
            tagColorResolver: StaticTagColorResolver(),
            savedSearchDirectory: directory.appending(component: "Saved Searches", directoryHint: .isDirectory)
        )
        let stores = await StoreSet.open(environment, options: options)
        if !settings.isEmpty {
            _ = stores.settings.update { document in
                for (key, value) in settings { _ = document.setStoredValue(value, forKey: key) }
            }
        }
        return stores
    }

    /// An app model over fresh stores in `storeDirectory` and the fakes; `settings` are stored
    /// before the model starts.
    public static func makeApp(fakes: FakeServices, storeDirectory: URL, settings: [String: SettingValue] = [:],
                               bookmarks: (any BookmarkResolving)? = nil) async -> AppModel {
        let stores = await makeStores(directory: storeDirectory, homeDirectory: fakes.homeDirectory, settings: settings, bookmarks: bookmarks)
        return AppModel(services: fakes.makeAppServices(), stores: stores)
    }
}

/// A ``BookmarkResolving`` that records every resolution (the path and whether it ran on the
/// main thread) and forwards to another resolver (TABS-G14: no file-system call for background
/// tabs on network volumes at launch, never on the main thread).
public nonisolated final class RecordingBookmarkResolver: BookmarkResolving, @unchecked Sendable {
    // @unchecked: every access goes through `lock`; `base` is immutable.
    private let lock = NSLock()
    private let base: any BookmarkResolving
    private var records: [(path: String, onMainThread: Bool)] = []

    /// A recorder over `base` (the system resolver by default).
    public init(base: any BookmarkResolving = SystemBookmarkResolver()) {
        self.base = base
    }

    /// The resolved paths in order, with the thread they were resolved on.
    public var resolutions: [(path: String, onMainThread: Bool)] { lock.withLock { records } }

    public func bookmark(for url: URL) -> StoredBookmark {
        base.bookmark(for: url)
    }

    public func resolve(_ bookmark: StoredBookmark, homeDirectory: URL) -> BookmarkResolution {
        let onMain = Thread.isMainThread
        lock.withLock { records.append((Location.normalizedPath(bookmark.path), onMain)) }
        return base.resolve(bookmark, homeDirectory: homeDirectory)
    }
}
