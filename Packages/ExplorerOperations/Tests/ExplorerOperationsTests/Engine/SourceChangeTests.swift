import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Sources that change while they are copied (OPS-G014, OPS-G015).
@Suite(.timeLimit(.minutes(3)))
struct SourceChangeTests {
    // MARK: Changing sources (OPS-G014, OPS-G015)

    @Test func aSingleChangeIsReReadSilently() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let source = try harness.file("A/a.txt", "first")
        try harness.folder("B")
        harness.hooks.before(.write, once: true) { _ in
            if let handle = try? FileHandle(forWritingTo: source) {
                handle.seekToEndOfFile()
                handle.write(Data(" appended".utf8))
                try? handle.close()
            }
        }
        _ = try await harness.copy(["A/a.txt"], to: "B")
        #expect(harness.interaction.askedQuestions.isEmpty)
        #expect(harness.contents("B/a.txt") == "first appended", "the re-read copied the complete file")
    }

    @Test func aSourceThatKeepsChangingAsksAndKeepCopyFlagsIt() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let source = try harness.file("A/a.txt", "first")
        try harness.folder("B")
        harness.openFiles.setWriting(source, "Safari")
        harness.hooks.before(.write, once: false) { _ in
            if let handle = try? FileHandle(forWritingTo: source) {
                handle.seekToEndOfFile()
                handle.write(Data("+".utf8))
                try? handle.close()
            }
        }
        harness.interaction.answer(["sourceChanged": .keepCopy, "busyItems": .copyAnyway])
        let outcome = try await harness.copy(["A/a.txt"], to: "B")
        #expect(harness.interaction.askedQuestions.first.map { if case .busyItems = $0.kind { return true }; return false } == true,
                "a file written by another app is busy in the pre-flight")
        let question = try #require(harness.interaction.askedQuestions.last)
        let text = texts { (question.title, question.message) }
        #expect(text.en.0 == "File Changed While Copying")
        #expect(text.de.0 == "Datei während des Kopierens geändert")
        #expect(text.en.1 == "It looks like “a.txt” is still being downloaded or written by Safari.")
        #expect(question.choices == [.tryAgain, .skip, .keepCopy])
        #expect(harness.exists("B/a.txt"))
        #expect(outcome.notes.contains(.mayBeIncomplete(harness.url("B/a.txt"))) || outcome.notes.contains { if case .mayBeIncomplete = $0 { return true }; return false })
    }

    @Test func aChangedSourceOfAMoveIsNeverDeleted() async throws {
        guard DiskImage.isSupported else { return }
        let image = try await DiskImage.make(.apfs)
        let harness = try EngineHarness()
        let source = try harness.file("A/a.txt", "first")
        harness.hooks.before(.write, once: false) { _ in
            if let handle = try? FileHandle(forWritingTo: source) {
                handle.seekToEndOfFile()
                handle.write(Data("+".utf8))
                try? handle.close()
            }
        }
        harness.interaction.answer(["sourceChanged": .keepCopy])
        let outcome = try await harness.run(TransferJob(mode: .move, sources: [source], destination: image.mountPoint, services: harness.services))
        #expect(FileManager.default.fileExists(atPath: source.path), "a changed source is kept")
        #expect(FileManager.default.fileExists(atPath: image.url("a.txt").path))
        #expect(outcome.notes.contains { if case .sourceKept = $0 { return true }; return false })
    }

    @Test func anAtomicSaveReplacingTheSourceIsDetected() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        let source = try harness.file("A/a.txt", "old")
        try harness.folder("B")
        let replacement = harness.url("A/new.tmp")
        harness.hooks.before(.write, once: false) { _ in
            try? Data("new".utf8).write(to: replacement)
            _ = rename(replacement.path, source.path)
        }
        harness.interaction.answer(["sourceChanged": .skip])
        let outcome = try await harness.copy(["A/a.txt"], to: "B")
        #expect(harness.interaction.askedQuestions.count == 1)
        #expect(harness.names("B").isEmpty, "Skip publishes nothing")
        #expect(outcome.skippedItems.count == 1)
    }

    @Test func clonesNeedNoChangeCheck() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.clearEvents()
        _ = try await harness.copy(["A/a.txt"], to: "B")
        #expect(!harness.hooks.events(of: .clone).isEmpty)
        #expect(harness.hooks.events(of: .readSource).isEmpty)
    }
}
