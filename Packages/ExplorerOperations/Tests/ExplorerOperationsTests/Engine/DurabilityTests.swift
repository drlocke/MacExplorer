import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Durability barriers before publishing and before a job reports success (OPS-G008).
@Suite(.timeLimit(.minutes(3)))
struct DurabilityTests {
    // MARK: Durability (OPS-G008)

    @Test(.enabled(if: DiskImage.isSupported)) func sourcesAreDeletedOnlyAfterTheirBatchIsDurable() async throws {
        let image = try await DiskImage.make(.hfs)
        let harness = try EngineHarness(durability: DurabilityPolicy(maximumFiles: 10, maximumBytes: 1 << 40, maximumInterval: .seconds(600)))
        for index in 0..<35 { try harness.file("S/F/f\(String(format: "%02d", index)).txt", "\(index)") }
        // Keep the journal: crash when the last source would be deleted.
        harness.hooks.crash(at: .unlink, matching: "f34.txt")
        do {
            _ = try await harness.run(TransferJob(mode: .move, sources: [harness.url("S/F")], destination: image.mountPoint, services: harness.services))
        } catch {}
        let journal = try #require(harness.journalFiles.first.flatMap { harness.journals.read($0) })
        var durable = 0
        var committedBeforeBarrier = 0
        var committed = 0
        for entry in journal.entries {
            switch entry.type {
            case .committed: committed += 1
            case .batchDurable:
                durable += 1
                committedBeforeBarrier = committed
            case .sourceDeleted:
                #expect(durable > 0, "no source is deleted before a durability barrier")
                #expect(committedBeforeBarrier > 0)
            default: break
            }
        }
        #expect(durable == 4, "35 files in batches of 10")
        #expect(journal.entries(.sourceDeleted).count == 34)
        #expect(harness.names("S/F") == ["f34.txt"], "only the last source is still there")
    }

    @Test(.enabled(if: DiskImage.isSupported)) func aMoveOfManySmallFilesNeedsFewBarriers() async throws {
        let image = try await DiskImage.make(.apfs, sizeMB: 128)
        let harness = try EngineHarness()
        for index in 0..<1_000 { try harness.file("S/F/f\(index).txt", "x") }
        harness.hooks.clearEvents()
        let start = ContinuousClock.now
        _ = try await harness.run(TransferJob(mode: .move, sources: [harness.url("S/F")], destination: image.mountPoint, services: harness.services))
        let elapsed = ContinuousClock.now - start
        let flushes = harness.hooks.events(of: .fullFlush).filter { $0.path == image.mountPoint.appending(component: "F").path || $0.path.hasPrefix(image.mountPoint.path) }
        // Each barrier opens the folder and flushes it once: two recorded calls.
        let barriers = flushes.count / 2
        let allowedByTime = Int(elapsed.components.seconds / 2) + 1
        #expect(barriers <= 4 + 1 + allowedByTime, "\(barriers) barriers for 1 000 files")
        #expect(!harness.exists("S/F"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: image.url("F").path).count == 1_000)
    }

    @Test(.enabled(if: DiskImage.isSupported)) func copiesToRemovableVolumesFlushBeforeTheyFinish() async throws {
        let image = try await DiskImage.make(.exfat)
        let harness = try EngineHarness()
        try harness.file("A/a.txt", "a")
        harness.hooks.clearEvents()
        let recorder = UpdateRecorder(harness.engine.updates())
        let id = await harness.submit(TransferJob(mode: .copy, sources: [harness.url("A/a.txt")], destination: image.mountPoint, services: harness.services))
        _ = try await harness.outcome(of: id)
        #expect(harness.hooks.events(of: .fullFlush).contains { $0.path == image.mountPoint.path }, "a final F_FULLFSYNC")
        try await eventually(timeout: .seconds(30)) { recorder.details(of: id).contains { $0 == .finishing } }
        let text = texts { OperationStatusDetail.finishing.text }
        #expect(text.en == "Finishing…" && text.de == "Wird abgeschlossen\u{00A0}…")
    }

    @Test func copiesToInternalAPFSNeedNoFinalFlush() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        harness.hooks.clearEvents()
        _ = try await harness.copy(["A/a.txt"], to: "B")
        #expect(harness.hooks.events(of: .fullFlush).isEmpty)
        #expect(!harness.hooks.events(of: .barrierFlush).isEmpty, "a barrier between data and rename")
    }
}
