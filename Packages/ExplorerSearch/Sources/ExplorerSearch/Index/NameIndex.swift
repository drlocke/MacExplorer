import CoreServices
import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// MacExplorer's own name index for locations Spotlight does not index (SRCH-106) and the
/// automatic addition of frequently used locations (SRCH-104).
///
/// An SQLite database (system library) under `~/Library/Application Support/MacExplorer/NameIndex/`
/// (injectable) with an FTS5 trigram table over the names (case- and diacritic-insensitive).
/// Locations are built by crawling (`DirectoryEnumerating`), kept current with FSEvents
/// (file-level events; the last event id is persisted per location, so the index catches up
/// after a relaunch) and answer name, size, date, kind and tag restrictions in well under a
/// second; contents still go through the text extractors. Builds pause while the
/// ``BackgroundWorkScheduler`` says so (SRCH-105). Turning the index off deletes the database.
public final class NameIndex: Sendable {
    /// The state of one indexed location.
    public enum LocationState: String, Sendable, Hashable, Codable {
        case building
        case ready
        case failed
    }

    /// One indexed location.
    public struct Location: Sendable, Hashable {
        /// The indexed folder.
        public var url: URL
        /// Added by the frequency rule ("Added automatically", SRCH-104).
        public var isAutomatic: Bool
        /// Whether the location is being built, ready or failed.
        public var state: LocationState
        /// The number of indexed items.
        public var itemCount: Int
        /// When the location was last brought up to date.
        public var updated: Date?

        /// "Added automatically" / „Automatisch hinzugefügt“ for automatic locations.
        public var automaticLabel: String? { isAutomatic ? loc("search.ui.nameIndex.automatic") : nil }
    }

    /// The database folder.
    public let directory: URL
    let enumerator: any DirectoryEnumerating
    let scheduler: BackgroundWorkScheduler?
    let queue = DispatchQueue(label: "de.macexplorer.search.nameIndex", qos: .utility)
    private let state = Mutex(State())
    private let batchSize: Int

    struct State: @unchecked Sendable {
        var database: SQLiteDatabase?
        /// Set by ``deleteDatabase()``: work queued by cancelled builds must not recreate it.
        var isDeleted = false
        var locations: [String: Location] = [:]
        var streams: [String: FileEventStream] = [:]
        var buildTasks: [String: Task<Void, Never>] = [:]
    }

    /// - Parameters:
    ///   - directory: the database folder.
    ///   - enumerator: the crawler's directory enumeration.
    ///   - scheduler: pauses builds on battery, Low Power Mode and thermal pressure.
    public init(directory: URL, enumerator: any DirectoryEnumerating = FileManagerDirectoryEnumerator(), scheduler: BackgroundWorkScheduler? = BackgroundWorkScheduler(), batchSize: Int = 2_000) {
        self.directory = directory
        self.enumerator = enumerator
        self.scheduler = scheduler
        self.batchSize = max(1, batchSize)
    }

    /// The database file.
    public var databaseURL: URL { directory.appending(path: "names.sqlite") }

    deinit {
        state.withLock { state in
            for stream in state.streams.values { stream.stop() }
            for task in state.buildTasks.values { task.cancel() }
        }
    }

    // MARK: - Database access (confined to `queue`)

    func withDatabase<T: Sendable>(_ body: @escaping @Sendable (SQLiteDatabase) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                continuation.resume(with: Result { try body(try openDatabase()) })
            }
        }
    }

    /// Opens (and migrates) the database; runs on `queue`.
    private func openDatabase() throws -> SQLiteDatabase {
        let (existing, isDeleted) = state.withLock { ($0.database, $0.isDeleted) }
        if let existing { return existing }
        if isDeleted { throw CancellationError() }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let database = try SQLiteDatabase(url: databaseURL)
        try database.execute(Self.schema)
        state.withLock { $0.database = database }
        return database
    }

    static let schema = """
    PRAGMA journal_mode=WAL;
    PRAGMA synchronous=NORMAL;
    CREATE TABLE IF NOT EXISTS locations(path TEXT PRIMARY KEY, automatic INTEGER NOT NULL DEFAULT 0, state TEXT NOT NULL, last_event_id INTEGER NOT NULL DEFAULT 0, item_count INTEGER NOT NULL DEFAULT 0, updated REAL);
    CREATE TABLE IF NOT EXISTS removed_automatic(path TEXT PRIMARY KEY);
    CREATE TABLE IF NOT EXISTS items(id INTEGER PRIMARY KEY, location TEXT NOT NULL, path TEXT NOT NULL UNIQUE, parent TEXT NOT NULL, name TEXT NOT NULL, kind TEXT NOT NULL, size INTEGER, mtime REAL, ctime REAL, content_type TEXT, tags TEXT, hidden INTEGER NOT NULL DEFAULT 0);
    CREATE INDEX IF NOT EXISTS items_parent ON items(parent);
    CREATE INDEX IF NOT EXISTS items_location ON items(location);
    CREATE VIRTUAL TABLE IF NOT EXISTS item_names USING fts5(name, content='items', content_rowid='id', tokenize='trigram case_sensitive 0 remove_diacritics 1');
    CREATE TRIGGER IF NOT EXISTS items_ai AFTER INSERT ON items BEGIN INSERT INTO item_names(rowid, name) VALUES (new.id, new.name); END;
    CREATE TRIGGER IF NOT EXISTS items_ad AFTER DELETE ON items BEGIN INSERT INTO item_names(item_names, rowid, name) VALUES('delete', old.id, old.name); END;
    CREATE TRIGGER IF NOT EXISTS items_au AFTER UPDATE OF name ON items BEGIN INSERT INTO item_names(item_names, rowid, name) VALUES('delete', old.id, old.name); INSERT INTO item_names(rowid, name) VALUES (new.id, new.name); END;
    """

    // MARK: - Locations

    /// Loads the stored locations, starts watching them and catches up with the changes since
    /// the last run (FSEvents history). Call once at launch while the index is enabled.
    public func open() async throws {
        state.withLock { $0.isDeleted = false }
        let stored = try await withDatabase { database -> [(Location, Int64)] in
            var result: [(Location, Int64)] = []
            try database.query("SELECT path, automatic, state, item_count, updated, last_event_id FROM locations") { row in
                let path = row.text(0) ?? ""
                let location = Location(
                    url: URL(fileURLWithPath: path, isDirectory: true), isAutomatic: row.integer(1) == 1,
                    state: LocationState(rawValue: row.text(2) ?? "") ?? .failed, itemCount: Int(row.integer(3) ?? 0),
                    updated: row.real(4).map(Date.init(timeIntervalSinceReferenceDate:))
                )
                result.append((location, row.integer(5) ?? 0))
                return true
            }
            return result
        }
        for (location, eventID) in stored {
            let path = Self.key(location.url)
            state.withLock { $0.locations[path] = location }
            if location.state == .ready, eventID > 0 {
                startWatching(path, since: FSEventStreamEventId(eventID))
            } else {
                startBuild(path, isAutomatic: location.isAutomatic)
            }
        }
    }

    /// The indexed locations.
    public func locations() -> [Location] {
        state.withLock { Array($0.locations.values) }.sorted { $0.url.path < $1.url.path }
    }

    /// The locations whose build finished (the planner answers them from the index).
    public func readyLocations() -> [URL] {
        state.withLock { $0.locations.values.filter { $0.state == .ready }.map(\.url) }.sorted { $0.path < $1.path }
    }

    /// Makes the manual locations equal to `urls` (`search.nameIndex.locations`): new ones are
    /// built, missing manual ones removed; automatic locations stay.
    public func setLocations(_ urls: [URL]) async throws {
        let wanted = Set(urls.map(Self.key))
        let current = state.withLock { $0.locations }
        for (path, location) in current where !location.isAutomatic && !wanted.contains(path) {
            try await removeLocation(location.url)
        }
        for url in urls where current[Self.key(url)] == nil {
            try await addLocation(url)
        }
    }

    /// Adds a location and builds it in the background.
    public func addLocation(_ url: URL, isAutomatic: Bool = false) async throws {
        let path = Self.key(url)
        guard state.withLock({ $0.locations[path] }) == nil else { return }
        let location = Location(url: URL(fileURLWithPath: path, isDirectory: true), isAutomatic: isAutomatic, state: .building, itemCount: 0, updated: nil)
        state.withLock { state in
            state.locations[path] = location
            state.isDeleted = false
        }
        try await withDatabase { database in
            try database.run("INSERT OR REPLACE INTO locations(path, automatic, state, last_event_id, item_count) VALUES (?, ?, 'building', 0, 0)", [.text(path), .integer(isAutomatic ? 1 : 0)])
            if !isAutomatic { try database.run("DELETE FROM removed_automatic WHERE path = ?", [.text(path)]) }
        }
        startBuild(path, isAutomatic: isAutomatic)
    }

    /// Removes a location and its entries; a removed automatic location is never added
    /// automatically again (SRCH-104).
    public func removeLocation(_ url: URL) async throws {
        let path = Self.key(url)
        let removed = state.withLock { state -> Location? in
            state.streams.removeValue(forKey: path)?.stop()
            state.buildTasks.removeValue(forKey: path)?.cancel()
            return state.locations.removeValue(forKey: path)
        }
        try await withDatabase { database in
            try database.transaction {
                try database.run("DELETE FROM items WHERE location = ?", [.text(path)])
                try database.run("DELETE FROM locations WHERE path = ?", [.text(path)])
                if removed?.isAutomatic == true { try database.run("INSERT OR IGNORE INTO removed_automatic(path) VALUES (?)", [.text(path)]) }
            }
        }
    }

    /// Rebuilds a location from scratch.
    public func rebuild(_ url: URL) async throws {
        let path = Self.key(url)
        guard let location = state.withLock({ $0.locations[path] }) else { return }
        state.withLock { state in
            state.streams.removeValue(forKey: path)?.stop()
            state.buildTasks.removeValue(forKey: path)?.cancel()
            state.locations[path]?.state = .building
        }
        startBuild(path, isAutomatic: location.isAutomatic)
    }

    /// Turns the index off: stops every stream and build and deletes the database folder
    /// (after the database work already queued has finished).
    public func deleteDatabase() async throws {
        let database = state.withLock { state -> SQLiteDatabase? in
            for stream in state.streams.values { stream.stop() }
            for task in state.buildTasks.values { task.cancel() }
            state.streams.removeAll()
            state.buildTasks.removeAll()
            state.locations.removeAll()
            state.isDeleted = true
            defer { state.database = nil }
            return state.database
        }
        let directory = directory
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            queue.async {
                database?.close()
                continuation.resume(with: Result {
                    if FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) {
                        try FileManager.default.removeItem(at: directory)
                    }
                })
            }
        }
    }

    /// Waits until no location is building (tests, diagnostics).
    public func waitUntilIdle() async {
        while true {
            let tasks = state.withLock { Array($0.buildTasks.values) }
            if tasks.isEmpty { return }
            for task in tasks { await task.value }
        }
    }

    // MARK: - Automatic addition (SRCH-104)

    /// Whether a folder qualifies for automatic addition: opened on at least 5 different days
    /// within the last 30 days.
    public static func qualifiesForAutomaticAddition(visitDates: [Date], now: Date, calendar: Calendar = .current, days: Int = 5, window: Int = 30) -> Bool {
        guard let start = calendar.date(byAdding: .day, value: -window, to: now) else { return false }
        let distinctDays = Set(visitDates.filter { $0 >= start && $0 <= now }.map { calendar.startOfDay(for: $0) })
        return distinctDays.count >= days
    }

    /// Adds a folder of a volume Spotlight does not index when it qualifies and was never
    /// removed by the user. Returns whether it was added.
    @discardableResult
    public func considerAutomaticAddition(of folder: URL, visitDates: [Date], now: Date, isIndexedBySpotlight: Bool, calendar: Calendar = .current) async throws -> Bool {
        guard !isIndexedBySpotlight, Self.qualifiesForAutomaticAddition(visitDates: visitDates, now: now, calendar: calendar) else { return false }
        let path = Self.key(folder)
        guard state.withLock({ $0.locations[path] }) == nil else { return false }
        let wasRemoved = try await withDatabase { database -> Bool in
            var found = false
            try database.query("SELECT 1 FROM removed_automatic WHERE path = ?", [.text(path)]) { _ in
                found = true
                return false
            }
            return found
        }
        guard !wasRemoved else { return false }
        try await addLocation(folder, isAutomatic: true)
        return true
    }

    // MARK: - Building

    private func startBuild(_ path: String, isAutomatic: Bool) {
        let task = Task.detached(priority: .utility) { [self] in
            do {
                let startID = FileEventStream.currentEventID
                let count = try await build(path)
                try Task.checkCancellation()
                try await withDatabase { database in
                    try database.run(
                        "UPDATE locations SET state = 'ready', item_count = ?, updated = ?, last_event_id = ? WHERE path = ?",
                        [.integer(Int64(count)), .real(Date().timeIntervalSinceReferenceDate), .integer(Int64(startID)), .text(path)]
                    )
                }
                state.withLock { state in
                    state.locations[path]?.state = .ready
                    state.locations[path]?.itemCount = count
                    state.locations[path]?.updated = Date()
                    state.buildTasks.removeValue(forKey: path)
                }
                // Events since the start of the build are replayed, so nothing is missed.
                startWatching(path, since: startID)
            } catch {
                if error is CancellationError || Task.isCancelled {
                    state.withLock { _ = $0.buildTasks.removeValue(forKey: path) }
                    return
                }
                Log.search.error("Name index build failed for \(path, privacy: .private): \(ExplorerError.logDescription(of: error), privacy: .public)")
                state.withLock { state in
                    state.locations[path]?.state = .failed
                    state.buildTasks.removeValue(forKey: path)
                }
                try? await withDatabase { database in
                    try database.run("UPDATE locations SET state = 'failed' WHERE path = ?", [.text(path)])
                }
            }
        }
        state.withLock { $0.buildTasks[path] = task }
    }

    /// Crawls a location and replaces its entries; returns the number of items.
    func build(_ path: String) async throws -> Int {
        let root = URL(fileURLWithPath: path, isDirectory: true)
        try await withDatabase { database in
            try database.run("DELETE FROM items WHERE location = ?", [.text(path)])
        }
        var pending = [root]
        var count = 0
        let options = DirectoryEnumerationOptions(includesHiddenItems: true, isRecursive: false, descendsIntoPackages: true, excludedPaths: DirectoryEnumerationOptions.crawlerExclusions)
        while !pending.isEmpty {
            try Task.checkCancellation()
            if let scheduler { try await scheduler.waitUntilAllowed() }
            let directory = pending.removeLast()
            var items: [FileItem] = []
            do {
                for try await batch in enumerator.enumerate(directory, options: options) { items += batch }
            } catch {
                Log.search.debug("Name index skips \(directory.path(percentEncoded: false), privacy: .private)")
                continue
            }
            for item in items where (item.kind == .folder || item.kind == .package) && !item.flags.contains(.mountPoint)
                && !SearchPaths.alwaysExcludedNames.contains(item.name) && item.name != ".Trashes" {
                pending.append(item.url)
            }
            let rows = items.map { Self.row(for: $0, location: path) }
            count += rows.count
            try await withDatabase { database in
                try database.transaction {
                    for row in rows { try Self.upsert(row, into: database) }
                }
            }
        }
        return count
    }

    struct Row: Sendable {
        var location: String
        var path: String
        var parent: String
        var name: String
        var kind: String
        var size: Int64?
        var modified: Date?
        var created: Date?
        var contentType: String?
        var tags: [String]
        var isHidden: Bool
    }

    static func row(for item: FileItem, location: String) -> Row {
        let path = key(item.url)
        return Row(
            location: location, path: path, parent: (path as NSString).deletingLastPathComponent, name: item.displayName.precomposedStringWithCanonicalMapping,
            kind: item.kind.rawValue, size: item.size, modified: item.dateModified, created: item.dateCreated, contentType: item.contentType?.identifier,
            tags: item.tags.map(\.name), isHidden: item.isHiddenByFlagOrName
        )
    }

    static func upsert(_ row: Row, into database: SQLiteDatabase) throws {
        try database.run(
            """
            INSERT INTO items(location, path, parent, name, kind, size, mtime, ctime, content_type, tags, hidden) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(path) DO UPDATE SET location = excluded.location, parent = excluded.parent, name = excluded.name, kind = excluded.kind,
            size = excluded.size, mtime = excluded.mtime, ctime = excluded.ctime, content_type = excluded.content_type, tags = excluded.tags, hidden = excluded.hidden
            """,
            [
                .text(row.location), .text(row.path), .text(row.parent), .text(row.name), .text(row.kind), row.size.map { .integer($0) } ?? .null,
                row.modified.map { .real($0.timeIntervalSinceReferenceDate) } ?? .null, row.created.map { .real($0.timeIntervalSinceReferenceDate) } ?? .null,
                row.contentType.map { .text($0) } ?? .null, row.tags.isEmpty ? .null : .text(row.tags.joined(separator: "\n")), .integer(row.isHidden ? 1 : 0),
            ]
        )
    }

    // MARK: - Watching

    private func startWatching(_ path: String, since eventID: FSEventStreamEventId) {
        let handlerQueue = queue
        // FSEvents reports resolved paths (`/private/var/…` for `/var/…`); removed items can no
        // longer be canonicalized through the file system, so events are mapped by prefix. The
        // stream watches the resolved path too: the FSEvents client resolves only paths that
        // exist, so a location watched while it is renamed away would otherwise never see
        // itself come back.
        let resolvedRoot = Self.resolvedPath(path)
        let stream = FileEventStream(paths: [resolvedRoot], sinceWhen: eventID, latency: 0.3, queue: DispatchQueue(label: "de.macexplorer.search.nameIndex.events", qos: .utility)) { [weak self] events in
            guard let self else { return }
            handlerQueue.async { self.apply(events, location: path, resolvedLocation: resolvedRoot) }
        }
        guard let stream, stream.start() else {
            Log.search.error("Name index cannot watch \(path, privacy: .private)")
            return
        }
        state.withLock { $0.streams[path] = stream }
    }

    /// The path of a location with every symbolic link resolved (`realpath`), as FSEvents
    /// reports it. A location that does not exist (renamed or removed, watched until it comes
    /// back) resolves through its nearest existing ancestor; the path itself when nothing
    /// resolves.
    static func resolvedPath(_ path: String) -> String {
        var ancestor = path
        var missing: [String] = []
        while true {
            if let resolved = realpath(ancestor, nil) {
                defer { free(resolved) }
                let base = String(cString: resolved)
                guard !missing.isEmpty else { return base }
                return (base == "/" ? "" : base) + "/" + missing.reversed().joined(separator: "/")
            }
            let failure = errno
            let parent = (ancestor as NSString).deletingLastPathComponent
            guard failure == ENOENT, !parent.isEmpty, parent != ancestor else { return path }
            missing.append((ancestor as NSString).lastPathComponent)
            ancestor = parent
        }
    }

    /// The index path of an event path: below `resolvedLocation` it is rebased onto `location`,
    /// otherwise canonicalized; `nil` for events outside the location.
    static func indexPath(ofEvent eventPath: String, location: String, resolvedLocation: String) -> String? {
        let standardized = (eventPath as NSString).standardizingPath
        if resolvedLocation != location, SearchPaths.isPath(standardized, inside: resolvedLocation) {
            let rest = standardized.dropFirst(resolvedLocation == "/" ? 0 : resolvedLocation.count)
            let rebased = location == "/" ? String(rest) : location + rest
            return rebased.isEmpty ? "/" : rebased
        }
        let canonical = SearchPaths.canonicalPath(eventPath)
        return SearchPaths.isPath(canonical, inside: location) ? canonical : nil
    }

    /// Applies file events to the index; runs on `queue`.
    func apply(_ events: [FileEventStream.Event], location: String, resolvedLocation: String? = nil) {
        guard state.withLock({ $0.locations[location] != nil }), let database = try? openDatabase() else { return }
        var needsRescan = false
        var latest: FSEventStreamEventId = 0
        do {
            try database.transaction {
                for event in events {
                    latest = max(latest, event.id)
                    if event.isHistoryDone { continue }
                    if event.mustRescan {
                        needsRescan = true
                        continue
                    }
                    guard let path = Self.indexPath(ofEvent: event.path, location: location, resolvedLocation: resolvedLocation ?? location) else { continue }
                    if path == location {
                        // The location itself was renamed, moved away or back, or removed: the
                        // streams have no WatchRoot (OPS-G019), so this replaces RootChanged.
                        // The rebuild empties a vanished location and refills a returned one.
                        if event.isRenamedOrRemoved { needsRescan = true }
                        continue
                    }
                    let url = URL(fileURLWithPath: path)
                    if let item = FileManagerDirectoryEnumerator.makeItem(url) {
                        try Self.upsert(Self.row(for: item, location: location), into: database)
                        if item.kind == .folder, event.flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemRenamed) != 0 {
                            try indexSubtree(url, location: location, database: database)
                        }
                    } else {
                        try database.run("DELETE FROM items WHERE path = ? OR (path >= ? AND path < ?)", [.text(path), .text(path + "/"), .text(path + "0")])
                    }
                }
                if latest > 0 {
                    try database.run("UPDATE locations SET last_event_id = ?, updated = ? WHERE path = ?", [.integer(Int64(latest)), .real(Date().timeIntervalSinceReferenceDate), .text(location)])
                }
            }
        } catch {
            Log.search.error("Name index update failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
        if needsRescan, let current = state.withLock({ $0.locations[location] }) {
            Task { try? await rebuild(current.url) }
        }
    }

    /// Indexes a moved-in folder synchronously (small subtrees; runs on `queue`). Folders that are
    /// only in the cloud are not loaded, like in the crawl (DEV-067).
    func indexSubtree(_ url: URL, location: String, database: SQLiteDatabase) throws {
        try withIOPolicy(.doNotMaterialize) {
            guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: FileManagerDirectoryEnumerator.resourceKeys, options: []) else { return }
            for case let child as URL in enumerator {
                guard let item = FileManagerDirectoryEnumerator.makeItem(child) else { continue }
                try Self.upsert(Self.row(for: item, location: location), into: database)
            }
        }
    }

    // MARK: - Searching

    /// The indexed items below `root` that can match `query` (name terms narrow the candidates
    /// through the trigram table; the evaluator decides).
    public func candidates(under root: URL, recursive: Bool, query: SearchQuery, includesHiddenItems: Bool) async throws -> [FileItem] {
        let rootPath = Self.key(root)
        let needles = Self.trigramNeedles(for: query)
        return try await withDatabase { database in
            var items: [FileItem] = []
            var sql = "SELECT items.path, items.name, items.kind, items.size, items.mtime, items.ctime, items.content_type, items.tags, items.hidden FROM items"
            var values: [SQLiteDatabase.Value] = []
            var conditions: [String] = []
            if let needle = needles.first {
                sql += " JOIN item_names ON items.id = item_names.rowid"
                conditions.append("item_names MATCH ?")
                values.append(.text("\"" + needle.replacingOccurrences(of: "\"", with: "\"\"") + "\""))
            }
            if recursive {
                if rootPath == "/" {
                    conditions.append("items.path >= '/'")
                } else {
                    conditions.append("items.path >= ? AND items.path < ?")
                    values += [.text(rootPath + "/"), .text(rootPath + "0")]
                }
            } else {
                conditions.append("items.parent = ?")
                values.append(.text(rootPath))
            }
            if !includesHiddenItems { conditions.append("items.hidden = 0") }
            sql += " WHERE " + conditions.joined(separator: " AND ")
            try database.query(sql, values) { row in
                if let item = Self.item(from: row) { items.append(item) }
                return true
            }
            return items
        }
    }

    /// The longest literal parts (≥ 3 characters, the trigram minimum) of the positive name
    /// terms, longest first.
    static func trigramNeedles(for query: SearchQuery) -> [String] {
        let conjunctTerms = query.conjuncts.compactMap { conjunct -> SearchQuery.Term? in
            if case .term(let term) = conjunct { return term }
            return nil
        }
        return conjunctTerms
            .map { FileNameCodec.display(fromPOSIX: $0.hasWildcards ? $0.longestLiteralSegment : $0.text).precomposedStringWithCanonicalMapping }
            .filter { $0.count >= 3 }
            .sorted { $0.count > $1.count }
    }

    static func item(from row: SQLiteDatabase.Row) -> FileItem? {
        guard let path = row.text(0), let name = row.text(1) else { return nil }
        let kind = ItemKind(rawValue: row.text(2) ?? "") ?? .file
        let url = URL(fileURLWithPath: path, isDirectory: kind == .folder)
        let type = row.text(6).flatMap { UTType($0) } ?? (kind == .folder ? .folder : UTType(filenameExtension: (path as NSString).pathExtension))
        var flags: ItemFlags = row.integer(8) == 1 ? [.hidden] : []
        if kind == .package { flags.insert(.package) }
        let fileName = (path as NSString).lastPathComponent
        return FileItem(
            url: url, name: fileName, displayName: name, kind: kind, contentType: type,
            typeDescription: TypeDescriptionResolver.shared.typeDescription(kind: kind, name: fileName, contentType: type), size: row.integer(3), dateCreated: row.real(5).map(Date.init(timeIntervalSinceReferenceDate:)),
            dateModified: row.real(4).map(Date.init(timeIntervalSinceReferenceDate:)), flags: flags,
            tags: (row.text(7)?.split(separator: "\n").map { FinderTag(name: String($0)) }) ?? []
        )
    }

    static func key(_ url: URL) -> String {
        SearchPaths.canonicalPath(url.standardizedFileURL.path(percentEncoded: false))
    }
}

/// Answers crawled sub-plans inside ready name-index locations (SRCH-106).
public struct NameIndexBackend: SearchBackend {
    /// The index that answers the sub-plans.
    public let index: NameIndex
    private let pool = BlockingWorkPool(label: "nameIndex.evaluate", width: 4)

    /// Creates a backend.
    public init(index: NameIndex) {
        self.index = index
    }

    /// Answers the roots of the sub-plan from the index and evaluates the candidates.
    public func run(_ subPlan: SearchSubPlan, job: SearchJob) -> AsyncThrowingStream<BackendEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: BackendEvent.self, throwing: (any Error).self)
        let task = Task {
            let contentMatcher = subPlan.matchesContentsForTerms || job.query.restrictsContents ? job.contentMatcher : nil
            let matcher = job.matcher(for: subPlan, contentMatcher: contentMatcher)
            let filter = job.resultFilter(for: subPlan)
            do {
                for root in subPlan.roots {
                    try Task.checkCancellation()
                    var items = try await index.candidates(under: root, recursive: subPlan.isRecursive, query: job.query, includesHiddenItems: subPlan.includesHiddenItems)
                    items = items.filter(filter.accepts)
                    continuation.yield(.scanned(folders: 0, items: items.count))
                    let keys = matcher.metadataKeys
                    if !keys.isEmpty {
                        let unfiltered = items
                        let cheap = await pool.perform { _ in unfiltered.filter(matcher.passesCheapConjuncts) }
                        items = await job.metadata.loading(keys, into: cheap, allowsSpotlight: false)
                    }
                    let snapshot = items
                    let hits = await pool.perform { flag in
                        var hits: [SearchHit] = []
                        for item in snapshot {
                            if flag.isCancelled { break }
                            if let hit = matcher.hit(for: item, source: .nameIndex) { hits.append(hit) }
                        }
                        return hits
                    }
                    if !hits.isEmpty { continuation.yield(.hits(hits)) }
                }
                continuation.yield(.gathered)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }
}
