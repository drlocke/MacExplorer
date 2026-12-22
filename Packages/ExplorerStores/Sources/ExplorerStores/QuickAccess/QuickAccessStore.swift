import ExplorerCore
import Foundation

/// What a Quick access pin points to (PANE-006, PANE-043, SEARCH-G016, D-59).
public enum QuickAccessTarget: Hashable, Codable, Sendable {
    /// A folder, volume root, network share or cloud folder, tracked by bookmark so renames and
    /// moves keep the pin.
    case folder(StoredBookmark)
    /// A virtual location (Trash, Libraries, This Mac, Network, a tag view, …). File-system
    /// folders are always stored as ``folder(_:)``.
    case location(Location)
    /// A saved search file (`.savedSearch`), shown in the navigation pane when pinned (D-59).
    case savedSearch(StoredBookmark)

    /// The bookmark of file-system targets.
    public var bookmark: StoredBookmark? {
        switch self {
        case .folder(let bookmark), .savedSearch(let bookmark): bookmark
        case .location: nil
        }
    }
}

/// One pinned Quick access entry.
public struct QuickAccessPin: Hashable, Codable, Sendable, Identifiable {
    public var id: UUID
    public var target: QuickAccessTarget
    /// When it was pinned.
    public var dateAdded: Date

    public init(id: UUID = UUID(), target: QuickAccessTarget, dateAdded: Date) {
        self.id = id
        self.target = target
        self.dateAdded = dateAdded
    }
}

/// The pinned Quick access folders of the navigation pane and Home (PANE-006, PANE-028,
/// PANE-043, PANE-041, MAC-G030).
///
/// A fresh store holds the default pins home folder, Desktop, Downloads, Documents, Pictures,
/// Music, Movies in this order (from `FileManager.urls(for:in:)`, injectable). Any folder, volume root,
/// network share, cloud folder, saved search or virtual location can be pinned; files cannot
/// (they go to Favorites, PANE-045). The order is the pin order; pins survive renames and moves
/// of their target (bookmarks), and a pin whose target is gone stays listed (``resolvedPins()``
/// reports it as missing, the UI dims it and opening it shows NAV-150's sheet). The same list
/// feeds every window at once (``changes()``).
public final class QuickAccessStore: PersistentStore {
    /// The outcome of a pin request.
    public enum PinResult: Hashable, Sendable {
        /// The target was pinned.
        case pinned(QuickAccessPin)
        /// The target was pinned already (nothing changed).
        case alreadyPinned(QuickAccessPin)
        /// The target is not a folder (files go to Favorites).
        case refusedNotAFolder(URL)

        /// The pin, when there is one.
        public var pin: QuickAccessPin? {
            switch self {
            case .pinned(let pin), .alreadyPinned(let pin): pin
            case .refusedNotAFolder: nil
            }
        }
    }

    /// A removed pin with its former position (for undo).
    public struct RemovedPin: Hashable, Sendable {
        public var pin: QuickAccessPin
        public var index: Int
    }

    /// A pin with its current state.
    public struct ResolvedPin: Hashable, Sendable, Identifiable {
        /// The pin (with a refreshed bookmark).
        public var pin: QuickAccessPin
        /// Availability of file-system targets; virtual locations are always available.
        public var status: BookmarkResolution.Status
        /// The current URL of file-system targets.
        public var url: URL?
        /// The name of an unmounted volume.
        public var volumeName: String?
        /// The system's localized display name of an available folder ("Schreibtisch" for
        /// `~/Desktop` on a German system, extension hidden where Finder hides it); `nil` for
        /// virtual locations and unavailable targets (the model then uses the last known name).
        public var displayName: String?

        /// A resolved pin; the store builds them, other packages' tests use this initializer for
        /// fakes.
        public init(pin: QuickAccessPin, status: BookmarkResolution.Status, url: URL? = nil, volumeName: String? = nil, displayName: String? = nil) {
            self.pin = pin
            self.status = status
            self.url = url
            self.volumeName = volumeName
            self.displayName = displayName
        }

        public var id: UUID { pin.id }
        /// Whether the pin opens (otherwise the row is dimmed with a warning badge).
        public var isAvailable: Bool { status == .available }
    }

    /// The result of importing pins (MAC-G030, MAC-G075).
    public struct ImportResult: Hashable, Sendable {
        /// Newly pinned entries.
        public var added: [QuickAccessPin]
        /// Entries that were pinned already.
        public var skipped: Int
        /// Entries whose target could not be resolved; they are pinned as unavailable.
        public var unresolved: [QuickAccessPin]
    }

    /// Store-specific options.
    public struct Options: Sendable {
        /// The default pins in order (the home folder, Desktop, Downloads, Documents, Pictures, Music, Movies).
        public var defaultFolders: [URL]

        public init(defaultFolders: [URL]) {
            self.defaultFolders = defaultFolders
        }

        /// The user's standard folders from `FileManager.urls(for:in:)` (production).
        public static var standard: Options {
            let fileManager = FileManager.default
            let directories: [FileManager.SearchPathDirectory] = [
                .desktopDirectory, .downloadsDirectory, .documentDirectory, .picturesDirectory, .musicDirectory, .moviesDirectory,
            ]
            return Options(defaultFolders: [fileManager.homeDirectoryForCurrentUser]
                + directories.compactMap { fileManager.urls(for: $0, in: .userDomainMask).first })
        }

        /// The standard folder names inside `home` (tests with a temporary home).
        public static func defaults(inHome home: URL) -> Options {
            Options(defaultFolders: [home] + ["Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"].map {
                home.appendingPathComponent($0, isDirectory: true) // posix-name: standard folder name
            })
        }
    }

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["pins", "defaultsRevision"]
        /// The revision of the default pins: 2 added the home folder.
        static let currentDefaultsRevision = 2
        var pins: [QuickAccessPin] = []
        /// The default pins this list was offered already (files without the key: 1).
        var defaultsRevision = currentDefaultsRevision

        init(pins: [QuickAccessPin] = []) { self.pins = pins }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            pins = c.decodeLossyArray(QuickAccessPin.self, forKey: .pins)
            defaultsRevision = (try? c.decodeIfPresent(Int.self, forKey: .defaultsRevision)) ?? 1
        }
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let options: Options
    private let broadcaster = ChangeBroadcaster<[QuickAccessPin]>()

    private init(store: DocumentStore<Document>, environment: StoreEnvironment, options: Options) {
        self.store = store
        self.environment = environment
        self.options = options
        addNewDefaultPins()
    }

    /// Pins the home folder once in lists written before it became a default pin: at the top,
    /// unless it is pinned already or the user removed every pin. Unpinning it afterwards lasts.
    private func addNewDefaultPins() {
        guard store.read(\.defaultsRevision) < Document.currentDefaultsRevision else { return }
        let home = QuickAccessTarget.folder(environment.bookmarks.bookmark(for: environment.homeDirectory))
        let offersHome = options.defaultFolders.contains { $0.standardizedFileURL.path == environment.homeDirectory.standardizedFileURL.path }
        let date = environment.clock.now()
        _ = store.mutateReturningDocument { document in
            document.defaultsRevision = Document.currentDefaultsRevision
            guard offersHome, !document.pins.isEmpty, !document.pins.contains(where: { sameTarget($0.target, home) }) else { return }
            document.pins.insert(QuickAccessPin(target: home, dateAdded: date), at: 0)
        }
    }

    private static func defaultDocument(environment: StoreEnvironment, options: Options) -> Document {
        let date = environment.clock.now()
        return Document(pins: options.defaultFolders.map {
            QuickAccessPin(target: .folder(environment.bookmarks.bookmark(for: $0)), dateAdded: date)
        })
    }

    /// Opens the store, reading its file off the caller's thread. A store without a file starts
    /// with the default pins.
    public static func open(_ environment: StoreEnvironment, options: Options = .standard) async -> QuickAccessStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.quickAccess)
        let store = await DocumentStore.open(configuration) { defaultDocument(environment: environment, options: options) }
        return QuickAccessStore(store: store, environment: environment, options: options)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment, options: Options = .standard) -> QuickAccessStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.quickAccess)
        let store = DocumentStore.openSynchronously(configuration) { defaultDocument(environment: environment, options: options) }
        return QuickAccessStore(store: store, environment: environment, options: options)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// The pins in order.
    public var pins: [QuickAccessPin] { store.read(\.pins) }

    /// Changes of the pins (the current pins first); every window observes the same store.
    public func changes() -> AsyncStream<[QuickAccessPin]> {
        broadcaster.stream(initial: pins)
    }

    private func publish(_ document: Document) { broadcaster.yield(document.pins) }

    /// Whether two targets are the same pin: file-system targets by their last known path,
    /// virtual locations by `Location` equality (tag views compare names case- and
    /// normalization-insensitively, SEARCH-G011).
    private func sameTarget(_ lhs: QuickAccessTarget, _ rhs: QuickAccessTarget) -> Bool {
        switch (lhs, rhs) {
        case (.location(let a), .location(let b)):
            return a == b
        case (.folder(let a), .folder(let b)), (.savedSearch(let a), .savedSearch(let b)), (.folder(let a), .savedSearch(let b)), (.savedSearch(let a), .folder(let b)):
            return a.comparablePath(homeDirectory: environment.homeDirectory) == b.comparablePath(homeDirectory: environment.homeDirectory)
        default:
            return false
        }
    }

    // MARK: Queries

    /// The pin of a folder (by its last known path).
    public func pin(for url: URL) -> QuickAccessPin? {
        let wanted = QuickAccessTarget.folder(.path(url.standardizedFileURL.path))
        return pins.first { sameTarget($0.target, wanted) }
    }

    /// The pin of a virtual location.
    public func pin(for location: Location) -> QuickAccessPin? {
        if let url = location.folderURL { return pin(for: url) }
        let wanted = QuickAccessTarget.location(location)
        return pins.first { sameTarget($0.target, wanted) }
    }

    /// Whether a folder is pinned.
    public func isPinned(_ url: URL) -> Bool { pin(for: url) != nil }

    /// Whether a location is pinned.
    public func isPinned(_ location: Location) -> Bool { pin(for: location) != nil }

    /// The position of a pin.
    public func index(of id: UUID) -> Int? { pins.firstIndex { $0.id == id } }

    // MARK: Pinning

    private func insert(_ target: QuickAccessTarget, at index: Int?) -> PinResult {
        let date = environment.clock.now()
        let outcome = store.mutateReturningDocument { document -> PinResult in
            if let existing = document.pins.first(where: { sameTarget($0.target, target) }) { return .alreadyPinned(existing) }
            let pin = QuickAccessPin(target: target, dateAdded: date)
            let position = min(max(index ?? document.pins.count, 0), document.pins.count)
            document.pins.insert(pin, at: position)
            return .pinned(pin)
        }
        if outcome.changed { publish(outcome.document) }
        return outcome.result
    }

    /// Pins a folder (appended, or inserted at `index`, PANE-028). Files are refused; a folder
    /// that is pinned already is left where it is.
    public func pin(_ folder: URL, at index: Int? = nil) async -> PinResult {
        let environment = environment
        let prepared = await store.file.worker.run { () -> (Bool, StoredBookmark) in
            (SystemBookmarkResolver.isDirectory(folder), environment.bookmarks.bookmark(for: folder))
        }
        guard prepared.0 else { return .refusedNotAFolder(folder) }
        let isSavedSearch = folder.pathExtension.lowercased() == "savedsearch"
        return insert(isSavedSearch ? .savedSearch(prepared.1) : .folder(prepared.1), at: index)
    }

    /// Pins several folders in selection order (PANE-043); files are refused individually.
    public func pin(_ folders: [URL], at index: Int? = nil) async -> [PinResult] {
        var results: [PinResult] = []
        var position = index
        for folder in folders {
            let result = await pin(folder, at: position)
            if case .pinned = result, let current = position { position = current + 1 }
            results.append(result)
        }
        return results
    }

    /// Pins a virtual location (Trash, Libraries, This Mac, a tag view …). A file-system folder
    /// location is pinned as a folder.
    public func pin(_ location: Location, at index: Int? = nil) async -> PinResult {
        if let url = location.folderURL { return await pin(url, at: index) }
        return insert(.location(location), at: index)
    }

    /// Pins a saved search file (D-59).
    public func pinSavedSearch(_ file: URL, at index: Int? = nil) async -> PinResult {
        let environment = environment
        let bookmark = await store.file.worker.run { environment.bookmarks.bookmark(for: file) }
        return insert(.savedSearch(bookmark), at: index)
    }

    // MARK: Unpinning and undo

    /// Unpins by ID; returns the removed pin and its position for undo.
    @discardableResult
    public func unpin(id: UUID) -> RemovedPin? {
        let outcome = store.mutateReturningDocument { document -> RemovedPin? in
            guard let index = document.pins.firstIndex(where: { $0.id == id }) else { return nil }
            return RemovedPin(pin: document.pins.remove(at: index), index: index)
        }
        if outcome.changed { publish(outcome.document) }
        return outcome.result
    }

    /// Unpins a folder.
    @discardableResult
    public func unpin(_ url: URL) -> RemovedPin? {
        pin(for: url).flatMap { unpin(id: $0.id) }
    }

    /// Unpins a location.
    @discardableResult
    public func unpin(_ location: Location) -> RemovedPin? {
        pin(for: location).flatMap { unpin(id: $0.id) }
    }

    /// Puts a removed pin back at its former position (Edit ▸ Undo).
    public func restore(_ removed: RemovedPin) {
        let outcome = store.mutateReturningDocument { document in
            guard !document.pins.contains(where: { $0.id == removed.pin.id || sameTarget($0.target, removed.pin.target) }) else { return }
            document.pins.insert(removed.pin, at: min(max(removed.index, 0), document.pins.count))
        }
        if outcome.changed { publish(outcome.document) }
    }

    // MARK: Order (PANE-028, A11Y-G042)

    /// Moves the pin at `source` so it ends at `destination` (indices of the resulting list).
    public func move(from source: Int, to destination: Int) {
        let outcome = store.mutateReturningDocument { document in
            guard document.pins.indices.contains(source) else { return }
            let pin = document.pins.remove(at: source)
            document.pins.insert(pin, at: min(max(destination, 0), document.pins.count))
        }
        if outcome.changed { publish(outcome.document) }
    }

    /// Moves a pin to `index`.
    public func move(id: UUID, to index: Int) {
        guard let source = self.index(of: id) else { return }
        move(from: source, to: index)
    }

    /// Whether Move Up is enabled (not on the first pin).
    public func canMoveUp(_ id: UUID) -> Bool { (index(of: id) ?? 0) > 0 }

    /// Whether Move Down is enabled (not on the last pin).
    public func canMoveDown(_ id: UUID) -> Bool {
        guard let index = index(of: id) else { return false }
        return index < pins.count - 1
    }

    /// `nav.movePinUp`: returns the new position.
    @discardableResult
    public func moveUp(_ id: UUID) -> Int? {
        guard let index = index(of: id), index > 0 else { return nil }
        move(from: index, to: index - 1)
        return index - 1
    }

    /// `nav.movePinDown`: returns the new position.
    @discardableResult
    public func moveDown(_ id: UUID) -> Int? {
        guard let index = index(of: id), index < pins.count - 1 else { return nil }
        move(from: index, to: index + 1)
        return index + 1
    }

    // MARK: Resolution

    /// The pins with their current state: bookmarks are resolved without UI and without
    /// mounting; stale bookmarks and moved targets are refreshed and saved.
    public func resolvedPins() async -> [ResolvedPin] {
        let environment = environment
        let current = pins
        let resolved = await store.file.worker.run {
            current.map { pin -> (BookmarkResolution, String?)? in
                guard let bookmark = pin.target.bookmark else { return nil }
                let resolution = environment.resolve(bookmark)
                let name = resolution.isAvailable ? FileManager.default.displayName(atPath: resolution.url.path) : nil
                return (resolution, name)
            }
        }
        let resolutions = resolved.map { $0?.0 }
        let names = resolved.map { $0?.1 }
        var refreshed: [UUID: QuickAccessTarget] = [:]
        var result: [ResolvedPin] = []
        for (index, (pin, resolution)) in zip(current, resolutions).enumerated() {
            guard let resolution else {
                result.append(ResolvedPin(pin: pin, status: .available, url: nil, volumeName: nil, displayName: nil))
                continue
            }
            var updated = pin
            if let bookmark = resolution.updatedBookmark {
                switch pin.target {
                case .folder: updated.target = .folder(bookmark)
                case .savedSearch: updated.target = .savedSearch(bookmark)
                case .location: break
                }
                refreshed[pin.id] = updated.target
            }
            result.append(ResolvedPin(pin: updated, status: resolution.status, url: resolution.url, volumeName: resolution.volumeName, displayName: names[index]))
        }
        if !refreshed.isEmpty {
            let outcome = store.mutateReturningDocument { document in
                for index in document.pins.indices {
                    if let target = refreshed[document.pins[index].id] { document.pins[index].target = target }
                }
            }
            if outcome.changed { publish(outcome.document) }
        }
        return result
    }

    // MARK: Defaults and imports

    /// "Restore Default Pinned Folders" (`nav.resetDefaultPins`): re-adds the defaults that are
    /// missing (appended in default order) and keeps every user pin. Returns the added pins.
    @discardableResult
    public func restoreDefaultPins() async -> [QuickAccessPin] {
        let environment = environment
        let folders = options.defaultFolders
        let bookmarks = await store.file.worker.run { folders.map { environment.bookmarks.bookmark(for: $0) } }
        let date = environment.clock.now()
        let outcome = store.mutateReturningDocument { document -> [QuickAccessPin] in
            var added: [QuickAccessPin] = []
            for bookmark in bookmarks {
                let target = QuickAccessTarget.folder(bookmark)
                guard !document.pins.contains(where: { sameTarget($0.target, target) }) else { continue }
                let pin = QuickAccessPin(target: target, dateAdded: date)
                document.pins.append(pin)
                added.append(pin)
            }
            return added
        }
        if outcome.changed { publish(outcome.document) }
        return outcome.result
    }

    /// Merges folders without duplicates (Finder sidebar import, MAC-G030). Items that are not
    /// folders are skipped; unreachable ones are pinned and reported as unresolved.
    public func importFolders(_ folders: [URL]) async -> ImportResult {
        let environment = environment
        let prepared = await store.file.worker.run { folders.map { (environment.bookmarks.bookmark(for: $0), SystemBookmarkResolver.exists($0), SystemBookmarkResolver.isDirectory($0)) } }
        return merge(prepared.compactMap { bookmark, exists, isDirectory in
            if exists && !isDirectory { return nil }
            return (QuickAccessTarget.folder(bookmark), !exists)
        })
    }

    /// Merges exported pins (Import Settings, MAC-G075): each is resolved by bookmark first,
    /// then by path; unresolved pins are imported as unavailable and listed.
    public func importPins(_ targets: [QuickAccessTarget]) async -> ImportResult {
        let environment = environment
        let resolved = await store.file.worker.run {
            targets.map { target -> (QuickAccessTarget, Bool) in
                guard let bookmark = target.bookmark else { return (target, false) }
                let resolution = environment.resolve(bookmark)
                let refreshed = resolution.updatedBookmark ?? bookmark
                let updated: QuickAccessTarget = if case .savedSearch = target { .savedSearch(refreshed) } else { .folder(refreshed) }
                return (updated, !resolution.isAvailable)
            }
        }
        return merge(resolved)
    }

    private func merge(_ entries: [(QuickAccessTarget, Bool)]) -> ImportResult {
        let date = environment.clock.now()
        let outcome = store.mutateReturningDocument { document -> ImportResult in
            var result = ImportResult(added: [], skipped: 0, unresolved: [])
            for (target, unresolved) in entries {
                guard !document.pins.contains(where: { sameTarget($0.target, target) }) else {
                    result.skipped += 1
                    continue
                }
                let pin = QuickAccessPin(target: target, dateAdded: date)
                document.pins.append(pin)
                result.added.append(pin)
                if unresolved { result.unresolved.append(pin) }
            }
            return result
        }
        if outcome.changed { publish(outcome.document) }
        return outcome.result
    }

    /// Replaces every pin (Import Settings with Replace).
    public func replacePins(_ pins: [QuickAccessPin]) {
        let outcome = store.mutateReturningDocument { $0.pins = pins }
        if outcome.changed { publish(outcome.document) }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    /// Removes the file; the store returns to the default pins.
    public func reset() {
        store.reset()
        publish(store.document)
    }
}
