#if !DISTRIBUTION
import AppKit
import Darwin
import ExplorerCore
import Foundation

/// `--snapshot-measure-spare` (VIEWS-G220, VIEWS-G221, VIEWS-G222): after the snapshot window
/// is rendered, the snapshot process measures what the prewarmed spare window costs and what
/// turning "Enable window preloading" off gives back, in a process that runs AppKit's own event
/// loop.
///
/// The hosted tests cannot measure the second half: XCTest's waiter runs the main run loop
/// without an autorelease pool per turn, and `-[NSApplication windows]`, which AppKit calls while
/// it fetches events, autoreleases every window into that long-lived pool, so a closed window
/// stays allocated until the test ends (INSIGHTS). The app's event loop drains a pool per event,
/// as in the running app.
@MainActor
enum SnapshotSpareMeasurement {
    /// What the measurement found (bytes of `task_vm_info.phys_footprint`).
    nonisolated struct Result: Codable, Hashable, Sendable {
        /// The footprint with the snapshot window open, before a spare exists.
        var idleBytes: Int64
        /// The footprint with the spare prepared, drawn and the shared caches warmed.
        var withSpareBytes: Int64
        /// The footprint after preloading was turned off and the spare released.
        var releasedBytes: Int64
        /// How long releasing the spare took after the setting changed.
        var releaseMilliseconds: Double
        /// Whether the spare was prepared at all (the other figures are meaningless without).
        var prepared: Bool
        /// Whether the app still runs with a window after the spare was released.
        var keepsRunning: Bool
        /// Whether the spare's window object was freed after its release.
        var windowFreed: Bool

        /// What the spare costs.
        var costBytes: Int64 { withSpareBytes - idleBytes }
        /// What releasing it gave back.
        var dropBytes: Int64 { withSpareBytes - releasedBytes }
    }

    /// The longest wait for the spare to appear, be drawn and warm the caches.
    static let timeout: Duration = .seconds(30)

    /// Measures the spare of `environment` (whose snapshot window is open), in the steady state:
    /// a first spare is prepared and released before the measured one, so the one-time work of
    /// the process (frameworks and classes a browser window loads first, the allocator's first
    /// growth) is not counted as the spare's cost; no later window pays it again, and nothing
    /// could give it back.
    static func measure(_ environment: AppEnvironment) async -> Result {
        let spares = environment.spareWindows
        let settings = environment.app.stores.settings
        spares.timing = SpareWindowController.Timing(idle: .milliseconds(200), hiddenLaunch: .milliseconds(200), afterWake: .seconds(1))
        spares.isIdle = { _ in true }
        let deadline = ContinuousClock.now.advanced(by: timeout)
        // The warm-up cycle.
        spares.start(firstDelay: .milliseconds(100))
        await waitForWarmSpare(environment, until: deadline)
        _ = settings.set(false, for: AppSettings.Keys.viewWindowPreloading)
        while spares.spare != nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        await settle()
        let idle = footprint()
        // The measured cycle.
        _ = settings.set(true, for: AppSettings.Keys.viewWindowPreloading)
        await waitForWarmSpare(environment, until: deadline)
        let prepared = spares.spare != nil
        weak let spareWindow = spares.spare?.window
        await settle()
        let withSpare = footprint()
        _ = settings.set(false, for: AppSettings.Keys.viewWindowPreloading)
        let released = ContinuousClock.now
        while spares.spare != nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        let releaseTime = ContinuousClock.now - released
        await settle()
        let after = footprint()
        spares.stop()
        let milliseconds = Double(releaseTime.components.seconds) * 1000 + Double(releaseTime.components.attoseconds) / 1e15
        Log.app.notice("Spare measurement: idle \(idle, privacy: .public), with spare \(withSpare, privacy: .public), released \(after, privacy: .public) bytes")
        return Result(idleBytes: idle, withSpareBytes: withSpare, releasedBytes: after, releaseMilliseconds: milliseconds, prepared: prepared,
                      keepsRunning: !environment.app.windows.isEmpty, windowFreed: spareWindow == nil)
    }

    /// Waits until a spare is prepared and drawn and the shared caches are warm (bounded).
    private static func waitForWarmSpare(_ environment: AppEnvironment, until deadline: ContinuousClock.Instant) async {
        let spares = environment.spareWindows
        while ContinuousClock.now < deadline, !(isDrawn(spares.spare) && environment.cachePrewarmer.isWarm) {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Whether a spare's browser view is laid out in its window.
    private static func isDrawn(_ spare: WindowAssembly?) -> Bool {
        guard let spare, let window = spare.window else { return false }
        let content = spare.controller.currentContentViewController.view
        return content.window === window && content.frame.width > 0 && !content.needsLayout
    }

    /// Lets deferred work finish and returns free memory to the system, so the next figure
    /// counts live memory only. AppKit drains its event loop's autorelease pool when it has
    /// handled an event; the snapshot process gets none from the user, so it posts itself
    /// application-defined events meanwhile.
    private static func settle() async {
        for _ in 0..<30 {
            postWakeEvent()
            try? await Task.sleep(for: .milliseconds(50))
        }
        malloc_zone_pressure_relief(nil, 0)
        try? await Task.sleep(for: .milliseconds(100))
    }

    /// Posts an application-defined event, which ends the event loop's current turn.
    private static func postWakeEvent() {
        guard let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    /// The physical footprint of the process.
    private static func footprint() -> Int64 {
        PerformanceHUDController.footprint()
    }
}
#endif
