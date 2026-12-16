import AppKit
import ExplorerChromeUI
import ExplorerCommands
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import MacExplorer

/// Display triggers sent by the test instead of the system (TABS-G4 "injected callbacks").
nonisolated final class InjectedDisplayChanges: DisplayChangeSource {
    private let continuation: Mutex<AsyncStream<DisplayChangeTrigger>.Continuation?> = Mutex(nil)

    func triggers() -> AsyncStream<DisplayChangeTrigger> {
        let (stream, continuation) = AsyncStream.makeStream(of: DisplayChangeTrigger.self)
        self.continuation.withLock { $0 = continuation }
        return stream
    }

    /// Delivers a trigger.
    func send(_ trigger: DisplayChangeTrigger) {
        _ = continuation.withLock { $0?.yield(trigger) }
    }
}

extension AppE2E {
    /// Display arrangements beyond removal and return (TABS-G2, TABS-G3, TABS-G4, TABS-G7,
    /// TABS-G8): `-MXTestScreens`, a session full of off-screen and corrupt frames, frames per
    /// arrangement on undocking and docking, the system triggers, re-zooming, de-miniaturizing
    /// and AppKit's restoration requests for Spaces.
    @Suite(.timeLimit(.minutes(2))) struct WindowArrangementE2ETests {
        static let minSize = WindowPlacer.Size(width: 560, height: 360)

        static func rect(_ frame: NSRect) -> WindowPlacer.Rect {
            WindowPlacer.Rect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
        }

        // MARK: TABS-G2

        @Test func theTestScreensArgumentInjectsAnArrangement() throws {
            let screens = FixedScreens(displays: [(uuid: "laptop", frame: NSRect(x: 0, y: 0, width: 1512, height: 982)),
                                                  (uuid: "sidecar", frame: NSRect(x: 1512, y: 0, width: 1366, height: 1024))]).screens
            let json = try #require(String(data: try JSONEncoder().encode(screens), encoding: .utf8))
            let arguments = LaunchArguments(["MacExplorer", LaunchArguments.testScreens, json])
            #expect(arguments.injectedScreens == screens)
            #expect(LaunchArguments(["MacExplorer", LaunchArguments.testScreens, "[]"]).injectedScreens == nil, "an empty arrangement is ignored")
            #expect(LaunchArguments(["MacExplorer", LaunchArguments.testScreens, "{nonsense"]).injectedScreens == nil)
            #expect(LaunchArguments(["MacExplorer"]).injectedScreens == nil)
            let injected = InjectedScreens(screens)
            #expect(injected.screens.map(\.uuid) == ["laptop", "sidecar"])
            #expect(injected.pointerScreenUUID != nil)
        }

        /// A launch with a session whose windows are off every screen, on displays that are gone,
        /// or carry corrupt frames: every restored window is reachable.
        @Test func aSessionOfOffScreenAndCorruptFramesRestoresReachableWindows() async throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerArrangement")
            let home = directory.url.appending(components: "Users", "alex", directoryHint: .isDirectory)
            let documents = home.appending(component: "Documents", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
            let screen = try #require(NSScreen.main ?? NSScreen.screens.first)
            let screens = FixedScreens(frame: screen.visibleFrame.integral)
            let main = try #require(screens.screens.first)
            let signature = ConfigSignature(screens: screens.screens)
            func window(_ record: PlacementRecord, signature: ConfigSignature) -> WindowState {
                var memory = WindowState.PlacementMemory()
                memory.store(record, for: signature, date: Date())
                return WindowState(placements: memory, tabs: [TabState(location: .appFolder(documents))])
            }
            let size = WindowPlacer.Size(width: 900, height: 600)
            let gone = ConfigSignature(screens: FixedScreens(displays: [(uuid: "gone", frame: NSRect(x: -5000, y: 3000, width: 2560, height: 1440))]).screens)
            let states = [
                // Far off the only screen, same arrangement.
                window(PlacementRecord(displayUUID: main.uuid, displayName: main.name, topLeftOffset: .init(x: 9000, y: -4000), size: size,
                                       visibleFrameSizeAtSave: main.visibleFrame.size), signature: signature),
                // On a display that is gone.
                window(PlacementRecord(displayUUID: "gone", displayName: "Gone", topLeftOffset: .init(x: 2400, y: 1300), size: size,
                                       visibleFrameSizeAtSave: .init(width: 2560, height: 1440)), signature: gone),
                // A zoomed window of a 5K display restored on this one.
                window(PlacementRecord(displayUUID: "studio", displayName: "Studio Display", displayPixelSize: .init(width: 5120, height: 2880),
                                       topLeftOffset: .init(x: 0, y: 0), size: .init(width: 2560, height: 1415),
                                       visibleFrameSizeAtSave: .init(width: 2560, height: 1415), isZoomed: true), signature: gone),
                // Larger than the screen.
                window(PlacementRecord(displayUUID: main.uuid, displayName: main.name, topLeftOffset: .init(x: -300, y: -300), size: .init(width: 20_000, height: 15_000),
                                       visibleFrameSizeAtSave: main.visibleFrame.size), signature: signature),
            ]
            var session = SessionState(windows: states, cleanExit: true)
            session.windows.append(window(PlacementRecord(displayUUID: main.uuid, displayName: main.name, topLeftOffset: .init(x: 10, y: 10), size: size,
                                                          visibleFrameSizeAtSave: main.visibleFrame.size), signature: signature))
            // The last window's record is corrupted on disk (a zero width).
            var json = try #require(try JSONSerialization.jsonObject(with: session.encoded()) as? [String: Any])
            var windows = try #require(json["windows"] as? [[String: Any]])
            let corrupted = try JSONSerialization.data(withJSONObject: windows[4])
            let text = try #require(String(data: corrupted, encoding: .utf8)).replacingOccurrences(of: "\"width\":900", with: "\"width\":0")
            windows[4] = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            json["windows"] = windows
            let stores = directory.url.appending(component: "Stores", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: stores, withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: json).write(to: stores.appending(component: "session.json"))

            var configuration = AppConfiguration.testing(root: directory.url, home: home, pasteboard: TestPasteboard().pasteboard,
                                                         accessibility: AccessibilityEnvironmentFactory.fixed(), menuPopper: RecordingMenuPopper())
            configuration.screens = screens
            let environment = await AppEnvironment.make(configuration)
            environment.windowFactory.activateApplication = {}
            defer {
                let open = environment.windowFactory.assemblies.values.compactMap(\.window)
                environment.tearDown()
                for window in open { window.close() }
            }
            _ = await environment.app.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1")
            #expect(environment.app.windows.count == 5, "every window comes back")
            for assembly in environment.windowFactory.assemblies.values {
                let frame = try #require(assembly.window).frame
                #expect(WindowPlacer.satisfiesInvariant(Self.rect(frame), screens: screens.screens, minSize: Self.minSize), "\(frame) is reachable")
            }
            let zoomed = environment.windowFactory.assemblies.values.compactMap(\.window).filter(\.isZoomed)
            #expect(zoomed.count == 1, "the 5K window is zoomed on this display")
        }

        /// TABS-G2 fixtures beyond an external display: mirrored displays (two displays share one
        /// frame) and a Sidecar iPad that disappears and comes back. Every window stays reachable;
        /// a window of the removed iPad is displaced onto the laptop and returns with it.
        @Test func mirroredDisplaysAndARemovedSidecarKeepWindowsReachable() async throws {
            let laptopFrame = NSRect(x: 0, y: 0, width: 1512, height: 982)
            let screens = FixedScreens(displays: [(uuid: "laptop", frame: laptopFrame), (uuid: "mirror", frame: laptopFrame),
                                                  (uuid: "sidecar", frame: NSRect(x: 1512, y: 0, width: 1366, height: 1024))])
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let onLaptop = try #require(try fixture.assembly(of: try await fixture.openWindow(at: fixture.home)).window)
            let onSidecar = try #require(try fixture.assembly(of: try await fixture.openWindow(at: fixture.home)).window)
            let laptopWindowFrame = NSRect(x: 100, y: 120, width: 900, height: 600)
            let sidecarWindowFrame = NSRect(x: 1700, y: 200, width: 1000, height: 700)
            onLaptop.setFrame(laptopWindowFrame, display: false)
            onSidecar.setFrame(sidecarWindowFrame, display: false)
            let scheduler = ManualScheduler()
            let coordinator = WindowPlacementCoordinator(windows: { [onLaptop, onSidecar] }, screens: screens, session: fixture.app.stores.session,
                                                         scheduler: scheduler, settings: { fixture.app.settings })
            coordinator.rememberDisplays()
            // Mirroring ends: the mirror disappears, nothing moves.
            screens.screens.removeAll { $0.uuid == "mirror" }
            WindowPlacementE2ETests.reconfigure(coordinator, scheduler)
            #expect(WindowPlacementCoordinator.isUnchanged(onLaptop.frame, laptopWindowFrame), "the laptop window stays: \(onLaptop.frame)")
            #expect(WindowPlacementCoordinator.isUnchanged(onSidecar.frame, sidecarWindowFrame), "the iPad window stays: \(onSidecar.frame)")
            #expect(coordinator.displacements.isEmpty)
            // The iPad goes away: its window comes onto the laptop, displaced from the iPad.
            let sidecar = try #require(screens.screens.last)
            screens.screens.removeLast()
            WindowPlacementE2ETests.reconfigure(coordinator, scheduler)
            for window in [onLaptop, onSidecar] {
                #expect(WindowPlacer.satisfiesInvariant(Self.rect(window.frame), screens: screens.screens, minSize: Self.minSize), "\(window.frame) is reachable")
            }
            #expect(coordinator.displacements.values.map(\.displayUUID) == ["sidecar"])
            // The iPad comes back: the window returns to it.
            screens.screens.append(sidecar)
            WindowPlacementE2ETests.reconfigure(coordinator, scheduler)
            #expect(WindowPlacementCoordinator.isUnchanged(onSidecar.frame, sidecarWindowFrame), "back on the iPad: \(onSidecar.frame)")
            #expect(coordinator.displacements.isEmpty)
        }

        // MARK: TABS-G3

        /// A laptop alone and docked with an external display.
        static let laptop = (uuid: "laptop", frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        static let external = (uuid: "external", frame: NSRect(x: 1440, y: 0, width: 1920, height: 1080))

        @Test func undockingAndDockingRestoreTheFramesOfEachArrangement() async throws {
            let screens = FixedScreens(displays: [Self.laptop, Self.external])
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let windowModel = try await fixture.openWindow(at: fixture.home)
            let window = try #require(try fixture.assembly(of: windowModel).window)
            let docked = ConfigSignature(screens: screens.screens)
            let laptopOnly = ConfigSignature(screens: FixedScreens(displays: [Self.laptop]).screens)
            let laptopScreen = try #require(screens.screens.first)
            let externalScreen = try #require(screens.screens.last)
            let laptopFrame = WindowPlacer.Rect(x: 120, y: 140, width: 900, height: 600)
            let dockedFrame = WindowPlacer.Rect(x: 1700, y: 200, width: 1200, height: 700)
            var memory = WindowState.PlacementMemory()
            memory.store(PlacementRecord(frame: laptopFrame, on: laptopScreen), for: laptopOnly, date: Date(timeIntervalSinceReferenceDate: 1))
            memory.store(PlacementRecord(frame: dockedFrame, on: externalScreen), for: docked, date: Date(timeIntervalSinceReferenceDate: 2))
            window.setFrame(dockedFrame.appKitRect, display: false)
            let scheduler = ManualScheduler()
            let coordinator = WindowPlacementCoordinator(windows: { [window] }, screens: screens, session: fixture.app.stores.session, scheduler: scheduler,
                                                         settings: { fixture.app.settings }, placementMemory: { [memory] _ in memory })
            coordinator.rememberDisplays()
            // Undock: the laptop frame of the laptop arrangement, not a clamped copy of the docked one.
            let removed = screens.screens.removeLast()
            WindowPlacementE2ETests.reconfigure(coordinator, scheduler)
            #expect(WindowPlacementCoordinator.isUnchanged(window.frame, laptopFrame.appKitRect), "undocked: \(window.frame)")
            #expect(coordinator.displacements.isEmpty)
            // Dock again: the docked frame.
            screens.screens.append(removed)
            WindowPlacementE2ETests.reconfigure(coordinator, scheduler)
            #expect(WindowPlacementCoordinator.isUnchanged(window.frame, dockedFrame.appKitRect), "docked: \(window.frame)")
            // With per-arrangement memory off the displacement rules apply instead.
            try await fixture.set(AppSettings.Keys.generalWindowsRememberPositionsPerDisplayArrangement, false)
            screens.screens.removeLast()
            WindowPlacementE2ETests.reconfigure(coordinator, scheduler)
            #expect(!WindowPlacementCoordinator.isUnchanged(window.frame, laptopFrame.appKitRect))
            #expect(WindowPlacer.satisfiesInvariant(Self.rect(window.frame), screens: screens.screens, minSize: Self.minSize))
        }

        // MARK: TABS-G4

        /// TABS-G4: every reconfiguration — also one that moves and resizes no window — first
        /// tells each browser window (its tab tear-out ends at the last valid position and frozen
        /// tab widths are released; ExplorerChromeUI tests what the window does), before any
        /// window is placed.
        @Test func everyReconfigurationTellsEachWindowBeforeItIsPlaced() async throws {
            let screens = FixedScreens(displays: [Self.laptop, Self.external])
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let staying = try #require(try fixture.assembly(of: try await fixture.openWindow(at: fixture.home)).window)
            let moving = try #require(try fixture.assembly(of: try await fixture.openWindow(at: fixture.home)).window)
            let stayingFrame = NSRect(x: 100, y: 120, width: 900, height: 600)
            let movingFrame = NSRect(x: 1700, y: 200, width: 1000, height: 600)
            staying.setFrame(stayingFrame, display: false)
            moving.setFrame(movingFrame, display: false)
            var told: [(window: ObjectIdentifier, frame: NSRect)] = []
            let scheduler = ManualScheduler()
            let coordinator = WindowPlacementCoordinator(windows: { [staying, moving] }, screens: screens, session: fixture.app.stores.session,
                                                         scheduler: scheduler, settings: { fixture.app.settings },
                                                         displayChanged: { told.append((ObjectIdentifier($0), $0.frame)) })
            coordinator.rememberDisplays()
            // The external display changes its resolution only: no window moves, both are told.
            var external = try #require(screens.screens.last)
            external.frame = WindowPlacer.Rect(x: 1440, y: 0, width: 2560, height: 1440)
            external.visibleFrame = external.frame
            screens.screens[1] = external
            WindowPlacementE2ETests.reconfigure(coordinator, scheduler)
            #expect(Set(told.map(\.window)) == [ObjectIdentifier(staying), ObjectIdentifier(moving)], "each window is told once per pass")
            #expect(told.count == 2)
            #expect(WindowPlacementCoordinator.isUnchanged(moving.frame, movingFrame) && WindowPlacementCoordinator.isUnchanged(staying.frame, stayingFrame))
            // The external display goes away: the window on it is told before it is moved.
            told.removeAll()
            screens.screens.removeLast()
            WindowPlacementE2ETests.reconfigure(coordinator, scheduler)
            let toldMoving = try #require(told.first { $0.window == ObjectIdentifier(moving) })
            #expect(WindowPlacementCoordinator.isUnchanged(toldMoving.frame, movingFrame), "told while it was still on the removed display")
            #expect(!WindowPlacementCoordinator.isUnchanged(moving.frame, movingFrame), "then moved onto the laptop")
        }

        /// TABS-G8: with "Displays have separate Spaces" off, a window whose title bar lies across
        /// two displays counts both parts and stays; with it on (the macOS default) neither part
        /// alone is enough and the window is moved onto one display.
        @Test func displaysSharingOneSpaceCountTheTitleBarAcrossThem() async throws {
            let left = (uuid: "left", frame: NSRect(x: 0, y: 0, width: 1000, height: 900))
            let right = (uuid: "right", frame: NSRect(x: 1000, y: 0, width: 600, height: 900))
            let screens = FixedScreens(displays: [left, right])
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            // A plain window that is never shown: the coordinator's decision alone (a browser
            // window constrains every frame it is given to the screens itself).
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: Self.minSize.width, height: Self.minSize.height)
            // 600 pt of the title bar on each display; a 2 700 pt window needs 900 pt.
            let straddling = NSRect(x: 400, y: 100, width: 2700, height: 600)
            window.setFrame(straddling, display: false)
            for separateSpaces in [false, true] {
                window.setFrame(straddling, display: false)
                let scheduler = ManualScheduler()
                let coordinator = WindowPlacementCoordinator(windows: { [window] }, screens: screens, session: fixture.app.stores.session,
                                                             scheduler: scheduler, settings: { fixture.app.settings },
                                                             screensHaveSeparateSpaces: { separateSpaces })
                coordinator.rememberDisplays()
                WindowPlacementE2ETests.reconfigure(coordinator, scheduler)
                let moved = !WindowPlacementCoordinator.isUnchanged(window.frame, straddling)
                #expect(moved == separateSpaces, "separate Spaces \(separateSpaces): \(window.frame)")
                #expect(WindowPlacer.satisfiesInvariant(Self.rect(window.frame), screens: screens.screens, minSize: Self.minSize,
                                                         screensHaveSeparateSpaces: separateSpaces))
            }
        }

        @Test func systemTriggersRunOnePassAndWakeRechecksTheInvariant() async throws {
            let screens = FixedScreens(displays: [Self.laptop, Self.external])
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let windowModel = try await fixture.openWindow(at: fixture.home)
            let window = try #require(try fixture.assembly(of: windowModel).window)
            window.setFrame(NSRect(x: 1700, y: 200, width: 800, height: 500), display: false)
            let scheduler = ManualScheduler()
            let source = InjectedDisplayChanges()
            let coordinator = WindowPlacementCoordinator(windows: { [window] }, screens: screens, session: fixture.app.stores.session, scheduler: scheduler,
                                                         settings: { fixture.app.settings }, changeSource: source)
            coordinator.start()
            defer { coordinator.stop() }
            // A docking burst: begin, reconfigured, screen parameters → one pass after the burst.
            source.send(.reconfigurationBegan)
            let removed = screens.screens.removeLast()
            source.send(.reconfigured)
            source.send(.screenParameters)
            try await eventuallyOnMain(timeout: .seconds(5), "the triggers arrive") { coordinator.receivedTriggers.count == 3 }
            scheduler.advance(by: WindowPlacementCoordinator.settleDelay + 0.1)
            #expect(coordinator.handledCount == 1, "one pass for the burst")
            #expect(WindowPlacer.satisfiesInvariant(Self.rect(window.frame), screens: screens.screens, minSize: Self.minSize))
            #expect(coordinator.displacements.values.map(\.displayUUID) == ["external"], "the begin event captured the display")
            // Wake without an arrangement change: no pass, but an unreachable window is moved back.
            window.setFrame(NSRect(x: 5000, y: 3000, width: 800, height: 500), display: false)
            source.send(.wake)
            try await eventuallyOnMain(timeout: .seconds(5), "the wake check ran") {
                WindowPlacer.satisfiesInvariant(Self.rect(window.frame), screens: screens.screens, minSize: Self.minSize)
            }
            #expect(coordinator.handledCount == 1)
            // Activation after the display came back: a pass (the window returns).
            screens.screens.append(removed)
            source.send(.appActivated)
            try await eventuallyOnMain(timeout: .seconds(5), "the activation arrives") { coordinator.receivedTriggers.last == .appActivated }
            scheduler.advance(by: WindowPlacementCoordinator.settleDelay + 0.1)
            #expect(coordinator.handledCount == 2)
        }

        /// A zoomed window follows its display's new visible frame (the Dock grew).
        @Test func aZoomedWindowIsReZoomed() async throws {
            let screen = try #require(NSScreen.main ?? NSScreen.screens.first)
            let screens = FixedScreens(frame: screen.visibleFrame.integral)
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let windowModel = try await fixture.openWindow(at: fixture.home)
            let window = try #require(try fixture.assembly(of: windowModel).window)
            window.zoom(nil)
            try await eventuallyOnMain(timeout: .seconds(5), "zoomed") { window.isZoomed }
            let scheduler = ManualScheduler()
            let coordinator = WindowPlacementCoordinator(windows: { [window] }, screens: screens, session: fixture.app.stores.session, scheduler: scheduler,
                                                         settings: { fixture.app.settings })
            coordinator.rememberDisplays()
            let old = try #require(screens.screens.first)
            var smaller = old
            smaller.visibleFrame = WindowPlacer.Rect(x: old.visibleFrame.minX, y: old.visibleFrame.minY + 60, width: old.visibleFrame.width,
                                                     height: old.visibleFrame.height - 60)
            screens.screens = [smaller]
            WindowPlacementE2ETests.reconfigure(coordinator, scheduler)
            #expect(WindowPlacementCoordinator.isUnchanged(window.frame, smaller.visibleFrame.appKitRect), "re-zoomed to \(window.frame)")
        }

        // MARK: TABS-G7

        /// De-miniaturizing or leaving full screen re-checks a window whose display went away
        /// meanwhile: it comes back on a remaining display.
        @Test func deminiaturizingOrLeavingFullScreenMovesAWindowOnScreen() async throws {
            let screens = FixedScreens(displays: [Self.laptop, Self.external])
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let windowModel = try await fixture.openWindow(at: fixture.home)
            let window = try #require(try fixture.assembly(of: windowModel).window)
            let scheduler = ManualScheduler()
            let coordinator = WindowPlacementCoordinator(windows: { [window] }, screens: screens, session: fixture.app.stores.session, scheduler: scheduler,
                                                         settings: { fixture.app.settings }, changeSource: InjectedDisplayChanges())
            coordinator.start()
            defer { coordinator.stop() }
            var removed = screens.screens[1]
            for (index, name) in [NSWindow.didDeminiaturizeNotification, NSWindow.didExitFullScreenNotification].enumerated() {
                // The window still has the frame it had on the display that went away meanwhile
                // (set while the display was there: the window constrains frames to the screens).
                if screens.screens.count == 1 { screens.screens.append(removed) }
                window.setFrame(NSRect(x: 1700, y: 200, width: 800, height: 500), display: false)
                removed = screens.screens.removeLast()
                #expect(!WindowPlacer.satisfiesInvariant(Self.rect(window.frame), screens: screens.screens, minSize: Self.minSize))
                NotificationCenter.default.post(name: name, object: window)
                #expect(coordinator.recheckedCount == index + 1, "\(name.rawValue) re-checks the window")
                #expect(WindowPlacer.satisfiesInvariant(Self.rect(window.frame), screens: screens.screens, minSize: Self.minSize))
            }
            // A reachable window is left alone.
            screens.screens.append(removed)
            let reachable = NSRect(x: 100, y: 100, width: 800, height: 500)
            window.setFrame(reachable, display: false)
            NotificationCenter.default.post(name: NSWindow.didDeminiaturizeNotification, object: window)
            #expect(coordinator.recheckedCount == 2)
            #expect(WindowPlacementCoordinator.isUnchanged(window.frame, reachable))
        }

        // MARK: TABS-G8

        @Test func restorationRequestsWaitForTheSessionAndGetItsWindows() throws {
            let broker = WindowRestorationBroker()
            broker.managesApplicationRestoration = false
            let id = UUID()
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.identifier = AppKitApplicationActions.windowIdentifier(for: id)
            var answers: [(NSWindow?, Bool)] = []
            broker.request(AppKitApplicationActions.windowIdentifier(for: id)) { restored, error in answers.append((restored, error != nil)) }
            broker.request(AppKitApplicationActions.windowIdentifier(for: UUID())) { restored, error in answers.append((restored, error != nil)) }
            #expect(answers.isEmpty, "AppKit waits until the session is restored")
            #expect(broker.pendingCount == 2)
            broker.sessionRestored { [window] }
            #expect(answers.count == 2)
            #expect(answers.first?.0 === window && answers.first?.1 == false, "the restored window goes back to its Space")
            #expect(answers.last?.0 == nil && answers.last?.1 == true, "a window that was not restored is not created")
            broker.request(AppKitApplicationActions.windowIdentifier(for: id)) { restored, _ in answers.append((restored, false)) }
            #expect(answers.last?.0 === window, "later requests are answered at once")
        }

        @Test func onlyTheRunningAppMakesWindowsRestorable() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            #expect(!fixture.environment.windowFactory.makesWindowsRestorable, "test hosts never write AppKit's saved state")
            let window = try #require(try fixture.assembly(of: try await fixture.openWindow(at: fixture.home)).window)
            #expect(window.restorationClass == nil)
            #expect(window.identifier?.rawValue.hasPrefix("de.macexplorer.browserWindow.") == true, "the identifier AppKit restores by")
        }
    }
}
