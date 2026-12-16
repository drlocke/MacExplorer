import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The activity section of the File Operations window (A11Y-G065): transient status-bar
/// messages stay listed after they left the status bar, the last 20, newest first.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct FileOperationsActivityTests {
    private func controller(_ fixture: DialogFixture) -> (FileOperationsWindowController, RecordingWindowPresenter) {
        let presenter = RecordingWindowPresenter()
        return (FileOperationsWindowController(center: fixture.center, environment: fixture.environment, host: fixture.host,
                                               windowPresenter: presenter), presenter)
    }

    @Test func aTransientMessageStaysListedAfterItLeftTheStatusBar() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        fixture.app.feedback.report("3 items copied", category: .feedback, windowID: nil)
        try await eventuallyOnMain("the message is recorded") { controller.model.activity.map(\.text) == ["3 items copied"] }
        fixture.scheduler.advance(by: UserFeedback.displayDuration + 0.1)
        try await eventuallyOnMain("the status bar cleared it") { fixture.app.feedback.message(for: nil) == nil }
        await fixture.settle()
        #expect(controller.model.activity.map(\.text) == ["3 items copied"], "the activity section keeps it")
        controller.update()
        controller.activityDisclosure.isExpanded = true
        #expect(!controller.activityStack.isHidden)
        let texts = controller.activityStack.allSubviews.compactMap { ($0 as? NSTextField)?.stringValue }
        #expect(texts.contains { $0.hasSuffix("3 items copied") })
    }

    @Test func theSectionKeepsTheLastTwentyNewestFirstAndMarksErrors() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        for index in 1...22 {
            fixture.app.feedback.report("Message \(index)", category: .feedback, kind: index == 22 ? .error : .information, windowID: nil)
            try await eventuallyOnMain { controller.model.activity.first?.text == "Message \(index)" }
        }
        #expect(controller.model.activity.count == FileOperationsModel.activityLimit)
        #expect(controller.model.activity.first?.text == "Message 22")
        #expect(controller.model.activity.last?.text == "Message 3")
        #expect(controller.model.activity.first?.kind == .error)
        controller.update()
        controller.activityDisclosure.isExpanded = true
        let errorLabel = try #require(controller.activityStack.allSubviews.compactMap { $0 as? NSTextField }.first { $0.stringValue.hasSuffix("Message 22") })
        #expect(errorLabel.accessibilityLabel()?.contains("Message 22") == true)
        #expect(controller.activityStack.allSubviews.contains { $0 is NSImageView }, "errors carry the warning glyph")
    }

    @Test func windowFileOperationsShowsTheActivityWithoutJobs() async throws {
        let fixture = try await DialogFixture.make()
        let (controller, _) = controller(fixture)
        fixture.app.feedback.report("Nothing to paste", category: .feedback, kind: .error, windowID: nil)
        try await eventuallyOnMain { !controller.model.activity.isEmpty }
        controller.showWindowFromCommand()
        controller.update()
        await fixture.settle()
        controller.update()
        #expect(controller.isShown, "opened by the user, the window stays without rows")
        #expect(withLanguage("en") { loc("ops.progress.activity") } == "Recent activity")
        #expect(withLanguage("de") { loc("ops.progress.activity") } == "Letzte Aktivitäten")
        controller.closeWindow()
        #expect(!controller.isShown)
    }
}
