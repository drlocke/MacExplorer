import AppKit
import Darwin
import ExplorerCore
import Foundation

/// The launch, window and tab budgets of VIEWS-G222 (D-63): `Launch` (process start → the first
/// frame of the first window), `WindowOpen` (a browser window is assembled → its first frame) and
/// `TabOpen` (a tab's view is installed → its first frame) are signpost intervals of
/// `PerformanceSignposts`; each measurement is checked against its budget, which emits
/// `BudgetExceeded` and, in Debug builds, logs a fault.
///
/// The first frame is the end of the main run-loop turn after the window was displayed (the
/// Core Animation commit of that turn).
enum LaunchInstrumentation {
    /// The budgets in milliseconds (the VIEWS-G222 table; Release on the reference machine).
    enum Budget {
        /// Cold launch to the first frame.
        static let launch: Double = 1_000
        /// Warm launch (the app's code and data in the file cache) to the first frame.
        static let warmLaunch: Double = 400
        /// A new window without a spare.
        static let windowOpen: Double = 300
        /// A new window shown from the prepared spare (VIEWS-G221).
        static let windowOpenWithSpare: Double = 150
        /// A new or reactivated tab.
        static let tabOpen: Double = 100
    }

    /// One budget check (tests read them).
    struct Measurement: Hashable {
        /// The interval.
        var interval: PerformanceSignposts.Interval
        /// The measured milliseconds.
        var milliseconds: Double
        /// The budget in milliseconds.
        var budget: Double
        /// Whether it stayed within the budget.
        var isWithinBudget: Bool { milliseconds <= budget }
    }

    /// The measurements so far (newest last, at most 200).
    private(set) static var measurements: [Measurement] = []
    /// Called with every measurement (tests).
    static var onMeasurement: ((Measurement) -> Void)?
    /// A delay injected before a first frame is taken (tests force a budget fault with it).
    static var injectedDelay: Duration?

    private static var launchToken: PerformanceSignposts.IntervalToken?
    private static var launchEnded = false

    /// The time the process started (`sysctl` `KERN_PROC_PID`), `nil` when unavailable.
    nonisolated static func processStartDate(pid: pid_t = getpid()) -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        guard start.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
    }

    /// Begins the `Launch` interval (`main.swift`, before `NSApplication.run()`).
    static func beginLaunch() {
        guard launchToken == nil, !launchEnded else { return }
        launchToken = PerformanceSignposts.begin(.launch)
    }

    /// The first window of the launch was shown: the `Launch` interval ends with its first frame
    /// and is checked against the cold-launch budget, measured from the process start.
    static func launchWindowShown(_ window: NSWindow?) {
        guard !launchEnded else { return }
        launchEnded = true
        let token = launchToken
        launchToken = nil
        afterFirstFrame(of: window) {
            if let token { PerformanceSignposts.end(token, "first frame") }
            guard let start = processStartDate() else { return }
            record(.launch, milliseconds: Date().timeIntervalSince(start) * 1000, budget: Budget.launch)
        }
    }

    /// Measures a window from its assembly (or, for a spare hit, from the trigger) to its first
    /// frame (`WindowOpen`, labelled "spare hit" or "spare miss"; VIEWS-G221).
    static func measureWindowOpen(_ window: NSWindow?, started: ContinuousClock.Instant, token: PerformanceSignposts.IntervalToken, spareHit: Bool = false) {
        afterFirstFrame(of: window) {
            PerformanceSignposts.end(token, spareHit ? "spare hit" : "spare miss")
            record(.windowOpen, milliseconds: milliseconds(since: started), budget: spareHit ? Budget.windowOpenWithSpare : Budget.windowOpen)
        }
    }

    /// Measures a tab from the installation of its view to its first frame (`TabOpen`).
    static func measureTabOpen(_ window: NSWindow?, started: ContinuousClock.Instant, token: PerformanceSignposts.IntervalToken) {
        afterFirstFrame(of: window) {
            PerformanceSignposts.end(token)
            record(.tabOpen, milliseconds: milliseconds(since: started), budget: Budget.tabOpen)
        }
    }

    /// Runs `body` after the window's next frame: it is displayed now and the main run loop
    /// finishes the turn (its Core Animation commit) first.
    private static func afterFirstFrame(of window: NSWindow?, _ body: @escaping () -> Void) {
        window?.displayIfNeeded()
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let delay = injectedDelay {
                    // A deliberately slow frame (tests): the main thread is busy for `delay`.
                    let until = ContinuousClock.now.advanced(by: delay)
                    while ContinuousClock.now < until {}
                }
                body()
            }
        }
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Double {
        let elapsed = ContinuousClock.now - start
        return Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
    }

    /// Checks a measurement against its budget (a fault in Debug builds when exceeded).
    private static func record(_ interval: PerformanceSignposts.Interval, milliseconds: Double, budget: Double) {
        let measurement = Measurement(interval: interval, milliseconds: milliseconds, budget: budget)
        PerformanceSignposts.checkBudget(interval.rawValue, value: milliseconds, limit: budget)
        measurements.append(measurement)
        if measurements.count > 200 { measurements.removeFirst(measurements.count - 200) }
        onMeasurement?(measurement)
    }
}
