import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerSearch

/// A fetcher that records requests and returns a fixed response.
final class FakeHTTPFetcher: HTTPFetching, Sendable {
    private let state: Mutex<(response: (data: Data, status: Int), urls: [URL])>

    init(body: String = "", status: Int = 200) {
        state = Mutex(((Data(body.utf8), status), []))
    }

    var requestedURLs: [URL] { state.withLock { $0.urls } }

    func fetch(_ url: URL) async throws -> (data: Data, status: Int) {
        state.withLock { state in
            state.urls.append(url)
            return state.response
        }
    }
}

/// Search connectors and federated search (SRCH-094).
@Suite(.timeLimit(.minutes(3)))
struct OpenSearchProviderTests {
    static let description = """
    <?xml version="1.0" encoding="UTF-8"?>
    <OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
      <ShortName> Example Docs </ShortName>
      <Description>Searches the example documentation.</Description>
      <Url type="text/html" template="https://docs.example.com/find?q={searchTerms}"/>
      <Url type="application/atom+xml" template="https://docs.example.com/atom?q={searchTerms}"/>
      <Url type="application/rss+xml" template="https://docs.example.com/rss?q={searchTerms}&amp;n={count}&amp;start={startIndex?}&amp;lang={language}"/>
    </OpenSearchDescription>
    """

    static let rss = """
    <?xml version="1.0"?>
    <rss version="2.0"><channel><title>Results</title>
      <item><title>Annual report 2024</title><link>https://docs.example.com/reports/2024</link>
        <pubDate>Tue, 16 Jun 2026 10:30:00 +0000</pubDate><description>&lt;b&gt;Revenue&lt;/b&gt; grew</description></item>
      <item><title></title><link>https://docs.example.com/untitled</link></item>
      <item><title>Script</title><link>javascript:alert(1)</link></item>
      <item><title>Local</title><link>file:///etc/hosts</link></item>
    </channel></rss>
    """

    static let atom = """
    <?xml version="1.0" encoding="utf-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom"><title>Results</title>
      <entry><title>Budget plan</title><link rel="alternate" href="https://intranet.example.org/budget"/><link rel="edit" href="https://intranet.example.org/edit"/>
        <updated>2026-06-15T08:00:00Z</updated><summary>Plan for 2027</summary></entry>
    </feed>
    """

    func connector() throws -> OpenSearchConnector {
        try OpenSearchProvider.connector(fromDescription: Data(Self.description.utf8))
    }

    @Test func descriptionsPreferRSSOverAtomAndIgnoreHTMLTemplates() throws {
        let connector = try connector()
        #expect(connector.shortName == "Example Docs")
        #expect(connector.description == "Searches the example documentation.")
        #expect(connector.resultType == "application/rss+xml")
        #expect(connector.template.hasPrefix("https://docs.example.com/rss?q={searchTerms}"))
        let atomOnly = Self.description.replacingOccurrences(of: #"<Url type="application/rss+xml""#, with: #"<Url type="text/plain""#)
        #expect(try OpenSearchProvider.connector(fromDescription: Data(atomOnly.utf8)).resultType == "application/atom+xml")
    }

    @Test func invalidDescriptionsAreRejected() {
        let htmlOnly = #"<OpenSearchDescription><ShortName>Web</ShortName><Url type="text/html" template="https://x.example/?q={searchTerms}"/></OpenSearchDescription>"#
        #expect(throws: OpenSearchProvider.ProviderError.noResultTemplate) { try OpenSearchProvider.connector(fromDescription: Data(htmlOnly.utf8)) }
        let unnamed = #"<OpenSearchDescription><Url type="application/rss+xml" template="https://x.example/?q={searchTerms}"/></OpenSearchDescription>"#
        #expect(throws: OpenSearchProvider.ProviderError.invalidDescription) { try OpenSearchProvider.connector(fromDescription: Data(unnamed.utf8)) }
        #expect(throws: OpenSearchProvider.ProviderError.invalidDescription) { try OpenSearchProvider.connector(fromDescription: Data("not xml".utf8)) }
    }

    @Test func externalEntitiesAreNotResolved() throws {
        let directory = try TemporaryDirectory()
        let secret = try directory.createFile("secret.txt", contents: "TOP-SECRET")
        let hostile = """
        <?xml version="1.0"?><!DOCTYPE d [<!ENTITY leak SYSTEM "\(secret.absoluteString)">]>
        <OpenSearchDescription><ShortName>A&leak;</ShortName><Url type="application/rss+xml" template="https://x.example/?q={searchTerms}"/></OpenSearchDescription>
        """
        let connector = try? OpenSearchProvider.connector(fromDescription: Data(hostile.utf8))
        #expect(connector?.shortName.contains("TOP-SECRET") != true)
    }

    @Test func requestURLsEncodeTheQueryAndFillParameters() throws {
        let url = try #require(OpenSearchProvider.requestURL(for: try connector(), query: "annual report & taxes/2024?"))
        #expect(url.absoluteString == "https://docs.example.com/rss?q=annual%20report%20%26%20taxes%2F2024%3F&n=20&start=&lang=*")
        let german = try #require(OpenSearchProvider.requestURL(for: try connector(), query: "Größe=1+1"))
        #expect(german.absoluteString.hasPrefix("https://docs.example.com/rss?q=Gr%C3%B6%C3%9Fe%3D1%2B1&"))
    }

    @Test func rssItemsBecomeLinkItems() throws {
        let results = OpenSearchProvider.results(fromFeed: Data(Self.rss.utf8))
        #expect(results.count == 2)
        let first = try #require(results.first)
        #expect(first.title == "Annual report 2024")
        #expect(first.url.absoluteString == "https://docs.example.com/reports/2024")
        #expect(first.date == Date(timeIntervalSince1970: 1_781_605_800))
        #expect(first.summary == "Revenue grew")
        #expect(first.host == "docs.example.com")
        #expect(results[1].title == "https://docs.example.com/untitled")
        let item = OpenSearchProvider.item(for: first)
        #expect(item.kind == .virtual)
        #expect(item.name == "Annual report 2024")
        #expect(item.dateModified == first.date)
        #expect(item.extra[.location] == .string("docs.example.com"))
        #expect(item.id.rawValue == "opensearch:https://docs.example.com/reports/2024")
    }

    @Test func atomEntriesUseTheAlternateLink() throws {
        let results = OpenSearchProvider.results(fromFeed: Data(Self.atom.utf8))
        let entry = try #require(results.first)
        #expect(results.count == 1)
        #expect(entry.title == "Budget plan")
        #expect(entry.url.absoluteString == "https://intranet.example.org/budget")
        #expect(entry.date == Date(timeIntervalSince1970: 1_781_510_400))
        #expect(entry.summary == "Plan for 2027")
        #expect(OpenSearchProvider.results(fromFeed: Data("<html>".utf8)).isEmpty)
    }

    @Test func theNetworkIsUsedOnlyWhenAConnectorRuns() async throws {
        let fetcher = FakeHTTPFetcher(body: Self.rss)
        let provider = OpenSearchProvider(fetcher: fetcher)
        var list = OpenSearchConnectorList()
        list.add(try connector())
        #expect(fetcher.requestedURLs.isEmpty)
        let results = try await provider.search("report", with: try #require(list.connectors.first))
        #expect(results.map(\.title) == ["Annual report 2024", "https://docs.example.com/untitled"])
        #expect(fetcher.requestedURLs.map(\.absoluteString) == ["https://docs.example.com/rss?q=report&n=20&start=&lang=*"])
    }

    @Test func httpErrorsAreReported() async throws {
        let provider = OpenSearchProvider(fetcher: FakeHTTPFetcher(body: "", status: 503))
        await #expect(throws: OpenSearchProvider.ProviderError.httpStatus(503)) {
            try await provider.search("x", with: try connector())
        }
    }

    @Test func connectorListsReplaceByTemplateRemoveAndPersist() throws {
        var list = OpenSearchConnectorList()
        let first = try connector()
        list.add(first)
        var renamed = try connector()
        renamed.shortName = "Docs"
        list.add(renamed)
        #expect(list.connectors.map(\.shortName) == ["Docs"])
        list.add(OpenSearchConnector(shortName: "Other", template: "https://other.example/?q={searchTerms}"))
        let data = try JSONEncoder().encode(list)
        #expect(try JSONDecoder().decode(OpenSearchConnectorList.self, from: data) == list)
        list.remove(renamed.id)
        #expect(list.connectors.map(\.shortName) == ["Other"])
    }

    @Test func removeTitlesAreLocalized() throws {
        let connector = try connector()
        #expect(LocalizationOverride.withLanguage("en") { connector.removeTitle } == "Remove “Example Docs”")
        #expect(LocalizationOverride.withLanguage("de") { connector.removeTitle } == "„Example Docs“ entfernen")
    }

    @Test func connectorsRunAgainstALocalHTTPServer() async throws {
        let rss = Data(Self.rss.utf8)
        guard let server = await LoopbackHTTPServer.start({ target in
            target.hasPrefix("/search")
                ? .init(status: 200, contentType: "application/rss+xml", body: rss)
                : .init(status: 404, contentType: "text/plain", body: Data())
        }) else {
            // No loopback listener in this environment; the fake-fetcher tests cover the logic.
            return
        }
        let connector = OpenSearchConnector(shortName: "Local", template: server.baseURL + "/search?q={searchTerms}&count={count}")
        let provider = OpenSearchProvider(fetcher: URLSessionFetcher(timeout: 10))
        #expect(server.requestTargets.isEmpty)
        let results = try await provider.search("annual report", with: connector)
        #expect(results.first?.title == "Annual report 2024")
        #expect(server.requestTargets == ["/search?q=annual%20report&count=20"])
        let missing = OpenSearchConnector(shortName: "Missing", template: server.baseURL + "/nothing?q={searchTerms}")
        await #expect(throws: OpenSearchProvider.ProviderError.httpStatus(404)) {
            try await provider.search("x", with: missing)
        }
    }
}
