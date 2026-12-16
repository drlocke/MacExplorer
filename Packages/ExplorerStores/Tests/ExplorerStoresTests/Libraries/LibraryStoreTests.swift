import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `LibraryStore` (PANE-011, DEV-107, DEV-108, DEV-111, DEV-112).
@Suite(.timeLimit(.minutes(3)))
struct LibraryStoreTests {
    @Test func defaultLibrariesExistOnlyForExistingFolders() throws {
        let fixture = try StoreFixture(standardFolders: ["Documents", "Music", "Pictures", "Movies"])
        let store = LibraryStore.openSynchronously(fixture.environment)
        #expect(store.libraries.map(\.id) == [.documents, .music, .pictures, .videos])
        #expect(LocalizationOverride.withLanguage("en") { store.libraries.map(\.displayName) } == ["Documents", "Music", "Pictures", "Videos"])
        #expect(LocalizationOverride.withLanguage("de") { store.libraries.map(\.displayName) } == ["Dokumente", "Musik", "Bilder", "Videos"])
        #expect(store.libraries.map(\.optimizeFor) == [.documents, .music, .pictures, .videos])
        #expect(store.libraries.allSatisfy { $0.defaultSaveLocationIndex == 0 && $0.showInNavigationPane })
        #expect(store.library(.videos)?.locations.first?.path.hasSuffix("/Movies") == true)
    }

    @Test func noFolderIsCreatedByTheDefaults() throws {
        let fixture = try StoreFixture(standardFolders: ["Documents"])
        let store = LibraryStore.openSynchronously(fixture.environment)
        #expect(store.libraries.map(\.id) == [.documents])
        for name in ["Music", "Pictures", "Movies", "Pictures/Camera Roll", "Pictures/Saved Pictures"] {
            #expect(!FileManager.default.fileExists(atPath: fixture.home.appendingPathComponent(name).path), "\(name)")
        }
    }

    @Test func cameraRollAndSavedPicturesAppearWhenTheirFoldersExist() throws {
        let fixture = try StoreFixture(standardFolders: ["Pictures", "Pictures/Camera Roll", "Pictures/Saved Pictures"])
        let store = LibraryStore.openSynchronously(fixture.environment)
        #expect(store.libraries.map(\.id) == [.pictures, .cameraRoll, .savedPictures])
        #expect(LocalizationOverride.withLanguage("de") { store.library(.cameraRoll)?.displayName } == "Eigene Aufnahmen")
        #expect(LocalizationOverride.withLanguage("de") { store.library(.savedPictures)?.displayName } == "Gespeicherte Bilder")
    }

    @Test func librariesHiddenFromTheNavigationPaneAreNotListed() throws {
        let fixture = try StoreFixture()
        let store = LibraryStore.openSynchronously(fixture.environment)
        store.setShowInNavigationPane(false, for: .music)
        #expect(!store.navigationPaneLibraries.contains { $0.id == .music })
        #expect(store.libraries.contains { $0.id == .music })
    }

    @Test func aLibraryLocationSurvivesRenamingItsFolder() async throws {
        let fixture = try StoreFixture()
        let store = LibraryStore.openSynchronously(fixture.environment)
        let project = try fixture.folder("Projects")
        let library = store.createLibrary(named: "Work")
        #expect(await store.addLocation(project, to: library.id))
        let renamed = fixture.url("Projects 2026")
        try FileManager.default.moveItem(at: project, to: renamed)
        let resolved = try #require(await store.resolvedLibrary(library.id))
        #expect(resolved.locations.first?.url.path == renamed.path)
        #expect(resolved.saveDestination?.path == renamed.path)
        #expect(store.library(library.id)?.locations.first?.path == renamed.path)
    }

    @Test func newLibrariesGetUniqueNamesAndCanBeDeletedAndRestored() throws {
        let fixture = try StoreFixture()
        let store = LibraryStore.openSynchronously(fixture.environment)
        let (first, second) = LocalizationOverride.withLanguage("en") { (store.createLibrary(), store.createLibrary()) }
        #expect(first.displayName == "New Library")
        #expect(second.displayName == "New Library (2)")
        let german = LocalizationOverride.withLanguage("de") { store.uniqueNewLibraryName() }
        #expect(german == "Neue Bibliothek")
        let removed = try #require(store.deleteLibrary(first.id))
        #expect(store.library(first.id) == nil)
        store.restore(removed)
        #expect(store.library(first.id) != nil)
    }

    @Test func locationsSaveLocationAndOptimizeFor() async throws {
        let fixture = try StoreFixture()
        let store = LibraryStore.openSynchronously(fixture.environment)
        let library = store.createLibrary(named: "Media")
        let a = try fixture.folder("A"), b = try fixture.folder("B"), c = try fixture.folder("C")
        for folder in [a, b, c] { #expect(await store.addLocation(folder, to: library.id)) }
        #expect(await store.addLocation(a, to: library.id) == false)
        #expect(await store.addLocation(try fixture.file("f.txt"), to: library.id) == false)
        store.setDefaultSaveLocation(2, for: library.id)
        store.moveLocation(from: 2, to: 0, in: library.id)
        #expect(store.library(library.id)?.defaultSaveLocationIndex == 0)
        store.removeLocation(at: 1, from: library.id)
        #expect(store.library(library.id)?.defaultSaveLocationIndex == 0)
        store.removeLocation(at: 0, from: library.id)
        #expect(store.library(library.id)?.defaultSaveLocationIndex == nil)
        #expect(store.library(library.id)?.defaultSaveLocation == nil)
        store.setOptimizeFor(.videos, for: library.id)
        store.rename(library.id, to: "  Clips ")
        store.setIcon("film.stack", for: library.id)
        let updated = try #require(store.library(library.id))
        #expect(updated.optimizeFor.folderType == .videos)
        #expect(updated.displayName == "Clips")
        #expect(updated.symbolName == "film.stack")
    }

    @Test func restoreDefaultLibrariesRecreatesMissingOnes() async throws {
        let fixture = try StoreFixture()
        let store = LibraryStore.openSynchronously(fixture.environment)
        store.deleteLibrary(.music)
        store.deleteLibrary(.documents)
        let restored = await store.restoreDefaultLibraries()
        #expect(Set(restored.map(\.id)) == [.music, .documents])
        #expect(await store.restoreDefaultLibraries().isEmpty)
    }

    @Test func restoreLibrarySettingsReturnsADefaultLibraryToItsDefaults() async throws {
        let fixture = try StoreFixture()
        let store = LibraryStore.openSynchronously(fixture.environment)
        store.rename(.documents, to: "Papers")
        store.setOptimizeFor(.general, for: .documents)
        store.setShowInNavigationPane(false, for: .documents)
        await store.restoreLibrarySettings(.documents)
        let library = try #require(store.library(.documents))
        #expect(library.customName == nil)
        #expect(library.optimizeFor == .documents)
        #expect(library.showInNavigationPane)
    }

    @Test func librariesPersistAndToleratePartialCorruption() async throws {
        let fixture = try StoreFixture()
        do {
            let store = LibraryStore.openSynchronously(fixture.environment)
            store.createLibrary(named: "Kept")
            store.flushSynchronously()
        }
        #expect(LibraryStore.openSynchronously(fixture.environment).libraries.contains { $0.displayName == "Kept" })
        let raw = #"{"version": 1, "libraries": [{"id": "x", "name": "Valid", "locations": [], "optimizeFor": "music", "showInNavigationPane": false, "defaultSaveLocation": 3}, {"broken": true}]}"#
        try fixture.writeStoreFile(StoreFileName.libraries, raw)
        let store = LibraryStore.openSynchronously(fixture.environment)
        #expect(store.libraries.count == 1)
        #expect(store.libraries[0].defaultSaveLocationIndex == nil)
        #expect(store.libraries[0].optimizeFor == .music)
    }

    @Test func changesAreBroadcast() async throws {
        let fixture = try StoreFixture()
        let store = LibraryStore.openSynchronously(fixture.environment)
        let recorder = StreamRecorder(store.changes())
        store.createLibrary(named: "Observed")
        try await eventually { recorder.elements.last?.contains { $0.displayName == "Observed" } == true }
    }

    @Test func optimizeForMapsFolderTypes() {
        #expect(Library.OptimizeFor(folderType: .pictures) == .pictures)
        #expect(Library.OptimizeFor(folderType: .trash) == .general)
        #expect(Library.OptimizeFor.allCases.map(\.folderType) == FolderType.userSelectable)
    }
}
