import Dispatch
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerFileSystem

/// Automount maps (`auto_home` on `/System/Volumes/Data/home` behind `/home`): on Macs bound to
/// a directory service, `open()` of a map can block for good. Such calls run on queues of their
/// own, so they never stall the startup volume's listings, and map roots are never enumerated
/// just to probe or count them.
@Suite(.timeLimit(.minutes(3)))
struct AutomountIsolationTests {
    /// Blocks queues of a scheduler until released (stands in for an `open()` that hangs in
    /// `automountd`).
    final class Blocker: Sendable {
        private let semaphore = DispatchSemaphore(value: 0)
        private let started = Mutex(0)
        private let count: Int

        init(count: Int) {
            self.count = count
        }

        var startedCount: Int { started.withLock { $0 } }

        /// Occupies `count` work items of `lane` for `url` on `scheduler`.
        func block(_ scheduler: IOScheduler, lane: IOScheduler.Lane, for url: URL) {
            for _ in 0..<count {
                scheduler.perform(lane, for: url) { [self] in
                    started.withLock { $0 += 1 }
                    semaphore.wait()
                }
            }
        }

        func release() {
            for _ in 0..<count { semaphore.signal() }
        }
    }

    @Test func pathsInsideAMapGetTheMapsOwnKey() {
        let maps = AutomountMaps(mountPoints: ["/System/Volumes/Data/home", "/Network/Servers"])
        #expect(IOScheduler.volumeKey(for: "/home", automountMaps: maps) == "automount:/System/Volumes/Data/home")
        #expect(IOScheduler.volumeKey(for: "/home/alex/Documents/", automountMaps: maps) == "automount:/System/Volumes/Data/home")
        #expect(IOScheduler.volumeKey(for: "/System/Volumes/Data/home/alex", automountMaps: maps) == "automount:/System/Volumes/Data/home")
        #expect(IOScheduler.volumeKey(for: "/Network/Servers/files", automountMaps: maps) == "automount:/Network/Servers")
        // Everything else keeps its key; a name that only starts like a map is no map.
        #expect(IOScheduler.volumeKey(for: "/homework", automountMaps: maps) == "/")
        #expect(IOScheduler.volumeKey(for: "/Users/alex", automountMaps: maps) == "/")
        #expect(IOScheduler.volumeKey(for: "/System/Volumes/Data/Users", automountMaps: maps) == "/")
        #expect(IOScheduler.volumeKey(for: "/Volumes/USB/Photos", automountMaps: maps) == "/Volumes/USB")
        #expect(IOScheduler.volumeKey(for: "/home/alex", automountMaps: .none) == "/")
        // Map roots are known through both spellings.
        #expect(maps.isMapRoot("/home") && maps.isMapRoot("/home/") && maps.isMapRoot("/System/Volumes/Data/home"))
        #expect(!maps.isMapRoot("/home/alex") && !maps.isMapRoot("/"))
        #expect(maps.mountPoint(containing: "/home/alex") == "/System/Volumes/Data/home")
        #expect(maps.mountPoint(containing: "/Users") == nil)
    }

    @Test func theSystemMapsAreTheAutofsMountsOfTheMountTable() {
        let autofs = VolumeClassifier.mountedVolumes().filter { $0.fileSystemType == AutomountMaps.fileSystemType }.map(\.mountPoint)
        #expect(Set(AutomountMaps.system.mountPoints) == Set(autofs))
        for mountPoint in autofs {
            #expect(AutomountMaps.system.isMapRoot(mountPoint))
            #expect(IOScheduler.volumeKey(for: mountPoint + "/someone", automountMaps: .system) == "automount:" + mountPoint)
        }
        // The shared scheduler isolates the system's maps.
        for mountPoint in autofs {
            #expect(IOScheduler.shared.queue(.listing, for: URL(filePath: mountPoint)).label.hasSuffix(".automount"))
        }
    }

    @Test func aHangingListingInsideAMapLeavesTheStartupVolumeListingsFree() async throws {
        let directory = try TemporaryDirectory()
        let map = try directory.createFolder("map")
        try directory.createFile("Ordinary/a.txt")
        let scheduler = IOScheduler(labelPrefix: "test.automount", automountMaps: AutomountMaps(mountPoints: [map.path]))
        // More hanging calls inside the map than the startup volume's listing lane has queues.
        let blocker = Blocker(count: IOScheduler.Lane.listing.width(isNetworkVolume: false) * 2)
        blocker.block(scheduler, lane: .listing, for: map.appending(component: "alex", directoryHint: .isDirectory))
        defer { blocker.release() }
        // The map's own queues are narrow (network width): that many calls hang, the rest wait.
        let mapWidth = IOScheduler.Lane.listing.width(isNetworkVolume: true)
        try await eventually(timeout: .seconds(30), "the map's queues hang") { blocker.startedCount == mapWidth }
        // A listing elsewhere on the same volume is not held up.
        let items = try await DirectoryLister(scheduler: scheduler).items(in: directory.url("Ordinary"))
        #expect(items.map(\.name) == ["a.txt"])
        #expect(blocker.startedCount == mapWidth)
        #expect(scheduler.queue(.listing, for: map).label.hasSuffix(".automount"))
    }

    @Test func withoutTheMapTheSameHangStallsTheListingsOfTheVolume() async throws {
        // The control case: unrecognized, the hanging calls take every listing queue of "/".
        let directory = try TemporaryDirectory()
        let map = try directory.createFolder("map")
        try directory.createFile("Ordinary/a.txt")
        let scheduler = IOScheduler(labelPrefix: "test.automount.control", automountMaps: .none)
        let blocker = Blocker(count: IOScheduler.Lane.listing.width(isNetworkVolume: false))
        blocker.block(scheduler, lane: .listing, for: map)
        defer { blocker.release() }
        let width = IOScheduler.Lane.listing.width(isNetworkVolume: false)
        try await eventually(timeout: .seconds(30), "every queue hangs") { blocker.startedCount == width }
        let listed = Mutex(false)
        let listing = Task {
            let items = try await DirectoryLister(scheduler: scheduler).items(in: directory.url("Ordinary"))
            listed.withLock { $0 = true }
            return items.map(\.name)
        }
        try await Task.sleep(for: .milliseconds(500))
        #expect(!listed.withLock { $0 }, "the listing waits behind the hanging calls")
        blocker.release()
        #expect(try await listing.value == ["a.txt"])
    }

    @Test func mapRootsAreNeverEnumeratedToProbeOrCount() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("map/alex")
        try directory.createFile("map/notes.txt")
        let map = directory.url("map")
        let isolated = IOScheduler(labelPrefix: "test.automount.counter", automountMaps: AutomountMaps(mountPoints: [map.path]))
        let counter = FolderItemCounter(scheduler: isolated)
        // The map root has a subfolder, but it is not read: no chevron, no count ("—").
        #expect(try await !counter.hasSubfolders(map, visibility: .init(showsHiddenItems: true)))
        #expect(try await counter.itemCount(of: map) == nil)
        // Inside the map (mounted homes) counting works as usual, on the map's own queues.
        #expect(try await counter.itemCount(of: directory.url("map/alex"))?.count == 0)
        // Without the map the same folder is read.
        let plain = FolderItemCounter(scheduler: IOScheduler(labelPrefix: "test.automount.plain", automountMaps: .none))
        #expect(try await plain.hasSubfolders(map))
        #expect(try await plain.itemCount(of: map)?.count == 2)
    }
}
