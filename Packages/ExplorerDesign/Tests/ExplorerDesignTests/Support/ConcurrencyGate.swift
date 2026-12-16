import Foundation
import Testing

/// Limits how many test cases of the AppKit suites run at the same time, and lets the tests that
/// drive AppKit's own event loops run alone.
///
/// Every ExplorerDesign test runs on the main actor. A test that runs a real menu tracking loop
/// (``ContextMenuIconRowKeyboardTests``) blocks the main thread in a nested run loop that also
/// drains the main queue, so the jobs of other tests ran inside it: one that ordered a window
/// front or dispatched key events ended the menu or took its queued keys, and the test failed in
/// full runs only. Such tests run exclusively (``LimitedConcurrencyTrait/exclusive``): they wait
/// until no other gated test runs and keep the others out until they are done.
actor TestConcurrencyGate {
    /// The gate of this test bundle.
    static let shared = TestConcurrencyGate(limit: 16)

    private let limit: Int
    private var running = 0
    private var exclusiveRunning = false
    private var waiters: [(exclusive: Bool, continuation: CheckedContinuation<Void, Never>)] = []

    init(limit: Int) {
        self.limit = limit
    }

    /// Waits for a slot (an exclusive one: for every slot).
    func enter(exclusive: Bool) async {
        if waiters.isEmpty, canEnter(exclusive: exclusive) {
            admit(exclusive: exclusive)
            return
        }
        await withCheckedContinuation { waiters.append((exclusive, $0)) }
    }

    /// Frees the slot and admits the waiters that fit now, in arrival order.
    func leave(exclusive: Bool) {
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
    /// The test case runs alone among the gated tests (real AppKit event loops).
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

    /// Runs the test cases alone among the gated tests (real AppKit event loops).
    static var exclusive: Self { LimitedConcurrencyTrait(isExclusive: true) }
}
