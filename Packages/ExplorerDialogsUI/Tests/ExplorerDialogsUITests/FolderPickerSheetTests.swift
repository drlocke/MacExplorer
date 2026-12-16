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

/// The folder picker (OPS-017, OPS-018, OPS-019, CMD-456).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct FolderPickerSheetTests {
    private func make() async throws -> (PropertiesFixture, FolderPickerDialog) {
        let fixture = try await PropertiesFixture.make()
        for folder in ["Desktop", "Documents", "Downloads", "Documents/Work", "Documents/Work/2026", "Documents/Archive"] { fixture.folder(folder) }
        fixture.file("Documents/notes.txt")
        let dialog = FolderPickerDialog(app: fixture.app, environment: fixture.base.environment, host: fixture.host)
        return (fixture, dialog)
    }

    private func rows(of sheet: FolderPickerSheet) -> [FolderPickerNode] {
        (0..<sheet.outlineView.numberOfRows).compactMap { sheet.outlineView.item(atRow: $0) as? FolderPickerNode }
    }

    @Test func textsFollowThePurposeAndTheItemCount() {
        withLanguage("en") {
            #expect(FolderPickerTexts.title(for: .moveTo) == "Move Items")
            #expect(FolderPickerTexts.prompt(for: .copyTo) == "Copy")
            #expect(FolderPickerTexts.message(for: FolderPickerRequest(purpose: .moveTo, itemCount: 1), itemName: "Report.pdf")
                == "Select the place where you want to move “Report.pdf”. Then click the Move button.")
            #expect(FolderPickerTexts.message(for: FolderPickerRequest(purpose: .moveTo, itemCount: 3), itemName: nil)
                == "Select the place where you want to move these 3 items. Then click the Move button.")
            #expect(FolderPickerTexts.prompt(for: .extractTo) == "Extract")
        }
        withLanguage("de") {
            #expect(FolderPickerTexts.title(for: .copyTo) == "Objekte kopieren")
            #expect(FolderPickerTexts.message(for: FolderPickerRequest(purpose: .copyTo, itemCount: 1), itemName: "Bericht.pdf")
                == "Wähle den Ort aus, an den du „Bericht.pdf“ kopieren möchtest. Klicke dann auf „Kopieren“.")
            #expect(FolderPickerTexts.prompt(for: .moveTo) == "Verschieben")
            #expect(loc("folderPicker.newFolder") == "Neuer Ordner")
        }
    }

    @Test func recentDestinationsComeBeforeTheLocations() async throws {
        let (fixture, dialog) = try await make()
        let recent = fixture.base.url("Documents/Work")
        let request = FolderPickerRequest(purpose: .moveTo, itemCount: 2, recentDestinations: [recent])
        let run = Task { await dialog.chooseFolder(request, placement: .applicationModal) }
        let presentation = try await fixture.base.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        let nodes = rows(of: sheet)
        #expect(nodes.first?.kind == .header(loc("folderPicker.section.recent")))
        #expect(nodes.dropFirst().first?.url?.dialogPath == recent.dialogPath)
        let home = fixture.app.homeDirectory
        let locations = nodes.dropFirst(2)
        #expect(locations.first?.kind == .header(loc("folderPicker.section.locations")))
        #expect(locations.dropFirst().prefix(4).compactMap { $0.url?.dialogPath }
            == [home, home.appending(component: "Desktop"), home.appending(component: "Documents"), home.appending(component: "Downloads")].map(\.dialogPath))
        #expect(sheet.chooseButton.title == loc("folderPicker.button.move"))
        #expect(sheet.selectedFolder?.dialogPath == recent.dialogPath)
        #expect(deliver(Keys.escape, to: presentation.window))
        #expect(await run.value == nil)
    }

    @Test func theInitialFolderIsRevealedAndCommandUpShowsTheParent() async throws {
        let (fixture, dialog) = try await make()
        let target = fixture.base.url("Documents/Work/2026")
        let request = FolderPickerRequest(purpose: .copyTo, itemCount: 1, initialFolder: target)
        let run = Task { await dialog.chooseFolder(request, placement: .applicationModal, itemName: "a.txt") }
        let presentation = try await fixture.base.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        try await eventuallyOnMain("initial folder selected") { sheet.selectedFolder?.dialogPath == target.dialogPath }
        let selected = try #require(sheet.outlineView.item(atRow: sheet.outlineView.selectedRow) as? FolderPickerNode)
        #expect(selected.url?.dialogPath == target.dialogPath)
        #expect(sheet.pathField.stringValue == target.dialogPath)
        sheet.outlineView.keyDown(with: keyEvent(String(UnicodeScalar(UInt16(NSUpArrowFunctionKey)) ?? " "), keyCode: 126, modifiers: .command))
        let parent = fixture.base.url("Documents/Work")
        try await eventuallyOnMain("parent selected") { sheet.selectedFolder?.dialogPath == parent.dialogPath }
        #expect((sheet.outlineView.item(atRow: sheet.outlineView.selectedRow) as? FolderPickerNode)?.url?.dialogPath == parent.dialogPath)
        #expect(sheet.outlineView.isItemExpanded(sheet.outlineView.item(atRow: sheet.outlineView.selectedRow)))
        _ = presentation
        sheet.chooseButton.performClick(nil)
        #expect(await run.value?.dialogPath == parent.dialogPath)
    }

    @Test func onlyFoldersAreListed() async throws {
        let (fixture, dialog) = try await make()
        let documents = fixture.base.url("Documents")
        let run = Task { await dialog.chooseFolder(FolderPickerRequest(purpose: .chooseFolder, initialFolder: documents), placement: .applicationModal) }
        let presentation = try await fixture.base.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        try await eventuallyOnMain("documents selected") { sheet.selectedFolder?.dialogPath == documents.dialogPath }
        let node = try #require(sheet.outlineView.item(atRow: sheet.outlineView.selectedRow) as? FolderPickerNode)
        sheet.outlineView.expandItem(node)
        try await eventuallyOnMain("children listed") { sheet.outlineView.numberOfChildren(ofItem: node) == 2 }
        let names = (0..<sheet.outlineView.numberOfChildren(ofItem: node)).compactMap { (sheet.outlineView.child($0, ofItem: node) as? FolderPickerNode)?.title }
        #expect(Set(names) == ["Work", "Archive"])
        #expect(deliver(Keys.escape, to: presentation.window))
        _ = await run.value
    }

    @Test func aTypedPathIsRevealed() async throws {
        let (fixture, dialog) = try await make()
        let run = Task { await dialog.chooseFolder(FolderPickerRequest(purpose: .moveTo, itemCount: 2), placement: .applicationModal) }
        let presentation = try await fixture.base.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        sheet.pathField.stringValue = "~/Documents/Archive"
        _ = sheet.pathField.sendAction(sheet.pathField.action, to: sheet.pathField.target)
        let archive = fixture.base.url("Documents/Archive")
        try await eventuallyOnMain("typed folder selected") { sheet.selectedFolder?.dialogPath == archive.dialogPath }
        #expect(deliver(Keys.returnKey, to: presentation.window))
        #expect(await run.value?.dialogPath == archive.dialogPath)
    }

    @Test func newFolderCreatesAndSelectsTheFolder() async throws {
        let (fixture, dialog) = try await make()
        let documents = fixture.base.url("Documents")
        let run = Task { await dialog.chooseFolder(FolderPickerRequest(purpose: .moveTo, itemCount: 1, initialFolder: documents), placement: .applicationModal) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(dialog.currentSheet)
        try await eventuallyOnMain("documents selected") { sheet.selectedFolder?.dialogPath == documents.dialogPath }
        #expect(sheet.newFolderButton.isEnabled)
        let create = Task { await sheet.createFolder() }
        try await fixture.waitForIntents(1)
        guard case .newFolder(let parent, let name)? = fixture.intents.last else {
            Issue.record("a New Folder intent")
            return
        }
        #expect(parent.dialogPath == documents.dialogPath)
        #expect(name == nil)
        let created = fixture.folder("Documents/New folder")
        try await eventuallyOnMain("job running") { !fixture.base.center.activeJobs.isEmpty }
        for job in fixture.base.center.activeJobs { try await fixture.base.finish(job.id, outcome: OperationOutcome(createdItems: [created])) }
        await create.value
        try await eventuallyOnMain("new folder selected") { sheet.selectedFolder?.dialogPath == created.dialogPath }
        sheet.chooseButton.performClick(nil)
        #expect(await run.value?.dialogPath == created.dialogPath)
    }
}

/// Go to Folder (D-35, NAV-030).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct GoToFolderSheetTests {
    private func make(history: [String] = [], initialText: String = "") async throws -> (PropertiesFixture, GoToFolderDialog, Task<String?, Never>, GoToFolderSheet,
                                                                                         RecordingDialogHost.Presentation) {
        let fixture = try await PropertiesFixture.make()
        for folder in ["Desktop", "Documents", "Downloads", "Documents/Work", ".hidden"] { fixture.folder(folder) }
        fixture.file("Doc notes.txt")
        let dialog = GoToFolderDialog(app: fixture.app, environment: fixture.base.environment, host: fixture.host)
        let request = GoToFolderRequest(initialText: initialText, history: history, currentLocation: .folder(fixture.base.url("Documents")))
        let run = Task { await dialog.goToFolder(request, placement: .applicationModal) }
        let presentation = try await fixture.base.waitForPresentation()
        guard let sheet = dialog.currentSheet else { throw FixtureError.missingDialog }
        return (fixture, dialog, run, sheet, presentation)
    }

    @Test func anEmptyFieldShowsTheHistory() async throws {
        let (_, _, run, sheet, presentation) = try await make(history: ["~/Downloads", "/Library/Fonts"])
        #expect(sheet.suggestions.map(\.kind) == [.history, .history])
        #expect(sheet.suggestions.map(\.insertionText) == ["~/Downloads", "/Library/Fonts"])
        #expect(!sheet.goButton.isEnabled)
        #expect(deliver(Keys.escape, to: presentation.window))
        #expect(await run.value == nil)
    }

    @Test func childrenCompleteFoldersFirstThenHistory() async throws {
        let (fixture, _, run, sheet, presentation) = try await make(history: ["~/Downloads", "/tmp"])
        await sheet.setText("~/Do")
        #expect(sheet.suggestions.map(\.insertionText) == ["~/Documents/", "~/Downloads/", "~/Doc notes.txt", "~/Downloads"])
        #expect(sheet.suggestions.map(\.kind) == [.folder, .folder, .file, .history])
        #expect(sheet.suggestions.first?.detail == fixture.base.url("Documents").dialogPath)
        await sheet.setText("~/do")
        #expect(sheet.suggestions.first?.insertionText == "~/Documents/")
        await sheet.setText("~/")
        #expect(!sheet.suggestions.contains { $0.title == ".hidden" })
        await sheet.setText("~/.h")
        #expect(sheet.suggestions.map(\.title) == [".hidden"])
        await sheet.setText("Wo")
        #expect(sheet.suggestions.map(\.insertionText) == ["Work/"])
        #expect(deliver(Keys.escape, to: presentation.window))
        _ = await run.value
    }

    @Test func arrowsPutTheSuggestionIntoTheFieldAndTabCompletes() async throws {
        let (_, _, run, sheet, presentation) = try await make()
        await sheet.setText("~/Do")
        let textView = NSTextView()
        #expect(sheet.control(sheet.field, textView: textView, doCommandBy: #selector(NSResponder.moveDown(_:))))
        #expect(sheet.field.stringValue == "~/Documents/")
        #expect(sheet.control(sheet.field, textView: textView, doCommandBy: #selector(NSResponder.moveDown(_:))))
        #expect(sheet.field.stringValue == "~/Downloads/")
        #expect(sheet.control(sheet.field, textView: textView, doCommandBy: #selector(NSResponder.moveUp(_:))))
        #expect(sheet.field.stringValue == "~/Documents/")
        await sheet.setText("~/Docu")
        #expect(sheet.control(sheet.field, textView: textView, doCommandBy: #selector(NSResponder.insertTab(_:))))
        #expect(sheet.field.stringValue == "~/Documents/")
        try await eventuallyOnMain("suggestions of the completed folder") { sheet.suggestions.map(\.insertionText) == ["~/Documents/Work/"] }
        #expect(!sheet.control(sheet.field, textView: textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        #expect(deliver(Keys.returnKey, to: presentation.window))
        #expect(await run.value == "~/Documents/")
    }

    @Test func returnGoesWithTheTrimmedText() async throws {
        let (_, _, run, sheet, presentation) = try await make(initialText: "  /Library  ")
        #expect(sheet.goButton.isEnabled)
        #expect(deliver(Keys.returnKey, to: presentation.window))
        #expect(await run.value == "/Library")
    }

    @Test func textsAreLocalized() {
        withLanguage("de") {
            #expect(loc("goToFolder.title") == "Gehe zum Ordner")
            #expect(loc("goToFolder.go") == "Öffnen")
            #expect(loc("accessibility.goToFolder.suggestions \(2)") == "2 Vorschläge")
        }
        withLanguage("en") {
            #expect(loc("accessibility.goToFolder.suggestions \(1)") == "1 suggestion")
        }
    }
}
