import ExplorerCore
import Foundation
import Synchronization

/// The typed-path history of the address bar and the Go to Folder sheet (NAV-062, NAV-064,
/// D-35): the last 25 successful commits of typed or pasted text, most recent first, shared by
/// all windows and tabs.
///
/// Only successful commits are recorded (the caller records after the input resolved and the
/// navigation, file open, app launch or URL succeeded); clicks, buttons, keys, the navigation
/// pane and the Go menu never call ``record(_:resolvedTarget:)``. Entries keep the user's input
/// form (`%APPDATA%`, `~/x`, `\\server\share`) and are de-duplicated case-insensitively by
/// their resolved target; re-entering an existing target moves it to the top.
public final class AddressHistoryStore: PersistentStore {
    /// One remembered input.
    public struct Entry: Hashable, Codable, Sendable {
        /// The text as the user typed it.
        public var text: String
        /// The resolved target (a POSIX path, a location URL or the command), the identity for
        /// de-duplication.
        public var target: String
        /// When it was committed.
        public var date: Date

        public init(text: String, target: String, date: Date) {
            self.text = text
            self.target = target
            self.date = date
        }
    }

    /// The history length (Windows `TypedPaths` url1…url25).
    public static let limit = 25

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["entries"]
        var entries: [Entry] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            entries = Array(c.decodeLossyArray(Entry.self, forKey: .entries).prefix(AddressHistoryStore.limit))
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
    public static func open(_ environment: StoreEnvironment) async -> AddressHistoryStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.addressHistory)
        return AddressHistoryStore(store: await DocumentStore.open(configuration) { Document() }, environment: environment)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment) -> AddressHistoryStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.addressHistory)
        return AddressHistoryStore(store: DocumentStore.openSynchronously(configuration) { Document() }, environment: environment)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// `privacy.saveAddressHistory`: while off, nothing new is recorded; existing entries stay
    /// until they are cleared.
    public var isRecordingEnabled: Bool {
        get { recording.withLock { $0 } }
        set { recording.withLock { $0 = newValue } }
    }

    /// The entries, most recent first.
    public var entries: [Entry] { store.read(\.entries) }

    /// Changes of the entries (the current entries first).
    public func changes() -> AsyncStream<[Entry]> {
        broadcaster.stream(initial: entries)
    }

    private func publish(_ document: Document) { broadcaster.yield(document.entries) }

    /// Records a successful commit. Returns `false` when recording is off or the text is empty.
    @discardableResult
    public func record(_ text: String, resolvedTarget: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isRecordingEnabled, !trimmed.isEmpty else { return false }
        let target = resolvedTarget.isEmpty ? trimmed : resolvedTarget
        let key = foldedKey(target)
        let date = environment.clock.now()
        let outcome = store.mutateReturningDocument { document in
            document.entries.removeAll { foldedKey($0.target) == key }
            document.entries.insert(Entry(text: trimmed, target: target, date: date), at: 0)
            if document.entries.count > Self.limit { document.entries.removeLast(document.entries.count - Self.limit) }
        }
        if outcome.changed { publish(outcome.document) }
        return true
    }

    /// Removes one entry (⌦ or ⓧ on a history row, NAV-064).
    public func remove(_ entry: Entry) {
        let key = foldedKey(entry.target)
        let outcome = store.mutateReturningDocument { document in
            document.entries.removeAll { foldedKey($0.target) == key && $0.text == entry.text }
        }
        if outcome.changed { publish(outcome.document) }
    }

    /// Delete Address Bar History and Clear MacExplorer History (NAV-064).
    public func removeAll() {
        let outcome = store.mutateReturningDocument { $0.entries.removeAll() }
        if outcome.changed { publish(outcome.document) }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        publish(store.document)
    }
}
