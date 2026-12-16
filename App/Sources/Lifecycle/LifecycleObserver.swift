import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerStores
import ExplorerSystem
import Foundation

/// Forwards the system's lifecycle notifications to the app model and the app-wide services
/// (the requests of waves 1–3):
///
/// - activation: `AppModel.applicationDidBecomeActive()` (Finder preferences and managed values,
///   key bindings, Full Disk Access, cloud roots), the default-file-browser state, the
///   accessibility pointer size, system text size and Slow Keys, the F-key preference;
/// - resign active, hide/unhide, screens asleep, session resign/become active, power off
///   (synchronous session and store flush), input-source changes (MENUS-G2), clock and locale
///   changes;
/// - defaults changes (`UserDefaults.didChangeNotification`, coalesced to one pass per run-loop
///   turn): the values forced by configuration profiles are re-read;
/// - memory pressure: the icon and thumbnail caches shrink; critical pressure writes every store
///   synchronously.
@MainActor // explicit: the isolated deinit needs it in optimized (whole-module) builds
final class LifecycleObserver {
    private let environment: AppEnvironment
    private let center: NotificationCenter
    private let workspace: NotificationCenter
    private let distributed: NotificationCenter
    private var tokens: [(center: NotificationCenter, token: any NSObjectProtocol)] = []
    private var managedRefreshPending = false

    /// The number of managed-value refreshes (tests).
    private(set) var managedRefreshCount = 0

    /// An observer for an environment; tests pass private notification centers.
    init(environment: AppEnvironment, center: NotificationCenter = .default, workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
         distributed: NotificationCenter = DistributedNotificationCenter.default()) {
        self.environment = environment
        self.center = center
        self.workspace = workspace
        self.distributed = distributed
    }

    isolated deinit {
        for entry in tokens { entry.center.removeObserver(entry.token) }
    }

    /// Starts observing.
    func start() {
        observe(center, NSApplication.didBecomeActiveNotification) { $0.applicationDidBecomeActive() }
        observe(center, NSApplication.didResignActiveNotification) { $0.app.applicationDidResignActive() }
        observe(center, NSApplication.didHideNotification) { $0.app.applicationHiddenChanged(true) }
        observe(center, NSApplication.didUnhideNotification) { $0.app.applicationHiddenChanged(false) }
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.app.screensAsleepChanged(true) }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.app.screensAsleepChanged(false) }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { environment in
            environment.app.sessionDidResignActive()
            environment.stores.flushAllSynchronously()
        }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.app.sessionDidBecomeActive() }
        observe(workspace, NSWorkspace.willPowerOffNotification) { environment in
            environment.app.willPowerOff()
            environment.stores.flushAllSynchronously()
        }
        observe(distributed, Notification.Name("com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged")) {
            $0.app.inputSourceDidChange()
        }
        observe(center, UserDefaults.didChangeNotification) { [weak self] _ in self?.scheduleManagedRefresh() }
        environment.app.resources.onMemoryPressure = { [weak environment] level in
            environment?.memoryPressureChanged(level)
        }
        environment.app.memoryMonitor.start()
    }

    /// Stops observing.
    func stop() {
        for entry in tokens { entry.center.removeObserver(entry.token) }
        tokens.removeAll()
        environment.app.memoryMonitor.stop()
        environment.app.resources.onMemoryPressure = nil
    }

    /// Re-reads the managed values once after a burst of defaults changes (the settings store
    /// writes its own document to the defaults, too).
    private func scheduleManagedRefresh() {
        guard !managedRefreshPending else { return }
        managedRefreshPending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.managedRefreshPending = false
                self.managedRefreshCount += 1
                self.environment.stores.settings.refreshManagedValues()
            }
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping @MainActor (AppEnvironment) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak environment] _ in
            MainActor.assumeIsolated {
                guard let environment else { return }
                handler(environment)
            }
        }
        tokens.append((center, token))
    }
}

extension AppEnvironment {
    /// The app became active: the model and the system-derived preferences refresh.
    func applicationDidBecomeActive() {
        app.applicationDidBecomeActive()
        refreshSystemPreferences()
        // Apple Intelligence can be turned on or off while MacExplorer is in the background (DEV-137).
        refreshEnvironmentFacts()
        if let browser = commandEnvironment.defaultFileBrowser {
            Task { await browser.refresh() }
        }
        dockMenu?.refresh()
    }

    /// Re-reads the pointer size, the system text size and Slow Keys (A11Y-G080, A11Y-G110,
    /// A11Y-G112); the system posts no notification for them.
    func refreshSystemPreferences() {
        let reader = AccessibilityPreferencesReader()
        accessibility.refresh()
        accessibility.update(pointerSizeFactor: reader.pointerSizeFactor())
        let systemScale = reader.systemTextScale()
        accessibility.update(systemTextScale: systemScale)
        textScale.systemFactor = systemScale
        let slowKeys = reader.isSlowKeysEnabled()
        accessibility.update(slowKeysEnabled: slowKeys)
        app.isSlowKeysEnabled = slowKeys
        functionKeys.refresh()
    }

    /// Memory pressure (VIEWS-G284): the caches shrink; critical pressure flushes every store.
    func memoryPressureChanged(_ level: MemoryPressureLevel) {
        let preview: PreviewMemoryPressure = switch level {
        case .normal: .normal
        case .warning: .warning
        case .critical: .critical
        }
        iconService.handleMemoryPressure(preview)
        let thumbnails = thumbnailService
        let visible = Set(app.windows.compactMap(\.activeTab).flatMap { $0.browserView?.visibleItemIDs ?? [] })
        Task { await thumbnails.handleMemoryPressure(preview, visibleItems: visible) }
        if level == .critical {
            stores.flushAllSynchronously()
        }
    }
}
