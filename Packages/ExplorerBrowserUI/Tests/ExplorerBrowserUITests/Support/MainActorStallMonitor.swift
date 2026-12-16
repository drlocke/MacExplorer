import ExplorerCore
import Foundation

/// The time budgets of PLAN.md §4.9 as the tests check them.
///
/// The table's numbers are Release numbers on the reference machine; elsewhere they are
/// multiplied by `MACEXPLORER_PERF_TOLERANCE`. Package tests run Debug builds next to other
/// suites of the bundle (and other packages' builds), so Debug runs add a factor of 2; a Release
/// run (the Performance test plan) checks the numbers themselves.
enum TestBudget {
    #if DEBUG
    static let debugFactor = 2.0
    #else
    static let debugFactor = 1.0
    #endif

    /// A §4.9 budget scaled for this run.
    static func scaled(_ release: Duration) -> Duration {
        release * (debugFactor * PerformanceSignposts.tolerance())
    }

    /// Milliseconds of a duration.
    static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }
}

/// Measures the longest time the main actor could not run a job: a ticker task re-enqueues
/// itself on the main actor and records the largest gap between two of its turns. Everything
/// the main actor runs meanwhile counts: the code under test, the observation turns, view
/// layout and the work it schedules for later turns.
@MainActor
final class MainActorStallMonitor {
    private let clock = ContinuousClock()
    private var ticker: Task<Void, Never>?
    private var isRunning = false
    /// The longest gap measured so far.
    private(set) var longest: Duration = .zero

    /// Starts measuring; `pause` is the ticker's sleep between turns (`nil`: it only yields).
    func start(pause: Duration? = .milliseconds(2)) {
        isRunning = true
        let clock = clock
        ticker = Task { @MainActor [weak self] in
            var last = clock.now
            while self?.isRunning == true {
                if let pause {
                    try? await Task.sleep(for: pause)
                } else {
                    await Task.yield()
                }
                let now = clock.now
                // A sleeping ticker's own pause is not a stall.
                let gap = now - last - (pause ?? .zero)
                if let self, gap > self.longest { self.longest = gap }
                last = now
            }
        }
    }

    /// Stops measuring and returns the longest gap.
    @discardableResult
    func stop() async -> Duration {
        isRunning = false
        await ticker?.value
        ticker = nil
        return longest
    }
}
