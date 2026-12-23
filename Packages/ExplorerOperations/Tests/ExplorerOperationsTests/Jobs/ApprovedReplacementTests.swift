import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Replacing files the user already agreed to replace (the copy preview of a comparison, CMP-008).
@Suite(.timeLimit(.minutes(3)))
struct ApprovedReplacementTests {
    private let old = Date(timeIntervalSince1970: 1_700_000_000)

    private func job(_ harness: EngineHarness, _ path: String, size: Int64, modified: Date) -> TransferJob {
        let target = harness.url("B/" + path)
        return TransferJob(
            mode: .copy,
            items: [TransferItem(source: harness.url("A/" + path), destinationFolder: target.deletingLastPathComponent(), destinationName: target.lastPathComponent)],
            services: harness.services,
            options: TransferJob.Options(createsMissingFolders: true,
                                         approvedReplacements: [target.path: TransferJob.ApprovedReplacement(size: size, modified: modified)])
        )
    }

    @Test func anApprovedFileIsReplacedWithoutAnotherQuestion() async throws {
        let harness = try EngineHarness()
        try harness.file("A/sub/a.txt", "new contents")
        try harness.file("B/sub/a.txt", "old", modified: old)
        let outcome = try await harness.run(job(harness, "sub/a.txt", size: 3, modified: old))
        #expect(harness.contents("B/sub/a.txt") == "new contents")
        #expect(harness.interaction.askedConflicts.isEmpty)
        #expect(harness.names("Trash") == ["a.txt"], "the replaced file goes to the Trash")
        #expect(outcome.undo != nil)
    }

    @Test func aFileThatChangedSinceIsAskedAbout() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "new contents")
        try harness.file("B/a.txt", "edited meanwhile", modified: old.addingTimeInterval(60))
        _ = try await harness.run(job(harness, "a.txt", size: 3, modified: old))
        #expect(harness.interaction.askedConflicts.count == 1)
        #expect(harness.contents("B/a.txt") == "edited meanwhile", "the default answer of the harness skips")
    }

    @Test func missingFoldersAreCreated() async throws {
        let harness = try EngineHarness()
        try harness.file("A/x/y/a.txt", "new")
        try harness.folder("B")
        _ = try await harness.run(job(harness, "x/y/a.txt", size: 0, modified: old))
        #expect(harness.contents("B/x/y/a.txt") == "new")
    }
}
