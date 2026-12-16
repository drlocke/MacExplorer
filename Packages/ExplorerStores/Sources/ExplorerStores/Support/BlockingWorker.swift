import Foundation

/// Runs blocking work (file reads and writes, bookmark resolution, resource-value lookups) on a
/// private serial dispatch queue, never on the Swift cooperative pool (plan §4.4).
///
/// Private serial queues overcommit, global queues do not (INSIGHTS: under load, work submitted
/// to `DispatchQueue.global()` waited for seconds), so every store owns its own queue.
final class BlockingWorker: Sendable {
    private let queue: DispatchQueue

    /// A worker with its own serial queue.
    init(label: String, qos: DispatchQoS = .utility) {
        queue = DispatchQueue(label: label, qos: qos)
    }

    /// Runs `work` on the queue and returns its result to the awaiting task.
    func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    /// Runs throwing `work` on the queue.
    func runThrowing<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do { continuation.resume(returning: try work()) } catch { continuation.resume(throwing: error) }
            }
        }
    }

    /// Runs `work` on the queue and blocks the caller until it finished (quit, power off and
    /// synchronous launch paths only).
    func sync<T>(_ work: () throws -> T) rethrows -> T {
        try queue.sync(execute: work)
    }

    /// Schedules `work` on the queue after `delay`.
    func after(_ delay: Duration, _ work: @escaping @Sendable () -> Void) {
        let seconds = Double(delay.components.seconds) + Double(delay.components.attoseconds) / 1e18
        queue.asyncAfter(deadline: .now() + max(seconds, 0), execute: work)
    }
}
