import ExplorerCore
import Foundation

/// The favorite files of Home (PANE-045): any **file** can be added ("Add to Favorites"), folders
/// cannot (they are pinned, PANE-006). Favorites are bookmarks, so they survive renames and
/// moves; a missing target is reported as unavailable (dimmed "Not available" row) and can be
/// removed. Home shows them newest first with the columns Name, Date accessed, Location.
public final class FavoritesStore: PersistentStore {
    /// One favorite file.
    public struct Favorite: Hashable, Codable, Sendable, Identifiable {
        public var id: UUID
        /// The file.
        public var bookmark: StoredBookmark
        /// When it was added.
        public var dateAdded: Date

        public init(id: UUID = UUID(), bookmark: StoredBookmark, dateAdded: Date) {
            self.id = id
            self.bookmark = bookmark
            self.dateAdded = dateAdded
        }
    }

    /// The outcome of adding a favorite.
    public enum AddResult: Hashable, Sendable {
        case added(Favorite)
        case alreadyFavorite(Favorite)
        /// Folders cannot be favorites (the command is disabled for them).
        case refusedFolder(URL)

        /// The favorite, when there is one.
        public var favorite: Favorite? {
            switch self {
            case .added(let favorite), .alreadyFavorite(let favorite): favorite
            case .refusedFolder: nil
            }
        }
    }

    /// A removed favorite with its position (for undo).
    public struct RemovedFavorite: Hashable, Sendable {
        public var favorite: Favorite
        public var index: Int
    }

    /// A favorite with its current state.
    public struct ResolvedFavorite: Hashable, Sendable, Identifiable {
        public var favorite: Favorite
        public var status: BookmarkResolution.Status
        /// The current (or last known) location.
        public var url: URL

        /// A resolved favorite; the store builds them, other packages' tests use this
        /// initializer for fakes.
        public init(favorite: Favorite, status: BookmarkResolution.Status, url: URL) {
            self.favorite = favorite
            self.status = status
            self.url = url
        }

        public var id: UUID { favorite.id }
        public var isAvailable: Bool { status == .available }
    }

    /// The Finder tag applied with `navigation.home.tagFavoriteFiles` ("Favorite" / „Favorit“,
    /// written by a `PropertyWriter` job).
    public static var favoriteTagName: String { loc("favorites.tag.name") }

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["favorites"]
        var favorites: [Favorite] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            favorites = c.decodeLossyArray(Favorite.self, forKey: .favorites)
        }
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let broadcaster = ChangeBroadcaster<[Favorite]>()

    private init(store: DocumentStore<Document>, environment: StoreEnvironment) {
        self.store = store
        self.environment = environment
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> FavoritesStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.favorites)
        return FavoritesStore(store: await DocumentStore.open(configuration) { Document() }, environment: environment)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment) -> FavoritesStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.favorites)
        return FavoritesStore(store: DocumentStore.openSynchronously(configuration) { Document() }, environment: environment)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// The favorites, newest first.
    public var favorites: [Favorite] {
        store.read(\.favorites).sorted { $0.dateAdded > $1.dateAdded }
    }

    /// Changes of the favorites (newest first; the current list first).
    public func changes() -> AsyncStream<[Favorite]> {
        broadcaster.stream(initial: favorites)
    }

    private func publish() { broadcaster.yield(favorites) }

    private func key(_ bookmark: StoredBookmark) -> String { bookmark.comparablePath(homeDirectory: environment.homeDirectory) }

    /// The favorite of a file (by its last known path).
    public func favorite(for url: URL) -> Favorite? {
        let wanted = url.standardizedFileURL.path
        return store.read { $0.favorites.first { key($0.bookmark) == wanted } }
    }

    /// Whether a file is a favorite (the menu then reads "Remove from Favorites").
    public func isFavorite(_ url: URL) -> Bool { favorite(for: url) != nil }

    /// Adds a file. Folders are refused.
    public func add(_ file: URL) async -> AddResult {
        let environment = environment
        let prepared = await store.file.worker.run { (SystemBookmarkResolver.isDirectory(file), environment.bookmarks.bookmark(for: file)) }
        guard !prepared.0 else { return .refusedFolder(file) }
        let bookmark = prepared.1
        let date = environment.clock.now()
        let outcome = store.mutate { document -> AddResult in
            if let existing = document.favorites.first(where: { key($0.bookmark) == key(bookmark) }) { return .alreadyFavorite(existing) }
            let favorite = Favorite(bookmark: bookmark, dateAdded: date)
            document.favorites.append(favorite)
            return .added(favorite)
        }
        if outcome.changed { publish() }
        return outcome.result
    }

    /// Removes a favorite by ID; returns it for undo.
    @discardableResult
    public func remove(id: UUID) -> RemovedFavorite? {
        let outcome = store.mutate { document -> RemovedFavorite? in
            guard let index = document.favorites.firstIndex(where: { $0.id == id }) else { return nil }
            return RemovedFavorite(favorite: document.favorites.remove(at: index), index: index)
        }
        if outcome.changed { publish() }
        return outcome.result
    }

    /// Removes the favorite of a file.
    @discardableResult
    public func remove(_ file: URL) -> RemovedFavorite? {
        favorite(for: file).flatMap { remove(id: $0.id) }
    }

    /// Puts a removed favorite back (Edit ▸ Undo).
    public func restore(_ removed: RemovedFavorite) {
        let outcome = store.mutate { document in
            guard !document.favorites.contains(where: { $0.id == removed.favorite.id }) else { return }
            document.favorites.insert(removed.favorite, at: min(max(removed.index, 0), document.favorites.count))
        }
        if outcome.changed { publish() }
    }

    /// `file.addToFavorites` as a toggle: adds the file or removes it when it is a favorite.
    public func toggle(_ file: URL) async -> Bool {
        if remove(file) != nil { return false }
        return await add(file).favorite != nil
    }

    /// The favorites with their current state (renamed files follow their bookmark; stale
    /// bookmarks are refreshed and saved), newest first.
    public func resolvedFavorites() async -> [ResolvedFavorite] {
        let environment = environment
        let current = favorites
        let resolutions = await store.file.worker.run { current.map { environment.resolve($0.bookmark) } }
        var refreshed: [UUID: StoredBookmark] = [:]
        let result = zip(current, resolutions).map { favorite, resolution -> ResolvedFavorite in
            var updated = favorite
            if let bookmark = resolution.updatedBookmark {
                updated.bookmark = bookmark
                refreshed[favorite.id] = bookmark
            }
            return ResolvedFavorite(favorite: updated, status: resolution.status, url: resolution.url)
        }
        if !refreshed.isEmpty {
            if store.mutate({ document in
                for index in document.favorites.indices {
                    if let bookmark = refreshed[document.favorites[index].id] { document.favorites[index].bookmark = bookmark }
                }
            }).changed { publish() }
        }
        return result
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        publish()
    }
}
