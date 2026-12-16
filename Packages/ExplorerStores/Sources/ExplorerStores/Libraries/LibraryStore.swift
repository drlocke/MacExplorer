import ExplorerCore
import Foundation

/// A library: a named union of folders with a default save location (PANE-011, DEV-107–DEV-112).
public struct Library: Hashable, Codable, Sendable, Identifiable {
    /// What the merged view is optimized for (its folder-type template, Appendix B §B.4.2).
    public enum OptimizeFor: String, Hashable, Codable, Sendable, CaseIterable {
        case general
        case documents
        case pictures
        case music
        case videos

        /// The folder type of the merged view.
        public var folderType: FolderType {
            switch self {
            case .general: .generalItems
            case .documents: .documents
            case .pictures: .pictures
            case .music: .music
            case .videos: .videos
            }
        }

        /// The value for a folder type (non-selectable types map to General items).
        public init(folderType: FolderType) {
            switch folderType {
            case .documents: self = .documents
            case .pictures: self = .pictures
            case .music: self = .music
            case .videos: self = .videos
            default: self = .general
            }
        }
    }

    public var id: LibraryID
    /// The name the user gave the library; `nil` for a default library that keeps its localized
    /// Windows name (``displayName``).
    public var customName: String?
    /// An SF Symbol name or a `path:` reference (`tools.changeLibraryIcon`); `nil` = the default.
    public var icon: String?
    /// The included folders in order.
    public var locations: [StoredBookmark]
    /// The index in ``locations`` where new items are saved (DEV-112); `nil` = none.
    public var defaultSaveLocationIndex: Int?
    public var optimizeFor: OptimizeFor
    /// "Show in navigation pane".
    public var showInNavigationPane: Bool
    public var dateCreated: Date

    public init(
        id: LibraryID,
        customName: String? = nil,
        icon: String? = nil,
        locations: [StoredBookmark] = [],
        defaultSaveLocationIndex: Int? = nil,
        optimizeFor: OptimizeFor = .general,
        showInNavigationPane: Bool = true,
        dateCreated: Date
    ) {
        self.id = id
        self.customName = customName
        self.icon = icon
        self.locations = locations
        self.defaultSaveLocationIndex = defaultSaveLocationIndex
        self.optimizeFor = optimizeFor
        self.showInNavigationPane = showInNavigationPane
        self.dateCreated = dateCreated
    }

    /// Whether the library is one of the six Windows default libraries.
    public var isDefaultLibrary: Bool { LibraryStore.DefaultLibrary(id: id) != nil }

    /// The name shown everywhere: the user's name, or the localized default name
    /// ("Documents" / „Dokumente“).
    public var displayName: String {
        if let customName, !customName.isEmpty { return customName }
        return LibraryStore.DefaultLibrary(id: id)?.localizedName ?? id.rawValue
    }

    /// The default save location, when set.
    public var defaultSaveLocation: StoredBookmark? {
        guard let index = defaultSaveLocationIndex, locations.indices.contains(index) else { return nil }
        return locations[index]
    }

    /// The SF Symbol of the library (`books.vertical` for user libraries).
    public var symbolName: String {
        if let icon, !icon.hasPrefix("path:") { return icon }
        return LibraryStore.DefaultLibrary(id: id)?.symbolName ?? "books.vertical"
    }

    private enum CodingKeys: String, CodingKey {
        case id, customName = "name", icon, locations, defaultSaveLocationIndex = "defaultSaveLocation", optimizeFor, showInNavigationPane, dateCreated
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(LibraryID.self, forKey: .id)
        customName = try? c.decodeIfPresent(String.self, forKey: .customName)
        icon = try? c.decodeIfPresent(String.self, forKey: .icon)
        locations = c.decodeLossyArray(StoredBookmark.self, forKey: .locations)
        defaultSaveLocationIndex = try? c.decodeIfPresent(Int.self, forKey: .defaultSaveLocationIndex)
        optimizeFor = (try? c.decodeIfPresent(OptimizeFor.self, forKey: .optimizeFor)) ?? .general
        showInNavigationPane = (try? c.decodeIfPresent(Bool.self, forKey: .showInNavigationPane)) ?? true
        dateCreated = (try? c.decodeIfPresent(Date.self, forKey: .dateCreated)) ?? Date(timeIntervalSinceReferenceDate: 0)
        if let index = defaultSaveLocationIndex, !locations.indices.contains(index) { defaultSaveLocationIndex = nil }
    }
}

/// The libraries (PANE-011, DEV-107, DEV-108, DEV-111; `libraries.json`).
///
/// A fresh store holds the Windows default libraries whose folders exist: Documents → `~/Documents`,
/// Music → `~/Music`, Pictures → `~/Pictures`, Videos → `~/Movies`, Camera Roll →
/// `~/Pictures/Camera Roll`, Saved Pictures → `~/Pictures/Saved Pictures`. Folders are never
/// created. Locations are plain bookmarks, so moved or renamed folders stay included.
public final class LibraryStore: PersistentStore {
    /// The six Windows default libraries (DEV-107).
    public enum DefaultLibrary: String, CaseIterable, Sendable {
        case documents, music, pictures, videos, cameraRoll, savedPictures

        public init?(id: LibraryID) {
            self.init(rawValue: id.rawValue)
        }

        public var id: LibraryID { LibraryID(rawValue: rawValue) }

        /// The folder inside the home folder.
        public var homeRelativePath: String {
            switch self {
            case .documents: "Documents"
            case .music: "Music"
            case .pictures: "Pictures"
            case .videos: "Movies"
            case .cameraRoll: "Pictures/Camera Roll"
            case .savedPictures: "Pictures/Saved Pictures"
            }
        }

        /// The localized Windows name (D-12).
        public var localizedName: String { locDynamic(nameKey) }

        /// The String Catalog key of the name.
        public var nameKey: String {
            switch self {
            case .documents: locKey("library.default.documents")
            case .music: locKey("library.default.music")
            case .pictures: locKey("library.default.pictures")
            case .videos: locKey("library.default.videos")
            case .cameraRoll: locKey("library.default.cameraRoll")
            case .savedPictures: locKey("library.default.savedPictures")
            }
        }

        public var optimizeFor: Library.OptimizeFor {
            switch self {
            case .documents: .documents
            case .music: .music
            case .pictures, .cameraRoll, .savedPictures: .pictures
            case .videos: .videos
            }
        }

        public var symbolName: String {
            switch self {
            case .documents: "doc"
            case .music: "music.note"
            case .pictures, .cameraRoll, .savedPictures: "photo"
            case .videos: "film"
            }
        }
    }

    /// A library with its locations resolved.
    public struct ResolvedLibrary: Hashable, Sendable, Identifiable {
        public var library: Library
        /// The locations in order with their state.
        public var locations: [BookmarkResolution]
        public var id: LibraryID { library.id }

        /// Where new items are saved (DEV-112): the default save location when it is available.
        public var saveDestination: URL? {
            guard let index = library.defaultSaveLocationIndex, locations.indices.contains(index), locations[index].isAvailable else { return nil }
            return locations[index].url
        }
    }

    /// A deleted library with its position (undo).
    public struct RemovedLibrary: Hashable, Sendable {
        public var library: Library
        public var index: Int
    }

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["libraries"]
        var libraries: [Library] = []

        init(libraries: [Library] = []) { self.libraries = libraries }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            libraries = c.decodeLossyArray(Library.self, forKey: .libraries)
        }
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let broadcaster = ChangeBroadcaster<[Library]>()

    private init(store: DocumentStore<Document>, environment: StoreEnvironment) {
        self.store = store
        self.environment = environment
    }

    /// The default libraries whose folders exist (runs on the caller's thread; never creates a
    /// folder).
    static func makeDefaults(environment: StoreEnvironment) -> [Library] {
        let date = environment.clock.now()
        return DefaultLibrary.allCases.compactMap { library -> Library? in
            let folder = environment.homeDirectory.appendingPathComponent(library.homeRelativePath, isDirectory: true) // posix-name: fixed standard folder path
            guard SystemBookmarkResolver.isDirectory(folder) else { return nil }
            return Library(
                id: library.id,
                locations: [environment.bookmarks.bookmark(for: folder)],
                defaultSaveLocationIndex: 0,
                optimizeFor: library.optimizeFor,
                showInNavigationPane: true,
                dateCreated: date
            )
        }
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> LibraryStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.libraries)
        let store = await DocumentStore.open(configuration) { Document(libraries: makeDefaults(environment: environment)) }
        return LibraryStore(store: store, environment: environment)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment) -> LibraryStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.libraries)
        let store = DocumentStore.openSynchronously(configuration) { Document(libraries: makeDefaults(environment: environment)) }
        return LibraryStore(store: store, environment: environment)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// Every library in order.
    public var libraries: [Library] { store.read(\.libraries) }

    /// The libraries listed in the navigation pane (PANE-011: "Show in navigation pane").
    public var navigationPaneLibraries: [Library] { libraries.filter(\.showInNavigationPane) }

    /// A library by ID.
    public func library(_ id: LibraryID) -> Library? { libraries.first { $0.id == id } }

    /// Changes of the libraries (the current list first).
    public func changes() -> AsyncStream<[Library]> { broadcaster.stream(initial: libraries) }

    private func publish(_ document: Document) { broadcaster.yield(document.libraries) }

    @discardableResult
    private func mutate<T>(_ body: (inout [Library]) -> T) -> T {
        let outcome = store.mutateReturningDocument { body(&$0.libraries) }
        if outcome.changed { publish(outcome.document) }
        return outcome.result
    }

    private func edit(_ id: LibraryID, _ body: (inout Library) -> Void) {
        mutate { libraries in
            guard let index = libraries.firstIndex(where: { $0.id == id }) else { return }
            body(&libraries[index])
        }
    }

    // MARK: Definitions (DEV-111)

    /// The name of a new library: "New Library", then "New Library (2)" … (unique-name rule).
    public func uniqueNewLibraryName() -> String {
        let base = loc("library.new.name")
        let names = Set(libraries.map { foldedKey($0.displayName) })
        guard names.contains(foldedKey(base)) else { return base }
        var counter = 2
        while names.contains(foldedKey(loc("library.new.numberedName \(base) \(counter)"))) { counter += 1 }
        return loc("library.new.numberedName \(base) \(counter)")
    }

    /// `tools.newLibrary`: creates "New Library" (unique) without locations.
    @discardableResult
    public func createLibrary(named name: String? = nil, optimizeFor: Library.OptimizeFor = .general) -> Library {
        let library = Library(
            id: .makeUnique(),
            customName: name ?? uniqueNewLibraryName(),
            optimizeFor: optimizeFor,
            dateCreated: environment.clock.now()
        )
        mutate { $0.append(library) }
        return library
    }

    /// Renames a library (an empty name restores a default library's localized name).
    public func rename(_ id: LibraryID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        edit(id) { $0.customName = trimmed.isEmpty ? nil : trimmed }
    }

    /// `tools.deleteLibrary`: removes the definition (its folders are untouched).
    @discardableResult
    public func deleteLibrary(_ id: LibraryID) -> RemovedLibrary? {
        mutate { libraries -> RemovedLibrary? in
            guard let index = libraries.firstIndex(where: { $0.id == id }) else { return nil }
            return RemovedLibrary(library: libraries.remove(at: index), index: index)
        }
    }

    /// Undoes a create (delete) or a delete (restore).
    public func restore(_ removed: RemovedLibrary) {
        mutate { libraries in
            guard !libraries.contains(where: { $0.id == removed.library.id }) else { return }
            libraries.insert(removed.library, at: min(max(removed.index, 0), libraries.count))
        }
    }

    /// `tools.libraryShowInNavigationPane`.
    public func setShowInNavigationPane(_ shown: Bool, for id: LibraryID) {
        edit(id) { $0.showInNavigationPane = shown }
    }

    /// `tools.optimizeLibraryFor`.
    public func setOptimizeFor(_ value: Library.OptimizeFor, for id: LibraryID) {
        edit(id) { $0.optimizeFor = value }
    }

    /// `tools.changeLibraryIcon` (`nil` restores the default icon).
    public func setIcon(_ icon: String?, for id: LibraryID) {
        edit(id) { $0.icon = icon }
    }

    // MARK: Locations (DEV-108, DEV-109)

    /// Includes a folder (appended; a folder that is included already is not added twice). The
    /// first location becomes the default save location. Returns `false` for files and
    /// duplicates.
    @discardableResult
    public func addLocation(_ folder: URL, to id: LibraryID) async -> Bool {
        let environment = environment
        let prepared = await store.file.worker.run { (SystemBookmarkResolver.isDirectory(folder), environment.bookmarks.bookmark(for: folder)) }
        guard prepared.0 else { return false }
        let bookmark = prepared.1
        let home = environment.homeDirectory
        return mutate { libraries -> Bool in
            guard let index = libraries.firstIndex(where: { $0.id == id }) else { return false }
            let key = bookmark.comparablePath(homeDirectory: home)
            guard !libraries[index].locations.contains(where: { $0.comparablePath(homeDirectory: home) == key }) else { return false }
            libraries[index].locations.append(bookmark)
            if libraries[index].defaultSaveLocationIndex == nil { libraries[index].defaultSaveLocationIndex = libraries[index].locations.count - 1 }
            return true
        }
    }

    /// Removes the location at `index`; the save location moves with the list (removing it
    /// leaves the library without one, DEV-112).
    public func removeLocation(at index: Int, from id: LibraryID) {
        edit(id) { library in
            guard library.locations.indices.contains(index) else { return }
            library.locations.remove(at: index)
            if let save = library.defaultSaveLocationIndex {
                if save == index { library.defaultSaveLocationIndex = nil } else if save > index { library.defaultSaveLocationIndex = save - 1 }
            }
        }
    }

    /// Moves a location within the list (the save location follows).
    public func moveLocation(from source: Int, to destination: Int, in id: LibraryID) {
        edit(id) { library in
            guard library.locations.indices.contains(source) else { return }
            let saved = library.defaultSaveLocation
            let item = library.locations.remove(at: source)
            let target = min(max(destination, 0), library.locations.count)
            library.locations.insert(item, at: target)
            if let saved { library.defaultSaveLocationIndex = library.locations.firstIndex(of: saved) }
        }
    }

    /// `tools.setSaveLocation` (`nil` = none).
    public func setDefaultSaveLocation(_ index: Int?, for id: LibraryID) {
        edit(id) { library in
            guard let index else {
                library.defaultSaveLocationIndex = nil
                return
            }
            guard library.locations.indices.contains(index) else { return }
            library.defaultSaveLocationIndex = index
        }
    }

    /// The libraries with their locations resolved without UI and without mounting (moved
    /// folders follow their bookmarks; stale bookmarks are refreshed and saved).
    public func resolvedLibraries() async -> [ResolvedLibrary] {
        let environment = environment
        let current = libraries
        let resolutions = await store.file.worker.run { current.map { $0.locations.map(environment.resolve) } }
        var refreshed: [LibraryID: [StoredBookmark]] = [:]
        var result: [ResolvedLibrary] = []
        for (library, locations) in zip(current, resolutions) {
            var updated = library
            if locations.contains(where: { $0.updatedBookmark != nil }) {
                updated.locations = zip(library.locations, locations).map { $1.updatedBookmark ?? $0 }
                refreshed[library.id] = updated.locations
            }
            result.append(ResolvedLibrary(library: updated, locations: locations))
        }
        if !refreshed.isEmpty {
            mutate { libraries in
                for index in libraries.indices {
                    guard let locations = refreshed[libraries[index].id], locations.count == libraries[index].locations.count else { continue }
                    libraries[index].locations = locations
                }
            }
        }
        return result
    }

    /// One library resolved.
    public func resolvedLibrary(_ id: LibraryID) async -> ResolvedLibrary? {
        await resolvedLibraries().first { $0.id == id }
    }

    // MARK: Defaults

    /// `tools.restoreDefaultLibraries` (after its confirmation, D-10): recreates the missing
    /// default libraries whose folders exist. Returns the recreated libraries.
    @discardableResult
    public func restoreDefaultLibraries() async -> [Library] {
        let environment = environment
        let defaults = await store.file.worker.run { Self.makeDefaults(environment: environment) }
        return mutate { libraries -> [Library] in
            let existing = Set(libraries.map(\.id))
            let missing = defaults.filter { !existing.contains($0.id) }
            libraries.append(contentsOf: missing)
            return missing
        }
    }

    /// `tools.restoreLibrarySettings` (Library Properties ▸ Restore Defaults): a default library
    /// returns to its default name, folder, save location, type and visibility; a user library
    /// keeps its name and locations and returns to General items, shown in the pane.
    public func restoreLibrarySettings(_ id: LibraryID) async {
        let environment = environment
        let defaults = await store.file.worker.run { Self.makeDefaults(environment: environment) }
        edit(id) { library in
            if let defaultLibrary = defaults.first(where: { $0.id == id }) {
                var restored = defaultLibrary
                restored.dateCreated = library.dateCreated
                library = restored
            } else if let known = DefaultLibrary(id: id) {
                library.customName = nil
                library.icon = nil
                library.optimizeFor = known.optimizeFor
                library.showInNavigationPane = true
            } else {
                library.icon = nil
                library.optimizeFor = .general
                library.showInNavigationPane = true
                if library.defaultSaveLocationIndex == nil, !library.locations.isEmpty { library.defaultSaveLocationIndex = 0 }
            }
        }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    /// Deletes the file; the store returns to the default libraries.
    public func reset() {
        store.reset()
        publish(store.document)
    }
}
