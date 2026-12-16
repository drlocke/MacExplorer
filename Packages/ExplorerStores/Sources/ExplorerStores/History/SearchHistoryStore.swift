import ExplorerCore
import Foundation
import Synchronization

/// The global search history behind the Recent searches drop-down and the Recent Searches menu
/// (SRCH-084, SRCH-079, SRCH-086, SRCH-087).
///
/// Queries are recorded when a search is committed (↩, or results shown for at least
/// ``minimumLiveDwell`` while typing live), never per keystroke, and only while
/// `privacy.saveSearchHistory` is on (``isRecordingEnabled``). The store keeps 50 entries, most
/// recent first; duplicates are merged case-insensitively and a reused query moves to the top.
/// While recording is off the lists are empty but the stored entries are kept until cleared.
public final class SearchHistoryStore: PersistentStore {
    /// One remembered query.
    public struct Entry: Hashable, Codable, Sendable {
        /// The query as typed.
        public var query: String
        /// When it was committed last.
        public var date: Date

        public init(query: String, date: Date) {
            self.query = query
            self.date = date
        }
    }

    /// The number of stored entries.
    public static let limit = 50
    /// The number of entries the drop-down and the Recent Searches menu show.
    public static let displayedLimit = 10
    /// How long live results must stay on screen before the query counts as committed.
    public static let minimumLiveDwell: Duration = .seconds(2)

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["entries"]
        var entries: [Entry] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            entries = Array(c.decodeLossyArray(Entry.self, forKey: .entries).prefix(SearchHistoryStore.limit))
        }
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let recording = Mutex(true)
    private let broadcaster = ChangeBroadcaster<[Entry]>()

    private init(store: DocumentStore<Document>, environment: StoreEnvironment) {
        self.store = store
        self.environment = environment
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> SearchHistoryStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.searchHistory)
        return SearchHistoryStore(store: await DocumentStore.open(configuration) { Document() }, environment: environment)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment) -> SearchHistoryStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.searchHistory)
        return SearchHistoryStore(store: DocumentStore.openSynchronously(configuration) { Document() }, environment: environment)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// `privacy.saveSearchHistory` (managed values included; SRCH-087).
    public var isRecordingEnabled: Bool {
        get { recording.withLock { $0 } }
        set {
            let changed = recording.withLock { current -> Bool in
                defer { current = newValue }
                return current != newValue
            }
            if changed { broadcaster.yield(recentEntries(limit: Self.limit)) }
        }
    }

    /// Every stored entry, most recent first (regardless of the privacy switch).
    public var storedEntries: [Entry] { store.read(\.entries) }

    /// The entries the UI shows, most recent first: none while recording is off.
    public func recentEntries(limit: Int = SearchHistoryStore.displayedLimit) -> [Entry] {
        guard isRecordingEnabled else { return [] }
        return Array(storedEntries.prefix(max(limit, 0)))
    }

    /// Changes of the visible entries (all 50 while recording; the current state first).
    public func changes() -> AsyncStream<[Entry]> {
        broadcaster.stream(initial: recentEntries(limit: Self.limit))
    }

    private func publish() { broadcaster.yield(recentEntries(limit: Self.limit)) }

    /// Records a committed query. Returns `false` when recording is off or the query is blank.
    @discardableResult
    public func record(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isRecordingEnabled, !trimmed.isEmpty else { return false }
        let key = foldedKey(trimmed)
        let date = environment.clock.now()
        let changed = store.mutate { document in
            document.entries.removeAll { foldedKey($0.query) == key }
            document.entries.insert(Entry(query: trimmed, date: date), at: 0)
            if document.entries.count > Self.limit { document.entries.removeLast(document.entries.count - Self.limit) }
        }.changed
        if changed { publish() }
        return true
    }

    /// Removes one query (case-insensitive).
    public func remove(_ query: String) {
        let key = foldedKey(query)
        if store.mutate({ $0.entries.removeAll { foldedKey($0.query) == key } }).changed { publish() }
    }

    /// Clear Search History (SRCH-086) and Clear MacExplorer History. Saved searches are never
    /// touched.
    public func removeAll() {
        if store.mutate({ $0.entries.removeAll() }).changed { publish() }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        publish()
    }
}
