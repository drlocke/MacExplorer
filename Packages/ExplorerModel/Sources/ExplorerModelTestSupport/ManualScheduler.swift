import ExplorerModel
import Foundation

/// A ``ModelScheduling`` whose clock only moves when a test calls ``advance(by:)``: scheduled
/// work runs synchronously in time order, including work scheduled while advancing (announcement
/// throttles, the cut poll, tier demotion, watchdogs, debounces).
///
/// Part of the test-support API of ExplorerModel (also used by ExplorerCommands and the UI
/// packages' tests).
public final class ManualScheduler: ModelScheduling {
    private struct Entry {
        var id: Int
        var fireAt: TimeInterval
        var action: @MainActor () -> Void
    }

    /// The current monotonic time.
    public private(set) var now: TimeInterval
    /// The wall-clock date; advances together with ``now``.
    public var date: Date
    /// The number of work items that ran (timers that fired), for idle checks (TABS-G12).
    public private(set) var firedCount = 0
    private var entries: [Entry] = []
    private var counter = 0
    private var cancelled: Set<Int> = []

    /// A scheduler starting at `now` (uptime seconds) and `date`.
    public init(now: TimeInterval = 1_000, date: Date = Date(timeIntervalSinceReferenceDate: 800_000_000)) {
        self.now = now
        self.date = date
    }

    @discardableResult
    public func schedule(after delay: TimeInterval, tolerance: TimeInterval?, _ action: @escaping @MainActor () -> Void) -> ScheduledWork {
        counter += 1
        let id = counter
        entries.append(Entry(id: id, fireAt: now + max(0, delay), action: action))
        return ScheduledWork { [weak self] in
            self?.cancelled.insert(id)
            self?.entries.removeAll { $0.id == id }
        }
    }

    /// The number of pending (not cancelled) work items.
    public var pendingCount: Int { entries.count }

    /// The time of the next pending work, `nil` when nothing is pending.
    public var nextFireTime: TimeInterval? { entries.map(\.fireAt).min() }

    /// Moves the clock forward and runs every work item that is due, in order.
    public func advance(by seconds: TimeInterval) {
        let target = now + max(0, seconds)
        while let next = entries.filter({ $0.fireAt <= target }).min(by: { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }) {
            entries.removeAll { $0.id == next.id }
            guard !cancelled.contains(next.id) else { continue }
            let step = next.fireAt - now
            now = max(now, next.fireAt)
            date = date.addingTimeInterval(max(0, step))
            firedCount += 1
            next.action()
        }
        date = date.addingTimeInterval(target - now)
        now = target
    }

    /// Runs every pending work item (advancing to the last one).
    public func runAll(limit: Int = 10_000) {
        var runs = 0
        while let time = nextFireTime, runs < limit {
            advance(by: time - now)
            runs += 1
        }
    }
}
