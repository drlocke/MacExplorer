import ExplorerCore
import ExplorerSearch
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// DEV-107, DEV-110, DEV-112: Libraries.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct LibraryLocationProviderTests {
    private func makeFixture() async throws -> ModelFixture {
        try await ModelFixture.make { _, root in
            for name in ["Documents", "Music", "Pictures", "Movies", "Work"] {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + name, withIntermediateDirectories: true)
            }
        }
    }

    @Test func theLibrariesRootListsTheDefaultLibrariesOfExistingFolders() async throws {
        let fixture = try await makeFixture()
        let tab = try await fixture.open(.libraries)
        let ids = fixture.app.stores.libraries.libraries.map(\.id)
        #expect(ids == [.documents, .music, .pictures, .videos], "no Camera Roll or Saved Pictures without their folders")
        #expect(fixture.items(of: tab).count == 4)
        #expect(!FileManager.default.fileExists(atPath: fixture.home + "/Pictures/Camera Roll"), "defaults never create folders")
        let names = LocalizationOverride.withLanguage("de") { fixture.app.stores.libraries.libraries.map(\.displayName) }
        #expect(names == ["Dokumente", "Musik", "Bilder", "Videos"])
        let item = try #require(fixture.items(of: tab).first)
        #expect(VirtualItems.navigationLocation(of: item) == .library(.documents))
        #expect(tab.capabilities.viewTemplate == .libraries && !tab.capabilities.canPaste)
        #expect(LocalizationOverride.withLanguage("de") { LibraryLocationProvider.item(for: fixture.app.stores.libraries.libraries[0]).typeDescription }
            == "Bibliothek")
    }

    @Test func aLibraryShowsTheUnionOfItsLocationsByFolder() async throws {
        let fixture = try await makeFixture()
        fixture.files(["Report.pdf"], in: "Documents")
        fixture.files(["Plan.docx"], in: "Work")
        #expect(await fixture.app.stores.libraries.addLocation(URL(filePath: fixture.home + "/Work", directoryHint: .isDirectory), to: .documents))
        let tab = try await fixture.open(.library(.documents))
        try await fixture.waitForItems(of: tab) { $0.count == 2 }
        #expect(fixture.names(of: tab) == ["Plan.docx", "Report.pdf"])
        let groups = Set(fixture.items(of: tab).compactMap { item -> String? in
            if case .string(let text)? = item.extra[.libraryLocation] { return text }
            return nil
        })
        #expect(groups == ["Documents (~/Documents)", "Work (~/Work)"])
        #expect(tab.viewSettings.groupBy == .libraryLocation, "Arrange by: Folder")
        try await eventuallyOnMain("the location is watched") { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Work") > 0 }
        fixture.fileSystem.addFile(fixture.home + "/Work/New.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [fixture.url("Work/New.txt")]), in: fixture.home + "/Work")
        try await fixture.waitForItems(of: tab, "a file added to a location appears") { $0.count == 3 }
    }

    /// DEV-110: "Metadata arrangements show items from all subfolders (a query over the
    /// locations)". Pictures ▸ Arrange by Month lists the photos of the locations' subfolders,
    /// without the folders, grouped by month; Arrange by Folder shows the top level again.
    @Test func metadataArrangementsShowTheFilesOfEverySubfolder() async throws {
        let fixture = try await makeFixture()
        let calendar = Calendar(identifier: .gregorian)
        let march = try #require(calendar.date(from: DateComponents(timeZone: .gmt, year: 2026, month: 3, day: 10, hour: 12)))
        let august = try #require(calendar.date(from: DateComponents(timeZone: .gmt, year: 2025, month: 8, day: 2, hour: 12)))
        let top = fixture.fileSystem.addFile(fixture.home + "/Pictures/Top.jpg", modified: march)
        let trip = fixture.fileSystem.addFolder(fixture.home + "/Pictures/Trip")
        let beach = fixture.fileSystem.addFile(fixture.home + "/Pictures/Trip/Beach.jpg", modified: august)
        let tab = try await fixture.open(.library(.pictures))
        try await fixture.waitForItems(of: tab) { $0.count == 2 }
        #expect(fixture.names(of: tab) == ["Top.jpg", "Trip"], "Arrange by Folder: the top level of the location")
        try await eventuallyOnMain("the view resolves") { tab.resolvedView.resolution != nil }
        let isLibraryQuery: (SearchRequest) -> Bool = { $0.scope == .library(.pictures) }
        #expect(!fixture.fakes.search.startedRequests.contains(where: isLibraryQuery), "no query while arranged by Folder")
        let openStreams = fixture.fakes.search.openStreamCount

        tab.updateView { settings in
            settings.setGrouping(by: .date, bucketKind: .month)
            settings.groupAscending = true
        }
        try await eventuallyOnMain("the query over the locations starts") { fixture.fakes.search.startedRequests.contains(where: isLibraryQuery) }
        let index = try #require(fixture.fakes.search.startedRequests.lastIndex(where: isLibraryQuery))
        let request = fixture.fakes.search.startedRequests[index]
        #expect(request == LibraryLocationProvider.subfolderRequest(of: .pictures))
        #expect(request.scope == .library(.pictures) && request.options.includesSubfolders && request.query.isEmpty)
        let roots = fixture.fakes.search.startedLocations[index].libraryRoots[.pictures] ?? []
        #expect(roots.map(\.modelPath) == [fixture.home + "/Pictures"], "the query covers the library's locations")
        fixture.fakes.search.send(.added([top, trip, beach].map { SearchHit(item: $0, sources: [.spotlight]) }), query: "")
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 3)), query: "")
        try await fixture.waitForItems(of: tab, "the photo in the subfolder appears") { Set($0.map(\.displayName)) == ["Top.jpg", "Beach.jpg"] }
        #expect(fixture.names(of: tab) == ["Beach.jpg", "Top.jpg"], "files of every subfolder, without the folders")
        try await eventuallyOnMain("grouped by month") { tab.contents.snapshot.groups.count == 2 }
        #expect(tab.contents.snapshot.groups.map(\.count) == [1, 1])

        // A photo added to a subfolder later appears too (the query is live).
        let later = fixture.fileSystem.addFile(fixture.home + "/Pictures/Trip/Sunset.jpg", modified: august)
        fixture.fakes.search.send(.added([SearchHit(item: later, sources: [.spotlight])]), query: "")
        try await fixture.waitForItems(of: tab, "a new photo in a subfolder appears") { $0.contains { $0.displayName == "Sunset.jpg" } }

        tab.updateView { $0.setGrouping(by: .libraryLocation) }
        try await fixture.waitForItems(of: tab, "Arrange by Folder lists the top level again") { Set($0.map(\.displayName)) == ["Top.jpg", "Trip"] }
        try await eventuallyOnMain("the query stops") { fixture.fakes.search.openStreamCount == openStreams }
    }

    /// DEV-110: which arrangements are metadata arrangements (every Arrange By choice of the
    /// library's type except Folder).
    @Test func metadataArrangementsAreTheArrangeByChoicesOtherThanFolder() {
        let pictures = Library(id: .pictures, optimizeFor: .pictures, dateCreated: Date(timeIntervalSinceReferenceDate: 0))
        #expect(!LibraryLocationProvider.listsSubfolders(pictures, groupBy: .libraryLocation, bucketKind: nil))
        #expect(!LibraryLocationProvider.listsSubfolders(pictures, groupBy: nil, bucketKind: nil))
        #expect(LibraryLocationProvider.listsSubfolders(pictures, groupBy: .date, bucketKind: .month))
        #expect(LibraryLocationProvider.listsSubfolders(pictures, groupBy: .date, bucketKind: .day))
        #expect(LibraryLocationProvider.listsSubfolders(pictures, groupBy: .rating, bucketKind: nil))
        #expect(LibraryLocationProvider.listsSubfolders(pictures, groupBy: .tags, bucketKind: nil))
        #expect(!LibraryLocationProvider.listsSubfolders(pictures, groupBy: .size, bucketKind: nil), "Group by Size is not an arrangement of Pictures")
        let music = Library(id: .music, optimizeFor: .music, dateCreated: Date(timeIntervalSinceReferenceDate: 0))
        #expect(LibraryLocationProvider.listsSubfolders(music, groupBy: .album, bucketKind: nil))
        #expect(LibraryLocationProvider.listsSubfolders(music, groupBy: .genre, bucketKind: nil))
        let videos = Library(id: .videos, optimizeFor: .videos, dateCreated: Date(timeIntervalSinceReferenceDate: 0))
        #expect(LibraryLocationProvider.listsSubfolders(videos, groupBy: .duration, bucketKind: nil))
        #expect(LibraryLocationProvider.listsSubfolders(videos, groupBy: .year, bucketKind: nil))
    }

    @Test func pastesGoToTheDefaultSaveLocation() async throws {
        let fixture = try await makeFixture()
        let tab = try await fixture.open(.library(.documents))
        #expect(tab.capabilities.pasteDestination?.modelPath == fixture.home + "/Documents")
        #expect(tab.capabilities.canPaste && tab.capabilities.dropBehavior == .transfer)
        let provider = try #require(fixture.app.virtualProviders.library)
        #expect(LocalizationOverride.withLanguage("en") { provider.savingToText(for: .documents) } == "Saving to: ~/Documents")
        #expect(LocalizationOverride.withLanguage("de") { provider.savingToText(for: .documents) } == "Speichern in: ~/Documents")
        fixture.app.stores.libraries.setDefaultSaveLocation(nil, for: .documents)
        let capabilities = provider.capabilities(for: .library(.documents))
        #expect(capabilities.pasteDestination == nil && capabilities.dropBehavior == .refuse)
        #expect(LocalizationOverride.withLanguage("de") { LibraryLocationProvider.noSaveLocationMessage(libraryName: "Projekte") }
            == "Die Bibliothek „Projekte“ hat keinen Standardspeicherort. Wähle einen in den Eigenschaften der Bibliothek.")
    }

    @Test func userLibrariesAreNamedInBreadcrumbs() async throws {
        let fixture = try await makeFixture()
        let library = fixture.app.stores.libraries.createLibrary(named: "Projects")
        let crumbs = BreadcrumbModel(location: .library(library.id), context: fixture.app.breadcrumbContext)
        #expect(crumbs.title == "Projects")
        #expect(LibraryLocationProvider.url(of: .path("~/Documents"), home: fixture.app.homeDirectory).modelPath == fixture.home + "/Documents")
    }

    @Test func missingLibrariesFail() async throws {
        let fixture = try await makeFixture()
        let tab = try await fixture.open(.library(LibraryID(rawValue: "missing")))
        guard case .failed? = tab.directory?.loadState else {
            Issue.record("expected a failure")
            return
        }
    }
}
