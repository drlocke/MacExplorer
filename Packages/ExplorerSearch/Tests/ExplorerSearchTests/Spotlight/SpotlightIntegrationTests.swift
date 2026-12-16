import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSearch

/// The "(integration)" criteria of the search area against the real Spotlight index
/// (SEARCH-G007, SEARCH-G013, SRCH-011, SRCH-012, SRCH-028, SRCH-034, SRCH-036, SRCH-046,
/// SRCH-053, SRCH-057 and plan §6.6 open issue 10). Every test builds its fixtures in its own
/// ``SpotlightFixture`` under the home folder, imports them with `mdimport` and waits until
/// the index has them; the suite is skipped (not passed) when `mdutil -s /` reports indexing
/// off or the fixture folder is not indexed.
///
/// Findings on the development Mac (macOS 27, German system language), pinned below:
/// `_kMDItemFinderLabel` still carries legacy labels; dot files and dot folders are not
/// indexed (a file moved into a `.Trash` folder leaves the index at once); package contents are
/// not indexed; the `d` modifier folds é, ç, ñ, ï, ø and ß but not ä, ö, ü, å; `?` is literal
/// and an inner `*` is unreliable; `kMDItemFSName == "*"`, `kMDItemFSInvisible` and positive
/// `kMDItemPath` comparisons match nothing (the compiler avoids them); the item of a deleted
/// file has no path when a live query reports its removal.
@Suite("Spotlight integration", .timeLimit(.minutes(6)),
       .enabled("Spotlight indexing is off (mdutil -s /) or the fixture folder is not indexed") { await SpotlightFixture.isAvailable() })
struct SpotlightIntegrationTests {
    typealias EventLog = CrawlerLiveUpdateTests.EventLog<BackendEvent>

    static func names(added log: EventLog) -> [String] {
        log.snapshot.flatMap { event -> [String] in
            if case .hits(let hits) = event { return hits.map { $0.item.name.precomposedStringWithCanonicalMapping } }
            return []
        }
    }

    static func names(removed log: EventLog) -> [String] {
        log.snapshot.flatMap { event -> [String] in
            if case .removed(let ids) = event { return ids.map { URL(fileURLWithPath: $0.rawValue).lastPathComponent.precomposedStringWithCanonicalMapping } }
            return []
        }
    }

    static func hasGathered(_ log: EventLog) -> Bool {
        log.snapshot.contains { if case .gathered = $0 { true } else { false } }
    }

    /// Starts a live backend run and waits until it gathered.
    static func startLive(_ backend: any SearchBackend, _ subPlan: SearchSubPlan, job: SearchJob) async throws -> (EventLog, Task<Void, Never>) {
        let log = EventLog()
        let stream = backend.run(subPlan, job: job)
        let task = Task {
            do {
                for try await event in stream { log.append(event) }
            } catch {}
            log.finish()
        }
        try await eventually(timeout: .seconds(60), "the live query gathers") { hasGathered(log) }
        return (log, task)
    }

    // MARK: - Tag views (SEARCH-G007, SEARCH-G013)

    @Test func tagViewsReturnExactlyTheirMembers() async throws {
        // SEARCH-G007: "Rot", "rot", label 6 only, "Projekt X", a hidden file tagged "Rot" → the
        // "Rot" view (German registry) returns the first three while hidden items are off.
        // SEARCH-G013: "ROT" too; "Grün" in NFC and NFD, not "Grun"; the label-only file in "Rot"
        // and "Red" but not in a red tag named "Urgent"; "Red" with colour 6 in "Red", not "Rot".
        let fixture = try SpotlightFixture()
        try fixture.write("a Rot.txt", tags: ["Rot\n6"])
        try fixture.write("b rot.txt", tags: ["rot"])
        try fixture.write("c label.txt", label: 6)
        try fixture.write("d Projekt.txt", tags: ["Projekt X"])
        try fixture.write(".e hidden.txt", tags: ["Rot\n6"])
        try fixture.write("f ROT.txt", tags: ["ROT"])
        try fixture.write("g green nfc.txt", tags: ["Gr\u{FC}n\n2"])
        try fixture.write("h green nfd.txt", tags: ["Gru\u{308}n\n2"])
        try fixture.write("i grun.txt", tags: ["Grun"])
        try fixture.write("j Red.txt", tags: ["Red\n6"])
        try fixture.write("k urgent.txt", tags: ["Urgent\n6"])
        try await fixture.index(["a Rot.txt", "b rot.txt", "c label.txt", "d Projekt.txt", "f ROT.txt", "g green nfc.txt", "h green nfd.txt", "i grun.txt",
                                 "j Red.txt", "k urgent.txt"])
        // The legacy label is in the index under its undocumented name (06-search.md: switch to
        // kMDItemFSLabel if this stops working).
        #expect(try await fixture.spotlightPaths("(_kMDItemFinderLabel == 6) && (kMDItemUserTags != \"*\")") == ["c label.txt"])

        try await LocalizationOverride.withLanguage("de") { () async throws in
            let red = TagRef(name: "Rot", color: .red)
            #expect(try await fixture.search("", fixture.tagSubPlan(red)) == ["a Rot.txt", "b rot.txt", "c label.txt", "f ROT.txt"])
            #expect(try await fixture.search("", fixture.tagSubPlan(TagRef(name: "Gr\u{FC}n", color: .green))) == ["g green nfc.txt", "h green nfd.txt"])
            #expect(try await fixture.search("", fixture.tagSubPlan(TagRef(name: "Red", color: .red))) == ["c label.txt", "j Red.txt"])
            #expect(try await fixture.search("", fixture.tagSubPlan(TagRef(name: "Urgent", color: .red))) == ["k urgent.txt"])
            // A refined tag view compiles the refinement into the same live query.
            #expect(try await fixture.search("rot", fixture.tagSubPlan(red)) == ["b rot.txt", "f ROT.txt", "a Rot.txt"])
        }
    }

    @Test func tagViewsFollowTaggingTheTrashAndPackages() async throws {
        // SEARCH-G007: adding the tag makes a file appear within 3 s (measured from the moment
        // the index has the tag: the indexing delay itself is the system's), moving it to a
        // Trash folder removes it, a file inside a package appears only with System Files on.
        let fixture = try SpotlightFixture()
        try fixture.write("a Rot.txt", tags: ["Rot\n6"])
        let plain = try fixture.write("b plain.txt")
        try fixture.write("Tool.app/Contents/Resources/inner.txt", tags: ["Rot\n6"])
        try FileManager.default.createDirectory(at: fixture.url(".Trash"), withIntermediateDirectories: true)
        try await fixture.index(["a Rot.txt", "b plain.txt"])

        let red = TagRef(name: "Rot", color: .red)
        let tagQuery = #"(kMDItemUserTags == "Rot"cd)"#
        let job = TestSupport.job("", scope: .tag(red), home: fixture.url, isLive: true)
        let (log, task) = try await LocalizationOverride.withLanguage("de") {
            try await Self.startLive(TagSearchBackend(runner: MetadataQueryRunner()), fixture.tagSubPlan(red), job: job)
        }
        defer { task.cancel() }
        #expect(Self.names(added: log) == ["a Rot.txt"])

        // Tag the plain file the way the app does (URLResourceValues.tagNames).
        var tagged = plain
        var values = URLResourceValues()
        values.tagNames = ["Rot"]
        try tagged.setResourceValues(values)
        try await fixture.importIntoSpotlight([tagged])
        let clock = ContinuousClock()
        let start = clock.now
        var indexedAt: ContinuousClock.Instant?
        var shownAt: ContinuousClock.Instant?
        try await eventually(timeout: .seconds(150), interval: .milliseconds(100), "the index and the view get the new tag") {
            if shownAt == nil, Self.names(added: log).contains("b plain.txt") { shownAt = clock.now }
            if indexedAt == nil, try await fixture.spotlightPaths(tagQuery).contains("b plain.txt") { indexedAt = clock.now }
            return shownAt != nil && indexedAt != nil
        }
        if let shownAt, let indexedAt {
            #expect(shownAt <= indexedAt + .seconds(3), "the view lags the index by \(shownAt - indexedAt) (indexing took \(indexedAt - start))")
        }

        // Moved to a Trash folder: it leaves the view.
        try FileManager.default.moveItem(at: fixture.url("a Rot.txt"), to: fixture.url(".Trash/a Rot.txt"))
        try await eventually(timeout: .seconds(150), interval: .milliseconds(100), "the trashed file leaves the view") {
            Self.names(removed: log).contains("a Rot.txt")
        }
        #expect(!log.hasEnded, "tag views stay live")

        // Package contents: never with System Files off; with it on, whenever Spotlight has them
        // (it does not index package contents in this location on macOS 26/27).
        #expect(!Self.names(added: log).contains("inner.txt"))
        let indexedInPackage = try await fixture.spotlightPaths(tagQuery).contains("Tool.app/Contents/Resources/inner.txt")
        let withSystemFiles = try await LocalizationOverride.withLanguage("de") { try await fixture.search("", fixture.tagSubPlan(red, systemFiles: true)) }
        #expect(withSystemFiles.contains("Tool.app/Contents/Resources/inner.txt") == indexedInPackage)
        #expect(withSystemFiles.contains("b plain.txt"))
    }

    // MARK: - Names: diacritics and wildcards (SRCH-034, SRCH-036, open issue 10)

    @Test func diacriticFoldingAndWildcardsAgreeWithTheCrawler() async throws {
        let fixture = try SpotlightFixture()
        let pdf = try Fixtures.writePDF(to: fixture.url("resume-temp.pdf"), pages: 1)
        #expect(pdf.lastPathComponent == "resume-temp.pdf")
        try fixture.rename("resume-temp.pdf", to: "Re\u{301}sume\u{301}.pdf") // NFD, as older volumes store it
        try fixture.write("Gr\u{FC}n eins.txt")
        try fixture.write("Gru\u{308}n zwei.txt")
        try fixture.write("Grun.txt")
        try fixture.write("Caf\u{E9}.txt")
        for name in ["report01.docx", "report1.docx", "myreport01.docx", "alpha.txt", "data.txt"] { try fixture.write(name) }
        try Fixtures.writePDF(to: fixture.url("Apfel.pdf"), pages: 1)
        try Fixtures.writePDF(to: fixture.url("banana.pdf"), pages: 1)
        let resume = "R\u{E9}sum\u{E9}.pdf"
        let all: Set<String> = [resume, "Gr\u{FC}n eins.txt", "Gr\u{FC}n zwei.txt", "Grun.txt", "Caf\u{E9}.txt", "report01.docx", "report1.docx",
                                "myreport01.docx", "alpha.txt", "data.txt", "Apfel.pdf", "banana.pdf"]
        try await fixture.index(all)
        let spotlight = fixture.spotlightSubPlan()
        let crawler = fixture.crawlerSubPlan()

        // SRCH-034: "resume" finds the NFD "Résumé.pdf" in both paths, not with diacritics distinguished.
        #expect(try await fixture.search("resume", spotlight) == [resume])
        #expect(try await fixture.search("resume", crawler) == [resume])
        var distinguishing = SearchSettings()
        distinguishing.distinguishesDiacritics = true
        #expect(try await fixture.search("resume", spotlight, settings: distinguishing).isEmpty)
        #expect(try await fixture.search("resume", crawler, settings: distinguishing).isEmpty)
        #expect(try await fixture.search("cafe", spotlight) == ["Caf\u{E9}.txt"])

        // Open issue 10: "grün" matches NFC and NFD names and, through the base-letter variant
        // of the compiler, "Grun"; the crawler agrees.
        let green: Set<String> = ["Gr\u{FC}n eins.txt", "Gr\u{FC}n zwei.txt", "Grun.txt"]
        #expect(try await fixture.search("gr\u{FC}n", spotlight) == green)
        #expect(try await fixture.search("gr\u{FC}n", crawler) == green)
        #expect(try await fixture.search("grun", crawler) == green)
        let plain = try await fixture.search("grun", spotlight)
        #expect(plain.contains("Grun.txt"))
        withKnownIssue("Spotlight's d modifier keeps ü: \"grun\" misses \"Grün\" in indexed scopes (documented difference, open issue 10)", isIntermittent: true) {
            #expect(plain == green)
        }

        // SRCH-036: wildcards return identical sets in both paths.
        let wildcards: [(String, Set<String>)] = [
            ("*.pdf", [resume, "Apfel.pdf", "banana.pdf"]),
            ("report??.docx", ["report01.docx"]),
            ("a*", ["alpha.txt", "Apfel.pdf"]),
        ]
        for (query, expected) in wildcards {
            #expect(try await fixture.search(query, spotlight) == expected, "\(query) in Spotlight")
            #expect(try await fixture.search(query, crawler) == expected, "\(query) in the crawler")
        }
        // Spotlight treats `?` literally and matches an inner `*` unreliably ("report*.docx" finds
        // nothing on macOS 27), which is why wildcard terms are candidate filters on their longest
        // literal segment, here `*report*`.
        let literalQuestionMarks = try await fixture.spotlightPaths(#"(kMDItemFSName == "report??.docx"cd)"#)
        #expect(literalQuestionMarks.isEmpty)
        let candidates = try await fixture.spotlightPaths(#"(kMDItemFSName == "*report*"cd)"#)
        #expect(candidates == ["report01.docx", "report1.docx", "myreport01.docx"])
    }

    // MARK: - Tags, contents and scopes (SRCH-034, SRCH-011, SRCH-012)

    @Test func indexedScopesMatchTagsAndContentsAndCurrentFolderOnly() async throws {
        let fixture = try SpotlightFixture()
        try fixture.write("notes.txt", "The zqzebra migrates north.\n")
        try fixture.write("plain.txt", tags: ["Zqzebra"])
        try fixture.write("other.txt", "Nothing to see.\n")
        try fixture.write("sub/deep notes.txt", "Another zqzebra herd.\n")
        try await fixture.index(["notes.txt", "plain.txt", "other.txt", "sub/deep notes.txt"])

        // SRCH-034: a file whose name lacks the term but whose tag or contents has it is returned
        // in an indexed scope; a crawl with File Contents off does not read contents.
        let all: Set<String> = ["notes.txt", "plain.txt", "sub/deep notes.txt"]
        #expect(try await fixture.settledSearch("zqzebra", fixture.spotlightSubPlan(), expecting: all) == all)
        let crawled = try await fixture.search("zqzebra", fixture.crawlerSubPlan(contents: false))
        #expect(!crawled.contains("notes.txt") && !crawled.contains("sub/deep notes.txt"))
        // SRCH-011: content: with "Current folder only" returns the direct children only.
        #expect(try await fixture.settledSearch("content:zqzebra", fixture.spotlightSubPlan(recursive: false), expecting: ["notes.txt"]) == ["notes.txt"])
    }

    @Test func thisMacListsAFileOfTheBootVolumeOnce() async throws {
        // SRCH-012: no second hit through /System/Volumes/Data.
        let fixture = try SpotlightFixture()
        let token = "zqthismac" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
        try fixture.write("\(token).txt")
        try await fixture.index(["\(token).txt"])
        let thisMac = SearchSubPlan(backend: .spotlight, spotlightScopes: [.localComputer], volumeRoot: URL(fileURLWithPath: "/"),
                                    matchesContentsForTerms: true, includesSystemFiles: true, parallelism: 1)
        let job = TestSupport.job(token, scope: .thisMac, home: fixture.url)
        var hits: [SearchHit] = []
        try await eventually(timeout: .seconds(60), interval: .milliseconds(500), "This Mac finds the file") {
            let events = try await TestSupport.collect(SpotlightBackend(runner: MetadataQueryRunner()).run(thisMac, job: job))
            hits = TestSupport.hits(in: events)
            return !hits.isEmpty
        }
        #expect(hits.count == 1)
        #expect(hits.map { SearchPaths.path(of: $0.item.url) } == [fixture.path + "/\(token).txt"])
    }

    // MARK: - Properties (SRCH-046, SRCH-053, SRCH-057)

    @Test func pixelWidthAndDateRestrictionsInAnIndexedScope() async throws {
        let fixture = try SpotlightFixture()
        try Fixtures.writeImage(to: fixture.url("wide.png"), width: 4_100, height: 4)
        try Fixtures.writeImage(to: fixture.url("small.png"), width: 100, height: 100)
        let old = try fixture.write("old.txt")
        try fixture.write("new.txt")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let modified = try #require(calendar.date(from: DateComponents(year: 2019, month: 3, day: 15, hour: 12)))
        let created = try #require(calendar.date(from: DateComponents(year: 2018, month: 7, day: 4, hour: 12)))
        try FileManager.default.setAttributes([.creationDate: created, .modificationDate: modified], ofItemAtPath: old.path(percentEncoded: false))
        try await fixture.index(["wide.png", "small.png", "old.txt", "new.txt"])

        let spotlight = fixture.spotlightSubPlan()
        // SRCH-046: a raw Spotlight attribute.
        #expect(try await fixture.settledSearch("kMDItemPixelWidth:>4000", spotlight, expecting: ["wide.png"]) == ["wide.png"])
        // SRCH-053: the date properties of Appendix C (fixture timestamps).
        #expect(try await fixture.settledSearch("datemodified:3/15/2019", spotlight, expecting: ["old.txt"]) == ["old.txt"])
        #expect(try await fixture.settledSearch("datecreated:7/4/2018", spotlight, expecting: ["old.txt"]) == ["old.txt"])
        #expect(try await fixture.search("datemodified:3/15/2019", fixture.crawlerSubPlan()) == ["old.txt"], "both paths agree")
    }

    @Test func tagAndKeywordRestrictions() async throws {
        // SRCH-057: tags:work matches the tags "Work" and "Workshop" and the IPTC keyword
        // "Workflow"; tags:=Work only "Work"; tags:[] items with neither.
        let fixture = try SpotlightFixture()
        try fixture.write("one.txt", tags: ["Work"])
        try fixture.write("two.txt", tags: ["Workshop"])
        try fixture.writeJPEG("three.jpg", keywords: ["Workflow"])
        try fixture.write("four.txt")
        try await fixture.index(["one.txt", "two.txt", "three.jpg", "four.txt"])
        let spotlight = fixture.spotlightSubPlan()
        #expect(try await fixture.settledSearch("tags:work", spotlight, expecting: ["one.txt", "two.txt", "three.jpg"]) == ["one.txt", "two.txt", "three.jpg"])
        #expect(try await fixture.search("tags:=Work", spotlight) == ["one.txt"])
        #expect(try await fixture.search("tags:[]", spotlight) == ["four.txt"])
    }

    // MARK: - Live results (SRCH-028)

    @Test func liveResultsOfAnIndexedScope() async throws {
        // SRCH-028: with live results a new matching file is added (within 3 s of the index
        // having it) and a deleted one is removed.
        let fixture = try SpotlightFixture()
        let first = try fixture.write("zqlive one.txt")
        try fixture.write("unrelated.txt")
        try await fixture.index(["zqlive one.txt", "unrelated.txt"])
        let job = TestSupport.job("zqlive", scope: .folder(fixture.url), home: fixture.url, isLive: true)
        let (log, task) = try await Self.startLive(SpotlightBackend(runner: MetadataQueryRunner()), fixture.spotlightSubPlan(), job: job)
        defer { task.cancel() }
        #expect(Self.names(added: log) == ["zqlive one.txt"])

        let second = try fixture.write("zqlive two.txt")
        try await fixture.importIntoSpotlight([second])
        let clock = ContinuousClock()
        var indexedAt: ContinuousClock.Instant?
        var shownAt: ContinuousClock.Instant?
        try await eventually(timeout: .seconds(150), interval: .milliseconds(100), "the index and the results get the new file") {
            if shownAt == nil, Self.names(added: log).contains("zqlive two.txt") { shownAt = clock.now }
            if indexedAt == nil, try await fixture.spotlightPaths(#"(kMDItemFSName == "zqlive*"cd)"#).contains("zqlive two.txt") { indexedAt = clock.now }
            return shownAt != nil && indexedAt != nil
        }
        if let shownAt, let indexedAt {
            #expect(shownAt <= indexedAt + .seconds(3), "the results lag the index by \(shownAt - indexedAt)")
        }
        try FileManager.default.removeItem(at: first)
        try await eventually(timeout: .seconds(150), interval: .milliseconds(100), "the deleted file leaves the results") {
            Self.names(removed: log).contains("zqlive one.txt")
        }
        #expect(!Self.names(added: log).contains("unrelated.txt"))
    }
}
