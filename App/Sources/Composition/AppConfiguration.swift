import AppKit
import ExplorerBrowserUI
import ExplorerChromeUI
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

/// Where an ``AppEnvironment`` keeps its data and which system services it may use.
///
/// Production (``production()``) uses `~/Library/Application Support/MacExplorer`, `settings.v1`
/// in the app's defaults and the live services. The snapshot mode (``snapshot(root:)``) and the
/// hosted tests (`AppConfiguration.testing(…)` in `MacExplorerTests`) use temporary roots, so
/// they never read or write the user's settings, session, history or pasteboard.
struct AppConfiguration {
    /// What the environment is for.
    enum Purpose: Hashable {
        /// The running app.
        case production
        /// `--snapshot`: deterministic defaults on a fixture home.
        case snapshot
        /// Hosted tests.
        case testing
    }

    /// What the environment is for.
    var purpose: Purpose
    /// The stores' directory, clock, home folder and bookmark resolver.
    var storeEnvironment: StoreEnvironment
    /// The stores' wiring (settings storage, default pins, history options).
    var storeOptions: StoreSet.Options
    /// `~/Library/Application Support/MacExplorer` (Trash ledger, operation journals).
    var applicationSupportDirectory: URL
    /// The pasteboard the chrome's Copy Address and the dialogs write to.
    var pasteboard: NSPasteboard
    /// Replaces live services after `AppServices.live` built them (tests: private pasteboard,
    /// silent sounds, recorded announcements, no network or device discovery).
    var customizeServices: (inout AppServices) -> Void
    /// The Dock tile the operation progress is drawn on (`nil` = no Dock progress).
    var dockTile: (any DockTileHosting)?
    /// The notification center of completion notifications (`nil` = no notifications).
    var notificationCenter: (any UserNotificationCentering)?
    /// Shows menus (tests record them instead of tracking).
    var menuPopper: (any ContextMenuPresenter.MenuPopping)?
    /// Whether menus run their tracking loop (off in tests).
    var showsMenus: Bool
    /// The accessibility environment (`nil` = the shared system one).
    var accessibility: AccessibilityEnvironment?
    /// The launch arguments.
    var arguments: LaunchArguments
    /// The displays windows are placed on (`nil` = the system's screens; tests inject a fixed
    /// arrangement).
    var screens: (any ExplorerChromeUI.ScreenProviding)? = nil
    /// The app's descriptor budget (TABS-G11, OPS-G019): directory watchers and the copy engine
    /// draw from it (`nil` = no accounting).
    var descriptorBudget: DescriptorBudget? = nil
    /// Runs the Spotlight queries of the search suggestions (SRCH-088; tests inject a fake).
    var spotlight: any SpotlightQuerying = MetadataQueryRunner()
    /// The background work after the session restore (`nil` = none; only the running app).
    var launchMaintenance: LaunchMaintenance? = nil
    /// The Git status of the details pane and the status bar (tests: no metadata watchers).
    var gitStatus = GitStatusService()
    /// Clears the Dock's recent documents whenever MacExplorer's history is cleared (Tools ▸
    /// Clear History, Settings ▸ Privacy; NAV-141; `nil` = the Dock's list is not touched; tests
    /// record the call instead).
    var clearDockRecents: (() -> Void)? = nil
    /// Builds the dialog presenter (`nil` = ExplorerDialogsUI's coordinator through
    /// ``DialogPresenterFactory``). Hosted tests install a recording presenter, so no dialog ever
    /// appears on screen or holds the main queue in a modal loop.
    var makeDialogs: ((AppEnvironment) -> any DialogPresenting)? = nil
    /// Posts the device and network notifications (eject results, drives that could not be
    /// reconnected; `nil` = none).
    var deviceNotifier: (any DeviceNotificationPosting)? = nil
    /// What triggers the reconnection of mapped network drives besides the launch: the network
    /// becoming available and wake (DEV-045; `nil` = mapped drives are never reconnected).
    var reconnectTriggers: (any ReconnectTriggerSource)? = nil
    /// Where Collect Diagnostics… writes its ZIP (MAC-G072; the Desktop in the running app).
    var diagnosticsDestination: URL
    /// `~/Library/Logs/MacExplorer`: the MetricKit reports in `Diagnostics` (MAC-G071; `nil` =
    /// `Logs` in ``applicationSupportDirectory``, for snapshots and tests).
    var logsDirectory: URL? = nil
    /// The system's crash reports, `~/Library/Logs/DiagnosticReports` (MAC-G071, MAC-G072; `nil`
    /// = `DiagnosticReports` in ``applicationSupportDirectory``, where tests put fake reports).
    var crashReportsDirectory: URL? = nil
    /// The bundled help pages (MAC-G084; `nil` = the app bundle's `Help` folder).
    var helpDirectory: URL? = nil
    /// A folder that stands in for the Trash (`nil` = the system Trash; hosted tests never move
    /// anything to the user's Trash).
    var trashFolder: URL? = nil
    /// The volumes the search suggestions' planner sees (`nil` = the mounted volumes with their
    /// Spotlight state; tests fix them).
    var suggestionVolumes: (any SearchVolumeProviding)? = nil
    /// The system icons (`nil` = `NSWorkspace`; the snapshot mode gives its fixture volume the
    /// startup disk's icon).
    var iconSource: (any IconSource)? = nil
    /// The folders this Mac shares over SMB for the navigation-pane badge and the details pane's
    /// sharing line (PANE-016, PANE-074; `nil` = no network sharing shown; the running app reads
    /// `sharing -l`, tests script it).
    var networkSharing: (any NetworkSharingProviding)? = nil
    /// Wraps the file operation engine once every service is built, after the stand-in Trash
    /// replaced it (`nil` = the engine itself; tests observe the controls the model sends).
    var decorateOperations: ((any FileOperationRunning) -> any FileOperationRunning)? = nil
    /// The administrator helper (D-55) of the file operation engine's Continue as Administrator
    /// and of the access-denied page (DEV-162: Open as Administrator (Read-Only) lists a folder
    /// through it, Get Access Permanently… adds the ACL entry with it); `nil` = ExplorerOperations'
    /// AppleScript executor, for which the system asks for the password. Hosted tests inject a
    /// fake, so no authentication prompt appears.
    var privilegedExecutor: (any PrivilegedExecuting)? = nil
    /// Whether a denied folder belongs to another user (DEV-162; `nil` = its owner read with
    /// `stat`, ``FolderOwnerLookup``).
    var folderOwnership: (any FolderOwnershipChecking)? = nil
    /// The temporary folder of files opened from archives, which Clean Up… counts among
    /// MacExplorer's caches (DEV-021; `nil` = `TMPDIR/MacExplorer/archives` in the running app and
    /// `Archives` in ``applicationSupportDirectory`` for snapshots and tests, so they never list
    /// the test runner's real temporary files).
    var archiveTemporaryRoot: URL? = nil

    /// The archive temporary folder in use (see ``archiveTemporaryRoot``).
    var resolvedArchiveTemporaryRoot: URL {
        if let archiveTemporaryRoot { return archiveTemporaryRoot }
        return purpose == .production ? ArchiveTemporaryStore.defaultRoot : applicationSupportDirectory.appending(component: "Archives", directoryHint: .isDirectory)
    }

    /// The logs folder in use (see ``logsDirectory``).
    var resolvedLogsDirectory: URL {
        logsDirectory ?? applicationSupportDirectory.appending(component: "Logs", directoryHint: .isDirectory)
    }

    /// The crash reports folder in use (see ``crashReportsDirectory``).
    var resolvedCrashReportsDirectory: URL {
        crashReportsDirectory ?? applicationSupportDirectory.appending(component: "DiagnosticReports", directoryHint: .isDirectory)
    }

    /// The running app on the user's data.
    static func production(arguments: LaunchArguments = .current) -> AppConfiguration {
        let environment = StoreEnvironment.production
        let options = StoreSet.Options(recentItems: RecentItemsStore.Options(onFolderRecorded: RecentDocumentsBridge.noteFolder))
        var configuration = AppConfiguration(
            purpose: .production,
            storeEnvironment: environment,
            storeOptions: options,
            applicationSupportDirectory: environment.directory.url,
            pasteboard: .general,
            customizeServices: { _ in },
            dockTile: NSApp.dockTile,
            notificationCenter: SystemUserNotificationCenter(),
            menuPopper: nil,
            showsMenus: true,
            accessibility: nil,
            arguments: arguments,
            diagnosticsDestination: desktopDirectory(home: environment.homeDirectory)
        )
        configuration.descriptorBudget = productionDescriptorBudget()
        configuration.screens = arguments.injectedScreens.map(InjectedScreens.init)
        configuration.clearDockRecents = RecentDocumentsBridge.clear
        configuration.launchMaintenance = .production(finderPreferences: options.settings.finderPreferences)
        configuration.deviceNotifier = UserNotificationPoster()
        configuration.reconnectTriggers = SystemReconnectTriggerSource()
        configuration.networkSharing = NetworkSharingService()
        let logs = userLogsDirectory(home: environment.homeDirectory)
        configuration.logsDirectory = logs.appending(component: "MacExplorer", directoryHint: .isDirectory)
        configuration.crashReportsDirectory = logs.appending(component: "DiagnosticReports", directoryHint: .isDirectory)
        return configuration
    }

    /// `~/Library/Logs` (MetricKit reports in `MacExplorer/Diagnostics`, crash reports in
    /// `DiagnosticReports`; MAC-G071).
    static func userLogsDirectory(home: URL) -> URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?.appending(component: "Logs", directoryHint: .isDirectory)
            ?? home.appending(components: "Library", "Logs", directoryHint: .isDirectory)
    }

    /// The user's Desktop folder.
    static func desktopDirectory(home: URL) -> URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? home.appending(component: "Desktop", directoryHint: .isDirectory)
    }

    /// The budget over the soft descriptor limit `main.swift` raised, minus the descriptors
    /// open at launch (OPS-G018, OPS-G019).
    static func productionDescriptorBudget() -> DescriptorBudget {
        let limit = DescriptorLimit.current().map { Int(clamping: $0.soft) } ?? 256
        return DescriptorBudget(limit: limit, baseline: DescriptorLimit.openDescriptorCount())
    }

    #if !DISTRIBUTION
    /// The snapshot mode on a fixture home below `root` (see ``SnapshotFixture``): default
    /// settings (or the `-<settings key> <value>` overrides of `settingsArguments`, kept in
    /// memory; the display-settings matrix of A11Y-G135 renders the app text size that way), no
    /// discovery, no Dock progress, no notifications, no Spotlight; the general pasteboard is
    /// never written. The startup volume is rooted at `root`, so the fixture home shows the
    /// breadcrumb of a real home folder.
    static func snapshot(root: URL, home: URL, arguments: LaunchArguments,
                         settingsArguments: [String] = ProcessInfo.processInfo.arguments) -> AppConfiguration {
        let stores = root.appending(component: "Stores", directoryHint: .isDirectory)
        let support = root.appending(component: "Support", directoryHint: .isDirectory)
        let environment = StoreEnvironment(directory: StoreDirectory(url: stores), homeDirectory: home)
        let settings = SettingsStore.Options(
            storage: InMemorySettingsStorage(), managedPreferences: StaticManagedPreferences(), launchArguments: settingsArguments,
            finderPreferences: FinderPreferencesReader(domains: StaticPreferenceDomains([:])), seedsFromFinder: false
        )
        let pins = [home] + ["Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"].map { home.appending(component: $0, directoryHint: .isDirectory) } // posix-name: standard folder names of the fixture
        let options = StoreSet.Options(
            settings: settings, quickAccess: QuickAccessStore.Options(defaultFolders: pins), recentItems: RecentItemsStore.Options(excludedRoots: []),
            tagColorResolver: StaticTagColorResolver(), savedSearchDirectory: root.appending(component: "Saved Searches", directoryHint: .isDirectory)
        )
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("de.macexplorer.snapshot.\(UUID().uuidString)"))
        return AppConfiguration(
            purpose: .snapshot,
            storeEnvironment: environment,
            storeOptions: options,
            applicationSupportDirectory: support,
            pasteboard: pasteboard,
            customizeServices: { services in
                services.pasteboard = SystemPasteboard(pasteboard)
                services.locations.network = nil
                services.locations.devices = nil
                services.servers = ServerServices(checker: SnapshotServerChecker())
                services.locations.trash = nil
                services.locations.recentFiles = nil
                services.locations.tagUsage = nil
                services.knownFolders = .fixture(home: home)
                // The fixture's searches, tag views and Gallery crawl it (Spotlight neither
                // indexes nor may reveal anything), and its home has a real home's breadcrumb.
                services.useCrawlerSearch()
                services.volumes = SnapshotVolumeSource(base: services.volumes, root: root)
            },
            dockTile: nil,
            notificationCenter: nil,
            menuPopper: nil,
            showsMenus: true,
            accessibility: AccessibilityEnvironment(source: SnapshotAccessibilitySource()),
            arguments: arguments,
            diagnosticsDestination: home.appending(component: "Desktop", directoryHint: .isDirectory),
            iconSource: SnapshotIconSource(volumeRoot: root)
        )
    }
    #endif
}

extension FolderTypeDetector.KnownFolders {
    /// The known folders of a fixture home (snapshots, tests).
    static func fixture(home: URL) -> FolderTypeDetector.KnownFolders {
        func folder(_ name: String) -> URL { home.appending(component: name, directoryHint: .isDirectory) } // posix-name: standard folder names
        return FolderTypeDetector.KnownFolders(
            home: home, desktop: folder("Desktop"), documents: folder("Documents"), downloads: folder("Downloads"),
            pictures: folder("Pictures"), music: folder("Music"), movies: folder("Movies"),
            volumeRoots: [URL(fileURLWithPath: "/", isDirectory: true)]
        )
    }
}

/// Keeps the Dock's recent documents in step with MacExplorer's history (NAV-141): folders
/// recorded in Go ▸ Recent Folders are added, Clear History empties the list.
enum RecentDocumentsBridge {
    /// The `RecentItemsStore.Options.onFolderRecorded` callback: hops to the main actor.
    nonisolated static let noteFolder: @Sendable (URL) -> Void = { url in
        Task { @MainActor in NSDocumentController.shared.noteNewRecentDocumentURL(url) }
    }

    /// Empties the Dock's recent documents (`StoreSet.clearHistory` does not touch them).
    static func clear() {
        NSDocumentController.shared.clearRecentDocuments(nil)
    }
}
