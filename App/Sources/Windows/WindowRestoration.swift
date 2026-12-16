import AppKit
import ExplorerChromeUI
import ExplorerCore
import Foundation

/// A fixed display arrangement given at launch with `-MXTestScreens <json>` (TABS-G2): a JSON
/// array of `WindowPlacer.ScreenSnapshot`s. Placement then works on these displays instead of
/// `NSScreen.screens`, so a session full of off-screen or corrupt frames can be launched against
/// any arrangement.
final class InjectedScreens: ExplorerChromeUI.ScreenProviding {
    /// The displays; the first primary one has the menu bar.
    let screens: [WindowPlacer.ScreenSnapshot]

    /// An arrangement of displays.
    init(_ screens: [WindowPlacer.ScreenSnapshot]) {
        self.screens = screens
    }

    /// The injected display that shows most of an AppKit screen (else the primary one).
    func snapshot(of screen: NSScreen) -> WindowPlacer.ScreenSnapshot? {
        let frame = screen.frame
        let best = screens.max { lhs, rhs in Self.overlap(lhs, frame) < Self.overlap(rhs, frame) }
        guard let best, Self.overlap(best, frame) > 0 else { return WindowPlacer.primaryScreen(in: screens) }
        return best
    }

    /// The display under the pointer (else the primary one).
    var pointerScreenUUID: String? {
        let point = NSEvent.mouseLocation
        let under = screens.first { screen in
            NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: screen.frame.height).contains(point)
        }
        return (under ?? WindowPlacer.primaryScreen(in: screens))?.uuid
    }

    private static func overlap(_ screen: WindowPlacer.ScreenSnapshot, _ frame: NSRect) -> CGFloat {
        let rect = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: screen.frame.height).intersection(frame)
        return rect.isNull ? 0 : rect.width * rect.height
    }

    /// The arrangement of a `-MXTestScreens` value; `nil` when it is not a non-empty JSON array of
    /// screen snapshots.
    nonisolated static func decode(_ json: String) -> [WindowPlacer.ScreenSnapshot]? {
        guard let screens = try? JSONDecoder().decode([WindowPlacer.ScreenSnapshot].self, from: Data(json.utf8)), !screens.isEmpty else { return nil }
        return screens
    }
}

// MARK: - AppKit restoration for Spaces (TABS-G8)

/// AppKit's window restoration, used only so that macOS returns restored windows to their Spaces
/// after a log-out or restart (D-67: `session.json` restores everything else). Every browser
/// window of the running app is restorable with this class and the window identifier
/// `de.macexplorer.browserWindow.<window id>`; AppKit asks for the windows while
/// MacExplorer is still restoring its session, so the requests wait in
/// ``WindowRestorationBroker`` and are answered with the window MacExplorer restored from
/// `session.json`.
final class WindowRestoration: NSObject, NSWindowRestoration {
    static func restoreWindow(withIdentifier identifier: NSUserInterfaceItemIdentifier, state: NSCoder,
                              completionHandler: @escaping (NSWindow?, (any Error)?) -> Void) {
        guard let broker = (NSApp.delegate as? AppDelegate)?.windowRestorations else {
            completionHandler(nil, CocoaError(.userCancelled))
            return
        }
        broker.request(identifier, completion: completionHandler)
    }
}

/// Holds AppKit's restoration requests until the session is restored, then answers each with
/// the window that has its identifier (or with an error when the window was not restored, so
/// AppKit creates nothing).
final class WindowRestorationBroker {
    private var pending: [(identifier: NSUserInterfaceItemIdentifier, completion: (NSWindow?, (any Error)?) -> Void)] = []
    private var windows: (() -> [NSWindow])?
    private var extendsRestoration = false
    /// Calls `NSApp.extendStateRestoration()` / `completeStateRestoration()` (tests: off).
    var managesApplicationRestoration = true

    /// The requests not answered yet (tests).
    var pendingCount: Int { pending.count }

    /// A restoration request; answered at once once the session is restored.
    func request(_ identifier: NSUserInterfaceItemIdentifier, completion: @escaping (NSWindow?, (any Error)?) -> Void) {
        if let windows {
            answer(identifier, completion: completion, windows: windows())
            return
        }
        if pending.isEmpty, managesApplicationRestoration {
            NSApp.extendStateRestoration()
            extendsRestoration = true
        }
        pending.append((identifier, completion))
    }

    /// The session is restored: every waiting request is answered from `windows`.
    func sessionRestored(windows: @escaping () -> [NSWindow]) {
        self.windows = windows
        let requests = pending
        pending.removeAll()
        let current = windows()
        for request in requests { answer(request.identifier, completion: request.completion, windows: current) }
        if extendsRestoration {
            extendsRestoration = false
            NSApp.completeStateRestoration()
        }
    }

    private func answer(_ identifier: NSUserInterfaceItemIdentifier, completion: (NSWindow?, (any Error)?) -> Void, windows: [NSWindow]) {
        if let window = windows.first(where: { $0.identifier == identifier }) {
            completion(window, nil)
        } else {
            completion(nil, CocoaError(.fileNoSuchFile))
        }
    }

    /// Makes a browser window restorable through ``WindowRestoration`` (the running app only:
    /// AppKit's saved state is keyed by the bundle identifier).
    static func makeRestorable(_ window: NSWindow) {
        window.isRestorable = true
        window.restorationClass = WindowRestoration.self
    }
}
