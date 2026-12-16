import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerOperations
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// New from Template (D-44, OPS-098).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct NewFromTemplateSheetTests {
    private var request: NewFromTemplateRequest {
        NewFromTemplateRequest(destination: URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory),
                               templates: [.builtIn(.textDocument), .builtIn(.markdownDocument),
                                           .user(URL(filePath: "/Templates/Project", directoryHint: .isDirectory), isFolder: true)])
    }

    @Test func theNameFollowsTheTemplateUntilEdited() {
        let model = NewFromTemplateModel(request: request)
        #expect(model.selectedIndex == 0)
        #expect(model.name == NewItemTemplate.builtIn(.textDocument).defaultName)
        model.select(1)
        #expect(model.name == NewItemTemplate.builtIn(.markdownDocument).defaultName)
        #expect(model.result?.name == "")
        model.setName("Notes.md")
        model.select(0)
        #expect(model.name == "Notes.md")
        #expect(model.result?.name == "Notes.md")
        #expect(model.result?.template.id == "builtIn.textDocument")
        model.setName("a:b")
        #expect(model.result == nil)
        #expect(NewFromTemplateModel.symbolName(of: request.templates[2]) == "folder")
    }

    @Test func theSheetCreatesTheChosenTemplate() async throws {
        let fixture = try await DialogFixture.make()
        let dialogs = ItemDialogs(environment: fixture.environment, host: fixture.host)
        let task = Task { await dialogs.newFromTemplate(request, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        let sheet = try #require(dialogs.currentTemplateSheet)
        #expect(sheet.tableView.numberOfRows == 3)
        sheet.tableView.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
        #expect(sheet.nameField.stringValue == "Project")
        sheet.createButton.performClick(nil)
        let result = try #require(await task.value)
        #expect(result.template.isFolder)
    }

    @Test func noTemplatesMeansNoSheet() async throws {
        let fixture = try await DialogFixture.make()
        let dialogs = ItemDialogs(environment: fixture.environment, host: fixture.host)
        let empty = NewFromTemplateRequest(destination: URL(filePath: "/tmp"), templates: [])
        #expect(await dialogs.newFromTemplate(empty, placement: .applicationModal) == nil)
        #expect(fixture.host.presentations.isEmpty)
    }
}

/// Save Search (SRCH-089, D-59).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SaveSearchPanelTests {
    @Test func thePanelIsAskedWithTheSuggestedNameAndFolder() async throws {
        let fixture = try await DialogFixture.make()
        let panel = RecordingSaveSearchPanel()
        let file = URL(filePath: "/Users/alex/Library/Saved Searches/invoices.savedSearch")
        panel.answers = [SaveSearchResult(url: file, addsToQuickAccess: true)]
        let dialogs = ItemDialogs(environment: fixture.environment, host: fixture.host, saveSearchPanel: panel)
        let request = SaveSearchRequest(request: SearchRequest(query: "invoices", scope: .home), suggestedName: "invoices",
                                        suggestedFolder: URL(filePath: "/Users/alex/Library/Saved Searches", directoryHint: .isDirectory))
        let result = await dialogs.saveSearch(request, anchor: .application)
        #expect(result?.url == file)
        #expect(result?.addsToQuickAccess == true)
        #expect(panel.requests.map(\.suggestedName) == ["invoices"])
        #expect(SystemSaveSearchPanel.savedSearchType.preferredFilenameExtension?.lowercased() == "savedsearch")
        #expect(inLanguageSync("de") { SaveSearchAccessory().checkbox.title } == "Zum Schnellzugriff hinzufügen")
    }
}

/// Customize Command Bar (CMD-048, D-17).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct CustomizeCommandBarSheetTests {
    @Test func everyCustomizableCommandIsOfferedByCategoryWithoutContextualGroups() async throws {
        let fixture = try await DialogFixture.make()
        let model = CustomizeCommandBarModel(store: fixture.app.stores.commandBar)
        let offered = model.available.flatMap(\.commands)
        #expect(offered.contains(.editUndo))
        #expect(offered.contains(.fileProperties))
        #expect(!offered.contains(.editCut))
        #expect(Set(offered).isDisjoint(with: Set(model.items)))
        #expect(!model.available.isEmpty && model.available.allSatisfy { !$0.commands.isEmpty })
        model.searchText = CustomizeCommandBarModel.title(of: .fileProperties)
        #expect(model.available.flatMap(\.commands).contains(.fileProperties))
    }

    @Test func addingRemovingAndReorderingChangeTheStoredBar() async throws {
        let fixture = try await DialogFixture.make()
        let store = fixture.app.stores.commandBar
        let model = CustomizeCommandBarModel(store: store)
        model.add(.editUndo)
        model.add(.fileProperties)
        model.remove(.shareShare)
        let sort = try #require(model.items.firstIndex(of: .sortMenu))
        let new = try #require(model.items.firstIndex(of: .fileNewMenu))
        model.move(from: sort, to: new)
        #expect(store.items.firstIndex(of: .sortMenu)! < store.items.firstIndex(of: .fileNewMenu)!)
        #expect(store.items.contains(.editUndo) && store.items.contains(.fileProperties))
        #expect(!store.items.contains(.shareShare))
        #expect(store.isCustomized)
        #expect(!model.canRemove(.viewSeeMore))
        model.remove(.viewSeeMore)
        #expect(store.items.contains(.viewSeeMore))
        model.restoreDefaults()
        #expect(store.items == CommandBarLayout.defaultItems)
    }

    @Test func theSheetAddsTheSelectionAndAsksBeforeRestoring() async throws {
        let fixture = try await DialogFixture.make()
        let model = CustomizeCommandBarModel(store: fixture.app.stores.commandBar)
        let sheet = CustomizeCommandBarSheet(model: model)
        sheet.searchField.stringValue = CustomizeCommandBarModel.title(of: .editUndo)
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.searchField))
        let row = try #require((0..<sheet.availableTable.numberOfRows).first { index in
            sheet.availableTable.view(atColumn: 0, row: index, makeIfNecessary: true)?.accessibilityLabel() == CustomizeCommandBarModel.title(of: .editUndo)
        })
        sheet.availableTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        #expect(sheet.addButton.isEnabled)
        sheet.addPressed(nil)
        #expect(model.items.contains(.editUndo))
        let seeMore = try #require(model.items.firstIndex(of: .viewSeeMore))
        sheet.itemsTable.selectRowIndexes(IndexSet(integer: seeMore), byExtendingSelection: false)
        #expect(!sheet.removeButton.isEnabled)
        // A drag of a bar item onto the available list removes it; "…" refuses.
        let undo = try #require(model.items.firstIndex(of: .editUndo))
        #expect(sheet.performDrop("item:\(undo)", on: .available, row: 0))
        #expect(!model.items.contains(.editUndo))
        #expect(!sheet.performDrop("item:\(try #require(model.items.firstIndex(of: .viewSeeMore)))", on: .available, row: 0))
        #expect(sheet.performDrop("command:" + CommandID.fileProperties.rawValue, on: .items, row: 0))
        #expect(model.items.first == .fileProperties)
        var asked = 0
        sheet.confirmRestore = {
            asked += 1
            return false
        }
        sheet.restoreButton.performClick(nil)
        try await eventuallyOnMain { asked == 1 }
        #expect(model.items.first == .fileProperties)
        sheet.confirmRestore = { true }
        sheet.restoreButton.performClick(nil)
        try await eventuallyOnMain { model.items == CommandBarLayout.defaultItems }
    }

    @Test func theRunnerOpensOneSheetOnTheAnchorWindow() async throws {
        let fixture = try await DialogFixture.make()
        let id = UUID()
        let browser = VisibleWindowProbe()
        let dialogs = CommandBarDialogs(app: fixture.app, environment: fixture.environment, host: fixture.host,
                                        placement: DialogPlacementResolver(browserWindow: { $0 == id ? browser : nil }))
        dialogs.customizeCommandBar(anchor: .window(id))
        let presentation = try await fixture.waitForPresentation()
        #expect(presentation.placement == .sheet(parent: browser))
        dialogs.customizeCommandBar(anchor: .window(id))
        #expect(fixture.host.presentations.count == 1)
        dialogs.currentSheet?.doneButton.performClick(nil)
        try await eventuallyOnMain { dialogs.currentSheet == nil }
    }
}
