import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerFileSystem
import ExplorerModel
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Library Properties (PANE-164, DEV-108).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct LibraryPropertiesWindowTests {
    /// A library "Work" with one real folder.
    private func library(_ fixture: PropertiesFixture) async throws -> (Library, URL) {
        let folder = try fixture.base.temp.createFolder("Users/alex/Work")
        let store = fixture.app.stores.libraries
        let library = store.createLibrary(named: "Work")
        #expect(await store.addLocation(folder, to: library.id))
        return (store.library(library.id) ?? library, folder)
    }

    private func open(_ fixture: PropertiesFixture, _ library: Library, language: String = "en") async throws -> LibraryPropertiesWindowController {
        let shown = await inLanguage(language) { await fixture.windows.open(PropertiesRequest(items: [], location: .library(library.id))) }
        #expect(shown == nil)
        let controller = try #require(fixture.windows.libraryWindows.last)
        await inLanguage(language) { await controller.pendingLoad?.value }
        return controller
    }

    @Test func libraryPropertiesOpenOnePerLibrary() async throws {
        let fixture = try await PropertiesFixture.make()
        let (library, folder) = try await library(fixture)
        let controller = try await open(fixture, library)
        #expect(controller.window?.title == "Work Properties")
        #expect(controller.tableView.numberOfRows == 1)
        #expect(controller.model.draft?.saveLocationIndex == 0)
        #expect(controller.model.draft?.locations.first?.url.lastPathComponent == folder.lastPathComponent)
        #expect(!controller.applyButton.isEnabled)
        #expect(controller.okButton.keyEquivalent == "\r")
        let again = fixture.windows.showLibraryProperties(library.id)
        #expect(again === controller)
        #expect(fixture.windows.libraryWindows.count == 1)
        #expect(fixture.host.presentations.last?.placement == .window)
    }

    @Test func addingAFolderAndMarkingItAsSaveLocationIsWrittenOnOK() async throws {
        let fixture = try await PropertiesFixture.make()
        let (library, _) = try await library(fixture)
        let extra = try fixture.base.temp.createFolder("Users/alex/Archive")
        let controller = try await open(fixture, library)
        #expect(controller.model.addLocation(extra))
        #expect(!controller.model.addLocation(extra))
        #expect(controller.tableView.numberOfRows == 2)
        #expect(controller.applyButton.isEnabled)
        controller.tableView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        #expect(controller.saveLocationButton.isEnabled)
        controller.saveLocationButton.performClick(nil)
        #expect(controller.model.draft?.saveLocationIndex == 1)
        #expect(!controller.saveLocationButton.isEnabled)
        await controller.ok()
        #expect(controller.isClosed)
        let stored = try #require(fixture.app.stores.libraries.library(library.id))
        #expect(stored.locations.count == 2)
        #expect(stored.defaultSaveLocationIndex == 1)
    }

    @Test func removingTheSaveLocationLeavesNone() async throws {
        let fixture = try await PropertiesFixture.make()
        let (library, _) = try await library(fixture)
        let controller = try await open(fixture, library)
        controller.tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        controller.removeButton.performClick(nil)
        #expect(controller.model.draft?.locations.isEmpty == true)
        #expect(controller.model.draft?.saveLocationIndex == nil)
        await controller.apply()
        let stored = try #require(fixture.app.stores.libraries.library(library.id))
        #expect(stored.locations.isEmpty)
        #expect(stored.defaultSaveLocationIndex == nil)
        #expect(!controller.applyButton.isEnabled)
    }

    @Test func theSizeIsTheSumOfTheLocations() async throws {
        let fixture = try await PropertiesFixture.make()
        let (library, _) = try await library(fixture)
        let second = try fixture.base.temp.createFolder("Users/alex/Music Files")
        _ = await fixture.app.stores.libraries.addLocation(second, to: library.id)
        let resolved = try #require(await fixture.app.stores.libraries.resolvedLibrary(library.id))
        for (index, location) in resolved.locations.enumerated() {
            fixture.dataSource.setSizes([FolderSizeSnapshot(logicalSize: 1_000, allocatedSize: 1_000),
                                         FolderSizeSnapshot(logicalSize: Int64(index + 1) * 1_000_000, allocatedSize: 0, isComplete: true)],
                                        for: location.url)
        }
        let controller = try await open(fixture, library)
        try await eventuallyOnMain("sizes summed") { controller.model.totalSize == 3_000_000 && !controller.model.isCalculatingSize }
        #expect(controller.sizeValue.stringValue == withLanguage("en") { fixture.base.environment.formatter.sizes.detailedString(fromByteCount: 3_000_000) })
        controller.cancel()
        #expect(!controller.model.isSizeWalkActive)
    }

    @Test func optimizeForAndShownInNavigationPaneAreWritten() async throws {
        let fixture = try await PropertiesFixture.make()
        let (library, _) = try await library(fixture)
        let controller = try await open(fixture, library)
        #expect(controller.shownBox.state == .on)
        controller.shownBox.performClick(nil)
        controller.optimizePopUp.selectItem(at: Library.OptimizeFor.allCases.firstIndex(of: .pictures) ?? 0)
        controller.optimizePopUp.sendAction(controller.optimizePopUp.action, to: controller.optimizePopUp.target)
        #expect(controller.model.draft?.optimizeFor == .pictures)
        await controller.apply()
        let stored = try #require(fixture.app.stores.libraries.library(library.id))
        #expect(!stored.showInNavigationPane)
        #expect(stored.optimizeFor == .pictures)
        #expect(!fixture.app.stores.libraries.navigationPaneLibraries.contains { $0.id == library.id })
    }

    @Test func restoreDefaultsAsksFirst() async throws {
        let fixture = try await PropertiesFixture.make()
        let (library, _) = try await library(fixture)
        fixture.app.stores.libraries.setOptimizeFor(.music, for: library.id)
        fixture.app.stores.libraries.setShowInNavigationPane(false, for: library.id)
        let controller = try await open(fixture, library)
        controller.restoreButton.performClick(nil)
        try await eventuallyOnMain("question shown") { controller.currentAlert != nil }
        let alert = try #require(controller.currentAlert)
        #expect(alert.button("restore") != nil)
        alert.choose("cancel")
        try await eventuallyOnMain("answered") { fixture.host.visible.count == 1 }
        #expect(fixture.app.stores.libraries.library(library.id)?.optimizeFor == .music)
        controller.restoreButton.performClick(nil)
        try await eventuallyOnMain("asked again") { controller.currentAlert !== alert && controller.currentAlert != nil }
        controller.currentAlert?.choose("restore")
        try await eventuallyOnMain("restored") { fixture.app.stores.libraries.library(library.id)?.optimizeFor == .general }
        #expect(fixture.app.stores.libraries.library(library.id)?.showInNavigationPane == true)
        try await eventuallyOnMain("window shows the defaults") { controller.shownBox.state == .on }
    }

    @Test func cancelDiscardsAndCommandWAsksWithChanges() async throws {
        let fixture = try await PropertiesFixture.make()
        let (library, _) = try await library(fixture)
        let controller = try await open(fixture, library)
        controller.model.setShowInNavigationPane(false)
        let window = try #require(controller.window as? PropertiesWindow)
        #expect(window.performKeyEquivalent(with: keyEvent("w", keyCode: 13, modifiers: .command)))
        try await eventuallyOnMain("discard question") { controller.currentAlert != nil }
        controller.currentAlert?.choose("discard")
        try await eventuallyOnMain("closed") { controller.isClosed }
        #expect(fixture.app.stores.libraries.library(library.id)?.showInNavigationPane == true)
        #expect(fixture.windows.libraryWindows.isEmpty)
    }

    @Test func theIconSheetOffersSymbolsAndImages() async throws {
        let fixture = try await PropertiesFixture.make()
        let (library, _) = try await library(fixture)
        let controller = try await open(fixture, library)
        let panels = RecordingOpenPanels()
        let image = fixture.base.temp.url("icon.png")
        panels.answers = [image]
        let sheet = LibraryIconSheet(current: nil, defaultSymbol: "books.vertical", openPanels: panels, loadImage: { _ in nil })
        sheet.symbolPopUp.selectItem(withTitle: "star")
        sheet.symbolChosen(nil)
        #expect(sheet.icon == "star")
        sheet.symbolPopUp.selectItem(withTitle: "books.vertical")
        sheet.symbolChosen(nil)
        #expect(sheet.icon == nil)
        sheet.chooseImageButton.performClick(nil)
        try await eventuallyOnMain("image chosen") { sheet.icon?.hasPrefix("path:") == true }
        #expect(panels.requests == [.image])
        controller.model.setIcon("star")
        await controller.apply()
        #expect(fixture.app.stores.libraries.library(library.id)?.icon == "star")
    }

    @Test func theAddButtonOpensTheLibraryFolderPicker() async throws {
        let fixture = try await PropertiesFixture.make()
        let (library, _) = try await library(fixture)
        let controller = try await open(fixture, library)
        controller.addButton.performClick(nil)
        try await eventuallyOnMain("picker shown") { fixture.windows.folderPicker.currentSheet != nil }
        let picker = try #require(fixture.windows.folderPicker.currentSheet)
        #expect(picker.request.purpose == .newLibraryLocation)
        picker.cancelButton.performClick(nil)
        #expect(controller.model.draft?.locations.count == 1)
    }

    @Test func aDeletedLibraryDisablesTheWindow() async throws {
        let fixture = try await PropertiesFixture.make()
        let (library, _) = try await library(fixture)
        fixture.app.stores.libraries.deleteLibrary(library.id)
        let controller = try await open(fixture, library)
        #expect(controller.model.draft == nil)
        #expect(!controller.missingNote.isHidden)
        #expect(!controller.okButton.isEnabled)
        #expect(await controller.model.apply() == false)
    }

    @Test func libraryTextsAreLocalized() {
        withLanguage("de") {
            #expect(loc("properties.library.setSaveLocation") == "Speicherort festlegen")
            #expect(loc("properties.library.optimizeFor") == "Bibliothek optimieren für:")
            #expect(loc("properties.library.shownInNavigationPane") == "Im Navigationsbereich anzeigen")
            #expect(loc("properties.library.changeIcon") == "Bibliothekssymbol ändern\u{00A0}…")
        }
        withLanguage("en") {
            #expect(loc("properties.library.size") == "Size of files in library:")
            #expect(loc("properties.library.locations") == "Library locations:")
        }
    }
}
