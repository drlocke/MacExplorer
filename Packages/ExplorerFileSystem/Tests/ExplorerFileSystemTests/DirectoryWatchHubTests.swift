import AppKit
import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerFileSystem

/// Collects identity events.
final class IdentityRecorder: Sendable {
    private let events = Collector<DirectoryWatchHub.IdentityEvent>()
    private let task = Mutex<Task<Void, Never>?>(nil)

    init(_ watch: DirectoryWatchHub.IdentityWatch) {
        let events = events
        let task = Task.detached {
            for await event in watch.events { events.append(event) }
        }
        self.task.withLock { $0 = task }
    }

    var all: [DirectoryWatchHub.IdentityEvent] { events.values }

    deinit { task.withLock { $0?.cancel() } }
}

/// DirectoryWatchHub: identity watchers, deduplication, budget, content streams, unmounts
/// (TABS-G11, TAB-022, TABS-G13).
@Suite(.timeLimit(.minutes(3)))
struct DirectoryWatchHubTests {
    @Test func renamedFolderReportsItsNewPath() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Before")
        let hub = DirectoryWatchHub()
        let watch = await hub.watchIdentity(of: folder)
        let recorder = IdentityRecorder(watch)
        try FileManager.default.moveItem(at: folder, to: directory.url("After"))
        try await eventually(timeout: .seconds(2)) { !recorder.all.isEmpty }
        #expect(recorder.all.first == .renamed(URL(filePath: directory.url("After").path, directoryHint: .isDirectory)))
        await hub.release(watch)
    }

    @Test func deletedFolderReportsDeleted() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Doomed")
        let hub = DirectoryWatchHub()
        let watch = await hub.watchIdentity(of: folder)
        let recorder = IdentityRecorder(watch)
        try FileManager.default.removeItem(at: folder)
        try await eventually(timeout: .seconds(2)) { recorder.all.contains(.deleted) }
        await hub.release(watch)
    }

    @Test func movedToTrashFolderCountsAsDeleted() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Victim")
        try directory.createFolder(".Trashes/501")
        let hub = DirectoryWatchHub()
        let watch = await hub.watchIdentity(of: folder)
        let recorder = IdentityRecorder(watch)
        try FileManager.default.moveItem(at: folder, to: directory.url(".Trashes/501/Victim"))
        try await eventually(timeout: .seconds(2)) { recorder.all.contains(.deleted) }
    }

    @Test func fiftySubscribersShareOneWatcher() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Shared")
        let hub = DirectoryWatchHub()
        var watches: [DirectoryWatchHub.IdentityWatch] = []
        for _ in 0..<50 { watches.append(await hub.watchIdentity(of: folder)) }
        var diagnostics = await hub.diagnostics()
        #expect(diagnostics.identityWatcherCount == 1)
        #expect(diagnostics.identitySubscriptionCount == 50)
        let recorders = watches.map(IdentityRecorder.init)
        try FileManager.default.moveItem(at: folder, to: directory.url("Shared Renamed"))
        try await eventually(timeout: .seconds(2)) { recorders.allSatisfy { !$0.all.isEmpty } }
        for watch in watches.dropLast() { await hub.release(watch) }
        diagnostics = await hub.diagnostics()
        #expect(diagnostics.identityWatcherCount == 1)
        await hub.release(watches[watches.count - 1])
        diagnostics = await hub.diagnostics()
        #expect(diagnostics.identityWatcherCount == 0)
        #expect(diagnostics.identitySubscriptionCount == 0)
    }

    @Test func manyFoldersStayWithinTheDescriptorBudget() async throws {
        // TABS-G11: 500 tabs on 500 folders hold one descriptor per kqueue watcher (the budget),
        // not one per folder, so there is no EMFILE.
        let folderCount = 500
        let directory = try TemporaryDirectory()
        let budget = DescriptorBudget(limit: 2_048)
        let hub = DirectoryWatchHub(budget: budget)
        let baseline = DescriptorLimit.openDescriptorCount()
        var watches: [DirectoryWatchHub.IdentityWatch] = []
        for index in 0..<folderCount {
            let folder = try directory.createFolder("F\(index)")
            watches.append(await hub.watchIdentity(of: folder))
        }
        let diagnostics = await hub.diagnostics()
        let capacity = budget.sizes.capacity(of: .watchers)
        #expect(capacity == 128)
        #expect(diagnostics.identityWatcherCount == capacity)
        #expect(diagnostics.rootTrackedFolderCount == folderCount - capacity)
        #expect(budget.inUse(.watchers) == capacity)
        // Exact count of the descriptors on the watched folders (demoted watchers close theirs
        // asynchronously in the dispatch source's cancel handler). Other tests open and close
        // descriptors in parallel, so the process-wide count only proves the coarse bound below.
        try await eventually(timeout: .seconds(10)) { Self.descriptorCount(inside: directory.url) == capacity }
        #expect(Self.descriptorCount(inside: directory.url) == capacity)
        #expect(DescriptorLimit.openDescriptorCount() - baseline < folderCount, "far below one descriptor per folder")
        for watch in watches { await hub.release(watch) }
        #expect(budget.inUse(.watchers) == 0)
        #expect(await hub.diagnostics().identityWatcherCount == 0)
        try await eventually(timeout: .seconds(10)) { Self.descriptorCount(inside: directory.url) == 0 }
    }

    /// The number of descriptors this process has open on items inside `folder` (`F_GETPATH`),
    /// independent of descriptors that tests running in parallel open elsewhere.
    static func descriptorCount(inside folder: URL) -> Int {
        let root = (try? POSIX.realPath(folder.path)) ?? folder.path
        let prefix = root.hasSuffix("/") ? root : root + "/"
        return DescriptorLimit.openDescriptors().filter { POSIX.path(ofDescriptor: $0)?.hasPrefix(prefix) == true }.count
    }

    @Test func rootTrackedFoldersStillReportRenames() async throws {
        let directory = try TemporaryDirectory()
        let hub = DirectoryWatchHub(configuration: .init(identityWatcherLimit: 1, streamRecreationDelay: .milliseconds(20)))
        let first = try directory.createFolder("First")
        let second = try directory.createFolder("Second")
        let firstWatch = await hub.watchIdentity(of: first)
        let secondWatch = await hub.watchIdentity(of: second)
        // The first (least recently activated) folder moved to root tracking.
        var diagnostics = await hub.diagnostics()
        #expect(diagnostics.identityWatcherCount == 1)
        #expect(diagnostics.rootTrackedFolderCount == 1)
        await hub.settle()
        try await Task.sleep(for: .milliseconds(300))
        let recorder = IdentityRecorder(firstWatch)
        try FileManager.default.moveItem(at: first, to: directory.url("First Renamed"))
        try await eventually(timeout: .seconds(3)) { !recorder.all.isEmpty }
        #expect(recorder.all.first == .renamed(URL(filePath: directory.url("First Renamed").path, directoryHint: .isDirectory)))
        // Activating it again promotes it back to a kqueue watcher.
        await hub.activate(firstWatch)
        diagnostics = await hub.diagnostics()
        #expect(diagnostics.identityWatcherCount == 1)
        await hub.release(firstWatch)
        await hub.release(secondWatch)
    }

    @Test func coldReferencesRevalidateOnActivation() async throws {
        // TABS-G11: a folder shown only by a cold tab is renamed; activation shows the new name.
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Cold")
        let reference = FolderReference.capture(folder)
        let hub = DirectoryWatchHub()
        #expect(await hub.revalidate(reference) == nil)
        try FileManager.default.moveItem(at: folder, to: directory.url("Cold Renamed"))
        #expect(await hub.revalidate(reference) == .renamed(URL(filePath: directory.url("Cold Renamed").path, directoryHint: .isDirectory)))
        try FileManager.default.removeItem(at: directory.url("Cold Renamed"))
        #expect(await hub.revalidate(reference) == .deleted)
        #expect(FolderReference(path: "/nowhere/at/all", identity: nil, bookmark: nil).resolve() == .gone)
    }

    @Test func tmpPathsKeepTheirLogicalFormAfterRenames() throws {
        let logical = FolderReference.logicalPath(forReal: "/private/tmp/new", originalLogical: "/tmp/old", firmlinks: .current)
        #expect(logical == "/tmp/new")
        #expect(FolderReference.logicalPath(forReal: "/Users/x/new", originalLogical: "/Users/x/old", firmlinks: .current) == "/Users/x/new")
    }

    @Test func contentStreamsPerVolumeRouteByFolder() async throws {
        let directory = try TemporaryDirectory()
        let a = try directory.createFolder("A")
        let b = try directory.createFolder("B")
        let hub = DirectoryWatchHub(configuration: .init(streamRecreationDelay: .milliseconds(20)))
        let watchA = await hub.watchContents(of: a, tier: .foreground)
        let watchB = await hub.watchContents(of: b, tier: .warm)
        await hub.settle()
        try await Task.sleep(for: .milliseconds(100))
        let diagnostics = await hub.diagnostics()
        #expect(diagnostics.contentStreams.count == 1)
        #expect(diagnostics.contentStreams.values.first?.count == 2)
        #expect(diagnostics.contentSubscriptionCount == 2)
        let recorderA = ChangeRecorder(watchA.changes)
        let recorderB = ChangeRecorder(watchB.changes)
        try directory.createFile("A/in-a.txt")
        try directory.createFile("B/in-b.txt")
        try await eventually(timeout: .seconds(3)) { recorderA.added.contains("in-a.txt") && recorderB.added.contains("in-b.txt") }
        #expect(!recorderA.added.contains("in-b.txt"))
        #expect(!recorderB.added.contains("in-a.txt"))
        await hub.release(watchA)
        await hub.release(watchB)
        await hub.settle()
        #expect(await hub.diagnostics().contentStreams.isEmpty)
    }

    @Test func recreatingTheVolumeStreamLosesNoEvents() async throws {
        let directory = try TemporaryDirectory()
        let a = try directory.createFolder("A")
        let hub = DirectoryWatchHub(configuration: .init(streamRecreationDelay: .milliseconds(250)))
        let watchA = await hub.watchContents(of: a)
        await hub.settle()
        try await Task.sleep(for: .milliseconds(100))
        let recorder = ChangeRecorder(watchA.changes)
        let b = try directory.createFolder("B")
        let watchB = await hub.watchContents(of: b)
        // While the stream is being recreated, a change in A must still arrive.
        try directory.createFile("A/during-recreation.txt")
        await hub.settle()
        try await eventually(timeout: .seconds(3)) { recorder.added.contains("during-recreation.txt") }
        await hub.release(watchA)
        await hub.release(watchB)
    }

    @Test func changesBetweenTheListingAndTheWatchAreDelivered() async throws {
        // The model lists a folder first and watches it afterwards; a change in between must
        // not be lost (the listing's event anchor replays it).
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Listed")
        try directory.createFile("Listed/existing.txt")
        // FSEvents numbers events asynchronously; the change before the listing gets its ID first.
        try await Task.sleep(for: .milliseconds(300))
        var anchor: UInt64?
        for try await batch in DirectoryLister().list(folder) where anchor == nil { anchor = batch.eventAnchor }
        let since = try #require(anchor)
        #expect(since <= DirectoryWatchHub.currentEventID)
        try directory.createFile("Listed/late.txt")
        try await Task.sleep(for: .milliseconds(300))
        let hub = DirectoryWatchHub(configuration: .init(streamRecreationDelay: .milliseconds(20)))
        let watch = await hub.watchContents(of: folder, since: since)
        let recorder = ChangeRecorder(watch.changes)
        await hub.settle()
        try await eventually(timeout: .seconds(5)) { recorder.added.contains("late.txt") }
        #expect(!recorder.added.contains("existing.txt"), "only changes after the anchor")
        await hub.release(watch)
    }

    @Test func withoutAnAnchorOnlyLaterChangesArrive() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Plain")
        try directory.createFile("Plain/before.txt")
        try await Task.sleep(for: .milliseconds(300))
        let hub = DirectoryWatchHub(configuration: .init(streamRecreationDelay: .milliseconds(20)))
        let watch = await hub.watchContents(of: folder)
        let recorder = ChangeRecorder(watch.changes)
        await hub.settle()
        try await Task.sleep(for: .milliseconds(100))
        try directory.createFile("Plain/after.txt")
        try await eventually(timeout: .seconds(5)) { recorder.added.contains("after.txt") }
        #expect(!recorder.added.contains("before.txt"))
        await hub.release(watch)
    }

    @Test func replayedHistoryReachesEachSubscriberOnce() async throws {
        let directory = try TemporaryDirectory()
        let a = try directory.createFolder("A")
        let b = try directory.createFolder("B")
        let early = DirectoryWatchHub.currentEventID
        let hub = DirectoryWatchHub(configuration: .init(streamRecreationDelay: .milliseconds(20)))
        let watchA = await hub.watchContents(of: a)
        let recorderA = ChangeRecorder(watchA.changes)
        await hub.settle()
        try await Task.sleep(for: .milliseconds(100))
        try directory.createFile("A/one.txt")
        try await eventually(timeout: .seconds(5)) { recorderA.added.contains("one.txt") }
        // B subscribes with an anchor older than A's change: the recreated stream replays A's
        // history too, but A has seen it already.
        let watchB = await hub.watchContents(of: b, since: early)
        let recorderB = ChangeRecorder(watchB.changes)
        await hub.settle()
        try directory.createFile("A/two.txt")
        try directory.createFile("B/three.txt")
        try await eventually(timeout: .seconds(5)) { recorderA.added.contains("two.txt") && recorderB.added.contains("three.txt") }
        try await Task.sleep(for: .milliseconds(300))
        #expect(recorderA.all.filter { $0.added.contains { $0.lastPathComponent == "one.txt" } }.count == 1)
        #expect(!recorderB.added.contains("one.txt"))
        await hub.release(watchA)
        await hub.release(watchB)
    }

    @Test func unmountDropsWatchersAndNotifiesSubscribers() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("OnVolume")
        let hub = DirectoryWatchHub()
        let identity = await hub.watchIdentity(of: folder)
        let recorder = IdentityRecorder(identity)
        let facts = try VolumeClassifier.mountFacts(forPath: folder.path)
        // Simulate the notification for the folder's volume.
        await hub.volumeWillUnmount(URL(filePath: facts.mountPoint))
        if facts.mountPoint != "/" {
            try await eventually(timeout: .seconds(2)) { recorder.all.contains(.volumeUnmounted) }
            #expect(await hub.diagnostics().identityWatcherCount == 0)
        }
        await hub.release(identity)
    }

    static let canAttachImages = TestFiles.toolExists("/usr/bin/hdiutil")

    /// TABS-G11 rule 6 and TAB-022: twenty tabs on a disk image (three of them on one folder)
    /// never block its eject, and every subscriber learns that the volume went away.
    @Test(.enabled(if: DirectoryWatchHubTests.canAttachImages))
    func ejectingAnImageWithTwentyWatchedTabsSucceedsWithoutADissenter() async throws {
        guard let image = DiskImage.make(fileSystem: "APFS", sizeMB: 32, volumeName: "EJECTME") else { return }
        var folders: [URL] = []
        for index in 0..<18 {
            let folder = image.mountPoint.appendingPathComponent("Folder \(index)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            folders.append(folder)
        }
        let hub = DirectoryWatchHub()
        var identities: [DirectoryWatchHub.IdentityWatch] = []
        for folder in folders + [folders[0], folders[0]] { identities.append(await hub.watchIdentity(of: folder)) }
        let recorders = identities.map(IdentityRecorder.init)
        var contents: [DirectoryWatchHub.ContentWatch] = []
        for folder in folders.prefix(3) { contents.append(await hub.watchContents(of: folder)) }
        await hub.settle()
        #expect(await hub.diagnostics().identityWatcherCount == 18)
        #expect(image.detach())
        try await eventually(timeout: .seconds(5)) { recorders.allSatisfy { $0.all.contains(.volumeUnmounted) } }
        for watch in identities { await hub.release(watch) }
        for watch in contents { await hub.release(watch) }
        #expect(await hub.diagnostics().identityWatcherCount == 0)
    }

    @Test func workspaceNotificationsReachTheHub() async throws {
        let center = NotificationCenter()
        let hub = DirectoryWatchHub()
        let mounted = Collector<URL>()
        let observer = WorkspaceVolumeObserver(hub: hub, notificationCenter: center, didMount: { mounted.append($0) })
        center.post(name: NSWorkspace.didMountNotification, object: nil,
                    userInfo: [WorkspaceVolumeObserver.volumeURLKey: URL(filePath: "/Volumes/TEST")])
        #expect(mounted.values == [URL(filePath: "/Volumes/TEST")])
        _ = observer
    }
}
