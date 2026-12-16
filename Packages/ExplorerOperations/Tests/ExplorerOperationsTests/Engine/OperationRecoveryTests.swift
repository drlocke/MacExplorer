import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Recovery at relaunch (OPS-G010) and resuming interrupted copies (OPS-G012).
@Suite(.timeLimit(.minutes(3)))
struct OperationRecoveryTests {
    static func crash(_ harness: EngineHarness, _ job: any OperationJob) async {
        do {
            _ = try await harness.run(job)
            Issue.record("the job was expected to crash")
        } catch {}
    }

    // MARK: Moves

    @Test(.enabled(if: DiskImage.isSupported)) func anInterruptedCrossVolumeMoveIsReportedWithItsCounts() async throws {
        let image = try await DiskImage.make(.apfs)
        let harness = try EngineHarness(durability: DurabilityPolicy(maximumFiles: 5))
        for index in 1...12 { try harness.file("Downloads/f\(String(format: "%02d", index)).txt", "content \(index)") }
        harness.hooks.crash(at: .readSource, matching: "f09.txt")
        let sources = (1...12).map { harness.url("Downloads/f\(String(format: "%02d", $0)).txt") }
        await Self.crash(harness, TransferJob(mode: .move, sources: sources, destination: image.mountPoint, services: harness.services))
        let recovery = OperationRecovery(services: harness.services)
        let report = await recovery.scan()
        let operation = try #require(report.interrupted.first)
        #expect(report.interrupted.count == 1)
        #expect(operation.kind == .move)
        #expect(operation.itemCount == 12)
        #expect(operation.committedCount == 8)
        #expect(operation.sourcesDeletedCount == 5, "the first batch was durable and its sources deleted")
        #expect(operation.actions == [.finishMove, .undoMove, .decideLater])
        let line = texts { operation.summaryLine }
        #expect(line.en == "Moving 12 items from “Downloads” to “APFSIMG”: 5 moved, 7 still in “Downloads”.")
        #expect(line.de == "12 Objekte werden von „Downloads“ nach „APFSIMG“ verschoben: 5 bewegt, 7 noch in „Downloads“.")
        let message = texts { report.message }
        #expect(message.en == "MacExplorer quit while 1 file operation was running.")
        #expect(message.de == "MacExplorer wurde beendet, während 1 Dateivorgang lief.")
        let title = texts { RecoveryReport.title }
        #expect(title.en == "Interrupted Operations" && title.de == "Unterbrochene Vorgänge")
        // The journal stays until the user decides.
        _ = try await recovery.perform(.decideLater, on: operation.id)
        #expect(harness.journals.journal(for: operation.id) != nil)
        #expect(await recovery.scan().interrupted.count == 1)
    }

    @Test(.enabled(if: DiskImage.isSupported)) func finishMoveDeletesOnlyUnchangedSources() async throws {
        let image = try await DiskImage.make(.apfs)
        let harness = try EngineHarness(durability: DurabilityPolicy(maximumFiles: 100))
        for index in 1...4 { try harness.file("S/f\(index).txt", "content \(index)") }
        harness.hooks.crash(at: .readSource, matching: "f4.txt")
        let sources = (1...4).map { harness.url("S/f\($0).txt") }
        await Self.crash(harness, TransferJob(mode: .move, sources: sources, destination: image.mountPoint, services: harness.services))
        // Nothing was deleted yet (no batch closed); f2 changed after it was copied.
        #expect(harness.names("S") == ["f1.txt", "f2.txt", "f3.txt", "f4.txt"])
        try harness.file("S/f2.txt", "changed afterwards, longer")
        let recovery = OperationRecovery(services: harness.services)
        let operation = try #require(await recovery.scan().interrupted.first)
        #expect(operation.committedCount == 3)
        _ = try await recovery.perform(.finishMove, on: operation.id)
        #expect(harness.names("S") == ["f2.txt", "f4.txt"], "the changed source is kept (both versions stay)")
        #expect(FileManager.default.fileExists(atPath: image.url("f1.txt").path))
        #expect(FileManager.default.fileExists(atPath: image.url("f2.txt").path))
        #expect(harness.journals.journal(for: operation.id) == nil)
    }

    @Test(.enabled(if: DiskImage.isSupported)) func undoMoveDeletesOnlyMatchingCopies() async throws {
        let image = try await DiskImage.make(.apfs)
        let harness = try EngineHarness(durability: DurabilityPolicy(maximumFiles: 100))
        for index in 1...3 { try harness.file("S/f\(index).txt", "content \(index)") }
        harness.hooks.crash(at: .readSource, matching: "f3.txt")
        let sources = (1...3).map { harness.url("S/f\($0).txt") }
        await Self.crash(harness, TransferJob(mode: .move, sources: sources, destination: image.mountPoint, services: harness.services))
        try Data("edited on the destination".utf8).write(to: image.url("f2.txt"))
        let recovery = OperationRecovery(services: harness.services)
        let operation = try #require(await recovery.scan().interrupted.first)
        _ = try await recovery.perform(.undoMove, on: operation.id)
        #expect(!FileManager.default.fileExists(atPath: image.url("f1.txt").path))
        #expect(FileManager.default.fileExists(atPath: image.url("f2.txt").path), "a copy that changed is kept")
        #expect(harness.names("S") == ["f1.txt", "f2.txt", "f3.txt"])
    }

    @Test func anInterruptedSameVolumeMoveCanBeUndone() async throws {
        let harness = try EngineHarness()
        for name in ["a", "b", "c"] { try harness.file("S/\(name).txt", name) }
        try harness.file("S/F/inner.txt", "i")
        try harness.folder("D")
        harness.hooks.crash(at: .renameExclusive, matching: "c.txt")
        await Self.crash(harness, harness.moveJob(["S/F", "S/a.txt", "S/b.txt", "S/c.txt"], to: "D"))
        #expect(harness.names("D") == ["F", "a.txt", "b.txt"])
        let recovery = OperationRecovery(services: harness.services)
        let operation = try #require(await recovery.scan().interrupted.first)
        #expect(operation.sourcesDeletedCount == 3, "the folder counts with its file")
        #expect(operation.itemCount == 4)
        _ = try await recovery.perform(.undoMove, on: operation.id)
        #expect(harness.names("S") == ["F", "a.txt", "b.txt", "c.txt"])
        #expect(harness.contents("S/F/inner.txt") == "i")
        #expect(harness.names("D").isEmpty)
    }

    // MARK: Copies (OPS-G012)

    @Test func anInterruptedCopyCanBeResumed() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 1...6 { try harness.file("S/Tree/f\(index).txt", "content \(index)") }
        try harness.file("S/Tree/Sub/deep.txt", "deep")
        try harness.folder("D")
        harness.hooks.crash(at: .readSource, matching: "f4.txt")
        await Self.crash(harness, harness.copyJob(["S/Tree"], to: "D"))
        let partialID = try #require(OperationRecovery.partialCopyOperationID(of: harness.url("D/Tree")))
        #expect(BusyItemDetector.hasFinderBusyMarker(harness.url("D/Tree")), "Finder sees the folder as busy")
        let committedInodes = ["f1.txt", "f2.txt", "f3.txt"].map { harness.inode("D/Tree/\($0)") }
        let recovery = OperationRecovery(services: harness.services)
        let report = await recovery.scan()
        let operation = try #require(report.interrupted.first)
        #expect(operation.id == partialID)
        #expect(operation.kind == .copy)
        #expect(operation.actions == [.resumeCopy, .keepPartialCopy, .deletePartialCopy])
        let summary = texts { operation.summaryLine }
        #expect(summary.en.hasSuffix(": 3 of 7 copied."))
        #expect(summary.de.hasSuffix(": 3 von 7 kopiert."))
        let job = try #require(try await recovery.perform(.resumeCopy, on: operation.id))
        let outcome = try await harness.run(job)
        #expect(!outcome.wasCancelled)
        #expect(harness.interaction.askedConflicts.isEmpty, "committed items and the partial folder need no questions")
        for index in 1...6 { #expect(harness.contents("D/Tree/f\(index).txt") == "content \(index)") }
        #expect(harness.contents("D/Tree/Sub/deep.txt") == "deep")
        #expect(["f1.txt", "f2.txt", "f3.txt"].map { harness.inode("D/Tree/\($0)") } == committedInodes, "committed files are not copied again")
        #expect(OperationRecovery.partialCopyOperationID(of: harness.url("D/Tree")) == nil, "the partial-copy marker is gone")
        #expect(!BusyItemDetector.hasFinderBusyMarker(harness.url("D/Tree")))
        #expect(harness.journalFiles.isEmpty)
        #expect(CrashSafetyTests.leftovers(harness, "D/Tree").isEmpty)
    }

    @Test func aCancelledCopyStaysResumable() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 1...4 { try harness.file("S/Tree/f\(index).txt", "content \(index)") }
        try harness.folder("D")
        let gate = BlockingGate()
        harness.hooks.before(.readSource, matching: "f3.txt") { _ in gate.arriveAndWait() }
        let id = await harness.submit(harness.copyJob(["S/Tree"], to: "D"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        await harness.engine.cancel(id)
        gate.open()
        #expect(try await harness.outcome(of: id).wasCancelled)
        let recovery = OperationRecovery(services: harness.services)
        let report = await recovery.scan()
        #expect(report.interrupted.isEmpty, "a cancelled copy is no interruption")
        let resumable = try #require(report.resumable.first)
        #expect(resumable.id == id)
        #expect(resumable.endStatus == .cancelled)
        let job = try #require(recovery.resumeJob(for: id))
        _ = try await harness.run(job)
        #expect(harness.names("D/Tree") == ["f1.txt", "f2.txt", "f3.txt", "f4.txt"])
        #expect(harness.journals.journal(for: id) == nil)
        let badge = texts { OperationRecovery.partialCopyBadge(isFinderCopy: false) }
        #expect(badge.en == "Partial copy" && badge.de == "Unvollständige Kopie")
        #expect(texts { OperationRecovery.partialCopyBadge(isFinderCopy: true) }.en == "Partial copy (Finder)")
    }

    @Test func keepPartialCopyForgetsTheOperation() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 1...3 { try harness.file("S/Tree/f\(index).txt", "\(index)") }
        try harness.folder("D")
        harness.hooks.crash(at: .readSource, matching: "f3.txt")
        await Self.crash(harness, harness.copyJob(["S/Tree"], to: "D"))
        let recovery = OperationRecovery(services: harness.services)
        let operation = try #require(await recovery.scan().interrupted.first)
        _ = try await recovery.perform(.keepPartialCopy, on: operation.id)
        #expect(harness.names("D/Tree") == ["f1.txt", "f2.txt"])
        #expect(OperationRecovery.partialCopyOperationID(of: harness.url("D/Tree")) == nil)
        #expect(!BusyItemDetector.hasFinderBusyMarker(harness.url("D/Tree")))
        #expect(harness.journalFiles.isEmpty)
    }

    @Test func deletePartialCopyMovesItToTheTrash() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 1...3 { try harness.file("S/Tree/f\(index).txt", "\(index)") }
        try harness.file("S/top.txt", "t")
        try harness.file("S/zlast.txt", "z")
        try harness.folder("D")
        harness.hooks.crash(at: .readSource, matching: "zlast.txt")
        await Self.crash(harness, harness.copyJob(["S/Tree", "S/top.txt", "S/zlast.txt"], to: "D"))
        let recovery = OperationRecovery(services: harness.services)
        let operation = try #require(await recovery.scan().interrupted.first)
        _ = try await recovery.perform(.deletePartialCopy, on: operation.id)
        #expect(harness.names("D").isEmpty)
        #expect(harness.names("Trash").sorted() == ["Tree", "top.txt"])
        #expect(harness.journalFiles.isEmpty)
    }

    // MARK: Other jobs

    @Test func anInterruptedRenameBatchIsFinishedAutomatically() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        try harness.file("A/b.txt", "b")
        try harness.file("A/c.txt", "c")
        harness.hooks.crash(at: .renameExclusive, matching: "b2.txt")
        let job = BatchRenameJob(renames: [(harness.url("A/a.txt"), "a2.txt"), (harness.url("A/b.txt"), "b2.txt"), (harness.url("A/c.txt"), "c2.txt")],
                                 services: harness.services)
        await Self.crash(harness, job)
        #expect(harness.names("A").contains("a2.txt"))
        let report = await OperationRecovery(services: harness.services).scan()
        #expect(report.finishedRenameBatches == 1)
        #expect(report.interrupted.isEmpty)
        #expect(harness.names("A") == ["a2.txt", "b2.txt", "c2.txt"])
        #expect(harness.contents("A/b2.txt") == "b")
        #expect(harness.journalFiles.isEmpty)
    }

    @Test func anInterruptedTrashJobIsReported() async throws {
        let harness = try EngineHarness()
        for name in ["a", "b", "c"] { try harness.file("A/\(name).txt") }
        harness.hooks.crash(at: .trash, matching: "b.txt")
        await Self.crash(harness, MoveToTrashJob(items: ["a", "b", "c"].map { harness.url("A/\($0).txt") }, services: harness.services))
        let recovery = OperationRecovery(services: harness.services)
        let operation = try #require(await recovery.scan().interrupted.first)
        #expect(operation.kind == .moveToTrash)
        #expect(operation.removedCount == 1)
        #expect(operation.actions == [.show, .ok])
        let line = texts { operation.summaryLine }
        #expect(line.en == "Moving 3 items to the Trash: stopped after 1 item.")
        #expect(line.de.hasSuffix("nach 1 Objekt abgebrochen."))
        _ = try await recovery.perform(.ok, on: operation.id)
        #expect(harness.journalFiles.isEmpty)
    }

    @Test func expiredJournalsCanBeForgotten() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("S/Tree/f1.txt", "1")
        try harness.file("S/Tree/f2.txt", "2")
        try harness.folder("D")
        harness.hooks.crash(at: .readSource, matching: "f2.txt")
        await Self.crash(harness, harness.copyJob(["S/Tree"], to: "D"))
        let url = try #require(harness.journalFiles.first)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-31 * 24 * 3600)], ofItemAtPath: url.path)
        let recovery = OperationRecovery(services: harness.services)
        let operation = try #require(await recovery.scan().interrupted.first)
        #expect(operation.isExpired)
        #expect(operation.actions.last == .discard)
        _ = try await recovery.perform(.discard, on: operation.id)
        #expect(harness.journalFiles.isEmpty)
        #expect(harness.names("D/Tree") == ["f1.txt"], "forgetting keeps the files")
    }

    @Test func unknownOperationsCannotBePerformed() async throws {
        let harness = try EngineHarness()
        await #expect(throws: ExplorerError.self) { try await OperationRecovery(services: harness.services).perform(.ok, on: UUID()) }
    }

    @Test(.enabled(if: DiskImage.isSupported)) func journalsOfUnmountedVolumesWaitForThem() async throws {
        let image = try await DiskImage.make(.hfs)
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 1...3 { try harness.file("S/f\(index).txt", "\(index)") }
        harness.hooks.crash(at: .readSource, matching: "f3.txt")
        let sources = (1...3).map { harness.url("S/f\($0).txt") }
        await Self.crash(harness, TransferJob(mode: .copy, sources: sources, destination: image.mountPoint, services: harness.services))
        let uuid = try #require(try harness.services.volumes.capability(for: image.mountPoint).uuid)
        try await image.detach()
        let recovery = OperationRecovery(services: harness.services)
        let waiting = try #require(await recovery.scan().interrupted.first)
        #expect(waiting.waitingForVolumeName == "HFSIMG")
        #expect(waiting.actions == [.decideLater])
        let line = texts { waiting.summaryLine }
        #expect(line.en.hasSuffix(": Waiting for “HFSIMG”"))
        #expect(line.de.hasSuffix(": Warten auf „HFSIMG“"))
        try await image.attach()
        harness.services.volumes.invalidate()
        let report = await recovery.volumeDidMount(uuid: uuid)
        let operation = try #require(report.interrupted.first)
        #expect(operation.waitingForVolumeName == nil)
        #expect(operation.committedCount == 2)
        #expect(report.removedLeftovers == 1, "the journaled temp on the image is removed once it is back")
        // Journals of other volumes are left alone by the mount scan.
        #expect(await recovery.volumeDidMount(uuid: "OTHER").interrupted.isEmpty)
    }

    @Test func recoveryActionTitles() {
        let expected: [RecoveryAction: (String, String)] = [
            .finishMove: ("Finish Move", "Bewegen abschließen"),
            .undoMove: ("Undo Move", "Bewegen widerrufen"),
            .decideLater: ("Decide Later", "Später entscheiden"),
            .resumeCopy: ("Resume Copy", "Kopieren fortsetzen"),
            .keepPartialCopy: ("Keep Partial Copy", "Unvollständige Kopie behalten"),
            .deletePartialCopy: ("Delete Partial Copy", "Unvollständige Kopie löschen"),
        ]
        for (action, strings) in expected {
            let title = texts { action.title }
            #expect(title.en == strings.0)
            #expect(title.de == strings.1)
        }
        for action in RecoveryAction.allCases { #expect(!action.title.isEmpty) }
    }
}
