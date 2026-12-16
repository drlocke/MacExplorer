import Foundation
import Testing
@testable import ExplorerCore

/// Search URLs and `search-ms:` URIs (SRCH-092, SRCH-098, NAV-050, SEARCH-G011).
@Suite("Search URL codec")
struct SearchURLCodecTests {
    typealias C = SearchURLCodec

    static let documents = URL(fileURLWithPath: "/Users/test/Documents", isDirectory: true)
    static let current = SearchScope(location: .folder(URL(fileURLWithPath: "/Users/test/Current", isDirectory: true)))

    func path(_ location: Location) -> String? {
        switch location {
        case .folder(let url): SearchURLCodec.normalizedPath(url)
        case .search(let request): path(request.scope)
        default: nil
        }
    }

    @Test func decodesTheChecklistExample() throws {
        let decoded = try #require(C.decode("macexplorer://search?q=report%20kind%3Adocument&scope=%2FUsers%2Ftest%2FDocuments"))
        #expect(decoded.query == "report kind:document")
        #expect(decoded.scope?.includesSubfolders == true)
        let location = decoded.location(defaultScope: Self.current)
        guard case .search(let request) = location else {
            Issue.record("expected a search")
            return
        }
        #expect(request.query == "report kind:document")
        #expect(path(request.scope) == "/Users/test/Documents")
        #expect(request.options.includesSubfolders)
    }

    @Test func missingScopeUsesTheDefault() throws {
        let decoded = try #require(C.decode("macexplorer://search?q=report"))
        #expect(decoded.scope == nil)
        #expect(decoded.location(defaultScope: Self.current) == .search(Self.current.request(query: "report")))
        let alias = try #require(C.decode("macexplorer://search?query=report&scope=%2Ftmp"))
        #expect(alias.query == "report")
        #expect(path(alias.location(defaultScope: Self.current)) == "/tmp")
    }

    @Test func recursiveZeroGivesTheOnlyScope() throws {
        let decoded = try #require(C.decode("macexplorer://search?q=x&scope=%2FUsers%2Ftest&recursive=0"))
        #expect(decoded.scope?.includesSubfolders == false)
        guard case .search(let request) = decoded.location(defaultScope: Self.current) else {
            Issue.record("expected a search")
            return
        }
        #expect(!request.options.includesSubfolders)
    }

    @Test func namedScopes() throws {
        #expect(try #require(C.decode("macexplorer://search?q=x&scope=thisMac")).scope == .thisMac)
        #expect(try #require(C.decode("macexplorer://search?q=x&scope=home")).scope == SearchScope(location: .home))
        #expect(try #require(C.decode("macexplorer://search?q=x&scope=shared")).scope == .shared)
        #expect(try #require(C.decode("macexplorer://search?q=x&scope=trash")).scope == SearchScope(location: .trash))
        #expect(try #require(C.decode("macexplorer://search?q=x&scope=gallery")).scope == SearchScope(location: .gallery))
        #expect(try #require(C.decode("macexplorer://search?q=x&scope=THISMAC")).scope == .thisMac)
        #expect(try #require(C.decode("macexplorer://search?q=x&scope=relative")).scope == nil)
    }

    @Test func tagViews() throws {
        let url = try #require(C.url(for: TagRef(name: "Project X", color: .red)))
        #expect(url.absoluteString == "macexplorer://search?tag=Project%20X&color=6")
        let decoded = try #require(C.decode(url.absoluteString))
        #expect(decoded.location(defaultScope: Self.current) == .tag(TagRef(name: "Project X", color: .red)))
        let plain = try #require(C.decode("macexplorer://search?tag=Red"))
        #expect(plain.tag == TagRef(name: "Red"))
        #expect(plain.tag?.color == TagColor.none)
        let refined = try #require(C.decode("macexplorer://search?tag=Red&q=report"))
        #expect(refined.location(defaultScope: Self.current) == .search(SearchScope(location: .tag(TagRef(name: "Red"))).request(query: "report")))
        #expect(C.url(for: Location.tag(TagRef(name: "Rot")))?.absoluteString == "macexplorer://search?tag=Rot")
    }

    @Test func multiFolderSearchesRoundTrip() throws {
        // SRCH-013 Search Again In ▸ Custom… with several folders.
        let pictures = URL(fileURLWithPath: "/Users/test/Pictures", isDirectory: true)
        let usb = URL(fileURLWithPath: "/Volumes/USB/A & B", isDirectory: true)
        let scope = SearchScope.roots([Self.documents, pictures, usb, Self.documents])
        #expect(scope.isMultiRoot && scope.roots == [Self.documents, pictures, usb])
        #expect(scope.location == .folder(Self.documents))
        let request = scope.request(query: "report")
        #expect(request.isMultiRoot && request.searchedFolders == [Self.documents, pictures, usb])
        let url = try #require(C.url(for: request))
        #expect(url.absoluteString == "macexplorer://search?q=report&scope=%2FUsers%2Ftest%2FDocuments&root=%2FUsers%2Ftest%2FPictures&root=%2FVolumes%2FUSB%2FA%20%26%20B")
        let decoded = try #require(C.decode(url.absoluteString))
        #expect(decoded.scope?.roots.map(\.path) == [Self.documents, pictures, usb].map(\.path))
        #expect(decoded.location(defaultScope: Self.current) == .search(request))
        // One folder is an ordinary folder scope; none is This Mac.
        #expect(SearchScope.roots([pictures]) == SearchScope(location: .folder(pictures)))
        #expect(SearchScope.roots([]) == .thisMac)
    }

    @Test func finderSmartFoldersKeepTheirRawQuery() throws {
        // SRCH-090, SRCH-091: a Finder .savedSearch runs its RawQuery in its SearchScopes.
        let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
        let raw = #"(kMDItemFSName == "*.pdf"c) && (kMDItemContentModificationDate >= $time.today(-7))"#
        let computer = SearchRequest.finderSmartFolder(rawQuery: raw, searchScopes: ["kMDQueryScopeComputer"], homeDirectory: home)
        #expect(computer.scope == .thisMac && computer.rawSpotlightQuery == raw && computer.query == raw)
        let inHome = SearchRequest.finderSmartFolder(rawQuery: raw, searchScopes: ["kMDQueryScopeHome"], homeDirectory: home)
        #expect(inHome.scope == .folder(home))
        let folders = SearchRequest.finderSmartFolder(rawQuery: raw, searchScopes: ["/Users/test/Documents", "file:///Volumes/USB/", "junk"],
                                                     homeDirectory: home)
        #expect(folders.isMultiRoot && folders.roots.map(\.path) == ["/Users/test/Documents", "/Volumes/USB"])
        #expect(SearchRequest.finderSmartFolder(rawQuery: raw, searchScopes: [], homeDirectory: home).scope == .thisMac)
        #expect(SearchRequest.finderSmartFolder(rawQuery: raw, searchScopes: ["kMDQueryScopeNetwork"], homeDirectory: home).scope == .network)
        // The raw query survives the search URL and the session coding.
        let url = try #require(C.url(for: computer))
        let decoded = try #require(C.decode(url.absoluteString))
        #expect(decoded.rawSpotlightQuery == raw)
        #expect(decoded.location(defaultScope: Self.current) == .search(computer))
        let coded = try JSONDecoder().decode(SearchRequest.self, from: try JSONEncoder().encode(computer))
        #expect(coded == computer)
        // AQS searches have none.
        #expect(C.decode("macexplorer://search?q=report")?.rawSpotlightQuery == nil)
    }

    @Test func encodingUsesOnlyUnreservedCharacters() throws {
        let request = SearchRequest(query: "a&b=c+d/e #f ü", scope: .folder(Self.documents))
        let url = try #require(C.url(for: request))
        #expect(url.absoluteString == "macexplorer://search?q=a%26b%3Dc%2Bd%2Fe%20%23f%20%C3%BC&scope=%2FUsers%2Ftest%2FDocuments")
        let decoded = try #require(C.decode(url.absoluteString))
        #expect(decoded.query == "a&b=c+d/e #f ü")
    }

    @Test func roundTripsFiftyGeneratedRequests() throws {
        let queries = ["report", "kind:document", "größe:groß", "\"annual report\"", "日本語 テスト", "emoji 😀 file", "a&b", "x=1", "tags:(red blue)",
                       "Café Menü", "datemodified:this week", "-draft", "size:5kb..10kb", "name:~\"Mic?osoft W*d\"", "Ω≈ç√", "100%", "a+b", ""]
        let scopes: [SearchScope] = [
            SearchScope(location: .folder(URL(fileURLWithPath: "/Users/test/Documents", isDirectory: true))),
            SearchScope(location: .folder(URL(fileURLWithPath: "/Users/test/Dokumente mit Ümläut", isDirectory: true)), includesSubfolders: false),
            SearchScope(location: .folder(URL(fileURLWithPath: "/Volumes/USB/Q1:Q2 Folder", isDirectory: true))),
            .thisMac, .shared, SearchScope(location: .home), SearchScope(location: .trash), SearchScope(location: .gallery),
            SearchScope(location: .library(.documents)),
            SearchScope(location: .archive(archiveURL: URL(fileURLWithPath: "/Users/test/a b.zip"), innerPath: "docs/sub")),
            SearchScope(location: .tag(TagRef(name: "Grün", color: .green))),
            SearchScope(location: .special(.applications)),
        ]
        var count = 0
        for query in queries {
            for scope in scopes {
                var options = SearchOptions()
                options.includesFileContents = count % 3 == 0
                options.includesSystemFiles = count % 5 == 0
                options.includesHiddenItems = count % 7 == 0
                options.usesIndex = count % 11 != 0
                options.includesArchives = count % 13 == 0
                let request = scope.request(query: query, options: options)
                let url = try #require(C.url(for: request), "\(request)")
                let decoded = try #require(C.decode(url.absoluteString), "\(url)")
                let location = decoded.location(defaultScope: Self.current, options: SearchOptions())
                guard case .search(let result) = location else {
                    if case .tag = scope.location, query.isEmpty, case .tag = location { count += 1; continue }
                    Issue.record("\(url) did not decode to a search")
                    continue
                }
                #expect(result.query == query.precomposedStringWithCanonicalMapping, "\(url)")
                #expect(result.options == request.options, "\(url)")
                switch (result.scope, request.scope) {
                case (.folder(let lhs), .folder(let rhs)):
                    #expect(C.normalizedPath(lhs) == C.normalizedPath(rhs), "\(url)")
                case (.archive(let lhs, let lhsInner), .archive(let rhs, let rhsInner)):
                    #expect(C.normalizedPath(lhs) == C.normalizedPath(rhs))
                    #expect(lhsInner == rhsInner)
                default:
                    #expect(result.scope == request.scope, "\(url)")
                }
                count += 1
            }
        }
        #expect(count >= 50)
    }

    @Test func unencodableLocations() {
        #expect(C.url(for: SearchRequest(query: "x", scope: .libraries)) == nil)
        #expect(C.url(for: SearchRequest(query: "x", scope: .networkHost(NetworkHost(name: "NAS")))) == nil)
        #expect(C.url(for: Location.home) == nil)
        #expect(C.decode("https://example.com/search?q=x") == nil)
        #expect(C.decode("macexplorer://open?path=/tmp") == nil)
    }

    // MARK: search-ms: (SRCH-092, NAV-050, SRCH-098)

    @Test func windowsPathThatCannotBeMappedUsesTheCurrentFolder() throws {
        let decoded = try #require(C.decode("search-ms:query=report&crumb=location:C%3A%5CUsers%5Canna%5CDocuments"))
        #expect(decoded.query == "report")
        #expect(decoded.scope == nil)
        #expect(decoded.location(defaultScope: Self.current) == .search(Self.current.request(query: "report")))
    }

    @Test func windowsPathMapper() throws {
        let decoded = try #require(C.decode("search-ms:query=report&crumb=location:C:%5CUsers,nonrecursive") { path in
            path == "C:\\Users" ? URL(fileURLWithPath: "/Users", isDirectory: true) : nil
        })
        #expect(decoded.scope.map { C.normalizedPath($0.location.folderURL ?? URL(fileURLWithPath: "/x")) } == "/Users")
        #expect(decoded.scope?.includesSubfolders == false)
    }

    @Test func otherCrumbsBecomeTerms() throws {
        let decoded = try #require(C.decode("search-ms:query=report&crumb=kind:picture&crumb=System.Author:Anna%20Lee&displayname=My%20Search&stackedby=System.Author&syntax=nqs"))
        #expect(decoded.query == "report kind:picture System.Author:\"Anna Lee\"")
        #expect(decoded.displayName == "My Search")
        #expect(decoded.groupBy == .authors)
        #expect(decoded.isNaturalLanguage)
        let parsed = LanguageFixtures.parser().parse(decoded.query)
        #expect(parsed.description == "AND(\"report\", kind=kind(picture), authors$<'Anna Lee')")
    }

    @Test func stackedByMapsToGroupBy() throws {
        #expect(try #require(C.decode("search-ms:query=x&stackedby=System.Kind")).groupBy == .kind)
        #expect(try #require(C.decode("search-ms:query=x&stackedby=System.DateModified")).groupBy == .dateModified)
        #expect(try #require(C.decode("search-ms:query=x&stackedby=System.Unknown")).groupBy == nil)
        #expect(try #require(C.decode("search-ms:query=x")).isNaturalLanguage == false)
    }
}
