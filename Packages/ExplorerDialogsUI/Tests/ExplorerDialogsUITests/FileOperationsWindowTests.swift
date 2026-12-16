import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The File Operations window (OPS-041 … OPS-044, OPS-047, OPS-052, OPS-G034): rows, More
/// details, automatic showing and hiding, keys and controls — bound to the Model's
/// `FileOperationCenter` over a scripted engine.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct FileOperationsWindowTests {
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func controller(_ fixture: DialogFixture) -> (FileOperationsWindowController, RecordingWindowPresenter) {
        let presenter = RecordingWindowPresenter()
        let controller = FileOperationsWindowController(center: fixture.center, environment: fixture.environment, host: fixture.host,
                                                        windowPresenter: presenter)
        return (controller, presenter)
    }

    /// The row of a job, brought up to date in the current (task-local) language: the
    /// controller's own updates run on later main-queue turns, outside a forced language.
    private func row(_ controller: FileOperationsWindowController, _ id: UUID) async throws -> FileOperationRowView {
        controller.update()
        try await eventuallyOnMain { controller.rowViews[id] != nil }
        controller.update()
        guard let view = controller.rowViews[id] else { throw FixtureError.missingView }
        return view
    }

    // MARK: Rows (OPS-041)

    @Test func rowsShowTheHeadlineAndTheStatus() async throws {
        let fixture = try await DialogFixture.make()
        try await inLanguage("en") {
            let (controller, _) = controller(fixture)
            let id = try await fixture.submit(progress(items: 3, phase: .discovering))
            let view = try await row(controller, id)
            #expect(view.row.headline == "Copying 3 items from “Documents” to “Downloads”")
            #expect(view.statusLabel.stringValue == "Discovering items…")
            #expect(view.progressBar.fraction == nil)
            try await fixture.report(id) { $0.phase = .running; $0.totalBytes = 1_000; $0.completedBytes = 450 }
            controller.update()
            #expect(view.statusLabel.stringValue == "45% complete")
            #expect(view.progressBar.fraction == 0.45)
            #expect(view.progressBar.tint == .accent)
            #expect(!view.pauseButton.isHidden)
            #expect(!view.cancelButton.isHidden)
            #expect(view.startNowButton.isHidden)
            #expect(controller.panel.title == "File Operations")
            #expect(controller.panel.subtitle == "45% complete")
        }
        try await inLanguage("de") {
            let (controller, _) = controller(fixture)
            let id = try await fixture.submit(progress(items: 1, phase: .running))
            let view = try await row(controller, id)
            #expect(view.row.headline == "1 Objekt wird von „Documents“ nach „Downloads“ kopiert")
            #expect(controller.panel.title == "Dateivorgänge")
        }
    }

    @Test func pausedRowsAreOrangeAndOfferResume() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        try await inLanguage("en") {
            let id = try await fixture.submit(progress(items: 3, bytes: 100, doneBytes: 45, phase: .paused))
            let view = try await row(controller, id)
            #expect(view.statusLabel.stringValue == "Paused – 45% complete")
            #expect(view.progressBar.tint == .paused)
            #expect(view.pauseButton.controlLabel.label == "Resume")
            #expect(view.pauseButton.controlLabel.help == "Resume copying to “Downloads”")
            view.pauseButton.performClick(nil)
            try await eventuallyOnMain { fixture.runner.controlCalls.contains { $0.0 == "resume" && $0.1 == id } }
        }
    }

    @Test func rowsWaitingForADecisionAreRedAndWaitingRowsOfferStartNow() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        try await inLanguage("en") {
            let deciding = try await fixture.submit(progress(items: 3, phase: .waitingForDecision))
            #expect(try await row(controller, deciding).progressBar.tint == .attention)
            let waiting = try await fixture.submit(progress(items: 3, phase: .waitingForAdmission))
            let view = try await row(controller, waiting)
            #expect(view.statusLabel.stringValue == "Waiting…")
            #expect(!view.startNowButton.isHidden)
            #expect(view.startNowButton.title == "Start Now")
            view.startNowButton.performClick(nil)
            try await eventuallyOnMain { fixture.runner.controlCalls.contains { $0.0 == "startNow" && $0.1 == waiting } }
        }
    }

    @Test func cancelAndPauseButtonsReachTheEngine() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        let id = try await fixture.submit(progress(items: 3, phase: .running))
        let view = try await row(controller, id)
        view.pauseButton.performClick(nil)
        view.cancelButton.performClick(nil)
        try await eventuallyOnMain { fixture.runner.controlCalls.count == 2 }
        #expect(fixture.runner.controlCalls.map(\.0) == ["pause", "cancel"])
    }

    // MARK: More details (OPS-042)

    @Test func moreDetailsShowNameTimeItemsSpeedAndTheGraph() async throws {
        let fixture = try await DialogFixture.make(settings: [AppSettings.Keys.uiFileOperationsShowMoreDetails.name: .bool(true)])
        let (controller, _) = controller(fixture)
        let samples = [OperationProgress.SpeedSample(percentComplete: 10, bytesPerSecond: 1_000_000),
                       OperationProgress.SpeedSample(percentComplete: 20, bytesPerSecond: 2_000_000)]
        let job = progress(items: 50, bytes: 4_000_000_000, done: 8, doneBytes: 564_026_163, current: "IMG_4211.HEIC", started: Self.start,
                           updated: Self.start.addingTimeInterval(10), speed: 12_900_000, samples: samples)
        try await inLanguage("en") {
            let id = try await fixture.submit(job)
            let view = try await row(controller, id)
            #expect(!view.detailsStack.isHidden)
            #expect(view.currentItemLabel.stringValue == "Name: IMG_4211.HEIC")
            #expect(view.currentItemLabel.accessibilityLabel() == "Now copying: IMG_4211.HEIC")
            #expect(view.timeRemainingLabel.stringValue.hasPrefix("Time remaining: About "))
            #expect(view.itemsRemainingLabel.stringValue == "Items remaining: 42 (3.20 GB)")
            #expect(view.speedLabel.stringValue == "Speed: 12.3 MB/s")
            #expect(!view.speedGraph.isHidden)
            #expect(view.speedGraph.data.samples == samples)
            #expect(view.speedGraph.data.currentSpeed == 12_900_000)
            #expect(controller.moreDetailsTitle.title == "Fewer details")
        }
        try await inLanguage("de") {
            let id = try await fixture.submit(job)
            let view = try await row(controller, id)
            #expect(view.itemsRemainingLabel.stringValue == "Verbleibende Objekte: 42 (3,20 GB)")
            #expect(view.timeRemainingLabel.stringValue.hasPrefix("Verbleibende Zeit: Ungefähr "))
        }
    }

    @Test func timeRemainingIsCalculatingDuringTheFirstTwoSeconds() async throws {
        let fixture = try await DialogFixture.make(settings: [AppSettings.Keys.uiFileOperationsShowMoreDetails.name: .bool(true)])
        let (controller, _) = controller(fixture)
        try await inLanguage("en") {
            let id = try await fixture.submit(progress(items: 5, bytes: 1_000, doneBytes: 100, started: Self.start, updated: Self.start.addingTimeInterval(1),
                                                       speed: 100))
            let view = try await row(controller, id)
            #expect(view.timeRemainingLabel.stringValue == "Time remaining: Calculating…")
        }
    }

    @Test func theDetailsStateIsStickyAcrossOperationsAndLaunches() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        #expect(!controller.model.showsMoreDetails)
        let id = try await fixture.submit(progress(items: 5))
        let view = try await row(controller, id)
        #expect(view.detailsStack.isHidden)
        controller.moreDetailsTitle.performClick(nil)
        #expect(controller.model.showsMoreDetails)
        #expect(!view.detailsStack.isHidden)
        try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.uiFileOperationsShowMoreDetails] }
        let (second, _) = self.controller(fixture)
        #expect(second.model.showsMoreDetails)
    }

    @Test func sizesFollowTheSizeUnitsSetting() async throws {
        let fixture = try await DialogFixture.make(settings: [AppSettings.Keys.uiFileOperationsShowMoreDetails.name: .bool(true),
                                                              AppSettings.Keys.viewSizeUnits.name: .string("decimal")])
        let (controller, _) = controller(fixture)
        try await inLanguage("en") {
            let id = try await fixture.submit(progress(items: 50, bytes: 4_010_000_000, done: 8, doneBytes: 800_000_000))
            let view = try await row(controller, id)
            #expect(view.itemsRemainingLabel.stringValue == "Items remaining: 42 (3.21 GB)")
        }
    }

    // MARK: Showing and hiding (OPS-041)

    @Test func theWindowAppearsOnlyForJobsStillRunningAfterOneSecond() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, presenter) = controller(fixture)
        let fast = try await fixture.submit(progress(items: 1))
        fixture.scheduler.advance(by: 0.5)
        try await fixture.finish(fast)
        await fixture.settle()
        fixture.scheduler.advance(by: 1)
        #expect(presenter.calls.isEmpty, "fast operations never flash a window")
        #expect(controller.automaticShowCount == 0)

        let slow = try await fixture.submit(progress(items: 1))
        await fixture.settle()
        fixture.scheduler.advance(by: 0.9)
        #expect(!controller.isShown)
        fixture.scheduler.advance(by: 0.2)
        #expect(controller.isShown)
        #expect(presenter.calls == [.orderFront(makeKey: false)], "the window never takes keyboard focus")
        try await fixture.finish(slow)
        try await eventuallyOnMain { !controller.isShown }
    }

    @Test func closingOnlyHidesAndNewJobsBringTheWindowBack() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, presenter) = controller(fixture)
        let first = try await fixture.submit(progress(items: 1))
        await fixture.settle()
        fixture.scheduler.advance(by: 1.1)
        #expect(controller.isShown)
        controller.closeWindow()
        #expect(!controller.isShown)
        #expect(fixture.center.job(first)?.isFinished == false, "closing never stops operations")
        try await fixture.report(first) { $0.completedItems = 0 }
        fixture.scheduler.advance(by: 5)
        #expect(!controller.isShown, "running jobs do not bring it back")
        _ = try await fixture.submit(progress(items: 2))
        await fixture.settle()
        fixture.scheduler.advance(by: 1.1)
        #expect(controller.isShown)
        controller.toggleWindow()
        #expect(!controller.isShown)
        controller.toggleWindow()
        #expect(controller.isShown)
        #expect(presenter.calls.last == .orderFront(makeKey: true), "Window ▸ File Operations makes it key")
    }

    @Test func rowsWithASummaryStayAfterTheirJobEnded() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        let clean = try await fixture.submit(progress(items: 1))
        let partial = try await fixture.submit(progress(items: 3))
        await fixture.settle()
        fixture.scheduler.advance(by: 1.1)
        #expect(controller.isShown)
        try await fixture.finish(clean)
        try await eventuallyOnMain { controller.rowViews[clean] == nil }
        let failure = OperationFailure(error: ExplorerError(.accessDenied, url: URL(filePath: "/x/a.txt")), item: URL(filePath: "/x/a.txt"))
        try await fixture.finish(partial, outcome: OperationOutcome(skippedItems: [URL(filePath: "/x/b.txt")], failures: [failure]))
        let view = try await row(controller, partial)
        try await eventuallyOnMain { view.summaryView != nil }
        #expect(controller.isShown)
        #expect(view.summaryView?.summary.entries.count == 2)
        #expect(!view.dismissButton.isHidden)
        view.dismissButton.performClick(nil)
        try await eventuallyOnMain { controller.rowViews[partial] == nil }
        try await eventuallyOnMain { !controller.isShown }
    }

    @Test func theWindowHeightIsCappedAtSixtyPercentOfTheScreen() async throws {
        let fixture = try await DialogFixture.make(settings: [AppSettings.Keys.uiFileOperationsShowMoreDetails.name: .bool(true)])
        let (controller, _) = controller(fixture)
        for _ in 0..<20 { _ = try await fixture.submit(progress(items: 10, bytes: 1_000, doneBytes: 100)) }
        try await eventuallyOnMain { controller.rowViews.count == 20 }
        controller.update()
        let content = controller.panel.contentRect(forFrameRect: controller.panel.frame)
        #expect(content.height <= controller.maximumContentHeight + 0.5)
        #expect(controller.orderedJobIDs.count == 20)
    }

    @Test func theSubtitleCombinesSeveralJobs() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        try await inLanguage("en") {
            _ = try await fixture.submit(progress(items: 2, bytes: 100, doneBytes: 30))
            let id = try await fixture.submit(progress(items: 2, bytes: 100, doneBytes: 44))
            _ = try await row(controller, id)
            #expect(controller.panel.subtitle == "2 operations – 37% complete")
        }
    }

    // MARK: Keys (Appendix A §3.3)

    @Test func escapeCancelsTheFocusedCopyAtOnce() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        let id = try await fixture.submit(progress(.copy, items: 2))
        _ = try await row(controller, id)
        #expect(controller.panel.performKeyEquivalent(with: Keys.escape))
        try await eventuallyOnMain { fixture.runner.controlCalls.contains { $0.0 == "cancel" && $0.1 == id } }
        #expect(fixture.host.presentations.isEmpty)
    }

    @Test func escapeOnAMoveAsksFirst() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        try await inLanguage("en") {
            let id = try await fixture.submit(progress(.move, items: 2), destination: URL(filePath: "/Users/alex/Archive", directoryHint: .isDirectory))
            let view = try await row(controller, id)
            _ = view.becomeFirstResponder()
            #expect(controller.model.focusedJobID == id)
            #expect(controller.panel.performKeyEquivalent(with: Keys.escape))
            let presentation = try await fixture.waitForPresentation()
            #expect(presentation.placement == .sheet(parent: controller.panel))
            let texts = presentation.window.allLabelTexts
            #expect(texts.contains("Stop moving?"))
            #expect(texts.contains("Items already moved stay in “Archive”."))
            #expect(fixture.runner.controlCalls.isEmpty)
            _ = deliver(Keys.returnKey, to: presentation.window)
            try await eventuallyOnMain { fixture.runner.controlCalls.contains { $0.0 == "cancel" && $0.1 == id } }
        }
    }

    @Test func spacePausesAndResumesTheFocusedJob() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        let id = try await fixture.submit(progress(items: 2, phase: .running))
        _ = try await row(controller, id)
        #expect(controller.panel.performKeyEquivalent(with: Keys.space))
        try await fixture.report(id) { $0.phase = .paused }
        #expect(controller.panel.performKeyEquivalent(with: Keys.space))
        try await eventuallyOnMain { fixture.runner.controlCalls.count == 2 }
        #expect(fixture.runner.controlCalls.map(\.0) == ["pause", "resume"])
    }

    // MARK: Decisions

    @Test func decisionSheetsBringTheWindowForward() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, presenter) = controller(fixture)
        fixture.isActive = false
        controller.showOperationsWindowForDecision()
        #expect(presenter.calls == [.orderFront(makeKey: false)])
        fixture.isActive = true
        controller.showOperationsWindowForDecision()
        #expect(presenter.calls.last == .orderFront(makeKey: true))
        #expect(controller.isOperationsWindowVisible)
        #expect(controller.operationsWindow === controller.panel)
    }

    @Test func theWindowIsAStandardWindowListedInTheWindowMenu() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        #expect(!controller.panel.isExcludedFromWindowsMenu)
        #expect(controller.panel.styleMask.contains(.closable))
        #expect(controller.panel.accessibilitySubrole() == .standardWindow)
        #expect(!controller.panel.isFloatingPanel)
        #expect(!controller.panel.hidesOnDeactivate)
    }
}
