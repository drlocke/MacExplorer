import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerStores

/// Bookmark creation and resolution (PANE-006, OPS-019, TAB-070, VIEWS-G260).
struct BookmarkResolverTests {
    let resolver = SystemBookmarkResolver()

    @Test func bookmarksTrackRenamesAndMoves() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("Tracked")
        let bookmark = resolver.bookmark(for: folder)
        #expect(bookmark.hasBookmarkData)
        #expect(bookmark.path == folder.path)
        #expect(resolver.resolve(bookmark, homeDirectory: fixture.home).updatedBookmark == nil)
        let moved = try fixture.folder("Sub").appendingPathComponent("Tracked Renamed")
        try FileManager.default.moveItem(at: folder, to: moved)
        let resolution = resolver.resolve(bookmark, homeDirectory: fixture.home)
        #expect(resolution.status == .available)
        #expect(resolution.url.path == moved.path)
        #expect(resolution.isDirectory == true)
        #expect(resolution.updatedBookmark?.path == moved.path)
    }

    @Test func deletedTargetsAreMissing() throws {
        let fixture = try StoreFixture()
        let file = try fixture.file("gone.txt")
        let bookmark = resolver.bookmark(for: file)
        try FileManager.default.removeItem(at: file)
        let resolution = resolver.resolve(bookmark, homeDirectory: fixture.home)
        #expect(resolution.status == .missing)
        #expect(resolution.url.path == file.path)
    }

    @Test func pathOnlyReferencesResolveThroughThePathAndGainBookmarkData() throws {
        let fixture = try StoreFixture()
        let folder = try fixture.folder("ByPath")
        let resolution = resolver.resolve(.path(folder.path), homeDirectory: fixture.home)
        #expect(resolution.status == .available)
        #expect(resolution.updatedBookmark?.hasBookmarkData == true)
        #expect(resolver.bookmark(for: fixture.url("not-there")).hasBookmarkData == false)
    }

    /// DEV-067: below a folder that is only in the cloud `stat` fails with `EDEADLK`; the item
    /// counts as there, so its pin or restored tab does not vanish.
    @Test func itemsBelowACloudOnlyFolderAreNotMissing() throws {
        let hidden = SystemBookmarkResolver.presence(statError: EDEADLK, mode: 0)
        #expect(hidden.exists)
        #expect(hidden.isDirectory == nil)
        #expect(!SystemBookmarkResolver.presence(statError: ENOENT, mode: 0).exists)

        let fixture = try StoreFixture()
        let folder = try fixture.folder("Folder")
        let file = try fixture.file("file.txt")
        #expect(SystemBookmarkResolver.exists(folder) && SystemBookmarkResolver.isDirectory(folder))
        #expect(SystemBookmarkResolver.exists(file) && !SystemBookmarkResolver.isDirectory(file))
        let missing = fixture.url("not-there")
        #expect(!SystemBookmarkResolver.exists(missing) && !SystemBookmarkResolver.isDirectory(missing))
        let link = fixture.url("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        #expect(SystemBookmarkResolver.isDirectory(link), "links are followed")
    }

    @Test func homeRelativePathsExpandAgainstTheInjectedHome() throws {
        let fixture = try StoreFixture()
        let resolution = resolver.resolve(.path("~/Documents"), homeDirectory: fixture.home)
        #expect(resolution.status == .available)
        #expect(resolution.url.path == fixture.home.appendingPathComponent("Documents").path)
        // Home-relative defaults stay home-relative (no bookmark is written for them).
        #expect(resolution.updatedBookmark == nil)
        #expect(StoredBookmark.path("~").comparablePath(homeDirectory: fixture.home) == fixture.home.path)
    }

    @Test func pathsOnUnmountedVolumesAreReportedWithoutMounting() throws {
        let volume = "MacExplorerTestVolume-\(UUID().uuidString)"
        let resolution = resolver.resolve(.path("/Volumes/\(volume)/Share/Folder"), homeDirectory: URL(fileURLWithPath: "/"))
        #expect(resolution.status == .volumeUnavailable)
        #expect(resolution.volumeName == volume)
        #expect(!FileManager.default.fileExists(atPath: "/Volumes/\(volume)"))
        #expect(SystemBookmarkResolver.resolutionOptions.contains(.withoutMounting))
        #expect(SystemBookmarkResolver.resolutionOptions.contains(.withoutUI))
    }

    @Test func lastKnownNames() {
        #expect(StoredBookmark.path("/Users/alex/Documents").lastKnownName == "Documents")
        #expect(StoredBookmark.path("/").lastKnownName == "/")
    }
}

/// Change delivery to several subscribers (PANE-006: every window observes the same store).
@Suite(.timeLimit(.minutes(3)))
struct ChangeBroadcasterTests {
    @Test func everySubscriberGetsTheInitialAndTheNewestValue() async throws {
        let broadcaster = ChangeBroadcaster<Int>()
        let first = StreamRecorder(broadcaster.stream(initial: 0))
        let second = StreamRecorder(broadcaster.stream(initial: 0))
        try await eventually { first.elements == [0] && second.elements == [0] }
        broadcaster.yield(1)
        try await eventually { first.elements.last == 1 && second.elements.last == 1 }
        #expect(broadcaster.subscriberCount == 2)
    }

    @Test func eventStreamsKeepEveryValue() async throws {
        let broadcaster = ChangeBroadcaster<Int>(keepsAllValues: true)
        let stream = broadcaster.stream()
        for value in 1...5 { broadcaster.yield(value) }
        broadcaster.finish()
        var received: [Int] = []
        for await value in stream { received.append(value) }
        #expect(received == [1, 2, 3, 4, 5])
        #expect(broadcaster.subscriberCount == 0)
    }

    @Test func cancelledSubscriptionsAreRemoved() async throws {
        let broadcaster = ChangeBroadcaster<Int>()
        let recorder = StreamRecorder(broadcaster.stream(initial: 1))
        try await eventually { recorder.elements == [1] }
        recorder.cancel()
        try await eventually { broadcaster.subscriberCount == 0 }
    }
}

/// Coalesced writes of the settings document (Appendix B §B.5.1: 0.3 s).
@Suite(.timeLimit(.minutes(3)))
struct CoalescingWriterTests {
    /// A burst inside the interval costs one write with the newest action. The interval is long,
    /// so a preempted loop cannot split the burst; the write comes from the flush.
    @Test func burstsCostOneWriteAndTheNewestActionWins() async throws {
        let writer = CoalescingWriter(label: "test.coalescing", interval: .seconds(60))
        let performed = Mutex<[Int]>([])
        for value in 0..<10 { writer.schedule { performed.withLock { $0.append(value) } } }
        #expect(writer.hasPendingWrite)
        #expect(writer.writeCount == 0, "nothing is written before the interval ends")
        await writer.flush()
        #expect(performed.withLock { $0 } == [9])
        #expect(writer.writeCount == 1)
        #expect(!writer.hasPendingWrite)
    }

    /// A pending write performs itself once the interval has passed.
    @Test func aPendingWriteHappensAfterTheInterval() async throws {
        let writer = CoalescingWriter(label: "test.coalescing.interval", interval: .milliseconds(50))
        let performed = Mutex<[Int]>([])
        writer.schedule { performed.withLock { $0.append(1) } }
        try await eventually(timeout: .seconds(30)) { !performed.withLock { $0 }.isEmpty }
        #expect(performed.withLock { $0 } == [1])
        #expect(writer.writeCount == 1)
        #expect(!writer.hasPendingWrite)
    }

    @Test func flushAndCancel() async throws {
        let writer = CoalescingWriter(label: "test.coalescing.flush", interval: .seconds(60))
        let count = Mutex(0)
        writer.schedule { count.withLock { $0 += 1 } }
        writer.flushSynchronously()
        #expect(count.withLock { $0 } == 1)
        writer.schedule { count.withLock { $0 += 1 } }
        writer.cancel()
        await writer.flush()
        #expect(count.withLock { $0 } == 1)
        #expect(!writer.hasPendingWrite)
    }
}

/// Store roots and clocks.
struct StoreEnvironmentTests {
    @Test func productionDirectoryIsApplicationSupportMacExplorer() {
        let directory = StoreDirectory.applicationSupport()
        #expect(directory.url.lastPathComponent == "MacExplorer")
        #expect(directory.url.deletingLastPathComponent().lastPathComponent == "Application Support")
        #expect(directory.backupsURL.lastPathComponent == "Backups")
        #expect(StoreEnvironment.production.directory == directory)
    }

    @Test func fileNamesFollowThePlan() {
        #expect(StoreFileName.viewSettings == "view-settings.json")
        #expect(StoreFileName.session == "session.json")
        #expect(StoreFileName.keyBindings == "KeyBindings.json")
        #expect(StoreFileName.tags == "tags.json")
        #expect(StoreFileName.recentDestinations == "recent-destinations.json")
        #expect(StoreFileName.searchHistory == "search-history.json")
        #expect(StoreFileName.commandUsage == "command-usage.json")
        #expect(StoreFileName.libraries == "libraries.json")
        #expect(StoreFileName.networkLocations == "mappedDrives.json")
    }

    @Test func clocksAndIntervals() throws {
        let date = Date(timeIntervalSinceReferenceDate: 12345)
        #expect(StoreClock.fixed(date).now() == date)
        let fixture = try StoreFixture(coalescing: .milliseconds(5))
        #expect(fixture.environment.interval(.seconds(1)) == .milliseconds(5))
        let plain = StoreEnvironment(directory: fixture.directory)
        #expect(plain.interval(.seconds(1)) == .seconds(1))
    }
}

/// Performance of the largest store (VIEW-070: 10,000 folders; generous Debug factors).
struct StorePerformanceTests {
    @Test func tenThousandViewRecordsAreWrittenAndReadQuickly() async throws {
        let fixture = try StoreFixture(coalescing: .seconds(60))
        let store = ViewSettingsStore.openSynchronously(fixture.environment)
        let clock = ContinuousClock()
        let recordStart = clock.now
        for index in 0..<10_000 {
            let key = ViewSettingsResolver.FolderKey(volume: "VOLUME", fileID: UInt64(index), path: "/Volumes/Data/Folder\(index)")
            store.recordVisit(for: ViewSettingsResolver.Context(key: key, detectedTemplate: .documents), detectedTemplate: .documents, source: .detected)
        }
        let recordTime = clock.now - recordStart
        let writeStart = clock.now
        store.flushSynchronously()
        let writeTime = clock.now - writeStart
        let readStart = clock.now
        let reopened = ViewSettingsStore.openSynchronously(fixture.environment)
        let readTime = clock.now - readStart
        #expect(reopened.records.folderCount == 10_000)
        #expect(writeTime < .seconds(5), "write \(writeTime)")
        #expect(readTime < .seconds(5), "read \(readTime)")
        #expect(recordTime < .seconds(120), "record \(recordTime)")
    }
}
