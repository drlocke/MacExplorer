import ExplorerModelTestSupport
import Foundation
import Testing

/// Limits how many test cases of the fixture-based suites run at the same time.
///
/// Every ``ChromeFixture`` builds the Model's `FakeServices` on the main actor, which costs
/// about 170 ms in Debug builds (its key-equivalent table creates an `EffectiveShortcutResolver`
/// per catalog command). With all 400+ test cases started at once, the main actor's queue holds
/// hundreds of such jobs, so a test's continuations wait more than a minute and its 5-second
/// `eventuallyOnMain` deadlines expire. Admitting a few test cases at a time keeps the main
/// actor's queue short; the total run time stays the same.
///
/// Time-budget tests run exclusively (``LimitedConcurrencyTrait/exclusive``): they wait until no
/// other gated test runs and keep the others out while they measure the main thread.
actor TestConcurrencyGate {
    /// The gate of this test bundle.
    static let shared = TestConcurrencyGate(limit: 8)

    private let limit: Int
    private var running = 0
    private var exclusiveRunning = false
    private var waiters: [(exclusive: Bool, continuation: CheckedContinuation<Void, Never>)] = []

    init(limit: Int) {
        self.limit = limit
    }

    /// Waits for a slot (an exclusive one: for every slot).
    func enter(exclusive: Bool = false) async {
        if waiters.isEmpty, canEnter(exclusive: exclusive) {
            admit(exclusive: exclusive)
            return
        }
        await withCheckedContinuation { waiters.append((exclusive, $0)) }
    }

    /// Frees the slot and admits the waiters that fit now, in arrival order.
    func leave(exclusive: Bool = false) {
        if exclusive { exclusiveRunning = false } else { running -= 1 }
        while let next = waiters.first, canEnter(exclusive: next.exclusive) {
            waiters.removeFirst()
            admit(exclusive: next.exclusive)
            next.continuation.resume()
        }
    }

    private func canEnter(exclusive: Bool) -> Bool {
        guard !exclusiveRunning else { return false }
        return exclusive ? running == 0 : running < limit
    }

    private func admit(exclusive: Bool) {
        if exclusive { exclusiveRunning = true } else { running += 1 }
    }
}

/// The suite trait that admits each test case of the suite through ``TestConcurrencyGate``.
nonisolated struct LimitedConcurrencyTrait: SuiteTrait, TestTrait, TestScoping {
    /// The test case runs alone among the gated tests (time budgets).
    var isExclusive = false

    var isRecursive: Bool { true }

    /// A scope around each test case, not around the suite.
    func scopeProvider(for test: Test, testCase: Test.Case?) -> LimitedConcurrencyTrait? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        await TestConcurrencyGate.shared.enter(exclusive: isExclusive)
        do {
            try await function()
        } catch {
            await TestConcurrencyGate.shared.leave(exclusive: isExclusive)
            throw error
        }
        await TestConcurrencyGate.shared.leave(exclusive: isExclusive)
    }
}

extension Trait where Self == LimitedConcurrencyTrait {
    /// Runs the suite's test cases through the bundle's concurrency gate.
    static var limitedConcurrency: Self { LimitedConcurrencyTrait() }

    /// Runs the test cases alone among the gated tests (time-budget measurements of the main
    /// thread, which every other test in the process shares).
    static var exclusive: Self { LimitedConcurrencyTrait(isExclusive: true) }
}
