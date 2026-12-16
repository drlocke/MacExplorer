import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerSearch

/// Streaming and throughput of large searches (SRCH-020, SRCH-033, SRCH-106).
///
/// Budgets are Release numbers on the reference machine, multiplied by
/// `MACEXPLORER_PERF_TOLERANCE` and by a generous Debug factor (tests run in parallel with the
/// whole suite).
@Suite(.timeLimit(.minutes(3)))
struct CrawlerPerformanceTests {
    #if DEBUG
    static let debugFactor = 8.0
    #else
    static let debugFactor = 1.0
    #endif

    static func budget(_ release: Duration) -> Duration {
        release * (debugFactor * PerformanceSignposts.tolerance())
    }

    let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)

    func engine(enumerator: any DirectoryEnumerating = FileManagerDirectoryEnumerator(), spotlight: any SpotlightQuerying = FakeSpotlightRunner(), volumes: [SearchVolume] = []) -> SearchEngine {
        SearchEngine(dependencies: SearchEngine.Dependencies(
            directoryEnumerator: enumerator, spotlight: spotlight, volumes: StaticVolumeProvider(volumes),
            metadata: MetadataProvider(spotlight: FakeSpotlightAttributeReader([:])), homeDirectory: home, now: { TestSupport.now },
            calendar: TestSupport.utcCalendar, locale: Locale(identifier: "en_US"), language: { .english }
        ))
    }

    func settings() -> SearchSettings {
        var settings = SearchSettings()
        settings.liveResults = false
        return settings
    }

    /// 100 folders with 1 000 files each; every tenth file name contains "report".
    static func largeTree() -> [String: [FileItem]] {
        var tree: [String: [FileItem]] = ["/big": (0..<100).map { FakeDirectoryEnumerator.folder("/big/folder \($0)") }]
        for folder in 0..<100 {
            tree["/big/folder \(folder)"] = (0..<1_000).map { index in
                FakeDirectoryEnumerator.file("/big/folder \(folder)/\(index % 10 == 0 ? "report" : "notes") \(folder)-\(index).txt")
            }
        }
        return tree
    }

    @Test func crawling100kFilesStreamsBeforeFinishingAndStaysInBudget() async throws {
        let engine = engine(enumerator: FakeDirectoryEnumerator(tree: Self.largeTree()))
        let clock = ContinuousClock()
        let start = clock.now
        var firstBatch: Duration?
        var finished: Duration?
        var hits = 0
        var batches = 0
        var progressCounts: [Int] = []
        for try await event in engine.search(SearchRequest(query: "report", scope: .folder(URL(fileURLWithPath: "/big", isDirectory: true))), settings: settings()) {
            switch event {
            case .added(let added):
                if firstBatch == nil { firstBatch = clock.now - start }
                hits += added.count
                batches += 1
            case .progress(let progress):
                progressCounts.append(progress.hitCount)
            case .finished:
                finished = clock.now - start
            default:
                break
            }
        }
        let first = try #require(firstBatch)
        let total = try #require(finished)
        #expect(hits == 10_000)
        #expect(first < total, "first rows before the search finishes")
        #expect(batches > 1)
        #expect(progressCounts == progressCounts.sorted(), "the count only grows")
        #expect(total < Self.budget(.seconds(3)), "\(total)")
    }

    @Test func realFoldersCrawlQuickly() async throws {
        // 5 000 generated files on disk through the FileManager enumerator.
        let directory = try TemporaryDirectory()
        for folder in 0..<50 {
            try FileManager.default.createDirectory(at: directory.url("d\(folder)"), withIntermediateDirectories: true)
            for index in 0..<100 {
                let name = index % 25 == 0 ? "match \(folder)-\(index).txt" : "file \(folder)-\(index).txt"
                FileManager.default.createFile(atPath: directory.url("d\(folder)/\(name)").path, contents: nil)
            }
        }
        let clock = ContinuousClock()
        let start = clock.now
        var hits = 0
        for try await event in engine().search(SearchRequest(query: "match", scope: .folder(directory.url)), settings: settings()) {
            if case .added(let added) = event { hits += added.count }
        }
        let elapsed = clock.now - start
        #expect(hits == 200)
        #expect(elapsed < Self.budget(.milliseconds(500)), "\(elapsed)")
    }

    @Test func theFirstIndexedBatchArrivesWithin100Milliseconds() async throws {
        let results = (0..<5_000).map { SpotlightResult(url: URL(fileURLWithPath: "/Users/alex/Documents/report \($0).txt"), attributes: ["kMDItemFSName": .string("report \($0).txt")]) }
        let engine = engine(spotlight: FakeSpotlightRunner(results: results), volumes: [TestSupport.bootVolume()])
        let clock = ContinuousClock()
        let start = clock.now
        var firstBatch: Duration?
        var hits = 0
        for try await event in engine.search(SearchRequest(query: "report", scope: .folder(home.appending(path: "Documents"))), settings: settings()) {
            if case .added(let added) = event {
                if firstBatch == nil { firstBatch = clock.now - start }
                hits += added.count
            }
        }
        #expect(hits == 5_000)
        let first = try #require(firstBatch)
        #expect(first < Self.budget(.milliseconds(100)), "\(first)")
    }
}
