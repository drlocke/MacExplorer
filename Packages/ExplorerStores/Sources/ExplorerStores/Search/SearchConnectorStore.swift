import ExplorerCore
import Foundation

/// The user's search connectors (SRCH-094, `search-connectors.json`): the web searches added
/// from OpenSearch descriptions, in the order they were added. They appear under Search Again
/// In; ExplorerSearch's `OpenSearchProvider` runs them only when the user chooses one.
///
/// A connector with the template of an existing one replaces it. The list is global: every
/// window observes ``changes()``.
public final class SearchConnectorStore: PersistentStore {
    /// A removed connector with its position (undo).
    public struct RemovedConnector: Hashable, Sendable {
        public var connector: SearchConnector
        public var index: Int
    }

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["connectors"]
        var connectors: [SearchConnector] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            connectors = c.decodeLossyArray(SearchConnector.self, forKey: .connectors)
        }
    }

    private let store: DocumentStore<Document>
    private let broadcaster = ChangeBroadcaster<[SearchConnector]>()

    private init(store: DocumentStore<Document>) {
        self.store = store
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> SearchConnectorStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.searchConnectors)
        return SearchConnectorStore(store: await DocumentStore.open(configuration) { Document() })
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment) -> SearchConnectorStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.searchConnectors)
        return SearchConnectorStore(store: DocumentStore.openSynchronously(configuration) { Document() })
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// The connectors in the order they were added.
    public var connectors: [SearchConnector] { store.read(\.connectors) }

    /// The connector with an identity.
    public func connector(withID id: UUID) -> SearchConnector? { connectors.first { $0.id == id } }

    /// Changes (the current list first).
    public func changes() -> AsyncStream<[SearchConnector]> { broadcaster.stream(initial: connectors) }

    @discardableResult
    private func mutate<T>(_ body: (inout Document) -> T) -> T {
        let outcome = store.mutateReturningDocument(body)
        if outcome.changed { broadcaster.yield(outcome.document.connectors) }
        return outcome.result
    }

    /// Adds a connector at the end; one with the same URL template is replaced (it keeps its
    /// place). Returns the replaced connector.
    @discardableResult
    public func add(_ connector: SearchConnector) -> SearchConnector? {
        mutate { document in
            if let index = document.connectors.firstIndex(where: { $0.template == connector.template }) {
                let replaced = document.connectors[index]
                document.connectors[index] = connector
                return replaced
            }
            document.connectors.append(connector)
            return nil
        }
    }

    /// Removes a connector ("Remove “<name>”" with ⌥ in Search Again In); returns it with its
    /// position for undo.
    @discardableResult
    public func remove(_ id: UUID) -> RemovedConnector? {
        mutate { document in
            guard let index = document.connectors.firstIndex(where: { $0.id == id }) else { return nil }
            return RemovedConnector(connector: document.connectors.remove(at: index), index: index)
        }
    }

    /// Puts a removed connector back (undo).
    public func restore(_ removed: RemovedConnector) {
        mutate { document in
            guard !document.connectors.contains(where: { $0.id == removed.connector.id }) else { return }
            document.connectors.insert(removed.connector, at: min(max(removed.index, 0), document.connectors.count))
        }
    }

    /// Moves the connector at `source` to `destination` (indices of the resulting list).
    public func move(from source: Int, to destination: Int) {
        mutate { document in
            guard document.connectors.indices.contains(source) else { return }
            let connector = document.connectors.remove(at: source)
            document.connectors.insert(connector, at: min(max(destination, 0), document.connectors.count))
        }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    /// Removes every connector and the file.
    public func reset() {
        store.reset()
        broadcaster.yield(connectors)
    }
}
