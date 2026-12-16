import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// Places a browser window and remembers its frame (TAB-053, TABS-G1 … TABS-G3, TABS-G7): the
/// frame is stored relative to its display in the window's placement memory (one record per
/// display arrangement) and as the new-window placement of that display; placing goes through
/// Core's `WindowPlacer`, so every frame satisfies the reachable-window invariant (TABS-G2).
/// Only user moves and resizes are recorded (debounced 500 ms), never placements MacExplorer
/// applies itself.
@MainActor
final class WindowPlacementController {
    let windowModel: WindowModel
    let screens: any ScreenProviding
    private weak var window: NSWindow?
    private var recordWork: ScheduledWork?
    /// Placements applied by MacExplorer are not recorded.
    private(set) var isApplyingPlacement = false
    /// The frame before zooming (user frame, TABS-G7).
    private(set) var userFrameBeforeZoom: NSRect?
    /// The frame before full screen.
    private(set) var frameBeforeFullScreen: NSRect?

    /// The record debounce.
    static let recordDelay: TimeInterval = 0.5
    /// The minimum window size.
    static let minimumSize = NSSize(width: 560, height: 360)

    init(windowModel: WindowModel, screens: any ScreenProviding) {
        self.windowModel = windowModel
        self.screens = screens
    }

    private var app: AppModel { windowModel.app }

    /// The window being placed.
    func attach(_ window: NSWindow) {
        self.window = window
    }

    /// The signature of the current display arrangement.
    var signature: ConfigSignature { ConfigSignature(screens: screens.screens) }

    /// Whether frames are remembered per display arrangement.
    private var remembersPerArrangement: Bool { app.settings[AppSettings.Keys.generalWindowsRememberPositionsPerDisplayArrangement] }

    // MARK: Placing

    /// The placement of the window: its own record (restored and reopened windows) or the
    /// new-window placement of the target display, cascaded from the key window.
    func placement(isRestored: Bool, keyWindowFrame: NSRect?, existingFrames: [NSRect]) -> WindowPlacer.Placement {
        let snapshots = screens.screens
        let signature = ConfigSignature(screens: snapshots)
        let minSize = WindowPlacer.Size(width: Self.minimumSize.width, height: Self.minimumSize.height)
        let keyScreen = keyWindowFrame.flatMap { frame in snapshots.first { $0.frame.cgRect.intersects(frame) }?.uuid }
        let purpose: WindowPlacer.Purpose = isRestored ? .sessionRestore : .newWindow(keyWindowScreenUUID: keyScreen, pointerScreenUUID: screens.pointerScreenUUID)
        var record: PlacementRecord?
        var matches = false
        if isRestored {
            if let lookup = remembersPerArrangement ? windowModel.placements.lookup(signature) : windowModel.placements.mostRecent.map({ ($0, false) }) {
                record = lookup.record
                matches = lookup.matchesArrangement
            }
        } else if let display = keyScreen ?? screens.pointerScreenUUID ?? snapshots.first(where: \.isPrimary)?.uuid,
                  let lookup = app.stores.session.newWindowPlacement(signature: signature, displayUUID: display) {
            record = lookup.record
            matches = lookup.matchesArrangement
        }
        // With "Displays have separate Spaces" off a saved frame that straddles the displays is
        // kept when its title band is on screen across them (TABS-G8).
        return WindowPlacer.place(record: record, screens: snapshots, minSize: minSize, purpose: purpose, arrangementMatches: matches,
                                  existingFrames: existingFrames.map(WindowPlacer.Rect.init), keyWindowFrame: keyWindowFrame.map(WindowPlacer.Rect.init),
                                  screensHaveSeparateSpaces: screens.screensHaveSeparateSpaces)
    }

    /// Applies a placement to the window (not recorded).
    func apply(_ placement: WindowPlacer.Placement) {
        guard let window else { return }
        isApplyingPlacement = true
        window.setFrame(placement.frame.cgRect, display: false)
        isApplyingPlacement = false
    }

    /// Moves the window to a frame MacExplorer chose (a revealed spare window; not recorded).
    func applyFrame(_ frame: NSRect) {
        guard let window else { return }
        isApplyingPlacement = true
        window.setFrame(frame, display: false)
        isApplyingPlacement = false
    }

    // MARK: Recording

    /// The user moved or resized the window: records after the debounce.
    func windowFrameChanged() {
        guard !isApplyingPlacement else { return }
        recordWork?.cancel()
        recordWork = app.scheduler.schedule(after: Self.recordDelay) { [weak self] in
            self?.recordWork = nil
            self?.recordNow()
        }
    }

    /// Records the current frame now (window closing).
    func recordNow() {
        guard let window, let screen = window.screen.flatMap(screens.snapshot(of:)) ?? screens.screens.first(where: \.isPrimary) else { return }
        guard app.stores.session.acceptsPlacementRecording else { return }
        let isFullScreen = window.styleMask.contains(.fullScreen)
        let frame = isFullScreen ? (frameBeforeFullScreen ?? window.frame) : window.frame
        let record = PlacementRecord(
            frame: WindowPlacer.Rect(frame), on: screen, isZoomed: window.isZoomed, userFrameBeforeZoom: userFrameBeforeZoom.map(WindowPlacer.Rect.init),
            isFullScreen: isFullScreen, frameBeforeFullScreen: frameBeforeFullScreen.map(WindowPlacer.Rect.init), isMiniaturized: window.isMiniaturized
        )
        let signature = signature
        windowModel.placements.store(record, for: signature, date: app.scheduler.date)
        if !remembersPerArrangement { windowModel.placements.collapseToMostRecent() }
        _ = app.stores.session.recordNewWindowPlacement(record, signature: signature, userInitiated: true)
        app.sessionDidChange()
    }

    /// Notes the frame before a zoom (the zoom toggles back to it).
    func willZoom() {
        guard let window, !window.isZoomed else { return }
        userFrameBeforeZoom = window.frame
    }

    /// Notes the frame before full screen.
    func willEnterFullScreen() {
        frameBeforeFullScreen = window?.frame
    }

    func didExitFullScreen() {
        frameBeforeFullScreen = nil
    }

    /// Cancels a pending record.
    func cancel() {
        recordWork?.cancel()
        recordWork = nil
    }
}
