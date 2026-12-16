import ExplorerModelTestSupport
import Foundation
import Testing

/// Limits how many test cases of the fixture-based suites run at the same time.
///
/// Every ``CommandFixture`` builds the Model's `FakeServices` on the main actor, which costs
/// about 170 ms in Debug builds (its key-equivalent table creates an `EffectiveShortcutResolver`
/// per catalog command). With all 400+ test cases started at once, the main actor's queue holds
/// hundreds of such jobs, so a test's continuations wait more than a minute and its 5-second
/// `eventuallyOnMain` deadlines expire. Admitting a few test cases at a time keeps the main
/// actor's queue short; the total run time stays the same.
///
/// The time spent waiting for a slot counts toward a test's `.timeLimit`: the gated suites use
/// 10 minutes, because on a loaded machine (several builds in parallel) the last of 580 test
/// cases waited more than 3 minutes for its slot.
actor TestConcurrencyGate {
    /// The gate of this test bundle.
    static let shared = TestConcurrencyGate(limit: 10)

    private let limit: Int
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.limit = limit
    }

    /// Waits for a free slot.
    func enter() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Frees the slot (the next waiter takes it over).
    func leave() {
        if waiters.isEmpty {
            running -= 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}

/// The suite trait that admits each test case of the suite through ``TestConcurrencyGate``.
nonisolated struct LimitedConcurrencyTrait: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    /// A scope around each test case, not around the suite.
    func scopeProvider(for test: Test, testCase: Test.Case?) -> LimitedConcurrencyTrait? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        await TestConcurrencyGate.shared.enter()
        do {
            try await function()
        } catch {
            await TestConcurrencyGate.shared.leave()
            throw error
        }
        await TestConcurrencyGate.shared.leave()
    }
}

extension Trait where Self == LimitedConcurrencyTrait {
    /// Runs the suite's test cases through the bundle's concurrency gate.
    static var limitedConcurrency: Self { LimitedConcurrencyTrait() }
}
