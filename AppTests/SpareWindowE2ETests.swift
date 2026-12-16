import AppKit
import Carbon.HIToolbox
import ExplorerBrowserUI
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import MacExplorer

extension AppE2E {
    /// The prewarmed spare window (VIEWS-G220, VIEWS-G221) in the real app: it is prepared
    /// unseen after the idle time, ⌘N, a Dock click without windows and the global shortcut show
    /// it with its start location already listed and drawn, it stays current while hidden, it is
    /// invisible to the Window and Dock menus, AppleScript, the session and the "no windows left"
    /// logic, and turning preloading off, memory pressure and a wake release or hold it back.
    ///
    /// The delays are shortened (idle 0.2 s, after wake 1 s); the controller's idle probe always
    /// answers "idle", because the hosted test app receives no user events.
    @Suite(.timeLimit(.minutes(2))) struct SpareWindowE2ETests {
        /// A fixture whose new windows open at the start location, Documents (with two files).
        static func makeFixture() async throws -> AppTestFixture {
            let fixture = try await AppTestFixture.make()
            try fixture.file("Documents/alpha.txt")
            try fixture.file("Documents/beta.txt")
            try await fixture.set(AppSettings.Keys.generalStartLocation, .documents)
            try await fixture.set(AppSettings.Keys.generalNewWindowOpens, .startLocation)
            let spares = fixture.environment.spareWindows
            spares.timing = SpareWindowController.Timing(idle: .milliseconds(200), hiddenLaunch: .milliseconds(200), afterWake: .seconds(1))
            spares.isIdle = { _ in true }
            spares.workspaceCenter = NotificationCenter()
            return fixture
        }

        /// The Documents folder of a fixture.
        static func documents(_ fixture: AppTestFixture) -> URL {
            fixture.home.appending(component: "Documents", directoryHint: .isDirectory)
        }

        /// Waits until a spare (other than `previous`) is ready and its folder listed.
        @discardableResult
        static func waitForSpare(_ fixture: AppTestFixture, other previous: WindowModel? = nil) async throws -> WindowAssembly {
            try await waitForSpare(fixture, otherThan: previous?.id)
        }

        /// Waits until a spare whose window model is not `previousID` is ready and listed.
        @discardableResult
        static func waitForSpare(_ fixture: AppTestFixture, otherThan previousID: UUID?) async throws -> WindowAssembly {
            let spares = fixture.environment.spareWindows
            try await eventuallyOnMain(timeout: .seconds(10), "a spare window is prepared") {
                guard let spare = spares.spare else { return false }
                return spare.windowModel.id != previousID
            }
            let spare = try #require(spares.spare)
            try await fixture.waitUntilLoaded(spare.windowModel.activeTab)
            return spare
        }

        /// A destroyed spare's tab is closed, its browser view is released and its folder model
        /// goes (no other window shows the folder).
        static func expectReleased(_ tab: TabModel, at location: Location, _ fixture: AppTestFixture) async throws {
            #expect(tab.closeReason == .system, "the spare’s tab is closed")
            let cache = fixture.environment.browserEnvironment.viewCache
            try await eventuallyOnMain(timeout: .seconds(5), "the spare's browser view is released") { !cache.liveTabIDs.contains(tab.id) }
            try await eventuallyOnMain(timeout: .seconds(10), "the spare's folder model is released") {
                fixture.app.directoryModels.existingModel(for: location) == nil
            }
        }

        /// The browser view of a window's active tab and whether it is laid out in that window.
        static func isDrawn(_ assembly: WindowAssembly) -> Bool {
            guard let browser = assembly.windowModel.activeTab?.browserView as? BrowserViewController, let window = assembly.window else { return false }
            return browser.view.window === window && browser.view.frame.width > 0 && browser.view.frame.height > 0 && !browser.view.needsLayout
        }

        // MARK: VIEWS-G221 · Triggers

        /// ⌘N shows the prepared spare (its start location already listed and drawn, never on
        /// screen with alpha 0 before), the window-open measurement counts as a spare hit, and a
        /// new spare is ready after the idle time.
        @Test(.tags(.performance)) func commandNShowsTheReadySpareAndANewOneFollows() async throws {
            let fixture = try await Self.makeFixture()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let (window, _) = try await fixture.openKeyWindow(at: fixture.home)
            let spares = fixture.environment.spareWindows
            spares.start(firstDelay: .milliseconds(100))
            let spare = try await Self.waitForSpare(fixture)
            let model = spare.windowModel
            let nsWindow = try #require(spare.window)
            #expect(!nsWindow.isVisible, "the spare waits off screen")
            #expect(nsWindow.alphaValue == 1, "never an on-screen window with alpha 0")
            #expect(!nsWindow.isRestorable)
            #expect(fixture.app.windows.map(\.id) == [window.id], "the spare is no window of the app")
            #expect(model.activeTab?.listedNames == ["alpha.txt", "beta.txt"], "the start location is listed")
            try await eventuallyOnMain(timeout: .seconds(5), "the start page is drawn while hidden") { Self.isDrawn(spare) }
            var measurements: [LaunchInstrumentation.Measurement] = []
            LaunchInstrumentation.onMeasurement = { measurements.append($0) }
            defer { LaunchInstrumentation.onMeasurement = nil }

            try await fixture.press("n", keyCode: KeyCode.n, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌘N shows a window") { fixture.app.windows.count == 2 }
            #expect(fixture.app.windows.first === model, "the new window is the prepared spare")
            #expect(nsWindow.isVisible)
            #expect(!nsWindow.isExcludedFromWindowsMenu && nsWindow.isRestorable)
            #expect(fixture.environment.windowFactory.assembly(for: model.id) === spare)
            #expect(Self.isDrawn(spare), "its start page was drawn before it was shown")
            #expect(model.activeTab?.location.folderURL?.lastPathComponent == "Documents")
            #expect(spares.shownCount == 1)
            try await eventuallyOnMain(timeout: .seconds(5), "the window open is measured as a spare hit") {
                measurements.contains { $0.interval == .windowOpen && $0.budget == LaunchInstrumentation.Budget.windowOpenWithSpare }
            }
            // VIEWS-G222, VIEWS-G286: a new window with a spare within 150 ms.
            let hit = try #require(measurements.last { $0.interval == .windowOpen })
            expectWithinBudget(hit.milliseconds, budget: PerformanceBudget.allowed(LaunchInstrumentation.Budget.windowOpenWithSpare),
                               hardLimit: PerformanceBudget.allowed(3_000), "WindowOpen with a spare (⌘N)")
            // A new spare after the idle time.
            try await Self.waitForSpare(fixture, other: model)
            #expect(spares.preparedCount == 2)
            #expect(fixture.app.windows.count == 2)
        }

        /// A Dock click without windows and the global shortcut each show the ready spare.
        @Test func aDockClickAndTheGlobalShortcutShowTheSpare() async throws {
            let fixture = try await Self.makeFixture()
            defer { fixture.tearDown() }
            try fixture.adoptInDelegate()
            let delegate = try #require(NSApp.delegate as? AppDelegate)
            let spares = fixture.environment.spareWindows
            spares.start(firstDelay: .milliseconds(100))
            let first = try await Self.waitForSpare(fixture)
            #expect(fixture.app.windows.isEmpty)

            // A Dock click while no window is open.
            #expect(delegate.handleReopen(hasVisibleWindows: false) == false)
            try await eventuallyOnMain(timeout: .seconds(5), "the Dock click shows a window") { fixture.app.windows.count == 1 }
            #expect(fixture.app.windows.first === first.windowModel, "the Dock click showed the spare")
            #expect(first.window?.isVisible == true)

            // The global shortcut (⌥⌘E) once the next spare is ready.
            let second = try await Self.waitForSpare(fixture, other: first.windowModel)
            fixture.app.closeWindow(first.windowModel)
            let registrar = RecordingHotKeyRegistrar()
            let hotKeys = GlobalHotKeyController(app: fixture.app, registrar: registrar)
            hotKeys.start()
            defer { hotKeys.stop() }
            registrar.press(GlobalHotKeyController.Purpose.openWindow.rawValue)
            try await eventuallyOnMain(timeout: .seconds(5), "the global shortcut shows a window") { fixture.app.windows.count == 1 }
            #expect(fixture.app.windows.first === second.windowModel, "the global shortcut showed the spare")
            #expect(spares.shownCount == 2)
        }

        /// A request for another location navigates the shown spare there (its content streams
        /// in); Back does not lead to the prepared location.
        @Test func aSpareShownForAnotherFolderGoesThere() async throws {
            let fixture = try await Self.makeFixture()
            defer { fixture.tearDown() }
            let music = try fixture.folder("Music")
            try fixture.file("Music/song.m4a")
            let spares = fixture.environment.spareWindows
            spares.start(firstDelay: .milliseconds(100))
            let spare = try await Self.waitForSpare(fixture)
            let window = await spares.openWindow(at: .appFolder(music), origin: .user)
            #expect(window === spare.windowModel)
            let tab = try #require(window.activeTab)
            try await eventuallyOnMain(timeout: .seconds(5), "the spare goes to Music") { tab.location.folderURL?.lastPathComponent == "Music" }
            try await fixture.waitUntilLoaded(tab)
            try await eventuallyOnMain(timeout: .seconds(5), "Music is listed") { tab.listedNames == ["song.m4a"] }
            #expect(tab.history.back.isEmpty, "Back does not lead to the prepared location")
        }

        /// TABS-G8: the shown spare takes the new-window placement exactly as a window built
        /// without it. A recorded placement that straddles two displays (600 pt of a 2 700 pt
        /// title bar on each; a third, 900 pt, must be on screen) is kept while the displays
        /// share one Space ("Displays have separate Spaces" off) and fitted onto the display it
        /// was recorded on while each display has its own Space.
        @Test(arguments: [false, true]) func theSpareTakesTheNewWindowPlacementOfTheSpacesSetting(separateSpaces: Bool) async throws {
            let left = (uuid: "left", frame: NSRect(x: 0, y: 0, width: 1000, height: 900))
            let right = (uuid: "right", frame: NSRect(x: 1000, y: 0, width: 600, height: 900))
            let screens = FixedScreens(displays: [left, right])
            screens.screensHaveSeparateSpaces = separateSpaces
            let fixture = try await AppTestFixture.make { $0.screens = screens }
            defer { fixture.tearDown() }
            try fixture.file("Documents/alpha.txt")
            try await fixture.set(AppSettings.Keys.generalStartLocation, .documents)
            try await fixture.set(AppSettings.Keys.generalNewWindowOpens, .startLocation)
            let spares = fixture.environment.spareWindows
            spares.timing = SpareWindowController.Timing(idle: .milliseconds(200), hiddenLaunch: .milliseconds(200), afterWake: .seconds(1))
            spares.isIdle = { _ in true }
            spares.workspaceCenter = NotificationCenter()

            let straddling = NSRect(x: 400, y: 100, width: 2700, height: 600)
            let signature = ConfigSignature(screens: screens.screens)
            let minSize = WindowPlacer.Size(width: SpareWindowController.minimumSize.width, height: SpareWindowController.minimumSize.height)
            #expect(WindowPlacer.satisfiesInvariant(WindowPlacer.Rect(appKit: straddling), screens: screens.screens, minSize: minSize,
                                                     screensHaveSeparateSpaces: false), "the title bar is on screen across both displays")
            #expect(!WindowPlacer.satisfiesInvariant(WindowPlacer.Rect(appKit: straddling), screens: screens.screens, minSize: minSize,
                                                      screensHaveSeparateSpaces: true), "neither display alone shows enough of it")
            func recordStraddlingPlacement() {
                let record = PlacementRecord(frame: WindowPlacer.Rect(appKit: straddling), on: screens.screens[0], isZoomed: false, userFrameBeforeZoom: nil,
                                             isFullScreen: false, frameBeforeFullScreen: nil, isMiniaturized: false)
                _ = fixture.app.stores.session.recordNewWindowPlacement(record, signature: signature, userInitiated: true)
            }

            // A window built without the spare.
            recordStraddlingPlacement()
            let built = await fixture.app.openWindow(at: .appFolder(Self.documents(fixture)))
            let builtWindow = try #require(try fixture.assembly(of: built).window)
            let builtFrame = builtWindow.frame
            // Closed without recording its frame (only a user's close records it).
            fixture.app.closeWindow(built, reason: .system)
            try await eventuallyOnMain(timeout: .seconds(5), "the built window closes") { !builtWindow.isVisible }

            // The spare shown for the next new window.
            recordStraddlingPlacement()
            spares.start(firstDelay: .milliseconds(100))
            let spare = try await Self.waitForSpare(fixture)
            #expect(spares.newWindowFrame() == builtFrame, "the spare's placement is the built window's: \(spares.newWindowFrame()) vs \(builtFrame)")
            let shown = await spares.openWindow(origin: .user)
            #expect(shown === spare.windowModel, "the new window is the spare")
            let spareFrame = try #require(spare.window?.frame)
            #expect(spareFrame == builtFrame, "spare \(spareFrame), built \(builtFrame)")
            if separateSpaces {
                #expect(left.frame.contains(spareFrame), "fitted onto the display it was recorded on: \(spareFrame)")
            } else {
                #expect(spareFrame == straddling, "kept across the displays: \(spareFrame)")
            }
            #expect(WindowPlacer.satisfiesInvariant(WindowPlacer.Rect(appKit: spareFrame), screens: screens.screens, minSize: minSize,
                                                     screensHaveSeparateSpaces: separateSpaces))
        }

        // MARK: VIEWS-G221 · Invisible to everything else

        /// The spare is in no Window or Dock menu, not in AppleScript's `windows`, not in the
        /// session and not counted by the "no windows left" logic.
        @Test func theSpareIsInvisibleToMenusScriptsTheSessionAndTheLastWindowLogic() async throws {
            let fixture = try await Self.makeFixture()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let delegate = try #require(NSApp.delegate as? AppDelegate)
            let window = try await fixture.openWindow(at: fixture.home)
            let spares = fixture.environment.spareWindows
            spares.start(firstDelay: .milliseconds(100))
            let spare = try await Self.waitForSpare(fixture)
            let nsWindow = try #require(spare.window)
            let spareID = spare.windowModel.id
            // Window menu.
            #expect(nsWindow.isExcludedFromWindowsMenu)
            let windowsMenu = try #require(NSApp.windowsMenu)
            #expect(!windowsMenu.items.contains { ($0.target as? NSWindow) === nsWindow }, "not in the Window menu")
            // Window lookups of the app and AppleScript.
            #expect(fixture.environment.windowFactory.assembly(for: spareID) == nil)
            #expect(fixture.environment.windowFactory.assembly(of: nsWindow) == nil)
            #expect(!delegate.explorerWindows.contains { $0.windowModel.id == spareID }, "not in AppleScript's windows")
            #expect(delegate.explorerWindows.count == 1)
            // The session.
            fixture.app.saveSessionSynchronously()
            #expect(fixture.app.stores.session.session.windows.map(\.id) == [window.id], "not in session.json")
            // No windows left: the spare does not count, and the Dock menu has nothing to close.
            fixture.app.closeWindow(window)
            #expect(fixture.app.windows.isEmpty, "the last browser window is gone although the spare exists")
            let dock = try #require(fixture.environment.dockMenu).makeMenu()
            let closeAll = dock.items.first { $0.identifier?.rawValue == "dock.\(CommandID.windowCloseAll.rawValue)" }
            #expect(closeAll.map { !$0.isEnabled } ?? true, "the Dock menu has no window to close")
            #expect(!dock.items.contains { ($0.target as? NSWindow) === nsWindow })
            #expect(spares.spare === spare, "closing the last window keeps the spare")
        }

        // MARK: VIEWS-G221 · Current while hidden

        /// A file created in the start location while the spare waits is listed when it is shown.
        @Test func aFileCreatedWhileTheSpareIsHiddenIsVisibleWhenItIsShown() async throws {
            let fixture = try await Self.makeFixture()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let (window, _) = try await fixture.openKeyWindow(at: fixture.home)
            let spares = fixture.environment.spareWindows
            spares.start(firstDelay: .milliseconds(100))
            let spare = try await Self.waitForSpare(fixture)
            let tab = try #require(spare.windowModel.activeTab)
            try fixture.file("Documents/gamma.txt")
            try await eventuallyOnMain(timeout: .seconds(10), "the hidden spare follows its folder") { tab.listedNames.contains("gamma.txt") }
            try await fixture.press("n", keyCode: KeyCode.n, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌘N shows the spare") { fixture.app.windows.first === spare.windowModel }
            #expect(tab.listedNames == ["alpha.txt", "beta.txt", "gamma.txt"], "the new file is there at once")
        }

        /// A new start location replaces the spare with one at the new location.
        @Test func aNewStartLocationReplacesTheSpare() async throws {
            let fixture = try await Self.makeFixture()
            defer { fixture.tearDown() }
            let spares = fixture.environment.spareWindows
            spares.start(firstDelay: .milliseconds(100))
            let first = try await Self.waitForSpare(fixture)
            try await fixture.set(AppSettings.Keys.generalStartLocation, .downloads)
            let second = try await Self.waitForSpare(fixture, other: first.windowModel)
            #expect(second.windowModel.activeTab?.location.folderURL?.lastPathComponent == "Downloads")
            #expect(first.window?.isVisible == false)
            #expect(spares.discardedCount == 1)
        }

        // MARK: VIEWS-G221 · Memory pressure and wake

        /// A memory-pressure warning destroys the spare; none is prepared until the pressure is
        /// normal again.
        @Test func aMemoryPressureWarningDestroysTheSpareUntilThePressureIsNormal() async throws {
            let fixture = try await Self.makeFixture()
            defer { fixture.tearDown() }
            let spares = fixture.environment.spareWindows
            spares.start(firstDelay: .milliseconds(100))
            let spare = try await Self.waitForSpare(fixture)
            let spareID = spare.windowModel.id
            let spareTab = try #require(spare.windowModel.activeTab)
            let location = spareTab.location
            fixture.app.resources.handle(memoryLevel: .warning)
            #expect(spares.spare == nil, "the warning destroys the spare")
            #expect(spares.isHeldByMemoryPressure)
            #expect(spare.window?.isVisible != true)
            #expect(fixture.app.spareWindows.isEmpty)
            #expect(spareTab.closeReason == .system, "its tab is closed")
            await settle(800)
            #expect(spares.spare == nil && !spares.isPreparing, "no new spare while the pressure lasts")
            fixture.app.resources.handle(memoryLevel: .critical)
            await settle(400)
            #expect(spares.spare == nil)
            try await Self.expectReleased(spareTab, at: location, fixture)
            fixture.app.resources.handle(memoryLevel: .normal)
            try await Self.waitForSpare(fixture, otherThan: spareID)
            #expect(spares.preparedCount == 2)
        }

        /// After a wake no spare is prepared for the wake delay.
        @Test func noSpareIsPreparedRightAfterAWake() async throws {
            let fixture = try await Self.makeFixture()
            defer { fixture.tearDown() }
            let spares = fixture.environment.spareWindows
            spares.start(firstDelay: .milliseconds(100))
            let spare = try await Self.waitForSpare(fixture)
            _ = await spares.takeSpare(origin: .user)
            let woke = ContinuousClock.now
            spares.workspaceCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            await settle(600)
            #expect(spares.spare == nil, "no spare within the wake delay")
            try await Self.waitForSpare(fixture, other: spare.windowModel)
            #expect(ContinuousClock.now - woke >= .seconds(1), "prepared only after the wake delay")
        }

        // MARK: VIEWS-G221 · Warm caches

        /// The shared caches are warmed with the spare (the type icons of the common types at 16,
        /// 32 and 64 pt in the spare's appearance and scale, the command and sidebar symbols, the
        /// String Catalog tables), and turning preloading off gives them back (VIEWS-G220).
        @Test func theSpareWarmsTheSharedCachesAndPreloadingOffTrimsThem() async throws {
            let fixture = try await Self.makeFixture()
            defer { fixture.tearDown() }
            let spares = fixture.environment.spareWindows
            let prewarmer = fixture.environment.cachePrewarmer
            let icons = fixture.environment.iconService
            spares.start(firstDelay: .milliseconds(100))
            let spare = try await Self.waitForSpare(fixture)
            try await eventuallyOnMain(timeout: .seconds(30), "the caches are warmed with the spare") { prewarmer.lastReport != nil && prewarmer.isWarm }
            let report = try #require(prewarmer.lastReport)
            #expect(CachePrewarmer.commonTypes.count >= 50, "about 50 common types")
            #expect(report.typeIcons == CachePrewarmer.commonTypes.count * CachePrewarmer.pointSizes.count, "every common type at every size: \(report)")
            #expect(report.symbols == CachePrewarmer.newWindowSymbolNames.count, "the command bar, location and sidebar symbols: \(report)")
            #expect(report.strings > 0)
            let window = try #require(spare.window)
            let appearance = IconAppearance(window.effectiveAppearance)
            func cached(_ type: UTType, _ size: CGFloat) -> Bool {
                icons.cachedIcon(for: IconRequest(contentType: type, kind: type.conforms(to: .folder) ? .folder : .file, pointSize: size,
                                                  scale: window.backingScaleFactor, appearance: appearance)) != nil
            }
            for type in [UTType.pdf, .folder, .png, .plainText, .zip] {
                for size in CachePrewarmer.pointSizes { #expect(cached(type, size), "\(type.identifier) at \(size) pt is warm") }
            }
            // A second spare finds the caches warm and does not render them again.
            let renders = icons.statistics.renders
            _ = await spares.takeSpare(origin: .user)
            try await Self.waitForSpare(fixture, other: spare.windowModel)
            #expect(icons.statistics.renders - renders < report.typeIcons, "the warm caches are not rendered again")

            _ = fixture.app.stores.settings.set(false, for: AppSettings.Keys.viewWindowPreloading)
            try await eventuallyOnMain(timeout: .seconds(5), "the spare is released") { spares.spare == nil }
            #expect(!prewarmer.isWarm, "turning preloading off trims the prewarmed caches")
            #expect(!cached(.pdf, 64), "the prewarmed icons are given back")
        }

        // MARK: VIEWS-G220 · The setting

        /// VIEWS-G220, VIEWS-G222: in a process of the app that runs AppKit's own event loop (the
        /// snapshot mode on its fixture home, `--snapshot-measure-spare`), the prepared spare
        /// with the warmed caches costs at most 40 MB, and turning "Enable window preloading"
        /// off releases it within 1 s and gives at least 80 % of that cost back; the app keeps
        /// its window and runs on.
        @Test(.tags(.performance)) func theReleasedSpareGivesItsMemoryBack() async throws {
            let texts = try await LocalizedFolderNamesE2ETests.snapshotTexts(
                arguments: [LaunchArguments.snapshotName, "spare-footprint", LaunchArguments.snapshotMeasureSpare, "-AppleLanguages", "(en)"], name: "spare-footprint")
            let result = try #require(texts.spareFootprint, "the snapshot measured the spare")
            #expect(result.prepared, "a spare was prepared, drawn and its caches warmed")
            let cost = Double(result.costBytes)
            let drop = Double(result.dropBytes)
            let summary = "idle \(result.idleBytes / 1_024) KB, with the spare \(result.withSpareBytes / 1_024) KB, released \(result.releasedBytes / 1_024) KB"
            #expect(cost > 0, "the spare costs memory: \(summary)")
            #expect(cost <= 40 * 1_048_576 * PerformanceBudget.tolerance, "the spare costs at most 40 MB: \(summary)")
            #expect(drop >= cost * 0.8, "the footprint drops by at least 80 % of the spare's cost: \(summary)")
            #expect(result.releaseMilliseconds <= 1_000, "released within 1 s (\(result.releaseMilliseconds) ms)")
            #expect(result.keepsRunning, "the app keeps running")
        }

        /// Turning "Enable window preloading" off releases the spare within 1 s (its memory goes)
        /// and the app keeps running; on again prepares a new one; "Keep running when all windows
        /// are closed" off disables preloading.
        @Test(.tags(.performance)) func turningPreloadingOffReleasesTheSpareAndTheAppKeepsRunning() async throws {
            let fixture = try await Self.makeFixture()
            defer { fixture.tearDown() }
            var terminationRequests = 0
            fixture.app.onTerminationRequested = { terminationRequests += 1 }
            let spares = fixture.environment.spareWindows
            await PerformanceBudget.quiesce(1_000)
            let idle = PerformanceBudget.footprint()
            spares.start(firstDelay: .milliseconds(100))
            let (spareID, spareTab) = try await { () async throws -> (UUID, TabModel) in
                let spare = try await Self.waitForSpare(fixture)
                try await eventuallyOnMain(timeout: .seconds(5), "the spare is drawn") { Self.isDrawn(spare) }
                return (spare.windowModel.id, try #require(spare.windowModel.activeTab))
            }()
            let location = spareTab.location
            await PerformanceBudget.quiesce(1_000)
            let withSpare = PerformanceBudget.footprint()

            _ = fixture.app.stores.settings.set(false, for: AppSettings.Keys.viewWindowPreloading)
            let start = ContinuousClock.now
            try await eventuallyOnMain(timeout: .seconds(5), "the spare is released") { spares.spare == nil }
            let elapsed = ContinuousClock.now - start
            #expect(elapsed <= .seconds(1), "released within 1 s (\(elapsed))")
            #expect(!spares.isEnabled)
            #expect(terminationRequests == 0, "the app keeps running")
            try await Self.expectReleased(spareTab, at: location, fixture)
            let cost = Double(withSpare) - Double(idle)
            // VIEWS-G222, VIEWS-G286: idle with the spare costs at most 40 MB more than without.
            // What releasing it gives back is measured in the app's own event loop
            // (`theReleasedSpareGivesItsMemoryBack`): XCTest's waiter keeps every window that
            // lived through a run-loop turn in its outer autorelease pool until the test ends.
            #expect(cost <= 40 * 1_048_576 * PerformanceBudget.tolerance, "the spare costs \(Int(cost) / 1_024) KB (budget 40 MB)")

            // On again: a new spare.
            try await fixture.set(AppSettings.Keys.viewWindowPreloading, true)
            try await Self.waitForSpare(fixture, otherThan: spareID)
            // Keep running off: preloading is off as well and the spare goes.
            try await fixture.set(AppSettings.Keys.generalKeepRunningWithoutWindows, false)
            try await eventuallyOnMain(timeout: .seconds(1), "the spare goes with Keep running off") { spares.spare == nil }
            #expect(!spares.isEnabled)
            await settle(500)
            #expect(spares.spare == nil && !spares.isPreparing)
        }
    }
}
