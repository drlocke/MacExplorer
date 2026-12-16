import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Busy sources: downloads, files being written, open databases (OPS-G016, OPS-G017).
@Suite(.timeLimit(.minutes(3)))
struct BusyItemDetectorTests {
    // MARK: Busy sources (OPS-G016, OPS-G017)

    @Test func busyDownloadsAreAskedAboutAndCanBeSkipped() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/movie.mp4.crdownload", "partial")
        try harness.file("A/done.txt", "d")
        try harness.folder("B")
        harness.interaction.answer(["busyItems": .skipThese])
        let outcome = try await harness.copy(["A/movie.mp4.crdownload", "A/done.txt"], to: "B")
        let question = try #require(harness.interaction.askedQuestions.first)
        let text = texts { question.message }
        #expect(text.en == "1 item is still being downloaded or written.")
        #expect(text.de == "1 Objekt wird noch geladen oder geschrieben.")
        #expect(question.choices == [.waitAndCopy, .copyAnyway, .skipThese])
        #expect(harness.names("B") == ["done.txt"])
        #expect(outcome.skippedItems.map(\.lastPathComponent) == ["movie.mp4.crdownload"])
    }

    @Test func waitAndCopyWaitsUntilTheProgressEnds() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let downloading = try harness.file("A/file.zip", "zip")
        try harness.folder("B")
        harness.progressProbe.set([downloading])
        harness.interaction.answer(["busyItems": .waitAndCopy])
        let recorder = UpdateRecorder(harness.engine.updates())
        let id = await harness.submit(harness.copyJob(["A/file.zip"], to: "B"))
        try await eventually(timeout: .seconds(30)) { recorder.details(of: id).contains { $0 == .waitingForBusyItems } }
        #expect(!harness.exists("B/file.zip"))
        harness.progressProbe.set([])
        _ = try await harness.outcome(of: id)
        #expect(harness.contents("B/file.zip") == "zip")
    }

    @Test func copyAnywayCopiesBusyItems() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.folder("A/Page.download")
        try harness.file("A/Page.download/data", "d")
        try harness.folder("B")
        harness.interaction.answer(["busyItems": .copyAnyway])
        _ = try await harness.copy(["A/Page.download"], to: "B")
        #expect(harness.exists("B/Page.download/data"))
    }

    @Test func databaseSiblingsCanBeIncluded() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/x.sqlite", "db")
        try harness.file("A/x.sqlite-wal", "wal")
        try harness.file("A/x.sqlite-shm", "")
        try harness.folder("B")
        harness.interaction.answer(["databaseSiblings": .includeThem])
        _ = try await harness.copy(["A/x.sqlite"], to: "B")
        let question = try #require(harness.interaction.askedQuestions.first)
        let text = texts { question.message }
        #expect(text.en == "“x.sqlite” has recent changes in “x.sqlite-wal” that are not included.")
        #expect(text.de == "„x.sqlite“ enthält neuere Änderungen in „x.sqlite-wal“, die nicht einbezogen sind.")
        #expect(harness.names("B") == ["x.sqlite", "x.sqlite-wal"], "the empty -shm is no change")
        let only = try EngineHarness(adjust: withoutClones)
        try only.file("A/x.sqlite", "db")
        try only.file("A/x.sqlite-wal", "wal")
        try only.folder("B")
        only.interaction.answer(["databaseSiblings": .copyOnlySelected])
        _ = try await only.copy(["A/x.sqlite"], to: "B")
        #expect(only.names("B") == ["x.sqlite"])
    }

    @Test func librariesOpenInAnAppAreWarnedAbout() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/Photos Library.photoslibrary/database/Photos.sqlite", "p")
        try harness.folder("B")
        harness.openFiles.setUsing(harness.url("A/Photos Library.photoslibrary"), "Photos")
        harness.interaction.answer(["packageInUse": .skip])
        let outcome = try await harness.copy(["A/Photos Library.photoslibrary"], to: "B")
        let question = try #require(harness.interaction.askedQuestions.first)
        let text = texts { question.message }
        #expect(text.en == "“Photos Library.photoslibrary” is open in Photos. A copy made while it’s open might not work. Quit Photos first for a reliable copy.")
        #expect(text.de.hasPrefix("„Photos Library.photoslibrary“ ist in Photos geöffnet."))
        #expect(harness.names("B").isEmpty)
        #expect(outcome.skippedItems.count == 1)
    }

    @Test func movingItemsInUseAsksFirst() async throws {
        let harness = try EngineHarness()
        try harness.file("A/open.txt", "o")
        try harness.folder("B")
        harness.openFiles.setUsing(harness.url("A/open.txt"), "TextEdit")
        harness.interaction.answer(["itemsInUseDuringMove": .cancel])
        let outcome = try await harness.move(["A/open.txt"], to: "B")
        #expect(outcome.wasCancelled)
        #expect(harness.exists("A/open.txt"))
        let text = texts { harness.interaction.askedQuestions.first?.message }
        #expect(text.en?.hasPrefix("Some of the items you are moving are in use by another app.") == true)
        #expect(harness.interaction.askedQuestions.first?.choices == [.moveAnyway, .cancel])
    }
}
