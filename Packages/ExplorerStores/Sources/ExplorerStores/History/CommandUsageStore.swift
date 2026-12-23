import ExplorerCore
import Foundation
import Synchronization

/// Which entries of Find Command or Folder… were used lately (PAL-006): they rank higher and are
/// offered while the field is empty.
///
/// The store remembers the identity of an entry (a command ID, a folder's path, a setting's key)
/// and when it was used, never the typed text. It records only while `privacy.saveSearchHistory`
/// is on (``isRecordingEnabled``), stays on this Mac and is cleared with Clear MacExplorer History.
public final class CommandUsageStore: PersistentStore {
    /// The use of one entry.
    public struct Entry: Hashable, Codable, Sendable {
        /// The identity ("command:file.rename").
        public var key: String
        /// When it was used, oldest first.
        public var visits: [Date]

        public init(key: String, visits: [Date]) {
            self.key = key
            self.visits = visits
        }
    }

    /// The number of remembered entries.
    public static let limit = 100
    /// The number of remembered uses of an entry.
    public static let visitLimit = 10

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["entries"]
        /// Most recently used first.
        var entries: [Entry] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            entries = Array(c.decodeLossyArray(Entry.self, forKey: .entries).prefix(CommandUsageStore.limit))
        }
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let recording = Mutex(true)

    private init(store: DocumentStore<Document>, environment: StoreEnvironment) {
        self.store = store
        self.environment = environment
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> CommandUsageStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.commandUsage)
        return CommandUsageStore(store: await DocumentStore.open(configuration) { Document() }, environment: environment)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment) -> CommandUsageStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.commandUsage)
        return CommandUsageStore(store: DocumentStore.openSynchronously(configuration) { Document() }, environment: environment)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// `privacy.saveSearchHistory` (managed values included). While it is off nothing is recorded
    /// and nothing is offered; the stored entries stay until they are cleared.
    public var isRecordingEnabled: Bool {
        get { recording.withLock { $0 } }
        set { recording.withLock { $0 = newValue } }
    }

    /// Every stored entry, most recently used first (regardless of the privacy switch).
    public var storedEntries: [Entry] { store.read(\.entries) }

    /// The remembered identities, most recently used first: none while recording is off.
    public var recentKeys: [String] {
        isRecordingEnabled ? storedEntries.map(\.key) : []
    }

    /// How much every remembered entry was used lately (see ``FrecencyScoring``): about 1 after
    /// one use, fading over days.
    public func scores() -> [String: Double] {
        guard isRecordingEnabled else { return [:] }
        let now = environment.clock.now()
        return Dictionary(storedEntries.map { ($0.key, FrecencyScoring.standard.score(visits: $0.visits, now: now)) }) { first, _ in first }
    }

    /// Records the use of an entry. Returns `false` when recording is off.
    @discardableResult
    public func record(_ key: String) -> Bool {
        guard isRecordingEnabled, !key.isEmpty else { return false }
        let date = environment.clock.now()
        store.mutate { document in
            var entry = Entry(key: key, visits: [])
            if let index = document.entries.firstIndex(where: { $0.key == key }) { entry = document.entries.remove(at: index) }
            entry.visits = Array((entry.visits + [date]).suffix(Self.visitLimit))
            document.entries.insert(entry, at: 0)
            if document.entries.count > Self.limit { document.entries.removeLast(document.entries.count - Self.limit) }
        }
        return true
    }

    /// Clear MacExplorer History.
    public func removeAll() {
        store.mutate { $0.entries.removeAll() }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }
    public func reset() { store.reset() }
}
