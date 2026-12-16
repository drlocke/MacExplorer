import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSearch

/// The Spotlight facts of Home's Recommended and Shared sections (PANE-048, PANE-049) with a
/// scripted query runner.
@Suite(.timeLimit(.minutes(3)))
struct HomeActivityQueriesTests {
    static let now = Date(timeIntervalSince1970: 1_790_000_000)

    func file(_ path: String, _ attributes: [String: SpotlightValue], tree: [String] = ["public.plain-text", "public.data", "public.item"]) -> SpotlightResult {
        var values = attributes
        values["kMDItemContentTypeTree"] = .strings(tree)
        return SpotlightResult(url: URL(fileURLWithPath: path), attributes: values)
    }

    @Test func frequentlyOpenedFilesNeedTheUseCountAndARecentUse() async throws {
        let since = Self.now.addingTimeInterval(-14 * 86_400)
        let runner = FakeSpotlightRunner(results: [
            file("/Users/alex/a.txt", ["kMDItemUseCount": .number(5), "kMDItemLastUsedDate": .date(Self.now)]),
            file("/Users/alex/b.txt", ["kMDItemUseCount": .number(2), "kMDItemLastUsedDate": .date(Self.now)]),
            file("/Users/alex/old.txt", ["kMDItemUseCount": .number(9), "kMDItemLastUsedDate": .date(since.addingTimeInterval(-1))]),
            file("/Applications/Tool.app", ["kMDItemUseCount": .number(50), "kMDItemLastUsedDate": .date(Self.now)], tree: ["com.apple.application", "public.folder"]),
        ])
        let items = await HomeActivityQueries(runner: runner).frequentlyOpenedFiles(since: since)
        #expect(items.map(\.url.lastPathComponent) == ["a.txt"])
        #expect(items.first?.useCount == 5 && items.first?.date == Self.now)
        let request = try #require(runner.requests.first)
        #expect(request.scopes == [.indexedLocalComputer])
        #expect(request.sortAttribute == "kMDItemLastUsedDate" && request.sortAscending == false && request.limit == 50)
        guard case .queryString(let query) = request.predicate else {
            Issue.record("predicate")
            return
        }
        #expect(query.contains("kMDItemUseCount >= 3"))
        #expect(query.contains("kMDItemLastUsedDate >= $time.iso(2026-09-07T14:13:20Z)"))
        #expect(NSPredicate(fromMetadataQueryString: query) != nil, "the query string parses")
    }

    @Test func recentDownloadsUseTheDownloadDateOrTheDateAdded() async throws {
        let downloads = URL(fileURLWithPath: "/Users/alex/Downloads", isDirectory: true)
        let since = Self.now.addingTimeInterval(-7 * 86_400)
        let runner = FakeSpotlightRunner(results: [
            file("/Users/alex/Downloads/older.zip", ["kMDItemDateAdded": .date(since.addingTimeInterval(3_600))]),
            file("/Users/alex/Downloads/new.pdf", ["kMDItemDownloadedDate": .date(Self.now), "kMDItemWhereFroms": .strings(["https://example.com/new.pdf"])]),
            file("/Users/alex/Downloads/ancient.pdf", ["kMDItemDateAdded": .date(since.addingTimeInterval(-3_600))]),
            file("/Users/alex/Downloads/Folder", ["kMDItemDateAdded": .date(Self.now)], tree: ["public.folder", "public.item"]),
        ])
        let items = await HomeActivityQueries(runner: runner).recentDownloads(in: downloads, since: since)
        #expect(items.map(\.url.lastPathComponent) == ["new.pdf", "older.zip"])
        #expect(items.first?.sources == ["https://example.com/new.pdf"])
        #expect(runner.requests.first?.scopes == [.folder(downloads)])
    }

    @Test func filesSharedWithYouCarryTheSender() async throws {
        let runner = FakeSpotlightRunner(results: [
            file("/Users/alex/Downloads/photo.jpg", ["kMDItemUserSharedReceivedDate": .date(Self.now), "kMDItemUserSharedReceivedSender": .string("Sam")]),
        ])
        let items = await HomeActivityQueries(runner: runner).sharedWithYou(since: Self.now.addingTimeInterval(-86_400))
        #expect(items.first?.sharedBy == "Sam" && items.first?.date == Self.now)
    }

    @Test func iCloudCandidatesAreTheNewestDocuments() async throws {
        let root = URL(fileURLWithPath: "/Users/alex/Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        let runner = FakeSpotlightRunner(results: (0..<5).map { index in
            file("\(root.path)/doc\(index).txt", ["kMDItemContentModificationDate": .date(Self.now.addingTimeInterval(Double(-index)))])
        })
        let items = await HomeActivityQueries(runner: runner).cloudDocuments(in: root, limit: 3)
        #expect(items.count == 3)
        #expect(runner.requests.first?.limit == 3 && runner.requests.first?.scopes == [.folder(root)])
    }

    @Test func failuresYieldNothing() async {
        let runner = FakeSpotlightRunner { _ in FakeSpotlightRunner.Script(error: ExplorerError(.unsupported)) }
        #expect(await HomeActivityQueries(runner: runner).frequentlyOpenedFiles(since: Self.now).isEmpty)
    }
}
