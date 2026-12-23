import AppKit
import ExplorerCore
import ExplorerFileSystem
import Foundation
import Observation

/// Where spring-loading was triggered.
public nonisolated enum SpringDestination: Hashable, Sendable {
    /// A folder item in the item list (navigates with `files.drag.springLoadedFolders`).
    case item(FileItem)
    /// A breadcrumb segment.
    case breadcrumbSegment(Location)
    /// A navigation-pane node: `navigates` with `files.drag.springLoadedFolders`, otherwise it
    /// only expands (always on, PANE-027).
    case navigationNode(Location, nodeID: String)
    /// A tab of the strip (always on, TAB-029).
    case tab(UUID)
    /// The Back, Forward or Up button.
    case historyButton(HistoryButton)

    /// A navigation-bar button.
    public enum HistoryButton: String, Hashable, Sendable {
        case back, forward, up
    }
}

/// What a destination does when the spring delay elapses (`springLoadingBehavior`).
public nonisolated enum SpringAction: Hashable, Sendable {
    /// Nothing springs.
    case none
    /// The tab navigates to the location.
    case navigate(Location)
    /// The navigation-pane node expands only.
    case expand(nodeID: String)
    /// The tab becomes the window's active tab.
    case selectTab(UUID)
    /// Back, Forward or Up.
    case history(SpringDestination.HistoryButton)

    /// Whether the destination reports `NSSpringLoadingOptions.enabled`.
    public var isEnabled: Bool { self != .none }
}

/// The system spring-loading settings (`com.apple.springing.enabled`, `…delay`).
public nonisolated struct SystemSpringLoading: Hashable, Sendable {
    /// Whether spring-loading is on in System Settings ▸ Accessibility ▸ Pointer Control.
    public var isEnabled: Bool
    /// The delay (fallback 0.5 s).
    public var delay: TimeInterval

    /// Settings.
    public init(isEnabled: Bool = true, delay: TimeInterval = 0.5) {
        self.isEnabled = isEnabled
        self.delay = delay
    }

    /// The current system values.
    public static var current: SystemSpringLoading {
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: "com.apple.springing.enabled") as? Bool ?? true
        let delay = defaults.object(forKey: "com.apple.springing.delay") as? Double ?? 0.5
        return SystemSpringLoading(isEnabled: enabled, delay: delay > 0 ? delay : 0.5)
    }
}

/// The spring-loading session of one window (NAV-G010 … NAV-G014).
///
/// A session starts with the first spring activation in the window and ends with the drag:
/// the tab that received an accepted drop keeps its sprung location (committed as one history
/// entry, NAV-G011); every other case reverts each touched tab's location and view state, the
/// originally selected tab and the auto-expanded navigation-pane nodes. Leaving the window
/// starts a grace timer of the system spring delay; spring-loading never opens tabs or windows.
@Observable
public final class SpringSessionCoordinator {
    /// Whether a session runs.
    public private(set) var isActive = false
    /// The navigation-pane nodes expanded by hover (collapsed after the drag, PANE-027, D-34).
    public private(set) var autoExpandedNodes: [String] = []
    /// The nodes to collapse after the drag ended (the navigation pane reads and clears them).
    public private(set) var nodesToCollapse: [String] = []
    /// The window.
    @ObservationIgnored public weak var window: WindowModel?
    /// The system settings (injectable).
    @ObservationIgnored public var system: () -> SystemSpringLoading = { .current }
    /// The pressed mouse buttons (the 100 ms safety check for drags of other apps).
    @ObservationIgnored public var pressedMouseButtons: () -> Int = { NSEvent.pressedMouseButtons }

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var touchedTabs: [UUID] = []
    @ObservationIgnored private var originalTabID: UUID?
    @ObservationIgnored private var graceWork: ScheduledWork?
    @ObservationIgnored private var safetyTimer: RepeatingTimer?

    init(app: AppModel) {
        self.app = app
    }

    // MARK: Rules (NAV-G014)

    /// Whether hover triggers spring-loading at all (`accessibility.springLoading` and the system
    /// switch); a Force Click springs even when hover is off.
    public func hoverSprings(isSpaceBar: Bool = false, isForceClick: Bool = false) -> Bool {
        if isForceClick { return true }
        switch app.settings[AppSettings.Keys.accessibilitySpringLoading] {
        case .off: return false
        case .spaceBarOnly: return isSpaceBar
        case .followSystem: return system().isEnabled || isSpaceBar
        }
    }

    /// The spring delay (the system's).
    public var delay: TimeInterval { system().delay }

    /// What a destination does (its `springLoadingBehavior`).
    public func action(for destination: SpringDestination, isSpaceBar: Bool = false, isForceClick: Bool = false) -> SpringAction {
        guard hoverSprings(isSpaceBar: isSpaceBar, isForceClick: isForceClick) else { return .none }
        let navigates = app.settings[AppSettings.Keys.filesDragSpringLoadedFolders]
        switch destination {
        case .tab(let id):
            return .selectTab(id)
        case .navigationNode(let location, let nodeID):
            if navigates, isSpringTarget(location) { return .navigate(location) }
            return .expand(nodeID: nodeID)
        case .item(let item):
            guard navigates, let location = springLocation(of: item) else { return .none }
            return .navigate(location)
        case .breadcrumbSegment(let location):
            guard navigates, isSpringTarget(location) else { return .none }
            return .navigate(location)
        case .historyButton(let button):
            return navigates ? .history(button) : .none
        }
    }

    /// Whether a location is a valid spring target (folders, volumes, This Mac, mounted shares;
    /// never Trash, Home, Gallery, search results, packages or unmounted network items).
    public func isSpringTarget(_ location: Location) -> Bool {
        switch location {
        case .folder:
            // A shown folder knows its access class: write-only and no-access folders never spring.
            if let model = app.directoryModels.existingModel(for: location), let access = model.accessClass, !access.isListable { return false }
            return app.locationProviders.capabilities(for: location).isSpringTarget
        case .thisMac, .special: return true
        default: return false
        }
    }

    /// The location a folder item springs to (aliases and symlinks to folders follow the target;
    /// packages, write-only and no-access folders never spring).
    public func springLocation(of item: FileItem) -> Location? {
        if VirtualItems.isVirtual(item) {
            // Virtual items (hosts, devices, mounted shares) spring only to real folders.
            guard let location = VirtualItems.navigationLocation(of: item), isSpringTarget(location) else { return nil }
            return location
        }
        switch item.kind {
        case .folder, .volume:
            // Write-only drop boxes, traverse-only and no-access folders cannot be listed: they
            // accept the drop (with the drop-box warning) but never spring (NAV-G014).
            guard !item.flags.contains(.unreadable) else { return nil }
            return .folderLocation(item.url)
        case .alias, .symlink:
            guard item.flags.contains(.linkTargetIsDirectory), let target = item.linkTarget else { return nil }
            return item.kind == .alias ? .folderLocation(target) : .folderLocation(item.url)
        default:
            return nil
        }
    }

    // MARK: Session

    /// A destination sprang: starts the session on the first activation and performs the hop.
    public func activate(_ action: SpringAction, in tab: TabModel?) async {
        guard let window, action.isEnabled else { return }
        begin(window: window)
        switch action {
        case .none:
            break
        case .expand(let nodeID):
            if !autoExpandedNodes.contains(nodeID) { autoExpandedNodes.append(nodeID) }
        case .selectTab(let id):
            guard let target = window.tab(withID: id) else { return }
            window.select(target)
        case .navigate(let location):
            guard let tab = tab ?? window.activeTab else { return }
            touch(tab)
            await tab.springNavigate(to: location)
        case .history(let button):
            guard let tab = tab ?? window.activeTab else { return }
            touch(tab)
            await tab.springStep(button)
        }
    }

    private func begin(window: WindowModel) {
        guard !isActive else { return }
        isActive = true
        originalTabID = window.activeTabID
        touchedTabs = []
        autoExpandedNodes = []
        startSafetyTimer()
    }

    private func touch(_ tab: TabModel) {
        guard !touchedTabs.contains(tab.id) else { return }
        touchedTabs.append(tab.id)
        tab.beginSpringSession()
    }

    /// The drag ended. `acceptedIn` is the tab whose location received an accepted drop (a drop
    /// that was accepted counts even when the operation later fails, NAV-G010); `nil` reverts.
    public func dragEnded(acceptedIn tab: TabModel?) {
        guard isActive, let window else { return }
        graceWork?.cancel()
        graceWork = nil
        safetyTimer?.stop()
        for id in touchedTabs {
            guard let touched = window.tab(withID: id) else { continue }
            if let tab, touched === tab {
                touched.commitSpringSession()
            } else {
                touched.revertSpringSession()
            }
        }
        if let tab {
            window.activate(tab)
        } else if let original = originalTabID.flatMap(window.tab(withID:)) {
            window.select(original)
        }
        nodesToCollapse = autoExpandedNodes
        autoExpandedNodes = []
        touchedTabs = []
        originalTabID = nil
        isActive = false
    }

    /// ⎋ during a MacExplorer drag: reverts.
    public func cancel() {
        dragEnded(acceptedIn: nil)
    }

    /// The drag left the window: reverts after the system spring delay unless it comes back.
    public func dragExitedWindow() {
        guard isActive else { return }
        graceWork?.cancel()
        graceWork = app.scheduler.schedule(after: delay, tolerance: 0.05) { [weak self] in
            self?.graceWork = nil
            self?.dragEnded(acceptedIn: nil)
        }
    }

    /// The drag re-entered the window: the session continues.
    public func dragEnteredWindow() {
        graceWork?.cancel()
        graceWork = nil
    }

    /// The window closes during the drag: reverts.
    func windowWillClose() {
        if isActive { dragEnded(acceptedIn: nil) }
    }

    /// The navigation pane collapsed the auto-expanded nodes.
    public func didCollapseAutoExpandedNodes() {
        nodesToCollapse = []
    }

    /// For drags from other apps that end outside the window: every 100 ms the pressed mouse
    /// buttons are checked; no button means the drag ended without a drop here.
    private func startSafetyTimer() {
        if safetyTimer == nil {
            safetyTimer = RepeatingTimer(scheduler: app.scheduler, interval: 0.1) { [weak self] in
                guard let self, self.isActive, self.pressedMouseButtons() == 0 else { return }
                self.dragEnded(acceptedIn: nil)
            }
        }
        safetyTimer?.start()
    }
}
