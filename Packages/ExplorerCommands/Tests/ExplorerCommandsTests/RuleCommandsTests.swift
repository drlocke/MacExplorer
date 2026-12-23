import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Automatic Rules and Create Rule for This Folder… (RULE-001, RULE-003).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct RuleCommandsTests {
    @Test func theCommandsOpenTheWindowOfTheRules() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Scans")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        #expect(await fixture.perform(.toolsAutomaticRules) == .performed)
        guard case .showAutomaticRules(nil) = fixture.dialogs.calls.last else {
            Issue.record("the window opens without a folder")
            return
        }

        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(!fixture.state(.toolsCreateRuleForFolder).isEnabled, "a file is not watched")
        try await fixture.select(["Documents/Scans"], in: tab)
        #expect(await fixture.perform(.toolsCreateRuleForFolder) == .performed)
        guard case .showAutomaticRules(let folder?) = fixture.dialogs.calls.last else {
            Issue.record("no folder")
            return
        }
        #expect(folder.lastPathComponent == "Scans")
        tab.selection.selectNone()
        #expect(await fixture.perform(.toolsCreateRuleForFolder) == .performed)
    }
}
