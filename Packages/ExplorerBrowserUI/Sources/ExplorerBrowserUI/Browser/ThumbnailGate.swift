import ExplorerPreview
import Foundation
import Synchronization

/// Holds a tab's thumbnail requests while the tab is not in the foreground (TABS-G12) and limits
/// how many run at once (TABS-G15: one under thermal pressure or critical memory pressure).
///
/// The views of a warm tab (the active tab of a minimized or occluded window, a cached
/// background tab) stay in their window, so their icon views keep loading. The gate sits between
/// those views and the thumbnail service (in the tab's ``VirtualItemImageProvider``):
///
/// - While it is closed, no request reaches the service; requests wait at the gate.
/// - Closing it cancels the requests that are running (the service drops a job whose waiters
///   are gone) and puts them back in the queue.
/// - Opening it lets the waiting requests run, so the visible items get their thumbnails again
///   without any view being reconfigured.
/// - At most ``limit`` requests run at the same time; the others wait in arrival order.
/// - A request whose task is cancelled (cell reuse, a released view) returns at once with
///   `.unavailable(.cancelled)`, whether it waits or runs.
///
/// The browser view controller opens the gate while `TabModel.activityTier` is `.foreground`
/// and sets the limit from `ResourcePolicy.thumbnailConcurrency`.
nonisolated final class ThumbnailGate: Sendable {
    /// The default number of requests that run at once (`ResourcePolicy.thumbnailConcurrency`).
    static let defaultLimit = 4

    private struct State {
        var isOpen = true
        var limit = ThumbnailGate.defaultLimit
        var nextID: UInt64 = 0
        /// Requests waiting for the gate to open or for a free slot, in arrival order.
        var queue: [(id: UInt64, continuation: CheckedContinuation<Void, Never>)] = []
        /// Requests given a slot while they waited (they start next).
        var admitted: Set<UInt64> = []
        /// Requests whose task was cancelled before they could wait.
        var cancelled: Set<UInt64> = []
        /// The slots taken: admitted and running requests.
        var slots = 0
        /// Requests passed to the provider, with the task that runs each.
        var running: [UInt64: Task<ThumbnailOutcome, Never>] = [:]
        /// Running requests stopped by the gate closing (they wait and run again).
        var interrupted: Set<UInt64> = []
        /// The most requests that ran at the same time (diagnostics and tests).
        var peakRunning = 0
        /// How many requests were passed to the provider (diagnostics and tests).
        var forwarded = 0
        /// How many running requests the gate stopped (diagnostics and tests).
        var stopped = 0

        var hasFreeSlot: Bool { isOpen && slots < limit }
    }

    private let state = Mutex(State())

    /// A gate; open by default.
    init() {}

    /// Whether requests pass.
    var isOpen: Bool { state.withLock { $0.isOpen } }

    /// How many requests may run at once.
    var limit: Int { state.withLock { $0.limit } }

    /// The requests waiting now.
    var waitingCount: Int { state.withLock { $0.queue.count } }

    /// The requests running at the provider now.
    var runningCount: Int { state.withLock { $0.running.count } }

    /// The most requests that ran at the same time so far.
    var peakRunningCount: Int { state.withLock { $0.peakRunning } }

    /// How many requests reached the provider so far.
    var forwardedCount: Int { state.withLock { $0.forwarded } }

    /// How many running requests closing the gate stopped so far.
    var stoppedCount: Int { state.withLock { $0.stopped } }

    /// Opens or closes the gate. Closing cancels the running requests (they wait again);
    /// opening lets the waiting ones run.
    func setOpen(_ open: Bool) {
        let tasks = state.withLock { state -> [Task<ThumbnailOutcome, Never>] in
            guard state.isOpen != open else { return [] }
            state.isOpen = open
            guard !open else { return [] }
            state.interrupted.formUnion(state.running.keys)
            state.stopped += state.running.count
            return Array(state.running.values)
        }
        for task in tasks { task.cancel() }
        admitWaiters()
    }

    /// Sets how many requests run at once (at least one). Requests that run already finish; a
    /// higher limit lets waiting ones start.
    func setLimit(_ limit: Int) {
        state.withLock { $0.limit = max(1, limit) }
        admitWaiters()
    }

    /// Runs `request` once the gate is open and a slot is free; a closing gate stops it and runs
    /// it again when the gate opens.
    func run(_ request: @escaping @Sendable () async -> ThumbnailOutcome) async -> ThumbnailOutcome {
        while true {
            let id = state.withLock { state -> UInt64 in
                state.nextID &+= 1
                return state.nextID
            }
            guard await admit(id) else { return .unavailable(.cancelled) }
            let task = state.withLock { state -> Task<ThumbnailOutcome, Never>? in
                guard state.isOpen else {
                    // Closed again between the admission and the start: wait once more.
                    state.slots -= 1
                    return nil
                }
                let task = Task { await request() }
                state.running[id] = task
                state.forwarded += 1
                state.peakRunning = max(state.peakRunning, state.running.count)
                return task
            }
            guard let task else {
                admitWaiters()
                continue
            }
            let outcome = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
            let wasStopped = state.withLock { state -> Bool in
                state.running[id] = nil
                state.slots -= 1
                return state.interrupted.remove(id) != nil
            }
            admitWaiters()
            if wasStopped, !Task.isCancelled { continue }
            return outcome
        }
    }

    /// Waits for a slot; `false` when the calling task was cancelled first (no slot is held).
    private func admit(_ id: UInt64) async -> Bool {
        let immediate = state.withLock { state -> Bool in
            guard state.queue.isEmpty, state.hasFreeSlot else { return false }
            state.slots += 1
            return true
        }
        if immediate {
            if Task.isCancelled {
                release()
                return false
            }
            return true
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let resumesNow = state.withLock { state -> Bool in
                    if state.cancelled.contains(id) { return true }
                    if state.queue.isEmpty, state.hasFreeSlot {
                        state.slots += 1
                        state.admitted.insert(id)
                        return true
                    }
                    state.queue.append((id, continuation))
                    return false
                }
                if resumesNow { continuation.resume() }
            }
        } onCancel: {
            let waiter = state.withLock { state -> CheckedContinuation<Void, Never>? in
                state.cancelled.insert(id)
                guard let index = state.queue.firstIndex(where: { $0.id == id }) else { return nil }
                return state.queue.remove(at: index).continuation
            }
            waiter?.resume()
        }
        let admitted = state.withLock { state -> Bool in
            state.cancelled.remove(id)
            return state.admitted.remove(id) != nil
        }
        guard admitted else { return false }
        if Task.isCancelled {
            release()
            return false
        }
        return true
    }

    /// Gives back a slot that was never used.
    private func release() {
        state.withLock { $0.slots -= 1 }
        admitWaiters()
    }

    /// Gives the free slots to the waiting requests, in arrival order.
    private func admitWaiters() {
        let resumed = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            var resumed: [CheckedContinuation<Void, Never>] = []
            while state.hasFreeSlot, !state.queue.isEmpty {
                let next = state.queue.removeFirst()
                state.slots += 1
                state.admitted.insert(next.id)
                resumed.append(next.continuation)
            }
            return resumed
        }
        for continuation in resumed { continuation.resume() }
    }
}
