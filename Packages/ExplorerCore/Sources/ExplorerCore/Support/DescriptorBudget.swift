import Foundation
import Synchronization

/// The central file descriptor budget (OPS-G019).
///
/// All subsystems draw descriptors from one budget, so no combination of tabs, watchers,
/// previews, archives and copies exhausts the process limit. With limit L each pool is its
/// share of L rounded down to a power of two: watchers 10 %, copy engine 40 %, previews and
/// thumbnails 5 %, archives 5 %; a reserve of 64 + 10 % of L is never handed out; the rest
/// (minus the descriptors open at launch) is the misc pool. Requests on an exhausted pool wait
/// in FIFO order and fail after the timeout (2 s) with `EMFILE` semantics
/// (``ExplorerError/Kind/tooManyOpenFiles``).
///
/// The accounting is pure (no descriptors are opened here); the app target injects the limit
/// after raising it (OPS-G018) and the launch baseline measured with `proc_pidinfo`.
public final class DescriptorBudget: Sendable {
    /// The descriptor pools.
    public enum Pool: String, Sendable, Hashable, CaseIterable {
        /// Directory watchers (identity watchers, FSEvents).
        case watchers
        /// The copy engine.
        case copyEngine
        /// Previews and thumbnails.
        case previews
        /// Archive readers and writers.
        case archives
        /// Everything else (sockets, logs).
        case misc
    }

    /// The pool sizes for a limit.
    public struct PoolSizes: Sendable, Hashable {
        /// The soft descriptor limit the sizes were computed for.
        public let limit: Int
        /// Directory watchers.
        public let watchers: Int
        /// The copy engine.
        public let copyEngine: Int
        /// Previews and thumbnails.
        public let previews: Int
        /// Archive readers and writers.
        public let archives: Int
        /// Never handed out (AppKit, logging, dyld, stores).
        public let reserve: Int
        /// Everything else.
        public let misc: Int

        /// The capacity of a pool.
        public func capacity(of pool: Pool) -> Int {
            switch pool {
            case .watchers: watchers
            case .copyEngine: copyEngine
            case .previews: previews
            case .archives: archives
            case .misc: misc
            }
        }
    }

    /// Usage of one pool.
    public struct Usage: Sendable, Hashable {
        /// Slots handed out.
        public let inUse: Int
        /// The pool size.
        public let capacity: Int
        /// Callers waiting for a slot.
        public let waiting: Int
    }

    /// The pool sizes of OPS-G019 for `limit` and a launch `baseline`.
    public static func poolSizes(forLimit limit: Int, baseline: Int = 0) -> PoolSizes {
        let limit = max(0, limit)
        func share(_ percent: Int) -> Int { floorPowerOfTwo(limit * percent / 100) }
        let watchers = share(10), copy = share(40), previews = share(5), archives = share(5)
        let reserve = 64 + limit / 10
        let misc = max(0, limit - reserve - watchers - copy - previews - archives - max(0, baseline))
        return PoolSizes(limit: limit, watchers: watchers, copyEngine: copy, previews: previews, archives: archives,
                         reserve: reserve, misc: misc)
    }

    static func floorPowerOfTwo(_ value: Int) -> Int {
        guard value >= 1 else { return 0 }
        var result = 1
        while result * 2 <= value { result *= 2 }
        return result
    }

    private struct Waiter {
        let id: UInt64
        let pool: Pool
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var inUse: [Pool: Int] = [:]
        var waiters: [Waiter] = []
        var nextID: UInt64 = 0
        /// Requests whose waiter is not registered yet, and those of them already cancelled.
        var pendingIDs: Set<UInt64> = []
        var cancelledIDs: Set<UInt64> = []
    }

    /// The pool sizes in effect.
    public let sizes: PoolSizes
    /// How long a request waits for a free slot before it fails.
    public let timeout: Duration
    private let state = Mutex(State())

    /// Creates a budget for the process descriptor `limit` with `baseline` descriptors open at launch.
    public init(limit: Int, baseline: Int = 0, timeout: Duration = .seconds(2)) {
        sizes = Self.poolSizes(forLimit: limit, baseline: baseline)
        self.timeout = timeout
    }

    /// Acquires one descriptor slot of `pool`, waiting in FIFO order up to ``timeout``.
    /// Throws ``ExplorerError`` (`tooManyOpenFiles`, `EMFILE`) on timeout and
    /// `CancellationError` when the task is cancelled while waiting.
    public func acquire(_ pool: Pool) async throws -> DescriptorToken {
        if tryAcquireSlot(pool) { return DescriptorToken(pool: pool, budget: self) }
        guard sizes.capacity(of: pool) > 0 else { throw Self.exhausted() }
        let id = state.withLock { state -> UInt64 in
            state.nextID += 1
            state.pendingIDs.insert(state.nextID)
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                enum Registration { case granted, cancelled, waiting }
                let registration = state.withLock { state -> Registration in
                    state.pendingIDs.remove(id)
                    if state.cancelledIDs.remove(id) != nil || Task.isCancelled { return .cancelled }
                    let capacity = sizes.capacity(of: pool)
                    if state.waiters.allSatisfy({ $0.pool != pool }), state.inUse[pool, default: 0] < capacity {
                        state.inUse[pool, default: 0] += 1
                        return .granted
                    }
                    state.waiters.append(Waiter(id: id, pool: pool, continuation: continuation))
                    return .waiting
                }
                switch registration {
                case .granted:
                    continuation.resume()
                    return
                case .cancelled:
                    continuation.resume(throwing: CancellationError())
                    return
                case .waiting:
                    break
                }
                let timeout = timeout
                Task { [weak self] in
                    try? await Task.sleep(for: timeout)
                    self?.fail(waiter: id, with: Self.exhausted())
                }
            }
        } onCancel: {
            if !fail(waiter: id, with: CancellationError()) {
                state.withLock { state in
                    if state.pendingIDs.contains(id) { state.cancelledIDs.insert(id) }
                }
            }
        }
        return DescriptorToken(pool: pool, budget: self)
    }

    /// Acquires a slot without waiting, `nil` when the pool is exhausted.
    public func tryAcquire(_ pool: Pool) -> DescriptorToken? {
        tryAcquireSlot(pool) ? DescriptorToken(pool: pool, budget: self) : nil
    }

    /// The usage of every pool.
    public func usage() -> [Pool: Usage] {
        state.withLock { state in
            Dictionary(uniqueKeysWithValues: Pool.allCases.map { pool in
                (pool, Usage(inUse: state.inUse[pool, default: 0], capacity: sizes.capacity(of: pool),
                             waiting: state.waiters.filter { $0.pool == pool }.count))
            })
        }
    }

    /// The number of slots of `pool` in use.
    public func inUse(_ pool: Pool) -> Int { state.withLock { $0.inUse[pool, default: 0] } }

    private func tryAcquireSlot(_ pool: Pool) -> Bool {
        state.withLock { state in
            guard state.waiters.allSatisfy({ $0.pool != pool }), state.inUse[pool, default: 0] < sizes.capacity(of: pool) else {
                return false
            }
            state.inUse[pool, default: 0] += 1
            return true
        }
    }

    /// Returns a slot; hands it directly to the oldest waiter of the pool (FIFO).
    func release(_ pool: Pool) {
        let next = state.withLock { state -> CheckedContinuation<Void, any Error>? in
            if let index = state.waiters.firstIndex(where: { $0.pool == pool }) {
                return state.waiters.remove(at: index).continuation
            }
            state.inUse[pool] = max(0, state.inUse[pool, default: 0] - 1)
            return nil
        }
        next?.resume()
    }

    /// Fails a registered waiter; returns whether the waiter was found.
    @discardableResult
    private func fail(waiter id: UInt64, with error: any Error) -> Bool {
        let continuation = state.withLock { state -> CheckedContinuation<Void, any Error>? in
            guard let index = state.waiters.firstIndex(where: { $0.id == id }) else { return nil }
            return state.waiters.remove(at: index).continuation
        }
        continuation?.resume(throwing: error)
        return continuation != nil
    }

    private static func exhausted() -> ExplorerError {
        ExplorerError.posix(EMFILE)
    }
}

/// One descriptor slot of a ``DescriptorBudget`` pool. The slot is returned when the token
/// ends its lifetime (`deinit`); it cannot be copied, so a slot is released exactly once.
public struct DescriptorToken: ~Copyable, Sendable {
    /// The pool the slot belongs to.
    public let pool: DescriptorBudget.Pool
    private let budget: DescriptorBudget

    init(pool: DescriptorBudget.Pool, budget: DescriptorBudget) {
        self.pool = pool
        self.budget = budget
    }

    /// Returns the slot now (equivalent to ending the token's lifetime).
    public consuming func release() {}

    deinit {
        budget.release(pool)
    }
}
