import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

/// The operation journal (OPS-G009), temp names (OPS-G011) and the job control (OPS-044).
@Suite(.timeLimit(.minutes(3)))
struct OperationJournalTests {
    // MARK: Journal files

    @Test func aJournalIsJSONLinesWithAHeaderAndIsDeletedWhenTheJobCompletes() throws {
        let directory = try TemporaryDirectory()
        let store = OperationJournalStore(directory: directory.url("Operations"))
        let id = UUID()
        let header = JournalHeader(operationID: id, kind: .copy, createdAt: Date(timeIntervalSince1970: 1_000), destination: JournalLocation(path: "/d", volumeUUID: "V"),
                                   sources: [JournalLocation(path: "/s/a")], sourceName: "s", destinationName: "d", itemCount: 1)
        let journal = try store.create(header)
        var begin = JournalEntry(.begin)
        begin.folder = "/d"
        begin.tempName = ".mx-AAAAAAAA-AAAAAB.tmp"
        begin.devIno = FileIdentity(device: 1, inode: 2)
        journal.append(begin)
        var committed = JournalEntry(.committed)
        committed.folder = "/d"
        committed.name = "a"
        committed.size = 3
        journal.append(committed)
        journal.makeDurable()
        let text = try String(contentsOf: journal.url, encoding: .utf8)
        let lines = text.split(separator: "\n")
        #expect(lines.count == 3)
        #expect(lines.allSatisfy { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) != nil }, "every line is one JSON object")
        let parsed = try #require(store.journal(for: id))
        #expect(parsed.header == header)
        #expect(parsed.entries.map(\.type) == [.header, .begin, .committed])
        #expect(parsed.endStatus == nil, "an unfinished journal has no end record")
        #expect(store.journalURLs() == [journal.url])
        journal.finish(.completed)
        #expect(!FileManager.default.fileExists(atPath: journal.url.path), "a cleanly finished job leaves no journal")
    }

    @Test func interruptedAndCancelledJournalsStay() throws {
        let directory = try TemporaryDirectory()
        let store = OperationJournalStore(directory: directory.url("Operations"))
        for status in [JournalEndStatus.cancelled, .stopped, .failed] {
            let id = UUID()
            let journal = try store.create(JournalHeader(operationID: id, kind: .move, createdAt: Date(), destination: nil, sources: [], itemCount: 0))
            journal.finish(status)
            #expect(store.journal(for: id)?.endStatus == status)
        }
        let interrupted = UUID()
        _ = try store.create(JournalHeader(operationID: interrupted, kind: .copy, createdAt: Date(), destination: nil, sources: [], itemCount: 0))
        #expect(store.journal(for: interrupted)?.endStatus == nil)
        #expect(store.journalURLs().count == 4)
        store.remove(interrupted)
        #expect(store.journal(for: interrupted) == nil)
    }

    @Test func aTornLastLineIsIgnored() throws {
        let directory = try TemporaryDirectory()
        let store = OperationJournalStore(directory: directory.url("Operations"))
        let id = UUID()
        let journal = try store.create(JournalHeader(operationID: id, kind: .copy, createdAt: Date(), destination: nil, sources: [], itemCount: 2))
        var entry = JournalEntry(.skipped)
        entry.item = "/s/a"
        entry.reason = "notFound"
        journal.append(entry)
        let handle = try FileHandle(forWritingTo: journal.url)
        handle.seekToEndOfFile()
        handle.write(Data("{\"type\":\"committed\",\"fol".utf8))
        try handle.close()
        let parsed = try #require(store.journal(for: id))
        #expect(parsed.entries.map(\.type) == [.header, .skipped])
        #expect(parsed.entries(.skipped).first?.reason == "notFound")
    }

    @Test func aFileWithoutHeaderIsNotAJournal() throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Operations/garbage.journal", contents: "not json\n")
        let store = OperationJournalStore(directory: directory.url("Operations"))
        #expect(store.read(directory.url("Operations/garbage.journal")) == nil)
    }

    @Test func journalsLiveInTheApplicationSupportFolder() throws {
        let directory = try TemporaryDirectory()
        let store = OperationJournalStore(applicationSupportDirectory: directory.url)
        #expect(store.directory.lastPathComponent == "Operations")
        let id = UUID()
        #expect(store.journalURL(for: id).lastPathComponent == "\(id.uuidString).journal")
        #expect(OperationJournalStore.maximumAge == 30 * 24 * 3600)
    }

    @Test func everyMutatingJobWritesAJournalWhileItRuns() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.readSource, matching: "a.txt") { _ in gate.arriveAndWait() }
        let id = await harness.submit(harness.copyJob(["A/a.txt"], to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        let journal = try #require(harness.journals.journal(for: id))
        #expect(journal.header.kind == .copy)
        #expect(journal.header.sources.map(\.path) == [harness.url("A/a.txt").path])
        #expect(journal.header.destination?.path == harness.url("B").path)
        #expect(journal.header.destination?.volumeUUID != nil)
        #expect(journal.header.itemCount == 1)
        #expect(!journal.header.host.isEmpty)
        gate.open()
        _ = try await harness.outcome(of: id)
        #expect(harness.journals.journal(for: id) == nil, "a completed job's journal is deleted")
    }

    @Test func aCrashedCopyLeavesBeginAndCommitRecords() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.file("A/b.txt", "b")
        try harness.folder("B")
        harness.hooks.crash(at: .readSource, matching: "b.txt")
        let id = await harness.submit(harness.copyJob(["A/a.txt", "A/b.txt"], to: "B"))
        await #expect(throws: OperationFailure.self) { try await harness.outcome(of: id) }
        let journal = try #require(harness.journals.journal(for: id))
        #expect(journal.endStatus == nil)
        let committed = journal.entries(.committed)
        #expect(committed.map(\.name) == ["a.txt"])
        let record = try #require(committed.first)
        #expect(record.size == 1)
        #expect(record.sourceSize == 1)
        #expect(record.item == harness.url("A/a.txt").path)
        #expect(record.devIno?.inode == harness.inode("B/a.txt"))
        #expect(record.mtimeNs != nil && record.sourceMtimeNs != nil && record.sourceDevIno != nil)
        let begins = journal.entries(.begin)
        #expect(begins.count == 2)
        #expect(begins.allSatisfy { TemporaryNames.isTemporaryName($0.tempName ?? "") })
    }

    @Test func renameAndTrashJobsJournalTheirSteps() async throws {
        let harness = try EngineHarness()
        try harness.file("A/a.txt")
        try harness.file("A/b.txt")
        harness.hooks.crash(at: .renameExclusive, matching: "b-new.txt")
        let job = BatchRenameJob(renames: [(harness.url("A/a.txt"), "a-new.txt"), (harness.url("A/b.txt"), "b-new.txt")], services: harness.services)
        let id = await harness.submit(job)
        await #expect(throws: OperationFailure.self) { try await harness.outcome(of: id) }
        let journal = try #require(harness.journals.journalURLs().compactMap { harness.journals.read($0) }.first { $0.header.kind == .batchRename })
        #expect(journal.entries(.renameStaged).count == 2)
        #expect(journal.entries(.renamed).map(\.finalName) == ["a-new.txt"])
        _ = id
        let trashHarness = try EngineHarness()
        try trashHarness.file("A/x.txt")
        try trashHarness.file("A/y.txt")
        trashHarness.hooks.crash(at: .trash, matching: "y.txt")
        let trashID = await trashHarness.submit(MoveToTrashJob(items: [trashHarness.url("A/x.txt"), trashHarness.url("A/y.txt")], services: trashHarness.services))
        await #expect(throws: OperationFailure.self) { try await trashHarness.outcome(of: trashID) }
        let trashJournal = try #require(trashHarness.journals.journal(for: trashID))
        #expect(trashJournal.entries(.trashed).map(\.item) == [trashHarness.url("A/x.txt").path])
        #expect(trashJournal.entries(.trashed).first?.trashedPath?.hasPrefix(trashHarness.trashFolder.path) == true)
    }

    // MARK: Temp names (OPS-G011)

    @Test func tempNamesMatchThePatternAndAreUnique() {
        let names = TemporaryNames(operationID: UUID())
        let pattern = /^\.mx-[A-Z2-7]{8}-[A-Z2-7]{6}\.(tmp|bak)$/
        var seen = Set<String>()
        for index in 0..<1_000 {
            let name = names.next(backup: index % 10 == 0)
            #expect(name.wholeMatch(of: pattern) != nil, "\(name)")
            #expect(name.utf8.count == 23)
            #expect(seen.insert(name).inserted)
            #expect(TemporaryNames.isTemporaryName(name))
            #expect(TemporaryNames.operationPart(of: name) == names.operationPart)
        }
        #expect(names.next(backup: true).hasSuffix(".bak"))
    }

    @Test func differentOperationsHaveDifferentOperationParts() {
        let a = TemporaryNames(operationID: UUID())
        let b = TemporaryNames(operationID: UUID())
        #expect(a.operationPart != b.operationPart)
        #expect(a.next() != b.next())
    }

    @Test func foreignNamesAreRecognisedButOrdinaryNamesAreNot() {
        #expect(TemporaryNames.isTemporaryName(".mx-ABCDEFGH-234567.tmp"))
        #expect(!TemporaryNames.isTemporaryName(".mx-abcdefgh-234567.tmp"))
        #expect(!TemporaryNames.isTemporaryName(".mx-ABCDEFGH-234567.txt"))
        #expect(!TemporaryNames.isTemporaryName("mx-ABCDEFGH-234567.tmp"))
        #expect(!TemporaryNames.isTemporaryName(".mx-ABCDEFGH-2345678.tmp"))
        #expect(!TemporaryNames.isTemporaryName("report.tmp"))
        #expect(TemporaryNames.operationPart(of: "report.txt") == nil)
        let tooltip = texts { TemporaryNames.foreignTemporaryFileToolTip }
        #expect(tooltip.en == "Temporary file of a MacExplorer operation")
        #expect(tooltip.de == "Temporäre Datei eines MacExplorer-Vorgangs")
    }

    @Test func tempNamesAreValidOnWindowsFileSystems() {
        let name = TemporaryNames(operationID: UUID()).next()
        for fileSystem in ["msdos", "exfat", "ntfs", "smbfs"] {
            let rules = NameValidator.NameRules.forFileSystem(fileSystem, windowsRulesEverywhere: false, isCaseSensitive: false, maximumNameLength: 255)
            #expect(NameValidator.constraintViolations(name: name, fileSize: 1, isFolder: false, isSymbolicLink: false, rules: rules).isEmpty, "\(fileSystem)")
        }
    }

    @Test func theRegistryTracksActiveTemps() async throws {
        let harness = try EngineHarness(adjust: withoutClones)
        try harness.file("A/a.txt", "a")
        try harness.folder("B")
        let gate = BlockingGate()
        harness.hooks.before(.write, once: true) { _ in gate.arriveAndWait() }
        let id = await harness.submit(harness.copyJob(["A/a.txt"], to: "B"))
        try await eventually(timeout: .seconds(30)) { gate.hasArrived }
        let active = harness.services.temporaryNames.activeNames[harness.url("B").path] ?? []
        #expect(active.count == 1)
        let temp = try #require(active.first)
        #expect(harness.services.temporaryNames.isActive(temp, inFolder: harness.url("B").path))
        #expect(harness.names("B") == [temp], "only the hidden temp exists while the file is copied")
        #expect(harness.flags("B/\(temp)") & UInt32(UF_HIDDEN) != 0)
        gate.open()
        _ = try await harness.outcome(of: id)
        #expect(harness.services.temporaryNames.activeNames.isEmpty)
        #expect(harness.names("B") == ["a.txt"])
        #expect(harness.flags("B/a.txt") & UInt32(UF_HIDDEN) == 0, "the published copy is not hidden")
    }

    // MARK: Job control (OPS-044)

    @Test func controlPausesResumesAndCancels() async throws {
        let control = JobControl()
        #expect(!control.isPaused && !control.isCancelled)
        try await control.checkpoint()
        control.pause()
        #expect(control.isPaused)
        let resumed = Task { try await control.checkpoint() }
        try await Task.sleep(for: .milliseconds(50))
        control.resume()
        try await resumed.value
        control.pause()
        let cancelled = Task { () -> Bool in
            do {
                try await control.checkpoint()
                return false
            } catch {
                return error is CancellationError
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        control.cancel()
        #expect(await cancelled.value)
        #expect(control.isCancelled && !control.isPaused)
        control.pause()
        #expect(!control.isPaused, "a cancelled job cannot be paused")
        #expect(throws: CancellationError.self) { try control.waitWhilePausedBlocking() }
    }

    @Test func blockingWaitersWakeOnResumeAndCancel() async throws {
        let control = JobControl()
        control.pause()
        let queue = JobQueue(label: "test.control")
        let waiting = Task { try await queue.run { try control.waitWhilePausedBlocking() } }
        try await Task.sleep(for: .milliseconds(80))
        control.resume()
        try await waiting.value
        control.pause()
        let cancelled = Task { () -> Bool in
            do {
                try await queue.run { try control.waitWhilePausedBlocking() }
                return false
            } catch {
                return error is CancellationError
            }
        }
        try await Task.sleep(for: .milliseconds(80))
        control.cancel()
        #expect(await cancelled.value)
    }

    @Test func cancelHandlersRunOnce() {
        let control = JobControl()
        let counter = Counter()
        control.onCancel { counter.increment() }
        control.cancel()
        control.cancel()
        control.onCancel { counter.increment() }
        #expect(counter.value == 2, "one run for the registered handler, one immediate run after cancel")
    }

    @Test func blockingAwaitReturnsAndCancels() async throws {
        let queue = JobQueue(label: "test.await")
        let value = try await queue.run { try blockingAwait(isCancelled: { false }) { 42 } }
        #expect(value == 42)
        let cancelledAwait = await queue.run { () -> Bool in
            do {
                _ = try blockingAwait(isCancelled: { true }) {
                    try await Task.sleep(for: .seconds(10))
                    return 0
                }
                return false
            } catch {
                return error is CancellationError
            }
        }
        #expect(cancelledAwait)
        let slept = await queue.run { blockingSleep(.milliseconds(20), isCancelled: { false }) }
        #expect(slept)
        let interrupted = await queue.run { blockingSleep(.seconds(5), isCancelled: { true }) }
        #expect(!interrupted)
    }
}

/// A thread-safe counter.
final class Counter: Sendable {
    private let count = Mutex(0)
    var value: Int { count.withLock { $0 } }
    func increment() { count.withLock { $0 += 1 } }
}
