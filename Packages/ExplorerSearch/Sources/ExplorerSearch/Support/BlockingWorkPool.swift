import ExplorerCore
import Foundation
import Synchronization

/// A cooperative cancellation flag that synchronous work on dispatch queues checks between
/// steps (chunks, pages, entries).
final class CancellationFlag: Sendable {
    private let state = Atomic<Bool>(false)

    init() {}

    var isCancelled: Bool { state.load(ordering: .relaxed) }

    func cancel() { state.store(true, ordering: .relaxed) }
}

/// Runs blocking work (file reads, ImageIO, PDFKit, MDItem, SQLite) on a fixed set of private
/// serial dispatch queues and awaits the result.
///
/// Blocking calls must never run on the Swift cooperative pool (plan §4.4), and global dispatch
/// queues do not overcommit under load (INSIGHTS: platform); private serial queues do. Work is
/// distributed round-robin, so `width` bounds the parallelism of one pool.
///
/// Every job runs with the dataless-file I/O policy of the pool, by default
/// ``DatalessIOPolicy/doNotMaterialize``: no crawler, metadata, content or index read downloads a
/// cloud-only file (DEV-067). The policy is thread state, which is why jobs are synchronous.
final class BlockingWorkPool: Sendable {
    private let queues: [DispatchQueue]
    private let nextIndex = Mutex(0)
    private let policy: DatalessIOPolicy

    /// - Parameters:
    ///   - label: the queue label prefix (`de.macexplorer.search.<label>`).
    ///   - width: the number of serial queues (the maximum parallelism).
    ///   - policy: the dataless policy of every job.
    init(label: String, width: Int, qos: DispatchQoS = .utility, policy: DatalessIOPolicy = .doNotMaterialize) {
        let count = max(1, width)
        queues = (0..<count).map { DispatchQueue(label: "de.macexplorer.search.\(label).\($0)", qos: qos) }
        self.policy = policy
    }

    /// The dataless policy a job of this pool observes on its thread (DEV-067; tests, diagnostics).
    func workerPolicy() async -> DatalessIOPolicy {
        await perform { _ in DatalessIOPolicy.currentThread }
    }

    var width: Int { queues.count }

    private func nextQueue() -> DispatchQueue {
        let index = nextIndex.withLock { value -> Int in
            let current = value
            value = (value + 1) % queues.count
            return current
        }
        return queues[index]
    }

    /// Runs `body` on one of the queues. Task cancellation sets the flag handed to `body`, which
    /// should stop early; the call still waits for `body` to return.
    func run<T: Sendable>(_ body: @escaping @Sendable (CancellationFlag) throws -> T) async throws -> T {
        let flag = CancellationFlag()
        let queue = nextQueue()
        let policy = policy
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
                queue.async {
                    continuation.resume(with: Result { try withIOPolicy(policy) { try body(flag) } })
                }
            }
        } onCancel: {
            flag.cancel()
        }
    }

    /// Non-throwing variant of ``run(_:)``.
    func perform<T: Sendable>(_ body: @escaping @Sendable (CancellationFlag) -> T) async -> T {
        let flag = CancellationFlag()
        let queue = nextQueue()
        let policy = policy
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
                queue.async {
                    continuation.resume(returning: withIOPolicy(policy) { body(flag) })
                }
            }
        } onCancel: {
            flag.cancel()
        }
    }
}

/// Races an asynchronous operation against a timeout without waiting for the operation to
/// honor cancellation (AVFoundation loads on unreachable network files can stall).
enum AsyncTimeout {
    /// Returns the operation's result, or `nil` when `timeout` elapses first or the calling task
    /// is cancelled; the operation is cancelled in both cases.
    static func run<T: Sendable>(_ timeout: Duration, _ operation: @escaping @Sendable () async -> T) async -> T? {
        let gate = ResumeGate<T?>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
                gate.install(continuation)
                let work = Task {
                    let value = await operation()
                    gate.resume(value)
                }
                gate.onCancel { work.cancel() }
                Task {
                    try? await Task.sleep(for: timeout)
                    work.cancel()
                    gate.resume(nil)
                }
            }
        } onCancel: {
            gate.cancel()
            gate.resume(nil)
        }
    }
}

/// Resumes a continuation exactly once, from whichever side finishes first.
final class ResumeGate<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T, Never>?
        var pending: [T] = []
        var isDone = false
        var cancelHandlers: [@Sendable () -> Void] = []
        var isCancelled = false
    }

    private let state = Mutex(State())

    init() {}

    func install(_ continuation: CheckedContinuation<T, Never>) {
        let pending = state.withLock { state -> [T] in
            if state.isDone { return state.pending }
            state.continuation = continuation
            return []
        }
        if let value = pending.first { continuation.resume(returning: value) }
    }

    func resume(_ value: T) {
        let continuation = state.withLock { state -> CheckedContinuation<T, Never>? in
            guard !state.isDone else { return nil }
            state.isDone = true
            guard let continuation = state.continuation else {
                state.pending = [value]
                return nil
            }
            state.continuation = nil
            return continuation
        }
        continuation?.resume(returning: value)
    }

    func onCancel(_ handler: @escaping @Sendable () -> Void) {
        let runNow = state.withLock { state -> Bool in
            if state.isCancelled { return true }
            state.cancelHandlers.append(handler)
            return false
        }
        if runNow { handler() }
    }

    /// Runs the registered cancel handlers (the caller resumes the gate itself).
    func cancel() {
        let handlers = state.withLock { state -> [@Sendable () -> Void] in
            state.isCancelled = true
            defer { state.cancelHandlers.removeAll() }
            return state.cancelHandlers
        }
        for handler in handlers { handler() }
    }
}
