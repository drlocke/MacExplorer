import ExplorerCore
import ExplorerStores
import Foundation
import Observation
import os

// MARK: - Reopen stack (TAB-080)

/// Reopen Closed Tab / Window (TAB-080): a LIFO stack of at most 25 entries persisted in
/// `session.json`, cleared by Clear MacExplorer History.
public final class ClosedItemStack {
    private let store: SessionStore

    init(store: SessionStore) {
        self.store = store
    }

    /// The entry ⇧⌘T reopens next.
    public var next: SessionState.ClosedItem? { store.session.nextClosedItem }
    /// Whether the stack is empty (the command is disabled).
    public var isEmpty: Bool { next == nil }
    /// Whether the next entry is a window: the title reads "Reopen Closed Window" (D-67).
    public var nextIsWindow: Bool { next?.isWindow ?? false }
    /// The title of `tab.reopenClosed` (the handler's title override).
    public var menuTitle: String {
        let id = CommandID.tabReopenClosed
        guard nextIsWindow else { return CommandCatalog.title(of: id) }
        return CommandCatalog.descriptor(for: id)?.title(.alternate) ?? CommandCatalog.title(of: id)
    }

    /// Pushes a closed tab, batch or window.
    public func push(_ item: SessionState.ClosedItem) {
        store.pushClosedItem(item)
    }

    /// Pops the newest entry.
    public func pop() -> SessionState.ClosedItem? {
        store.popClosedItem()
    }

    /// Clear MacExplorer History (B.1.4).
    public func clear() {
        store.clearClosedItems()
    }
}

// MARK: - Start location (NAV-120, TAB-035)

/// "Open MacExplorer to" (`general.startLocation`): the location of new tabs, new windows, the
/// global shortcut, the Dock menu and reopen events. A missing custom folder, standard folder or
/// iCloud Drive falls back to Home (logged; the Settings row shows the fallback).
public final class StartLocationResolver {
    /// The result of a resolution.
    public struct Resolution: Hashable, Sendable {
        /// The location to open.
        public var location: Location
        /// Whether the configured location was unavailable and Home is used.
        public var didFallBack: Bool
    }

    private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    /// Resolves the configured start location.
    public func resolve() async -> Resolution {
        let settings = app.settings
        let home = app.homeDirectory
        let choice = settings[AppSettings.Keys.generalStartLocation]
        let folder: URL?
        switch choice {
        case .home: return Resolution(location: .home, didFallBack: false)
        case .thisMac: return Resolution(location: .thisMac, didFallBack: false)
        case .homeFolder: folder = home
        case .desktop: folder = home.appending(component: "Desktop", directoryHint: .isDirectory)
        case .documents: folder = home.appending(component: "Documents", directoryHint: .isDirectory)
        case .downloads: folder = home.appending(component: "Downloads", directoryHint: .isDirectory)
        case .iCloudDrive: folder = await app.services.cloudRoots.iCloudDriveFolder()
        case .custom:
            if let bookmark = settings[AppSettings.Keys.generalStartLocationFolder] {
                let resolver = app.bookmarks
                let resolution = await Task.detached { resolver.resolve(bookmark, homeDirectory: home) }.value
                folder = resolution.status == .available && resolution.isDirectory != false ? resolution.url : nil
            } else {
                folder = nil
            }
        }
        guard let folder, let item = try? await app.services.fileSystem.item(at: folder), item.isFolderLike || item.kind == .package else {
            Log.nav.notice("Start location \(choice.rawValue, privacy: .public) is unavailable; opening Home")
            return Resolution(location: .home, didFallBack: true)
        }
        return Resolution(location: .folderLocation(folder), didFallBack: false)
    }
}

// MARK: - Volume policy (VIEWS-G273)

/// What the loading code does on a volume class (VIEWS-G273): network and slow volumes keep
/// browsing fast and never wake remote disks.
public nonisolated struct VolumeLoadingPolicy: Hashable, Sendable {
    /// Thumbnails for visible items.
    public var showsThumbnails: Bool
    /// The concurrency of thumbnail generation.
    public var thumbnailConcurrency: Int
    /// Folder contents previews in folder icons.
    public var showsFolderPreviews: Bool
    /// Custom folder icons.
    public var showsCustomIcons: Bool
    /// Tag dots and the Tags column (visible rows only).
    public var showsTagDots: Bool
    /// `.localized` display names.
    public var readsLocalizedNames: Bool
    /// Item counts of folders.
    public var countsFolderItems: Bool
    /// Folder sizes are calculated (asks when enabled on a network volume).
    public var calculatesFolderSizes: Bool
    /// Content-derived columns read after the scroll pause.
    public var readsContentColumns: Bool
    /// Automatic folder type detection.
    public var detectsFolderType: Bool
    /// Quarantine and broken-alias badges.
    public var showsSlowBadges: Bool
    /// Spotlight-backed columns (Date last opened, Where from).
    public var readsSpotlightColumns: Bool
    /// The preview pane auto-loads files up to this size (MB).
    public var previewAutoLoadLimitMB: Int?
    /// Whether the policy is the network one.
    public var isNetworkPolicy: Bool
}

/// The loading policy per volume class (VIEWS-G273), driven by the `view.network.*` settings.
public final class VolumePolicy {
    private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    /// "These settings keep browsing fast on file servers and avoid waking remote disks."
    public nonisolated static var footnote: String { loc("volumePolicy.footnote") }

    /// The policy of a volume class (`nil` = a local fast volume).
    public func policy(for volumeClass: VolumeClass?) -> VolumeLoadingPolicy {
        let settings = app.settings
        guard let volumeClass, volumeClass.usesNetworkPolicy else {
            return VolumeLoadingPolicy(
                showsThumbnails: true, thumbnailConcurrency: 4, showsFolderPreviews: settings[AppSettings.Keys.viewIconsFolderContentPreviews],
                showsCustomIcons: true, showsTagDots: settings[AppSettings.Keys.viewIconsTagDots], readsLocalizedNames: true, countsFolderItems: true,
                calculatesFolderSizes: settings[AppSettings.Keys.viewCalculateFolderSizes], readsContentColumns: true, detectsFolderType: true,
                showsSlowBadges: true, readsSpotlightColumns: true, previewAutoLoadLimitMB: nil, isNetworkPolicy: false
            )
        }
        return VolumeLoadingPolicy(
            showsThumbnails: settings[AppSettings.Keys.viewNetworkThumbnails], thumbnailConcurrency: 2,
            showsFolderPreviews: settings[AppSettings.Keys.viewNetworkFolderPreviews], showsCustomIcons: settings[AppSettings.Keys.viewNetworkCustomIcons],
            showsTagDots: settings[AppSettings.Keys.viewIconsTagDots], readsLocalizedNames: false,
            countsFolderItems: settings[AppSettings.Keys.viewNetworkCountFolderItems], calculatesFolderSizes: false,
            readsContentColumns: settings[AppSettings.Keys.viewNetworkReadContentsForColumns], detectsFolderType: false, showsSlowBadges: false,
            readsSpotlightColumns: false, previewAutoLoadLimitMB: settings[AppSettings.Keys.viewNetworkPreviewAutoLoadLimitMB], isNetworkPolicy: true
        )
    }

    /// The policy of a location's volume.
    public func policy(for location: Location) -> VolumeLoadingPolicy {
        policy(for: app.volumeClass(for: location))
    }
}

// MARK: - Resources (TABS-G15, VIEWS-G284)

/// The memory pressure level (`DispatchSource.MemoryPressureEvent`).
public nonisolated enum MemoryPressureLevel: String, Hashable, Sendable, Comparable {
    case normal, warning, critical

    private var rank: Int {
        switch self {
        case .normal: 0
        case .warning: 1
        case .critical: 2
        }
    }

    public static func < (lhs: MemoryPressureLevel, rhs: MemoryPressureLevel) -> Bool { lhs.rank < rhs.rank }
}

/// Memory pressure, thermal state and Low Power Mode (TABS-G15, VIEWS-G284) and what they allow:
/// warm tabs, prefetch, thumbnail concurrency, folder-size walks and the network poll interval.
/// Every transition is logged in the `resources` category and emits a signpost; conditions
/// revert when they clear.
@Observable
public final class ResourcePolicy {
    /// The memory pressure level.
    public private(set) var memoryLevel: MemoryPressureLevel = .normal
    /// The thermal state.
    public private(set) var thermalState: ProcessInfo.ThermalState = .nominal
    /// Low Power Mode.
    public private(set) var isLowPowerModeEnabled = false

    /// Hooks the app installs for caches outside the model (thumbnail and icon caches, the
    /// spare window, the browser view cache).
    @ObservationIgnored public var onMemoryPressure: ((MemoryPressureLevel) -> Void)?

    @ObservationIgnored private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    /// Warm background tabs kept (TABS-G15: all normally, the 2 most recent at warning, none at critical).
    public var warmTabLimit: Int {
        switch memoryLevel {
        case .normal: TabActivityController.backgroundViewLimit
        case .warning: 2
        case .critical: 0
        }
    }

    /// Thumbnail and metadata prefetch beyond the visible rows.
    public var allowsPrefetch: Bool {
        memoryLevel == .normal && !isThermallyConstrained && !isLowPowerModeEnabled
    }

    /// The thumbnail generation concurrency (1 under thermal pressure).
    public var thumbnailConcurrency: Int {
        if isThermallyConstrained { return 1 }
        return memoryLevel == .critical ? 1 : 4
    }

    /// Whether folder-size walks pause.
    public var pausesFolderSizes: Bool { isThermallyConstrained || memoryLevel != .normal }

    /// The network folder poll interval (5 s; 15 s in Low Power Mode).
    public var networkPollInterval: TimeInterval { isLowPowerModeEnabled ? 15 : 5 }

    /// The browser view cache limit of background tabs (VIEWS-G283; 2 at warning).
    public var backgroundViewLimit: Int {
        memoryLevel == .normal ? TabActivityController.backgroundViewLimit : 2
    }

    private var isThermallyConstrained: Bool { thermalState == .serious || thermalState == .critical }

    /// Handles a memory pressure level (tests call it directly, VIEWS-G284).
    public func handle(memoryLevel level: MemoryPressureLevel) {
        guard level != memoryLevel else { return }
        let old = memoryLevel
        memoryLevel = level
        ModelLog.resources.notice("Memory pressure \(old.rawValue, privacy: .public) → \(level.rawValue, privacy: .public)")
        PerformanceSignposts.emit(.memoryPressure, level.rawValue)
        let registry = app.directoryModels
        switch level {
        case .warning:
            app.trimExtendedValuesToVisibleItems()
            registry.enforceBudget(targetBytes: registry.budget / 2, includesSearchResults: true)
        case .critical:
            app.trimExtendedValuesToVisibleItems()
            registry.discardBackgroundModels()
            registry.pauseBackgroundSearches()
            // Collapsed-but-cached children of the navigation trees and Details tree rows.
            for window in app.windows { window.releaseCollapsedTreeNodes() }
            app.stores.viewSettings.flushSynchronously()
        case .normal:
            break
        }
        app.activity.recompute()
        onMemoryPressure?(level)
        app.modelEvents.send(.memoryPressure(level))
    }

    /// Handles a thermal state change.
    public func handle(thermalState state: ProcessInfo.ThermalState) {
        guard state != thermalState else { return }
        thermalState = state
        ModelLog.resources.notice("Thermal state \(String(describing: state.rawValue), privacy: .public)")
        app.activity.recompute()
    }

    /// Handles a Low Power Mode change.
    public func handle(lowPowerMode enabled: Bool) {
        guard enabled != isLowPowerModeEnabled else { return }
        isLowPowerModeEnabled = enabled
        ModelLog.resources.notice("Low Power Mode \(enabled ? "on" : "off", privacy: .public)")
        app.activity.recompute()
    }
}

/// Observes the system's memory pressure, thermal state and power mode and forwards them to the
/// ``ResourcePolicy`` (live only; tests call the policy's handlers).
public final class MemoryPressureMonitor {
    private var source: (any DispatchSourceMemoryPressure)?
    private var tasks: [Task<Void, Never>] = []
    private weak var policy: ResourcePolicy?

    init(policy: ResourcePolicy) {
        self.policy = policy
    }

    /// Starts observing.
    public func start() {
        guard source == nil else { return }
        let source = Self.makeSource { [weak self] level in
            Task { @MainActor in self?.policy?.handle(memoryLevel: level) }
        }
        source.resume()
        self.source = source
        policy?.handle(thermalState: ProcessInfo.processInfo.thermalState)
        policy?.handle(lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
        tasks.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: ProcessInfo.thermalStateDidChangeNotification) {
                self?.policy?.handle(thermalState: ProcessInfo.processInfo.thermalState)
            }
        })
        tasks.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: Notification.Name.NSProcessInfoPowerStateDidChange) {
                self?.policy?.handle(lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
            }
        })
    }

    /// Stops observing.
    public func stop() {
        source?.cancel()
        source = nil
        for task in tasks { task.cancel() }
        tasks.removeAll()
    }

    /// Builds the dispatch source in a nonisolated context: its handler runs on a private queue.
    private nonisolated static func makeSource(_ handler: @escaping @Sendable (MemoryPressureLevel) -> Void) -> any DispatchSourceMemoryPressure {
        let queue = DispatchQueue(label: "de.macexplorer.model.memorypressure")
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: queue)
        source.setEventHandler { @Sendable [weak source] in
            guard let event = source?.data else { return }
            if event.contains(.critical) {
                handler(.critical)
            } else if event.contains(.warning) {
                handler(.warning)
            } else {
                handler(.normal)
            }
        }
        return source
    }
}
