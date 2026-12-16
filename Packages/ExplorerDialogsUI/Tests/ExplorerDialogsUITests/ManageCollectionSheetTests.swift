import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The Manage Collection sheet of the Gallery (PANE-059): the folders, [+] and [−], OK and
/// Cancel, and the Settings button that opens it.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ManageCollectionSheetTests {
    private func collectionPaths(_ app: AppModel) -> [String] {
        app.settings[AppSettings.Keys.navigationGalleryCollection].map { $0.expandedPath(homeDirectory: app.homeDirectory) }
    }

    private func start(_ fixture: CoordinatorFixture) async throws -> (Task<[URL]?, Never>, ManageCollectionSheet) {
        try await eventuallyOnMain("the collection is read") { !fixture.base.app.gallery.collection.isEmpty }
        let coordinator = fixture.coordinator
        let task = Task { await coordinator.gallery.manageCollection(placement: .applicationModal) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(coordinator.gallery.currentSheet)
        return (task, sheet)
    }

    @Test func theModelAcceptsDuplicatesAndSubfoldersWithoutASecondRowAndKeepsTheLastFolder() {
        let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
        let model = ManageCollectionModel(folders: [home.appending(path: "Pictures")], homeDirectory: home) { $0.lastPathComponent }
        #expect(model.folders.map(\.path) == ["~/Pictures"])
        #expect(!model.canRemove)
        #expect(!model.remove(at: 0), "the last folder stays")
        #expect(model.add([home.appending(path: "Pictures"), home.appending(path: "Pictures/2026")]).isEmpty, "accepted, not listed twice")
        #expect(model.add([URL(filePath: "/Volumes/Photos")]) == [1])
        #expect(model.folders.map(\.name) == ["Pictures", "Photos"])
        #expect(model.canRemove)
        #expect(model.remove(at: 0))
        #expect(model.urls.map(\.dialogPath) == ["/Volumes/Photos"])
    }

    @Test func plusAddsChosenFoldersMinusRemovesAndOKStoresTheCollection() async throws {
        let fixture = try await CoordinatorFixture.make()
        let app = fixture.base.app
        let before = app.gallery.collection.count
        let screenshots = try fixture.base.temp.createFolder("Users/alex/Screenshots")
        let (task, sheet) = try await start(fixture)
        let original = app.settings[AppSettings.Keys.navigationGalleryCollection]
        #expect(sheet.tableView.numberOfRows == app.gallery.collection.count)
        #expect(app.gallery.collection.count >= before)
        fixture.chooser.multipleAnswers = [[screenshots]]
        await sheet.addFolders()
        let count = sheet.tableView.numberOfRows
        #expect(sheet.model.folders.last?.url.dialogPath == screenshots.standardizedFileURL.dialogPath)
        #expect(sheet.tableView.selectedRow == count - 1, "the added folder is selected")
        #expect(fixture.chooser.prompts.last == loc("manageCollection.choosePrompt"))
        #expect(sheet.removeButton.isEnabled)
        sheet.tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        sheet.removeSelected()
        #expect(sheet.tableView.numberOfRows == count - 1)
        await fixture.base.settle()
        #expect(app.settings[AppSettings.Keys.navigationGalleryCollection] == original, "nothing is stored before OK")
        let expected = sheet.model.urls.map { $0.standardizedFileURL.dialogPath }
        sheet.okButton.performClick(nil)
        let stored = try #require(await task.value)
        #expect(stored.map { $0.standardizedFileURL.dialogPath } == expected)
        try await eventuallyOnMain("the collection is stored") {
            self.collectionPaths(app).map { URL(filePath: $0).standardizedFileURL.dialogPath } == expected
        }
        try await eventuallyOnMain("the Gallery follows") {
            app.gallery.collection.map { $0.url.standardizedFileURL.dialogPath } == expected
        }
    }

    @Test func cancelLeavesTheCollectionUnchanged() async throws {
        let fixture = try await CoordinatorFixture.make()
        let app = fixture.base.app
        let original = app.settings[AppSettings.Keys.navigationGalleryCollection]
        let (task, sheet) = try await start(fixture)
        sheet.tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        if sheet.model.canRemove { sheet.removeSelected() }
        sheet.cancelButton.performClick(nil)
        #expect(await task.value == nil)
        await fixture.base.settle()
        #expect(app.settings[AppSettings.Keys.navigationGalleryCollection] == original)
    }

    @Test func minusIsDisabledForTheLastFolder() async throws {
        let fixture = try await CoordinatorFixture.make()
        let (task, sheet) = try await start(fixture)
        while sheet.model.canRemove {
            sheet.tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            sheet.removeSelected()
        }
        sheet.tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        #expect(sheet.tableView.numberOfRows == 1)
        #expect(!sheet.removeButton.isEnabled)
        #expect(sheet.removeButton.toolTip == loc("manageCollection.removeLast"))
        sheet.cancelButton.performClick(nil)
        _ = await task.value
    }

    @Test func titleAndExplanationAreLocalized() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await eventuallyOnMain { !fixture.base.app.gallery.collection.isEmpty }
        let english = withLanguage("en") {
            ManageCollectionSheet(model: ManageCollectionModel(folders: [fixture.base.url("Pictures")], homeDirectory: fixture.base.app.homeDirectory) {
                $0.lastPathComponent
            }, chooser: RecordingFolderChooser())
        }
        #expect(english.window.title == "Manage Collection")
        #expect(withLanguage("en") { loc("manageCollection.explanation") } == "Folders you include appear in the Gallery. Their files stay where they are.")
        #expect(withLanguage("de") { loc("manageCollection.title") } == "Sammlung verwalten")
        #expect(withLanguage("de") { loc("manageCollection.explanation") } == "Eingeschlossene Ordner erscheinen im Katalog. Ihre Dateien bleiben, wo sie sind.")
        #expect(english.addButton.accessibilityLabel() == "Add Folders…")
        #expect(english.removeButton.accessibilityLabel() == "Remove Folder")
    }

    @Test func theSettingsButtonOpensTheSheetOnTheSettingsWindow() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await eventuallyOnMain { !fixture.base.app.gallery.collection.isEmpty }
        let settings = fixture.coordinator.makeSettingsWindow()
        let manage = try #require(settings.model.environment.manageGalleryCollection, "Settings ▸ Navigation ▸ Gallery shows [Manage Collection…]")
        manage()
        let presentation = try await fixture.base.waitForPresentation()
        #expect(presentation.placement == .sheet(parent: settings.window))
        fixture.coordinator.gallery.currentSheet?.cancelButton.performClick(nil)
    }
}
