import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerSearch

/// The engine: planning, concurrent backends, merging, batching, progress, live results and
/// cancellation (SRCH-020, SRCH-033, SRCH-099, NAV-G006).
@Suite(.timeLimit(.minutes(3)))
struct SearchEngineTests {
    /// A backend that emits scripted events with delays.
    struct ScriptedBackend: SearchBackend {
        var steps: [(Duration, BackendEvent)]
        var failure: ExplorerError?
        var staysOpen = false

        func run(_ subPlan: SearchSubPlan, job: SearchJob) -> AsyncThrowingStream<BackendEvent, any Error> {
            let steps = steps
            let failure = failure
            let staysOpen = staysOpen
            return AsyncThrowingStream { continuation in
                let task = Task {
                    for (delay, event) in steps {
                        if delay > .zero { try? await Task.sleep(for: delay) }
                        if Task.isCancelled { break }
                        continuation.yield(event)
                    }
                    if let failure {
                        continuation.finish(throwing: failure)
                        return
                    }
                    if staysOpen {
                        while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
                    }
                    continuation.finish()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }

    let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)

    func hit(_ path: String, source: SearchSource, rank: Int = 100, matchedIn: Set<AQSEvaluator.MatchedIn> = [.name]) -> SearchHit {
        SearchHit(item: FileItem(url: URL(fileURLWithPath: path), kind: .file), sources: [source], matchedIn: matchedIn, rank: rank)
    }

    /// An engine over fake volumes. The fixture folders live in the temporary folder, which the
    /// tests model as volumes of their own, so the never-indexed rule for temporary folders is
    /// off unless `neverIndexedPaths` asks for it.
    func engine(volumes: [SearchVolume] = [TestSupport.bootVolume(), TestSupport.volume("/Volumes/USB", name: "USB", status: .disabled)], overrides: [SearchSubPlan.Backend: any SearchBackend] = [:], enumerator: any DirectoryEnumerating = FileManagerDirectoryEnumerator(), spotlight: any SpotlightQuerying = FakeSpotlightRunner(), batchInterval: Duration = .milliseconds(50), neverIndexedPaths: [String] = []) -> SearchEngine {
        SearchEngine(dependencies: SearchEngine.Dependencies(
            directoryEnumerator: enumerator, spotlight: spotlight, volumes: StaticVolumeProvider(volumes),
            metadata: MetadataProvider(spotlight: FakeSpotlightAttributeReader([:])), homeDirectory: home, now: { TestSupport.now },
            calendar: TestSupport.utcCalendar, locale: Locale(identifier: "en_US"), language: { .english }, backendOverrides: overrides,
            batchInterval: batchInterval, neverIndexedPaths: neverIndexedPaths
        ))
    }

    func noLiveSettings() -> SearchSettings {
        var settings = SearchSettings()
        settings.liveResults = false
        return settings
    }

    @Test func crawledFolderSearchEndToEnd() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("report.txt")
        try directory.createFile("sub/annual report.pdf")
        try directory.createFile("other.txt")
        let engine = engine(volumes: [])
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "report", scope: .folder(directory.url)), settings: noLiveSettings()))
        #expect(TestSupport.names(run.hits) == ["annual report.pdf", "report.txt"])
        let summary = try #require(run.summary)
        #expect(summary.hitCount == 2)
        #expect(summary.sourcesUsed == [.crawler])
        guard case .planned(let plan)? = run.events.first else {
            Issue.record("first event is not the plan")
            return
        }
        #expect(plan.backends == [.crawler])
    }

    @Test func colonNamesAreFoundWithSlashAndColonTerms() async throws {
        // NAV-G006 on the crawler backend (the Spotlight predicate is covered by the compiler tests).
        let directory = try TemporaryDirectory()
        try directory.createFile("AC:DC.txt")
        for term in ["AC/DC", "AC:DC"] {
            let run = try await TestSupport.run(engine(volumes: []).search(SearchRequest(query: term, scope: .folder(directory.url)), settings: noLiveSettings()))
            #expect(run.hits.map(\.item.displayName) == ["AC/DC.txt"], "\(term)")
        }
    }

    @Test func hitsFoundByTwoBackendsAppearOnce() async throws {
        // SRCH-099
        let spotlight = ScriptedBackend(steps: [(.zero, .hits([hit("/Users/alex/Documents/a.txt", source: .spotlight, rank: 400, matchedIn: [.contents])])), (.zero, .gathered)])
        let crawler = ScriptedBackend(steps: [(.milliseconds(30), .hits([hit("/System/Volumes/Data/Users/alex/Documents/a.txt", source: .crawler, rank: 600)])), (.zero, .gathered)])
        let library = LibraryID(rawValue: "mixed")
        let engine = engine(overrides: [.spotlight: spotlight, .crawler: crawler])
        let locations = SearchEngine.Locations(libraryRoots: [library: [home.appending(path: "Documents"), URL(fileURLWithPath: "/Volumes/USB/Docs")]])
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "a", scope: .library(library)), settings: noLiveSettings(), locations: locations))
        #expect(run.hits.count == 1)
        let merged = try #require(run.hits.first)
        #expect(merged.sources == [.spotlight, .crawler])
        #expect(merged.matchedIn == [.contents, .name])
        #expect(merged.rank == 600)
        #expect(run.summary?.sourcesUsed == [.spotlight, .crawler])
        #expect(run.summary?.nonIndexedRoots.map(\.path) == ["/Volumes/USB/Docs"])
        #expect(LocalizationOverride.withLanguage("en") { run.summary?.sourceStatusText } == "Searched with Spotlight and by scanning folders")
    }

    @Test func firstBatchImmediatelyThenBatched() async throws {
        // SRCH-020
        var steps: [(Duration, BackendEvent)] = [(.zero, .hits([hit("/r/0.txt", source: .crawler)]))]
        for index in 1...20 { steps.append((.milliseconds(5), .hits([hit("/r/\(index).txt", source: .crawler)]))) }
        steps.append((.zero, .gathered))
        let engine = engine(volumes: [], overrides: [.crawler: ScriptedBackend(steps: steps)], batchInterval: .seconds(10))
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "x", scope: .folder(URL(fileURLWithPath: "/r"))), settings: noLiveSettings()))
        let batches = run.events.compactMap { event -> [SearchHit]? in
            if case .added(let hits) = event { return hits }
            return nil
        }
        #expect(batches.first?.count == 1)
        #expect(batches.count == 2)
        #expect(run.hits.count == 21)
    }

    @Test func batchesOf500ForceDelivery() async throws {
        let first = (0..<600).map { hit("/r/\($0).txt", source: .crawler) }
        let engine = engine(volumes: [], overrides: [.crawler: ScriptedBackend(steps: [(.zero, .hits([hit("/r/first.txt", source: .crawler)])), (.milliseconds(10), .hits(first)), (.milliseconds(200), .gathered)])], batchInterval: .seconds(10))
        var sizes: [Int] = []
        for try await event in engine.search(SearchRequest(query: "x", scope: .folder(URL(fileURLWithPath: "/r"))), settings: noLiveSettings()) {
            if case .added(let hits) = event { sizes.append(hits.count) }
            if case .finished = event { break }
        }
        #expect(sizes == [1, 600])
    }

    @Test func progressIsReportedWhileSearching() async throws {
        let steps: [(Duration, BackendEvent)] = [(.zero, .scanned(folders: 3, items: 40)), (.milliseconds(120), .scanned(folders: 2, items: 10)), (.milliseconds(120), .gathered)]
        let engine = engine(volumes: [TestSupport.volume("/Volumes/Share", name: "Share", status: .disabled, isLocal: false, volumeClass: .network)], overrides: [.crawler: ScriptedBackend(steps: steps)])
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "x", scope: .folder(URL(fileURLWithPath: "/Volumes/Share/a"))), settings: noLiveSettings()))
        let progress = run.events.compactMap { event -> SearchProgress? in
            if case .progress(let value) = event { return value }
            return nil
        }
        #expect(!progress.isEmpty)
        #expect(progress.last?.scannedFolders == 5 || progress.contains { $0.scannedFolders == 3 })
        #expect(progress.allSatisfy { $0.isSearchingNetwork })
        #expect(LocalizationOverride.withLanguage("en") { progress.first?.statusText } == "Searching network location…")
        #expect(run.summary?.searchedNetwork == true)
    }

    @Test func emptyPlansFinishAtOnce() async throws {
        let run = try await TestSupport.run(engine().search(SearchRequest(query: "x", scope: .libraries), settings: noLiveSettings()))
        #expect(run.hits.isEmpty)
        #expect(run.summary?.hitCount == 0)
    }

    @Test func skippedFoldersAndArchivesReachTheSummary() async throws {
        let steps: [(Duration, BackendEvent)] = [
            (.zero, .skippedFolder(SkippedFolder(url: URL(fileURLWithPath: "/r/Mail"), reason: .privacyDenied))),
            (.zero, .skippedArchive(SkippedArchive(url: URL(fileURLWithPath: "/r/a.zip"), reason: .encrypted))), (.zero, .gathered),
        ]
        let run = try await TestSupport.run(engine(volumes: [], overrides: [.crawler: ScriptedBackend(steps: steps)]).search(SearchRequest(query: "x", scope: .folder(URL(fileURLWithPath: "/r"))), settings: noLiveSettings()))
        let summary = try #require(run.summary)
        #expect(summary.skippedFolders.count == 1 && summary.needsFullDiskAccess)
        #expect(summary.skippedArchives.map(\.reason) == [.encrypted])
        #expect(LocalizationOverride.withLanguage("de") { summary.skippedFoldersMessage } == "Einige Ordner konnten nicht durchsucht werden.")
        #expect(LocalizationOverride.withLanguage("en") { summary.grantFullDiskAccessTitle } == "Grant Full Disk Access…")
    }

    @Test func liveResultsKeepStreamingAfterFinished() async throws {
        // SRCH-028
        let spotlight = ScriptedBackend(steps: [
            (.zero, .hits([hit("/Users/alex/a.txt", source: .spotlight)])), (.zero, .gathered),
            (.milliseconds(50), .hits([hit("/Users/alex/b.txt", source: .spotlight)])), (.milliseconds(50), .removed([ItemID(url: URL(fileURLWithPath: "/Users/alex/a.txt"))])),
        ], staysOpen: true)
        let engine = engine(overrides: [.spotlight: spotlight])
        var added: [String] = []
        var removed: [String] = []
        var finished = false
        let task = Task {
            for try await event in engine.search(SearchRequest(query: "x", scope: .folder(home)), settings: SearchSettings()) {
                switch event {
                case .added(let hits): added += hits.map(\.item.name)
                case .removed(let ids): removed += ids.map(\.rawValue)
                case .finished: finished = true
                default: break
                }
                if !removed.isEmpty { break }
            }
            return (added, removed, finished)
        }
        let result = try await task.value
        #expect(result.2)
        #expect(result.0 == ["a.txt", "b.txt"])
        #expect(result.1 == ["/Users/alex/a.txt"])
    }

    @Test func cancellationStopsBackendsPromptly() async throws {
        // SRCH-033: editing the query, closing the tab or navigating away cancels within 500 ms.
        var tree: [String: [FileItem]] = ["/big": (0..<300).map { FakeDirectoryEnumerator.folder("/big/d\($0)") }]
        for index in 0..<300 { tree["/big/d\(index)"] = [FakeDirectoryEnumerator.file("/big/d\(index)/report.txt")] }
        let enumerator = FakeDirectoryEnumerator(tree: tree, latency: .milliseconds(20))
        let engine = engine(volumes: [], enumerator: enumerator)
        let task = Task {
            var count = 0
            for try await event in engine.search(SearchRequest(query: "report", scope: .folder(URL(fileURLWithPath: "/big"))), settings: noLiveSettings()) {
                if case .added(let hits) = event { count += hits.count }
            }
            return count
        }
        try await Task.sleep(for: .milliseconds(150))
        let clock = ContinuousClock()
        let start = clock.now
        task.cancel()
        let count = try await task.value
        #expect(clock.now - start < .milliseconds(500))
        #expect(count < 300)
        // Teardown settles within the 500 ms budget; afterwards no directory is read any more.
        try await Task.sleep(for: .milliseconds(100))
        let calls = enumerator.callCount
        try await Task.sleep(for: .milliseconds(300))
        #expect(enumerator.callCount == calls)
        #expect(calls < 300)
    }

    @Test func failingSpotlightFallsBackToTheCrawler() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("report.txt")
        let failing = ScriptedBackend(steps: [], failure: ExplorerError(.unsupported))
        let volumes = [TestSupport.volume(directory.url.path, name: "Fixture", status: .enabled)]
        let engine = engine(volumes: volumes, overrides: [.spotlight: failing])
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "report", scope: .folder(directory.url)), settings: noLiveSettings()))
        #expect(run.hits.map(\.item.name) == ["report.txt"])
        #expect(run.summary?.sourcesUsed.contains(.crawler) == true)
    }

    @Test(arguments: [true, false])
    func aFolderSearchSpotlightCannotAnswerIsCrawled(ignoresScope: Bool) async throws {
        // `*.3mf` in Downloads without access for Spotlight, and with a silent metadata server.
        let directory = try TemporaryDirectory()
        try directory.createFile("part.3mf")
        try directory.createFile("other.txt")
        let elsewhere = FakeSpotlightRunner(results: [SpotlightResult(url: URL(fileURLWithPath: "/Users/alex/Elsewhere/foreign.3mf"))])
        let runner: any SpotlightQuerying = ignoresScope ? elsewhere : BoundedTestRunner(base: SilentSpotlightRunner(), stallTimeout: .milliseconds(200))
        let engine = engine(volumes: [TestSupport.volume(directory.url.path, name: "Fixture", status: .enabled)], spotlight: runner)
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "*.3mf", scope: .folder(directory.url)), settings: noLiveSettings()))
        #expect(run.hits.map(\.item.name) == ["part.3mf"])
        #expect(run.summary?.sourcesUsed.contains(.crawler) == true)
    }

    /// SRCH-099: nobody waits for a silent metadata server. Without a stall timeout at all, the
    /// crawl beside the query answers `*.pdf`, and names match at once for a content search.
    @Test func aSilentSpotlightDoesNotDelayAFolderSearch() async throws {
        let directory = try TemporaryDirectory()
        for index in 0..<300 { try directory.createFile("Folder \(index % 10)/file \(index).\(index % 3 == 0 ? "pdf" : "txt")") }
        let engine = engine(volumes: [TestSupport.volume(directory.url.path, name: "Fixture", status: .enabled)], spotlight: SilentSpotlightRunner())
        let start = ContinuousClock.now
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "*.pdf", scope: .folder(directory.url)), settings: noLiveSettings()))
        #expect(run.hits.count == 100)
        #expect(ContinuousClock.now - start < .seconds(5), "far below the stall timeout, also on a busy Mac")
        var names: [String] = []
        for try await event in engine.search(SearchRequest(query: "file", scope: .folder(directory.url)), settings: noLiveSettings()) {
            if case .added(let hits) = event { names += hits.map(\.item.name) }
            if names.count == 300 { break }
        }
        #expect(names.count == 300, "the names are listed while the contents are still awaited")
    }

    /// A crawl that could not read a folder is not complete, so the answer of Spotlight still counts.
    @Test func anIncompleteCrawlWaitsForSpotlight() async throws {
        let volume = TestSupport.volume("/Volumes/Data", name: "Data", status: .enabled)
        let folder = URL(fileURLWithPath: "/Volumes/Data/Docs", isDirectory: true)
        let locked = "/Volumes/Data/Docs/Locked"
        let enumerator = FakeDirectoryEnumerator(
            tree: ["/Volumes/Data/Docs": [FakeDirectoryEnumerator.folder(locked), FakeDirectoryEnumerator.file("/Volumes/Data/Docs/a.pdf")]],
            errors: [locked: ExplorerError(.accessDenied)]
        )
        let hit = SearchHit(item: FakeDirectoryEnumerator.file(locked + "/b.pdf"), sources: [.spotlight])
        let late = LateBackend(delay: .seconds(1), hits: [hit])
        let engine = engine(volumes: [volume], overrides: [.spotlight: late], enumerator: enumerator)
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "*.pdf", scope: .folder(folder)), settings: noLiveSettings()))
        #expect(Set(run.hits.map(\.item.name)) == ["a.pdf", "b.pdf"])
    }

    @Test func aFolderIsNotCrawledWhenSpotlightAnswersInTime() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("report.pdf")
        let enumerator = FakeDirectoryEnumerator(tree: [:])
        let answer = FakeSpotlightRunner(results: [SpotlightResult(url: directory.url.appendingPathComponent("report.pdf"))])
        let engine = engine(volumes: [TestSupport.volume(directory.url.path, name: "Fixture", status: .enabled)], enumerator: enumerator, spotlight: answer)
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "*.pdf", scope: .folder(directory.url)), settings: noLiveSettings()))
        #expect(run.hits.map(\.item.name) == ["report.pdf"])
        #expect(run.summary?.sourcesUsed == [.spotlight])
        #expect(enumerator.callCount == 0)
    }

    @Test func aTemporaryFolderOnAnIndexedVolumeIsCrawled() async throws {
        // SRCH-022: Spotlight never indexes the temporary folders; the default engine crawls them.
        let directory = try TemporaryDirectory()
        try directory.createFile("report.txt")
        let spotlight = SilentSpotlightRunner()
        let engine = engine(volumes: [TestSupport.volume(directory.url.path, name: "Fixture", status: .enabled)], spotlight: spotlight,
                            neverIndexedPaths: SearchPaths.temporaryRoots)
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "report", scope: .folder(directory.url)), settings: noLiveSettings()))
        #expect(run.hits.map(\.item.name) == ["report.txt"])
        #expect(run.summary?.sourcesUsed == [.crawler])
        #expect(spotlight.requests.isEmpty)
    }

    @Test func aSpotlightQueryThatNeverGathersStillSettlesTheSearch() async throws {
        // A stuck metadata server: the bounded runner reports gathering after its stall timeout.
        let silent = SilentSpotlightRunner()
        let bounded = BoundedTestRunner(base: silent, stallTimeout: .milliseconds(200))
        let engine = engine(spotlight: bounded)
        let start = ContinuousClock.now
        let run = try await TestSupport.run(engine.search(SearchRequest(query: "report", scope: .folder(home)), settings: noLiveSettings()))
        #expect(run.summary != nil, "the search settles")
        #expect(run.hits.isEmpty)
        #expect(ContinuousClock.now - start < .seconds(20))
        #expect(!silent.requests.isEmpty)
    }

    @Test func parseUsesTheInjectedClockAndLanguage() {
        let engine = engine()
        #expect(engine.parse("datemodified:today") == TestSupport.parse("datemodified:today"))
        #expect(engine.parse("größe:large") != TestSupport.parse("größe:large", language: .german))
    }

    @Test func planInspection() async {
        let plan = await engine().plan(SearchRequest(query: "report", scope: .thisMac), settings: SearchSettings())
        #expect(Set(plan.backends) == [.spotlight, .crawler])
    }

    @Test func matcherReevaluatesItems() {
        let matcher = engine().matcher(for: SearchRequest(query: "kind:picture", scope: .folder(home)), settings: SearchSettings())
        #expect(matcher.hit(for: FileItem(url: URL(fileURLWithPath: "/a/p.png"), kind: .file, contentType: .png), source: .crawler) != nil)
        #expect(matcher.hit(for: FileItem(url: URL(fileURLWithPath: "/a/p.txt"), kind: .file, contentType: .plainText), source: .crawler) == nil)
    }

    @Test func matchedInTextIsLocalized() {
        let hit = SearchHit(item: FileItem(url: URL(fileURLWithPath: "/a"), kind: .file), sources: [.spotlight], matchedIn: [.contents, .name])
        #expect(LocalizationOverride.withLanguage("en") { hit.matchedInText } == "Matched in: Name, Contents")
        #expect(LocalizationOverride.withLanguage("de") { hit.matchedInText } == "Übereinstimmung in: Name, Inhalt")
        #expect(SearchHit(item: hit.item, sources: [.crawler]).matchedInText == nil)
    }
}

/// The gathering bound of ``MetadataQueryRunner`` around another runner (a stuck fake).
struct BoundedTestRunner: SpotlightQuerying {
    let base: any SpotlightQuerying
    let stallTimeout: Duration

    func run(_ request: SpotlightQueryRequest, control: SpotlightQueryControl?) -> AsyncThrowingStream<SpotlightEvent, any Error> {
        SpotlightGatheringBound.bounded(base.run(request, control: control), request: request, control: control, stallTimeout: stallTimeout)
    }
}

/// A backend that reports its hits only after a while.
struct LateBackend: SearchBackend {
    let delay: Duration
    let hits: [SearchHit]

    func run(_ subPlan: SearchSubPlan, job: SearchJob) -> AsyncThrowingStream<BackendEvent, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                try? await Task.sleep(for: delay)
                continuation.yield(.hits(hits))
                continuation.yield(.gathered)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
