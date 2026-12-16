import ExplorerCore
import Foundation

/// The model's signposts (VIEWS-G285): Core's `PerformanceSignposts` (subsystem
/// `de.macexplorer`, category Performance; free while nothing records them) plus a recorder
/// that tests switch on to check which intervals and events the model emits.
public nonisolated enum ModelSignposts {
    /// Records the model's signposts while ``isRecording`` is on (tests, diagnostics).
    public final class Recorder: @unchecked Sendable {
        // @unchecked: every access goes through `lock`.
        private let lock = NSLock()
        private var recording = false
        private var recorded: [String] = []

        /// Whether signposts are recorded.
        public var isRecording: Bool {
            get { lock.withLock { recording } }
            set { lock.withLock { recording = newValue } }
        }

        /// The recorded signposts in order: "begin Navigate …", "end Navigate …", "event JobCancelled …".
        public var entries: [String] { lock.withLock { recorded } }

        /// Forgets the recorded signposts.
        public func reset() { lock.withLock { recorded.removeAll() } }

        func record(_ entry: @autoclosure () -> String) {
            lock.withLock {
                guard recording else { return }
                recorded.append(entry())
            }
        }
    }

    /// An interval in progress.
    public struct Token: Sendable {
        let token: PerformanceSignposts.IntervalToken
        let message: String
    }

    /// The recorder.
    public static let recorder = Recorder()

    /// Begins an interval.
    public static func begin(_ interval: PerformanceSignposts.Interval, _ message: String = "") -> Token {
        recorder.record("begin \(interval.rawValue) \(message)")
        return Token(token: PerformanceSignposts.begin(interval, message), message: message)
    }

    /// Ends an interval.
    public static func end(_ token: Token, _ message: String = "") {
        PerformanceSignposts.end(token.token, message)
        recorder.record("end \(token.token.interval.rawValue) \(token.message) \(message)")
    }

    /// Measures `body` as one interval.
    public static func measure<T>(_ interval: PerformanceSignposts.Interval, _ message: String = "", _ body: () -> T) -> T {
        let token = begin(interval, message)
        defer { end(token) }
        return body()
    }

    /// Emits an event.
    public static func emit(_ event: PerformanceSignposts.Event, _ message: String = "") {
        PerformanceSignposts.emit(event, message)
        recorder.record("event \(event.rawValue) \(message)")
    }

    /// Checks a measured value (milliseconds) against its budget; exceeding it emits
    /// `BudgetExceeded` (and a fault in Debug builds).
    @discardableResult
    public static func checkBudget(_ name: String, milliseconds: Double, limit: Double) -> Bool {
        let tolerance = PerformanceSignposts.tolerance()
        let within = PerformanceSignposts.checkBudget(name, value: milliseconds, limit: limit * tolerance)
        if !within { recorder.record("event BudgetExceeded \(name)") }
        return within
    }
}
