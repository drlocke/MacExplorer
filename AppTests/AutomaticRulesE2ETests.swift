import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Automatic rules in the assembled app over a fixture home (RULE-001 … RULE-010): the
    /// command, the window, a rule from a template that sorts a new file, and Undo.
    @Suite(.timeLimit(.minutes(3))) struct AutomaticRulesE2ETests {
        @Test func aRuleFromATemplateSortsANewFile() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let inbox = try fixture.folder("Inbox")
            _ = try fixture.file("Inbox/Old.pdf")
            _ = try await fixture.openKeyWindow(at: inbox)
            let rules = fixture.app.rules
            #expect(!rules.isStarted, "rules never start by themselves in tests")

            _ = await fixture.environment.menuTarget.perform(.toolsCreateRuleForFolder)?.value
            let coordinator = try harness.coordinator
            let model = try #require(coordinator.rulesWindow?.model)
            #expect(model.selection == .gallery)
            model.add(.sortPDFs)
            let rule = try #require(model.selectedRule)
            #expect(rule.folderPath == Location.normalizedPath(inbox.path(percentEncoded: false)))
            await model.waitForPreview()
            guard case .loaded(let preview) = model.preview else {
                Issue.record("no preview")
                return
            }
            #expect(preview.matchCount == 1)

            // Files from more than a second ago are there already.
            try await Task.sleep(for: .milliseconds(2_200))
            rules.start()
            #expect(rules.turnOn(rule.id, includingExistingItems: false))
            await rules.waitUntilIdle()
            _ = try fixture.file("Inbox/New.pdf")
            let target = fixture.home.appending(components: "Documents", "New.pdf")
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(20)), "the rule moves the file") {
                FileManager.default.fileExists(atPath: target.path) && rules.activities.count == 1
            }
            #expect(FileManager.default.fileExists(atPath: inbox.appending(component: "Old.pdf").path))
            let activity = try #require(rules.activities.first)
            #expect(await rules.undo(activity.id) == nil)
            #expect(FileManager.default.fileExists(atPath: inbox.appending(component: "New.pdf").path))
            coordinator.rulesWindow?.window.orderOut(nil)
        }
    }
}
