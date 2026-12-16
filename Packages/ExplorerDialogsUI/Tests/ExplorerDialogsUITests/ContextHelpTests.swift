import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The "?" buttons of Settings panes, Properties tabs and dialogs (MAC-G084): each opens the
/// help topic of its pane, tab or dialog through `help.macExplorerHelp` with the anchor as
/// payload.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ContextHelpTests {
    /// The anchors `help.macExplorerHelp` was asked to open (`nil` = no anchor).
    final class HelpLog {
        var anchors: [String?] = []
    }

    static func recordHelp(_ app: AppModel) -> HelpLog {
        let log = HelpLog()
        app.commands.register(BlockCommandHandler([.helpMacExplorerHelp]) { _, context in
            if case .string(let anchor)? = context.payload { log.anchors.append(anchor) } else { log.anchors.append(nil) }
            return .performed
        })
        return log
    }

    @Test func theAnchorsAreStableAndUnique() {
        #expect(ContextHelp.anchor(for: SettingsTab.general) == "settings-general")
        #expect(ContextHelp.anchor(for: SettingsTab.advanced) == "settings-advanced")
        #expect(ContextHelp.anchor(for: PropertiesTabID.general) == "properties")
        #expect(ContextHelp.anchor(for: PropertiesTabID.previousVersions) == "properties-previous-versions")
        #expect(ContextHelp.anchor(for: PropertiesTabID.tools) == ContextHelp.anchor(for: PropertiesTabID.hardware))
        let anchors = ContextHelp.allAnchors
        #expect(Set(anchors).count == anchors.count)
        #expect(anchors.allSatisfy { anchor in anchor.allSatisfy { $0.isLowercase || $0 == "-" } })
        #expect(anchors.contains("copy-move") && anchors.contains("rename") && anchors.contains("views"))
    }

    @Test func theButtonIsTheSystemHelpButtonWithALocalizedLabel() {
        var opened: [String] = []
        let button = inLanguageSync("en") { ContextHelpButton(anchor: "rename") { opened.append($0) } }
        #expect(button.bezelStyle == .helpButton)
        #expect(button.accessibilityLabel() == "Help")
        #expect(button.accessibilityHelp() == "Opens the help topic for this window.")
        #expect(button.toolTip == "Opens the help topic for this window.")
        #expect(button.accessibilityIdentifier() == "help.rename")
        button.performClick(nil)
        #expect(opened == ["rename"])
        let german = inLanguageSync("de") { ContextHelpButton(anchor: "rename") { _ in } }
        #expect(german.accessibilityLabel() == "Hilfe")
        #expect(german.accessibilityHelp() == "Öffnet das Hilfethema zu diesem Fenster.")
    }

    @Test func everySettingsPaneOpensItsOwnHelpTopic() async throws {
        let fixture = try await SettingsFixture.make()
        let log = Self.recordHelp(fixture.app)
        for tab in SettingsTab.allCases {
            let result = await fixture.model.showHelp(for: tab)
            #expect(result == .performed)
        }
        #expect(log.anchors == SettingsTab.allCases.map { "settings-\($0.rawValue)" })
    }

    @Test func thePropertiesButtonOpensTheTopicOfTheSelectedTab() async throws {
        let fixture = try await PropertiesFixture.make()
        let log = Self.recordHelp(fixture.app)
        let url = fixture.file("Documents/Report.txt")
        let controller = try await fixture.open([url])
        let button = try #require(controller.helpButton)
        #expect(button.window === controller.window)
        #expect(button.anchor == "properties")
        button.performClick(nil)
        try await eventuallyOnMain("the General topic opens") { log.anchors.count == 1 }
        #expect(log.anchors == ["properties"])
        for id in controller.tabIDs {
            controller.select(id)
            #expect(button.anchor == ContextHelp.anchor(for: id), "\(id)")
        }
        let other = try #require(controller.tabIDs.first { $0 != .general })
        controller.select(other)
        button.performClick(nil)
        try await eventuallyOnMain("the tab's topic opens") { log.anchors.count == 2 }
        #expect(log.anchors.last == ContextHelp.anchor(for: other))
    }

    @Test func withoutTheAppsHelpNoButtonIsShown() async throws {
        let fixture = try await DialogFixture.make()
        fixture.environment.showHelp = nil
        let dialog = ReplaceOrSkipDialog(conflicts: [conflict("report.docx")], job: ConflictDialogsTests.job, environment: fixture.environment)
        #expect(dialog.helpButton == nil)
        #expect(ContextHelpButton.make(anchor: "rename", environment: fixture.environment) == nil)
    }

    @Test func theConflictDialogsOpenTheCopyAndMoveTopic() async throws {
        let fixture = try await DialogFixture.make()
        let log = Self.recordHelp(fixture.app)
        let replace = ReplaceOrSkipDialog(conflicts: [conflict("report.docx")], job: ConflictDialogsTests.job, environment: fixture.environment)
        let help = try #require(replace.helpButton)
        #expect(help.window === replace.window)
        help.performClick(nil)
        let conflicts = FileConflictsDialog(conflicts: [conflict("a.txt"), conflict("b.txt")], job: ConflictDialogsTests.job,
                                            environment: fixture.environment)
        let compareHelp = try #require(conflicts.helpButton)
        #expect(compareHelp.window === conflicts.window)
        compareHelp.performClick(nil)
        try await eventuallyOnMain("both topics open") { log.anchors.count == 2 }
        #expect(log.anchors == ["copy-move", "copy-move"])
    }

    @Test func batchRenameAndChooseDetailsOpenTheirTopics() async throws {
        let fixture = try await DialogFixture.make()
        let log = Self.recordHelp(fixture.app)
        let rename = BulkRenameDialog(app: fixture.app, environment: fixture.environment, host: fixture.host)
        let items = ["a.jpg", "b.jpg"].map { FileItem(url: URL(filePath: "/Users/alex/Pictures/\($0)"), kind: .file, typeDescription: "JPEG image") }
        let renameRun = Task { await rename.bulkRename(BulkRenameRequest(items: items, lastRules: []), placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let renameSheet = try #require(rename.currentSheet)
        let renameHelp = try #require(renameSheet.helpButton)
        #expect(renameHelp.window === renameSheet.window)
        renameHelp.performClick(nil)
        renameSheet.cancelButton.performClick(nil)
        #expect(await renameRun.value == nil)

        let details = ChooseDetailsDialog(environment: fixture.environment, host: fixture.host)
        let detailsRun = Task { await details.chooseDetails(ChooseDetailsSheetTests.request(), placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let detailsSheet = try #require(details.currentSheet)
        let detailsHelp = try #require(detailsSheet.helpButton)
        #expect(detailsHelp.window === detailsSheet.window)
        detailsHelp.performClick(nil)
        detailsSheet.cancelButton.performClick(nil)
        #expect(await detailsRun.value == nil)
        try await eventuallyOnMain("both topics open") { log.anchors.count == 2 }
        #expect(log.anchors == ["rename", "views"])
    }
}
