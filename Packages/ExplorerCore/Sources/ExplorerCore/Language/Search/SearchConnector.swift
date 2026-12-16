import Foundation

/// A search connector: a web search added from an OpenSearch description (`.osdx`, SRCH-094).
/// ExplorerSearch runs it (`OpenSearchProvider`), ExplorerStores keeps the user's list
/// (`SearchConnectorStore`), so the value type lives in Core.
public struct SearchConnector: Sendable, Hashable, Codable, Identifiable {
    /// The stable identity of the connector.
    public var id: UUID
    /// The name shown under Search Again In.
    public var shortName: String
    /// The description text of the `.osdx` file.
    public var description: String
    /// The URL template with `{searchTerms}` (RSS or Atom results).
    public var template: String
    /// `application/rss+xml` or `application/atom+xml`.
    public var resultType: String

    /// Creates a connector.
    public init(id: UUID = UUID(), shortName: String, description: String = "", template: String, resultType: String = "application/rss+xml") {
        self.id = id
        self.shortName = shortName
        self.description = description
        self.template = template
        self.resultType = resultType
    }
}
