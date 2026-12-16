import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// FolderSizeCalculator: PANE-135 (Contains, live) and VIEW-029 (folder and package sizes).
@Suite(.timeLimit(.minutes(3)))
struct FolderSizeCalculatorTests {
    @Test func countsFilesFoldersAndBytes() async throws {
        let directory = try TemporaryDirectory()
        var expectedBytes: Int64 = 0
        for folder in 0..<50 {
            let url = try directory.createFolder("F\(folder)")
            for file in 0..<20 {
                let size = (folder * 20 + file) % 97 + 1
                try directory.createFile("F\(folder)/file\(file).bin", size: size)
                expectedBytes += Int64(size)
            }
            _ = url
        }
        let snapshot = try await FolderSizeCalculator().size(of: directory.url)
        #expect(snapshot.fileCount == 1_000)
        #expect(snapshot.folderCount == 50)
        #expect(snapshot.logicalSize == expectedBytes)
        #expect(snapshot.allocatedSize >= expectedBytes)
        #expect(snapshot.isComplete)
        #expect(!snapshot.hasUnreadableItems)
        #expect(LocalizationOverride.withLanguage("en") { snapshot.containsText } == "Contains: 1,000 Files, 50 Folders")
        #expect(LocalizationOverride.withLanguage("de") { snapshot.containsText } == "Enthält: 1.000 Dateien, 50 Ordner")
    }

    @Test func hardLinksCountOnceSymlinksAddNothingPackagesAreOneFile() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("data.bin", size: 1_000)
        #expect(link(directory.url("data.bin").path, directory.url("hard.bin").path) == 0)
        let large = try TemporaryDirectory()
        try large.createFile("huge.bin", size: 2_000_000)
        try directory.createSymlink("to-large", to: large.url.path)
        try directory.createFile("Tool.app/Contents/MacOS/tool", size: 500)
        try directory.createFile("Tool.app/Contents/Info.plist", size: 100)
        let snapshot = try await FolderSizeCalculator().size(of: directory.url)
        #expect(snapshot.fileCount == 3) // data.bin (once), the symlink, the app
        #expect(snapshot.folderCount == 0)
        #expect(snapshot.logicalSize == 1_600)
        let app = try await FolderSizeCalculator().size(of: directory.url("Tool.app"))
        #expect(app.logicalSize == 600)
        #expect(app.fileCount == 2)
        #expect(app.folderCount == 2)
        let foldersOnly = try await FolderSizeCalculator().size(of: directory.url, options: FolderSizeOptions(countsPackagesAsFiles: false))
        #expect(foldersOnly.folderCount == 3)
        #expect(foldersOnly.fileCount == 4)
    }

    @Test func unreadableSubfoldersAreSkippedAndReported() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("ok/a.bin", size: 10)
        try directory.createFile("closed/b.bin", size: 10)
        TestFiles.chmod(directory.url("closed"), 0o000)
        defer { TestFiles.chmod(directory.url("closed"), 0o755) }
        let snapshot = try await FolderSizeCalculator().size(of: directory.url)
        #expect(snapshot.isComplete)
        #expect(snapshot.hasUnreadableItems)
        #expect(snapshot.unreadableFolderCount == 1)
        #expect(snapshot.fileCount == 1)
        #expect(snapshot.folderCount == 2)
        #expect(snapshot.logicalSize == 10)
    }

    @Test func threeMebibyteFilesAndChangesAfterInvalidation() async throws {
        // VIEW-029: 3 × 1 MiB shows "3.00 MB"; adding a file updates it.
        let directory = try TemporaryDirectory()
        for index in 0..<3 { try directory.createFile("mb\(index).bin", size: 1_048_576) }
        let calculator = FolderSizeCalculator()
        let first = try await calculator.size(of: directory.url)
        #expect(first.logicalSize == 3 * 1_048_576)
        #expect(SizeFormatter(units: .binary, locale: Locale(identifier: "en_US")).string(fromByteCount: first.logicalSize).hasPrefix("3"))
        #expect(calculator.cachedSize(of: directory.url) == first)
        try directory.createFile("mb3.bin", size: 1_048_576)
        #expect(try await calculator.size(of: directory.url).logicalSize == first.logicalSize)
        calculator.invalidate(directory.url("mb3.bin"))
        #expect(calculator.cachedSize(of: directory.url) == nil)
        #expect(try await calculator.size(of: directory.url).logicalSize == 4 * 1_048_576)
    }

    @Test func invalidationDropsAncestorsAndDescendants() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("a/b/c.bin", size: 5)
        try directory.createFile("other/d.bin", size: 5)
        let calculator = FolderSizeCalculator()
        _ = try await calculator.size(of: directory.url)
        _ = try await calculator.size(of: directory.url("a"))
        _ = try await calculator.size(of: directory.url("a/b"))
        _ = try await calculator.size(of: directory.url("other"))
        calculator.invalidate(directory.url("a/b"))
        #expect(calculator.cachedSize(of: directory.url) == nil)
        #expect(calculator.cachedSize(of: directory.url("a")) == nil)
        #expect(calculator.cachedSize(of: directory.url("a/b")) == nil)
        #expect(calculator.cachedSize(of: directory.url("other")) != nil)
        calculator.invalidateAll()
        #expect(calculator.cachedSize(of: directory.url("other")) == nil)
    }

    @Test func liveSnapshotsIncreaseAndArriveAtMostTenTimesPerSecond() async throws {
        let directory = try TemporaryDirectory()
        for folder in 0..<300 {
            let url = try directory.createFolder("F\(folder)")
            TestFiles.createFiles(count: 30, in: url, size: 10)
        }
        let calculator = FolderSizeCalculator(reportInterval: .milliseconds(100))
        let start = ContinuousClock.now
        var snapshots: [FolderSizeSnapshot] = []
        for await snapshot in calculator.sizes(of: directory.url) { snapshots.append(snapshot) }
        let elapsed = ContinuousClock.now - start
        let final = try #require(snapshots.last)
        #expect(final.isComplete)
        #expect(final.fileCount == 9_000)
        let live = snapshots.dropLast()
        #expect(zip(live, live.dropFirst()).allSatisfy { $0.fileCount <= $1.fileCount })
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        #expect(Double(live.count) <= seconds * 10 + 1)
    }

    @Test func cancellingStopsTheWalk() async throws {
        let directory = try TemporaryDirectory()
        for folder in 0..<400 {
            let url = try directory.createFolder("F\(folder)")
            TestFiles.createFiles(count: 20, in: url)
        }
        let calculator = FolderSizeCalculator(reportInterval: .milliseconds(1))
        let stream = calculator.sizes(of: directory.url)
        for await _ in stream { break }
        try await eventually(timeout: .seconds(3)) { calculator.activeWalkCount == 0 }
        #expect(calculator.cachedSize(of: directory.url) == nil || calculator.cachedSize(of: directory.url)?.isComplete == true)
    }

    // MARK: TABS-G12 — paused walks continue with their progress

    /// 60 folders of 10 files (1 byte … 10 bytes) and hard links across folders; with
    /// `emptySubfolders`, every folder also holds that many empty subfolders, so a walk takes
    /// long enough for its consumer to stop it in the middle.
    static func makeTree(emptySubfolders: Int = 0) throws -> (TemporaryDirectory, files: Int, bytes: Int64) {
        let directory = try TemporaryDirectory()
        var bytes: Int64 = 0
        for folder in 0..<60 {
            for file in 0..<10 {
                try directory.createFile("F\(folder)/f\(file).bin", size: file + 1)
                bytes += Int64(file + 1)
            }
            let parent = directory.url("F\(folder)").path
            let created = (0..<emptySubfolders).filter { mkdir(parent + "/S\($0)", 0o755) == 0 }.count
            #expect(created == emptySubfolders)
        }
        // A hard link in another folder counts once, also when the walk pauses between the two.
        #expect(link(directory.url("F0/f9.bin").path, directory.url("F59/hard.bin").path) == 0)
        return (directory, 600, bytes)
    }

    @Test func aPausedWalkContinuesWithoutCountingAnythingTwice() throws {
        let (directory, files, bytes) = try Self.makeTree()
        let calculator = FolderSizeCalculator(reportInterval: .zero)
        let path = directory.url.path
        // Pause after the third folder.
        let first = CancellationFlag()
        var reports = 0
        let paused = calculator.walk(path: path, options: FolderSizeOptions(), resuming: nil, cancelled: first) { _ in
            reports += 1
            if reports == 3 { first.cancel() }
        }
        guard case .paused(let state) = paused else {
            Issue.record("the walk did not pause")
            return
        }
        #expect(state.snapshot.folderCount == 60, "the root's folders were found")
        #expect(state.snapshot.fileCount > 0 && state.snapshot.fileCount < files)
        #expect(!state.pending.isEmpty)
        // Continue: the progress only grows and the totals equal an uninterrupted walk.
        var progress: [FolderSizeSnapshot] = []
        let resumed = calculator.walk(path: path, options: FolderSizeOptions(), resuming: state, cancelled: CancellationFlag()) { progress.append($0) }
        let final = try #require(resumed.completedSnapshot)
        #expect(progress.allSatisfy { $0.fileCount >= state.snapshot.fileCount })
        #expect(final.isComplete)
        #expect(final.fileCount == files)
        #expect(final.folderCount == 60)
        #expect(final.logicalSize == bytes)
        let uninterrupted = try #require(calculator.walk(path: path, options: FolderSizeOptions(), cancelled: CancellationFlag()) { _ in })
        #expect(uninterrupted == final)
    }

    @Test func aFolderInterruptedInsideItsBulkReadIsReadAgainInFull() throws {
        let directory = try TemporaryDirectory()
        TestFiles.createFiles(count: 3_000, in: directory.url, size: 1)
        let calculator = FolderSizeCalculator(reportInterval: .zero)
        // Cancelled before the first bulk read: nothing of the folder is counted yet.
        let cancelled = CancellationFlag()
        cancelled.cancel()
        let fresh = calculator.walk(path: directory.url.path, options: FolderSizeOptions(), resuming: nil, cancelled: cancelled) { _ in }
        guard case .paused(let state) = fresh else {
            Issue.record("the walk did not pause")
            return
        }
        #expect(state.snapshot.fileCount == 0)
        #expect(state.pending.map(\.path) == [directory.url.path])
        let resumed = calculator.walk(path: directory.url.path, options: FolderSizeOptions(), resuming: state, cancelled: CancellationFlag()) { _ in }
        #expect(resumed.completedSnapshot?.fileCount == 3_000)
        #expect(resumed.completedSnapshot?.logicalSize == 3_000)
    }

    @Test func stoppingTheConsumerPausesAndTheNextMeasurementContinues() async throws {
        let (directory, files, bytes) = try Self.makeTree(emptySubfolders: 100)
        let calculator = FolderSizeCalculator(reportInterval: .zero)
        var seen: FolderSizeSnapshot?
        for await snapshot in calculator.sizes(of: directory.url) where snapshot.fileCount > 0 {
            seen = snapshot
            break
        }
        let stopped = try #require(seen)
        try await eventually(timeout: .seconds(10)) { calculator.activeWalkCount == 0 }
        let paused = try #require(calculator.pausedSize(of: directory.url), "the stopped walk was kept")
        #expect(paused.fileCount >= stopped.fileCount)
        #expect(!paused.isComplete)
        #expect(calculator.pausedWalkCount == 1)
        // The tab is shown again: the first snapshot is the paused progress, then the walk goes on.
        var snapshots: [FolderSizeSnapshot] = []
        for await snapshot in calculator.sizes(of: directory.url) { snapshots.append(snapshot) }
        #expect(snapshots.first == paused)
        #expect(zip(snapshots, snapshots.dropFirst()).allSatisfy { $0.fileCount <= $1.fileCount })
        let final = try #require(snapshots.last)
        #expect(final.isComplete)
        #expect(final.fileCount == files)
        #expect(final.folderCount == 60 + 60 * 100)
        #expect(final.logicalSize == bytes)
        #expect(calculator.pausedWalkCount == 0)
        #expect(calculator.cachedSize(of: directory.url) == final)
    }

    @Test func invalidationDropsPausedWalks() async throws {
        let (directory, _, _) = try Self.makeTree(emptySubfolders: 100)
        let calculator = FolderSizeCalculator(reportInterval: .zero)
        for await snapshot in calculator.sizes(of: directory.url) where snapshot.fileCount > 0 { break }
        try await eventually(timeout: .seconds(10)) { calculator.activeWalkCount == 0 }
        #expect(calculator.pausedWalkCount == 1)
        // A change inside the measured folder makes the paused progress worthless.
        calculator.invalidate(directory.url("F3/f1.bin"))
        #expect(calculator.pausedWalkCount == 0)
        for await snapshot in calculator.sizes(of: directory.url) where snapshot.fileCount > 0 { break }
        try await eventually(timeout: .seconds(10)) { calculator.activeWalkCount == 0 }
        calculator.discardPausedWalk(of: directory.url)
        #expect(calculator.pausedSize(of: directory.url) == nil)
        // Options are part of the key.
        #expect(calculator.pausedSize(of: directory.url, options: FolderSizeOptions(countsPackagesAsFiles: false)) == nil)
    }

    @Test func filesAndLinksAsRoots() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("single.bin", size: 42)
        let single = try await FolderSizeCalculator().size(of: file)
        #expect(single.fileCount == 1)
        #expect(single.logicalSize == 42)
        let link = try directory.createSymlink("link", to: "single.bin")
        let linked = try await FolderSizeCalculator().size(of: link)
        #expect(linked.fileCount == 1)
        #expect(linked.logicalSize == 0)
        await #expect(throws: ExplorerError.self) { try await FolderSizeCalculator().size(of: directory.url("missing")) }
    }

    @Test func walksRunOnTheSizesLaneWithTheDatalessPolicyOff() async throws {
        let scheduler = IOScheduler(labelPrefix: "test.sizes")
        #expect(try await scheduler.run(.sizes) { DatalessIOPolicy.currentThread } == .doNotMaterialize)
        #expect(try await scheduler.run(.sizes, policy: .materialize) { DatalessIOPolicy.currentThread } == .materialize)
        #expect(IOScheduler.Lane.sizes.qos == .utility)
    }
}
