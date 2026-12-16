import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// New-window placement, frame memory and display changes on an injected display
    /// arrangement (TAB-053, TABS-G2, TABS-G4 … TABS-G6).
    @Suite(.timeLimit(.minutes(2))) struct WindowPlacementE2ETests {
        /// One display with the main screen's visible frame, so the windows stay on a real screen.
        static func mainScreen() throws -> FixedScreens {
            let screen = try #require(NSScreen.main ?? NSScreen.screens.first)
            return FixedScreens(frame: screen.visibleFrame.integral)
        }

        static func frame(of window: WindowModel, in fixture: AppTestFixture) throws -> NSRect {
            try #require(try fixture.assembly(of: window).window).frame
        }

        /// The chrome's minimum window size.
        static let minSize = WindowPlacer.Size(width: 560, height: 360)

        static func rect(_ frame: NSRect) -> WindowPlacer.Rect {
            WindowPlacer.Rect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
        }

        @Test func theFirstWindowIsCenteredAtTheDefaultSize() async throws {
            let screens = try Self.mainScreen()
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            let screen = try #require(screens.screens.first)
            let expected = WindowPlacer.centered(size: WindowPlacer.defaultSize, on: screen, minSize: Self.minSize)
            let frame = try Self.frame(of: window, in: fixture)
            #expect(abs(frame.width - expected.width) <= 1 && abs(frame.height - expected.height) <= 1)
            #expect(abs(frame.midX - expected.midX) <= 1 && abs(frame.midY - expected.midY) <= 1)
            #expect(WindowPlacer.satisfiesInvariant(Self.rect(frame), screens: screens.screens, minSize: Self.minSize))
        }

        @Test func aSecondWindowIsCascadedFromTheFirst() async throws {
            let screens = try Self.mainScreen()
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let first = try await fixture.openWindow(at: fixture.home)
            let second = try await fixture.openWindow(at: fixture.home)
            let a = try Self.frame(of: first, in: fixture)
            let b = try Self.frame(of: second, in: fixture)
            // Frames come back from AppKit in backing-aligned floating point: compare within 0.5 pt.
            #expect(abs(b.width - a.width) < 0.5 && abs(b.height - a.height) < 0.5)
            #expect(abs(b.minX - a.minX - WindowPlacer.cascadeOffset) < 0.5)
            #expect(abs(a.maxY - b.maxY - WindowPlacer.cascadeOffset) < 0.5)
        }

        @Test func theNextWindowOpensAtTheFrameOfTheLastClosedOne() async throws {
            let screens = try Self.mainScreen()
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let first = try await fixture.openWindow(at: fixture.home)
            let nsWindow = try #require(try fixture.assembly(of: first).window)
            let visible = try #require(screens.screens.first).visibleFrame
            let chosen = NSRect(x: visible.minX + 60, y: visible.minY + 40, width: 900, height: 600)
            nsWindow.setFrame(chosen, display: false)
            nsWindow.performClose(nil)
            try await eventuallyOnMain(timeout: .seconds(5), "the window closes") { fixture.app.windows.isEmpty }
            let second = try await fixture.openWindow(at: fixture.home)
            #expect(try Self.frame(of: second, in: fixture) == chosen)
        }

        // MARK: Display removal and reconnection (TABS-G4 … TABS-G6)

        /// A laptop display and an external display to its right.
        static func laptopAndExternal() -> FixedScreens {
            FixedScreens(displays: [(uuid: "laptop", frame: NSRect(x: 0, y: 0, width: 1440, height: 900)),
                                    (uuid: "external", frame: NSRect(x: 1440, y: 0, width: 1920, height: 1080))])
        }

        /// A window on the external display and a coordinator over it.
        static func windowOnTheExternalDisplay(_ fixture: AppTestFixture, screens: FixedScreens) async throws
            -> (window: NSWindow, frame: NSRect, coordinator: WindowPlacementCoordinator, scheduler: ManualScheduler) {
            let window = try await fixture.openWindow(at: fixture.home)
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            let frame = NSRect(x: 1600, y: 200, width: 800, height: 500)
            nsWindow.setFrame(frame, display: false)
            let scheduler = ManualScheduler()
            let coordinator = WindowPlacementCoordinator(windows: { [nsWindow] }, screens: screens, session: fixture.app.stores.session,
                                                         scheduler: scheduler, settings: { fixture.app.settings })
            coordinator.rememberDisplays()
            return (nsWindow, frame, coordinator, scheduler)
        }

        static func reconfigure(_ coordinator: WindowPlacementCoordinator, _ scheduler: ManualScheduler) {
            for _ in 0..<3 { coordinator.screenParametersChanged() }
            scheduler.advance(by: WindowPlacementCoordinator.settleDelay + 0.1)
        }

        @Test func aWindowOfARemovedDisplayMovesOverAndComesBack() async throws {
            let screens = Self.laptopAndExternal()
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let (window, former, coordinator, scheduler) = try await Self.windowOnTheExternalDisplay(fixture, screens: screens)
            let external = screens.screens.removeLast()
            Self.reconfigure(coordinator, scheduler)
            #expect(coordinator.handledCount == 1, "a burst is handled once")
            #expect(WindowPlacer.satisfiesInvariant(Self.rect(window.frame), screens: screens.screens, minSize: Self.minSize), "the window is reachable on the laptop")
            #expect(coordinator.displacements.values.map(\.displayUUID) == ["external"])
            #expect(!window.isMiniaturized, "minimizing on disconnect is off by default")
            screens.screens.append(external)
            Self.reconfigure(coordinator, scheduler)
            #expect(WindowPlacementCoordinator.isUnchanged(window.frame, former), "the untouched window returns to its former frame")
            #expect(coordinator.displacements.isEmpty)
        }

        @Test func aDisplacedWindowTheUserMovedStaysWhereItIs() async throws {
            let screens = Self.laptopAndExternal()
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let (window, _, coordinator, scheduler) = try await Self.windowOnTheExternalDisplay(fixture, screens: screens)
            let external = screens.screens.removeLast()
            Self.reconfigure(coordinator, scheduler)
            let moved = NSRect(x: 100, y: 120, width: 700, height: 450)
            window.setFrame(moved, display: false)
            coordinator.windowMoved(window)
            screens.screens.append(external)
            Self.reconfigure(coordinator, scheduler)
            #expect(WindowPlacementCoordinator.isUnchanged(window.frame, moved))
            #expect(coordinator.displacements.isEmpty)
        }

        @Test func movingBackCanBeTurnedOff() async throws {
            let screens = Self.laptopAndExternal()
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.generalWindowsMoveBackOnReconnect, false)
            let (window, former, coordinator, scheduler) = try await Self.windowOnTheExternalDisplay(fixture, screens: screens)
            let external = screens.screens.removeLast()
            Self.reconfigure(coordinator, scheduler)
            let placed = window.frame
            screens.screens.append(external)
            Self.reconfigure(coordinator, scheduler)
            #expect(WindowPlacementCoordinator.isUnchanged(window.frame, placed))
            #expect(!WindowPlacementCoordinator.isUnchanged(window.frame, former))
        }

        @Test func windowsOfARemovedDisplayCanBeMinimized() async throws {
            let screens = Self.laptopAndExternal()
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.generalWindowsMinimizeOnDisconnect, true)
            let (window, former, coordinator, scheduler) = try await Self.windowOnTheExternalDisplay(fixture, screens: screens)
            let external = screens.screens.removeLast()
            Self.reconfigure(coordinator, scheduler)
            try await eventuallyOnMain(timeout: .seconds(5), "the window is minimized") { window.isMiniaturized }
            #expect(WindowPlacer.satisfiesInvariant(Self.rect(window.frame), screens: screens.screens, minSize: Self.minSize),
                    "de-minimizing would show it on the laptop")
            screens.screens.append(external)
            Self.reconfigure(coordinator, scheduler)
            try await eventuallyOnMain(timeout: .seconds(5), "the window comes back") { !window.isMiniaturized }
            #expect(WindowPlacementCoordinator.isUnchanged(window.frame, former))
        }

        @Test func movesOffARemovedDisplayAreNotTakenAsUserMoves() async throws {
            let screens = Self.laptopAndExternal()
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            let (window, former, coordinator, scheduler) = try await Self.windowOnTheExternalDisplay(fixture, screens: screens)
            let external = screens.screens.removeLast()
            // The window server migrates the window before MacExplorer handles the change.
            window.setFrame(NSRect(x: 600, y: 200, width: 800, height: 500), display: false)
            coordinator.windowMoved(window)
            Self.reconfigure(coordinator, scheduler)
            #expect(coordinator.displacements.values.map(\.displayUUID) == ["external"], "the migrated window still counts as displaced")
            screens.screens.append(external)
            Self.reconfigure(coordinator, scheduler)
            #expect(WindowPlacementCoordinator.isUnchanged(window.frame, former))
        }
    }
}
