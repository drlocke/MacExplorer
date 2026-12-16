import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSearch

/// The folder crawler against real fixture trees and instrumented fakes (SRCH-010, SRCH-016,
/// SRCH-031, SRCH-032, SRCH-033, SRCH-059, SRCH-066, SRCH-067, NAV-G006).
@Suite(.timeLimit(.minutes(3)))
struct CrawlerBackendTests {
    let crawler = CrawlerBackend(enumerator: FileManagerDirectoryEnumerator())

    func subPlan(_ root: URL, recursive: Bool = true, systemFiles: Bool = false, hidden: Bool = false, contents: Bool = false, archives: Bool = false, parallelism: Int = 8, volumeClass: VolumeClass = .localFast) -> SearchSubPlan {
        SearchSubPlan(
            backend: .crawler, roots: [root], isRecursive: recursive, volumeRoot: nil, volumeClass: volumeClass, matchesContentsForTerms: contents,
            includesSystemFiles: systemFiles, includesArchives: archives, includesHiddenItems: hidden, parallelism: parallelism
        )
    }

    func run(_ query: String, _ subPlan: SearchSubPlan, home: URL, settings: SearchSettings = SearchSettings(), archives: ArchiveSearchProvider? = nil, backend: CrawlerBackend? = nil) async throws -> [BackendEvent] {
        let job = TestSupport.job(query, scope: .folder(subPlan.roots[0]), settings: settings, home: home, archives: archives)
        return try await TestSupport.collect((backend ?? crawler).run(subPlan, job: job))
    }

    @Test func findsMatchesInNestedFoldersIncludingFolders() async throws {
        // SRCH-010: three levels deep, and a folder named "report".
        let directory = try TemporaryDirectory()
        try directory.createFile("report.txt")
        try directory.createFile("a/b/c/annual report.pdf")
        try directory.createFile("a/b/other.txt")
        try directory.createFolder("a/report")
        let events = try await run("report", subPlan(directory.url), home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["annual report.pdf", "report", "report.txt"])
        #expect(TestSupport.hits(in: events).allSatisfy { $0.sources == [.crawler] && $0.matchedIn.contains(.name) })
        #expect(events.contains { if case .gathered = $0 { return true } else { return false } })
    }

    @Test func packagesAreSingleItemsUnlessSystemFilesAreOn() async throws {
        // SRCH-010, SRCH-067
        let directory = try TemporaryDirectory()
        try directory.createFile("Tool.app/Contents/report.plist")
        try directory.createFile("Tool.app/Contents/Info.plist", contents: "<plist/>")
        let off = try await run("tool", subPlan(directory.url, systemFiles: false), home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: off)) == ["Tool.app"])
        #expect(TestSupport.hits(in: off).first?.item.kind == .package)
        let insideOff = try await run("report", subPlan(directory.url, systemFiles: false), home: directory.url)
        #expect(TestSupport.hits(in: insideOff).isEmpty)
        let on = try await run("report", subPlan(directory.url, systemFiles: true), home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: on)) == ["report.plist"])
    }

    @Test func systemFoldersOfTheVolumeAreSkippedWithoutSystemFiles() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Library/report.txt")
        try directory.createFile("Docs/report.txt")
        var plan = subPlan(directory.url, systemFiles: false)
        plan.volumeRoot = directory.url
        let off = try await run("report", plan, home: URL(fileURLWithPath: "/Users/nobody"))
        #expect(TestSupport.hits(in: off).map { $0.item.url.deletingLastPathComponent().lastPathComponent } == ["Docs"])
        plan.includesSystemFiles = true
        let on = try await run("report", plan, home: URL(fileURLWithPath: "/Users/nobody"))
        #expect(TestSupport.hits(in: on).count == 2)
    }

    @Test func hiddenItemsFollowTheSetting() async throws {
        // SRCH-031
        let directory = try TemporaryDirectory()
        try directory.createFile(".hidden-report.txt")
        try directory.createFile("flagged report.txt")
        try directory.setHidden("flagged report.txt")
        try directory.createFile(".git/report.txt")
        try directory.createFile("visible report.txt")
        let off = try await run("report", subPlan(directory.url, hidden: false), home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: off)) == ["visible report.txt"])
        let on = try await run("report", subPlan(directory.url, hidden: true), home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: on)) == [".hidden-report.txt", "flagged report.txt", "report.txt", "visible report.txt"])
    }

    @Test func ownerRestrictionsMatchTheCurrentUserInTheCrawlerPath() async throws {
        // SRCH-060: listings carry no owner; the crawler reads it for `owner:` (lstat).
        let directory = try TemporaryDirectory()
        try directory.createFile("a.txt")
        try directory.createFile("sub/b.pdf")
        let name = try #require(AccountNames.userName(forID: getuid()))
        for query in ["owner:\"\(name)\"", "owner:=\"\(name)\"", "besitzer:=\"\(name)\""] {
            let language: AQSKeywordTable.Language = query.hasPrefix("besitzer") ? .german : .english
            let job = SearchJob(
                request: SearchRequest(query: query, scope: .folder(directory.url)), query: TestSupport.parse(query, language: language), settings: SearchSettings(),
                plan: SearchPlan(), homeDirectory: directory.url, metadata: MetadataProvider(spotlight: FakeSpotlightAttributeReader([:])),
                contentMatcher: ContentMatcher(settings: SearchSettings()), phraseVerifier: ContentMatcher(settings: SearchSettings()), archives: nil, isLive: false
            )
            let events = try await TestSupport.collect(crawler.run(subPlan(directory.url), job: job))
            #expect(TestSupport.names(TestSupport.hits(in: events)) == ["a.txt", "b.pdf", "sub"], "\(query)")
            #expect(TestSupport.hits(in: events).allSatisfy { $0.item.extra[.owner] == .string(name) })
        }
        let other = try await run("owner:=nobody-account-\(UUID().uuidString.prefix(8))", subPlan(directory.url), home: directory.url)
        #expect(TestSupport.hits(in: other).isEmpty)
        let negated = try await run("-owner:=\"\(name)\"", subPlan(directory.url), home: directory.url)
        #expect(TestSupport.hits(in: negated).isEmpty)
        #expect(FileOwnerReader.owner(of: directory.url("a.txt")) == name)
        #expect(FileOwnerReader.owner(of: directory.url("missing.txt")) == nil)
    }

    @Test func crawlerWorkersRunWithMaterializationOff() async {
        // DEV-067: the crawler's evaluation queues, the fallback lister and the metadata readers
        // never download dataless files.
        #expect(await CrawlerBackend().pool.workerPolicy() == .doNotMaterialize)
        #expect(await FileManagerDirectoryEnumerator().workerPolicy() == .doNotMaterialize)
        #expect(await MetadataProvider(spotlight: FakeSpotlightAttributeReader([:])).pool.workerPolicy() == .doNotMaterialize)
        #expect(await BlockingWorkPool(label: "test", width: 1, policy: .materialize).workerPolicy() == .materialize)
    }

    @Test func metadataReadsObserveTheDatalessPolicyOff() async throws {
        // DEV-067: inside the metadata provider's read (the Spotlight reader runs on its queue).
        let directory = try TemporaryDirectory()
        let url = try directory.createFile("doc.txt", contents: "x")
        let reader = PolicyRecordingAttributeReader()
        let provider = MetadataProvider(spotlight: reader)
        _ = await provider.values(forFileAt: url, keys: [.title], allowsSpotlight: true)
        #expect(reader.policies == [.doNotMaterialize])
    }

    @Test func currentFolderOnlyReturnsDirectChildren() async throws {
        // SRCH-011
        let directory = try TemporaryDirectory()
        try directory.createFile("report.txt")
        try directory.createFile("sub/report 2.txt")
        let events = try await run("report", subPlan(directory.url, recursive: false), home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["report.txt"])
    }

    @Test func symlinkLoopsAndAliasesAreNotFollowed() async throws {
        // SRCH-033
        let directory = try TemporaryDirectory()
        try directory.createFile("a/report.txt")
        try directory.createSymlink("a/loop", to: directory.url("a").path)
        try directory.createSymlink("a/up", to: "..")
        try directory.createAlias("a/parent alias", to: directory.url)
        let events = try await run("report", subPlan(directory.url), home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["report.txt"])
        let all = try await run("", subPlan(directory.url), home: directory.url)
        let names = TestSupport.names(TestSupport.hits(in: all))
        #expect(names == ["a", "loop", "parent alias", "report.txt", "up"])
    }

    @Test func unreadableFoldersAreSkippedAndReported() async throws {
        // SRCH-032
        let directory = try TemporaryDirectory()
        try directory.createFile("open/report.txt")
        try directory.createFile("closed/report.txt")
        try directory.setPermissions("closed", 0o000)
        defer { try? directory.setPermissions("closed", 0o755) }
        let events = try await run("report", subPlan(directory.url), home: directory.url)
        #expect(TestSupport.hits(in: events).map { $0.item.url.deletingLastPathComponent().lastPathComponent } == ["open"])
        let skipped = events.compactMap { event -> SkippedFolder? in
            if case .skippedFolder(let folder) = event { return folder }
            return nil
        }
        #expect(skipped.count == 1)
        #expect(skipped.first?.url.lastPathComponent == "closed")
        #expect(skipped.first?.reason == .permissionDenied)
        #expect(!SearchSummary(skippedFolders: skipped).needsFullDiskAccess)
    }

    @Test func privacyDenialsNeedFullDiskAccess() async throws {
        let root = "/fake/root"
        let enumerator = FakeDirectoryEnumerator(
            tree: [root: [FakeDirectoryEnumerator.folder(root + "/Mail"), FakeDirectoryEnumerator.file(root + "/report.txt")]],
            errors: [root + "/Mail": ExplorerError.posix(EPERM, url: URL(fileURLWithPath: root + "/Mail"))]
        )
        let events = try await run("report", subPlan(URL(fileURLWithPath: root, isDirectory: true)), home: URL(fileURLWithPath: "/Users/nobody"), backend: CrawlerBackend(enumerator: enumerator))
        let skipped = events.compactMap { event -> SkippedFolder? in
            if case .skippedFolder(let folder) = event { return folder }
            return nil
        }
        #expect(skipped.map(\.reason) == [.privacyDenied])
        #expect(SearchSummary(skippedFolders: skipped).needsFullDiskAccess)
        #expect(CrawlerBackend.skipReason(for: ExplorerError(.timeout)) == .unreachable)
        #expect(CrawlerBackend.skipReason(for: ExplorerError(.notFound)) == .notFound)
        #expect(CrawlerBackend.skipReason(for: ExplorerError.posix(EACCES)) == .permissionDenied)
        #expect(CrawlerBackend.skipReason(for: ExplorerError(.corrupt)) == .readFailed)
    }

    @Test func excludedPathsAndNamesAreNeverEntered() async throws {
        // SRCH-033: `/Volumes`, `/dev`, `.Spotlight-V100`, `.fseventsd`, `.DocumentRevisions-V100` below `/`.
        var tree: [String: [FileItem]] = ["/": ["Volumes", "dev", ".Spotlight-V100", ".fseventsd", ".DocumentRevisions-V100", "Users"].map { FakeDirectoryEnumerator.folder("/" + $0) }]
        for name in ["Volumes", "dev", ".Spotlight-V100", ".fseventsd", ".DocumentRevisions-V100", "Users"] {
            tree["/" + name] = [FakeDirectoryEnumerator.file("/\(name)/report.txt")]
        }
        let enumerator = FakeDirectoryEnumerator(tree: tree)
        let events = try await run("report", subPlan(URL(fileURLWithPath: "/", isDirectory: true), hidden: true), home: URL(fileURLWithPath: "/Users/nobody"), backend: CrawlerBackend(enumerator: enumerator))
        #expect(TestSupport.hits(in: events).map(\.item.url.path) == ["/Users/report.txt"])
        #expect(Set(enumerator.listedPaths) == ["/", "/Users"])
        // A search of /Volumes itself keeps its root.
        let volumes = try await run("report", subPlan(URL(fileURLWithPath: "/Volumes", isDirectory: true)), home: URL(fileURLWithPath: "/Users/nobody"), backend: CrawlerBackend(enumerator: enumerator))
        #expect(TestSupport.hits(in: volumes).count == 1)
    }

    @Test func mountPointsAreNotCrossed() async throws {
        let enumerator = FakeDirectoryEnumerator(tree: [
            "/r": [FakeDirectoryEnumerator.folder("/r/mounted", flags: .mountPoint), FakeDirectoryEnumerator.folder("/r/plain")],
            "/r/mounted": [FakeDirectoryEnumerator.file("/r/mounted/report.txt")],
            "/r/plain": [FakeDirectoryEnumerator.file("/r/plain/report.txt")],
        ])
        let events = try await run("report", subPlan(URL(fileURLWithPath: "/r", isDirectory: true)), home: URL(fileURLWithPath: "/Users/nobody"), backend: CrawlerBackend(enumerator: enumerator))
        #expect(TestSupport.hits(in: events).map(\.item.url.path) == ["/r/plain/report.txt"])
    }

    @Test func networkCrawlsReadAtMostTwoDirectoriesAtOnce() async throws {
        // SRCH-016: parallelism 2 on network volumes (latency-injected fake file system).
        var tree: [String: [FileItem]] = ["/share": (0..<12).map { FakeDirectoryEnumerator.folder("/share/d\($0)") }]
        for index in 0..<12 {
            tree["/share/d\(index)"] = [FakeDirectoryEnumerator.folder("/share/d\(index)/deep")]
            tree["/share/d\(index)/deep"] = [FakeDirectoryEnumerator.file("/share/d\(index)/deep/report.txt")]
        }
        let enumerator = FakeDirectoryEnumerator(tree: tree, latency: .milliseconds(20))
        let events = try await run("report", subPlan(URL(fileURLWithPath: "/share", isDirectory: true), parallelism: 2, volumeClass: .network), home: URL(fileURLWithPath: "/Users/nobody"), backend: CrawlerBackend(enumerator: enumerator))
        #expect(TestSupport.hits(in: events).count == 12)
        #expect(enumerator.maximumConcurrency <= 2)
        #expect(enumerator.maximumConcurrency == 2)
    }

    @Test func cancellationStopsTheCrawlPromptly() async throws {
        // SRCH-033: no further batches after cancelling.
        var tree: [String: [FileItem]] = ["/big": (0..<200).map { FakeDirectoryEnumerator.folder("/big/d\($0)") }]
        for index in 0..<200 { tree["/big/d\(index)"] = [FakeDirectoryEnumerator.file("/big/d\(index)/report\(index).txt")] }
        let enumerator = FakeDirectoryEnumerator(tree: tree, latency: .milliseconds(30))
        let backend = CrawlerBackend(enumerator: enumerator)
        let job = TestSupport.job("report", home: URL(fileURLWithPath: "/Users/nobody"))
        let clock = ContinuousClock()
        let task = Task {
            var count = 0
            for try await event in backend.run(subPlan(URL(fileURLWithPath: "/big", isDirectory: true), parallelism: 2), job: job) {
                if case .hits(let hits) = event { count += hits.count }
            }
            return count
        }
        try await Task.sleep(for: .milliseconds(150))
        let cancelled = clock.now
        task.cancel()
        let found = try await task.value
        #expect(clock.now - cancelled < .milliseconds(500))
        #expect(found < 200)
        let callsAfterCancel = enumerator.callCount
        try await Task.sleep(for: .milliseconds(200))
        #expect(enumerator.callCount == callsAfterCancel)
    }

    @Test func colonNamesMatchSlashAndColonTerms() async throws {
        // NAV-G006
        let directory = try TemporaryDirectory()
        try directory.createFile("AC:DC.txt")
        for term in ["AC/DC", "AC:DC"] {
            let events = try await run(term, subPlan(directory.url), home: directory.url)
            let hits = TestSupport.hits(in: events)
            #expect(hits.map(\.item.displayName) == ["AC/DC.txt"], "\(term)")
        }
        let evaluator = AQSEvaluator(query: TestSupport.parse("AC:DC"))
        let ranges = evaluator.nameHighlightRanges(in: "AC/DC.txt")
        #expect(ranges.first.map { "AC/DC.txt".distance(from: "AC/DC.txt".startIndex, to: $0.lowerBound) } == 0)
        #expect(ranges.first.map { "AC/DC.txt".distance(from: $0.lowerBound, to: $0.upperBound) } == 5)
    }

    @Test func contentsAreSearchedOnlyWithFileContentsOrContentRestrictions() async throws {
        // SRCH-059, SRCH-066
        let directory = try TemporaryDirectory()
        try directory.createFile("notes.txt", contents: "The invoice is attached.")
        try directory.createFile("other.txt", contents: "Nothing here.")
        let off = try await run("invoice", subPlan(directory.url, contents: false), home: directory.url)
        #expect(TestSupport.hits(in: off).isEmpty)
        let forced = try await run("contents:invoice", subPlan(directory.url, contents: false), home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: forced)) == ["notes.txt"])
        #expect(TestSupport.hits(in: forced).first?.matchedIn == [.contents])
        let on = try await run("invoice", subPlan(directory.url, contents: true), home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: on)) == ["notes.txt"])
    }

    @Test func filesAboveTheContentSizeLimitMatchByNameOnly() async throws {
        // SRCH-066: 150 MB is above the 100 MB default; a 3 MB file with 1 MB and 5 MB limits keeps the test small.
        let directory = try TemporaryDirectory()
        let big = directory.url("big.txt")
        var text = String(repeating: "filler text ", count: 250_000)
        text += " invoice "
        try Data(text.utf8).write(to: big)
        var settings = SearchSettings()
        settings.contentFileSizeLimitMB = 5
        let limited = try await run("invoice", subPlan(directory.url, contents: true), home: directory.url, settings: SearchSettings(contentFileSizeLimitMB: 1))
        #expect(TestSupport.hits(in: limited).isEmpty)
        let allowed = try await run("invoice", subPlan(directory.url, contents: true), home: directory.url, settings: settings)
        #expect(TestSupport.names(TestSupport.hits(in: allowed)) == ["big.txt"])
    }

    @Test func propertyRestrictionsLoadMetadata() async throws {
        // SRCH-060: wordcount from docProps/app.xml in a crawled scope.
        let directory = try TemporaryDirectory()
        try DocumentFixtures.writeDOCX(to: directory.url("long.docx"), in: directory, text: "Budget", words: 1_500)
        try DocumentFixtures.writeDOCX(to: directory.url("short.docx"), in: directory, text: "Budget", words: 200)
        let events = try await run("wordcount:>1000", subPlan(directory.url), home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["long.docx"])
        let author = try await run("author:\"Stephen King\"", subPlan(directory.url), home: directory.url)
        #expect(TestSupport.hits(in: author).count == 2)
    }

    @Test func documentMailAndImagePropertiesInTheCrawlerPath() async throws {
        // SRCH-060, SRCH-061, SRCH-062: extended properties are loaded for crawled candidates.
        let directory = try TemporaryDirectory()
        try Fixtures.writePDF(to: directory.url("plan.pdf"), pages: 12, title: "Budget Plan")
        try Fixtures.writePDF(to: directory.url("memo.pdf"), pages: 2, title: "Memo")
        try DocumentFixtures.writeDOCX(to: directory.url("annual.docx"), in: directory, text: "x")
        try DocumentFixtures.writePPTX(to: directory.url("deck.pptx"), in: directory, slideText: "x", slides: 25)
        try DocumentFixtures.writePPTX(to: directory.url("short deck.pptx"), in: directory, slideText: "x", slides: 5)
        try DocumentFixtures.writeEML(to: directory.url("invoice.eml"), from: "Alice Example <alice@example.com>", to: "Bob <bob@example.com>", subject: "Invoice 42", attachment: true)
        try DocumentFixtures.writeEML(to: directory.url("hello.eml"), from: "carol@example.com", to: "dave@example.com", subject: "Hello", attachment: false)
        try Fixtures.writeImage(to: directory.url("wide.jpg"), width: 80, height: 60, type: .jpeg, cameraModel: "EOS R5")
        try Fixtures.writeImage(to: directory.url("tall.jpg"), width: 40, height: 90, type: .jpeg, cameraModel: nil)
        func names(_ query: String) async throws -> [String] {
            TestSupport.names(TestSupport.hits(in: try await run(query, subPlan(directory.url), home: directory.url)))
        }
        #expect(try await names(#"title:"budget plan""#) == ["plan.pdf"])
        #expect(try await names("pages:>10") == ["annual.docx", "plan.pdf"])
        #expect(try await names("slidecount:>20") == ["deck.pptx"])
        #expect(try await names("company:contoso") == ["annual.docx"])
        #expect(try await names("subject:quarterly") == ["annual.docx"])
        #expect(try await names("comment:embedded") == ["annual.docx"])
        #expect(try await names("from:alice") == ["invoice.eml"])
        #expect(try await names("to:bob") == ["invoice.eml"])
        #expect(try await names("subject:invoice") == ["invoice.eml"])
        #expect(try await names("hasattachments:true") == ["invoice.eml"])
        #expect(try await names("width:>50") == ["wide.jpg"])
        #expect(try await names("dimensions:80x60") == ["wide.jpg"])
        #expect(try await names("orientation:portrait") == ["tall.jpg"])
        #expect(try await names("cameramodel:eos") == ["wide.jpg"])
        // Properties macOS files do not have return nothing without an error.
        #expect(try await names("isread:true").isEmpty)
        #expect(try await names("firstname:anna").isEmpty)
        #expect(try await names("status:final").isEmpty)
    }

    @Test func archivesMetDuringTheWalkAreSearched() async throws {
        // SRCH-017, SRCH-068
        let directory = try TemporaryDirectory()
        try directory.createFile("src/sub/invoice.pdf", contents: "x")
        try Fixtures.writeZip(of: directory.url("src"), to: directory.url("archive.zip"))
        try FileManager.default.removeItem(at: directory.url("src"))
        let provider = ArchiveSearchProvider(listing: FallbackArchiveLister())
        let on = try await run("invoice", subPlan(directory.url, archives: true), home: directory.url, archives: provider)
        let hits = TestSupport.hits(in: on)
        #expect(hits.map(\.item.name) == ["invoice.pdf"])
        #expect(hits.first?.item.extra[.folder] == .string("archive.zip/sub"))
        #expect(hits.first?.sources == [.archive])
        let off = try await run("invoice", subPlan(directory.url, archives: false), home: directory.url, archives: provider)
        #expect(TestSupport.hits(in: off).isEmpty)
    }

    @Test func tagScansKeepTagMembersOnly() async throws {
        // SEARCH-G015 "Scan These Drives"
        let directory = try TemporaryDirectory()
        let red = try directory.createFile("red.txt")
        let other = try directory.createFile("other.txt")
        try TagFixtures.setTags(["Rot\n6"], on: red)
        try TagFixtures.setTags(["Projekt X"], on: other)
        #expect(FileManagerDirectoryEnumerator.makeItem(red)?.tags.map(\.name) == ["Rot"])
        var plan = subPlan(directory.url)
        plan.tag = TagRef(name: "rot", color: .red)
        let events = try await run("", plan, home: directory.url)
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["red.txt"], "\(events)")
    }

    @Test func eachItemIsReportedOnce() async throws {
        let enumerator = FakeDirectoryEnumerator(tree: [
            "/r": [FakeDirectoryEnumerator.file("/r/report.txt"), FakeDirectoryEnumerator.file("/r/report.txt")],
        ])
        let events = try await run("report", subPlan(URL(fileURLWithPath: "/r", isDirectory: true)), home: URL(fileURLWithPath: "/Users/nobody"), backend: CrawlerBackend(enumerator: enumerator))
        #expect(TestSupport.hits(in: events).count == 1)
    }

    @Test func unreachableDirectoriesTimeOut() async throws {
        // A read that would take 30 s ends after the 100 ms timeout (generous bound for loaded
        // Debug runs; without the timeout the test would wait the full 30 s).
        let enumerator = FakeDirectoryEnumerator(tree: ["/net": [FakeDirectoryEnumerator.file("/net/report.txt")]], latency: .seconds(30))
        let backend = CrawlerBackend(enumerator: enumerator, directoryTimeout: .milliseconds(100))
        let clock = ContinuousClock()
        let start = clock.now
        let events = try await run("report", subPlan(URL(fileURLWithPath: "/net", isDirectory: true)), home: URL(fileURLWithPath: "/Users/nobody"), backend: backend)
        #expect(clock.now - start < .seconds(10))
        let skipped = events.compactMap { event -> SkippedFolder? in
            if case .skippedFolder(let folder) = event { return folder }
            return nil
        }
        #expect(skipped.map(\.reason) == [.unreachable])
    }
}

/// The FileManager fallback of `DirectoryEnumerating`.
@Suite(.timeLimit(.minutes(3)))
struct FileManagerDirectoryEnumeratorTests {
    @Test func listsWithT0ValuesAndBatches() async throws {
        let directory = try TemporaryDirectory()
        for index in 0..<12 { try directory.createFile("f\(index).txt", contents: "abc") }
        try directory.createFolder("folder")
        try directory.createFile(".dot")
        let enumerator = FileManagerDirectoryEnumerator()
        var batches: [[FileItem]] = []
        for try await batch in enumerator.enumerate(directory.url, options: DirectoryEnumerationOptions(includesHiddenItems: false, firstBatchSize: 5, batchSize: 4)) {
            batches.append(batch)
        }
        #expect(batches.first?.count == 5)
        let items = batches.flatMap { $0 }
        #expect(items.count == 13)
        #expect(!items.contains { $0.name == ".dot" })
        let file = try #require(items.first { $0.name == "f0.txt" })
        #expect(file.kind == .file && file.size == 3 && file.dateModified != nil && file.contentType == .plainText && !file.typeDescription.isEmpty)
        #expect(items.first { $0.name == "folder" }?.kind == .folder)
        #expect(items.first { $0.name == "folder" }?.size == nil)
    }

    @Test func recursiveListingSkipsPackagesAndReportsOnce() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("a/b/c.txt")
        try directory.createFile("Tool.app/Contents/x")
        let enumerator = FileManagerDirectoryEnumerator()
        var items: [FileItem] = []
        for try await batch in enumerator.enumerate(directory.url, options: DirectoryEnumerationOptions(isRecursive: true)) { items += batch }
        #expect(Set(items.map(\.name)) == ["a", "b", "c.txt", "Tool.app"])
        #expect(items.first { $0.name == "Tool.app" }?.kind == .package)
    }

    @Test func missingDirectoriesFail() async {
        let enumerator = FileManagerDirectoryEnumerator()
        await #expect(throws: (any Error).self) {
            for try await _ in enumerator.enumerate(URL(fileURLWithPath: "/nonexistent-\(UUID())"), options: DirectoryEnumerationOptions()) {}
        }
    }
}
