import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The launch, window and tab budgets (VIEWS-G222): the signpost intervals are measured and
    /// checked against their budgets; the main thread is never blocked longer than 100 ms; an
    /// injected delay makes a budget fail (a fault in Debug builds).
    ///
    /// The budgets are those of Release builds on the reference machine; these tests run the
    /// unoptimized, coverage-instrumented Debug build, so they apply
    /// ``PerformanceBudget/buildFactor`` on top of `MACEXPLORER_PERF_TOLERANCE`. Overruns while
    /// other processes keep the machine busy are known issues (``expectWithinBudget``); ten
    /// times the budget fails under any load.
    @Suite(.tags(.performance), .timeLimit(.minutes(3))) struct LaunchPerformanceE2ETests {
        /// A budget in milliseconds for this build and machine.
        static func allowed(_ milliseconds: Double) -> Double {
            PerformanceBudget.allowed(milliseconds)
        }

        /// The limit no measurement may exceed, whatever the machine's load.
        static func hardLimit(_ milliseconds: Double) -> Double {
            allowed(milliseconds) * 10
        }

        /// The measurements of `interval` taken while `body` runs.
        static func measurements(of interval: PerformanceSignposts.Interval, _ body: () async throws -> Void) async rethrows -> [LaunchInstrumentation.Measurement] {
            var collected: [LaunchInstrumentation.Measurement] = []
            LaunchInstrumentation.onMeasurement = { if $0.interval == interval { collected.append($0) } }
            defer { LaunchInstrumentation.onMeasurement = nil }
            try await body()
            for _ in 0..<40 where collected.isEmpty { await settle(25) }
            return collected
        }

        @Test func aNewWindowOpensWithinItsBudget() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = try await fixture.openWindow(at: fixture.home)
            let watchdog = MainThreadWatchdog()
            watchdog.start()
            let measured = try await Self.measurements(of: .windowOpen) {
                _ = try await fixture.openWindow(at: fixture.home)
            }
            let longest = watchdog.stop()
            let window = try #require(measured.last)
            #expect(window.budget == LaunchInstrumentation.Budget.windowOpen)
            expectWithinBudget(window.milliseconds, budget: Self.allowed(window.budget), hardLimit: Self.hardLimit(window.budget), "new window")
            let blocked = PerformanceBudget.milliseconds(longest)
            expectWithinBudget(blocked, budget: Self.allowed(100), hardLimit: Self.hardLimit(100), "main thread blocked while a window opens")
        }

        @Test func aNewTabOpensWithinItsBudget() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            let measured = try await Self.measurements(of: .tabOpen) {
                window.openTab(at: .appFolder(fixture.home.appending(component: "Documents", directoryHint: .isDirectory)), activate: true)
                try await fixture.waitUntilLoaded(window.activeTab)
            }
            let tab = try #require(measured.last)
            #expect(tab.budget == LaunchInstrumentation.Budget.tabOpen)
            expectWithinBudget(tab.milliseconds, budget: Self.allowed(tab.budget), hardLimit: Self.hardLimit(tab.budget), "new tab")
        }

        /// A launch (the snapshot mode on temporary stores) shows its first frame within the
        /// cold-launch budget, and the following launches within the warm one. Other processes
        /// of a shared machine add noise to single launches, so the warm figure is the best of
        /// three (the budget is about what the app does, not about the machine's load).
        @Test func aLaunchShowsItsFirstFrameWithinItsBudget() async throws {
            var results: [Double] = []
            for run in 0..<4 {
                let texts = try await LocalizedFolderNamesE2ETests.snapshotTexts(arguments: [LaunchArguments.snapshotName, "launch-\(run)"], name: "launch-\(run)")
                results.append(try #require(texts.launchMilliseconds))
            }
            let warm = try #require(results.dropFirst().min())
            expectWithinBudget(results[0], budget: Self.allowed(LaunchInstrumentation.Budget.launch), hardLimit: Self.hardLimit(LaunchInstrumentation.Budget.launch),
                               "cold launch (runs: \(results))")
            expectWithinBudget(warm, budget: Self.allowed(LaunchInstrumentation.Budget.warmLaunch), hardLimit: Self.hardLimit(LaunchInstrumentation.Budget.warmLaunch),
                               "warm launch (runs: \(results))")
        }

        @Test func anInjectedDelayExceedsTheBudget() async throws {
            let fixture = try await AppTestFixture.make()
            defer {
                LaunchInstrumentation.injectedDelay = nil
                fixture.tearDown()
            }
            LaunchInstrumentation.injectedDelay = .milliseconds(Int(LaunchInstrumentation.Budget.windowOpen) + 100)
            let measured = await Self.measurements(of: .windowOpen) {
                _ = await fixture.app.openWindow(at: .appFolder(fixture.home))
                for _ in 0..<40 { await settle(25) }
            }
            let window = try #require(measured.last)
            #expect(!window.isWithinBudget, "the slow frame exceeds the budget (\(window.milliseconds) ms)")
            #expect(LaunchInstrumentation.measurements.contains { $0 == window })
        }

        @Test func theProcessStartIsKnown() throws {
            let start = try #require(LaunchInstrumentation.processStartDate())
            #expect(start < Date())
            #expect(Date().timeIntervalSince(start) < 24 * 3600, "this process started today")
        }
    }
}
