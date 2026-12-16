import AppKit
import Darwin
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI
@testable import ExplorerModel

/// The end-of-operation summary (OPS-G034): entries, texts, Copy List, Save Report…, Show in
/// MacExplorer and Open Disk Utility.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct OperationSummaryTests {
    static let a = URL(filePath: "/Users/alex/Documents/a.txt")
    static let b = URL(filePath: "/Users/alex/Documents/b,\"quoted\".txt")

    private func finishedState(kind: FileOperationKind = .copy, outcome: OperationOutcome?, failure: OperationFailure? = nil) -> OperationJobState {
        var job = progress(kind, items: 3, phase: .finished)
        job.id = UUID()
        return OperationJobState(id: job.id, progress: job, outcome: outcome, failure: failure, origin: .none, isWaitingForUser: false,
                                 providerRenames: [], submittedAt: 0)
    }

    @Test func cleanJobsHaveNoSummary() {
        #expect(OperationSummary(state: finishedState(outcome: OperationOutcome(createdItems: [Self.a]))) == nil)
    }

    @Test func failuresAndSkippedItemsAreListedOnce() throws {
        let failure = OperationFailure(error: ExplorerError(.readFailed, url: Self.a, posixCode: EIO), item: Self.a,
                                       context: FailureContext(volumeName: "IMG"))
        let state = finishedState(outcome: OperationOutcome(skippedItems: [Self.a, Self.b], failures: [failure]))
        let summary = try #require(OperationSummary(state: state))
        #expect(summary.entries.count == 2)
        #expect(summary.entries[0].name == "a.txt")
        #expect(summary.entries[0].folder == "Documents")
        #expect(summary.entries[0].errorCode == EIO)
        #expect(summary.entries[0].isMediaError)
        #expect(summary.offersDiskUtility)
        #expect(summary.mediaVolumeName == "IMG")
        #expect(summary.itemURLs.count == 2)
        LocalizationOverride.withLanguage("en") {
            #expect(OperationSummary(state: state)?.title == "2 items couldn’t be copied")
            #expect(OperationSummary(state: state)?.entries[1].reason == "Skipped")
            #expect(OperationSummary.title(count: 1, kind: .move) == "1 item couldn’t be moved")
            #expect(OperationSummary.title(count: 3, kind: .moveToTrash) == "3 items couldn’t be moved to the Trash")
            #expect(OperationSummary.title(count: 2, kind: .deletePermanently) == "2 items couldn’t be deleted")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(OperationSummary(state: state)?.title == "2 Objekte konnten nicht kopiert werden")
            #expect(OperationSummary.title(count: 1, kind: .move) == "1 Objekt konnte nicht bewegt werden")
        }
    }

    @Test func notesAloneKeepARow() {
        let state = finishedState(outcome: OperationOutcome(createdItems: [Self.a], notes: [.putIntoDropBox(count: 3, folderName: "Drop Box")]))
        let summary = OperationSummary(state: state)
        #expect(summary?.title == nil)
        #expect(summary?.notes.count == 1)
        #expect(summary?.entries.isEmpty == true)
    }

    @Test func aStoppingFailureIsListed() {
        let failure = OperationFailure(error: ExplorerError(.diskFull, url: Self.a), item: Self.a)
        let summary = OperationSummary(state: finishedState(outcome: nil, failure: failure))
        #expect(summary?.entries.count == 1)
        let cancelled = OperationFailure(error: ExplorerError(.cancelled))
        #expect(OperationSummary(state: finishedState(outcome: nil, failure: cancelled)) == nil)
    }

    @Test func copyListAndTheReportsQuoteAndIdentifyTheOperation() {
        let failure = OperationFailure(error: ExplorerError(.accessDenied, url: Self.b, posixCode: EACCES), item: Self.b)
        let state = finishedState(outcome: OperationOutcome(skippedItems: [Self.a], failures: [failure]))
        LocalizationOverride.withLanguage("en") {
            guard let summary = OperationSummary(state: state) else {
                Issue.record("no summary")
                return
            }
            let list = summary.listText()
            #expect(list.hasPrefix("Name\tFolder\tReason\n"))
            #expect(list.contains("b,\"quoted\".txt\tDocuments\t"))
            #expect(summary.listText(rows: IndexSet(integer: 1)).components(separatedBy: "\n").count == 2)
            let csv = summary.report(asCSV: true)
            #expect(csv.hasPrefix("name,path,reason,errno,operation\r\n"))
            #expect(csv.contains("\"b,\"\"quoted\"\".txt\""))
            #expect(csv.contains(",\(EACCES),\(summary.jobID.uuidString)"))
            let text = summary.report(asCSV: false)
            #expect(text.hasPrefix("2 items couldn’t be copied\n"))
            #expect(text.contains("Operation ID: \(summary.jobID.uuidString)"))
        }
    }

    // MARK: The row's summary view

    @Test func theSummaryViewOffersItsActions() async throws {
        let fixture = try await DialogFixture.make()
        fixture.installNavigation()
        let presenter = RecordingWindowPresenter()
        let controller = FileOperationsWindowController(center: fixture.center, environment: fixture.environment, host: fixture.host,
                                                        windowPresenter: presenter)
        let destination = try fixture.temp.createFolder("reports").appending(component: "report.csv")
        let chooser = FixedReportDestination(url: destination)
        controller.reportDestination = chooser
        let id = try await fixture.submit(progress(items: 3))
        let failure = OperationFailure(error: ExplorerError(.readFailed, url: Self.a, posixCode: EIO), item: Self.a,
                                       context: FailureContext(volumeName: "IMG"))
        try await fixture.finish(id, outcome: OperationOutcome(skippedItems: [Self.b], failures: [failure]))
        try await inLanguage("en") {
            controller.update()
            let row = try #require(controller.rowViews[id])
            let summary = try #require(row.summaryView)
            #expect(summary.titleLabel.stringValue == "2 items couldn’t be copied")
            #expect(summary.tableView.numberOfRows == 2)
            #expect(!summary.showButton.isHidden)
            #expect(!summary.diskUtilityButton.isHidden)
            #expect(summary.firstAidLabel.stringValue == "Select “IMG” and click First Aid.")
            summary.copyButton.performClick(nil)
            #expect(fixture.testPasteboard.pasteboard.string(forType: .string)?.hasPrefix("Name\tFolder\tReason") == true)
            summary.tableView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
            summary.tableView.copy(nil)
            #expect(fixture.testPasteboard.pasteboard.string(forType: .string)?.components(separatedBy: "\n").count == 2)
            summary.showButton.performClick(nil)
            #expect(fixture.shownItems.count == 1)
            #expect(fixture.shownItems.first?.count == 2)
            summary.diskUtilityButton.performClick(nil)
            #expect(fixture.systemActions.actions == [.diskUtility])
            await controller.saveReport(summary.summary)
            #expect(chooser.suggestedNames == ["Operation Report.csv"])
            let written = try String(contentsOf: destination, encoding: .utf8)
            #expect(written.hasPrefix("name,path,reason,errno,operation"))
        }
    }

    @Test func showInMacExplorerIsHiddenUntilTheAppCanShowItems() async throws {
        let fixture = try await DialogFixture.make()
        let controller = FileOperationsWindowController(center: fixture.center, environment: fixture.environment, host: fixture.host,
                                                        windowPresenter: RecordingWindowPresenter())
        let id = try await fixture.submit(progress(items: 3))
        try await fixture.finish(id, outcome: OperationOutcome(skippedItems: [Self.a]))
        controller.update()
        let summary = try #require(controller.rowViews[id]?.summaryView)
        #expect(summary.showButton.isHidden)
        #expect(summary.diskUtilityButton.isHidden)
    }
}
