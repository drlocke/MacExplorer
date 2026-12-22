import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSearch

/// The Spotlight backend with a scripted query runner (SRCH-011, SRCH-020, SRCH-028, SRCH-031,
/// SRCH-068, SRCH-099) and the tag view backend (SEARCH-G007, SEARCH-G013).
@Suite(.timeLimit(.minutes(3)))
struct SpotlightBackendTests {
    let folder = URL(fileURLWithPath: "/Users/alex/Documents", isDirectory: true)
    let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)

    func result(_ path: String, _ attributes: [String: SpotlightValue] = [:], relevance: Double? = nil) -> SpotlightResult {
        var values = attributes
        if values["kMDItemContentType"] == nil { values["kMDItemContentType"] = .string("public.plain-text") }
        return SpotlightResult(url: URL(fileURLWithPath: path), attributes: values, relevance: relevance)
    }

    func subPlan(recursive: Bool = true, hidden: Bool = false, archives: Bool = false, systemFiles: Bool = true) -> SearchSubPlan {
        SearchSubPlan(
            backend: .spotlight, roots: [folder], spotlightScopes: [.folder(folder)], isRecursive: recursive, volumeRoot: URL(fileURLWithPath: "/"),
            matchesContentsForTerms: true, includesSystemFiles: systemFiles, includesArchives: archives, includesHiddenItems: hidden, parallelism: 1
        )
    }

    @Test func resultsBecomeRankedHitsWithExplanations() async throws {
        let runner = FakeSpotlightRunner(results: [
            result("/Users/alex/Documents/report.txt"), result("/Users/alex/Documents/notes.txt", relevance: 0.5),
        ])
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(), job: TestSupport.job("report", home: home)))
        let hits = TestSupport.hits(in: events)
        #expect(hits.count == 2)
        let report = try #require(hits.first { $0.item.name == "report.txt" })
        #expect(report.matchedIn == [.name])
        #expect(report.sources == [.spotlight])
        #expect(report.rank == RelevanceScorer.Tier.exactStem)
        #expect(report.item.extra[.searchRank] == .integer(Int64(RelevanceScorer.Tier.exactStem)))
        let notes = try #require(hits.first { $0.item.name == "notes.txt" })
        #expect(notes.matchedIn == [.contents])
        #expect(notes.rank == RelevanceScorer.Tier.contentBase + 70)
        let request = try #require(runner.requests.first)
        #expect(request.scopes == [.folder(folder)])
        #expect(request.isLive == false)
        #expect(request.attributes.contains("kMDItemFSName"))
        // Hidden items are post-filtered: the index cannot answer kMDItemFSInvisible.
        if case .queryString(let query) = request.predicate { #expect(!query.contains("kMDItemFSInvisible")) } else { Issue.record("predicate") }
    }

    @Test func onlyResultsFromOutsideTheFolderFailTheQuery() async throws {
        // Without access to the folder, Spotlight ignores the scope and searches the whole Mac.
        let runner = FakeSpotlightRunner(results: [result("/Users/alex/Other/report.txt"), result("/Users/alex/Elsewhere/report.txt")])
        await #expect(throws: ExplorerError.self) {
            _ = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(), job: TestSupport.job("report", home: home)))
        }
        // A single one is a stale path of the index.
        let stray = FakeSpotlightRunner(results: [result("/Users/alex/Elsewhere/report.txt"), result("/Users/alex/Documents/report.txt")])
        let kept = try await TestSupport.collect(SpotlightBackend(runner: stray).run(subPlan(), job: TestSupport.job("report", home: home)))
        #expect(TestSupport.hits(in: kept).map(\.item.url.path) == ["/Users/alex/Documents/report.txt"])
        // The case of the path and its normalization do not matter.
        let same = FakeSpotlightRunner(results: [result("/users/ALEX/documents/report.txt")])
        let events = try await TestSupport.collect(SpotlightBackend(runner: same).run(subPlan(), job: TestSupport.job("report", home: home)))
        #expect(TestSupport.hits(in: events).count == 1)
        #expect(SpotlightFolderScope(roots: []).contains(result("/anywhere/report.txt")), "computer-wide searches have no folders")
    }

    @Test func onlyFolderSearchesFailWhenStalled() async throws {
        let request = try #require(SpotlightBackend.request(for: subPlan(), job: TestSupport.job("report", home: home))?.0)
        #expect(request.failsWhenStalled && request.stallTimeout == SpotlightBackend.folderStallTimeout)
        var everywhere = subPlan()
        everywhere.roots = []
        everywhere.spotlightScopes = [.localComputer]
        let wide = try #require(SpotlightBackend.request(for: everywhere, job: TestSupport.job("report", home: home))?.0)
        #expect(!wide.failsWhenStalled && wide.stallTimeout == nil)
    }

    @Test func aLargeDeliveryIsCheckedAndDeliveredInChunks() async throws {
        // SRCH-020: the first rows of a big initial gathering arrive before every candidate was
        // checked; every candidate is still checked once.
        let count = SpotlightBackend.chunkSize * 3 + 7
        let runner = FakeSpotlightRunner(results: (0..<count).map { result("/Users/alex/Documents/report \($0).txt") })
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(), job: TestSupport.job("report", home: home)))
        var batches: [Int] = []
        var scanned = 0
        for event in events {
            if case .hits(let hits) = event { batches.append(hits.count) }
            if case .scanned(_, let items) = event { scanned += items }
        }
        #expect(batches == [SpotlightBackend.chunkSize, SpotlightBackend.chunkSize, SpotlightBackend.chunkSize, 7])
        #expect(scanned == count)
        #expect(Set(TestSupport.names(TestSupport.hits(in: events))).count == count)
        #expect(SpotlightBackend.chunks(of: []).isEmpty)
        #expect(SpotlightBackend.chunks(of: [result("/Users/alex/Documents/a.txt")]).map(\.count) == [1])
    }

    @Test func finderSmartFoldersRunTheirRawQueryVerbatim() async throws {
        // SRCH-091: a Finder .savedSearch runs its RawQuery; nothing is post-filtered by AQS.
        let raw = #"(kMDItemContentTypeTree = "public.image"cd) && (kMDItemPixelWidth > 1000)"#
        let request = SearchRequest.finderSmartFolder(rawQuery: raw, searchScopes: [folder.path], homeDirectory: home)
        var job = TestSupport.job("", home: home)
        job.request = request
        job.query = .all
        let runner = FakeSpotlightRunner(results: [result("/Users/alex/Documents/photo.jpg", ["kMDItemContentType": .string("public.jpeg")])])
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(), job: job))
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["photo.jpg"])
        let sent = try #require(runner.requests.first)
        guard case .queryString(let query) = sent.predicate else {
            Issue.record("predicate")
            return
        }
        #expect(query == "((kMDItemContentTypeTree = \"public.image\"cd) && (kMDItemPixelWidth > 1000))")
        // MacExplorer's hidden-item rule still applies, as a post-filter.
        let hidden = FakeSpotlightRunner(results: [result("/Users/alex/Documents/.photo.jpg", ["kMDItemContentType": .string("public.jpeg")])])
        let hiddenEvents = try await TestSupport.collect(SpotlightBackend(runner: hidden).run(subPlan(), job: job))
        #expect(TestSupport.hits(in: hiddenEvents).isEmpty)
    }

    @Test func hiddenAndDotFilesArePostFiltered() async throws {
        // SRCH-031
        let runner = FakeSpotlightRunner(results: [
            result("/Users/alex/Documents/.hidden-report.txt"), result("/Users/alex/Documents/.git/report.txt"),
            result("/Users/alex/Documents/report.txt", ["kMDItemFSInvisible": .number(1)]), result("/Users/alex/Documents/visible report.txt"),
        ])
        let off = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(hidden: false), job: TestSupport.job("report", home: home)))
        #expect(TestSupport.names(TestSupport.hits(in: off)) == ["visible report.txt"])
        let on = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(hidden: true), job: TestSupport.job("report", home: home)))
        #expect(TestSupport.hits(in: on).count == 4)
    }

    @Test func hiddenFlaggedFilesArePostFilteredFromTheirFlag() async throws {
        // SRCH-031: the index reports kMDItemFSInvisible = 0 for UF_HIDDEN files on macOS 27,
        // so the backend reads the flag of the candidates while hidden items are off.
        let directory = try TemporaryDirectory()
        let flagged = try directory.createFile("flagged report.txt")
        try directory.createFile("plain report.txt")
        #expect(chflags(flagged.path(percentEncoded: false), UInt32(UF_HIDDEN)) == 0)
        let local = SearchSubPlan(backend: .spotlight, roots: [directory.url], spotlightScopes: [.folder(directory.url)], volumeRoot: URL(fileURLWithPath: "/"),
                                  matchesContentsForTerms: true, includesSystemFiles: true, parallelism: 1)
        let runner = FakeSpotlightRunner(results: [
            result(directory.url("flagged report.txt").path(percentEncoded: false), ["kMDItemFSInvisible": .number(0)]),
            result(directory.url("plain report.txt").path(percentEncoded: false)),
        ])
        let job = TestSupport.job("report", scope: .folder(directory.url), home: directory.url)
        let off = try await TestSupport.collect(SpotlightBackend(runner: runner).run(local, job: job))
        #expect(TestSupport.names(TestSupport.hits(in: off)) == ["plain report.txt"])
        var shown = local
        shown.includesHiddenItems = true
        let on = try await TestSupport.collect(SpotlightBackend(runner: runner).run(shown, job: job))
        #expect(TestSupport.names(TestSupport.hits(in: on)) == ["flagged report.txt", "plain report.txt"])
        #expect(HiddenFlagReader.marking(FileItem(url: flagged, kind: .file)).flags.contains(.hidden))
        #expect(!HiddenFlagReader.marking(FileItem(url: directory.url("plain report.txt"), kind: .file)).flags.contains(.hidden))
    }

    @Test func currentFolderOnlyKeepsDirectChildren() async throws {
        // SRCH-011
        let runner = FakeSpotlightRunner(results: [result("/Users/alex/Documents/a invoice.txt"), result("/Users/alex/Documents/sub/b invoice.txt")])
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(recursive: false), job: TestSupport.job("content:invoice", home: home)))
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["a invoice.txt"])
    }

    @Test func packageContentsAndSystemFoldersFollowSystemFiles() async throws {
        let runner = FakeSpotlightRunner(results: [result("/Users/alex/Documents/Tool.app/Contents/report.txt"), result("/Users/alex/Documents/report.txt")])
        let off = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(systemFiles: false), job: TestSupport.job("report", options: SearchOptions(includesSystemFiles: false), home: home)))
        #expect(TestSupport.names(TestSupport.hits(in: off)) == ["report.txt"])
        let request = try #require(runner.requests.first)
        if case .queryString(let query) = request.predicate {
            #expect(query.contains(#"kMDItemPath != "/System/*""#))
            #expect(query.contains(#"kMDItemPath != "/Users/alex/Library/*""#))
        }
    }

    @Test func wildcardCandidatesArePostFiltered() async throws {
        // SRCH-036
        let runner = FakeSpotlightRunner(results: [result("/Users/alex/Documents/report12.docx"), result("/Users/alex/Documents/report1.docx"), result("/Users/alex/Documents/old report.docx")])
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(), job: TestSupport.job("report??.docx", home: home)))
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["report12.docx"])
    }

    @Test func propertiesWithoutAttributesAreReadForTheResidual() async throws {
        // SRCH-099, SRCH-060: wordcount:>1000 in an indexed folder.
        let directory = try TemporaryDirectory()
        let long = try DocumentFixtures.writeDOCX(to: directory.url("long.docx"), in: directory, text: "x", words: 1_500)
        let short = try DocumentFixtures.writeDOCX(to: directory.url("short.docx"), in: directory, text: "x", words: 10)
        let runner = FakeSpotlightRunner(results: [
            result(long.path, ["kMDItemContentType": .string("org.openxmlformats.wordprocessingml.document")]),
            result(short.path, ["kMDItemContentType": .string("org.openxmlformats.wordprocessingml.document")]),
        ])
        var plan = subPlan()
        plan.roots = [directory.url]
        plan.spotlightScopes = [.folder(directory.url)]
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(plan, job: TestSupport.job("wordcount:>1000", home: home)))
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["long.docx"])
    }

    @Test func ownerRestrictionsKeepTheCurrentUsersFiles() async throws {
        // SRCH-060: `owner:<current user>` in an indexed scope; the result's uid becomes the
        // account name the evaluator compares.
        let name = try #require(AccountNames.userName(forID: getuid()))
        let runner = FakeSpotlightRunner(results: [
            result("/Users/alex/Documents/mine.txt", ["kMDItemFSOwnerUserID": .number(Double(getuid()))]),
            result("/Users/alex/Documents/system.txt", ["kMDItemFSOwnerUserID": .number(0)]),
        ])
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(), job: TestSupport.job("owner:\"\(name)\"", home: home)))
        let hits = TestSupport.hits(in: events)
        #expect(TestSupport.names(hits) == (getuid() == 0 ? ["mine.txt", "system.txt"] : ["mine.txt"]))
        #expect(hits.first { $0.item.name == "mine.txt" }?.item.extra[.owner] == .string(name))
        let request = try #require(runner.requests.first)
        if case .queryString(let query) = request.predicate { #expect(query.contains("kMDItemFSOwnerUserID == \(getuid())")) } else { Issue.record("predicate") }
        #expect(request.attributes.contains("kMDItemFSOwnerUserID"))
    }

    @Test func exactPhrasesAreVerifiedInContents() async throws {
        // SRCH-037
        let directory = try TemporaryDirectory()
        let right = try directory.createFile("right.txt", contents: "The quarterly results are in.")
        let wrong = try directory.createFile("wrong.txt", contents: "Results of the quarterly review.")
        let runner = FakeSpotlightRunner(results: [result(right.path), result(wrong.path)])
        var plan = subPlan()
        plan.roots = [directory.url]
        plan.spotlightScopes = [.folder(directory.url)]
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(plan, job: TestSupport.job("\"quarterly results\"", home: home)))
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["right.txt"])
        var settings = SearchSettings()
        settings.verifiesExactPhrases = false
        let unverified = try await TestSupport.collect(SpotlightBackend(runner: runner).run(plan, job: TestSupport.job("\"quarterly results\"", settings: settings, home: home)))
        #expect(TestSupport.hits(in: unverified).count == 2)
    }

    @Test func liveQueriesReportChanges() async throws {
        // SRCH-028
        let added = result("/Users/alex/Documents/new report.txt")
        let changedStillMatching = result("/Users/alex/Documents/report.txt")
        // Spotlight reports changed items that still match its predicate; one that became
        // hidden no longer passes the result filter and is removed.
        let changedNoLongerMatching = result("/Users/alex/Documents/hidden report.txt", ["kMDItemFSInvisible": .number(1)])
        let runner = FakeSpotlightRunner(results: [result("/Users/alex/Documents/report.txt")], changes: [
            .changes(added: [added], removed: [URL(fileURLWithPath: "/Users/alex/Documents/gone report.txt")], changed: [changedStillMatching, changedNoLongerMatching]),
        ])
        let stream = SpotlightBackend(runner: runner).run(subPlan(), job: TestSupport.job("report", home: home, isLive: true))
        var events: [BackendEvent] = []
        for try await event in stream {
            events.append(event)
            if case .removed = event { break }
        }
        #expect(events.contains { if case .gathered = $0 { return true } else { return false } })
        let hits = TestSupport.hits(in: events)
        #expect(Set(hits.map(\.item.name)) == ["report.txt", "new report.txt"])
        let updated = events.flatMap { event -> [SearchHit] in
            if case .updated(let hits) = event { return hits }
            return []
        }
        #expect(updated.map(\.item.name) == ["report.txt"])
        let removed = events.flatMap { event -> [ItemID] in
            if case .removed(let ids) = event { return ids }
            return []
        }
        #expect(Set(removed.map(\.rawValue)) == ["/Users/alex/Documents/gone report.txt", "/Users/alex/Documents/hidden report.txt"])
        #expect(runner.requests.first?.isLive == true)
    }

    @Test func archivesOfTheScopeAreSearchedInAFollowUpPass() async throws {
        // SRCH-068
        let directory = try TemporaryDirectory()
        try directory.createFile("src/sub/invoice.pdf", contents: "x")
        let zip = try Fixtures.writeZip(of: directory.url("src"), to: directory.url("archive.zip"))
        let runner = FakeSpotlightRunner { request in
            if case .queryString(let query) = request.predicate, query.contains("public.archive") {
                return .init(results: [SpotlightResult(url: zip, attributes: ["kMDItemContentType": .string("public.zip-archive")])])
            }
            return .init()
        }
        var plan = subPlan(archives: true)
        plan.roots = [directory.url]
        plan.spotlightScopes = [.folder(directory.url)]
        let job = TestSupport.job("invoice", home: home, archives: ArchiveSearchProvider(listing: FallbackArchiveLister()))
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(plan, job: job))
        let hits = TestSupport.hits(in: events)
        #expect(hits.map(\.item.extra[.folder]) == [.string("archive.zip/sub")])
        #expect(runner.requests.count == 2)
    }

    @Test func gallerySearchesKeepPhotosAndVideosOnly() async throws {
        let runner = FakeSpotlightRunner(results: [
            result("/Users/alex/Pictures/beach.jpg", ["kMDItemContentType": .string("public.jpeg")]), result("/Users/alex/Pictures/beach.txt"),
        ])
        let implicit = SearchQuery.or([
            .restriction(.init(property: .properties([.kind], .kind), comparison: .equal, value: .kind(.picture))),
            .restriction(.init(property: .properties([.kind], .kind), comparison: .equal, value: .kind(.video))),
        ])
        var plan = subPlan()
        plan.roots = [URL(fileURLWithPath: "/Users/alex/Pictures", isDirectory: true)]
        plan.spotlightScopes = [.folder(plan.roots[0])]
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(plan, job: TestSupport.job("beach", plan: SearchPlan(implicitFilter: implicit), home: home)))
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["beach.jpg"])
    }

    @Test func queriesThatMatchNothingSkipSpotlight() async throws {
        let runner = FakeSpotlightRunner(results: [result("/Users/alex/Documents/a.txt")])
        let events = try await TestSupport.collect(SpotlightBackend(runner: runner).run(subPlan(), job: TestSupport.job("kind:game", home: home)))
        #expect(TestSupport.hits(in: events).isEmpty)
        #expect(runner.requests.isEmpty)
    }
}

@Suite(.timeLimit(.minutes(3)))
struct TagSearchTests {
    let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)

    @Test func goldenPredicate() {
        // SEARCH-G007: format predicate for the name, metadata strings for label and hygiene.
        let red = TagRef(name: "Rot", color: .red)
        let predicate = LocalizationOverride.withLanguage("de") { TagQueryBuilder.predicate(for: red) }
        // No kMDItemFSInvisible clause: the index cannot answer it (SpotlightIntegrationTests);
        // hidden items are removed by the result filter (membershipAndHygieneOfResults).
        let hygiene = #"(kMDItemContentType != "com.apple.mail.emlx") && (kMDItemContentType != "com.apple.addressbook.person") && (kMDItemContentType != "com.apple.ichat.ichat")"#
        #expect(predicate == .and([
            .or([.equalsIgnoringCaseAndDiacritics(attribute: "kMDItemUserTags", value: "Rot"), .queryString(#"(_kMDItemFinderLabel == 6) && (kMDItemUserTags != "*")"#)]),
            .queryString(hygiene),
        ]))
        #expect(predicate.makePredicate() != nil)
        // "Red" is the English colour name: the legacy clause applies in every UI language.
        #expect(TagQueryBuilder.membership(for: TagRef(name: "Red", color: .red)) != .equalsIgnoringCaseAndDiacritics(attribute: "kMDItemUserTags", value: "Red"))
        // A red tag named "Urgent" has no legacy clause; neither has a colourless tag.
        #expect(TagQueryBuilder.membership(for: TagRef(name: "Urgent", color: .red)) == .equalsIgnoringCaseAndDiacritics(attribute: "kMDItemUserTags", value: "Urgent"))
        #expect(TagQueryBuilder.membership(for: TagRef(name: "Projekt X")) == .equalsIgnoringCaseAndDiacritics(attribute: "kMDItemUserTags", value: "Projekt X"))
        #expect(!TagQueryBuilder.hygieneClause.contains("kMDItemFSInvisible"))
        #expect(TagQueryBuilder.scopes(includesServers: false) == [.localComputer])
        #expect(TagQueryBuilder.scopes(includesServers: true) == [.localComputer, .indexedNetwork])
    }

    func tagResult(_ path: String, tags: [String] = [], label: Int? = nil) -> SpotlightResult {
        var attributes: [String: SpotlightValue] = ["kMDItemContentType": .string("public.plain-text")]
        if !tags.isEmpty { attributes["kMDItemUserTags"] = .strings(tags) }
        if let label { attributes["_kMDItemFinderLabel"] = .number(Double(label)) }
        return SpotlightResult(url: URL(fileURLWithPath: path), attributes: attributes)
    }

    func tagSubPlan(_ tag: TagRef, systemFiles: Bool = false, hidden: Bool = false) -> SearchSubPlan {
        SearchSubPlan(backend: .tag, spotlightScopes: [.localComputer], matchesContentsForTerms: true, includesSystemFiles: systemFiles, includesHiddenItems: hidden, tag: tag, parallelism: 1)
    }

    @Test func membershipAndHygieneOfResults() async throws {
        // CHECK SEARCH-G007: "Rot", "rot", label 6 only → in; "Projekt X", hidden, Trash, package contents → out.
        let runner = FakeSpotlightRunner(results: [
            tagResult("/Users/alex/a.txt", tags: ["Rot"]), tagResult("/Users/alex/b.txt", tags: ["rot"]), tagResult("/Users/alex/c.txt", label: 6),
            tagResult("/Users/alex/d.txt", tags: ["Projekt X"]), tagResult("/Users/alex/.e.txt", tags: ["Rot"]), tagResult("/Users/alex/.Trash/f.txt", tags: ["Rot"]),
            tagResult("/Users/alex/Tool.app/Contents/g.txt", tags: ["Rot"]), tagResult("/Users/alex/h.txt", tags: ["Grün"]),
        ])
        let red = TagRef(name: "Rot", color: .red)
        let events = try await LocalizationOverride.withLanguage("de") {
            try await TestSupport.collect(TagSearchBackend(runner: runner).run(tagSubPlan(red), job: TestSupport.job("", scope: .tag(red), home: home, isLive: true)))
        }
        #expect(TestSupport.names(TestSupport.hits(in: events)) == ["a.txt", "b.txt", "c.txt"])
        let withSystem = try await LocalizationOverride.withLanguage("de") {
            try await TestSupport.collect(TagSearchBackend(runner: runner).run(tagSubPlan(red, systemFiles: true), job: TestSupport.job("", scope: .tag(red), home: home, isLive: true)))
        }
        #expect(TestSupport.names(TestSupport.hits(in: withSystem)) == ["a.txt", "b.txt", "c.txt", "g.txt"])
        let request = try #require(runner.requests.first)
        #expect(request.isLive)
        #expect(request.attributes.contains("_kMDItemFinderLabel"))
    }

    @Test func diacriticsAreSignificantForTags() async throws {
        let runner = FakeSpotlightRunner(results: [tagResult("/Users/alex/a.txt", tags: ["Grün"])])
        let grun = TagRef(name: "Grun")
        let events = try await TestSupport.collect(TagSearchBackend(runner: runner).run(tagSubPlan(grun), job: TestSupport.job("", scope: .tag(grun), home: home, isLive: true)))
        #expect(TestSupport.hits(in: events).isEmpty)
    }

    @Test func refinementsCompileIntoTheTagQuery() async throws {
        // SEARCH-G010
        let runner = FakeSpotlightRunner(results: [tagResult("/Users/alex/report.txt", tags: ["Rot"]), tagResult("/Users/alex/other.txt", tags: ["Rot"])])
        let red = TagRef(name: "Rot", color: .red)
        let events = try await TestSupport.collect(TagSearchBackend(runner: runner).run(tagSubPlan(red), job: TestSupport.job("report", scope: .tag(red), home: home, isLive: true)))
        #expect(TestSupport.names(TestSupport.hits(in: events)).contains("report.txt"))
        guard case .and(let parts)? = runner.requests.first?.predicate else {
            Issue.record("no compound predicate")
            return
        }
        #expect(parts.count == 3)
        if case .queryString(let refinement) = parts[2] { #expect(refinement.contains("*report*")) }
    }

    @Test func tagRemovalsArriveAsLiveChanges() async throws {
        // SEARCH-G014
        let runner = FakeSpotlightRunner(results: [tagResult("/Users/alex/a.txt", tags: ["Rot"])], changes: [
            .changes(added: [tagResult("/Users/alex/b.txt", tags: ["Rot"])], removed: [], changed: [tagResult("/Users/alex/a.txt", tags: ["Blau"])]),
        ])
        let red = TagRef(name: "Rot", color: .red)
        var events: [BackendEvent] = []
        for try await event in TagSearchBackend(runner: runner).run(tagSubPlan(red), job: TestSupport.job("", scope: .tag(red), home: home, isLive: true)) {
            events.append(event)
            if case .removed = event { break }
        }
        #expect(Set(TestSupport.hits(in: events).map(\.item.name)) == ["a.txt", "b.txt"])
        let removed = events.flatMap { event -> [ItemID] in
            if case .removed(let ids) = event { return ids }
            return []
        }
        #expect(removed.map(\.rawValue) == ["/Users/alex/a.txt"])
    }
}
