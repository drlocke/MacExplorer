import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
@testable import ExplorerOperations
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Interrupted and resumable operations in the dialogs: the "Interrupted Operations" sheet with
/// [Resume Copy] (OPS-G010, OPS-G012), [Resume] on a cancelled copy row (OPS-G012, OPS-044) and
/// summaries rebuilt from journals after a crash (OPS-G034).
///
/// This file calls no `loc` (ExplorerOperations is imported `@testable`, INSIGHTS).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct RecoverySheetTests {
    static let copy = InterruptedOperation(id: UUID(), kind: .copy, createdAt: Date(), sourceName: "Downloads", destinationName: "Backup",
                                           itemCount: 120, committedCount: 80, sourcesDeletedCount: 0, removedCount: 0, endStatus: nil,
                                           waitingForVolumeName: nil, isExpired: false, items: [])
    static let move = InterruptedOperation(id: UUID(), kind: .move, createdAt: Date(), sourceName: "Downloads", destinationName: "Backup",
                                           itemCount: 120, committedCount: 80, sourcesDeletedCount: 80, removedCount: 0, endStatus: nil,
                                           waitingForVolumeName: nil, isExpired: false, items: [])
    static var report: RecoveryReport {
        RecoveryReport(interrupted: [copy, move], resumable: [], removedLeftovers: 0, finishedRenameBatches: 0)
    }

    @Test func theSheetListsEveryJobWithItsButtonsAndAnswersTheDecisions() async throws {
        let fixture = try await CoordinatorFixture.make()
        let recovery = fixture.coordinator.recovery
        let anchor = fixture.anchor
        let report = Self.report
        let task = Task { await recovery.showRecovery(report, anchor: anchor) }
        let presentation = try await fixture.base.waitForPresentation()
        #expect(presentation.placement == .sheet(parent: fixture.browser), "one window-modal sheet on the frontmost window")
        let sheet = try #require(recovery.currentSheet)
        #expect(sheet.window.title == RecoveryReport.title)
        let copyButtons = try #require(sheet.actionButtons[Self.copy.id])
        #expect(Set(copyButtons.keys) == [.resumeCopy, .keepPartialCopy, .deletePartialCopy])
        #expect(copyButtons[.resumeCopy]?.title == RecoveryAction.resumeCopy.title)
        #expect(Set(sheet.actionButtons[Self.move.id]?.keys.map { $0 } ?? []) == [.finishMove, .undoMove, .decideLater])
        let lines = sheet.window.contentView?.allSubviews.compactMap { ($0 as? NSTextField)?.stringValue } ?? []
        #expect(lines.contains(Self.copy.summaryLine))
        #expect(lines.contains(Self.move.summaryLine))
        copyButtons[.resumeCopy]?.performClick(nil)
        #expect(sheet.decisions[Self.copy.id] == .resumeCopy)
        #expect(copyButtons[.keepPartialCopy]?.isEnabled == false, "a decided job keeps its choice")
        #expect(sheet.choiceLabels[Self.copy.id]?.isHidden == false)
        sheet.actionButtons[Self.move.id]?[.finishMove]?.performClick(nil)
        let decisions = await task.value
        #expect(decisions == [Self.copy.id: .resumeCopy, Self.move.id: .finishMove], "the sheet ends once every job is decided")
    }

    @Test func closeLeavesUndecidedJobsForLaterAndAnEmptyReportShowsNothing() async throws {
        let fixture = try await CoordinatorFixture.make()
        let recovery = fixture.coordinator.recovery
        let anchor = fixture.anchor
        #expect(await recovery.showRecovery(RecoveryReport(interrupted: [], resumable: [], removedLeftovers: 3, finishedRenameBatches: 0),
                                            anchor: anchor).isEmpty)
        #expect(fixture.base.host.presentations.isEmpty)
        let report = Self.report
        let task = Task { await recovery.showRecovery(report, anchor: anchor) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(recovery.currentSheet)
        sheet.decide(.keepPartialCopy, for: Self.copy.id)
        sheet.closeButton.performClick(nil)
        #expect(await task.value == [Self.copy.id: .keepPartialCopy])
        #expect(withLanguage("de") { RecoveryReport.title } == "Unterbrochene Vorgänge")
        #expect(withLanguage("de") { RecoveryAction.resumeCopy.title } == "Kopieren fortsetzen")
    }

    // MARK: OPS-G012 — [Resume] of a cancelled copy row

    @Test func aCancelledCopyRowOffersResume() async throws {
        let fixture = try await DialogFixture.make()
        final class Requests { var ids: [UUID] = [] }
        let requests = Requests()
        fixture.environment.resumeCopy = { id in
            requests.ids.append(id)
            return true
        }
        let controller = FileOperationsWindowController(center: fixture.center, environment: fixture.environment, host: fixture.host,
                                                        windowPresenter: RecordingWindowPresenter())
        let id = try await fixture.submit(progress(items: 3))
        try await fixture.finish(id, outcome: OperationOutcome(wasCancelled: true))
        controller.update()
        try await eventuallyOnMain("the cancelled copy keeps its row") { controller.rowViews[id] != nil }
        controller.update()
        let row = try #require(controller.rowViews[id])
        #expect(!row.resumeCopyButton.isHidden)
        #expect(row.resumeCopyButton.toolTip?.contains("Downloads") == true, "the help names the destination")
        #expect(!row.dismissButton.isHidden)
        row.resumeCopyButton.performClick(nil)
        try await eventuallyOnMain("the copy is resumed") { requests.ids == [id] }
        try await eventuallyOnMain("the cancelled row goes away") { controller.rowViews[id] == nil }
    }

    @Test func withoutResumeSupportCancelledCopiesDisappear() async throws {
        let fixture = try await DialogFixture.make()
        let controller = FileOperationsWindowController(center: fixture.center, environment: fixture.environment, host: fixture.host,
                                                        windowPresenter: RecordingWindowPresenter())
        let id = try await fixture.submit(progress(items: 3))
        try await fixture.finish(id, outcome: OperationOutcome(wasCancelled: true))
        controller.update()
        await fixture.settle()
        controller.update()
        #expect(controller.rowViews[id] == nil)
    }

    // MARK: OPS-G034 — summaries rebuilt from the journal

    @Test func afterACrashTheSummaryIsRebuiltFromTheJournal() async throws {
        let fixture = try await CoordinatorFixture.make()
        let dialogs = fixture.coordinator.fileOperations
        let header = JournalHeader(operationID: UUID(), kind: .copy, createdAt: Date(), destination: JournalLocation(path: "/Users/alex/Backup"),
                                   sources: [JournalLocation(path: "/Users/alex/Downloads")], sourceName: "Downloads", destinationName: "Backup",
                                   itemCount: 12)
        var first = JournalEntry(.skipped)
        first.item = "/Users/alex/Downloads/a.txt"
        first.reason = "The file is in use."
        var second = JournalEntry(.skipped)
        second.item = "/Users/alex/Downloads/b.txt"
        var committed = JournalEntry(.committed)
        committed.item = "/Users/alex/Downloads/c.txt"
        #expect(dialogs.showRecoveredSummaries([(header, [JournalEntry(.header), first, committed, second])]) == 1)
        #expect(dialogs.showRecoveredSummaries([(header, [committed])]) == 0, "a journal without skipped items has no summary")
        let window = dialogs.operationsWindow
        #expect(window.isShown)
        let row = try #require(window.rowViews[header.operationID])
        let summary = try #require(row.summaryView?.summary)
        #expect(summary.entries.map(\.name) == ["a.txt", "b.txt"])
        #expect(summary.entries.first?.reason == "The file is in use.")
        #expect(summary.title != nil)
        let english = try #require(withLanguage("en") { OperationSummary(journalHeader: header, entries: [first, second]) })
        #expect(english.title == "2 items couldn’t be copied")
        let german = try #require(withLanguage("de") { OperationSummary(journalHeader: header, entries: [first, second]) })
        #expect(german.title == "2 Objekte konnten nicht kopiert werden")
        let csv = summary.report(asCSV: true)
        #expect(csv.contains(header.operationID.uuidString), "the report carries the operation id")
        row.dismissButton.performClick(nil)
        window.update()
        #expect(window.rowViews[header.operationID] == nil)
    }
}
