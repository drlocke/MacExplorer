import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerOperations

/// Import Pictures and Videos from cards (DEV-031); devices are in ``FileSourceTests``.
@Suite(.timeLimit(.minutes(3)))
struct ImportJobTests {
    /// A local date at noon (month folders follow the local calendar).
    static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    // MARK: Cards

    /// A card with a JPEG taken 2024-05-17 (EXIF), a PNG made 2023-11-02 and files that are
    /// not imported.
    static func card(_ harness: EngineHarness) throws {
        try Fixtures.writeImage(to: harness.url("Card/DCIM/100APPLE/IMG_0001.jpg"), type: .jpeg)
        try Fixtures.writeImage(to: harness.url("Card/DCIM/100APPLE/IMG_0002.png"))
        try harness.directory.setDates("Card/DCIM/100APPLE/IMG_0002.png", modified: date(2023, 11, 2), created: date(2023, 11, 2))
        try harness.file("Card/DCIM/100APPLE/notes.txt", "not a picture")
        try Fixtures.writeImage(to: harness.url("Card/DCIM/100APPLE/.hidden.jpg"), type: .jpeg)
        try harness.folder("Pictures")
    }

    @Test func picturesFromACardGoIntoMonthFolders() async throws {
        let harness = try EngineHarness()
        try Self.card(harness)
        let job = ImportJob(source: .files([harness.url("Card")]), destination: harness.url("Pictures"), services: harness.services)
        #expect(job.subfolders == .yearMonth, "Group by month is the default")
        let outcome = try await harness.run(job)
        #expect(harness.listing("Pictures") == ["2023-11/", "2023-11/IMG_0002.png", "2024-05/", "2024-05/IMG_0001.jpg"])
        #expect(harness.listing("Card/DCIM/100APPLE").count == 4, "the card keeps its items")
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .copy)
        #expect(undo.items.count == 2)
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: undo))
        #expect(harness.names("Trash") == ["IMG_0001.jpg", "IMG_0002.png"], "undo moves the imported items to the Trash")
    }

    @Test func importingAgainSkipsWhatWasImportedBefore() async throws {
        let harness = try EngineHarness()
        try Self.card(harness)
        let job = ImportJob(source: .files([harness.url("Card")]), destination: harness.url("Pictures"), services: harness.services)
        _ = try await harness.run(job)
        let again = try await harness.run(job)
        #expect(again.createdItems.isEmpty)
        #expect(Set(again.skippedItems.map(\.lastPathComponent)) == ["IMG_0001.jpg", "IMG_0002.png"])
        #expect(again.undo == nil)
        #expect(harness.listing("Pictures").count == 4, "no duplicates")
        #expect(harness.interaction.askedConflicts.isEmpty)
    }

    @Test func deleteAfterImportTakesTheItemsOffTheCard() async throws {
        let harness = try EngineHarness()
        try Self.card(harness)
        let job = ImportJob(source: .files([harness.url("Card")]), destination: harness.url("Pictures"), subfolders: .none,
                            deletesAfterImport: true, services: harness.services)
        let outcome = try await harness.run(job)
        #expect(harness.names("Pictures") == ["IMG_0001.jpg", "IMG_0002.png"])
        #expect(harness.names("Card/DCIM/100APPLE") == [".hidden.jpg", "notes.txt"])
        // Undo puts them back on the card.
        _ = try await harness.run(UndoExecutor(services: harness.services).job(for: try #require(outcome.undo)))
        #expect(harness.names("Card/DCIM/100APPLE") == [".hidden.jpg", "IMG_0001.jpg", "IMG_0002.png", "notes.txt"])
        #expect(harness.names("Pictures").isEmpty)
    }

    @Test func subfolderNames() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let date = try #require(calendar.date(from: DateComponents(year: 2024, month: 5, day: 7, hour: 23)))
        #expect(ImportJob.Subfolders.none.folderName(for: date, calendar: calendar) == nil)
        #expect(ImportJob.Subfolders.year.folderName(for: date, calendar: calendar) == "2024")
        #expect(ImportJob.Subfolders.yearMonth.folderName(for: date, calendar: calendar) == "2024-05")
        #expect(ImportJob.Subfolders.dateTaken.folderName(for: date, calendar: calendar) == "2024-05-07")
    }

    @Test func mediaTypes() throws {
        for name in ["a.jpg", "a.JPEG", "a.heic", "a.png", "a.dng", "a.mov", "a.mp4"] {
            #expect(ImportJob.isMedia(URL(fileURLWithPath: "/x/" + name)), "\(name)")
        }
        for name in ["a.txt", "a.pdf", "a", "a.zip"] {
            #expect(!ImportJob.isMedia(URL(fileURLWithPath: "/x/" + name)), "\(name)")
        }
    }

    @Test func dateTakenPrefersExif() throws {
        let harness = try EngineHarness()
        let jpeg = try Fixtures.writeImage(to: harness.url("a.jpg"), type: .jpeg, dateTaken: "2021:08:09 07:06:05")
        let taken = try #require(ImportJob.dateTaken(of: jpeg))
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: taken)
        #expect([components.year, components.month, components.day, components.hour, components.minute, components.second] == [2021, 8, 9, 7, 6, 5])
        let png = try Fixtures.writeImage(to: harness.url("b.png"))
        try harness.directory.setDates("b.png", modified: Self.date(2020, 1, 2), created: Self.date(2020, 1, 2))
        #expect(ImportJob.dateTaken(of: png) == Self.date(2020, 1, 2), "no EXIF: the creation date")
    }
}
