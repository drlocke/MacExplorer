import ExplorerCore
import Foundation

/// The files whose space is freed once they are uploaded, and the clouds that refuse
/// (``CloudSpaceQueue``, DEV-210, `cloud-space.json`). Losing the file does no harm: the local
/// copies just stay.
public final class CloudSpaceStore: PersistentStore {
    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["queue"]
        var queue = CloudSpaceQueue()

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            queue = (try? c.decodeIfPresent(CloudSpaceQueue.self, forKey: .queue)) ?? CloudSpaceQueue()
        }
    }

    private let store: DocumentStore<Document>

    private init(store: DocumentStore<Document>) {
        self.store = store
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> CloudSpaceStore {
        await CloudSpaceStore(store: DocumentStore.open(environment.fileConfiguration(for: Document.self, fileName: StoreFileName.cloudSpace)) { Document() })
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// What is still to be freed.
    public var queue: CloudSpaceQueue { store.read(\.queue) }

    /// Changes the queue and returns what `body` returns.
    @discardableResult
    public func update<T: Sendable>(_ body: (inout CloudSpaceQueue) -> T) -> T {
        var queue = store.read(\.queue)
        let result = body(&queue)
        _ = store.mutateReturningDocument { $0.queue = queue }
        return result
    }

    public func flush() async { await store.flush() }

    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() { store.reset() }
}
