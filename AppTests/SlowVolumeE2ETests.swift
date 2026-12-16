import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Slow and unreachable locations (NAV-154, GATE-R4): the address bar follows at once, the
    /// window stays responsive (a main-thread watchdog: no block over 50 ms), the content says
    /// "Working on it…" after 300 ms, and ⌘. or Esc cancels.
    @Suite(.tags(.performance), .timeLimit(.minutes(2))) struct SlowVolumeE2ETests {
        /// "No block over 50 ms" (§4.9) for this build and machine; a stalled stat on the main
        /// thread would block for seconds, far beyond the hard limit.
        static let blockBudget = PerformanceBudget.allowed(50.0)
        static let blockHardLimit = 500.0

        /// Checks the watchdog of a scenario. The budget applies to the main thread's own blocking
        /// (the watchdog's longest delay that its reference queue does not explain): under the load
        /// of `make test` a ready main thread can wait for a core longer than the budget, which is
        /// scheduler noise, not a block. The raw longest delay stays bound by the hard limit, so a
        /// stalled `stat` on the main thread fails under any load.
        static func expectResponsive(_ watchdog: MainThreadWatchdog, _ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
            let raw = PerformanceBudget.milliseconds(watchdog.longestBlock)
            let unexplained = PerformanceBudget.milliseconds(watchdog.longestUnexplainedBlock)
            let scheduler = PerformanceBudget.milliseconds(watchdog.longestReferenceDelay)
            #expect(raw <= blockHardLimit, "\(what): \(raw) ms (raw), more than the hard limit of \(blockHardLimit) ms", sourceLocation: sourceLocation)
            expectWithinBudget(unexplained, budget: blockBudget, hardLimit: blockHardLimit,
                               "\(what) (raw \(raw) ms, scheduler delay up to \(scheduler) ms)", sourceLocation: sourceLocation)
        }

        /// The texts of the labels below a view.
        static func texts(in view: NSView) -> [String] {
            var result: [String] = []
            if let field = view as? NSTextField, !field.isHidden, !field.stringValue.isEmpty { result.append(field.stringValue) }
            for child in view.subviews where !child.isHidden { result += texts(in: child) }
            return result
        }

        @Test func aStalledNetworkShareKeepsTheWindowResponsive() async throws {
            let (fixture, share) = try await AppTestFixture.make(slowVolumeAt: "Volumes/Share", delay: .seconds(20))
            defer {
                share.release()
                fixture.tearDown()
            }
            try fixture.prepareKeyboard()
            let documents = try fixture.folder("Documents")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            // The window's opening work (layout, icons, the navigation pane) settles first: the
            // watchdog measures the navigation, not the tail of the setup.
            await PerformanceBudget.quiesce()
            let watchdog = MainThreadWatchdog()
            watchdog.start()
            let started = ContinuousClock.now
            Task { _ = await tab.navigate(to: .appFolder(share.root)) }
            try await eventuallyOnMain(timeout: .seconds(1), "the address follows at once") { tab.location.folderURL?.lastPathComponent == "Share" }
            #expect(ContinuousClock.now - started < .milliseconds(500), "the address bar updates before the share answers")
            #expect(fixture.app.editText(for: tab.location).hasSuffix("/Volumes/Share"))
            // The share keeps the stat waiting; the window keeps answering.
            try await Task.sleep(for: .seconds(2))
            watchdog.stop()
            #expect(watchdog.pings > 100, "the watchdog ran (\(watchdog.pings) pings)")
            Self.expectResponsive(watchdog, "the longest main-thread block while the share stalls")
            #expect(tab.contents.snapshot.items.isEmpty, "nothing arrived from the stalled share")
            // ⌘. in the window (the item list's key, scope "browser") cancels the navigation.
            try await fixture.focusItemList(of: tab)
            try fixture.pressInWindow(".", keyCode: 47, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌘. stops the load") {
                if case .stopped = tab.contents.loadingState { true } else { false }
            }
        }

        @Test func aSlowFolderSaysWorkingOnItAfter300Milliseconds() async throws {
            let (fixture, slow) = try await AppTestFixture.make(slowVolumeAt: "Slow", delay: .seconds(2), volumeClass: .localFast)
            defer {
                slow.release()
                fixture.tearDown()
            }
            try fixture.prepareKeyboard()
            let documents = try fixture.folder("Documents")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            // The window's opening work (layout, icons, the navigation pane) settles first: the
            // watchdog measures the navigation, not the tail of the setup.
            await PerformanceBudget.quiesce()
            let watchdog = MainThreadWatchdog()
            watchdog.start()
            let started = ContinuousClock.now
            Task { _ = await tab.navigate(to: .appFolder(slow.root)) }
            try await eventuallyOnMain(timeout: .seconds(1), "the folder is loading") {
                if case .loading = tab.contents.loadingState { tab.location.folderURL?.lastPathComponent == "Slow" } else { false }
            }
            if case .loading(let indicator) = tab.contents.loadingState, ContinuousClock.now - started < .milliseconds(250) {
                #expect(indicator == nil, "no text before 300 ms")
            }
            try await eventuallyOnMain(timeout: .seconds(2), "Working on it… after 300 ms") {
                if case .loading(let indicator?) = tab.contents.loadingState { !indicator.text.isEmpty } else { false }
            }
            #expect(ContinuousClock.now - started >= .milliseconds(290))
            guard case .loading(let indicator?) = tab.contents.loadingState else { return }
            // "Working on it…" / „Wird bearbeitet …“ in the process language.
            #expect(["Working on it…", "Wird bearbeitet\u{00A0}…", "Wird bearbeitet …"].contains(indicator.text), "\(indicator.text)")
            let browser = try #require(fixture.environment.browserEnvironment.viewCache.cachedController(for: tab.id))
            try await eventuallyOnMain(timeout: .seconds(2), "the content area shows it") {
                Self.texts(in: browser.view).contains { $0.contains(indicator.text) }
            }
            watchdog.stop()
            Self.expectResponsive(watchdog, "the longest main-thread block while a slow folder loads")
            // Esc in the item list cancels the load.
            try await fixture.focusItemList(of: tab)
            try fixture.pressInWindow(KeyCharacters.escape, keyCode: KeyCode.escape, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "Esc stops the load") {
                if case .stopped = tab.contents.loadingState { true } else { false }
            }
        }
    }
}
