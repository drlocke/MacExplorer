import Darwin
import Foundation
import Testing

/// Time budgets of the package tests that hold on an idle machine and stay meaningful on a busy
/// one (the rule the hosted tests' `expectWithinBudget` follows, VIEWS-G286).
///
/// A measured duration above its `hardLimit` always fails: that is real blocking or a hang (a
/// tool that is never stopped, a write that never comes). Above its `budget` it fails on an idle
/// machine; while more threads want to run than there are performance cores, the figure measures
/// the other processes (`make test` runs every package next to the hosted tests, other builds
/// share the machine), so the overrun is recorded as an intermittent known issue instead.
public enum TimeBudget {
    /// The 1-minute load average.
    public static var loadAverage: Double {
        var loads = [Double](repeating: 0, count: 3)
        return getloadavg(&loads, 3) > 0 ? loads[0] : 0
    }

    /// The number of performance cores (every core on Macs without performance levels).
    public static var performanceCores: Int {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &value, &size, nil, 0) == 0, value > 0 { return Int(value) }
        return ProcessInfo.processInfo.activeProcessorCount
    }

    /// Whether more threads want to run than there are performance cores.
    public static var isBusy: Bool { loadAverage > Double(performanceCores) }

    /// A description for issue messages.
    public static var loadSummary: String { String(format: "load %.1f on %d performance cores", loadAverage, performanceCores) }

    /// The CPU time the calling thread used so far (independent of other threads' and processes'
    /// work, but not of the core it runs on).
    public static func threadCPUTime() -> Duration { .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID))) }

    /// The fastest of `runs` wall-clock measurements of `work`.
    public static func fastest(of runs: Int = 3, _ work: () throws -> Void) rethrows -> Duration {
        let clock = ContinuousClock()
        var best = Duration.seconds(Int64.max / 2)
        for _ in 0..<max(runs, 1) {
            let elapsed = try clock.measure(work)
            best = min(best, elapsed)
        }
        return best
    }
}

/// Checks `measured` against `budget` and `hardLimit` (see ``TimeBudget``).
public func expectWithinBudget(_ measured: Duration, budget: Duration, hardLimit: Duration, _ what: String,
                               sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(measured <= hardLimit, "\(what): \(measured), more than the hard limit of \(hardLimit)", sourceLocation: sourceLocation)
    let busy = TimeBudget.isBusy
    let summary = TimeBudget.loadSummary
    withKnownIssue(Comment(rawValue: "\(what) over budget on a busy machine (\(summary))"), isIntermittent: true, sourceLocation: sourceLocation) {
        #expect(measured <= budget, "\(what): \(measured) (budget \(budget); \(summary))", sourceLocation: sourceLocation)
    } when: {
        busy
    }
}
