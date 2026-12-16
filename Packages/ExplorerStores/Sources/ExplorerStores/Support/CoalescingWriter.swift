import Foundation
import Synchronization

/// Coalesces ("debounces") saves that do not go to a ``DocumentFile`` (the `settings.v1`
/// document in `UserDefaults`, Appendix B §B.5.1: writes coalesced 0.3 s, flushed on quit).
///
/// The first change schedules one write after the interval on the writer's private serial
/// queue; later changes within that window join it, so a burst of changes costs one write and
/// no change waits longer than the interval.
final class CoalescingWriter: Sendable {
    private struct State {
        var action: (@Sendable () -> Void)?
        var isScheduled = false
        var generation = 0
        var writeCount = 0
    }

    let worker: BlockingWorker
    private let interval: Duration
    private let state = Mutex(State())

    init(label: String, interval: Duration) {
        worker = BlockingWorker(label: label)
        self.interval = interval
    }

    /// The number of performed writes (tests).
    var writeCount: Int { state.withLock { $0.writeCount } }

    /// Whether a write waits for the interval.
    var hasPendingWrite: Bool { state.withLock { $0.action != nil } }

    /// Records that a write is needed; `action` performs it (the newest action wins).
    func schedule(_ action: @escaping @Sendable () -> Void) {
        let generation = state.withLock { state -> Int? in
            state.action = action
            guard !state.isScheduled else { return nil }
            state.isScheduled = true
            return state.generation
        }
        guard let generation else { return }
        worker.after(interval) { [self] in perform(ifGeneration: generation) }
    }

    private func perform(ifGeneration generation: Int? = nil) {
        let action = state.withLock { state -> (@Sendable () -> Void)? in
            if let generation, generation != state.generation { return nil }
            let action = state.action
            state.action = nil
            state.isScheduled = false
            state.generation &+= 1
            if action != nil { state.writeCount += 1 }
            return action
        }
        action?()
    }

    /// Performs a pending write now and waits for it.
    func flush() async {
        await worker.run { self.perform() }
    }

    /// Performs a pending write now, blocking the caller (`applicationWillTerminate`).
    func flushSynchronously() {
        worker.sync { perform() }
    }

    /// Drops a pending write.
    func cancel() {
        state.withLock { state in
            state.action = nil
            state.isScheduled = false
            state.generation &+= 1
        }
    }
}
