import ExplorerCore
import Foundation

/// A search connector added from an OpenSearch description (`.osdx`, SRCH-094): Core's
/// ``SearchConnector``, which ExplorerStores' `SearchConnectorStore` persists.
public typealias OpenSearchConnector = SearchConnector

extension SearchConnector {
    /// "Remove “<name>”" / „„<Name>“ entfernen“ (the ⌥ item under Search Again In).
    public var removeTitle: String { loc("search.ui.connector.remove \(shortName)") }
}

/// One web result of a connector ("link item": Name, Date, Location = host).
public struct OpenSearchResult: Sendable, Hashable {
    /// The item title (Name column).
    public var title: String
    /// The link (opened in the default browser).
    public var url: URL
    /// The publication or update date.
    public var date: Date?
    /// The description without markup.
    public var summary: String?

    /// Creates a result.
    public init(title: String, url: URL, date: Date? = nil, summary: String? = nil) {
        self.title = title
        self.url = url
        self.date = date
        self.summary = summary
    }

    /// The host shown in the Location column.
    public var host: String { url.host() ?? url.absoluteString }
}

/// Fetches a URL (production: `URLSession`; tests inject a fake or use a loopback server).
public protocol HTTPFetching: Sendable {
    /// The body and HTTP status of a GET request.
    func fetch(_ url: URL) async throws -> (data: Data, status: Int)
}

/// `URLSession` without cookies or caches beyond the request.
public struct URLSessionFetcher: HTTPFetching {
    let session: URLSession

    /// - Parameter timeout: the request timeout in seconds.
    public init(timeout: TimeInterval = 20) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration)
    }

    /// Fetches `url` with an ephemeral session.
    public func fetch(_ url: URL) async throws -> (data: Data, status: Int) {
        let (data, response) = try await session.data(from: url)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 200)
    }
}

/// Search connectors and federated search (SRCH-094, P2).
///
/// Off by default: only connectors the user adds exist, and the network is used only when the
/// user runs one (plan §4.10). The user's connectors are kept by ExplorerStores'
/// `SearchConnectorStore`; web results are links, not files.
public struct OpenSearchProvider: Sendable {
    /// Performs the requests.
    public let fetcher: any HTTPFetching

    /// Creates a provider.
    public init(fetcher: any HTTPFetching = URLSessionFetcher()) {
        self.fetcher = fetcher
    }

    /// Why a connector could not be added or run.
    public enum ProviderError: Error, Hashable {
        /// The description has no RSS or Atom URL template.
        case noResultTemplate
        case invalidDescription
        case httpStatus(Int)
    }

    /// Parses an OpenSearch description document.
    public static func connector(fromDescription data: Data) throws -> OpenSearchConnector {
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        let delegate = DescriptionParser()
        parser.delegate = delegate
        guard parser.parse(), let shortName = delegate.shortName?.trimmingCharacters(in: .whitespacesAndNewlines), !shortName.isEmpty else {
            throw ProviderError.invalidDescription
        }
        let preferred = delegate.templates.first { $0.type == "application/rss+xml" } ?? delegate.templates.first { $0.type == "application/atom+xml" }
        guard let template = preferred else { throw ProviderError.noResultTemplate }
        return OpenSearchConnector(shortName: shortName, description: delegate.descriptionText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", template: template.url, resultType: template.type)
    }

    /// The request URL: `{searchTerms}` replaced by the percent-encoded query; optional
    /// parameters (`{startIndex?}` …) removed, `{count}` 20, `{startIndex}`/`{startPage}` 1.
    public static func requestURL(for connector: OpenSearchConnector, query: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#/")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        var template = connector.template.replacingOccurrences(of: "{searchTerms}", with: encoded)
        let defaults = ["{count}": "20", "{startIndex}": "1", "{startPage}": "1", "{language}": "*", "{inputEncoding}": "UTF-8", "{outputEncoding}": "UTF-8"]
        for (placeholder, value) in defaults { template = template.replacingOccurrences(of: placeholder, with: value) }
        if let regex = try? NSRegularExpression(pattern: #"\{[^}]*\?\}"#) {
            template = regex.stringByReplacingMatches(in: template, range: NSRange(template.startIndex..., in: template), withTemplate: "")
        }
        return URL(string: template)
    }

    /// Runs a connector (a network request, only on the user's command).
    public func search(_ query: String, with connector: OpenSearchConnector) async throws -> [OpenSearchResult] {
        guard let url = Self.requestURL(for: connector, query: query) else { throw ProviderError.noResultTemplate }
        let (data, status) = try await fetcher.fetch(url)
        guard (200..<300).contains(status) else { throw ProviderError.httpStatus(status) }
        return Self.results(fromFeed: data)
    }

    /// Parses RSS 2.0 items or Atom entries.
    public static func results(fromFeed data: Data) -> [OpenSearchResult] {
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        let delegate = FeedParser()
        parser.delegate = delegate
        _ = parser.parse()
        return delegate.results
    }

    /// The link item of a result (kind virtual, Name = title, Date modified = the date,
    /// Location = the host).
    public static func item(for result: OpenSearchResult) -> FileItem {
        FileItem(
            id: ItemID(rawValue: "opensearch:" + result.url.absoluteString), url: result.url, name: result.title,
            displayName: result.title, kind: .virtual, typeDescription: result.host, dateModified: result.date,
            extra: [.location: .string(result.host)]
        )
    }

    // MARK: - Parsers

    private final class DescriptionParser: NSObject, XMLParserDelegate {
        var shortName: String?
        var descriptionText: String?
        var templates: [(type: String, url: String)] = []
        var current = ""
        var element = ""

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            element = XMLText.localName(elementName)
            current = ""
            if element == "Url", let type = attributes["type"], let template = attributes["template"] {
                templates.append((type, template))
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { current += string }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            switch XMLText.localName(elementName) {
            case "ShortName": shortName = current
            case "Description": descriptionText = current
            default: break
            }
            current = ""
        }
    }

    private final class FeedParser: NSObject, XMLParserDelegate {
        var results: [OpenSearchResult] = []
        var inItem = false
        var title = ""
        var link = ""
        var date: Date?
        var summary = ""
        var current = ""

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            let name = XMLText.localName(elementName)
            current = ""
            if name == "item" || name == "entry" {
                inItem = true
                title = ""
                link = ""
                date = nil
                summary = ""
            } else if inItem, name == "link", let href = attributes["href"], link.isEmpty, attributes["rel"] == nil || attributes["rel"] == "alternate" {
                link = href
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { current += string }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            let name = XMLText.localName(elementName)
            let text = current.trimmingCharacters(in: .whitespacesAndNewlines)
            guard inItem else { return }
            switch name {
            case "title": title = text
            case "link": if link.isEmpty, !text.isEmpty { link = text }
            case "pubDate": date = MailHeaderReader.rfc2822Date(text)
            case "updated", "published", "date": date = date ?? ImageMetadataReader.iso8601Date(text)
            case "description", "summary": summary = HTMLText.strip(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            case "item", "entry":
                inItem = false
                if let url = URL(string: link), url.scheme == "http" || url.scheme == "https" {
                    results.append(OpenSearchResult(title: title.isEmpty ? url.absoluteString : title, url: url, date: date, summary: summary.isEmpty ? nil : summary))
                }
            default: break
            }
            current = ""
        }
    }
}

/// A list of connectors (Codable). ExplorerStores' `SearchConnectorStore` persists the user's list.
public struct OpenSearchConnectorList: Sendable, Hashable, Codable {
    /// The connectors in the order they were added.
    public private(set) var connectors: [OpenSearchConnector]

    /// Creates a list.
    public init(connectors: [OpenSearchConnector] = []) {
        self.connectors = connectors
    }

    /// Adds a connector; a connector with the same template replaces the old one.
    public mutating func add(_ connector: OpenSearchConnector) {
        connectors.removeAll { $0.template == connector.template }
        connectors.append(connector)
    }

    /// Removes a connector ("Remove “<name>”" with ⌥ in Search Again In).
    public mutating func remove(_ id: UUID) {
        connectors.removeAll { $0.id == id }
    }
}
