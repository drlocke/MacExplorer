import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Robustness gate R6 (§6.10.12): injected I/O errors during copy, move and rename never crash
/// the job; each failure names the item and the reason with the buttons that apply, the other
/// items still complete, and the outcome reports exact counts. No temp or journal stays behind.
@Suite(.timeLimit(.minutes(3)))
struct ErrorRecoveryTests {
    enum Operation: String, CaseIterable, Sendable {
        case copy, move, rename
    }

    /// EACCES, ENOSPC, ENOENT, EIO and a timeout.
    static let codes: [Int32] = [EACCES, ENOSPC, ENOENT, EIO, ETIMEDOUT]

    /// Three files in A; `failing` of them fail with `code` in the operation's own call.
    static func run(_ operation: Operation, code: Int32, failing: [String], answer: ErrorRecovery) async throws -> (EngineHarness, OperationOutcome) {
        let harness = try EngineHarness(adjust: withoutClones)
        for name in ["a", "b", "c"] { try harness.file("A/\(name).txt", name) }
        try harness.folder("B")
        harness.interaction.onError { _ in ErrorRecoveryDecision(answer) }
        for name in failing {
            switch operation {
            case .copy: harness.hooks.inject(code, into: .openSource, matching: "\(name).txt", times: 10_000)
            case .move: harness.hooks.inject(code, into: .renameExclusive, matching: "\(name).txt", times: 10_000)
            case .rename: harness.hooks.inject(code, into: .renameExclusive, matching: "\(name)2.txt", times: 10_000)
            }
        }
        let outcome: OperationOutcome
        switch operation {
        case .copy: outcome = try await harness.copy(["A/a.txt", "A/b.txt", "A/c.txt"], to: "B")
        case .move: outcome = try await harness.move(["A/a.txt", "A/b.txt", "A/c.txt"], to: "B")
        case .rename:
            let renames = ["a", "b", "c"].map { (url: harness.url("A/\($0).txt"), name: "\($0)2.txt") }
            outcome = try await harness.run(BatchRenameJob(renames: renames, services: harness.services))
        }
        return (harness, outcome)
    }

    @Test(arguments: Operation.allCases, codes)
    func anInjectedErrorIsReportedAndTheRestCompletes(_ operation: Operation, _ code: Int32) async throws {
        let (harness, outcome) = try await Self.run(operation, code: code, failing: ["b"], answer: .skip)
        let failure = try #require(harness.interaction.askedFailures.first, "the failure reaches the user")
        #expect(harness.interaction.askedFailures.count == 1)
        let item = try #require(failure.item)
        #expect(["b.txt", "b2.txt"].contains(item.lastPathComponent), "the failure names the item, never a temp: \(item.lastPathComponent)")
        let presentation = texts { FailurePresentation(failure) }
        for text in [presentation.en, presentation.de] {
            #expect(!text.message.isEmpty, "the reason is shown")
            #expect(text.technicalDetails.contains(item.path(percentEncoded: false)), "More details show the path")
            #expect(text.buttons.contains(.cancel))
            #expect(text.buttons.contains(.skip) || text.buttons.contains(.tryAgain), "\(text.buttons)")
        }
        #expect(presentation.en.message != presentation.de.message, "both languages")
        #expect(!outcome.wasCancelled)
        #expect(outcome.failures.count == 1)
        switch operation {
        case .copy:
            #expect(harness.names("B") == ["a.txt", "c.txt"])
            #expect(outcome.createdItems.count == 2)
            #expect(outcome.skippedItems == [harness.url("A/b.txt")])
        case .move:
            #expect(harness.names("B") == ["a.txt", "c.txt"])
            #expect(harness.names("A") == ["b.txt"], "the failed item stays where it was")
            #expect(outcome.affectedItems.count == 2)
            #expect(outcome.skippedItems.count == 1)
        case .rename:
            #expect(harness.names("A") == ["a2.txt", "b.txt", "c2.txt"], "the failed item keeps its name")
            #expect(outcome.affectedItems.count == 2)
            #expect(outcome.skippedItems.count == 1)
        }
        #expect(CrashSafetyTests.leftovers(harness, "A").isEmpty)
        #expect(CrashSafetyTests.leftovers(harness, "B").isEmpty)
        #expect(harness.journalFiles.isEmpty, "the finished job leaves no journal")
        #expect(outcome.undo?.items.count == 2, "undo covers exactly the completed items")
    }

    @Test(arguments: Operation.allCases)
    func skipAllSkipsTheSameErrorWithoutAsking(_ operation: Operation) async throws {
        let (harness, outcome) = try await Self.run(operation, code: EACCES, failing: ["b", "c"], answer: .skipAll)
        #expect(harness.interaction.askedFailures.count == 1, "one question for both items")
        #expect(outcome.failures.count == 2)
        #expect(outcome.skippedItems.count == 2)
        switch operation {
        case .copy, .move: #expect(harness.names("B") == ["a.txt"])
        case .rename: #expect(harness.names("A") == ["a2.txt", "b.txt", "c.txt"])
        }
    }

    @Test(arguments: Operation.allCases)
    func cancelStopsAndKeepsWhatCompleted(_ operation: Operation) async throws {
        let (harness, outcome) = try await Self.run(operation, code: EIO, failing: ["b"], answer: .cancel)
        #expect(outcome.wasCancelled)
        #expect(harness.interaction.askedFailures.count == 1)
        switch operation {
        case .copy:
            #expect(harness.names("B").contains("a.txt"), "the item before the failure stays")
            #expect(!harness.names("B").contains("b.txt"))
        case .move:
            #expect(harness.names("A").contains("b.txt"))
            #expect(harness.names("B").contains("a.txt"))
        case .rename:
            #expect(harness.names("A").contains("b.txt"), "a cancelled batch leaves the failed item's name")
            #expect(Set(harness.names("A")).isDisjoint(with: CrashSafetyTests.leftovers(harness, "A")), "no temp names")
        }
        #expect(CrashSafetyTests.leftovers(harness, "A").isEmpty)
        #expect(CrashSafetyTests.leftovers(harness, "B").isEmpty)
    }

    @Test func tryAgainSucceedsOnceTheCauseIsGone() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.inject(EACCES, into: .openSource, matching: "a.txt", times: 1)
        harness.interaction.onError { _ in ErrorRecoveryDecision(.retry) }
        let outcome = try await harness.copy(["A/a.txt"], to: "B")
        #expect(harness.interaction.askedFailures.count == 1)
        #expect(outcome.failures.isEmpty)
        #expect(harness.contents("B/a.txt") == "a")
    }
}
