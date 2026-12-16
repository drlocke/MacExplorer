import Foundation
import Observation

/// Bridges `@Observable` models to AppKit views (plan §4.4).
///
/// The tracker runs its `update` closure once at ``start()`` and records every observable
/// property the closure reads (`withObservationTracking`). When any of them changes, the update
/// is scheduled for the next main run-loop turn — several changes in one turn cause one update —
/// and the closure runs again, re-registering whatever it reads this time (conditional reads are
/// tracked correctly). ``invalidate()`` (or releasing the tracker) stops it.
///
/// ```swift
/// tracker = ObservationTracker { [weak self] in
///     guard let self else { return }
///     rowHeight = metrics(for: textScale.factor).detailsRowHeight()
/// }
/// tracker.start()
/// ```
///
/// Observation's change callback fires synchronously on the mutating thread during `willSet`;
/// the tracker never touches the view there. It hops to the main queue, so models may also be
/// mutated from other isolation domains.
@MainActor
public final class ObservationTracker {
    private let update: @MainActor () -> Void
    private var isRunning = false
    private var isScheduled = false
    private var generation = 0

    /// The number of times the update ran (diagnostics and tests).
    public private(set) var updateCount = 0

    /// A tracker for `update`; call ``start()`` to run it.
    public init(_ update: @escaping @MainActor () -> Void) {
        self.update = update
    }

    /// Creates and starts a tracker.
    public static func track(_ update: @escaping @MainActor () -> Void) -> ObservationTracker {
        let tracker = ObservationTracker(update)
        tracker.start()
        return tracker
    }

    /// Runs the update now and starts observing what it reads. Calling it again while running
    /// does nothing.
    public func start() {
        guard !isRunning else { return }
        isRunning = true
        run()
    }

    /// Stops observing; pending updates are dropped.
    public func invalidate() {
        isRunning = false
        isScheduled = false
        generation += 1
    }

    /// Whether the tracker observes.
    public var isActive: Bool { isRunning }

    /// Runs the update immediately (for example after the view moved to a window) and
    /// re-registers the observation.
    public func updateNow() {
        guard isRunning else { return }
        isScheduled = false
        run()
    }

    private func run() {
        generation += 1
        let current = generation
        let box = TrackerBox(self, generation: current)
        updateCount += 1
        withObservationTracking({ update() }, onChange: Self.changeHandler(box))
    }

    fileprivate func scheduleUpdate(generation expected: Int) {
        guard isRunning, expected == generation, !isScheduled else { return }
        isScheduled = true
        let box = TrackerBox(self, generation: expected)
        Self.enqueueOnMain(box)
    }

    fileprivate func performScheduledUpdate(generation expected: Int) {
        guard isRunning, isScheduled, expected == generation else { return }
        isScheduled = false
        run()
    }

    /// The change callback, formed outside the main actor: Observation may call it on any thread.
    private nonisolated static func changeHandler(_ box: TrackerBox) -> @Sendable () -> Void {
        { box.changeObserved() }
    }

    private nonisolated static func enqueueOnMain(_ box: TrackerBox) {
        DispatchQueue.main.async { box.runScheduledUpdate() }
    }
}

/// A weak, sendable reference to a tracker that is only dereferenced on the main thread.
private nonisolated final class TrackerBox: @unchecked Sendable {
    // Written once in init; `tracker` is read only on the main thread.
    private weak var tracker: ObservationTracker?
    private let generation: Int

    @MainActor
    init(_ tracker: ObservationTracker, generation: Int) {
        self.tracker = tracker
        self.generation = generation
    }

    func changeObserved() {
        let generation = generation
        if Thread.isMainThread {
            MainActor.assumeIsolated { tracker?.scheduleUpdate(generation: generation) }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.tracker?.scheduleUpdate(generation: generation) }
            }
        }
    }

    func runScheduledUpdate() {
        let generation = generation
        MainActor.assumeIsolated { tracker?.performScheduledUpdate(generation: generation) }
    }
}
