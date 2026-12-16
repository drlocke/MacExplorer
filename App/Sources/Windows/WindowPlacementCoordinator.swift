import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation

/// Keeps the browser windows reachable when the display arrangement changes (TAB-053, TABS-G2 …
/// TABS-G7):
///
/// - The triggers come from ExplorerSystem's `DisplayChangeSource`: the display reconfiguration
///   callback (`CGDisplayRegisterReconfigurationCallback`; its begin event captures where every
///   window is), `NSApplication.didChangeScreenParametersNotification`, wake and app activation
///   (the last two run a pass only when the arrangement really changed, otherwise only the
///   invariant is re-checked). Bursts are handled once, 500 ms after the last trigger; frame
///   recording pauses for the quiet period (`SessionStore.noteDisplayReconfiguration()`).
/// - A window that has a record for exactly the new arrangement goes back to that frame (TABS-G3:
///   undocking restores the laptop frame, docking the docked one).
/// - Afterwards only windows that violate the reachable-window invariant are moved or shrunk onto
///   a screen (wrapped in `begin/endApplyingPlacement`, so the fix is not recorded as a user
///   move), and zoomed windows are re-zoomed to the new visible frame. De-miniaturizing and
///   leaving full screen re-check the window too (TABS-G7).
/// - A window whose display disappeared is *displaced*: its frame relative to that display is
///   kept. With `general.windows.minimizeOnDisconnect` it is minimized after it was moved onto
///   the remaining screens (TABS-G6), so de-minimizing shows it in full.
/// - When the display reappears, displaced windows the user left alone return to their former
///   frame on it and minimized ones come back (`general.windows.moveBackOnReconnect`, TABS-G5);
///   a displaced window the user moved meanwhile stays where it is.
///
/// Which display a window belongs to is followed through its moves; a move whose display is gone
/// (the window server migrating the window) never overwrites it.
@MainActor // explicit: the isolated deinit needs it in optimized (whole-module) builds
final class WindowPlacementCoordinator {
    /// The delay after the last screen change.
    static let settleDelay: TimeInterval = 0.5
    /// Frames closer than this count as unchanged (backing-scale rounding).
    static let frameTolerance: CGFloat = 1

    /// A window moved off a display that disappeared.
    struct Displacement {
        /// The display the window was on.
        var displayUUID: String
        /// The window's frame relative to that display's visible frame.
        var relativeFrame: PlacementRecord.RelativeFrame
        /// The frame MacExplorer gave it on the remaining screens.
        var placedFrame: NSRect
        /// Whether MacExplorer minimized it (TABS-G6).
        var minimizedByCoordinator: Bool
    }

    private let windows: () -> [NSWindow]
    private let screens: any ExplorerChromeUI.ScreenProviding
    private let session: SessionStore
    private let scheduler: any ModelScheduling
    private let settings: () -> AppSettings
    private let placementMemory: (NSWindow) -> WindowState.PlacementMemory?
    private let changeSource: (any DisplayChangeSource)?
    /// Tells a browser window that the displays changed (TABS-G4): a tab tear-out in progress
    /// ends at its last valid position and frozen tab widths (TAB-007) are released.
    private let displayChanged: (NSWindow) -> Void
    /// "Displays have separate Spaces" (TABS-G8: off, the reachable-window invariant spans the
    /// displays horizontally).
    private let screensHaveSeparateSpaces: () -> Bool
    private var pending: ScheduledWork?
    private var observers: [any NSObjectProtocol] = []
    private var triggerTask: Task<Void, Never>?
    /// Where a window is: its display and its frame relative to that display.
    struct Position {
        /// The display.
        var displayUUID: String
        /// The frame relative to the display's visible frame.
        var relativeFrame: PlacementRecord.RelativeFrame
    }

    /// The position of each window.
    private var positions: [ObjectIdentifier: Position] = [:]
    /// The displaced windows.
    private(set) var displacements: [ObjectIdentifier: Displacement] = [:]
    /// The displays of the last pass.
    private var knownScreens: [WindowPlacer.ScreenSnapshot] = []
    private var isApplying = false

    /// The number of reconfigurations handled (tests).
    private(set) var handledCount = 0
    /// The triggers received, in order (tests, diagnostics).
    private(set) var receivedTriggers: [DisplayChangeTrigger] = []
    /// The windows moved back onto a screen after de-miniaturizing or leaving full screen (tests).
    private(set) var recheckedCount = 0

    /// - Parameters:
    ///   - windows: the browser windows now.
    ///   - screens: the screen snapshots.
    ///   - session: pauses placement recording and brackets the fixes.
    ///   - scheduler: the model's clock (the settle delay).
    ///   - settings: `general.windows.moveBackOnReconnect`, `general.windows.minimizeOnDisconnect`
    ///     and `general.windows.rememberPositionsPerDisplayArrangement`.
    ///   - placementMemory: the frames a window remembers per display arrangement (TABS-G3).
    ///   - changeSource: the display triggers (`nil` = only the screen-parameters notification).
    ///   - displayChanged: tells a window about the change before it is placed (default: the
    ///     window's `ExplorerWindowController.displayConfigurationChanged()`).
    ///   - screensHaveSeparateSpaces: `NSScreen.screensHaveSeparateSpaces` (tests fix it).
    init(windows: @escaping () -> [NSWindow], screens: any ExplorerChromeUI.ScreenProviding, session: SessionStore, scheduler: any ModelScheduling,
         settings: @escaping () -> AppSettings = { AppSettings() }, placementMemory: @escaping (NSWindow) -> WindowState.PlacementMemory? = { _ in nil },
         changeSource: (any DisplayChangeSource)? = nil,
         displayChanged: @escaping (NSWindow) -> Void = { ($0.windowController as? ExplorerWindowController)?.displayConfigurationChanged() },
         screensHaveSeparateSpaces: @escaping () -> Bool = { NSScreen.screensHaveSeparateSpaces }) {
        self.displayChanged = displayChanged
        self.screensHaveSeparateSpaces = screensHaveSeparateSpaces
        self.windows = windows
        self.screens = screens
        self.session = session
        self.scheduler = scheduler
        self.settings = settings
        self.placementMemory = placementMemory
        self.changeSource = changeSource
    }

    isolated deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        pending?.cancel()
        triggerTask?.cancel()
    }

    /// Starts observing display changes, window moves, de-miniaturizing and full screen.
    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        if let changeSource {
            let triggers = changeSource.triggers()
            triggerTask = Task { [weak self] in
                for await trigger in triggers {
                    self?.handle(trigger)
                }
            }
        } else {
            observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenParametersChanged() }
            })
        }
        for name in [NSWindow.didDeminiaturizeNotification, NSWindow.didExitFullScreenNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.object as? NSWindow).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self, let id, let window = self.windows().first(where: { ObjectIdentifier($0) == id }) else { return }
                    self.recheck(window)
                }
            })
        }
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.object as? NSWindow).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self, let id, let window = self.windows().first(where: { ObjectIdentifier($0) == id }) else { return }
                    self.windowMoved(window)
                }
            })
        }
        rememberDisplays()
    }

    /// Records which display every window is on now.
    func rememberDisplays() {
        knownScreens = screens.screens
        for window in windows() {
            if let position = Self.position(of: window.frame, in: knownScreens) { positions[ObjectIdentifier(window)] = position }
        }
    }

    /// Records the display of a window that has none yet (new windows), on the screens of the
    /// last pass.
    func noteWindow(_ window: NSWindow) {
        let id = ObjectIdentifier(window)
        guard positions[id] == nil, let position = Self.position(of: window.frame, in: knownScreens) else { return }
        positions[id] = position
    }

    /// A window moved or resized: its display is updated unless the display it was on is gone
    /// (the window server moving it off a removed display is not a user move).
    func windowMoved(_ window: NSWindow) {
        guard !isApplying else { return }
        let current = screens.screens
        let id = ObjectIdentifier(window)
        if let previous = positions[id], !current.contains(where: { $0.uuid == previous.displayUUID }) { return }
        if let position = Self.position(of: window.frame, in: current) { positions[id] = position }
    }

    /// Stops observing (tests; the running app observes until it quits).
    func stop() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        triggerTask?.cancel()
        triggerTask = nil
        pending?.cancel()
        pending = nil
    }

    /// A trigger of the display change source (TABS-G4).
    func handle(_ trigger: DisplayChangeTrigger) {
        receivedTriggers.append(trigger)
        switch trigger {
        case .reconfigurationBegan:
            // Where every window is before the change (its display may be gone afterwards).
            if pending == nil {
                for window in windows() { noteWindow(window) }
            }
        case .reconfigured, .screenParameters:
            screenParametersChanged()
        case .wake, .appActivated:
            if Self.identity(of: screens.screens) != Self.identity(of: knownScreens) {
                screenParametersChanged()
            } else if pending == nil {
                verifyInvariant()
            }
        }
    }

    /// The identity of an arrangement: displays, frames and visible frames.
    static func identity(of screens: [WindowPlacer.ScreenSnapshot]) -> [String] {
        screens.map { "\($0.uuid)|\($0.frame.minX),\($0.frame.minY),\($0.frame.width),\($0.frame.height)|\($0.visibleFrame.minX),\($0.visibleFrame.minY),\($0.visibleFrame.width),\($0.visibleFrame.height)" }
            .sorted()
    }

    /// Moves every window that is not reachable back onto a screen (wake and activation without
    /// an arrangement change).
    func verifyInvariant() {
        for window in windows() {
            apply { Self.moveOntoScreenIfNeeded(window, screens: screens, session: session, screensHaveSeparateSpaces: screensHaveSeparateSpaces()) }
        }
    }

    /// A window was de-miniaturized or left full screen (TABS-G7): it is moved onto a screen
    /// when its display is gone or the arrangement changed meanwhile.
    func recheck(_ window: NSWindow) {
        var moved = false
        apply { moved = Self.moveOntoScreenIfNeeded(window, screens: screens, session: session, screensHaveSeparateSpaces: screensHaveSeparateSpaces()) }
        if moved { recheckedCount += 1 }
        if displacements[ObjectIdentifier(window)] == nil, let position = Self.position(of: window.frame, in: screens.screens) {
            positions[ObjectIdentifier(window)] = position
        }
    }

    /// A screen change arrived: recording pauses and the fix runs after the burst.
    func screenParametersChanged() {
        if pending == nil {
            for window in windows() { noteWindow(window) }
        }
        session.noteDisplayReconfiguration()
        pending?.cancel()
        pending = scheduler.schedule(after: Self.settleDelay) { [weak self] in
            self?.pending = nil
            self?.reconcile()
        }
    }

    /// Fixes every window for the current screens: displaced windows first, then the returns of
    /// windows whose display reappeared, then every window that violates the invariant.
    func reconcile() {
        handledCount += 1
        let current = screens.screens
        let currentIDs = Set(current.map(\.uuid))
        let open = windows()
        let openIDs = Set(open.map(ObjectIdentifier.init))
        positions = positions.filter { openIDs.contains($0.key) }
        displacements = displacements.filter { openIDs.contains($0.key) }
        let options = settings()
        let signature = ConfigSignature(screens: current)
        let remembersArrangements = options[AppSettings.Keys.generalWindowsRememberPositionsPerDisplayArrangement]
        // TABS-G4: a tab drag ends and frozen tab widths go before any window is moved, also
        // for a reconfiguration that resizes no window.
        for window in open { displayChanged(window) }
        let separateSpaces = screensHaveSeparateSpaces()
        for window in open {
            let id = ObjectIdentifier(window)
            if remembersArrangements, restoreArrangementFrame(of: window, signature: signature, screens: current) {
                // TABS-G3: the window's frame for exactly this arrangement wins over the
                // displacement and its return.
                displacements[id] = nil
            } else if let position = positions[id], !currentIDs.contains(position.displayUUID), displacements[id] == nil {
                displace(window, from: position, minimizes: options[AppSettings.Keys.generalWindowsMinimizeOnDisconnect])
            } else if let displacement = displacements[id], let screen = current.first(where: { $0.uuid == displacement.displayUUID }) {
                returnWindow(window, displacement: displacement, to: screen, movesBack: options[AppSettings.Keys.generalWindowsMoveBackOnReconnect])
            }
            apply { Self.moveOntoScreenIfNeeded(window, screens: screens, session: session, screensHaveSeparateSpaces: separateSpaces) }
        }
        knownScreens = current
        for window in open where displacements[ObjectIdentifier(window)] == nil {
            if let position = Self.position(of: window.frame, in: current) { positions[ObjectIdentifier(window)] = position }
        }
    }

    /// The frame a window remembers for exactly `signature` (TABS-G3), applied when it differs
    /// from the current one. Full-screen and minimized windows keep their state. Returns whether
    /// a record for the arrangement exists.
    private func restoreArrangementFrame(of window: NSWindow, signature: ConfigSignature, screens current: [WindowPlacer.ScreenSnapshot]) -> Bool {
        guard !window.styleMask.contains(.fullScreen), !window.isMiniaturized,
              let lookup = placementMemory(window)?.lookup(signature), lookup.matchesArrangement else { return false }
        let minSize = WindowPlacer.Size(width: window.minSize.width, height: window.minSize.height)
        let placement = WindowPlacer.place(record: lookup.record, screens: current, minSize: minSize, purpose: .sessionRestore, arrangementMatches: true,
                                           screensHaveSeparateSpaces: screensHaveSeparateSpaces())
        let target = placement.frame.appKitRect
        if !Self.isUnchanged(window.frame, target) {
            apply {
                session.beginApplyingPlacement()
                window.setFrame(target, display: window.isVisible)
                session.endApplyingPlacement()
            }
        }
        if placement.isZoomed, !window.isZoomed { apply { window.zoom(nil) } }
        return true
    }

    /// Moves a window off a removed display onto the remaining screens (and minimizes it with
    /// TABS-G6), remembering where it was.
    private func displace(_ window: NSWindow, from position: Position, minimizes: Bool) {
        apply { Self.moveOntoScreenIfNeeded(window, screens: screens, session: session, screensHaveSeparateSpaces: screensHaveSeparateSpaces()) }
        var minimized = false
        if minimizes, !window.isMiniaturized, !window.styleMask.contains(.fullScreen) {
            window.miniaturize(nil)
            minimized = true
        }
        displacements[ObjectIdentifier(window)] = Displacement(displayUUID: position.displayUUID, relativeFrame: position.relativeFrame, placedFrame: window.frame,
                                                          minimizedByCoordinator: minimized)
    }

    /// A displaced window's display is back: the window returns unless the user moved it.
    private func returnWindow(_ window: NSWindow, displacement: Displacement, to screen: WindowPlacer.ScreenSnapshot, movesBack: Bool) {
        displacements[ObjectIdentifier(window)] = nil
        guard movesBack, Self.isUnchanged(window.frame, displacement.placedFrame) else { return }
        let minSize = WindowPlacer.Size(width: window.minSize.width, height: window.minSize.height)
        let target = WindowPlacer.fit(displacement.relativeFrame.frame(in: screen.visibleFrame), on: screen, minSize: minSize)
        apply {
            session.beginApplyingPlacement()
            window.setFrame(target.appKitRect, display: window.isVisible)
            session.endApplyingPlacement()
        }
        if displacement.minimizedByCoordinator, window.isMiniaturized { window.deminiaturize(nil) }
        positions[ObjectIdentifier(window)] = Position(displayUUID: screen.uuid, relativeFrame: displacement.relativeFrame)
    }

    private func apply(_ body: () -> Void) {
        isApplying = true
        body()
        isApplying = false
    }

    // MARK: Geometry

    /// The position of a frame: the display showing most of it and the frame relative to it.
    static func position(of frame: NSRect, in screens: [WindowPlacer.ScreenSnapshot]) -> Position? {
        display(of: frame, in: screens).map { screen in
            Position(displayUUID: screen.uuid, relativeFrame: PlacementRecord.RelativeFrame(frame: WindowPlacer.Rect(appKit: frame), visibleFrame: screen.visibleFrame))
        }
    }

    /// The screen that shows the largest part of a frame.
    static func display(of frame: NSRect, in screens: [WindowPlacer.ScreenSnapshot]) -> WindowPlacer.ScreenSnapshot? {
        var best: (screen: WindowPlacer.ScreenSnapshot, area: CGFloat)?
        for screen in screens {
            let overlap = frame.intersection(screen.frame.appKitRect)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > 0, area > (best?.area ?? 0) { best = (screen, area) }
        }
        return best?.screen
    }

    /// Whether two frames are equal up to ``frameTolerance``.
    static func isUnchanged(_ a: NSRect, _ b: NSRect) -> Bool {
        abs(a.minX - b.minX) <= frameTolerance && abs(a.minY - b.minY) <= frameTolerance
            && abs(a.width - b.width) <= frameTolerance && abs(a.height - b.height) <= frameTolerance
    }

    /// Moves a window that is not reachable on the current screens back onto one (TABS-G2); a
    /// zoomed window is re-zoomed to its screen's visible frame (TABS-G7). Returns whether the
    /// frame changed.
    @discardableResult
    static func moveOntoScreenIfNeeded(_ window: NSWindow, screens: any ExplorerChromeUI.ScreenProviding, session: SessionStore,
                                       screensHaveSeparateSpaces: Bool = NSScreen.screensHaveSeparateSpaces) -> Bool {
        let snapshots = screens.screens
        guard !snapshots.isEmpty, !window.styleMask.contains(.fullScreen) else { return false }
        let minSize = WindowPlacer.Size(width: window.minSize.width, height: window.minSize.height)
        let frame = WindowPlacer.Rect(appKit: window.frame)
        var target: NSRect?
        if !WindowPlacer.satisfiesInvariant(frame, screens: snapshots, minSize: minSize, screensHaveSeparateSpaces: screensHaveSeparateSpaces) {
            target = WindowPlacer.clamp(frame, screens: snapshots, minSize: minSize, screensHaveSeparateSpaces: screensHaveSeparateSpaces).appKitRect
        } else if window.isZoomed, let screen = display(of: window.frame, in: snapshots) {
            // A zoomed window fills the visible frame of its display, also after it changed
            // (Dock or menu bar resized, resolution changed; the display snapshots, not AppKit's
            // cached screen).
            let visible = screen.visibleFrame.appKitRect
            if !isUnchanged(window.frame, visible) { target = visible }
        }
        guard let target, target != window.frame else { return false }
        session.beginApplyingPlacement()
        window.setFrame(target, display: window.isVisible)
        session.endApplyingPlacement()
        return true
    }
}

extension WindowPlacer.Rect {
    /// The rectangle of an AppKit frame (global coordinates, bottom-left origin).
    init(appKit rect: NSRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }

    /// The AppKit frame.
    var appKitRect: NSRect { NSRect(x: minX, y: minY, width: width, height: height) }
}
