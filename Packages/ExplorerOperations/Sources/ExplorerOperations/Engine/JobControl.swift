import ExplorerCore
import Foundation
import Synchronization

/// Pause and cancellation state of one job (OPS-044).
///
/// Readable from every thread: the async ``checkpoint()`` suspends while paused, the blocking
/// ``waitWhilePausedBlocking()`` (copyfile callbacks, worker loops on the job's private queue)
/// waits on a condition variable. Cancellation wakes both and is permanent.
final class JobControl: Sendable {
    private struct State {
        var isPaused = false
        var isCancelled = false
        var waiters: [UUID: CheckedContinuation<Void, any Error>] = [:]
        var onCancel: [@Sendable () -> Void] = []
    }

    private let state = Mutex(State())
    private let condition = NSCondition()

    var isPaused: Bool { state.withLock { $0.isPaused } }
    var isCancelled: Bool { state.withLock { $0.isCancelled } }

    /// Pauses after the current block.
    func pause() {
        state.withLock { if !$0.isCancelled { $0.isPaused = true } }
    }

    /// Resumes a paused job.
    func resume() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, any Error>] in
            state.isPaused = false
            let waiting = Array(state.waiters.values)
            state.waiters.removeAll()
            return waiting
        }
        for waiter in waiters { waiter.resume() }
        broadcast()
    }

    /// Cancels the job; permanent.
    func cancel() {
        let (waiters, handlers) = state.withLock { state -> ([CheckedContinuation<Void, any Error>], [@Sendable () -> Void]) in
            guard !state.isCancelled else { return ([], []) }
            state.isCancelled = true
            state.isPaused = false
            let waiting = Array(state.waiters.values)
            state.waiters.removeAll()
            let handlers = state.onCancel
            state.onCancel.removeAll()
            return (waiting, handlers)
        }
        for waiter in waiters { waiter.resume(throwing: CancellationError()) }
        for handler in handlers { handler() }
        broadcast()
    }

    /// Registers a handler that runs once when the job is cancelled (immediately when it
    /// already is).
    func onCancel(_ handler: @escaping @Sendable () -> Void) {
        let runNow = state.withLock { state -> Bool in
            if state.isCancelled { return true }
            state.onCancel.append(handler)
            return false
        }
        if runNow { handler() }
    }

    /// Suspends while paused; throws `CancellationError` once cancelled.
    func checkpoint() async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let action = state.withLock { state -> Int in
                    if state.isCancelled { return 1 }
                    if !state.isPaused { return 0 }
                    state.waiters[id] = continuation
                    return 2
                }
                switch action {
                case 0: continuation.resume()
                case 1: continuation.resume(throwing: CancellationError())
                default: break
                }
            }
        } onCancel: {
            let waiter = state.withLock { $0.waiters.removeValue(forKey: id) }
            waiter?.resume(throwing: CancellationError())
        }
    }

    /// Blocks the calling thread while paused; throws `CancellationError` once cancelled.
    func waitWhilePausedBlocking() throws {
        if isCancelled { throw CancellationError() }
        guard isPaused else { return }
        condition.lock()
        defer { condition.unlock() }
        while true {
            let (paused, cancelled) = state.withLock { ($0.isPaused, $0.isCancelled) }
            if cancelled { throw CancellationError() }
            if !paused { return }
            _ = condition.wait(until: Date(timeIntervalSinceNow: 0.25))
        }
    }

    private func broadcast() {
        condition.lock()
        condition.broadcast()
        condition.unlock()
    }
}
