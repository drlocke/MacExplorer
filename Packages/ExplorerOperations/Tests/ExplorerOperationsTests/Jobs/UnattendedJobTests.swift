import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Jobs without a person at the screen (automatic rules, RULE-006): nothing is asked.
@Suite(.timeLimit(.minutes(3)))
struct UnattendedJobTests {
    private func move(_ harness: EngineHarness, _ conflicts: RuleConflictPolicy) -> UnattendedJob {
        UnattendedJob(TransferJob(mode: .move, items: [TransferItem(source: harness.url("A/a.txt"), destinationFolder: harness.url("B"))],
                                  services: harness.services, options: TransferJob.Options(createsMissingFolders: true)), conflicts: conflicts)
    }

    @Test(arguments: RuleConflictPolicy.allCases) func aTakenNameFollowsThePolicy(_ policy: RuleConflictPolicy) async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "new")
        try harness.file("B/a.txt", "old")
        let outcome = try await harness.run(move(harness, policy))
        #expect(outcome.isAutomatic)
        #expect(harness.interaction.askedConflicts.isEmpty)
        switch policy {
        case .keepBoth:
            #expect(harness.contents("B/a.txt") == "old")
            #expect(harness.contents("B/a (2).txt") == "new")
        case .skip:
            #expect(harness.contents("B/a.txt") == "old")
            #expect(harness.contents("A/a.txt") == "new")
        case .replace:
            #expect(harness.contents("B/a.txt") == "new")
            #expect(harness.names("Trash") == ["a.txt"], "the replaced file goes to the Trash")
        }
    }

    @Test func aMissingItemIsReportedInTheOutcome() async throws {
        let harness = try EngineHarness()
        try harness.folder("B")
        let outcome = try await harness.run(move(harness, .keepBoth))
        #expect(outcome.isAutomatic)
        #expect(!outcome.failures.isEmpty || !outcome.skippedItems.isEmpty)
    }
}
