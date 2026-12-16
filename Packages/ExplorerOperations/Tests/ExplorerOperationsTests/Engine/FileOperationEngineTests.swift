import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

/// A job whose body the test writes (engine behaviour independent of file work).
struct ScriptedJob: OperationJob {
    var kind: FileOperationKind = .setTags
    var volume: URL?
    var body: @Sendable (any OperationContext) async throws -> OperationOutcome

    var initialProgress: OperationProgress { OperationProgress(kind: kind, phase: .running, totalItems: 1, totalBytes: 0, startedAt: Date()) }
    var involvedVolumeURLs: [URL] { [volume].compactMap { $0 } }

    func run(in context: any OperationContext) async throws -> OperationOutcome {
        try await body(context)
    }
}

/// Keeps a descriptor token until it is released (tests that exhaust a pool).
final class HeldToken {
    private var token: DescriptorToken?

    init(_ token: consuming DescriptorToken) {
        self.token = consume token
    }
}

/// The engine: submission, events, throttling, pause/resume/cancel, concurrency, admission,
/// standing answers and the administrator rule (OPS-041 … OPS-047, OPS-051, OPS-111).
@Suite(.timeLimit(.minutes(3)))
struct FileOperationEngineTests {
    // MARK: Submitting and events

    @Test func submitPublishesSubmittedProgressAndFinished() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "x")
        try harness.folder("B")
        let recorder = UpdateRecorder(harness.engine.updates())
        let job = harness.copyJob(["A/a.txt"], to: "B")
        let id = await harness.submit(job)
        #expect(id == job.initialProgress.id)
        let outcome = try await harness.outcome(of: id)
        #expect(outcome.createdItems.count == 1)
        try await eventually(timeout: .seconds(30)) { recorder.all.contains { if case .finished(let progress, _) = $0 { return progress.id == id }; return false } }
        let updates = recorder.all.filter { $0.jobID == id }
        guard case .submitted(let submitted) = updates.first else {
            Issue.record("the first event is the submission")
            return
        }
        #expect(submitted.kind == .copy)
        guard case .finished(let final, let finalOutcome) = updates.last else {
            Issue.record("the last event is the completion")
            return
        }
        #expect(final.phase == .finished)
        #expect(final.totalItems == 1)
        #expect(finalOutcome.createdItems == outcome.createdItems)
        #expect(await harness.engine.progress(of: id)?.phase == .finished)
        #expect(await harness.engine.hasActiveJobs == false)
    }

    @Test func progressIsThrottledToTenSnapshotsPerSecond() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 0..<400 { try harness.file("A/f\(index).txt", String(repeating: "x", count: 100)) }
        try harness.folder("B")
        let recorder = UpdateRecorder(harness.engine.updates())
        let start = ContinuousClock.now
        let id = await harness.submit(harness.copyJob(["A"], to: "B"))
        _ = try await harness.outcome(of: id)
        let elapsed = ContinuousClock.now - start
        try await eventually(timeout: .seconds(30)) { recorder.all.contains { if case .finished = $0 { return true }; return false } }
        let running = recorder.progress(of: id).filter { $0.phase == .running }
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        // ≤ 10 per second plus the phase changes and status details.
        #expect(Double(running.count) <= seconds * 10 + 8, "\(running.count) snapshots in \(seconds) s")
        #expect(harness.names("B/A").count == 400)
    }

    @Test func speedSamplesAppearWhileBytesFlow() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for index in 0..<6 { try harness.bigFile("A/f\(index).bin", size: 2 << 20) }
        try harness.folder("B")
        harness.hooks.before(.readSource, once: false) { _ in Thread.sleep(forTimeInterval: 0.12) }
        let recorder = UpdateRecorder(harness.engine.updates())
        let id = await harness.submit(harness.copyJob(["A"], to: "B"))
        _ = try await harness.outcome(of: id)
        try await eventually(timeout: .seconds(30)) { recorder.all.contains { if case .finished = $0 { return true }; return false } }
        let snapshots = recorder.progress(of: id)
        #expect(snapshots.contains { !$0.speedSamples.isEmpty }, "speed samples accompany the byte progress (OPS-042)")
        #expect(snapshots.last?.totalBytes == Int64(6 << 21))
    }

    // MARK: Pause, resume, cancel (OPS-044)

    @Test func pauseStopsTheJobAndResumeFinishesIt() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/a.bin", size: 300_000)
        try harness.bigFile("A/b.bin", size: 300_000)
        try harness.bigFile("A/c.bin", size: 300_000)
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.readSource, matching: "b.bin") { _ in gate.arriveAndWait() }
        let recorder = UpdateRecorder(harness.engine.updates())
        let id = await harness.submit(harness.copyJob(["A/a.bin", "A/b.bin", "A/c.bin"], to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        await harness.engine.pause(id)
        #expect(await harness.engine.progress(of: id)?.phase == .paused)
        gate.open()
        try await Task.sleep(for: .milliseconds(400))
        #expect(!harness.exists("B/c.bin"), "a paused job copies nothing after the current file")
        #expect(await harness.engine.progress(of: id)?.phase == .paused)
        let pausedBytes = await harness.engine.progress(of: id)?.completedBytes
        try await Task.sleep(for: .milliseconds(200))
        #expect(await harness.engine.progress(of: id)?.completedBytes == pausedBytes)
        await harness.engine.resume(id)
        let outcome = try await harness.outcome(of: id)
        #expect(!outcome.wasCancelled)
        for name in ["a.bin", "b.bin", "c.bin"] {
            #expect(try Data(contentsOf: harness.url("B/\(name)")) == Data(contentsOf: harness.url("A/\(name)")))
        }
        #expect(recorder.phases(of: id).contains(.paused))
    }

    @Test func cancelKeepsCompletedCopiesAndDiscardsTheItemInFlight() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for name in ["a", "b", "c", "d", "e"] { try harness.bigFile("A/\(name).bin", size: 200_000) }
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.readSource, matching: "d.bin") { _ in gate.arriveAndWait() }
        let id = await harness.submit(harness.copyJob(["a", "b", "c", "d", "e"].map { "A/\($0).bin" }, to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        await harness.engine.cancel(id)
        gate.open()
        let outcome = try await harness.outcome(of: id)
        #expect(outcome.wasCancelled)
        #expect(harness.names("B") == ["a.bin", "b.bin", "c.bin"], "exactly the completed files and no temp")
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["a.bin", "b.bin", "c.bin"])
        let undo = try #require(outcome.undo)
        #expect(undo.items.count == 3, "undo covers only the completed part")
        #expect(await harness.engine.progress(of: id)?.phase == .cancelled)
        // The cancelled copy stays resumable (OPS-G012).
        let journal = try #require(harness.journals.journal(for: id))
        #expect(journal.endStatus == .cancelled)
    }

    @Test func cancellingAMoveKeepsTheMovedItemsMoved() async throws {
        let harness = try EngineHarness()
        for name in ["a", "b", "c", "d", "e"] { try harness.file("A/\(name).txt", name) }
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.renameExclusive, matching: "d.txt") { _ in gate.arriveAndWait() }
        let id = await harness.submit(harness.moveJob(["a", "b", "c", "d", "e"].map { "A/\($0).txt" }, to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        await harness.engine.cancel(id)
        gate.open()
        let outcome = try await harness.outcome(of: id)
        #expect(outcome.wasCancelled)
        #expect(harness.names("A") == ["e.txt"])
        #expect(harness.names("B") == ["a.txt", "b.txt", "c.txt", "d.txt"])
        #expect(outcome.undo?.items.count == 4)
    }

    @Test func cancellingAWaitingJobEndsItAtOnce() async throws {
        let harness = try EngineHarness(adjust: withoutClones, settings: settings { $0.files.parallelJobsPerVolume = 1 })
        try harness.bigFile("A/a.bin", size: 10_000)
        try harness.file("A/b.txt", "b")
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.readSource, matching: "a.bin") { _ in gate.arriveAndWait() }
        let first = await harness.submit(harness.copyJob(["A/a.bin"], to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        let second = await harness.submit(harness.copyJob(["A/b.txt"], to: "B"))
        try await eventually(timeout: .seconds(30)) { await harness.engine.progress(of: second)?.phase == .waitingForAdmission }
        await harness.engine.cancel(second)
        let outcome = try await harness.outcome(of: second)
        #expect(outcome.wasCancelled)
        #expect(!harness.exists("B/b.txt"))
        gate.open()
        _ = try await harness.outcome(of: first)
        #expect(harness.exists("B/a.bin"))
    }

    @Test func cancelAllStopsEveryJob() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/a.bin", size: 10_000)
        try harness.bigFile("A/b.bin", size: 10_000)
        try harness.folder("B")
        try harness.folder("C")
        let gate = BlockingGate()
        harness.hooks.before(.readSource, once: false) { _ in gate.arriveAndWait() }
        let first = await harness.submit(harness.copyJob(["A/a.bin"], to: "B"))
        let second = await harness.submit(harness.copyJob(["A/b.bin"], to: "C"))
        try await eventually(timeout: .seconds(30)) { gate.arrivals >= 2 }
        #expect(await harness.engine.hasActiveJobs)
        #expect(await harness.engine.activeJobs.count == 2)
        await harness.engine.cancelAll()
        gate.open()
        #expect(try await harness.outcome(of: first).wasCancelled)
        #expect(try await harness.outcome(of: second).wasCancelled)
        #expect(await harness.engine.hasActiveJobs == false)
        #expect(harness.names("B").isEmpty && harness.names("C").isEmpty)
    }

    // MARK: Concurrency (OPS-043) and admission (OPS-047)

    @Test func aConflictOfOneJobDoesNotPauseAnother() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/x.txt", "new")
        try harness.file("B/x.txt", "old")
        for index in 0..<20 { try harness.file("C/f\(index).txt", "\(index)") }
        try harness.folder("D")
        let decision = AsyncGate()
        harness.interaction.onConflicts { conflicts in
            await decision.wait()
            return ConflictAnswer.all(.replace, for: conflicts)
        }
        let first = await harness.submit(harness.copyJob(["A/x.txt"], to: "B"))
        try await eventually(timeout: .seconds(30)) { decision.hasArrived }
        #expect(await harness.engine.progress(of: first)?.phase == .waitingForDecision)
        let second = await harness.submit(harness.copyJob(["C"], to: "D"))
        let secondOutcome = try await harness.outcome(of: second)
        #expect(secondOutcome.createdItems.count == 1)
        #expect(harness.names("D/C").count == 20, "the other job finished while the first waited for its sheet")
        #expect(await harness.engine.progress(of: first)?.phase == .waitingForDecision)
        decision.open()
        _ = try await harness.outcome(of: first)
        #expect(harness.contents("B/x.txt") == "new")
    }

    @Test func aThirdJobToTheSameVolumeWaitsAndStartNowAdmitsIt() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        for name in ["a", "b", "c"] { try harness.bigFile("A/\(name).bin", size: 10_000) }
        for folder in ["B1", "B2", "B3"] { try harness.folder(folder) }
        let gate = BlockingGate()
        harness.hooks.before(.readSource, once: false) { _ in gate.arriveAndWait() }
        let first = await harness.submit(harness.copyJob(["A/a.bin"], to: "B1"))
        let second = await harness.submit(harness.copyJob(["A/b.bin"], to: "B2"))
        try await eventually(timeout: .seconds(30)) { gate.arrivals >= 2 }
        let third = await harness.submit(harness.copyJob(["A/c.bin"], to: "B3"))
        try await eventually(timeout: .seconds(30)) { await harness.engine.progress(of: third)?.phase == .waitingForAdmission }
        let status = try #require(await harness.engine.progress(of: third))
        #expect(LocalizationOverride.withLanguage("en") { status.statusText() } == "Waiting…")
        #expect(LocalizationOverride.withLanguage("de") { status.statusText() } == "Warten\u{00A0}…")
        await harness.engine.startNow(third)
        try await eventually(timeout: .seconds(30)) { gate.arrivals >= 3 }
        gate.open()
        for id in [first, second, third] { _ = try await harness.outcome(of: id) }
        #expect(harness.exists("B1/a.bin") && harness.exists("B2/b.bin") && harness.exists("B3/c.bin"))
    }

    @Test func aWaitingJobStartsWhenASlotFrees() async throws {
        let harness = try EngineHarness(adjust: withoutClones, settings: settings { $0.files.parallelJobsPerVolume = 1 })
        try harness.bigFile("A/a.bin", size: 10_000)
        try harness.bigFile("A/b.bin", size: 10_000)
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.readSource, matching: "a.bin") { _ in gate.arriveAndWait() }
        let first = await harness.submit(harness.copyJob(["A/a.bin"], to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        let second = await harness.submit(harness.copyJob(["A/b.bin"], to: "B"))
        try await eventually(timeout: .seconds(30)) { await harness.engine.progress(of: second)?.phase == .waitingForAdmission }
        gate.open()
        _ = try await harness.outcome(of: first)
        _ = try await harness.outcome(of: second)
        #expect(harness.exists("B/b.bin"))
    }

    @Test(.enabled(if: DiskImage.isSupported)) func jobsToAnotherVolumeStartAtOnce() async throws {
        let image = try await DiskImage.make(.apfs)
        let harness = try EngineHarness(adjust: withoutClones, settings: settings { $0.files.parallelJobsPerVolume = 1 })
        try harness.bigFile("A/a.bin", size: 10_000)
        try harness.bigFile("A/b.bin", size: 10_000)
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.readSource, matching: "a.bin") { _ in gate.arriveAndWait() }
        let first = await harness.submit(harness.copyJob(["A/a.bin"], to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        let other = TransferJob(mode: .copy, sources: [harness.url("A/b.bin")], destination: image.mountPoint, services: harness.services)
        let second = await harness.submit(other)
        _ = try await harness.outcome(of: second)
        #expect(FileManager.default.fileExists(atPath: image.url("b.bin").path))
        let touching = await harness.engine.jobs(touchingVolumeUUID: try #require(harness.services.volumes.capability(for: harness.url("B")).uuid))
        #expect(touching.map(\.id) == [first])
        gate.open()
        _ = try await harness.outcome(of: first)
    }

    @Test func itemsOfOneJobAreProcessedDepthFirstInNameOrder() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("S/b/z.txt")
        try harness.file("S/b/a.txt")
        try harness.file("S/a.txt")
        try harness.file("S/c.txt")
        try harness.file("S/file10.txt")
        try harness.file("S/file9.txt")
        try harness.folder("D")
        harness.hooks.clearEvents()
        _ = try await harness.copy(["S"], to: "D")
        let order = harness.hooks.events(of: .readSource).map(\.path)
        #expect(order == ["a.txt", "a.txt", "z.txt", "c.txt", "file9.txt", "file10.txt"])
    }

    // MARK: Standing answers, questions and delegates

    @Test func skipAllAppliesToLaterFailuresOfTheSameClass() async throws {
        let harness = try EngineHarness()
        harness.interaction.onError { _ in ErrorRecoveryDecision(.skip, appliesToAll: true) }
        let job = ScriptedJob { context in
            let first = try await context.recover(from: OperationFailure(error: ExplorerError(.accessDenied)))
            let second = try await context.recover(from: OperationFailure(error: ExplorerError(.accessDenied)))
            let other = try await context.recover(from: OperationFailure(error: ExplorerError(.notFound)))
            #expect(first == .skipAll)
            #expect(second == .skipAll)
            #expect(other == .skipAll)
            return OperationOutcome()
        }
        _ = try await harness.run(job)
        #expect(harness.interaction.askedFailures.map(\.error.kind) == [.accessDenied, .notFound], "the second access error was not asked")
    }

    @Test func standingQuestionAnswersApplyOnlyWhereOffered() async throws {
        let harness = try EngineHarness()
        harness.interaction.onQuestion { OperationAnswer($0.choices[0], appliesToAll: true) }
        let job = ScriptedJob { context in
            let a = try await context.ask(OperationQuestion(.lockedItem(name: "a", action: .trash)))
            let b = try await context.ask(OperationQuestion(.lockedItem(name: "b", action: .trash)))
            let c = try await context.ask(OperationQuestion(.lockedItem(name: "c", action: .rename)))
            let d = try await context.ask(OperationQuestion(.busyItems(names: ["x"], count: 1)))
            let e = try await context.ask(OperationQuestion(.busyItems(names: ["y"], count: 1)))
            #expect([a, b, c, d, e].map(\.choice) == [.continue, .continue, .continue, .waitAndCopy, .waitAndCopy])
            return OperationOutcome()
        }
        _ = try await harness.run(job)
        // The second trash question used the standing answer; busy items offer no "for all".
        #expect(harness.interaction.askedQuestions.count == 4)
    }

    @Test func cancelChoicesCancelTheJob() async throws {
        let harness = try EngineHarness()
        harness.interaction.onQuestion { _ in OperationAnswer(.cancel) }
        let job = ScriptedJob { context in
            _ = try await context.ask(OperationQuestion(.trashUnavailable(names: ["a"], count: 1)))
            #expect(context.isCancellationRequested)
            try await context.checkpoint()
            return OperationOutcome()
        }
        let outcome = try await harness.run(job)
        #expect(outcome.wasCancelled)
    }

    @Test func conflictStandingAnswersAndPolicies() async throws {
        let harness = try EngineHarness()
        harness.interaction.onConflicts { conflicts in
            ConflictAnswer(resolutions: conflicts.map { _ in .replace }, standing: [.fileOntoFile: .replace], skipsIdenticalFiles: true)
        }
        let date = Date(timeIntervalSince1970: 1_000_000)
        let url = URL(fileURLWithPath: "/tmp/x")
        let job = ScriptedJob { context in
            // Folder merges are silent by default (view.hideFolderMergeConflicts, OPS-062).
            let merge = try await context.resolve(FileConflict(kind: .folderOntoFolder, source: url, destination: url))
            #expect(merge == .merge)
            let first = try await context.resolve(batch: [FileConflict(kind: .fileOntoFile, source: url, destination: url)])
            #expect(first == [.replace])
            // The standing answer and "skip identical files" apply without asking.
            let identical = FileConflict(kind: .fileOntoFile, source: url, destination: url, sourceSize: 5, sourceDateModified: date,
                                         destinationSize: 5, destinationDateModified: date.addingTimeInterval(0.5))
            let later = FileConflict(kind: .fileOntoFile, source: url, destination: url, sourceSize: 5, destinationSize: 6)
            let automatic = try await context.resolve(batch: [identical, later])
            #expect(automatic == [.skip, .replace])
            return OperationOutcome()
        }
        _ = try await harness.run(job)
        #expect(harness.interaction.askedConflicts.count == 1)
        #expect(harness.interaction.phasesWhileAsking == [.waitingForDecision])
    }

    @Test func folderMergesAreAskedWhenTheSettingIsOff() async throws {
        let harness = try EngineHarness(settings: settings { $0.view.hideFolderMergeConflicts = false })
        harness.interaction.onConflicts { ConflictAnswer.all(.skip, for: $0) }
        let url = URL(fileURLWithPath: "/tmp/x")
        let job = ScriptedJob { context in
            let resolution = try await context.resolve(FileConflict(kind: .folderOntoFolder, source: url, destination: url))
            #expect(resolution == .skip)
            return OperationOutcome()
        }
        _ = try await harness.run(job)
        #expect(harness.interaction.askedConflicts.first?.first?.kind == .folderOntoFolder)
    }

    @Test func aCancelledConflictCancelsTheJob() async throws {
        let harness = try EngineHarness()
        harness.interaction.onConflicts { ConflictAnswer(resolutions: Array(repeating: .cancel, count: $0.count)) }
        let url = URL(fileURLWithPath: "/tmp/x")
        let job = ScriptedJob { context in
            _ = try await context.resolve(FileConflict(kind: .fileOntoFile, source: url, destination: url))
            try await context.checkpoint()
            return OperationOutcome()
        }
        #expect(try await harness.run(job).wasCancelled)
    }

    @Test func jobsThatNeededAdministratorRightsRegisterNoUndo() async throws {
        let harness = try EngineHarness()
        harness.interaction.onPrivileged { _ in }
        let target = harness.url("x")
        let job = ScriptedJob { context in
            try await context.runPrivileged(.createFolder(target), reason: "test")
            return OperationOutcome(createdItems: [target], undo: UndoRecord(kind: .newFolder, items: [], date: Date()))
        }
        let outcome = try await harness.run(job)
        #expect(outcome.undo == nil)
        #expect(outcome.notes.contains(.administratorRightsUsed))
        #expect(harness.interaction.privilegedPrimitives == [.createFolder(target)])
        let text = texts { OperationNote.administratorRightsUsed.text }
        #expect(text.en == "This operation can’t be undone because it needed administrator rights."
            || text.en.contains("administrator"))
    }

    @Test func withoutAnAdministratorPathElevationFails() async throws {
        let harness = try EngineHarness()
        let engine = FileOperationEngine(services: harness.services)
        let job = ScriptedJob { context in
            do {
                try await context.runPrivileged(.remove(URL(fileURLWithPath: "/tmp/none")), reason: "test")
                Issue.record("elevation without an executor must fail")
            } catch let error as ExplorerError {
                #expect(error.kind == .accessDenied)
            }
            return OperationOutcome()
        }
        _ = try await engine.perform(job)
    }

    @Test func failuresThatEndAJobAreReportedAsFailed() async throws {
        let harness = try EngineHarness()
        let recorder = UpdateRecorder(harness.engine.updates())
        let job = ScriptedJob { _ in throw OperationFailure(error: ExplorerError(.diskFull), isRetryable: false) }
        let id = await harness.submit(job)
        await #expect(throws: OperationFailure.self) { try await harness.outcome(of: id) }
        try await eventually(timeout: .seconds(30)) { recorder.all.contains { if case .failed = $0 { return true }; return false } }
        #expect(await harness.engine.progress(of: id)?.phase == .failed)
    }

    @Test func otherErrorsAreMappedAndCancellationIsNotAFailure() async throws {
        let harness = try EngineHarness()
        let failing = ScriptedJob { _ in throw CocoaError(.fileWriteOutOfSpace) }
        do {
            _ = try await harness.run(failing)
            Issue.record("expected a failure")
        } catch let failure as OperationFailure {
            #expect(failure.error.kind == .diskFull)
        }
        let cancelled = ScriptedJob { _ in throw CancellationError() }
        #expect(try await harness.run(cancelled).wasCancelled)
    }

    @Test func forgetAndOutcomeOfUnknownJobs() async throws {
        let harness = try EngineHarness()
        let id = await harness.submit(ScriptedJob { _ in OperationOutcome() })
        _ = try await harness.outcome(of: id)
        await harness.engine.forget(id)
        #expect(await harness.engine.progress(of: id) == nil)
        await #expect(throws: ExplorerError.self) { try await harness.outcome(of: UUID()) }
    }

    @Test func aJobCancelledThroughItsPublishedProgressStops() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/a.bin", size: 10_000)
        try harness.bigFile("A/b.bin", size: 10_000)
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.readSource, matching: "a.bin") { _ in gate.arriveAndWait() }
        let id = await harness.submit(harness.copyJob(["A/a.bin", "A/b.bin"], to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        // Finder's cancel button on the arriving item (OPS-051).
        #expect(harness.publisher.published.first?.url.lastPathComponent == "a.bin")
        #expect(harness.publisher.published.first?.isMove == false)
        harness.publisher.cancelFirst()
        gate.open()
        let outcome = try await harness.outcome(of: id)
        #expect(outcome.wasCancelled)
        #expect(!harness.exists("B/b.bin"))
        #expect(harness.publisher.unpublishedCount == harness.publisher.published.count, "every publication ends")
    }

    // MARK: Descriptors (OPS-G020)

    @Test func aJobWaitsForDescriptorsInsteadOfFailing() async throws {
        let budget = DescriptorBudget(limit: 256, timeout: .milliseconds(100))
        let harness = try EngineHarness(adjust: withoutClones, descriptorBudget: budget)
        try harness.bigFile("A/a.bin", size: 10_000)
        try harness.bigFile("A/b.bin", size: 10_000)
        try harness.folder("B1")
        try harness.folder("B2")
        let gate = BlockingGate()
        harness.hooks.before(.readSource, matching: "a.bin") { _ in gate.arriveAndWait() }
        let recorder = UpdateRecorder(harness.engine.updates())
        let first = await harness.submit(harness.copyJob(["A/a.bin"], to: "B1"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        // Take most of the copy pool so the second job can't get its descriptors.
        var held: [HeldToken] = []
        while budget.inUse(.copyEngine) < budget.sizes.capacity(of: .copyEngine) - 5, let token = budget.tryAcquire(.copyEngine) {
            held.append(HeldToken(token))
        }
        let second = await harness.submit(harness.copyJob(["A/b.bin"], to: "B2"))
        try await eventually(timeout: .seconds(30)) { recorder.details(of: second).contains { $0 == .waitingForDescriptors } }
        #expect(!harness.exists("B2/b.bin"))
        held.removeAll()
        gate.open()
        _ = try await harness.outcome(of: first)
        _ = try await harness.outcome(of: second)
        #expect(harness.exists("B2/b.bin"))
        #expect(budget.inUse(.copyEngine) == 0, "every reservation is returned")
        let text = texts { OperationStatusDetail.waitingForDescriptors.text }
        #expect(text.en == "Waiting…" && text.de == "Warten\u{00A0}…")
    }
}
