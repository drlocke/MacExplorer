import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSearch

/// Relevance order (SRCH-025) and the result filter (SRCH-031, SRCH-010, SRCH-011, SRCH-018, SRCH-067).
struct RelevanceScorerTests {
    func item(_ name: String, modified: Date? = nil, folder: Bool = false) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/Users/alex/Documents/" + name), kind: folder ? .folder : .file, dateModified: modified)
    }

    @Test func tiersFollowTheSpecifiedOrder() {
        // CHECK SRCH-025: exact > prefix > word prefix > substring > contents only.
        let scorer = RelevanceScorer(query: TestSupport.parse("report"))
        let exact = scorer.score(item("report"), matchedIn: [.name])
        let prefix = scorer.score(item("report-2024.pdf"), matchedIn: [.name])
        let word = scorer.score(item("annual report.pdf"), matchedIn: [.name])
        let substring = scorer.score(item("myreport.txt"), matchedIn: [.name])
        let content = scorer.score(item("notes.txt"), matchedIn: [.contents])
        #expect(exact == 1_000)
        #expect(exact > prefix && prefix > word && word > substring && substring > content)
        #expect(scorer.score(item("report.pdf"), matchedIn: [.name]) == RelevanceScorer.Tier.exactStem)
    }

    @Test func propertyMatchesRankAboveContentMatches() {
        let scorer = RelevanceScorer(query: TestSupport.parse("budget"))
        let property = scorer.score(item("q1.xlsx"), matchedIn: [.property])
        let tags = scorer.score(item("q2.xlsx"), matchedIn: [.tags])
        let content = scorer.score(item("q3.xlsx"), matchedIn: [.contents], contentRelevance: 1)
        #expect(property == RelevanceScorer.Tier.property && tags == property)
        #expect(content < property)
        #expect(content == RelevanceScorer.Tier.contentBase + RelevanceScorer.Tier.contentRange)
        #expect(scorer.score(item("q4.xlsx"), matchedIn: [.contents], contentRelevance: 0) == RelevanceScorer.Tier.contentBase)
    }

    @Test func typedOrderEarnsABonus() {
        let scorer = RelevanceScorer(query: TestSupport.parse("annual report"))
        let ordered = scorer.score(item("annual report.pdf"), matchedIn: [.name])
        let reversed = scorer.score(item("report annual.pdf"), matchedIn: [.name])
        #expect(ordered > reversed)
        #expect(ordered < 1_000)
    }

    @Test func fuzzyAndWildcardScores() {
        #expect(RelevanceScorer(query: TestSupport.parse("reprot")).score(item("report.docx"), matchedIn: [.name], isFuzzy: true) == RelevanceScorer.Tier.fuzzy)
        #expect(RelevanceScorer(query: TestSupport.parse("*.pdf")).score(item("a.pdf"), matchedIn: [.name]) == RelevanceScorer.Tier.wildcardName)
        #expect(RelevanceScorer(query: TestSupport.parse("kind:picture")).score(item("a.png"), matchedIn: [.property]) == RelevanceScorer.Tier.property)
    }

    @Test func colonTermsScoreAgainstDisplayNames() {
        // NAV-G006
        let scorer = RelevanceScorer(query: TestSupport.parse("AC:DC"))
        let file = FileItem(url: URL(fileURLWithPath: "/x/AC:DC.txt"), displayName: "AC/DC.txt", kind: .file)
        #expect(scorer.score(file, matchedIn: [.name]) == RelevanceScorer.Tier.exactStem)
    }

    @Test func relevanceOrderBreaksTiesByDateThenName() {
        let old = SearchHit(item: item("b", modified: Date(timeIntervalSince1970: 1)), sources: [.crawler], rank: 500)
        let new = SearchHit(item: item("c", modified: Date(timeIntervalSince1970: 2)), sources: [.crawler], rank: 500)
        let best = SearchHit(item: item("a", modified: Date(timeIntervalSince1970: 0)), sources: [.crawler], rank: 900)
        let sameDate = SearchHit(item: item("a2", modified: Date(timeIntervalSince1970: 2)), sources: [.crawler], rank: 500)
        #expect(RelevanceScorer.sorted([old, new, best, sameDate]).map(\.item.name) == ["a", "a2", "c", "b"])
    }
}

struct ResultFilterTests {
    let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)

    func file(_ path: String, flags: ItemFlags = []) -> FileItem {
        FileItem(url: URL(fileURLWithPath: path), kind: .file, flags: flags)
    }

    @Test func hiddenItemsOnlyWhileShown() {
        // SRCH-031: dot files, UF_HIDDEN and items inside hidden folders.
        let filter = ResultFilter(homeDirectory: home, roots: [home])
        #expect(!filter.accepts(file("/Users/alex/.hidden-report.txt")))
        #expect(!filter.accepts(file("/Users/alex/report.txt", flags: .hidden)))
        #expect(!filter.accepts(file("/Users/alex/.config/report.txt")))
        #expect(filter.accepts(file("/Users/alex/report.txt")))
        var shown = filter
        shown.showsHiddenItems = true
        #expect(shown.accepts(file("/Users/alex/.hidden-report.txt")))
        #expect(shown.accepts(file("/Users/alex/.config/report.txt")))
    }

    @Test func aSearchInsideAHiddenFolderFindsItsItems() {
        let filter = ResultFilter(homeDirectory: home, roots: [URL(fileURLWithPath: "/Users/alex/.config", isDirectory: true)])
        #expect(filter.accepts(file("/Users/alex/.config/app/report.txt")))
        #expect(!filter.accepts(file("/Users/alex/.config/.cache/report.txt")))
    }

    @Test func packageContentsOnlyWithSystemFiles() {
        // SRCH-010, SRCH-067
        var filter = ResultFilter(includesSystemFiles: false, homeDirectory: home, roots: [home])
        #expect(!filter.accepts(file("/Users/alex/Tool.app/Contents/Info.plist")))
        #expect(filter.accepts(FileItem(url: URL(fileURLWithPath: "/Users/alex/Tool.app"), kind: .package)))
        filter.includesSystemFiles = true
        #expect(filter.accepts(file("/Users/alex/Tool.app/Contents/Info.plist")))
        let insidePackage = ResultFilter(includesSystemFiles: false, homeDirectory: home, roots: [URL(fileURLWithPath: "/Users/alex/Tool.app", isDirectory: true)])
        #expect(insidePackage.accepts(file("/Users/alex/Tool.app/Contents/Info.plist")))
    }

    @Test func systemFoldersAreSkippedWhileSystemFilesAreOff() {
        let folders = SearchPaths.systemFolders(volumeRoot: "/", homeDirectory: home)
        let filter = ResultFilter(includesSystemFiles: false, homeDirectory: home, roots: [URL(fileURLWithPath: "/", isDirectory: true)], systemFolders: folders)
        #expect(!filter.accepts(file("/Library/Fonts/a.ttf")))
        #expect(!filter.accepts(file("/Users/alex/Library/Mail/a.emlx")))
        #expect(filter.accepts(FileItem(url: URL(fileURLWithPath: "/Library"), kind: .folder)))
        #expect(filter.accepts(file("/Users/alex/Documents/a.txt")))
        let inside = ResultFilter(includesSystemFiles: false, homeDirectory: home, roots: [URL(fileURLWithPath: "/Library/Fonts", isDirectory: true)], systemFolders: folders)
        #expect(inside.accepts(file("/Library/Fonts/a.ttf")))
    }

    @Test func trashItemsOnlyInTrashSearches() {
        // SRCH-018, SEARCH-G007
        let filter = ResultFilter(homeDirectory: home, roots: [URL(fileURLWithPath: "/", isDirectory: true)])
        #expect(!filter.accepts(file("/Users/alex/.Trash/old.txt")))
        #expect(!filter.accepts(file("/Volumes/USB/.Trashes/501/old.txt")))
        var shown = filter
        shown.showsHiddenItems = true
        #expect(!shown.accepts(file("/Users/alex/.Trash/old.txt")))
        let trash = ResultFilter(showsHiddenItems: true, searchesTrash: true, homeDirectory: home, roots: [home.appending(path: ".Trash")])
        #expect(trash.accepts(file("/Users/alex/.Trash/old.txt")))
    }

    @Test func directChildrenOnly() {
        // SRCH-011
        let filter = ResultFilter(homeDirectory: home, roots: [URL(fileURLWithPath: "/Users/alex/Documents", isDirectory: true)], directChildrenOnly: true)
        #expect(filter.accepts(file("/Users/alex/Documents/a.txt")))
        #expect(!filter.accepts(file("/Users/alex/Documents/sub/a.txt")))
    }

    @Test func firmlinkedPathsAreJudgedCanonically() {
        let filter = ResultFilter(homeDirectory: home, roots: [home], directChildrenOnly: true)
        #expect(filter.accepts(file("/System/Volumes/Data/Users/alex/a.txt")))
    }

    @Test func archiveEntriesInHiddenFoldersAreHidden() {
        let entry = FileItem(url: URL(fileURLWithPath: "/x/a.zip"), name: "b.txt", kind: .archiveEntry, archivePath: ".git/b.txt")
        #expect(ResultFilter.isHidden(entry))
        #expect(!ResultFilter.isHidden(FileItem(url: URL(fileURLWithPath: "/x/a.zip"), name: "b.txt", kind: .archiveEntry, archivePath: "docs/b.txt")))
    }
}

struct SearchPathsTests {
    @Test func firmlinkedDataVolumePathsAreCanonical() {
        // SRCH-012: items reached through /System/Volumes/Data appear once.
        #expect(SearchPaths.canonicalPath("/System/Volumes/Data/Users/alex/a.txt") == "/Users/alex/a.txt")
        #expect(SearchPaths.canonicalPath("/System/Volumes/Data/Applications/Safari.app") == "/Applications/Safari.app")
        #expect(SearchPaths.canonicalPath("/System/Volumes/Data/private/var/x") == "/private/var/x")
        #expect(SearchPaths.canonicalPath("/System/Volumes/Data/.Spotlight-V100") == "/System/Volumes/Data/.Spotlight-V100")
        #expect(SearchPaths.canonicalPath("/Users/alex/") == "/Users/alex")
        #expect(SearchPaths.canonicalPath("") == "/")
        #expect(SearchPaths.path(of: URL(fileURLWithPath: "/Volumes/USB", isDirectory: true)) == "/Volumes/USB")
    }

    @Test func pathContainment() {
        #expect(SearchPaths.isPath("/a/b", inside: "/a"))
        #expect(SearchPaths.isPath("/a", inside: "/a/"))
        #expect(!SearchPaths.isPath("/ab", inside: "/a"))
        #expect(SearchPaths.isPath("/anything", inside: "/"))
    }

    @Test func packagesTrashAndHiddenComponents() {
        #expect(SearchPaths.isInsidePackage("/Applications/Safari.app/Contents/Info.plist"))
        #expect(!SearchPaths.isInsidePackage("/Applications/Safari.app"))
        #expect(SearchPaths.isInTrash("/Users/alex/.Trash/a", homeDirectory: URL(fileURLWithPath: "/Users/alex")))
        #expect(SearchPaths.isInTrash("/Volumes/USB/.Trashes/501/a", homeDirectory: URL(fileURLWithPath: "/Users/alex")))
        #expect(!SearchPaths.isInTrash("/Users/alex/Trash/a", homeDirectory: URL(fileURLWithPath: "/Users/alex")))
        #expect(SearchPaths.hasHiddenComponent("/Users/alex/.config/a"))
    }

    @Test func systemFoldersOfAVolume() {
        let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
        #expect(SearchPaths.systemFolders(volumeRoot: "/", homeDirectory: home) == ["/System", "/Library", "/usr", "/bin", "/sbin", "/private", "/opt", "/Users/alex/Library"])
        #expect(SearchPaths.systemFolders(volumeRoot: "/Volumes/USB/", homeDirectory: home).first == "/Volumes/USB/System")
    }
}
