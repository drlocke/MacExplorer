import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerFileSystem

/// Collects change sets from a watcher stream in the background.
final class ChangeRecorder: Sendable {
    private let sets = Collector<DirectoryChangeSet>()
    private let task = Mutex<Task<Void, Never>?>(nil)

    init(_ stream: AsyncStream<DirectoryChangeSet>) {
        let sets = sets
        let task = Task.detached {
            for await set in stream { sets.append(set) }
        }
        self.task.withLock { $0 = task }
    }

    var all: [DirectoryChangeSet] { sets.values }
    var added: Set<String> { Set(all.flatMap(\.added).map(\.lastPathComponent)) }
    var removed: Set<String> { Set(all.flatMap(\.removed).map(\.lastPathComponent)) }
    var modified: Set<String> { Set(all.flatMap(\.modified).map(\.lastPathComponent)) }
    var requiredRescan: Bool { all.contains(where: \.requiresRescan) }

    func stop() { task.withLock { $0?.cancel() } }

    deinit { stop() }
}

/// DirectoryWatcher: VIEW-204 automatic refresh (FSEvents, vnode events, polling).
@Suite(.timeLimit(.minutes(3)))
struct DirectoryWatcherTests {
    /// Automatic rules watch a folder with or without its subfolders (RULE-002).
    @Test(arguments: [true, false]) func changeSignalsIncludeSubfoldersOnlyWhenAsked(_ includesSubfolders: Bool) async throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("inner")
        let signals = Collector<Bool>()
        let task = Task.detached {
            for await _ in DirectoryWatcher.changeSignals(in: directory.url, includesSubfolders: includesSubfolders) { signals.append(true) }
        }
        defer { task.cancel() }
        try await Task.sleep(for: .seconds(1))
        let before = signals.values.count
        try directory.createFile("inner/deep.txt", contents: "a")
        if includesSubfolders {
            try await eventually(timeout: .seconds(10)) { signals.values.count > before }
        }
        let middle = signals.values.count
        try directory.createFile("top.txt", contents: "a")
        try await eventually(timeout: .seconds(10)) { signals.values.count > middle }
    }

    @Test func createRenameDeleteAppearWithin300Milliseconds() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("existing.txt", contents: "a")
        try directory.createFile("rename-me.txt")
        try directory.createFile("delete-me.txt")
        let recorder = ChangeRecorder(DirectoryWatcher.watch(directory.url))
        defer { recorder.stop() }
        try await Task.sleep(for: .milliseconds(200))
        let start = ContinuousClock.now
        try directory.createFile("new.txt", contents: "n")
        try FileManager.default.moveItem(at: directory.url("rename-me.txt"), to: directory.url("renamed.txt"))
        try FileManager.default.removeItem(at: directory.url("delete-me.txt"))
        try await eventually(timeout: .seconds(3)) {
            recorder.added.isSuperset(of: ["new.txt", "renamed.txt"]) && recorder.removed.isSuperset(of: ["rename-me.txt", "delete-me.txt"])
        }
        let elapsed = ContinuousClock.now - start
        #expect(elapsed < .milliseconds(300) * TestFiles.timeFactor)
        // Modification of an existing file.
        try Data("changed".utf8).write(to: directory.url("existing.txt"))
        try await eventually(timeout: .seconds(3)) { recorder.modified.contains("existing.txt") || recorder.added.contains("existing.txt") }
    }

    @Test func onlyDirectChildrenAreReportedUnlessIncluded() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("Sub/Deep")
        try directory.createFolder("Expanded")
        let options = DirectoryWatcherOptions(includedSubfolders: [directory.url("Expanded").path])
        let recorder = ChangeRecorder(DirectoryWatcher.watch(directory.url, options: options))
        defer { recorder.stop() }
        try await Task.sleep(for: .milliseconds(200))
        try directory.createFile("Sub/Deep/ignored.txt")
        try directory.createFile("Expanded/included.txt")
        try directory.createFile("top.txt")
        try await eventually(timeout: .seconds(3)) { recorder.added.contains("top.txt") && recorder.added.contains("included.txt") }
        try await Task.sleep(for: .milliseconds(300))
        #expect(!recorder.added.contains("ignored.txt"))
    }

    @Test func burstsArriveCoalesced() async throws {
        let directory = try TemporaryDirectory()
        let recorder = ChangeRecorder(DirectoryWatcher.watch(directory.url))
        defer { recorder.stop() }
        try await Task.sleep(for: .milliseconds(200))
        TestFiles.createFiles(count: 500, in: directory.url)
        try await eventually(timeout: .seconds(5)) { recorder.added.count == 500 }
        // 500 files arrive in a few coalesced sets, not 500 single events.
        #expect(recorder.all.count < 100)
    }

    @Test func pathsBehindSymlinksMapBackToTheLogicalPath() async throws {
        let directory = try TemporaryDirectory()
        let real = try directory.createFolder("Real")
        let link = try directory.createSymlink("Link", to: real.path)
        let recorder = ChangeRecorder(DirectoryWatcher.watch(link))
        defer { recorder.stop() }
        try await Task.sleep(for: .milliseconds(200))
        try directory.createFile("Real/through-link.txt")
        try await eventually(timeout: .seconds(3)) { recorder.added.contains("through-link.txt") }
        let url = try #require(recorder.all.flatMap(\.added).first)
        #expect(url.path == link.path + "/through-link.txt")
    }

    @Test func removingTheWatchedFolderRequiresARescan() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Watched")
        let recorder = ChangeRecorder(DirectoryWatcher.watch(folder))
        defer { recorder.stop() }
        try await Task.sleep(for: .milliseconds(200))
        try FileManager.default.moveItem(at: folder, to: directory.url("Moved"))
        try await eventually(timeout: .seconds(3)) { recorder.requiredRescan }
    }

    @Test func vnodeWatcherDiffsRelistings() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("keep.txt", contents: "1")
        try directory.createFile("gone.txt")
        let recorder = ChangeRecorder(DirectoryWatcher.watch(directory.url, options: DirectoryWatcherOptions(mechanism: .vnodeEvents)))
        defer { recorder.stop() }
        try await Task.sleep(for: .milliseconds(300))
        try directory.createFile("added.txt")
        try FileManager.default.removeItem(at: directory.url("gone.txt"))
        try await eventually(timeout: .seconds(3)) { recorder.added.contains("added.txt") && recorder.removed.contains("gone.txt") }
        #expect(!recorder.added.contains("keep.txt"))
    }

    @Test func pollingWatcherPollsOnTheInjectedClock() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("a.txt")
        // 5 s polls at 100× speed: one poll every 50 ms.
        let options = DirectoryWatcherOptions(mechanism: .polling, pollInterval: .seconds(5))
        let shim = LatencyInjectingFileSystem()
        let recorder = ChangeRecorder(DirectoryWatcher.watch(directory.url, options: options, lister: shim,
                                                             clock: AcceleratedSleepingClock(factor: 100)))
        defer { recorder.stop() }
        try await eventually(timeout: .seconds(2)) { shim.count(.directory) >= 2 }
        try directory.createFile("b.txt")
        try await eventually(timeout: .seconds(3)) { recorder.added.contains("b.txt") }
        try FileManager.default.removeItem(at: directory.url("a.txt"))
        try await eventually(timeout: .seconds(3)) { recorder.removed.contains("a.txt") }
        recorder.stop()
        try await Task.sleep(for: .milliseconds(100))
        let afterStop = shim.count(.directory)
        try await Task.sleep(for: .milliseconds(300))
        #expect(shim.count(.directory) <= afterStop + 1)
    }

    @Test func automaticMechanismPerVolume() throws {
        #expect(DirectoryWatcher.resolvedMechanism(.automatic, path: NSTemporaryDirectory()) == .fileSystemEvents)
        #expect(DirectoryWatcher.resolvedMechanism(.polling, path: "/") == .polling)
    }

    @Test func snapshotDiffs() {
        let a = FileItem(url: URL(filePath: "/x/a"), kind: .file, size: 1)
        let b = FileItem(url: URL(filePath: "/x/b"), kind: .file, size: 1)
        var bChanged = b
        bChanged.size = 2
        let c = FileItem(url: URL(filePath: "/x/c"), kind: .file)
        let changes = DirectorySnapshot(items: [a, b]).changes(to: DirectorySnapshot(items: [bChanged, c]))
        #expect(changes.added.map(\.path) == ["/x/c"])
        #expect(changes.removed.map(\.path) == ["/x/a"])
        #expect(changes.modified.map(\.path) == ["/x/b"])
        #expect(DirectorySnapshot(items: [a]).changes(to: DirectorySnapshot(items: [a])).isEmpty)
    }

    @Test func changeAccumulatorCapsAndMerges() {
        var accumulator = ChangeAccumulator(capacity: 3)
        #expect(accumulator.isEmpty)
        accumulator.add(DirectoryChangeSet(added: [URL(filePath: "/a")]))
        accumulator.add(DirectoryChangeSet(modified: [URL(filePath: "/a"), URL(filePath: "/b")]))
        accumulator.add(DirectoryChangeSet(removed: [URL(filePath: "/b")]))
        #expect(accumulator.pendingCount == 2)
        let set = accumulator.take()
        #expect(set.added.map(\.path) == ["/a"])
        #expect(set.removed.map(\.path) == ["/b"])
        #expect(set.modified.isEmpty)
        #expect(accumulator.isEmpty)
        accumulator.add(DirectoryChangeSet(added: (0..<4).map { URL(filePath: "/f\($0)") }))
        #expect(accumulator.requiresRescan)
        #expect(accumulator.take() == DirectoryChangeSet(requiresRescan: true))
        accumulator.add(DirectoryChangeSet(requiresRescan: true))
        accumulator.add(DirectoryChangeSet(added: [URL(filePath: "/later")]))
        #expect(accumulator.take().requiresRescan)
        #expect(ChangeAccumulator().capacity == 2_000)
    }

    @Test func capOverflowOf3000NewFilesRequiresTheFullPath() async throws {
        // TABS-G13: 3 000 new files while warm overflow the 2 000-name cap.
        let directory = try TemporaryDirectory()
        let recorder = ChangeRecorder(DirectoryWatcher.watch(directory.url))
        defer { recorder.stop() }
        try await Task.sleep(for: .milliseconds(200))
        TestFiles.createFiles(count: 3_000, in: directory.url)
        try await eventually(timeout: .seconds(10)) { recorder.added.count == 3_000 || recorder.requiredRescan }
        var accumulator = ChangeAccumulator()
        for set in recorder.all { accumulator.add(set) }
        #expect(accumulator.take().requiresRescan)
        let relisted = try await DirectoryLister().items(in: directory.url)
        #expect(relisted.count == 3_000)
    }
}
