import Foundation
import Synchronization

/// Delivers store changes to any number of subscribers (every window observes the same store,
/// so a pin added in one window appears in all of them at once, PANE-006).
///
/// Each call of ``stream(initial:)`` returns an independent `AsyncStream`. Snapshot streams keep
/// only the newest value for slow consumers (`.bufferingNewest(1)`): a consumer always ends up
/// with the latest state and never processes stale intermediate states.
final class ChangeBroadcaster<Value: Sendable>: Sendable {
    private let continuations = Mutex<[UUID: AsyncStream<Value>.Continuation]>([:])
    private let bufferingPolicy: AsyncStream<Value>.Continuation.BufferingPolicy

    /// A broadcaster; `keepsAllValues` switches from newest-only to unbounded buffering (for
    /// event streams whose every element matters).
    init(keepsAllValues: Bool = false) {
        bufferingPolicy = keepsAllValues ? .unbounded : .bufferingNewest(1)
    }

    /// A new subscription. `initial` is delivered first, so a subscriber never misses the state
    /// between reading a snapshot and subscribing.
    func stream(initial: Value? = nil) -> AsyncStream<Value> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Value>.makeStream(bufferingPolicy: bufferingPolicy)
        continuation.onTermination = { [weak self] _ in
            self?.continuations.withLock { _ = $0.removeValue(forKey: id) }
        }
        if let initial { continuation.yield(initial) }
        continuations.withLock { $0[id] = continuation }
        return stream
    }

    /// Delivers `value` to every subscriber.
    func yield(_ value: Value) {
        let targets = continuations.withLock { Array($0.values) }
        for continuation in targets { continuation.yield(value) }
    }

    /// The number of active subscriptions.
    var subscriberCount: Int { continuations.withLock { $0.count } }

    /// Ends every subscription.
    func finish() {
        let targets = continuations.withLock { current -> [AsyncStream<Value>.Continuation] in
            let all = Array(current.values)
            current.removeAll()
            return all
        }
        for continuation in targets { continuation.finish() }
    }

    deinit {
        let targets = continuations.withLock { Array($0.values) }
        for continuation in targets { continuation.finish() }
    }
}
