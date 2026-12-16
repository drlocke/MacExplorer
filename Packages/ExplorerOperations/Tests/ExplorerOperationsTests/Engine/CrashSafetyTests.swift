import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Temp-then-rename publishing, loss-free replaces and their recovery after a kill at every step
/// (OPS-G005, OPS-G006, OPS-G007, OPS-G010). A simulated crash stops the worker at the injected
/// call without any cleanup, exactly like a killed process.
@Suite(.timeLimit(.minutes(3)))
struct CrashSafetyTests {
    /// Runs a job that crashes, then the relaunch recovery; returns the recovery report.
    static func crashAndRecover(_ harness: EngineHarness, _ job: any OperationJob) async throws -> RecoveryReport {
        do {
            _ = try await harness.run(job)
            Issue.record("the job was expected to crash")
        } catch let failure as OperationFailure {
            #expect(failure.error.domain == "de.macexplorer.SimulatedCrash")
        }
        return await OperationRecovery(services: harness.services).scan()
    }

    /// The names in a folder that look like engine temps or backups.
    static func leftovers(_ harness: EngineHarness, _ folder: String) -> [String] {
        harness.names(folder).filter { TemporaryNames.isTemporaryName($0) }
    }

    @Test func aKillDuringACopyLeavesNoFileUnderTheFinalName() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/big.bin", size: 1_000_000)
        try harness.folder("B")
        harness.hooks.crash(at: .write)
        do {
            _ = try await harness.copy(["A/big.bin"], to: "B")
        } catch is OperationFailure {}
        #expect(!harness.exists("B/big.bin"), "never a truncated file under the final name")
        let temps = Self.leftovers(harness, "B")
        #expect(temps.count == 1, "only the hidden journaled temp is there")
        let journal = try #require(harness.journalFiles.first.flatMap { harness.journals.read($0) })
        #expect(journal.entries(.begin).first?.tempName == temps.first)
        let report = await OperationRecovery(services: harness.services).scan()
        #expect(report.removedLeftovers == 1)
        #expect(harness.names("B").isEmpty)
        #expect(harness.journalFiles.isEmpty, "a crash before anything was committed needs no decision")
        #expect(report.interrupted.isEmpty)
    }

    @Test func cancelRemovesTheTemp() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.bigFile("A/big.bin", size: 1_000_000)
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.write) { _ in gate.arriveAndWait() }
        let id = await harness.submit(harness.copyJob(["A/big.bin"], to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        await harness.engine.cancel(id)
        gate.open()
        #expect(try await harness.outcome(of: id).wasCancelled)
        #expect(harness.names("B").isEmpty, "no temp and no final file after Cancel")
    }

    // MARK: Replace on APFS (swap method)

    @Test func replaceSwapsAndTrashesTheOriginal() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/x.txt", "new content")
        try harness.file("B/x.txt", "old")
        harness.interaction.resolveAll(.replace)
        harness.hooks.clearEvents()
        let outcome = try await harness.copy(["A/x.txt"], to: "B")
        #expect(harness.contents("B/x.txt") == "new content")
        #expect(harness.names("Trash") == ["x.txt"])
        #expect(harness.contents("Trash/x.txt") == "old")
        #expect(Self.leftovers(harness, "B").isEmpty)
        #expect(!harness.hooks.events(of: .renameSwap).isEmpty, "APFS swaps")
        let item = try #require(outcome.undo?.items.first)
        #expect(item.replacedOriginal?.path == harness.url("B/x.txt").path)
        #expect(item.replacedOriginalInTrash?.path == harness.url("Trash/x.txt").path)
        let record = try #require(harness.ledger.records.first)
        #expect(record.originalName == "x.txt", "the ledger knows where the replaced original came from")
    }

    @Test func aKillBeforeTheSwapKeepsTheOriginal() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/x.txt", "new content")
        try harness.file("B/x.txt", "old")
        harness.interaction.resolveAll(.replace)
        harness.hooks.crash(at: .renameSwap)
        _ = try await Self.crashAndRecover(harness, harness.copyJob(["A/x.txt"], to: "B"))
        #expect(harness.contents("B/x.txt") == "old")
        #expect(harness.names("B") == ["x.txt"], "no temp or backup remains")
        #expect(harness.journalFiles.isEmpty)
    }

    @Test func aKillAfterTheSwapKeepsTheNewFileAndTrashesTheOriginal() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/x.txt", "new content")
        try harness.file("B/x.txt", "old")
        harness.interaction.resolveAll(.replace)
        harness.hooks.crash(at: .trash)
        _ = try await Self.crashAndRecover(harness, harness.copyJob(["A/x.txt"], to: "B"))
        #expect(harness.contents("B/x.txt") == "new content")
        #expect(harness.names("B") == ["x.txt"], "no temp, backup or holder remains")
        #expect(harness.names("Trash") == ["x.txt"])
        #expect(harness.contents("Trash/x.txt") == "old", "the original is never lost")
        #expect(harness.journalFiles.isEmpty)
    }

    // MARK: Replace elsewhere (backup method, OPS-G006 placeholder publishing)

    @Test func replaceWithTheBackupMethod() async throws {
        let harness = try EngineHarness(adjust: { $0.supportsCloning = false; withoutAtomicRenames(&$0) })
        try harness.file("A/x.txt", "new content")
        try harness.file("B/x.txt", "old")
        harness.interaction.resolveAll(.replace)
        harness.hooks.clearEvents()
        _ = try await harness.copy(["A/x.txt"], to: "B")
        #expect(harness.contents("B/x.txt") == "new content")
        #expect(harness.contents("Trash/x.txt") == "old")
        #expect(harness.names("B") == ["x.txt"])
        #expect(harness.hooks.events(of: .renameSwap).isEmpty, "never RENAME_SWAP without the capability")
        #expect(harness.hooks.events(of: .renameExclusive).isEmpty)
    }

    @Test(arguments: [
        (IOCall.rename, ".bak", "old"),
        (IOCall.create, "x.txt", "old"),
        (IOCall.rename, "x.txt", "old"),
        (IOCall.trash, nil, "new content"),
    ] as [(IOCall, String?, String)])
    func aKillAtEveryStepOfTheBackupMethodLeavesOneCompleteVersion(call: IOCall, suffix: String?, expected: String) async throws {
        let harness = try EngineHarness(adjust: { $0.supportsCloning = false; withoutAtomicRenames(&$0) })
        try harness.file("A/x.txt", "new content")
        try harness.file("B/x.txt", "old")
        harness.interaction.resolveAll(.replace)
        harness.hooks.crash(at: call, matching: suffix)
        _ = try await Self.crashAndRecover(harness, harness.copyJob(["A/x.txt"], to: "B"))
        #expect(harness.contents("B/x.txt") == expected, "\(call.rawValue) \(suffix ?? "")")
        #expect(harness.names("B") == ["x.txt"], "no temp, backup, placeholder or holder remains")
        #expect(harness.journalFiles.isEmpty)
        if expected == "new content" { #expect(harness.contents("Trash/x.txt") == "old") }
    }

    @Test func placeholderPublishingNeverReplacesAConcurrentFile() async throws {
        let harness = try EngineHarness(adjust: { $0.supportsCloning = false; withoutAtomicRenames(&$0) })
        try harness.file("A/x.txt", "mine")
        try harness.folder("B")
        let other = harness.url("B/x.txt")
        // Another app creates the name right before the engine claims it.
        harness.hooks.before(.create, matching: "x.txt") { _ in FileManager.default.createFile(atPath: other.path, contents: Data("theirs".utf8)) }
        harness.interaction.resolveAll(.keepBoth)
        _ = try await harness.copy(["A/x.txt"], to: "B")
        #expect(harness.contents("B/x.txt") == "theirs", "the concurrent file is untouched")
        #expect(harness.contents("B/x (2).txt") == "mine")
        #expect(Self.leftovers(harness, "B").isEmpty)
    }

    @Test func aKillAfterClaimingTheNameRemovesThePlaceholder() async throws {
        let harness = try EngineHarness(adjust: { $0.supportsCloning = false; withoutAtomicRenames(&$0) })
        try harness.file("A/x.txt", "mine")
        try harness.folder("B")
        harness.hooks.crash(at: .rename, matching: "x.txt")
        _ = try await Self.crashAndRecover(harness, harness.copyJob(["A/x.txt"], to: "B"))
        #expect(harness.names("B").isEmpty, "the 0-byte placeholder and the temp are removed")
    }

    @Test func recoveryNeverDeletesByNamePatternAlone() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("B/.mx-ABCDEFGH-AAAAAB.tmp", "another Mac's temp")
        try harness.bigFile("A/big.bin", size: 100_000)
        harness.hooks.crash(at: .write)
        _ = try await Self.crashAndRecover(harness, harness.copyJob(["A/big.bin"], to: "B"))
        #expect(harness.names("B") == [".mx-ABCDEFGH-AAAAAB.tmp"], "the unknown temp stays; only the journaled one went")
    }

    @Test func aTempWhoseInodeChangedIsKept() throws {
        let harness = try EngineHarness()
        let temp = ".mx-AAAAAAAA-AAAAAB.tmp"
        try harness.file("B/\(temp)", "someone else's data")
        let journal = try harness.journals.create(JournalHeader(operationID: UUID(), kind: .copy, createdAt: Date(), destination: nil, sources: [], itemCount: 1))
        var begin = JournalEntry(.begin)
        begin.folder = harness.url("B").path
        begin.tempName = temp
        begin.devIno = FileIdentity(device: 1, inode: 1)
        journal.append(begin)
        let parsed = try #require(harness.journals.read(journal.url))
        let removed = OperationRecovery.removeLeftovers(of: parsed, posix: harness.services.posix, temporaryNames: harness.services.temporaryNames)
        #expect(removed == 0)
        #expect(harness.exists("B/\(temp)"))
    }

    @Test func aNonEmptyPlaceholderIsNeverRemoved() throws {
        let harness = try EngineHarness()
        try harness.file("B/x.txt", "real data")
        let journal = try harness.journals.create(JournalHeader(operationID: UUID(), kind: .copy, createdAt: Date(), destination: nil, sources: [], itemCount: 1))
        var placeholder = JournalEntry(.placeholder)
        placeholder.folder = harness.url("B").path
        placeholder.name = "x.txt"
        journal.append(placeholder)
        let parsed = try #require(harness.journals.read(journal.url))
        #expect(OperationRecovery.removeLeftovers(of: parsed, posix: harness.services.posix, temporaryNames: harness.services.temporaryNames) == 0)
        #expect(harness.contents("B/x.txt") == "real data")
    }

    @Test func folderReplacesAFileWithTheBackupMethod() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/X/inner.txt", "in")
        try harness.file("B/X", "a file named X")
        harness.interaction.onConflicts { conflicts in
            #expect(conflicts.map(\.kind) == [.typeMismatch])
            return ConflictAnswer(resolutions: conflicts.map { _ in .replace })
        }
        _ = try await harness.copy(["A/X"], to: "B")
        #expect(harness.contents("B/X/inner.txt") == "in")
        #expect(harness.contents("Trash/X") == "a file named X", "the replaced file went to the Trash (OPS-063)")
        #expect(Self.leftovers(harness, "B").isEmpty)
    }
}
