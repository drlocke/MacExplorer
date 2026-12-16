import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

extension OperationJournalTests {
    /// OPS-G034: skipped and failed items are journaled as they happen, so after a crash the
    /// end-of-operation summary is rebuilt from the journal (`RecoveryReport.unfinishedSummaries`,
    /// which the app hands to the File Operations window at launch).
    @Suite(.timeLimit(.minutes(3)))
    struct Summaries {
        @Test func aCrashedCopyKeepsItsSkippedItemsForTheSummary() async throws {
            let harness = try EngineHarness(adjust: withoutClones)
            try harness.file("A/a.txt", "a")
            try harness.file("A/b.txt", "b")
            try harness.file("A/c.txt", "c")
            try harness.folder("B")
            // b.txt fails (the scripted interaction answers Skip), c.txt ends the process.
            harness.hooks.inject(EACCES, into: .openSource, matching: "b.txt", times: 10)
            harness.hooks.crash(at: .readSource, matching: "c.txt")
            let id = await harness.submit(harness.copyJob(["A/a.txt", "A/b.txt", "A/c.txt"], to: "B"))
            await #expect(throws: OperationFailure.self) { try await harness.outcome(of: id) }
            let journal = try #require(harness.journals.journal(for: id))
            #expect(journal.endStatus == nil)
            let skipped = journal.entries(.skipped)
            #expect(skipped.map(\.item) == [harness.url("A/b.txt").path], "one record per item")
            #expect(skipped.first?.reason?.isEmpty == false, "the record carries the failure's reason")

            let report = await OperationRecovery(services: harness.services).scan()
            #expect(report.unfinishedSummaries.map(\.header.operationID) == [id])
            let summary = try #require(report.unfinishedSummaries.first)
            #expect(summary.header.kind == .copy)
            #expect(summary.entries(.skipped).map(\.item) == [harness.url("A/b.txt").path])
            // The copy itself still waits for a decision (a.txt was committed).
            #expect(report.interrupted.map(\.id) == [id])
        }

        @Test func itemsTheUserSkippedAreJournaledWithoutAReason() async throws {
            let harness = try EngineHarness(adjust: withoutClones)
            try harness.file("A/same.txt", "new")
            try harness.file("A/z.txt", "z")
            try harness.file("B/same.txt", "old")
            harness.interaction.resolveAll(.skip)
            harness.hooks.crash(at: .readSource, matching: "z.txt")
            let id = await harness.submit(harness.copyJob(["A/same.txt", "A/z.txt"], to: "B"))
            await #expect(throws: OperationFailure.self) { try await harness.outcome(of: id) }
            let journal = try #require(harness.journals.journal(for: id))
            let record = try #require(journal.entries(.skipped).first)
            #expect(record.item == harness.url("A/same.txt").path)
            #expect(record.reason == nil)
            let report = await OperationRecovery(services: harness.services).scan()
            #expect(report.unfinishedSummaries.map(\.header.operationID) == [id])
            // Nothing was committed: the journal itself is not kept for a decision.
            #expect(report.interrupted.isEmpty)
            #expect(harness.journals.journal(for: id) == nil)
        }

        @Test func aCrashedTrashJobKeepsItsFailures() async throws {
            let harness = try EngineHarness()
            try harness.file("A/x.txt")
            try harness.file("A/y.txt")
            harness.hooks.inject(EPERM, into: .trash, matching: "x.txt", times: 10)
            harness.hooks.crash(at: .trash, matching: "y.txt")
            let id = await harness.submit(MoveToTrashJob(items: [harness.url("A/x.txt"), harness.url("A/y.txt")], services: harness.services))
            await #expect(throws: OperationFailure.self) { try await harness.outcome(of: id) }
            let journal = try #require(harness.journals.journal(for: id))
            #expect(journal.entries(.skipped).map(\.item) == [harness.url("A/x.txt").path])
            let report = await OperationRecovery(services: harness.services).scan()
            #expect(report.unfinishedSummaries.map(\.header.operationID) == [id])
        }

        @Test func journalsThatEndedOrSkippedNothingHaveNoSummary() async throws {
            let harness = try EngineHarness(adjust: withoutClones)
            // A crash without skipped items.
            try harness.file("A/a.txt", "a")
            try harness.folder("B")
            harness.hooks.crash(at: .readSource, matching: "a.txt")
            let crashed = await harness.submit(harness.copyJob(["A/a.txt"], to: "B"))
            await #expect(throws: OperationFailure.self) { try await harness.outcome(of: crashed) }
            // A journal that ended (the summary was shown live) despite a skipped record.
            let ended = try harness.journals.create(JournalHeader(operationID: UUID(), kind: .copy, createdAt: Date(), destination: nil, sources: [], itemCount: 1))
            var record = JournalEntry(.skipped)
            record.item = harness.url("A/a.txt").path
            ended.append(record)
            ended.finish(.cancelled)
            let report = await OperationRecovery(services: harness.services).scan()
            #expect(report.unfinishedSummaries.isEmpty)
        }
    }
}
