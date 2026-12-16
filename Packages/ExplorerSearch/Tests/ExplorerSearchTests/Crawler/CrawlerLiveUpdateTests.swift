import CoreServices
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerSearch

/// SRCH-028: crawled scopes update live with `search.liveResults` (FSEvents re-evaluation): a new
/// matching file appears within 2 s, changed files update, deleted, renamed and no longer
/// matching files disappear, new folders are walked; without live results the crawl ends after
/// gathering, so new files appear only after a refresh.
@Suite(.timeLimit(.minutes(3)))
struct CrawlerLiveUpdateTests {
    /// Collects the events of a running backend or engine stream.
    final class EventLog<Event: Sendable>: Sendable {
        private let events = Mutex<[Event]>([])
        private let ended = Mutex(false)

        func append(_ event: Event) { events.withLock { $0.append(event) } }
        func finish() { ended.withLock { $0 = true } }
        var snapshot: [Event] { events.withLock { $0 } }
        var hasEnded: Bool { ended.withLock { $0 } }
    }

    static func subPlan(_ root: URL, recursive: Bool = true, hidden: Bool = false) -> SearchSubPlan {
        SearchSubPlan(backend: .crawler, roots: [root], isRecursive: recursive, includesSystemFiles: false, includesHiddenItems: hidden, parallelism: 4)
    }

    /// Starts a live crawl and waits until it gathered.
    static func startLive(_ query: String, _ subPlan: SearchSubPlan, home: URL) async throws -> (EventLog<BackendEvent>, Task<Void, Never>) {
        let job = TestSupport.job(query, scope: .folder(subPlan.roots[0]), home: home, isLive: true)
        let stream = CrawlerBackend(watchLatency: 0.1).run(subPlan, job: job)
        let log = EventLog<BackendEvent>()
        let task = Task {
            do {
                for try await event in stream { log.append(event) }
            } catch {}
            log.finish()
        }
        try await eventually(timeout: .seconds(20), "the crawl gathers") { log.snapshot.contains { if case .gathered = $0 { true } else { false } } }
        // FSEvents assigns event IDs asynchronously; let the watch settle before changing files.
        try await Task.sleep(for: .milliseconds(300))
        return (log, task)
    }

    static func added(_ log: EventLog<BackendEvent>) -> [String] {
        log.snapshot.flatMap { event -> [String] in
            if case .hits(let hits) = event { return hits.map(\.item.name) }
            return []
        }
    }

    static func updated(_ log: EventLog<BackendEvent>) -> [String] {
        log.snapshot.flatMap { event -> [String] in
            if case .updated(let hits) = event { return hits.map(\.item.name) }
            return []
        }
    }

    static func removed(_ log: EventLog<BackendEvent>) -> [String] {
        log.snapshot.flatMap { event -> [String] in
            if case .removed(let ids) = event { return ids.map { URL(fileURLWithPath: $0.rawValue).lastPathComponent } }
            return []
        }
    }

    /// Waits up to `limit` for `condition` and returns the time it took.
    static func timeUntil(_ message: String, limit: Duration = .seconds(15), _ condition: () -> Bool) async throws -> Duration {
        let clock = ContinuousClock()
        let start = clock.now
        try await eventually(timeout: limit, message) { condition() }
        return clock.now - start
    }

    @Test func newMatchingFilesAppearWithinTwoSecondsAndOthersStayOut() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("report.txt", contents: "a")
        try directory.createFile("sub/notes.txt", contents: "b")
        let (log, task) = try await Self.startLive("report", Self.subPlan(directory.url), home: directory.url)
        defer { task.cancel() }
        #expect(Self.added(log) == ["report.txt"])

        try directory.createFile("sub/new report.txt", contents: "c")
        try directory.createFile("sub/unrelated.txt", contents: "d")
        let elapsed = try await Self.timeUntil("the new match arrives") { Self.added(log).contains("new report.txt") }
        #expect(elapsed < .seconds(2), "SRCH-028: a new file in a crawled scope appears within 2 s (took \(elapsed))")
        try await Task.sleep(for: .milliseconds(400))
        #expect(!Self.added(log).contains("unrelated.txt"))
        #expect(!log.hasEnded, "live crawls keep running after gathering")
    }

    @Test func changedFilesUpdateAndDeletedFilesDisappear() async throws {
        let directory = try TemporaryDirectory()
        let report = try directory.createFile("report.txt", contents: "a")
        try directory.createFile("other report.txt", contents: "b")
        let (log, task) = try await Self.startLive("report", Self.subPlan(directory.url), home: directory.url)
        defer { task.cancel() }
        #expect(Set(Self.added(log)) == ["report.txt", "other report.txt"])

        try Data(repeating: 0x61, count: 4_096).write(to: report)
        _ = try await Self.timeUntil("the change arrives") { Self.updated(log).contains("report.txt") }
        try FileManager.default.removeItem(at: report)
        let elapsed = try await Self.timeUntil("the deletion arrives") { Self.removed(log).contains("report.txt") }
        #expect(elapsed < .seconds(2))
        // A rename that no longer matches removes the row; one that matches again adds it.
        try FileManager.default.moveItem(at: directory.url("other report.txt"), to: directory.url("notes.txt"))
        _ = try await Self.timeUntil("the renamed file leaves") { Self.removed(log).contains("other report.txt") }
        try FileManager.default.moveItem(at: directory.url("notes.txt"), to: directory.url("final report.txt"))
        _ = try await Self.timeUntil("the renamed file returns") { Self.added(log).contains("final report.txt") }
    }

    @Test func newFoldersAreWalkedAndRemovedFoldersDropTheirResults() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("old/report 1.txt", contents: "a")
        try directory.createFile("old/deeper/report 2.txt", contents: "b")
        let (log, task) = try await Self.startLive("report", Self.subPlan(directory.url), home: directory.url)
        defer { task.cancel() }
        #expect(Set(Self.added(log)) == ["report 1.txt", "report 2.txt"])

        // A folder moved in from outside arrives with its contents.
        let outside = try TemporaryDirectory()
        try outside.createFile("incoming/a/report 3.txt", contents: "c")
        try FileManager.default.moveItem(at: outside.url("incoming"), to: directory.url("incoming"))
        _ = try await Self.timeUntil("the moved-in folder is walked") { Self.added(log).contains("report 3.txt") }
        // A deleted folder takes its results with it.
        try FileManager.default.removeItem(at: directory.url("old"))
        _ = try await Self.timeUntil("the deleted folder's results leave") {
            Set(Self.removed(log)).isSuperset(of: ["report 1.txt", "report 2.txt"])
        }
    }

    @Test func aRenamedRootDropsItsResultsAndBringsThemBackWhenItReturns() async throws {
        // OPS-G019: the live watch has no WatchRoot; the root's own rename arrives as an event on
        // the root path and walks the root again.
        let directory = try TemporaryDirectory()
        let root = try directory.createFolder("Scope")
        try directory.createFile("Scope/report 1.txt", contents: "a")
        try directory.createFile("Scope/sub/report 2.txt", contents: "b")
        let (log, task) = try await Self.startLive("report", Self.subPlan(root), home: directory.url)
        defer { task.cancel() }
        #expect(Set(Self.added(log)) == ["report 1.txt", "report 2.txt"])
        #expect(FileEventStreamTests.descriptorCount(inside: directory.url) == 0, "no descriptor on the watched path")

        #expect(rename(root.path, directory.url("Elsewhere").path) == 0)
        _ = try await Self.timeUntil("the renamed root's results leave") { Set(Self.removed(log)).isSuperset(of: ["report 1.txt", "report 2.txt"]) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(rename(directory.url("Elsewhere").path, root.path) == 0)
        _ = try await Self.timeUntil("the returned root's results come back") {
            Self.added(log).filter { $0 == "report 1.txt" }.count == 2 && Self.added(log).filter { $0 == "report 2.txt" }.count == 2
        }
        #expect(!log.hasEnded)
    }

    @Test func eventsOnARootPathWalkTheRootAgainOnlyForRenamesAndRemovals() throws {
        let directory = try TemporaryDirectory()
        let root = try directory.createFolder("Scope")
        let live = CrawlLiveState(roots: [root])
        let path = SearchPaths.path(of: root)
        live.enter(path)
        func event(_ flags: Int, _ eventPath: String = path) -> FileEventStream.Event {
            FileEventStream.Event(path: eventPath, flags: FSEventStreamEventFlags(flags), id: 1)
        }
        let renamed = CrawlerBackend.affectedFolders(of: [event(kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemIsDir)], live: live)
        #expect(renamed.rescan == [path] && renamed.relist.isEmpty)
        let removed = CrawlerBackend.affectedFolders(of: [event(kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagItemIsDir)], live: live)
        #expect(removed.rescan == [path] && removed.relist.isEmpty)
        // Attribute changes of the root only list it again.
        let changed = CrawlerBackend.affectedFolders(of: [event(kFSEventStreamEventFlagItemInodeMetaMod | kFSEventStreamEventFlagItemIsDir)], live: live)
        #expect(changed.rescan.isEmpty && changed.relist == [path])
        // A renamed child is not a root change.
        let child = CrawlerBackend.affectedFolders(of: [event(kFSEventStreamEventFlagItemRenamed, path + "/a.txt")], live: live)
        #expect(child.rescan.isEmpty && child.relist == [path])
    }

    @Test func liveUpdatesKeepTheTraversalRules() async throws {
        // Hidden folders are not entered while hidden items are off; direct-children scopes
        // ignore subfolders.
        let directory = try TemporaryDirectory()
        try directory.createFile(".git/x.txt", contents: "a")
        try directory.createFile("sub/x.txt", contents: "b")
        let (log, task) = try await Self.startLive("report", Self.subPlan(directory.url, recursive: false), home: directory.url)
        defer { task.cancel() }
        try directory.createFile(".git/report hidden.txt", contents: "c")
        try directory.createFile("sub/report deep.txt", contents: "d")
        try directory.createFile(".report dotfile.txt", contents: "e")
        try directory.createFile("report top.txt", contents: "f")
        _ = try await Self.timeUntil("the direct child arrives") { Self.added(log).contains("report top.txt") }
        try await Task.sleep(for: .milliseconds(500))
        #expect(Self.added(log) == ["report top.txt"])
    }

    @Test func withoutLiveResultsTheCrawlEndsAfterGathering() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("report.txt", contents: "a")
        let job = TestSupport.job("report", scope: .folder(directory.url), home: directory.url, isLive: false)
        var events: [BackendEvent] = []
        for try await event in CrawlerBackend().run(Self.subPlan(directory.url), job: job) { events.append(event) }
        // The stream ended by itself; a refresh (⌘R) runs a new crawl.
        #expect(events.contains { if case .gathered = $0 { true } else { false } })
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["report.txt"])
    }

    @Test func theEngineStreamsLiveCrawlChangesOnlyWithLiveResults() async throws {
        // SRCH-028 end to end through the engine: with `search.liveResults` a new match arrives as
        // `added` after `finished`; with the setting off the stream ends at `finished`.
        let directory = try TemporaryDirectory()
        try directory.createFile("report.txt", contents: "a")
        let engine = SearchEngine(dependencies: SearchEngine.Dependencies(
            volumes: StaticVolumeProvider([]), metadata: MetadataProvider(spotlight: FakeSpotlightAttributeReader([:])), homeDirectory: directory.url,
            backendOverrides: [.crawler: CrawlerBackend(watchLatency: 0.1)], batchInterval: .milliseconds(50)
        ))
        let request = SearchRequest(query: "report", scope: .folder(directory.url))

        var off = SearchSettings()
        off.liveResults = false
        var finishedOff = false
        for try await event in engine.search(request, settings: off) {
            if case .finished = event { finishedOff = true }
        }
        #expect(finishedOff, "without live results the stream ends after finished")

        let log = EventLog<SearchEvent>()
        let task = Task {
            do {
                for try await event in engine.search(request, settings: SearchSettings()) { log.append(event) }
            } catch {}
            log.finish()
        }
        defer { task.cancel() }
        try await eventually(timeout: .seconds(20), "the live search finishes gathering") {
            log.snapshot.contains { if case .finished = $0 { true } else { false } }
        }
        try await Task.sleep(for: .milliseconds(300))
        try directory.createFile("late report.txt", contents: "b")
        let elapsed = try await Self.timeUntil("the late match is added") {
            log.snapshot.contains { event in
                if case .added(let hits) = event { return hits.contains { $0.item.name == "late report.txt" } }
                return false
            }
        }
        #expect(elapsed < .seconds(2))
        #expect(!log.hasEnded)
    }
}
