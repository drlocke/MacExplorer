import Foundation

/// A piece of deferred main-actor work that can be cancelled before it runs.
///
/// Returned by ``ModelScheduling/schedule(after:tolerance:_:)``. Cancelling after the work ran
/// has no effect.
public final class ScheduledWork {
    private var cancelHandler: (() -> Void)?
    /// Whether ``cancel()`` was called before the work ran.
    public private(set) var isCancelled = false

    /// A handle that runs `cancel` once when cancelled.
    public init(cancel: @escaping () -> Void) {
        cancelHandler = cancel
    }

    /// Cancels the work if it has not run yet.
    public func cancel() {
        guard !isCancelled else { return }
        isCancelled = true
        cancelHandler?()
        cancelHandler = nil
    }
}

/// The time source and timer factory of every model object.
///
/// All timing rules of the model (announcement throttling, the 0.5 s cut poll, the 2 s tier
/// demotion, the 300 ms "Working on it…" watchdog, debounces) go through this protocol, so tests
/// inject a `ManualScheduler` (ExplorerModelTestSupport) and advance time deterministically. Production code uses
/// ``SystemScheduler``.
public protocol ModelScheduling: AnyObject {
    /// Monotonic seconds (uptime); only differences are meaningful.
    var now: TimeInterval { get }
    /// The wall-clock date (dates in history, notifications, relative date buckets).
    var date: Date { get }
    /// Runs `action` on the main actor after `delay` seconds unless cancelled. `tolerance` is the
    /// allowed leeway (TABS-G12: at least 10 % for periodic work, so App Nap can coalesce timers).
    @discardableResult
    func schedule(after delay: TimeInterval, tolerance: TimeInterval?, _ action: @escaping @MainActor () -> Void) -> ScheduledWork
}

extension ModelScheduling {
    /// Runs `action` after `delay` seconds with a 10 % leeway.
    @discardableResult
    public func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> ScheduledWork {
        schedule(after: delay, tolerance: max(delay * 0.1, 0.001), action)
    }
}

/// The production scheduler: `Task.sleep` on the main actor with the requested tolerance.
public final class SystemScheduler: ModelScheduling {
    /// The shared instance.
    public static let shared = SystemScheduler()

    /// A scheduler.
    public init() {}

    public var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    public var date: Date { Date() }

    @discardableResult
    public func schedule(after delay: TimeInterval, tolerance: TimeInterval?, _ action: @escaping @MainActor () -> Void) -> ScheduledWork {
        let clampedDelay = max(0, delay)
        let task = Task { @MainActor in
            do {
                if let tolerance {
                    try await Task.sleep(for: .seconds(clampedDelay), tolerance: .seconds(max(0, tolerance)))
                } else {
                    try await Task.sleep(for: .seconds(clampedDelay))
                }
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            action()
        }
        return ScheduledWork { task.cancel() }
    }
}

/// A repeating timer built on a ``ModelScheduling``: fires every `interval` until stopped.
///
/// Used for the cut-state poll (OPS-003), network folder polling (TABS-G12) and similar
/// periodic work; nothing is scheduled while it is stopped, so an idle app can enter App Nap.
public final class RepeatingTimer {
    private let scheduler: any ModelScheduling
    private var pending: ScheduledWork?
    private let action: @MainActor () -> Void
    /// The time between two firings.
    public var interval: TimeInterval {
        didSet { if isRunning { restart() } }
    }

    /// A stopped timer.
    public init(scheduler: any ModelScheduling, interval: TimeInterval, action: @escaping @MainActor () -> Void) {
        self.scheduler = scheduler
        self.interval = interval
        self.action = action
    }

    /// Whether the timer is running.
    public var isRunning: Bool { pending != nil }

    /// Starts the timer (no effect while running).
    public func start() {
        guard pending == nil else { return }
        scheduleNext()
    }

    /// Stops the timer.
    public func stop() {
        pending?.cancel()
        pending = nil
    }

    private func restart() {
        stop()
        start()
    }

    private func scheduleNext() {
        pending = scheduler.schedule(after: interval) { [weak self] in
            guard let self, self.pending != nil else { return }
            self.pending = nil
            self.scheduleNext()
            self.action()
        }
    }
}

/// Runs `body` at most once per `delay`: calls during the wait replace the pending body
/// (debounce with the latest value).
public final class Debouncer {
    private let scheduler: any ModelScheduling
    private var pending: ScheduledWork?
    /// The quiet period.
    public let delay: TimeInterval

    /// A debouncer.
    public init(scheduler: any ModelScheduling, delay: TimeInterval) {
        self.scheduler = scheduler
        self.delay = delay
    }

    /// Whether a call is pending.
    public var isPending: Bool { pending != nil }

    /// Schedules `body` after the quiet period, replacing a pending call.
    public func call(_ body: @escaping @MainActor () -> Void) {
        pending?.cancel()
        pending = scheduler.schedule(after: delay) { [weak self] in
            self?.pending = nil
            body()
        }
    }

    /// Drops a pending call.
    public func cancel() {
        pending?.cancel()
        pending = nil
    }
}
