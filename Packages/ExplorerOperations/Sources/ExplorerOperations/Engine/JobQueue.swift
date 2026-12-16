import Dispatch
import ExplorerCore
import Foundation
import Synchronization

/// The private serial worker of one job (OPS-043, plan §4.4).
///
/// Every blocking system call of a job (`fcopyfile`, `renameatx_np`, `unlinkat`, `fsync`,
/// resource-value reads) runs here, never on the Swift cooperative pool and never on a global
/// dispatch queue (global queues do not overcommit, INSIGHTS.md). A job's worker runs
/// synchronously from start to end and reaches async services (conflict and error delegates,
/// questions) through ``blockingAwait(isCancelled:_:)``, which blocks only this thread.
///
/// The work runs on a dedicated `Thread` with a large stack instead of a dispatch queue: the
/// descriptor-relative walks recurse once per folder level, and trees deeper than `PATH_MAX`
/// (OPS-057) overflow the 512 KiB stack of dispatch worker threads. The thread ends after a short
/// idle time and starts again on demand.
final class JobQueue: Sendable {
    /// The stack of a worker thread: room for tens of thousands of folder levels (only touched
    /// pages use memory).
    static let stackSize = 64 << 20
    /// How long an idle worker thread waits for more work before it ends.
    static let idleTimeout: TimeInterval = 5

    private struct State {
        var items: [@Sendable () -> Void] = []
        var hasThread = false
    }

    let label: String
    private let state = Mutex(State())
    private let signal = DispatchSemaphore(value: 0)

    init(label: String) {
        self.label = "de.macexplorer.ops.\(label)"
    }

    /// Runs `body` on the worker thread and returns its result. A language forced for the calling
    /// task (``LocalizationOverride``) applies inside `body` too, so names and texts that a job
    /// generates follow the submitter's language.
    func run<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        let language = LocalizationOverride.language
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
            enqueue {
                LocalizationOverride.$language.withValue(language) {
                    do {
                        continuation.resume(returning: try body())
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }

    /// Runs a non-throwing `body` on the worker thread.
    func run<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        let language = LocalizationOverride.language
        return await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
            enqueue {
                LocalizationOverride.$language.withValue(language) { continuation.resume(returning: body()) }
            }
        }
    }

    /// Appends work; starts the thread when none is running.
    private func enqueue(_ item: @escaping @Sendable () -> Void) {
        let startsThread = state.withLock { state -> Bool in
            state.items.append(item)
            guard !state.hasThread else { return false }
            state.hasThread = true
            return true
        }
        signal.signal()
        guard startsThread else { return }
        let thread = Thread { [self] in self.work() }
        thread.name = label
        thread.stackSize = Self.stackSize
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// The thread's loop: runs the items in order and ends after the idle timeout.
    private func work() {
        while true {
            if signal.wait(timeout: .now() + Self.idleTimeout) == .timedOut {
                let ends = state.withLock { state -> Bool in
                    guard state.items.isEmpty else { return false }
                    state.hasThread = false
                    return true
                }
                if ends { return }
                continue
            }
            let item = state.withLock { state -> (@Sendable () -> Void)? in
                state.items.isEmpty ? nil : state.items.removeFirst()
            }
            if let item { autoreleasepool { item() } }
        }
    }
}

/// Runs an async operation from a blocking worker thread and waits for its result.
///
/// The operation runs in its own task on the cooperative pool; the calling thread (a job's
/// private queue, never a pool thread) waits on a semaphore. When `isCancelled` turns true while
/// waiting, the task is cancelled and `CancellationError` is thrown at once: delegates that show
/// a sheet are expected to dismiss it when their task is cancelled.
func blockingAwait<T: Sendable>(
    isCancelled: @escaping @Sendable () -> Bool,
    _ operation: @escaping @Sendable () async throws -> T
) throws -> T {
    let result = Mutex<Result<T, any Error>?>(nil)
    let semaphore = DispatchSemaphore(value: 0)
    let task = Task {
        let value: Result<T, any Error>
        do {
            value = .success(try await operation())
        } catch {
            value = .failure(error)
        }
        result.withLock { $0 = value }
        semaphore.signal()
    }
    while semaphore.wait(timeout: .now() + .milliseconds(100)) == .timedOut {
        if isCancelled() {
            task.cancel()
            throw CancellationError()
        }
    }
    guard let value = result.withLock({ $0 }) else { throw CancellationError() }
    return try value.get()
}

/// Sleeps the calling (blocking) thread, waking early when `isCancelled` turns true.
/// Returns `false` when it was cancelled.
@discardableResult
func blockingSleep(_ duration: Duration, isCancelled: () -> Bool) -> Bool {
    let deadline = ContinuousClock.now + duration
    while ContinuousClock.now < deadline {
        if isCancelled() { return false }
        let remaining = deadline - ContinuousClock.now
        let step = min(remaining, .milliseconds(50))
        let (seconds, attoseconds) = step.components
        let microseconds = max(0, seconds * 1_000_000 + attoseconds / 1_000_000_000_000)
        usleep(useconds_t(microseconds))
    }
    return !isCancelled()
}

/// Runs a job's blocking worker on a private queue of its own (OPS-043).
func runBlockingJob(_ label: String, context: any OperationContext, _ body: @escaping @Sendable () throws -> OperationOutcome) async throws -> OperationOutcome {
    let queue = JobQueue(label: "\(label).\(context.jobID.uuidString)")
    return try await queue.run(body)
}
