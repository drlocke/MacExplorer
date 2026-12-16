import CoreServices
import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerSearch

/// OPS-G019 in the search package: the FSEvents streams of the name index (one per indexed
/// location) and of live crawls (one per search) are created without `WatchRoot`, which would
/// open a descriptor on every component of each watched path outside the descriptor budget. A
/// watched root's own rename or removal still reaches the owners as an `ItemRenamed`/
/// `ItemRemoved` event on the root path.
@Suite(.timeLimit(.minutes(3)))
struct FileEventStreamTests {
    /// Collects the events a stream delivers.
    final class Recorder: Sendable {
        private let events = Mutex<[FileEventStream.Event]>([])

        var handler: @Sendable ([FileEventStream.Event]) -> Void {
            { [self] batch in events.withLock { $0 += batch } }
        }

        var snapshot: [FileEventStream.Event] { events.withLock { $0 } }

        func contains(_ path: String, where condition: (FileEventStream.Event) -> Bool = { _ in true }) -> Bool {
            snapshot.contains { $0.path == path && condition($0) }
        }
    }

    /// The number of descriptors this process has open on items inside `folder` (`F_GETPATH`),
    /// independent of descriptors that tests running in parallel open elsewhere.
    static func descriptorCount(inside folder: URL) -> Int {
        let root = NameIndex.resolvedPath(folder.path(percentEncoded: false))
        let prefix = root.hasSuffix("/") ? root : root + "/"
        let pid = getpid()
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return 0 }
        var buffer = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.stride + 64)
        let filled = buffer.withUnsafeMutableBytes { raw in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, Int32(raw.count))
        }
        guard filled > 0 else { return 0 }
        return buffer.prefix(Int(filled) / MemoryLayout<proc_fdinfo>.stride).filter { info in
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
            guard fcntl(info.proc_fd, F_GETPATH, &path) != -1 else { return false }
            let string = String(decoding: path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            return string.hasPrefix(prefix)
        }.count
    }

    static func makeStream(_ path: String, flags: FSEventStreamCreateFlags = FileEventStream.creationFlags, recorder: Recorder) throws -> (FileEventStream, DispatchQueue) {
        let queue = DispatchQueue(label: "de.macexplorer.search.tests.events")
        let stream = try #require(FileEventStream(
            paths: [path], sinceWhen: FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency: 0.05, flags: flags, queue: queue, handler: recorder.handler
        ))
        #expect(stream.start())
        return (stream, queue)
    }

    @Test func streamsAreCreatedWithoutWatchRoot() {
        let flags = FileEventStream.creationFlags
        #expect(flags & FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot) == 0)
        #expect(flags & FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents) != 0)
        #expect(flags & FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer) != 0)
    }

    /// The path of a folder as FSEvents reports it (`/private/var/…`).
    static func reportedPath(_ url: URL) -> String {
        NameIndex.resolvedPath(SearchPaths.path(of: url))
    }

    @Test func aStreamOpensNoDescriptorsOnItsPath() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("A/B/C/D/E")
        let path = Self.reportedPath(folder)
        let recorder = Recorder()
        let (stream, queue) = try Self.makeStream(path, recorder: recorder)
        defer { queue.sync { stream.stop() } }
        try await Task.sleep(for: .milliseconds(300))
        // With WatchRoot the FSEvents client library would hold A … A/B/C/D/E open.
        #expect(Self.descriptorCount(inside: directory.url) == 0)
        try directory.createFile("A/B/C/D/E/new.txt")
        try await eventually(timeout: .seconds(10)) { recorder.contains(path + "/new.txt") }
        #expect(Self.descriptorCount(inside: directory.url) == 0)
    }

    @Test func theMeasurementSeesTheDescriptorsOfAWatchRootStream() async throws {
        // The control of the test above: the same stream with WatchRoot holds descriptors on the
        // path's components (macOS 27: components + 3 per path, INSIGHTS.md), so a regression
        // to WatchRoot would be caught.
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("A/B/C")
        let recorder = Recorder()
        let flags = FileEventStream.creationFlags | FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot)
        let (stream, queue) = try Self.makeStream(folder.path(percentEncoded: false), flags: flags, recorder: recorder)
        try await eventually(timeout: .seconds(10)) { Self.descriptorCount(inside: directory.url) > 0 }
        queue.sync { stream.stop() }
        try await eventually(timeout: .seconds(10)) { Self.descriptorCount(inside: directory.url) == 0 }
    }

    @Test func theRootsOwnRenameAndRemovalArriveOnTheRootPath() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Watched")
        let path = Self.reportedPath(folder)
        let recorder = Recorder()
        let (stream, queue) = try Self.makeStream(path, recorder: recorder)
        defer { queue.sync { stream.stop() } }
        try await Task.sleep(for: .milliseconds(300))
        #expect(!recorder.contains(path, where: \.isRenamedOrRemoved))
        #expect(rename(path, directory.url("Renamed").path(percentEncoded: false)) == 0)
        try await eventually(timeout: .seconds(10)) { recorder.contains(path, where: \.isRenamedOrRemoved) }
        // A stream on the resolved path sees the folder come back while it is gone, and its
        // removal.
        #expect(rename(directory.url("Renamed").path(percentEncoded: false), path) == 0)
        try await eventually(timeout: .seconds(10)) { recorder.snapshot.filter { $0.path == path && $0.isRenamedOrRemoved }.count >= 2 }
        try FileManager.default.removeItem(at: folder)
        try await eventually(timeout: .seconds(10)) {
            recorder.contains(path) { $0.flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemRemoved) != 0 }
        }
    }

    @Test func aStreamOnAMissingResolvedPathSeesTheFolderArrive() async throws {
        // A location renamed away is watched again after its rebuild while it does not exist.
        let directory = try TemporaryDirectory()
        let path = NameIndex.resolvedPath(SearchPaths.path(of: directory.url("Later")))
        let recorder = Recorder()
        let (stream, queue) = try Self.makeStream(path, recorder: recorder)
        defer { queue.sync { stream.stop() } }
        try await Task.sleep(for: .milliseconds(300))
        let outside = try directory.createFolder("Outside")
        #expect(rename(outside.path(percentEncoded: false), path) == 0)
        try await eventually(timeout: .seconds(10)) { recorder.contains(path, where: \.isRenamedOrRemoved) }
    }

    @Test func eventFlags() {
        func event(_ flags: Int) -> FileEventStream.Event {
            FileEventStream.Event(path: "/x", flags: FSEventStreamEventFlags(flags), id: 1)
        }
        #expect(event(kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemIsDir).isRenamedOrRemoved)
        #expect(event(kFSEventStreamEventFlagItemRemoved).isRenamedOrRemoved)
        #expect(!event(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemInodeMetaMod).isRenamedOrRemoved)
        #expect(event(kFSEventStreamEventFlagMustScanSubDirs).mustRescan)
        #expect(event(kFSEventStreamEventFlagKernelDropped).mustRescan)
        #expect(!event(kFSEventStreamEventFlagItemRenamed).mustRescan)
        #expect(event(kFSEventStreamEventFlagHistoryDone).isHistoryDone)
    }

    @Test func missingLocationsResolveThroughTheirNearestExistingAncestor() throws {
        // A renamed or removed location keeps being watched; FSEvents reports resolved paths
        // (`/private/var/…`), so its unresolved spelling must still map onto them.
        let directory = try TemporaryDirectory()
        // TemporaryDirectory spells its URL `/var/folders/…` (`resolvingSymlinksInPath` drops
        // `/private`); `/var` is a symbolic link to `private/var`.
        let unresolved = SearchPaths.path(of: directory.url)
        try #require(unresolved.hasPrefix("/var/"))
        let resolvedRoot = "/private" + unresolved
        #expect(NameIndex.resolvedPath(unresolved) == resolvedRoot)
        #expect(NameIndex.resolvedPath(unresolved + "/Missing/Deeper") == resolvedRoot + "/Missing/Deeper")
        #expect(NameIndex.resolvedPath("/definitely/missing/path") == "/definitely/missing/path")
        #expect(NameIndex.resolvedPath("/") == "/")
    }
}
