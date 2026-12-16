import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import Foundation

/// The prewarmed spare window (VIEWS-G220, VIEWS-G221).
///
/// While "Enable window preloading for faster launch times" (`view.windowPreloading`) and "Keep
/// running when all windows are closed" (`general.keepRunningWithoutWindows`) are on, one browser
/// window at the start location (`general.startLocation`) is kept ready: its folder is listed
/// (and kept current by the normal folder watching), its chrome, split view and Details view are
/// built, laid out and drawn, but it is never ordered on screen (never an on-screen window with
/// alpha 0, which Mission Control and screen capture would reveal). The next "new window" shows
/// it instead of building one: every window `AppModel.openWindow` opens (its
/// `spareWindowSource`: File ▸ New Window (⌘N), the global shortcut, Services, reveal, the Go,
/// network and drive commands, links), a Dock click without windows,
/// `macexplorer://open?newWindow=1`, the New Window intent and AppleScript's `make new window`.
/// A shown spare takes the frame of a new window (cascade or the display's
/// saved placement, TAB-053) and goes to the requested location when that differs.
///
/// The spare is prepared after the first window was shown and the app was idle for 2 s (5 s
/// after a hidden login launch), and again 2 s of idleness after it was used; after the system
/// woke, not for 10 s. It is invisible to everything else: it is not a window of the app model
/// (session, Close All, the "last window closed" logic, the Dock menu and AppleScript list only
/// those), not among the window factory's assemblies (the display handling and the window
/// lookups) and excluded from the Window menu. A memory-pressure warning destroys it, and none is
/// prepared until the pressure is back to normal; turning either setting off destroys it at once
/// (the app keeps running), and a new start location replaces it. The shared caches the next
/// window reads first are warmed with the spare (``CachePrewarmer``) and trimmed to their idle size
/// when preloading is turned off.
@MainActor // explicit: the isolated deinit needs it in optimized (whole-module) builds
final class SpareWindowController {
    /// The delays of VIEWS-G221.
    struct Timing {
        /// The idle time before a spare is prepared (after the first window or after a spare was
        /// used).
        var idle: Duration = .seconds(2)
        /// The delay after a launch that showed no window (a hidden login launch).
        var hiddenLaunch: Duration = .seconds(5)
        /// No spare is prepared for this long after the system woke.
        var afterWake: Duration = .seconds(10)
    }

    private let app: AppModel
    private let factory: WindowFactory
    private let screens: any ExplorerChromeUI.ScreenProviding
    /// Where the wake notification comes from (tests set a private center before ``start(firstDelay:)``).
    var workspaceCenter: NotificationCenter

    /// The delays (tests shorten them).
    var timing = Timing()
    /// Whether nothing happened in the app for the given time (no event was handled meanwhile);
    /// tests answer `true`.
    var isIdle: (Duration) -> Bool = { SpareWindowController.noRecentEvent($0) }

    /// The spare while it waits to be shown.
    private(set) var spare: WindowAssembly?
    /// The preparation scheduled or running.
    private var pending: Task<Void, Never>?
    /// The warming pass of the shared caches that follows a prepared spare (VIEWS-G221). It runs
    /// apart from ``pending``, so a settings change during the pass prepares the next spare at once.
    private var warming: Task<Void, Never>?
    /// The identity of the pass ``warming`` runs (a cancelled pass that ends late keeps its
    /// successor).
    private var warmingPass: UUID?
    /// The start-location settings the spare was prepared for.
    private var preparedStart: (location: AppSettings.StartLocation, folder: StoredBookmark?)?
    private var isRunning = false
    /// Whether memory pressure holds the spare back until the level is normal again.
    private(set) var isHeldByMemoryPressure = false
    /// No spare is prepared before this instant (after a wake).
    private var wakeHold: ContinuousClock.Instant?
    private var tokens: [ObserverToken] = []
    private var wakeObserver: (any NSObjectProtocol)?

    /// The spares prepared so far (tests, diagnostics).
    private(set) var preparedCount = 0
    /// The spares shown so far.
    private(set) var shownCount = 0
    /// The spares destroyed without being shown.
    private(set) var discardedCount = 0
    /// Called after a spare was prepared (tests).
    var onPrepared: ((WindowModel) -> Void)?
    /// The shared caches warmed with the spare and trimmed when preloading is turned off
    /// (VIEWS-G220, VIEWS-G221).
    var prewarmer: CachePrewarmer?

    /// A controller over the app's windows; tests pass a private notification center for the
    /// wake notification.
    init(app: AppModel, factory: WindowFactory, screens: any ExplorerChromeUI.ScreenProviding,
         workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.app = app
        self.factory = factory
        self.screens = screens
        self.workspaceCenter = workspaceCenter
    }

    isolated deinit {
        pending?.cancel()
        if let wakeObserver { workspaceCenter.removeObserver(wakeObserver) }
    }

    // MARK: State

    /// Whether spares are wanted: `view.windowPreloading` and `general.keepRunningWithoutWindows`
    /// (VIEWS-G220: preloading depends on staying resident).
    var isEnabled: Bool {
        app.settings[AppSettings.Keys.viewWindowPreloading] && app.settings[AppSettings.Keys.generalKeepRunningWithoutWindows]
    }

    /// Whether a spare is ready.
    var hasSpare: Bool { spare != nil }

    /// Whether a preparation is scheduled or running.
    var isPreparing: Bool { pending != nil }

    /// No key or mouse event was handled for `duration` (the app is idle).
    static func noRecentEvent(_ duration: Duration) -> Bool {
        guard let event = NSApp?.currentEvent else { return true }
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        return ProcessInfo.processInfo.systemUptime - event.timestamp >= seconds
    }

    // MARK: Lifecycle

    /// Starts keeping a spare: the first one is prepared after `firstDelay` (the idle time after
    /// the first window; ``Timing/hiddenLaunch`` after a launch without a window).
    func start(firstDelay: Duration? = nil) {
        guard !isRunning else { return }
        isRunning = true
        let keys = [AppSettings.Keys.viewWindowPreloading.name, AppSettings.Keys.generalKeepRunningWithoutWindows.name,
                    AppSettings.Keys.generalStartLocation.name, AppSettings.Keys.generalStartLocationFolder.name]
        tokens.append(app.observeSettings(keys) { [weak self] in self?.settingsChanged() })
        tokens.append(app.addObserver { [weak self] event in
            if case .memoryPressure(let level) = event { self?.memoryPressureChanged(level) }
        })
        wakeObserver = workspaceCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemDidWake() }
        }
        schedule(after: firstDelay ?? timing.idle)
    }

    /// Stops keeping a spare and destroys the one waiting (tests, teardown).
    func stop() {
        isRunning = false
        for token in tokens { token.cancel() }
        tokens.removeAll()
        if let wakeObserver { workspaceCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        pending?.cancel()
        pending = nil
        warming?.cancel()
        warming = nil
        destroySpare()
    }

    // MARK: Triggers

    /// The settings changed: off destroys the spare at once (VIEWS-G220), on prepares one after
    /// the idle time, and a new start location replaces it.
    private func settingsChanged() {
        guard isRunning else { return }
        guard isEnabled else {
            pending?.cancel()
            pending = nil
            if spare != nil {
                Log.app.notice("Window preloading turned off: the spare window is released")
                destroySpare()
            }
            warming?.cancel()
            warming = nil
            prewarmer?.trimToIdleSize()
            return
        }
        if spare != nil, let preparedStart, preparedStart.location != app.settings[AppSettings.Keys.generalStartLocation]
            || preparedStart.folder != app.settings[AppSettings.Keys.generalStartLocationFolder] {
            destroySpare()
        }
        if spare == nil, pending == nil { schedule(after: timing.idle) }
    }

    /// Memory pressure: a warning (or worse) destroys the spare and holds it back until the level
    /// is normal again.
    private func memoryPressureChanged(_ level: MemoryPressureLevel) {
        guard isRunning else { return }
        switch level {
        case .warning, .critical:
            isHeldByMemoryPressure = true
            pending?.cancel()
            pending = nil
            if spare != nil {
                Log.app.notice("Memory pressure \(level.rawValue, privacy: .public): the spare window is released")
                destroySpare()
            }
        case .normal:
            guard isHeldByMemoryPressure else { return }
            isHeldByMemoryPressure = false
            schedule(after: timing.idle)
        }
    }

    /// The system woke: no spare is prepared for ``Timing/afterWake``.
    private func systemDidWake() {
        guard isRunning else { return }
        wakeHold = ContinuousClock.now.advanced(by: timing.afterWake)
        if spare == nil { schedule(after: timing.afterWake) }
    }

    // MARK: Preparing

    /// Prepares a spare after `delay`, once the app is idle and no wake hold applies.
    private func schedule(after delay: Duration) {
        pending?.cancel()
        pending = nil
        guard wantsSpare else { return }
        pending = Task(priority: .utility) { [weak self] in
            try? await Task.sleep(for: delay)
            while !Task.isCancelled {
                guard let self else { return }
                if let hold = self.wakeHold, hold > .now {
                    try? await Task.sleep(until: hold, clock: .continuous)
                    continue
                }
                if self.isIdle(self.timing.idle) { break }
                try? await Task.sleep(for: self.timing.idle / 4)
            }
            guard !Task.isCancelled else { return }
            await self?.prepare()
        }
    }

    /// Whether a spare should be prepared now.
    private var wantsSpare: Bool {
        isRunning && isEnabled && !isHeldByMemoryPressure && spare == nil
    }

    /// Builds the spare: the model lists the start location, then the window is built in slices.
    private func prepare() async {
        // A preparation that was replaced (cancelled) leaves `pending` to its successor.
        defer { if !Task.isCancelled { pending = nil } }
        guard wantsSpare else { return }
        let start = (location: app.settings[AppSettings.Keys.generalStartLocation], folder: app.settings[AppSettings.Keys.generalStartLocationFolder])
        let location = await app.startLocations.resolve().location
        guard !Task.isCancelled, wantsSpare else { return }
        let model = await app.makeSpareWindow(at: location)
        await Task.yield()
        guard !Task.isCancelled, wantsSpare else {
            app.discardSpare(model)
            return
        }
        let assembly = await factory.assembleSpare(model)
        guard !Task.isCancelled, wantsSpare else {
            factory.discardSpare(assembly)
            app.discardSpare(model)
            return
        }
        spare = assembly
        preparedStart = start
        preparedCount += 1
        Log.app.debug("Spare window prepared")
        onPrepared?(model)
        warmCaches(for: assembly)
    }

    /// Warms the shared caches the next window reads first, in slices at utility priority, in the
    /// spare's appearance and scale (VIEWS-G221). A pass already done is not repeated.
    private func warmCaches(for assembly: WindowAssembly) {
        guard let prewarmer, warming == nil else { return }
        let appearance = assembly.window?.effectiveAppearance
        let scale = assembly.window?.backingScaleFactor
        let pass = UUID()
        warmingPass = pass
        warming = Task(priority: .utility) { [weak self] in
            await prewarmer.warm(appearance: appearance, scale: scale)
            guard let self, self.warmingPass == pass else { return }
            self.warming = nil
        }
    }

    /// Destroys the spare that waits (never shown): its tab closes and its window goes.
    func destroySpare() {
        guard let assembly = spare else { return }
        spare = nil
        preparedStart = nil
        discardedCount += 1
        factory.discardSpare(assembly)
        app.discardSpare(assembly.windowModel)
    }

    // MARK: Showing

    /// A new window: the spare when one is ready, else a window built now
    /// (`AppModel.openWindow`).
    @discardableResult
    func openWindow(at location: Location? = nil, selecting: [ItemID] = [], origin: NavigationOrigin = .user) async -> WindowModel {
        if let window = await takeSpare(at: location, selecting: selecting, origin: origin) { return window }
        return await app.openWindow(at: location, selecting: selecting, origin: origin)
    }

    /// Shows the spare as the new window at `location` (`nil` = where a new window opens:
    /// `general.newWindowOpens`); `nil` when no spare is ready. The next spare is prepared after
    /// the idle time.
    func takeSpare(at location: Location? = nil, selecting: [ItemID] = [], origin: NavigationOrigin = .user) async -> WindowModel? {
        guard let assembly = spare else { return nil }
        spare = nil
        preparedStart = nil
        pending?.cancel()
        pending = nil
        let started = ContinuousClock.now
        let token = PerformanceSignposts.begin(.windowOpen)
        let model = assembly.windowModel
        let target: Location
        if let location {
            target = location
        } else if app.settings[AppSettings.Keys.generalNewWindowOpens] == .currentFolder, let current = app.keyWindow?.activeTab?.location {
            target = current
        } else {
            target = await app.startLocations.resolve().location
        }
        if let tab = model.activeTab, !tab.location.isSameLocation(as: target) {
            // Registered first, then it goes to the target; its content streams in (VIEW-202),
            // and Back does not lead to the prepared location.
            await app.adoptSpare(model, at: nil, origin: .programmatic)
            let viewState = selecting.isEmpty ? nil : NavigationHistory.ViewState(selection: selecting, focusedItem: selecting.first)
            Task { _ = await tab.replaceLocation(with: target, viewState: viewState, origin: origin) }
        } else {
            await app.adoptSpare(model, at: target, selecting: selecting, origin: origin)
        }
        factory.adoptSpare(assembly)
        let frame = newWindowFrame(excluding: model.id)
        if factory.showsWindows {
            assembly.controller.revealSpare(frame: frame)
            LaunchInstrumentation.measureWindowOpen(assembly.window, started: started, token: token, spareHit: true)
        } else {
            assembly.window?.setFrame(frame, display: false)
            assembly.window?.isExcludedFromWindowsMenu = false
            assembly.window?.isRestorable = true
            PerformanceSignposts.end(token, "spare hit, not shown")
        }
        app.keyWindowID = model.id
        shownCount += 1
        schedule(after: timing.idle)
        return model
    }

    /// The frame of a new window now (TAB-053): the display's new-window placement, cascaded from
    /// the frontmost browser window, on the display of that window (else the pointer's, else the
    /// main display).
    func newWindowFrame(excluding windowID: UUID? = nil) -> NSRect {
        let snapshots = screens.screens
        let signature = ConfigSignature(screens: snapshots)
        let others = factory.assemblies.values.filter { $0.windowModel.id != windowID }
        let front = app.keyWindowID.flatMap { id in others.first { $0.windowModel.id == id } } ?? factory.frontmostAssembly.flatMap { front in
            front.windowModel.id == windowID ? nil : front
        }
        let keyFrame = front?.window.flatMap { $0.isVisible ? $0.frame : nil }
        let keyScreen = keyFrame.flatMap { frame in snapshots.first { $0.frame.appKitRect.intersects(frame) }?.uuid }
        let minSize = WindowPlacer.Size(width: SpareWindowController.minimumSize.width, height: SpareWindowController.minimumSize.height)
        var record: PlacementRecord?
        var matches = false
        if let display = keyScreen ?? screens.pointerScreenUUID ?? snapshots.first(where: \.isPrimary)?.uuid,
           let lookup = app.stores.session.newWindowPlacement(signature: signature, displayUUID: display) {
            record = lookup.record
            matches = lookup.matchesArrangement
        }
        let existing = others.compactMap { $0.window }.filter(\.isVisible).map { WindowPlacer.Rect(appKit: $0.frame) }
        // With "Displays have separate Spaces" off a recorded frame that straddles the displays
        // is kept when its title band is on screen across them (TABS-G8), exactly as for a
        // window built without the spare (ExplorerChromeUI's WindowPlacementController).
        let placement = WindowPlacer.place(record: record, screens: snapshots, minSize: minSize,
                                           purpose: .newWindow(keyWindowScreenUUID: keyScreen, pointerScreenUUID: screens.pointerScreenUUID),
                                           arrangementMatches: matches, existingFrames: existing, keyWindowFrame: keyFrame.map { WindowPlacer.Rect(appKit: $0) },
                                           screensHaveSeparateSpaces: screens.screensHaveSeparateSpaces)
        return placement.frame.appKitRect
    }

    /// The minimum size of a browser window (ExplorerChromeUI's window placement).
    static let minimumSize = NSSize(width: 560, height: 360)
}
