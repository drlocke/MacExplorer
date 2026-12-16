import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Batch Rename (OPS-094).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct BatchRenameSheetTests {
    static func items(_ names: [String]) -> [FileItem] {
        names.map { FileItem(url: URL(filePath: "/Users/alex/Pictures/\($0)"), kind: .file, typeDescription: "JPEG image") }
    }

    static func sheet(_ names: [String], rules: [SettingValue] = []) -> BulkRenameSheet {
        BulkRenameSheet(request: BulkRenameRequest(items: items(names), lastRules: rules), nameRules: .apfs, locale: Locale(identifier: "en"), timeZone: .gmt)
    }

    @Test func replaceTextPreviewsAndRenames() {
        let sheet = Self.sheet(["IMG_1.jpg", "IMG_2.jpg", "notes.txt"])
        var state = BulkRenameRuleState()
        state.replace = RenamePlan.ReplaceText(find: "IMG", replacement: "Photo")
        sheet.setState(state)
        #expect(sheet.preview.rows.map(\.proposed) == ["Photo_1.jpg", "Photo_2.jpg", "notes.txt"])
        #expect(sheet.renameButton.isEnabled)
    }

    @Test func addTextBeforeAndAfter() {
        let sheet = Self.sheet(["a.jpg", "b.jpg"])
        var state = BulkRenameRuleState()
        state.mode = .addText
        state.add = RenamePlan.AddText(text: "2026 ", position: .beforeName)
        sheet.setState(state)
        #expect(sheet.preview.rows.map(\.proposed) == ["2026 a.jpg", "2026 b.jpg"])
        state.add = RenamePlan.AddText(text: " final", position: .afterName)
        sheet.setState(state)
        #expect(sheet.preview.rows.map(\.proposed) == ["a final.jpg", "b final.jpg"])
    }

    @Test func formatWithStartNumberAndPadding() {
        let sheet = Self.sheet(["x.jpg", "y.jpg"])
        var state = BulkRenameRuleState()
        state.mode = .format
        state.format = RenamePlan.Format(style: .nameAndIndex, customText: "Name", startNumber: 5, minimumDigits: 3)
        sheet.setState(state)
        #expect(sheet.preview.rows.map(\.proposed) == ["Name 005.jpg", "Name 006.jpg"])
        #expect(sheet.startField.integerValue == 5)
        #expect(sheet.digitsPopUp.indexOfSelectedItem == 2)
    }

    @Test func duplicatesAndInvalidNamesDisableRename() {
        let sheet = Self.sheet(["a.jpg", "b.jpg"])
        var state = BulkRenameRuleState()
        state.mode = .format
        state.format = RenamePlan.Format(style: .nameAndDate, customText: "Same")
        sheet.setState(state)
        #expect(!sheet.renameButton.isEnabled)
        #expect(sheet.preview.rows.allSatisfy { $0.issues.contains(.duplicateInBatch) })
        state.mode = .replaceText
        state.replace = RenamePlan.ReplaceText(find: "a", replacement: String(repeating: "x", count: 300))
        sheet.setState(state)
        #expect(!sheet.renameButton.isEnabled)
        #expect(BulkRenameSheet.issueText(sheet.preview.rows[0].issues) != nil)
        #expect(sheet.statusLabel.stringValue.isEmpty == false)
    }

    @Test func collisionsWithOtherItemsAreMarked() {
        let sheet = Self.sheet(["a.jpg"])
        sheet.setTakenNames(["b.jpg"])
        var state = BulkRenameRuleState()
        state.replace = RenamePlan.ReplaceText(find: "a", replacement: "b")
        sheet.setState(state)
        #expect(sheet.preview.rows.first?.issues == [.conflictsWithExistingItem])
        #expect(!sheet.renameButton.isEnabled)
        #expect(withLanguage("en") { BulkRenameSheet.issueText([.conflictsWithExistingItem]) } == "An item with this name already exists.")
    }

    @Test func invalidPatternsAreReported() {
        let sheet = Self.sheet(["a.jpg"])
        var state = BulkRenameRuleState()
        state.replace = RenamePlan.ReplaceText(find: "(", replacement: "x", usesRegularExpression: true)
        sheet.setState(state)
        #expect(sheet.preview.rows.first?.issues == [.invalidPattern])
        #expect(!sheet.renameButton.isEnabled)
    }

    @Test func lastRulesArePrefilledAndRememberedOnRename() async throws {
        let rule = RenamePlan.Rule.addText(RenamePlan.AddText(text: "-v2"))
        let stored = try SettingValue(encoding: rule)
        let fixture = try await DialogFixture.make()
        let dialog = BulkRenameDialog(app: fixture.app, environment: fixture.environment, host: fixture.host)
        let request = BulkRenameRequest(items: Self.items(["a.jpg", "b.jpg"]), lastRules: [stored])
        let run = Task { await dialog.bulkRename(request, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        #expect(sheet.state.mode == .addText)
        #expect(sheet.addField.stringValue == "-v2")
        #expect(sheet.preview.rows.map(\.proposed) == ["a-v2.jpg", "b-v2.jpg"])
        sheet.renameButton.performClick(nil)
        let result = try #require(await run.value)
        #expect(result.renames == [BatchRenameEntry(url: URL(filePath: "/Users/alex/Pictures/a.jpg"), newName: "a-v2.jpg"),
                                   BatchRenameEntry(url: URL(filePath: "/Users/alex/Pictures/b.jpg"), newName: "b-v2.jpg")])
        #expect(result.rules == [stored])
    }

    @Test func unchangedRowsAreNotRenamedAndEscapeCancels() async throws {
        let fixture = try await DialogFixture.make()
        let dialog = BulkRenameDialog(app: fixture.app, environment: fixture.environment, host: fixture.host)
        let request = BulkRenameRequest(items: Self.items(["IMG_1.jpg", "notes.txt"]), lastRules: [])
        let run = Task { await dialog.bulkRename(request, placement: .applicationModal) }
        let presentation = try await fixture.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        #expect(!sheet.renameButton.isEnabled)
        #expect(deliver(Keys.escape, to: presentation.window))
        #expect(await run.value == nil)
        _ = sheet
    }

    @Test func modesAndTextsAreLocalized() {
        withLanguage("de") {
            #expect(BulkRenameRuleState.Mode.allCases.map(\.title) == ["Text ersetzen", "Text hinzufügen", "Format", "Groß-/Kleinschreibung ändern"])
            #expect(loc("bulkRename.title \(3)") == "3 Objekte umbenennen")
            #expect(loc("bulkRename.status.problems \(1)") == "1 Name kann nicht verwendet werden")
        }
        withLanguage("en") {
            #expect(loc("bulkRename.title \(1)") == "Rename 1 Item")
            #expect(loc("bulkRename.status.changes \(2)") == "2 items will be renamed")
        }
    }
}
