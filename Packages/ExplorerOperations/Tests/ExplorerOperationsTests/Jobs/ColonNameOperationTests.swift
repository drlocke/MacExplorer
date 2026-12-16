import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Names with `/` and `:` in the write paths (NAV-G001, NAV-G005, NAV-G007): display names
/// from the UI go through `FileNameCodec.posix(fromDisplay:)` before a URL is built, so a `/`
/// is stored as `:` and never creates a nested folder; generated names (keep both, "- Copy",
/// new items) are built in display space.
@Suite(.timeLimit(.minutes(3)))
struct ColonNameOperationTests {
    @Test func renamingToADisplayNameWithASlashStoresAColon() async throws {
        let harness = try EngineHarness()
        let item = try harness.file("Music/AC:DC.txt", "song")
        let outcome = try await harness.run(RenameJob(item: item, newName: "AC/DC Live.txt", services: harness.services))
        #expect(harness.names("Music") == ["AC:DC Live.txt"], "on disk AC:DC Live.txt")
        #expect(!harness.exists("Music/AC"), "no nested folder AC")
        #expect(harness.contents("Music/AC:DC Live.txt") == "song")
        let renamed = try #require(outcome.affectedItems.first)
        #expect(renamed.lastPathComponent == "AC:DC Live.txt")
        #expect(FileNameCodec.displayName(of: renamed) == "AC/DC Live.txt", "shown as AC/DC Live.txt")
        let undo = try #require(outcome.undo)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: undo))
        #expect(harness.names("Music") == ["AC:DC.txt"])
    }

    @Test func batchRenamesStoreSlashesAsColons() async throws {
        let harness = try EngineHarness()
        let first = try harness.file("B/one.txt", "1")
        let second = try harness.file("B/two.txt", "2")
        _ = try await harness.run(BatchRenameJob(renames: [(first, "2025/26 Budget.txt"), (second, "Q1/Q2.txt")], services: harness.services))
        #expect(harness.names("B") == ["2025:26 Budget.txt", "Q1:Q2.txt"])
        #expect(!harness.exists("B/2025") && !harness.exists("B/Q1"))
    }

    @Test func aCopyIntoTheSameFolderIsNamedInDisplaySpace() async throws {
        let harness = try EngineHarness()
        try harness.file("A/AC:DC.txt", "x")
        let outcome = try await LocalizationOverride.withLanguage("en") { try await harness.copy(["A/AC:DC.txt"], to: "A") }
        #expect(harness.names("A") == ["AC:DC - Copy.txt", "AC:DC.txt"], "on disk AC:DC - Copy.txt")
        let copy = try #require(outcome.createdItems.first ?? outcome.affectedItems.first)
        #expect(FileNameCodec.displayName(of: copy) == "AC/DC - Copy.txt", "shown AC/DC - Copy.txt")
        #expect(!harness.exists("A/AC"))
    }

    @Test func keepBothInACopyConflictKeepsTheColon() async throws {
        let harness = try EngineHarness()
        try harness.file("A/AC:DC.txt", "incoming")
        try harness.file("B/AC:DC.txt", "existing")
        harness.interaction.resolveAll(.keepBoth)
        let outcome = try await harness.copy(["A/AC:DC.txt"], to: "B")
        let conflict = try #require(harness.interaction.askedConflicts.first?.first)
        #expect(conflict.sourceName == "AC/DC.txt", "conflict texts use the display form")
        #expect(FileNameCodec.displayName(of: conflict.destination) == "AC/DC.txt")
        #expect(harness.names("B") == ["AC:DC (2).txt", "AC:DC.txt"])
        #expect(harness.contents("B/AC:DC (2).txt") == "incoming")
        #expect(harness.contents("B/AC:DC.txt") == "existing")
        let kept = try #require(outcome.createdItems.first ?? outcome.affectedItems.first)
        #expect(FileNameCodec.displayName(of: kept) == "AC/DC (2).txt")
        #expect(!harness.exists("B/AC"))
    }

    @Test func newItemsWithSlashesInTheirNamesAreStoredWithColons() async throws {
        let harness = try EngineHarness()
        let folder = try harness.folder("N")
        let created = try await harness.run(NewFolderJob(in: folder, baseName: "Q1/Q2 Folder", services: harness.services))
        let document = try await harness.run(NewDocumentJob(in: folder, name: "12/30 Meeting.md", content: .empty, services: harness.services))
        #expect(harness.names("N") == ["12:30 Meeting.md", "Q1:Q2 Folder"])
        #expect(created.createdItems.map(FileNameCodec.displayName(of:)) == ["Q1/Q2 Folder"])
        #expect(document.createdItems.map(FileNameCodec.displayName(of:)) == ["12/30 Meeting.md"])
        #expect(!harness.exists("N/Q1") && !harness.exists("N/12"))
    }

    @Test func trashQuestionsAndTheLedgerUseTheRightForms() async throws {
        let harness = try EngineHarness(unavailableTrash: { _ in true })
        let file = try harness.file("A/AC:DC.txt", "x")
        harness.interaction.answer(["trashUnavailable": .cancel])
        _ = try await harness.run(MoveToTrashJob(items: [file], services: harness.services))
        let question = try #require(harness.interaction.askedQuestions.first)
        #expect(texts { question.message }.en == "“AC/DC.txt” can’t be moved to the Trash. Do you want to delete it immediately?")
        let trashing = try EngineHarness()
        let other = try trashing.file("A/AC:DC.txt", "x")
        _ = try await trashing.run(MoveToTrashJob(items: [other], services: trashing.services))
        #expect(trashing.ledger.records.first?.originalName == "AC:DC.txt", "the ledger keeps the POSIX name")
        #expect(trashing.names("Trash") == ["AC:DC.txt"])
    }
}
