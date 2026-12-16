import ExplorerModelTestSupport
import Foundation
import Testing

/// Limits how many test cases of the fixture-based suites run at the same time.
///
/// Every ``DialogFixture`` builds the Model's `FakeServices` on the main actor, which costs
/// about 170 ms in Debug builds (its key-equivalent table creates an `EffectiveShortcutResolver`
/// per catalog command). With all 400+ test cases started at once, the main actor's queue holds
/// hundreds of such jobs, so a test's continuations wait more than a minute and its 5-second
/// `eventuallyOnMain` deadlines expire. Admitting a few test cases at a time keeps the main
/// actor's queue short; the total run time stays the same.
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
///
/// Swift Testing counts a test's time limit from the start of the test case, so the time a case
/// waits at the gate counted against it: with 700 cases admitted ten at a time on a machine that
/// also ran six other test schemes, the cases at the end of the queue waited more than two minutes
/// and about 20 suites failed their limits at once without a slow test among them. The suites
/// therefore carry a coarse ``suiteTimeLimit`` (a hang guard for the whole run), and the gate
/// holds each case to ``executionLimit`` from its admission.
nonisolated struct LimitedConcurrencyTrait: SuiteTrait, TestTrait, TestScoping {
    /// The longest a test case may run once the gate admitted it.
    static let executionLimit: Duration = .seconds(120)

    var isRecursive: Bool { true }

    /// A scope around each test case, not around the suite.
    func scopeProvider(for test: Test, testCase: Test.Case?) -> LimitedConcurrencyTrait? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        await TestConcurrencyGate.shared.enter()
        let admitted = ContinuousClock.now
        defer {
            let ran = ContinuousClock.now - admitted
            if ran > Self.executionLimit {
                Issue.record("\(test.name) ran \(ran) after the gate admitted it (limit \(Self.executionLimit))")
            }
        }
        do {
            try await function()
        } catch {
            await TestConcurrencyGate.shared.leave()
            throw error
        }
        await TestConcurrencyGate.shared.leave()
    }
}

extension TimeLimitTrait.Duration {
    /// The time limit of the gated suites: a hang guard for the whole run, which includes the
    /// time a case waits at the gate (``LimitedConcurrencyTrait/executionLimit`` holds each case
    /// to two minutes from its admission).
    static var suiteTimeLimit: Self { .minutes(15) }
}

extension Trait where Self == LimitedConcurrencyTrait {
    /// Runs the suite's test cases through the bundle's concurrency gate.
    static var limitedConcurrency: Self { LimitedConcurrencyTrait() }
}
