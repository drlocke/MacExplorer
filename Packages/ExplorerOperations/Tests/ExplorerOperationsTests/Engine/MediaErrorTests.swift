import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Damaged, disconnected and exhausted media during an operation (OPS-048, OPS-G021, OPS-G029 …
/// OPS-G033).
@Suite(.timeLimit(.minutes(3)))
struct MediaErrorTests {
    // MARK: Read failures (OPS-G033)

    @Test func aReadFailureIsRetriedAutomaticallyWithSmallerBlocks() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/a.bin", size: 50_000)
        try harness.folder("B")
        harness.hooks.inject(EIO, into: .readSource, matching: "a.bin", times: 1)
        _ = try await harness.copy(["A/a.bin"], to: "B")
        #expect(harness.interaction.askedFailures.isEmpty)
        #expect(harness.hooks.copyBlockSizes == [64 * 1024], "retry 1 uses 64 KiB blocks")
        #expect(try Data(contentsOf: harness.url("B/a.bin")) == Data(contentsOf: harness.url("A/a.bin")))
    }

    @Test func tryAgainUsesFourKilobyteBlocks() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/a.bin", size: 50_000)
        try harness.folder("B")
        harness.hooks.inject(EIO, into: .readSource, matching: "a.bin", times: 2)
        harness.interaction.onError { _ in ErrorRecoveryDecision(.retry) }
        _ = try await harness.copy(["A/a.bin"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .readFailed)
        #expect(failure.context?.attempts == 1)
        let presentation = texts { FailurePresentation(failure, diskUtilityName: "Disk Utility") }
        #expect(presentation.en.title == "Interrupted Action")
        #expect(presentation.en.message.hasPrefix("“a.bin” can’t be read from “"))
        #expect(presentation.de.title == "Unterbrochene Aktion")
        #expect(presentation.en.buttons == [.tryAgain, .skip, .cancel, .openDiskUtility])
        #expect(presentation.en.detailButtons == [.copyReadableParts])
        #expect(presentation.en.technicalDetails.contains("Error 5 (EIO)"))
        #expect(harness.hooks.copyBlockSizes == [4 * 1024])
        #expect(harness.contents("B/a.bin")?.count == 50_000)
    }

    @Test func copyReadablePartsZeroFillsBadBlocks() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/a.bin", size: 20_000)
        try harness.folder("B")
        harness.hooks.inject(EIO, into: .readSource, matching: "a.bin", times: 2)
        harness.hooks.inject(EIO, into: .readSource, matching: "a.bin#8192", times: 1)
        harness.interaction.onError { _ in ErrorRecoveryDecision(.retry, action: .copyReadableParts) }
        let outcome = try await LocalizationOverride.withLanguage("en") { try await harness.copy(["A/a.bin"], to: "B") }
        #expect(harness.names("B") == ["a (damaged).bin"])
        let copy = try Data(contentsOf: harness.url("B/a (damaged).bin"))
        let original = try Data(contentsOf: harness.url("A/a.bin"))
        #expect(copy.count == original.count)
        #expect(copy[8192..<12288].allSatisfy { $0 == 0 }, "the unreadable block is zero-filled")
        #expect(copy[0..<8192] == original[0..<8192])
        #expect(copy[12288...] == original[12288...])
        #expect(harness.xattr("B/a (damaged).bin", FileCopier.damagedRangesAttribute).map { String(decoding: $0, as: UTF8.self) } == "8192-12288")
        let note = try #require(outcome.notes.first { if case .damagedCopy = $0 { return true }; return false })
        guard case .damagedCopy(_, let bytes) = note else { return }
        #expect(bytes == 4096)
        let german = texts { MediaErrorTests.damaged("a.bin") }
        #expect(german.de == "a (beschädigt).bin")
        #expect(german.en == "a (damaged).bin")
        #expect(texts { MediaErrorTests.damaged("README") }.de == "README (beschädigt)")
    }

    static func damaged(_ name: String) -> String { TransferWorker.damagedName(for: name) }

    @Test func threeUnreadableItemsInARowEscalate() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 1...5 { try harness.bigFile("A/f\(index).bin", size: 5_000) }
        try harness.folder("B")
        for index in 1...4 { harness.hooks.inject(EIO, into: .readSource, matching: "f\(index).bin", times: 2) }
        harness.interaction.answer(["failingDisk": .skipAllUnreadable])
        _ = try await harness.copy((1...5).map { "A/f\($0).bin" }, to: "B")
        #expect(harness.interaction.askedFailures.count == 2, "the first two are asked one by one")
        let question = try #require(harness.interaction.askedQuestions.first)
        guard case .failingDisk = question.kind else {
            Issue.record("expected the failing-disk question")
            return
        }
        let text = texts { question.message }
        #expect(text.en.hasPrefix("Several items on “") && text.en.hasSuffix("” can’t be read. The disk might be failing."))
        #expect(text.de.hasPrefix("Mehrere Objekte auf „"))
        #expect(question.choices == [.skipAllUnreadable, .stop, .openDiskUtility])
        #expect(harness.names("B") == ["f5.bin"], "later unreadable items are skipped silently")
    }

    @Test func stopInTheFailingDiskQuestionEndsTheJob() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 1...4 { try harness.bigFile("A/f\(index).bin", size: 5_000) }
        try harness.folder("B")
        for index in 1...3 { harness.hooks.inject(EIO, into: .readSource, matching: "f\(index).bin", times: 2) }
        harness.interaction.answer(["failingDisk": .stop])
        let outcome = try await harness.copy((1...4).map { "A/f\($0).bin" }, to: "B")
        #expect(outcome.wasCancelled)
        #expect(harness.names("B").isEmpty)
    }

    @Test func aCorruptFolderIsSkippedWithItsContents() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/T/good.txt", "g")
        try harness.file("A/T/Bad/lost.txt", "l")
        try harness.folder("B")
        harness.hooks.inject(EIO, into: .readMetadata, matching: "/Bad", times: 1)
        let outcome = try await harness.copy(["A/T"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .corrupt)
        let presentation = texts { FailurePresentation(failure, diskUtilityName: "Disk Utility") }
        #expect(presentation.en.message == "The file or directory is corrupted and unreadable.")
        #expect(presentation.de.message == "Die Datei oder das Verzeichnis ist beschädigt und nicht lesbar.")
        #expect(presentation.en.buttons == [.skip, .cancel, .openDiskUtility])
        #expect(harness.names("B/T") == ["good.txt"])
        let note = try #require(outcome.notes.first { if case .contentsNotCopied = $0 { return true }; return false })
        let text = texts { note.text }
        #expect(text.en == "Bad – contents not copied")
        #expect(text.de == "Bad – Inhalt nicht kopiert")
    }

    // MARK: Write and device failures (OPS-G029, OPS-G032)

    @Test func aWriteFailureIsRetriedOnceThenAsked() async throws {
        let once = try EngineHarness(adjust: withoutClones)
        try once.file("A/a.txt", "a")
        try once.folder("B")
        once.hooks.inject(EIO, into: .write, times: 1)
        _ = try await once.copy(["A/a.txt"], to: "B")
        #expect(once.interaction.askedFailures.isEmpty)
        #expect(once.contents("B/a.txt") == "a")
        let twice = try EngineHarness(adjust: withoutClones)
        try twice.file("A/a.txt", "a")
        try twice.folder("B")
        twice.hooks.inject(EIO, into: .write, times: 2)
        _ = try await twice.copy(["A/a.txt"], to: "B")
        let failure = try #require(twice.interaction.askedFailures.first)
        #expect(failure.error.kind == .writeFailed)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.message == "Can’t write to the destination disk.")
        #expect(presentation.de.message == "Auf das Zielmedium kann nicht geschrieben werden.")
        #expect(presentation.en.buttons == [.tryAgain, .skip, .cancel])
    }

    @Test func deviceErrorsHaveTheirOwnText() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.inject(EDEVERR, into: .write, times: 1)
        _ = try await harness.copy(["A/a.txt"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .deviceError)
        let text = texts { FailurePresentation(failure).message }
        #expect(text.en == "The request could not be performed because of an I/O device error.")
        #expect(text.de == "Die Anforderung konnte wegen eines E/A-Gerätefehlers nicht ausgeführt werden.")
    }

    @Test func aRemovedDeviceWaitsAndResumesWhenItReturns() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.file("A/b.txt", "b")
        try harness.folder("B")
        let uuid = try #require(try harness.services.volumes.capability(for: harness.url("B")).uuid)
        harness.hooks.inject(ENXIO, into: .write, times: 1)
        let monitor = harness.volumeMonitor
        harness.interaction.onQuestion { question in
            if case .deviceDisconnected = question.kind {
                Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    monitor.reconnect(uuid)
                }
                return OperationAnswer(.keepResumableCopy)
            }
            return OperationAnswer(question.safeChoice)
        }
        let recorder = UpdateRecorder(harness.engine.updates())
        let id = await harness.submit(harness.copyJob(["A/a.txt", "A/b.txt"], to: "B"))
        let outcome = try await harness.outcome(of: id)
        #expect(!outcome.wasCancelled)
        #expect(harness.names("B") == ["a.txt", "b.txt"])
        let question = try #require(harness.interaction.askedQuestions.first)
        let text = texts { (question.message, question.informativeText) }
        #expect(text.en.0.hasSuffix("” was disconnected."))
        #expect(text.en.1 == "Reconnect it to continue, or stop and keep the items copied so far.")
        #expect(question.choices == [.keepResumableCopy, .stop])
        #expect(monitor.waitedFor == [uuid])
        try await eventually(timeout: .seconds(30)) { recorder.all.contains { if case .finished = $0 { return true }; return false } }
        #expect(recorder.phases(of: id).contains { if case .waitingForVolume = $0 { return true }; return false })
    }

    @Test func stopKeepsThePartialCopyAndEndsTheJournalStopped() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/T/a.txt", "a")
        try harness.file("A/T/b.txt", "b")
        try harness.folder("B")
        harness.hooks.inject(ENXIO, into: .readSource, matching: "b.txt", times: 1)
        harness.interaction.answer(["deviceDisconnected": .stop])
        let id = await harness.submit(harness.copyJob(["A/T"], to: "B"))
        let outcome = try await harness.outcome(of: id)
        #expect(outcome.wasCancelled)
        #expect(harness.names("B/T") == ["a.txt"], "the partial copy stays")
        #expect(harness.journals.journal(for: id)?.endStatus == .stopped)
    }

    @Test func aLostNetworkShareIsAWaitNotAnError() async throws {
        let harness = try EngineHarness(adjust: { $0.fileSystemType = "smbfs"; $0.supportsCloning = false })
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        let uuid = try #require(try harness.services.volumes.capability(for: harness.url("B")).uuid)
        harness.hooks.inject(ENOTCONN, into: .write, times: 1)
        let recorder = UpdateRecorder(harness.engine.updates())
        let monitor = harness.volumeMonitor
        let id = await harness.submit(harness.copyJob(["A/a.txt"], to: "B"))
        try await eventually(timeout: .seconds(30)) { recorder.phases(of: id).contains(.waitingForNetwork) }
        monitor.reconnect(uuid)
        _ = try await harness.outcome(of: id)
        #expect(harness.interaction.askedFailures.isEmpty, "no error while the share comes back")
        #expect(harness.contents("B/a.txt") == "a")
        let text = texts { OperationProgress(kind: .copy, phase: .waitingForNetwork, startedAt: Date()).statusText() }
        #expect(text.en == "Waiting for network…" && text.de == "Warten auf Netzwerk\u{00A0}…")
    }

    @Test func afterTheWaitTheRowOffersTryAgainAndCancel() async throws {
        let harness = try EngineHarness(adjust: { $0.fileSystemType = "smbfs"; $0.supportsCloning = false })
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.inject(ENOTCONN, into: .write, times: 1)
        harness.interaction.onError { _ in ErrorRecoveryDecision(.cancel) }
        let outcome = try await harness.copy(["A/a.txt"], to: "B")
        #expect(outcome.wasCancelled)
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .networkLost)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.message == "The specified network name is no longer available.")
        #expect(presentation.de.message == "Der angegebene Netzwerkname ist nicht mehr verfügbar.")
        #expect(presentation.en.buttons == [.tryAgain, .cancel])
    }

    // MARK: Descriptors and transient errors (OPS-G021, OPS-G029)

    @Test func emfileIsRetriedAfterReleasingDescriptors() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.inject(EMFILE, into: .openSource, matching: "a.txt", times: 2)
        _ = try await harness.copy(["A/a.txt"], to: "B")
        #expect(harness.interaction.askedFailures.isEmpty)
        #expect(harness.contents("B/a.txt") == "a")
    }

    @Test func aPersistentEMFILEShowsTheSheet() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.inject(EMFILE, into: .openSource, matching: "a.txt", times: 10)
        _ = try await harness.copy(["A/a.txt"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .tooManyOpenFiles)
        let presentation = texts { FailurePresentation(failure) }
        #expect(presentation.en.message == "MacExplorer has too many files open.")
        #expect(presentation.de.message == "MacExplorer hat zu viele Dateien geöffnet.")
        #expect(presentation.en.informativeText == "Close some tabs or windows, then try again.")
        #expect(presentation.en.technicalDetails.hasPrefix("Error 24 (EMFILE)"))
        #expect(presentation.en.buttons == [.tryAgain, .skip, .cancel])
    }

    @Test func enfileShowsTheSystemText() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.inject(ENFILE, into: .openSource, matching: "a.txt", times: 1)
        _ = try await harness.copy(["A/a.txt"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        let text = texts { FailurePresentation(failure).message }
        #expect(text.en == "Your Mac has too many files open. Quit apps you aren’t using, then try again.")
        #expect(text.de == "Auf deinem Mac sind zu viele Dateien geöffnet. Beende Apps, die du nicht verwendest, und versuche es dann erneut.")
    }

    @Test func eintrIsRetriedSilently() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.inject(EINTR, into: .openSource, matching: "a.txt", times: 3)
        _ = try await harness.copy(["A/a.txt"], to: "B")
        #expect(harness.interaction.askedFailures.isEmpty)
        #expect(harness.contents("B/a.txt") == "a")
    }

    @Test func ebadfIsAnInternalFaultWhileTheVolumeIsThere() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.inject(EBADF, into: .openSource, matching: "a.txt", times: 1)
        _ = try await harness.copy(["A/a.txt"], to: "B")
        let failure = try #require(harness.interaction.askedFailures.first)
        #expect(failure.error.kind == .underlying)
        let text = texts { FailurePresentation(failure).message }
        #expect(text.en.hasPrefix("An unexpected error is keeping you from copying the file."))
    }
}
