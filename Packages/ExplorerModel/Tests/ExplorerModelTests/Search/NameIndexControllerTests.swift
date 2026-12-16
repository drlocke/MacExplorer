import ExplorerCore
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// SRCH-106: the name index follows `search.nameIndex.enabled` and `search.nameIndex.locations`.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct NameIndexControllerTests {
    @Test func theIndexOpensFollowsItsLocationsAndIsDeletedWhenTurnedOff() async throws {
        let temp = try TemporaryDirectory(prefix: "NameIndexController")
        let archive = try temp.createFolder("Archive")
        try temp.createFile("Archive/report.txt", contents: "x")
        let other = try temp.createFolder("Other")
        let databaseFolder = temp.url("NameIndex")
        let fixture = try await ModelFixture.make { fakes, _ in
            fakes.nameIndex = NameIndex(directory: databaseFolder, enumerator: FileManagerDirectoryEnumerator(), scheduler: nil)
        }
        let controller = fixture.app.nameIndex!
        let index = try #require(controller.index)
        await controller.waitUntilApplied()
        #expect(!controller.isOpen, "off by default")
        #expect(!FileManager.default.fileExists(atPath: databaseFolder.path), "nothing is written while it is off")

        try await fixture.set([StoredBookmark(path: archive.path)], for: AppSettings.Keys.searchNameIndexLocations)
        try await fixture.set(true, for: AppSettings.Keys.searchNameIndexEnabled)
        await controller.waitUntilApplied()
        #expect(controller.isOpen)
        #expect(index.locations().map(\.url.lastPathComponent) == ["Archive"])
        try await eventuallyOnMain("the location is built") { index.readyLocations().contains { $0.lastPathComponent == "Archive" } }

        try await fixture.set([StoredBookmark(path: other.path)], for: AppSettings.Keys.searchNameIndexLocations)
        await controller.waitUntilApplied()
        #expect(index.locations().map(\.url.lastPathComponent) == ["Other"], "the manual locations follow the setting")

        try await fixture.set(false, for: AppSettings.Keys.searchNameIndexEnabled)
        await controller.waitUntilApplied()
        #expect(!controller.isOpen)
        try await eventuallyOnMain("the database is deleted") { !FileManager.default.fileExists(atPath: databaseFolder.appending(path: "names.sqlite").path) }
    }

    @Test func withoutAnIndexNothingHappens() async throws {
        let fixture = try await ModelFixture.make()
        #expect(fixture.app.nameIndex.index == nil)
        try await fixture.set(true, for: AppSettings.Keys.searchNameIndexEnabled)
        await fixture.app.nameIndex.waitUntilApplied()
        #expect(!fixture.app.nameIndex.isOpen)
    }

    // MARK: SRCH-104

    @Test func foldersOpenedOnFiveDaysOfAnUnindexedVolumeAreAddedAutomatically() async throws {
        let temp = try TemporaryDirectory(prefix: "NameIndexAutomatic")
        let databaseFolder = temp.url("NameIndex")
        let fixture = try await ModelFixture.make(settings: [
            AppSettings.Keys.searchNameIndexEnabled.name: .bool(true),
            AppSettings.Keys.searchNameIndexAddFrequentLocations.name: .bool(true),
        ]) { fakes, _ in
            fakes.nameIndex = NameIndex(directory: databaseFolder, enumerator: FileManagerDirectoryEnumerator(), scheduler: nil)
        }
        let controller = try #require(fixture.app.nameIndex)
        await controller.waitUntilApplied()
        #expect(controller.isOpen)
        // The startup volume of the fixture is not indexed by Spotlight.
        fixture.fakes.indexState.setIndexed(false, volumeAt: "/")
        let projects = try fixture.realFolder("Projects")
        let drafts = try fixture.realFolder("Drafts")
        var days: [String: Int] = [projects.modelPath: 5, drafts.modelPath: 4]
        controller.visitDays = { days[$0.modelPath] ?? 0 }

        func visit(_ folder: String) async throws {
            let window = try await fixture.openWindow(at: folder)
            fixture.scheduler.advance(by: TabModel.visitDwell + 0.1)
            try await eventuallyOnMain("the visit is recorded") { fixture.app.stores.recentItems.distinctVisitDays(for: fixture.url(folder)) > 0 }
            await fixture.settle()
            await controller.waitUntilApplied()
            fixture.app.closeWindow(window)
        }
        try await visit("Drafts")
        #expect(controller.locations().isEmpty, "4 days are not enough")
        try await visit("Projects")
        try await eventuallyOnMain("added automatically") { controller.locations().contains { $0.url.lastPathComponent == "Projects" } }
        let added = try #require(controller.locations().first { $0.url.lastPathComponent == "Projects" })
        #expect(added.isAutomatic)
        LocalizationOverride.withLanguage("en") { #expect(added.automaticLabel == "Added automatically") }
        LocalizationOverride.withLanguage("de") { #expect(added.automaticLabel == "Automatisch hinzugefügt") }

        // Removed with −, it never comes back automatically.
        await controller.removeAutomaticLocation(added.url)
        #expect(controller.locations().isEmpty)
        days[projects.modelPath] = 9
        try await visit("Projects")
        #expect(controller.locations().isEmpty)

        // Off: nothing is added.
        try await fixture.set(false, for: AppSettings.Keys.searchNameIndexAddFrequentLocations)
        days[drafts.modelPath] = 6
        try await visit("Drafts")
        #expect(controller.locations().isEmpty)
    }
}
