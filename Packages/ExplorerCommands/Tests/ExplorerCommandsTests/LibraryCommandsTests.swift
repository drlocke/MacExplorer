import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The library commands (DEV-107 … DEV-112, CMD-166 … CMD-169). The fixture home has Documents,
/// Music, Pictures and Movies on disk, so the store starts with those four default libraries.
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct LibraryCommandsTests {
    private static let documents = LibraryStore.DefaultLibrary.documents.id

    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make(settings: [AppSettings.Keys.navigationPaneShowLibraries.name: .bool(true)])
        try fixture.realFolder("Projects")
        let window = try await fixture.openWindow(at: "")
        return (fixture, window, try #require(window.activeTab))
    }

    private func libraryContext(_ fixture: CommandFixture, _ window: WindowModel, _ id: LibraryID = documents, payload: CommandPayload? = nil) -> CommandContext {
        var context = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .navigationLibrary,
                                                                clickedLocation: .library(id))
        context.payload = payload
        return context
    }

    // MARK: DEV-111

    @Test func newLibraryCreatesUniqueNames() async throws {
        let (fixture, _, _) = try await setup()
        let store = fixture.app.stores.libraries
        LocalizationOverride.withLanguage("en") { #expect(store.uniqueNewLibraryName() == "New Library") }
        LocalizationOverride.withLanguage("de") { #expect(store.uniqueNewLibraryName() == "Neue Bibliothek") }
        await fixture.perform(.toolsNewLibrary)
        await fixture.perform(.toolsNewLibrary)
        let names = store.libraries.filter { !$0.isDefaultLibrary }.map(\.displayName)
        #expect(names.count == 2)
        #expect(["New Library", "Neue Bibliothek"].contains(names.first ?? ""))
        #expect(names.last == (names.first ?? "") + " (2)")
    }

    @Test func deleteLibraryRemovesOnlyTheDefinition() async throws {
        let (fixture, window, _) = try await setup()
        let store = fixture.app.stores.libraries
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.app.dispatcher.perform(.toolsDeleteLibrary, in: libraryContext(fixture, window)) == .cancelled)
        #expect(store.library(Self.documents) != nil)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "delete") }
        #expect(await fixture.app.dispatcher.perform(.toolsDeleteLibrary, in: libraryContext(fixture, window)) == .performed)
        #expect(store.library(Self.documents) == nil)
        #expect(FileManager.default.fileExists(atPath: fixture.folderURL("Documents").path(percentEncoded: false)), "the folder stays")
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else { return }
        #expect(request.buttons.first?.role == .destructive)
    }

    @Test func restoreDefaultLibrariesBringsThemBack() async throws {
        let (fixture, window, _) = try await setup()
        let store = fixture.app.stores.libraries
        _ = store.deleteLibrary(Self.documents)
        await fixture.app.dispatcher.perform(.toolsRestoreDefaultLibraries, in: libraryContext(fixture, window))
        #expect(store.library(Self.documents) != nil)
    }

    // MARK: DEV-109

    @Test func includeInLibraryAddsTheFolderAndChecksTheLibrary() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Projects"], in: tab)
        let payload = CommandPayload.string(Self.documents.rawValue)
        #expect(fixture.state(.fileIncludeInLibrary, payload: payload).isEnabled)
        #expect(await fixture.perform(.fileIncludeInLibrary, payload: payload) == .performed)
        let library = try #require(fixture.app.stores.libraries.library(Self.documents))
        #expect(library.locations.contains { $0.path == fixture.folderURL("Projects").commandPath })
        let state = fixture.state(.fileIncludeInLibrary, payload: payload)
        #expect(state.isChecked && !state.isEnabled, "checked and disabled for that folder")
        let entries = await fixture.handlers.menus.entries(for: .libraries, parent: .fileIncludeInLibrary, in: fixture.context())
        let documentsEntry = try #require(entries.first { $0.payload == payload })
        #expect(documentsEntry.check == .on && !documentsEntry.isEnabled)
        _ = window
    }

    @Test func includeInLibraryIsAbsentWhileLibrariesAreHidden() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneShowLibraries)
        try await fixture.select(["Projects"], in: tab)
        #expect(fixture.state(.fileIncludeInLibrary).isHidden)
    }

    // MARK: DEV-108, DEV-110, DEV-112

    @Test func optimizeForSaveLocationAndNavigationPaneToggle() async throws {
        let (fixture, window, _) = try await setup()
        let store = fixture.app.stores.libraries
        let pictures = CommandPayload.string(Library.OptimizeFor.pictures.rawValue)
        #expect(!fixture.app.dispatcher.state(of: .toolsOptimizeLibraryFor, in: libraryContext(fixture, window, payload: pictures)).isChecked)
        await fixture.app.dispatcher.perform(.toolsOptimizeLibraryFor, in: libraryContext(fixture, window, payload: pictures))
        #expect(store.library(Self.documents)?.optimizeFor == .pictures)
        #expect(fixture.app.dispatcher.state(of: .toolsOptimizeLibraryFor, in: libraryContext(fixture, window, payload: pictures)).isChecked)
        #expect(fixture.app.dispatcher.state(of: .toolsSetSaveLocation, in: libraryContext(fixture, window, payload: .integer(0))).isChecked)
        #expect(!fixture.app.dispatcher.state(of: .toolsSetSaveLocation, in: libraryContext(fixture, window, payload: .integer(3))).isEnabled)
        #expect(fixture.app.dispatcher.state(of: .toolsLibraryShowInNavigationPane, in: libraryContext(fixture, window)).isChecked)
        await fixture.app.dispatcher.perform(.toolsLibraryShowInNavigationPane, in: libraryContext(fixture, window))
        #expect(store.library(Self.documents)?.showInNavigationPane == false)
        let types = await fixture.handlers.menus.entries(for: .libraryTypes, parent: .toolsOptimizeLibraryFor, in: libraryContext(fixture, window))
        #expect(types.count == Library.OptimizeFor.allCases.count)
        #expect(types.filter { $0.check == .on }.map(\.payload) == [pictures])
    }

    // MARK: DEV-112

    /// A tab showing a new library without locations (no default save location) and a file on
    /// the clipboard.
    private func emptyLibraryTab() async throws -> (CommandFixture, TabModel, LibraryID) {
        let (fixture, _, _) = try await setup()
        let store = fixture.app.stores.libraries
        let library = store.createLibrary(named: "Empty")
        let window = try await fixture.openWindow(at: .library(library.id))
        let items = fixture.files(["a.txt"], in: "Projects")
        #expect(fixture.app.clipboard.copy(items, windowID: window.id))
        return (fixture, try #require(window.activeTab), library.id)
    }

    @Test func pastingIntoALibraryWithoutSaveLocationExplainsItself() async throws {
        let (fixture, tab, id) = try await emptyLibraryTab()
        #expect(tab.capabilities.pasteDestination == nil)
        for command in [CommandID.editPaste, .fileNewFolder, .fileNewTextDocument] {
            #expect(fixture.state(command).isEnabled, "\(command) explains itself instead of being disabled")
        }
        #expect(!fixture.state(.editPasteAlias).isEnabled)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "properties") }
        #expect(await fixture.perform(.editPaste) == .performed)
        let alerts = fixture.dialogs.calls.compactMap { call -> AlertRequest? in
            if case .showAlert(let request) = call { return request }
            return nil
        }
        #expect(alerts.last?.message == LibraryLocationProvider.noSaveLocationMessage(libraryName: "Empty"))
        #expect(alerts.last?.buttons.map(\.id) == ["properties", "cancel"])
        guard case .showProperties(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the library's properties")
            return
        }
        #expect(request.location == .library(id))
        #expect(fixture.jobs.intents.isEmpty, "nothing is written")
    }

    @Test func cancellingTheExplanationWritesNothing() async throws {
        let (fixture, _, _) = try await emptyLibraryTab()
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.fileNewFolder) == .cancelled)
        #expect(fixture.jobs.intents.isEmpty)
        #expect(!fixture.dialogs.callNames.contains("showProperties"))
    }

    @Test func libraryPropertiesButtonIsLocalized() {
        LocalizationOverride.withLanguage("en") { #expect(CommandTexts.libraryPropertiesButton == "Library Properties…") }
        LocalizationOverride.withLanguage("de") { #expect(CommandTexts.libraryPropertiesButton == "Bibliothekseigenschaften\u{00A0}…") }
    }

    @Test func manageLibraryOpensItsProperties() async throws {
        let (fixture, window, _) = try await setup()
        await fixture.app.dispatcher.perform(.toolsManageLibrary, in: libraryContext(fixture, window))
        guard case .showProperties(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected Properties")
            return
        }
        #expect(request.location == .library(Self.documents))
    }

    // MARK: DEV-110

    /// The Arrange By lists of Appendix C §C.2.2 per Optimize-for type.
    @Test func arrangementsFollowTheLibraryType() {
        let documents: [PropertyKey] = [.libraryLocation, .authors, .dateModified, .tags, .type, .name]
        #expect(LibraryCommands.arrangements(for: .general).map(\.key) == documents)
        #expect(LibraryCommands.arrangements(for: .documents).map(\.key) == documents)
        let pictures = LibraryCommands.arrangements(for: .pictures)
        #expect(pictures.map(\.id) == ["libraryLocation", "date.month", "date.day", "rating", "tags"])
        #expect(pictures.map(\.bucketKind) == [nil, .month, .day, nil, nil])
        #expect(LibraryCommands.arrangements(for: .music).map(\.key) == [.libraryLocation, .album, .artist, .title, .genre, .rating])
        #expect(LibraryCommands.arrangements(for: .videos).map(\.key) == [.libraryLocation, .year, .type, .duration])
        LocalizationOverride.withLanguage("en") {
            #expect(pictures.map(\.title) == ["Folder", "Month", "Day", "Rating", "Tags"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(pictures.map(\.title) == ["Ordner", "Monat", "Tag", "Bewertung", "Tags"])
        }
    }

    /// Arrange By ▸ of a Pictures library lists Folder, Month, Day, Rating, Tags with the current
    /// arrangement checked; choosing one regroups the view. Month and Day group the date by
    /// calendar months and days (`ViewSettings.groupBucketKind`, DEV-110).
    @Test func arrangeByRegroupsTheLibraryView() async throws {
        let (fixture, _, _) = try await setup()
        let window = try await fixture.openWindow(at: .library(LibraryStore.DefaultLibrary.pictures.id))
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the view resolves") { tab.resolvedView.resolution != nil }
        #expect(tab.viewSettings.groupBy == .libraryLocation, "Arrange by: Folder by default")
        var entries = await fixture.handlers.menus.entries(for: .libraryArrangements, parent: .viewArrangeBy, in: fixture.context(window))
        #expect(entries.map(\.payload) == ["libraryLocation", "date.month", "date.day", "rating", "tags"].map { CommandPayload.string($0) })
        #expect(entries.map(\.check) == [.on, .off, .off, .off, .off])
        #expect(entries.map(\.isEnabled) == [true, true, true, true, true], "Month and Day are offered")
        LocalizationOverride.withLanguage("en") {
            #expect(LibraryCommands.arrangements(for: .pictures).map(\.title) == ["Folder", "Month", "Day", "Rating", "Tags"])
        }
        #expect(await fixture.perform(.viewArrangeBy, payload: .string("rating")) == .performed)
        #expect(tab.viewSettings.groupBy == .rating)
        #expect(tab.viewSettings.groupBucketKind == nil)
        #expect(tab.viewSettings.groupAscending)
        entries = await fixture.handlers.menus.entries(for: .libraryArrangements, parent: .viewArrangeBy, in: fixture.context(window))
        #expect(entries.filter { $0.check == .on }.map(\.payload) == [.string("rating")])

        // Pictures ▸ Month groups the view by calendar months, Day by days.
        #expect(await fixture.perform(.viewArrangeBy, payload: .string("date.month")) == .performed)
        #expect(tab.viewSettings.groupBy == .date && tab.viewSettings.groupBucketKind == .month)
        try await eventuallyOnMain("the contents group by month") { tab.contents.settings.groupBy == .date && tab.contents.settings.groupBucketKind == .month }
        entries = await fixture.handlers.menus.entries(for: .libraryArrangements, parent: .viewArrangeBy, in: fixture.context(window))
        #expect(entries.filter { $0.check == .on }.map(\.payload) == [.string("date.month")], "Month is checked, Day is not")
        #expect(await fixture.perform(.viewArrangeBy, payload: .string("date.day")) == .performed)
        #expect(tab.viewSettings.groupBy == .date && tab.viewSettings.groupBucketKind == .day)
        try await eventuallyOnMain("the contents group by day") { tab.contents.settings.groupBucketKind == .day }
        entries = await fixture.handlers.menus.entries(for: .libraryArrangements, parent: .viewArrangeBy, in: fixture.context(window))
        #expect(entries.filter { $0.check == .on }.map(\.payload) == [.string("date.day")])
        #expect(await fixture.perform(.viewArrangeBy, payload: .string("libraryLocation")) == .performed)
        #expect(tab.viewSettings.groupBy == .libraryLocation && tab.viewSettings.groupBucketKind == nil, "the calendar buckets end with the arrangement")
        #expect(await fixture.perform(.viewArrangeBy, payload: .string("date.year")) == .unavailable, "an unknown arrangement changes nothing")
        #expect(tab.viewSettings.groupBy == .libraryLocation)
        _ = try await fixture.openWindow(at: "Projects")
        #expect(!fixture.state(.viewArrangeBy).isEnabled, "Arrange By belongs to library views")
    }

    @Test func changeLibraryIconOpensTheLibraryProperties() async throws {
        let (fixture, window, _) = try await setup()
        #expect(fixture.app.dispatcher.state(of: .toolsChangeLibraryIcon, in: libraryContext(fixture, window)).isEnabled)
        await fixture.app.dispatcher.perform(.toolsChangeLibraryIcon, in: libraryContext(fixture, window))
        guard case .showProperties(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected Properties")
            return
        }
        #expect(request.location == .library(Self.documents))
    }

    @Test func restoreLibrarySettingsBringsBackTheDefaultType() async throws {
        let (fixture, window, _) = try await setup()
        let store = fixture.app.stores.libraries
        let original = try #require(store.library(Self.documents)?.optimizeFor)
        let other = try #require(Library.OptimizeFor.allCases.first { $0 != original })
        await fixture.app.dispatcher.perform(.toolsOptimizeLibraryFor, in: libraryContext(fixture, window, payload: .string(other.rawValue)))
        try await eventuallyOnMain("the type changes") { store.library(Self.documents)?.optimizeFor == other }
        #expect(await fixture.app.dispatcher.perform(.toolsRestoreLibrarySettings, in: libraryContext(fixture, window)) == .performed)
        try await eventuallyOnMain("the default type returns") { store.library(Self.documents)?.optimizeFor == original }
        #expect(!fixture.state(.toolsRestoreLibrarySettings).isEnabled, "no library targeted in a folder")
    }
}
