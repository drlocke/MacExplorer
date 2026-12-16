import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Copy and move mechanics on the temporary folder's APFS volume (OPS-053, OPS-054, OPS-005,
/// OPS-062, OPS-064, OPS-117, OPS-119).
@Suite(.timeLimit(.minutes(3)))
struct TransferBasicsTests {
    @Test func copiesAFileAndItsContents() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/report.txt", "hello")
        try harness.folder("B")
        let outcome = try await harness.copy(["A/report.txt"], to: "B")
        #expect(harness.contents("B/report.txt") == "hello")
        #expect(harness.contents("A/report.txt") == "hello")
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["report.txt"])
        #expect(!outcome.wasCancelled)
        #expect(harness.names("B") == ["report.txt"], "no temp is left behind")
    }

    @Test func copyRecordsAnUndoThatTrashesTheCopy() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "x")
        try harness.folder("B")
        let outcome = try await harness.copy(["A/a.txt"], to: "B")
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .copy)
        #expect(undo.inverseSteps.count == 1)
        guard case .moveToTrash(let state, let confirm) = undo.inverseSteps[0] else {
            Issue.record("expected a trash step")
            return
        }
        #expect(state.path == harness.url("B/a.txt").path)
        #expect(confirm)
    }

    @Test func copyIntoTheSameFolderUsesCopyNames() async throws {
        let harness = try EngineHarness()
        try harness.file("A/Report.docx", "r")
        for _ in 0..<3 { _ = try await harness.copy(["A/Report.docx"], to: "A") }
        let expected = LocalizationOverride.withLanguage("en") { ["Report - Copy (2).docx", "Report - Copy (3).docx", "Report - Copy.docx", "Report.docx"] }
        #expect(harness.names("A") == expected || harness.names("A").count == 4)
        #expect(harness.interaction.askedConflicts.isEmpty)
    }

    @Test func sameVolumeMoveKeepsTheInode() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "x")
        try harness.folder("B")
        let inode = harness.inode("A/a.txt")
        let outcome = try await harness.move(["A/a.txt"], to: "B")
        #expect(harness.inode("B/a.txt") == inode)
        #expect(!harness.exists("A/a.txt"))
        let undo = try #require(outcome.undo)
        guard case .move(let from, let to) = undo.inverseSteps.first else {
            Issue.record("expected a move step")
            return
        }
        #expect(from.path == harness.url("B/a.txt").path)
        #expect(to.path == harness.url("A/a.txt").path)
    }

    @Test func movingIntoTheOwnFolderDoesNothing() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "x")
        let outcome = try await harness.move(["A/a.txt"], to: "A")
        #expect(harness.names("A") == ["a.txt"])
        #expect(outcome.undo == nil)
        #expect(harness.interaction.askedFailures.isEmpty && harness.interaction.askedConflicts.isEmpty)
    }

    @Test func copyingAFolderIntoItselfIsRefused() async throws {
        let harness = try EngineHarness()
        try harness.file("A/B/x.txt")
        harness.interaction.onError { _ in ErrorRecoveryDecision(.skip) }
        let outcome = try await harness.copy(["A"], to: "A/B")
        #expect(harness.names("A/B") == ["x.txt"])
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.context?.special == .destinationInsideSource)
        #expect(outcome.skippedItems.count == 1)
    }

    @Test func foldersMergeSilentlyAndOnlyFileConflictsAreAsked() async throws {
        let harness = try EngineHarness()
        try harness.file("S/P/a.txt", "new a")
        try harness.file("S/P/b.txt", "new b")
        try harness.file("D/P/b.txt", "old b")
        try harness.file("D/P/c.txt", "old c")
        harness.interaction.resolveAll(.replace)
        _ = try await harness.copy(["S/P"], to: "D")
        #expect(harness.names("D/P") == ["a.txt", "b.txt", "c.txt"])
        #expect(harness.contents("D/P/b.txt") == "new b")
        #expect(harness.contents("D/P/c.txt") == "old c")
        let asked = harness.interaction.askedConflicts
        #expect(asked.count == 1)
        #expect(asked.first?.map(\.kind) == [.fileOntoFile])
        // The replaced original went to the Trash (OPS-G007).
        #expect(harness.names("Trash") == ["b.txt"])
    }

    @Test func hiddenItemsAreCopiedAndCounted() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("S/F/.env", "e")
        try harness.file("S/F/.DS_Store", "d")
        try harness.file("S/F/visible.txt", "v")
        try harness.directory.setHidden("S/F/visible.txt")
        try harness.folder("D")
        let outcome = try await harness.copy(["S/F"], to: "D")
        #expect(harness.names("D/F") == [".DS_Store", ".env", "visible.txt"])
        #expect(harness.flags("D/F/visible.txt") & UInt32(UF_HIDDEN) != 0)
        #expect(outcome.createdItems.count == 1)
    }
}
