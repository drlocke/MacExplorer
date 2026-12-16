import ExplorerCore
import Foundation

/// The last 10 destinations of Move To, Copy To and Extract To (OPS-019, OPS-017, OPS-018,
/// A11Y-G042), most recent first, de-duplicated by resolved path.
///
/// Destinations are bookmarks, so moved or renamed folders keep resolving. When the menu is
/// built (``destinations()``), entries whose folder no longer exists are dropped; entries on an
/// unmounted volume are kept and reported as disabled with the volume name. Ordinary paste and
/// drop never update the list. Cleared by Clear MacExplorer History (Appendix B §B.1.4).
public final class RecentDestinationsStore: PersistentStore {
    /// The command a destination was chosen for.
    public enum Operation: String, Hashable, Codable, Sendable, CaseIterable {
        case moveTo
        case copyTo
        case extractTo
    }

    /// One remembered destination.
    public struct Destination: Hashable, Codable, Sendable {
        /// The folder.
        public var bookmark: StoredBookmark
        /// The display name when it was chosen.
        public var displayName: String
        /// The command it was chosen for last.
        public var operation: Operation
        /// When it was chosen last.
        public var date: Date

        public init(bookmark: StoredBookmark, displayName: String, operation: Operation, date: Date) {
            self.bookmark = bookmark
            self.displayName = displayName
            self.operation = operation
            self.date = date
        }
    }

    /// A destination as the menu shows it.
    public struct ResolvedDestination: Hashable, Sendable {
        /// The stored destination.
        public var destination: Destination
        /// The current location of the folder.
        public var url: URL
        /// Whether the entry can be chosen (false while its volume is not mounted).
        public var isEnabled: Bool
        /// The name of the unmounted volume, for the disabled row.
        public var volumeName: String?
    }

    /// The list length.
    public static let limit = 10

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["destinations"]
        var destinations: [Destination] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            destinations = Array(c.decodeLossyArray(Destination.self, forKey: .destinations).prefix(RecentDestinationsStore.limit))
        }
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let broadcaster = ChangeBroadcaster<[Destination]>()

    private init(store: DocumentStore<Document>, environment: StoreEnvironment) {
        self.store = store
        self.environment = environment
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> RecentDestinationsStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.recentDestinations)
        return RecentDestinationsStore(store: await DocumentStore.open(configuration) { Document() }, environment: environment)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment) -> RecentDestinationsStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.recentDestinations)
        return RecentDestinationsStore(store: DocumentStore.openSynchronously(configuration) { Document() }, environment: environment)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// The stored destinations, most recent first (unresolved).
    public var storedDestinations: [Destination] { store.read(\.destinations) }

    /// Changes of the stored destinations (the current list first).
    public func changes() -> AsyncStream<[Destination]> {
        broadcaster.stream(initial: storedDestinations)
    }

    private func publish() { broadcaster.yield(storedDestinations) }

    /// Records the destination the user chose in Move To, Copy To or Extract To (or their folder
    /// pickers). The bookmark is created off the caller's thread.
    public func record(_ folder: URL, operation: Operation, displayName: String? = nil) async {
        let environment = environment
        let bookmark = await store.file.worker.run { environment.bookmarks.bookmark(for: folder) }
        let key = bookmark.comparablePath(homeDirectory: environment.homeDirectory)
        let name = displayName ?? FileNameCodec.displayName(of: folder)
        let date = environment.clock.now()
        let changed = store.mutate { document in
            document.destinations.removeAll { $0.bookmark.comparablePath(homeDirectory: environment.homeDirectory) == key }
            document.destinations.insert(Destination(bookmark: bookmark, displayName: name, operation: operation, date: date), at: 0)
            if document.destinations.count > Self.limit { document.destinations.removeLast(document.destinations.count - Self.limit) }
        }.changed
        if changed { publish() }
    }

    /// The destinations for the menu: bookmarks resolved (moved folders follow), deleted folders
    /// dropped from the store, unmounted volumes kept as disabled entries. Duplicates that
    /// appear after resolution (two bookmarks now pointing to one folder) are merged.
    public func destinations() async -> [ResolvedDestination] {
        let environment = environment
        let stored = storedDestinations
        let resolutions = await store.file.worker.run { stored.map { environment.resolve($0.bookmark) } }
        var result: [ResolvedDestination] = []
        var keep: [Destination] = []
        var seen = Set<String>()
        for (destination, resolution) in zip(stored, resolutions) {
            var updated = destination
            if let refreshed = resolution.updatedBookmark { updated.bookmark = refreshed }
            switch resolution.status {
            case .missing:
                continue
            case .available:
                let key = resolution.url.standardizedFileURL.path
                guard seen.insert(key).inserted else { continue }
                keep.append(updated)
                result.append(ResolvedDestination(destination: updated, url: resolution.url, isEnabled: true, volumeName: resolution.volumeName))
            case .volumeUnavailable:
                let key = updated.bookmark.comparablePath(homeDirectory: environment.homeDirectory)
                guard seen.insert(key).inserted else { continue }
                keep.append(updated)
                result.append(ResolvedDestination(destination: updated, url: resolution.url, isEnabled: false, volumeName: resolution.volumeName))
            }
        }
        let changed = store.mutate { document in
            // Keep entries recorded while resolving (they are not in `stored`).
            let resolvedDates = Set(stored.map(\.date))
            let added = document.destinations.filter { !resolvedDates.contains($0.date) }
            var paths = Set<String>()
            document.destinations = Array((added + keep).filter {
                paths.insert($0.bookmark.comparablePath(homeDirectory: environment.homeDirectory)).inserted
            }.prefix(Self.limit))
        }.changed
        if changed { publish() }
        return result
    }

    /// Clear MacExplorer History (B.1.4).
    public func removeAll() {
        if store.mutate({ $0.destinations.removeAll() }).changed { publish() }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        publish()
    }
}
