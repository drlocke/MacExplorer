import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// VIEWS-G249 in the hosted app: the View Options panel (⌘J) of a Documents folder offers
    /// [Use as Defaults for Documents Folders]; while ⌥ is held (the panel follows the modifier
    /// keys) it reads [Use as Defaults for All Folders], and that applies the folder's view to
    /// every folder type in one Edit ▸ Undo step.
    @Suite(.timeLimit(.minutes(2))) struct ViewOptionsPanelE2ETests {
        @Test func useAsDefaultsNamesTheTypeAndWithOptionAppliesToEveryFolderType() async throws {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = "en"
            defer { LocalizationOverride.globalLanguage = previous }
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let documents = try fixture.folder("Documents")
            try fixture.file("Documents/Report.txt")
            let (_, tab) = try await fixture.openKeyWindow(at: documents)
            try await eventuallyOnMain(timeout: .seconds(5), "the folder's view is resolved") { tab.resolvedView.resolution != nil }
            #expect(tab.resolvedView.settings.folderType.title == "Documents", "the Documents folder has the Documents type")

            let panel = ViewOptionsPanelController(model: ViewOptionsModel(app: fixture.app), presenter: RecordingWindowPresenter(), openPanels: RecordingOpenPanels())
            panel.refresh()
            #expect(panel.useAsDefaultsButton.title == "Use as Defaults for Documents Folders")
            #expect(panel.useAsDefaultsButton.isEnabled)
            panel.modifierFlagsChanged(.option)
            #expect(panel.useAsDefaultsButton.title == "Use as Defaults for All Folders", "⌥ names every folder type")
            panel.modifierFlagsChanged([])
            #expect(panel.useAsDefaultsButton.title == "Use as Defaults for Documents Folders", "releasing ⌥ names the type again")

            // The folder shows Large icons; with ⌥ the panel's button makes that the default of
            // every folder type (the confirmation is answered Apply).
            panel.model.update { $0.layout = .largeIcons }
            try await eventuallyOnMain(timeout: .seconds(5), "the folder shows Large icons") { tab.viewSettings.layout == .largeIcons }
            let templates = FolderTemplates.TemplateID.userSelectable + [.downloads]
            let before = fixture.app.stores.viewSettings.records.templateDefaults
            let undoDepth = fixture.app.undo.undoStack.count
            #expect(await panel.model.perform(.viewApplyToFolders, modifiers: [.option]) == .performed)
            #expect(fixture.dialogs.callNames.contains("showAlert"), "the panel asks before changing every folder type")
            let after = fixture.app.stores.viewSettings.records.templateDefaults
            for template in templates {
                #expect(after[template.rawValue]?.layout == .largeIcons, "\(template.rawValue) folders default to Large icons")
            }
            #expect(fixture.app.undo.undoStack.count == undoDepth + 1, "one undo step for every folder type")
            #expect(fixture.app.undo.undoActionName?.isEmpty == false)

            // One Edit ▸ Undo restores every type's previous default.
            _ = await fixture.environment.menuTarget.perform(.editUndo)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "the undo restores the defaults") {
                fixture.app.stores.viewSettings.records.templateDefaults == before
            }
            #expect(fixture.app.undo.undoStack.count == undoDepth)
        }
    }
}
