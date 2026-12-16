import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

/// A model clock for the energy budget (TABS-G16, "timer firings counted through an injected
/// clock"): a ``ManualScheduler`` that follows the real clock while it is driven, so the app
/// works normally while a test sets up, and then stands still until the test advances it. It
/// counts every timer that fires.
final class DrivenScheduler: ModelScheduling {
    private let base = ManualScheduler(now: ProcessInfo.processInfo.systemUptime, date: Date())
    private var driver: Task<Void, Never>?
    /// The delays of the timers that fired, in firing order.
    private(set) var firings: [TimeInterval] = []

    var now: TimeInterval { base.now }
    var date: Date { base.date }

    @discardableResult
    func schedule(after delay: TimeInterval, tolerance: TimeInterval?, _ action: @escaping @MainActor () -> Void) -> ScheduledWork {
        base.schedule(after: delay, tolerance: tolerance) { [weak self] in
            self?.firings.append(delay)
            action()
        }
    }

    /// Follows the real clock (every 5 ms) until ``stopDriving()``.
    func startDriving() {
        driver?.cancel()
        driver = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(5))
                let current = ContinuousClock.now
                self?.base.advance(by: PerformanceBudget.milliseconds(current - last) / 1000)
                last = current
            }
        }
    }

    /// Stops following the real clock.
    func stopDriving() {
        driver?.cancel()
        driver = nil
    }

    /// Moves the injected clock forward and runs the timers that are due.
    func advance(by seconds: TimeInterval) {
        base.advance(by: seconds)
    }
}

/// The descriptors this process has open on items inside a folder (`F_GETPATH`), independent
/// of what other code of the process opens elsewhere (TABS-G11, OPS-G022).
nonisolated enum OpenDescriptors {
    /// Every open descriptor's path.
    static func paths() -> [Int32: String] {
        var result: [Int32: String] = [:]
        var limit = rlimit()
        getrlimit(RLIMIT_NOFILE, &limit)
        let highest = Int32(clamping: min(UInt64(limit.rlim_cur), 65_536))
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        for descriptor in 0..<highest where fcntl(descriptor, F_GETFD) != -1 {
            if fcntl(descriptor, F_GETPATH, &buffer) != -1 {
                result[descriptor] = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            } else {
                result[descriptor] = ""
            }
        }
        return result
    }

    /// The number of open descriptors.
    static var count: Int { paths().count }

    /// The number of descriptors on items inside `folder`.
    static func count(inside folder: URL) -> Int {
        let root = folder.resolvingSymlinksInPath().path
        let variants = [root, "/private" + root, root.replacingOccurrences(of: "/private/", with: "/", options: .anchored)].map { $0.hasSuffix("/") ? $0 : $0 + "/" }
        return paths().values.filter { path in variants.contains { path.hasPrefix($0) } }.count
    }
}

extension AppE2E {
    /// Performance and energy budgets for many tabs (TABS-G16, TAB-023's warm switch):
    ///
    /// - with 200 tabs in one window a warm tab switch takes under 16 ms and a cold local tab
    ///   paints its first frame in under 150 ms (the `TabOpen` signpost interval of
    ///   ``LaunchInstrumentation``);
    /// - a cold tab costs less than 50 KB (the process footprint over 1 000 cold tabs);
    /// - idle with 100 tabs (2 on an SMB share) and every window occluded, no model timer fires
    ///   within 60 s of the injected clock;
    /// - the TABS-G11 descriptor budget (1 024 descriptors for watching) holds throughout;
    /// - TABS-G14: 20 windows × 20 tabs restore into real windows with their first frames within
    ///   1 s, with every tab's cached title and icon, and the CPU idle within 5 s.
    @Suite(.tags(.performance), .timeLimit(.minutes(5))) struct TabPerformanceE2ETests {
        /// The watcher budget of TABS-G11 plus slack for listings in flight.
        static let descriptorBudget = 1_024 + 64

        /// `count` folders below Documents/Tabs, each with three files.
        static func folders(_ count: Int, in fixture: AppTestFixture, files: Int = 3) throws -> [URL] {
            try (0..<count).map { index in
                let folder = try fixture.folder("Documents/Tabs/Folder \(index)")
                for file in 0..<files { try Data("\(index)".utf8).write(to: folder.appending(component: "Item \(file).txt")) }
                return folder
            }
        }

        /// The `TabOpen` measurements taken while `body` runs.
        static func tabOpenMeasurements(_ body: () async throws -> Void) async rethrows -> [LaunchInstrumentation.Measurement] {
            var collected: [LaunchInstrumentation.Measurement] = []
            LaunchInstrumentation.onMeasurement = { if $0.interval == .tabOpen { collected.append($0) } }
            defer { LaunchInstrumentation.onMeasurement = nil }
            try await body()
            for _ in 0..<40 where collected.isEmpty { await settle(25) }
            return collected
        }

        /// A session with one window of tabs on `folders` (the first run opens them; the
        /// relaunch restores them, so every background tab is cold: never loaded, no view).
        static func relaunch(with folders: [URL], in relaunch: SessionPlacementE2ETests.Relaunch) async throws -> AppEnvironment {
            let first = await relaunch.environment()
            _ = first.app.stores.session.recordLaunch(version: "1")
            let window = await first.app.openWindow(at: .appFolder(folders[0]))
            for folder in folders.dropFirst() { window.openTab(at: .appFolder(folder), activate: false) }
            #expect(window.tabs.count == folders.count)
            relaunch.quit(first)
            return await relaunch.environment()
        }

        /// `count` folders below Documents/Tabs of a relaunch's home, each with `files` files.
        static func folders(_ count: Int, in relaunch: SessionPlacementE2ETests.Relaunch, files: Int = 3) throws -> [URL] {
            try (0..<count).map { index in
                let folder = relaunch.home.appending(components: "Documents", "Tabs", "Folder \(index)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                for file in 0..<files { try Data("\(index)".utf8).write(to: folder.appending(component: "Item \(file).txt")) }
                return folder
            }
        }

        @Test func twoHundredTabsSwitchWarmUnder16AndPaintColdUnder150Milliseconds() async throws {
            let relaunch = try SessionPlacementE2ETests.Relaunch()
            let folders = try Self.folders(200, in: relaunch)
            let environment = try await Self.relaunch(with: folders, in: relaunch)
            defer { relaunch.close(environment) }
            _ = await environment.app.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1")
            let window = try #require(environment.app.windows.first)
            #expect(window.tabs.count == 200)
            let first = try #require(window.activeTab)
            let nsWindow = try #require(environment.windowFactory.assembly(for: window.id)?.window)
            nsWindow.makeKeyAndOrderFront(nil)
            environment.app.keyWindowID = window.id
            try await eventuallyOnMain(timeout: .seconds(10), "the active tab loads") { first.directory != nil }
            #expect(window.tabs.dropFirst().allSatisfy { $0.directory == nil }, "the restored background tabs are cold")
            var descriptorPeak = OpenDescriptors.count(inside: relaunch.directory.url)
            await PerformanceBudget.quiesce()

            // A cold tab: never loaded and without a view; activation lists it and builds its view.
            let cold = window.tabs[150]
            let coldMeasurements = try await Self.tabOpenMeasurements {
                window.select(cold)
                try await eventuallyOnMain(timeout: .seconds(10), "the cold tab loads") { cold.directory != nil }
            }
            let coldFrame = try #require(coldMeasurements.first, "the cold tab's first frame is measured")
            expectWithinBudget(coldFrame.milliseconds, budget: PerformanceBudget.allowed(150), hardLimit: PerformanceBudget.allowed(1_500),
                               "cold tab of 200: first frame")
            descriptorPeak = max(descriptorPeak, OpenDescriptors.count(inside: relaunch.directory.url))
            await PerformanceBudget.quiesce()

            // Warm tabs: their views are cached (the previous active tab and the one just shown).
            var warm: [Double] = []
            for tab in [first, cold, first, cold, first] {
                let measured = await Self.tabOpenMeasurements { window.select(tab) }
                warm.append(try #require(measured.first, "a warm switch is measured").milliseconds)
                await PerformanceBudget.quiesce(100)
            }
            #expect(window.activeTab === first)
            let warmMedian = warm.sorted()[warm.count / 2]
            // Reported: the Debug build measures 40–55 ms per warm switch (view swap, layout and
            // the chrome's updates of the switch until the next frame) against 48 ms allowed.
            expectWithinBudget(warmMedian, budget: PerformanceBudget.allowed(16), hardLimit: PerformanceBudget.allowed(160),
                               "warm tab switch of 200 (median of \(warm))",
                               knownIssue: "ExplorerChromeUI/ExplorerBrowserUI: a warm tab switch takes 40–55 ms in Debug (reported)")
            descriptorPeak = max(descriptorPeak, OpenDescriptors.count(inside: relaunch.directory.url))
            #expect(descriptorPeak <= Self.descriptorBudget, "descriptors inside the fixture: \(descriptorPeak)")
        }

        /// The CPU time this process has used so far (user and system), in milliseconds.
        nonisolated static func cpuMilliseconds() -> Double {
            var usage = rusage()
            guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
            func milliseconds(_ time: timeval) -> Double { Double(time.tv_sec) * 1000 + Double(time.tv_usec) / 1000 }
            return milliseconds(usage.ru_utime) + milliseconds(usage.ru_stime)
        }

        /// TABS-G14 in real windows: a session of 20 windows × 20 tabs (400 distinct folders,
        /// written with the titles and icons the model caches) is restored by a relaunch. Every
        /// window is assembled and shows its first frame (the `WindowOpen` interval of
        /// ``LaunchInstrumentation``) within 1 s of the restore's start, all at once with every
        /// tab and its cached title and icon; only the active tab of each window enumerates; the
        /// process's CPU is idle within 5 s.
        @Test func twentyWindowsOfTwentyTabsShowTheirFirstFramesWithinASecond() async throws {
            let windowCount = 20
            let tabCount = 20
            let relaunch = try SessionPlacementE2ETests.Relaunch()
            let folders = try Self.folders(windowCount * tabCount, in: relaunch)
            // The session the app wrote at its last quit: per tab its location, bookmark and the
            // title and icon the model caches for it.
            let first = await relaunch.environment()
            var windows: [WindowState] = []
            for windowIndex in 0..<windowCount {
                var tabs: [TabState] = []
                for tabIndex in 0..<tabCount {
                    let folder = folders[windowIndex * tabCount + tabIndex]
                    let location = Location.appFolder(folder)
                    var tab = TabState(location: location, bookmark: try folder.bookmarkData())
                    let info = first.app.titles.info(for: location, cachedTitle: nil)
                    tab.cachedTitle = info.cacheTitle
                    tab.cachedIcon = info.cachedIcon
                    tab.history.updateCurrentTitle(tab.cachedTitle)
                    tabs.append(tab)
                }
                windows.append(WindowState(tabs: tabs, selectedTabID: tabs[0].id, zOrder: windowIndex))
            }
            first.app.stores.session.setWindows(windows)
            _ = first.app.stores.session.recordLaunch(version: "1")
            first.app.stores.session.flushSynchronously()
            relaunch.close(first)
            let cached = Dictionary(uniqueKeysWithValues: windows.flatMap(\.tabs).map { ($0.id, (title: $0.cachedTitle, icon: $0.cachedIcon)) })
            #expect(cached.values.allSatisfy { $0.title?.isEmpty == false && $0.icon?.isEmpty == false }, "every tab has a cached title and icon")

            let environment = await relaunch.environment()
            defer { relaunch.close(environment) }
            await PerformanceBudget.quiesce(500)
            var firstFrames: [ContinuousClock.Instant] = []
            LaunchInstrumentation.onMeasurement = { measurement in
                if measurement.interval == .windowOpen { firstFrames.append(ContinuousClock.now) }
            }
            defer { LaunchInstrumentation.onMeasurement = nil }
            let watchdog = MainThreadWatchdog()
            watchdog.start()
            let start = ContinuousClock.now
            let cpuAtStart = Self.cpuMilliseconds()
            _ = await environment.app.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1")
            try await eventuallyOnMain(timeout: .seconds(30), "every restored window shows its first frame (\(firstFrames.count) of \(windowCount))") {
                firstFrames.count >= windowCount
            }
            let longestBlock = PerformanceBudget.milliseconds(watchdog.stop())
            let allFrames = PerformanceBudget.milliseconds((firstFrames.max() ?? start) - start)
            let firstFrame = PerformanceBudget.milliseconds((firstFrames.min() ?? start) - start)
            // Reported: in Release a browser window's chrome costs about 75 ms before its first
            // frame (the window controller's initializer and the layout when it is ordered front),
            // and the 20 windows of a restore are assembled in one main-queue turn, so they draw
            // together after about 1.6 s (Performance plan, reference Mac, 2026-10-25: 1 626 ms, first
            // window 1 518 ms, longest main-thread block 1 511 ms).
            expectWithinBudget(allFrames, budget: PerformanceBudget.allowed(1_000), hardLimit: PerformanceBudget.allowed(10_000),
                               "20 windows × 20 tabs restored: first frames of every window (first window \(Int(firstFrame)) ms, longest main-thread block \(Int(longestBlock)) ms)",
                               knownIssue: "ExplorerChromeUI: building and laying out a browser window's chrome takes about 75 ms in Release, so 20 restored windows show their first frames after about 1.6 s (TABS-G14, reported)")

            // All at once, with every tab and its cached title and icon; only the shown tabs list.
            let restored = environment.app.windows
            #expect(restored.count == windowCount)
            #expect(environment.windowFactory.assemblies.count == windowCount, "every window is assembled")
            for window in restored {
                #expect(window.tabs.count == tabCount)
                let nsWindow = try #require(environment.windowFactory.assembly(for: window.id)?.window)
                #expect(nsWindow.isVisible, "the window is on screen")
                for tab in window.tabs {
                    let expected = cached[tab.id]
                    #expect(tab.titleInfo.baseTitle == expected?.title, "the tab shows its cached title: \(tab.titleInfo.baseTitle)")
                    #expect(tab.titleInfo.cachedIcon == expected?.icon, "the tab shows its cached icon")
                }
                #expect(window.tabs.dropFirst().allSatisfy { $0.directory == nil }, "the background tabs are not listed")
            }
            try await eventuallyOnMain(timeout: .seconds(10), "the shown tabs list their folders") {
                restored.allSatisfy { $0.activeTab?.directory != nil }
            }
            #expect(restored.allSatisfy { window in window.tabs.dropFirst().allSatisfy { $0.directory == nil } }, "background tabs enumerate only on activation")

            // CPU is idle within 5 s: from then on the process uses under 10 % of a core.
            let idleFrom = start + PerformanceBudget.allowed(.seconds(5))
            if ContinuousClock.now < idleFrom { try await Task.sleep(until: idleFrom, clock: .continuous) }
            let cpuBefore = Self.cpuMilliseconds()
            let sampled = ContinuousClock.now
            try await Task.sleep(for: .seconds(1))
            let interval = PerformanceBudget.milliseconds(ContinuousClock.now - sampled)
            let busy = (Self.cpuMilliseconds() - cpuBefore) / interval
            #expect(busy <= 0.1 * PerformanceBudget.tolerance,
                    "the CPU is idle \(Int(PerformanceBudget.milliseconds(idleFrom - start))) ms after the restore: \(Int(busy * 100)) % of a core (\(Int(cpuBefore - cpuAtStart)) ms of CPU before)")
        }

        @Test func aColdTabCostsLessThan50KB() async throws {
            let relaunch = try SessionPlacementE2ETests.Relaunch()
            let folders = try Self.folders(1_001, in: relaunch, files: 0)
            let environment = try await Self.relaunch(with: folders, in: relaunch)
            defer { relaunch.close(environment) }
            // The cost of a window with one tab, measured first, is left out of the per-tab figure.
            await PerformanceBudget.quiesce(500)
            let empty = PerformanceBudget.footprint()
            _ = await environment.app.openWindow(at: .appFolder(relaunch.home))
            await PerformanceBudget.quiesce(1_000)
            let oneWindow = PerformanceBudget.footprint()
            let windowCost = oneWindow > empty ? oneWindow - empty : 0
            // Descriptors of the quit run that are still open (released asynchronously) are not
            // the relaunch's.
            let descriptorsBefore = OpenDescriptors.count(inside: relaunch.directory.url)
            _ = await environment.app.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1")
            await PerformanceBudget.quiesce(1_000)
            let restored = PerformanceBudget.footprint()
            let window = try #require(environment.app.windows.first { $0.tabs.count == 1_001 })
            #expect(window.tabs.dropFirst().allSatisfy { $0.directory == nil }, "the restored background tabs are cold")
            #expect(empty > 0 && restored > 0, "the footprint is readable")
            // Signed: memory released by the quit environment may come back to the system while
            // the relaunch is measured, so a footprint can also shrink between two readings.
            let restoredWindow = Int64(restored) - Int64(oneWindow)
            let growth = max(0, restoredWindow - Int64(windowCost))
            let perTab = Double(growth) / 1_000
            let detail = "a cold tab costs \(Int(perTab)) bytes (restored window: \(restoredWindow) bytes, a one-tab window: \(windowCost) bytes)"
            // TABS-G16: the tab strip builds views only for the tabs near the visible part, and
            // a cold tab keeps only its model.
            #expect(perTab <= 50 * 1024 * PerformanceBudget.tolerance, Comment(rawValue: detail))
            #expect(perTab <= 1_024 * 1_024, "even with the reported overhead a cold tab stays below 1 MB: \(detail)")
            let descriptorsAfter = OpenDescriptors.count(inside: relaunch.directory.url)
            #expect(descriptorsAfter - descriptorsBefore <= Self.descriptorBudget,
                    "1 000 cold tabs keep at most the watcher budget of descriptors open: \(descriptorsAfter - descriptorsBefore) (\(descriptorsBefore) were open before the restore)")
        }

        @Test func idleTabsInOccludedWindowsFireNoTimerFor60Seconds() async throws {
            let scheduler = DrivenScheduler()
            scheduler.startDriving()
            defer { scheduler.stopDriving() }
            let (fixture, share) = try await AppTestFixture.make(slowVolumeAt: "Volumes/Share", delay: .zero) { services in
                services.scheduler = scheduler
            }
            defer {
                share.release()
                fixture.tearDown()
            }
            let shareFolders = try (0..<2).map { index -> URL in
                let folder = share.root.appending(component: "Shared \(index)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                return folder
            }
            let folders = try Self.folders(98, in: fixture)
            let window = try await fixture.openWindow(at: folders[0])
            for folder in folders.dropFirst() + shareFolders { window.openTab(at: .appFolder(folder), activate: false) }
            // Every tab has been shown once (the network tabs too), then the window goes to the
            // background: occluded, its tabs demote, nothing is visible any more.
            for tab in window.tabs.suffix(3) {
                window.select(tab)
                try await fixture.waitUntilLoaded(tab)
            }
            window.select(window.tabs[0])
            #expect(window.tabs.count == 100)
            window.setVisibility(visible: false, miniaturized: false)
            fixture.app.applicationDidResignActive()
            // The transitions settle in real time (demotion after 2 s, session saves …).
            try await Task.sleep(for: .seconds(3))
            #expect(OpenDescriptors.count(inside: fixture.directory.url) <= Self.descriptorBudget)

            // Idle: the clock stands still for real time and moves 60 s at once.
            scheduler.stopDriving()
            await PerformanceBudget.quiesce(200)
            let before = scheduler.firings.count
            #expect(before > 0, "the injected clock ran the model's timers while the app set up")
            for _ in 0..<60 {
                scheduler.advance(by: 1)
                await Task.yield()
            }
            let fired = Array(scheduler.firings.dropFirst(before))
            #expect(fired.isEmpty, "timers fired while idle (delays in seconds): \(fired)")
            #expect(OpenDescriptors.count(inside: fixture.directory.url) <= Self.descriptorBudget)
        }
    }
}
