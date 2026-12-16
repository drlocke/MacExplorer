import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// What listings show of running operations: the engine's temps never appear, foreign temps are
/// dimmed with a tooltip (OPS-G011), and items in flight appear as dimmed synthetic rows with a
/// progress ring until they are published (OPS-G005).
@MainActor
@Suite("Operation rows acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct OperationRowsAcceptanceTests {
    static let activeTemp = ".mx-ABCDEFGH-AAAAAB.tmp"
    static let foreignTemp = ".mx-QRSTUVWX-AAAAAC.bak"

    // MARK: OPS-G011

    @Test func activeTempsAreNeverListedAndForeignTempsAreMarked() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.viewShowHiddenItems.name: .bool(true)])
        let documents = fixture.home + "/Documents"
        fixture.fileSystem.addFile(documents + "/report.pdf")
        fixture.fileSystem.addFile(documents + "/" + Self.activeTemp, flags: [.hidden])
        fixture.fileSystem.addFile(documents + "/" + Self.foreignTemp, flags: [.hidden])
        fixture.fileSystem.addFile(documents + "/.profile", flags: [.hidden])
        fixture.fakes.temporaryNames.register(Self.activeTemp, inFolder: documents)
        #expect(TemporaryNames.isTemporaryName(Self.activeTemp) && TemporaryNames.isTemporaryName(Self.foreignTemp))

        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let names = Set(tab.contents.snapshot.items.map(\.name))
        #expect(!names.contains(Self.activeTemp), "a running operation's temp is not listed, even with hidden items shown")
        #expect(names.contains(Self.foreignTemp) && names.contains(".profile") && names.contains("report.pdf"))

        // The foreign temp is dimmed (hidden) and says what it is; other items say nothing.
        let foreign = try #require(tab.contents.snapshot.items.first { $0.name == Self.foreignTemp })
        #expect(foreign.isHidden)
        #expect(fixture.app.operations.foreignTemporaryFileToolTip(for: foreign) == TemporaryNames.foreignTemporaryFileToolTip)
        for other in tab.contents.snapshot.items where other.name != Self.foreignTemp {
            #expect(fixture.app.operations.foreignTemporaryFileToolTip(for: other) == nil, "\(other.name)")
        }
        let active = try #require(fixture.fileSystem.storedItem(documents + "/" + Self.activeTemp))
        #expect(fixture.app.operations.foreignTemporaryFileToolTip(for: active) == nil)
        LocalizationOverride.withLanguage("en") {
            #expect(TemporaryNames.foreignTemporaryFileToolTip == "Temporary file of a MacExplorer operation")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(TemporaryNames.foreignTemporaryFileToolTip == "Temporäre Datei eines MacExplorer-Vorgangs")
        }

        // Once its operation ended, a leftover temp is foreign like any other (the next
        // arrangement lists it).
        fixture.fakes.temporaryNames.unregister(Self.activeTemp, inFolder: documents)
        tab.contents.refreshArrangement()
        try await eventuallyOnMain("the leftover is listed") { tab.contents.snapshot.items.contains { $0.name == Self.activeTemp } }
        #expect(fixture.app.operations.foreignTemporaryFileToolTip(for: active) == TemporaryNames.foreignTemporaryFileToolTip)

        // Hidden items hidden: no temp is listed at all.
        try await fixture.set(false, for: AppSettings.Keys.viewShowHiddenItems)
        try await eventuallyOnMain { !tab.contents.snapshot.items.contains { $0.name.hasPrefix(".") } }
    }

    // MARK: OPS-G005

    @Test func itemsInFlightShowAsDimmedRowsWithProgressUntilPublished() async throws {
        let fixture = try await ModelFixture.make()
        let sources = fixture.files(["movie.mov", "notes.txt"], in: "Downloads", size: 1_000_000)
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        var updated: Set<ItemID> = []
        let token = tab.contents.addObserver { change in updated.formUnion(change.updatedIDs) }
        defer { token.cancel() }

        let id = try #require(await fixture.app.operations.submit(.copy(sources: sources.map(\.url), destination: fixture.url("Documents"))))
        let movie = fixture.id("Documents/movie.mov")
        let notes = fixture.id("Documents/notes.txt")
        try await eventuallyOnMain("the rows in flight appear") { tab.contents.snapshot.contains(movie) && tab.contents.snapshot.contains(notes) }
        #expect(tab.contents.inFlightProgress(of: movie) == 0)
        #expect(tab.contents.snapshot.item(withID: movie)?.displayName == "movie.mov", "the final name")
        try await eventuallyOnMain("the row shows the source's facts") { tab.contents.snapshot.item(withID: movie)?.size == 1_000_000 }
        #expect(tab.directory?.table.contains(movie) == false, "the listing itself does not have it")

        // The ring follows the job.
        fixture.fakes.runner.report(id, completedItems: 1, totalItems: 2)
        try await eventuallyOnMain("the ring moves") { tab.contents.inFlightProgress(of: movie) == 0.5 }
        try await eventuallyOnMain("the rows are drawn again") { updated.contains(movie) }

        // The engine publishes the movie: the real item takes the row; the other stays in flight.
        fixture.fileSystem.addFile(fixture.home + "/Documents/movie.mov", size: 1_000_000)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [fixture.url("Documents/movie.mov")]), in: fixture.home + "/Documents")
        try await eventuallyOnMain("published") { tab.directory?.table.contains(movie) == true }
        #expect(tab.contents.inFlightProgress(of: movie) == nil, "a published item is an ordinary row")
        #expect(tab.contents.inFlightProgress(of: notes) == 0.5)
        #expect(tab.contents.snapshot.items.filter { $0.id == movie }.count == 1)

        // Cancelled: the row of the unpublished item goes.
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [fixture.url("Documents/movie.mov")], wasCancelled: true))
        try await eventuallyOnMain("the unpublished row goes") { !tab.contents.snapshot.contains(notes) }
        #expect(tab.contents.snapshot.contains(movie))
        #expect(!fixture.app.operations.inFlight.isInFlight(notes))
    }

    @Test func renamesAndDuplicatesGetNoRowsInFlight() async throws {
        let fixture = try await ModelFixture.make()
        let sources = fixture.files(["a.txt"], in: "Downloads")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        // A move within the startup volume is an instant rename.
        _ = await fixture.app.operations.submit(.move(sources: sources.map(\.url), destination: fixture.url("Documents")))
        await fixture.settle()
        #expect(!tab.contents.snapshot.contains(fixture.id("Documents/a.txt")))
        #expect(fixture.app.operations.inFlight.entries.isEmpty)
        // A copy into the source's own folder is named by the engine ("a - Copy.txt").
        _ = await fixture.app.operations.submit(.copy(sources: sources.map(\.url), destination: fixture.url("Downloads")))
        await fixture.settle()
        #expect(fixture.app.operations.inFlight.entries.isEmpty)
    }
}
