import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// Recent files, frequent folders and Go ▸ Recent Folders (PANE-042, PANE-044, PANE-046,
/// PANE-047, NAV-141, NAV-142, NAV-064, D-36).
///
/// - **Frequent folders**: user navigations into file-system folders that stayed on screen for at
///   least ``minimumVisitDwell`` (or where an item was opened) record a visit; the ranking is the
///   frecency score of ``FrecencyScoring`` computed on read. The start location, volume roots,
///   temporary directories, package contents and folders removed with "Remove from Quick Access"
///   are never recorded; removals persist until Clear MacExplorer History or until
///   `privacy.showFrequentFolders` is switched off and on again.
/// - **Recent folders**: the last 10 distinct folders the user navigated to (Go ▸ Recent
///   Folders); recorded folders are handed to ``Options/onFolderRecorded`` (the app passes them
///   to `NSDocumentController.noteNewRecentDocumentURL(_:)`). Gated by
///   `privacy.showFrequentFolders` (D-36).
/// - **Recent files**: every file opened from MacExplorer, merged on read with the Spotlight
///   recents of other apps (``recentFiles(merging:limit:)``). Folders, applications and
///   executables are excluded. Entries removed by the user or older than the baseline set by
///   Clear MacExplorer History stay hidden until the file is used again.
///
/// Only navigations with ``VisitOrigin/user`` count: restoration, external requests, spring hops
/// and programmatic navigations never change anything.
///
/// The refreshes (``frequentFolders(limit:excluding:)``, ``recentFolders(limit:)``,
/// ``recentFiles(merging:limit:)``, ``seedFromFinder(_:)``) are background work: they never touch
/// a path inside a privacy-protected location (Desktop, Documents, Downloads, iCloud Drive, other
/// volumes …) unless ``backgroundAccess`` allows it, so they never trigger a consent prompt
/// (NAV-151). Such entries keep their last known path until access is granted.
public final class RecentItemsStore: PersistentStore {
    /// Why a navigation happened.
    public enum VisitOrigin: String, Hashable, Sendable, CaseIterable {
        /// The user navigated (click, keys, address bar, Go menu …).
        case user
        /// Session restore.
        case restoration
        /// An external request (Apple Event, URL scheme, Services).
        case external
        /// A spring-loaded hop during a drag (NAV-G011).
        case springHop
        /// Any other navigation MacExplorer made on its own.
        case programmatic
    }

    /// The privacy switches of Settings ▸ Privacy ▸ Home (PANE-050).
    public struct Privacy: Hashable, Sendable {
        /// `privacy.showRecentFiles`.
        public var showRecentFiles: Bool
        /// `privacy.showFrequentFolders` (also gates Go ▸ Recent Folders, D-36).
        public var showFrequentFolders: Bool

        public init(showRecentFiles: Bool = true, showFrequentFolders: Bool = true) {
            self.showRecentFiles = showRecentFiles
            self.showFrequentFolders = showFrequentFolders
        }

        /// The switches from the settings.
        public init(settings: AppSettings) {
            self.init(showRecentFiles: settings.privacy.showRecentFiles, showFrequentFolders: settings.privacy.showFrequentFolders)
        }
    }

    /// Store-specific options.
    public struct Options: Sendable {
        /// Folders below these paths are never recorded as frequent (temporary directories).
        public var excludedRoots: [String]
        /// The ranking formula.
        public var scoring: FrecencyScoring
        /// Called with every folder recorded for Go ▸ Recent Folders (the app forwards it to
        /// `NSDocumentController.noteNewRecentDocumentURL(_:)` on the main actor).
        public var onFolderRecorded: (@Sendable (URL) -> Void)?
        /// The number of tracked frequent folders (lowest scores are dropped beyond it).
        public var trackedFolderLimit: Int
        /// Visits kept per folder.
        public var visitsPerFolder: Int
        /// Files opened from MacExplorer that are remembered.
        public var recentFileLimit: Int

        public init(
            excludedRoots: [String] = Options.temporaryRoots,
            scoring: FrecencyScoring = .standard,
            onFolderRecorded: (@Sendable (URL) -> Void)? = nil,
            trackedFolderLimit: Int = 500,
            visitsPerFolder: Int = 100,
            recentFileLimit: Int = 300
        ) {
            self.excludedRoots = excludedRoots
            self.scoring = scoring
            self.onFolderRecorded = onFolderRecorded
            self.trackedFolderLimit = trackedFolderLimit
            self.visitsPerFolder = visitsPerFolder
            self.recentFileLimit = recentFileLimit
        }

        /// `NSTemporaryDirectory()`, `/private/var/folders`, `/private/tmp` (and their `/var`,
        /// `/tmp` spellings), NAV-142.
        public static var temporaryRoots: [String] {
            let temporary = URL(fileURLWithPath: NSTemporaryDirectory()).standardizedFileURL.path
            let resolved = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path
            return Array(Set([temporary, resolved, "/private/var/folders", "/var/folders", "/private/tmp", "/tmp"])).sorted()
        }
    }

    /// A ranked frequent folder.
    public struct FrequentFolder: Hashable, Sendable {
        /// The current location of the folder.
        public var url: URL
        /// The frecency score at the time of the query.
        public var score: Double
        /// The number of recorded visits.
        public var visitCount: Int
        /// The last visit.
        public var lastVisit: Date
    }

    /// An entry of Go ▸ Recent Folders.
    public struct RecentFolder: Hashable, Sendable {
        public var url: URL
        /// When the user navigated there last.
        public var date: Date
    }

    /// A recent file reported by Spotlight (`kMDItemLastUsedDate`, other apps included).
    public struct ExternalRecent: Hashable, Sendable {
        public var url: URL
        /// `kMDItemLastUsedDate`.
        public var lastUsed: Date
        /// Folders, applications and executables are dropped.
        public var isFolder: Bool
        public var isApplication: Bool

        public init(url: URL, lastUsed: Date, isFolder: Bool = false, isApplication: Bool = false) {
            self.url = url
            self.lastUsed = lastUsed
            self.isFolder = isFolder
            self.isApplication = isApplication
        }
    }

    /// A row of Home ▸ Recent (PANE-046, D-28).
    public struct RecentFile: Hashable, Sendable {
        /// The file.
        public var url: URL
        /// Date accessed: the newer of MacExplorer's own record and Spotlight's last-use date.
        public var dateAccessed: Date
        /// How often MacExplorer opened it (the "Times opened" column).
        public var timesOpened: Int
        /// Whether the file is reachable (offline or missing files are dimmed).
        public var isAvailable: Bool
    }

    /// What ``hideRecent(_:)`` hid (for undo).
    public struct HiddenRecents: Hashable, Sendable {
        fileprivate var previous: [String: Date?]
    }

    /// What ``hideFrequent(_:)`` hid (for undo).
    public struct HiddenFrequent: Hashable, Sendable {
        fileprivate var path: String
        fileprivate var wasHidden: Bool
    }

    /// How long a folder must stay on screen to count as a visit (PANE-042).
    public static let minimumVisitDwell: TimeInterval = 2
    /// Go ▸ Recent Folders length (NAV-141).
    public static let recentFolderLimit = 10

    /// Whether a folder shown from `start` until `end` counts as a visit.
    public static func qualifiesAsVisit(shownFrom start: Date, until end: Date) -> Bool {
        end.timeIntervalSince(start) >= minimumVisitDwell
    }

    // MARK: Document

    struct FolderRecord: Codable, Hashable, Sendable {
        var bookmark: StoredBookmark
        var visits: [Date]
    }

    struct DatedBookmark: Codable, Hashable, Sendable {
        var bookmark: StoredBookmark
        var date: Date
    }

    struct FileRecord: Codable, Hashable, Sendable {
        var bookmark: StoredBookmark
        var lastOpened: Date
        var openCount: Int
    }

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["folders", "recentFolders", "recentFiles", "hiddenRecents", "hiddenFrequent", "recentsBaseline", "finderSeeded"]
        var folders: [FolderRecord] = []
        var recentFolders: [DatedBookmark] = []
        var recentFiles: [FileRecord] = []
        /// Path → the date the entry was removed from Recent.
        var hiddenRecents: [String: Date] = [:]
        /// Paths removed from the frequent list.
        var hiddenFrequent: [String] = []
        /// Clear MacExplorer History: recents used before this date are hidden.
        var recentsBaseline: Date?
        var finderSeeded = false

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            folders = c.decodeLossyArray(FolderRecord.self, forKey: .folders)
            recentFolders = c.decodeLossyArray(DatedBookmark.self, forKey: .recentFolders)
            recentFiles = c.decodeLossyArray(FileRecord.self, forKey: .recentFiles)
            hiddenRecents = (try? c.decodeIfPresent([String: Date].self, forKey: .hiddenRecents)) ?? [:]
            hiddenFrequent = c.decodeLossyArray(String.self, forKey: .hiddenFrequent)
            recentsBaseline = try? c.decodeIfPresent(Date.self, forKey: .recentsBaseline)
            finderSeeded = (try? c.decodeIfPresent(Bool.self, forKey: .finderSeeded)) ?? false
        }
    }

    /// A snapshot for observers.
    public struct Snapshot: Hashable, Sendable {
        /// The privacy switches in effect.
        public var privacy: Privacy
        /// A counter that changes with every change of the stored data.
        public var generation: Int
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let options: Options
    private let state = Mutex((privacy: Privacy(), generation: 0, access: PrivacyProtectedLocations.BackgroundAccess.unprotectedOnly))
    private let broadcaster = ChangeBroadcaster<Snapshot>()

    private init(store: DocumentStore<Document>, environment: StoreEnvironment, options: Options) {
        self.store = store
        self.environment = environment
        self.options = options
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment, options: Options = Options()) async -> RecentItemsStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.recentItems)
        return RecentItemsStore(store: await DocumentStore.open(configuration) { Document() }, environment: environment, options: options)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment, options: Options = Options()) -> RecentItemsStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.recentItems)
        return RecentItemsStore(store: DocumentStore.openSynchronously(configuration) { Document() }, environment: environment, options: options)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// The privacy switches in effect.
    public var privacy: Privacy { state.withLock { $0.privacy } }

    /// Which privacy-protected locations the refreshes may touch (NAV-151). Nothing protected
    /// until the app reports Full Disk Access or the protected folders the user opened.
    public var backgroundAccess: PrivacyProtectedLocations.BackgroundAccess { state.withLock { $0.access } }

    /// Updates ``backgroundAccess`` (the app calls it when the Full Disk Access probe answers
    /// and when tabs open protected folders).
    public func setBackgroundAccess(_ access: PrivacyProtectedLocations.BackgroundAccess) {
        state.withLock { $0.access = access }
    }

    /// Whether a refresh may touch the stored path of `bookmark` (NAV-151).
    private func mayTouch(_ bookmark: StoredBookmark, access: PrivacyProtectedLocations.BackgroundAccess) -> Bool {
        access.allows(key(bookmark), homeDirectory: environment.homeDirectory.path)
    }

    /// Changes of the stored data or the privacy switches (the current snapshot first).
    public func changes() -> AsyncStream<Snapshot> {
        broadcaster.stream(initial: snapshot)
    }

    private var snapshot: Snapshot {
        state.withLock { Snapshot(privacy: $0.privacy, generation: $0.generation) }
    }

    private func publish() {
        state.withLock { $0.generation &+= 1 }
        broadcaster.yield(snapshot)
    }

    private func key(_ url: URL) -> String { url.standardizedFileURL.path }
    private func key(_ bookmark: StoredBookmark) -> String { bookmark.comparablePath(homeDirectory: environment.homeDirectory) }

    /// Applies the privacy switches. When the user switches `privacy.showFrequentFolders` off,
    /// the "Remove from Quick Access" exclusions are forgotten, so turning it on again restores
    /// those folders (PANE-044, PANE-050). `isUserChange` is `false` when the stored switches
    /// are applied at launch (nothing is forgotten then).
    public func setPrivacy(_ privacy: Privacy, isUserChange: Bool = true) {
        let previous = state.withLock { state -> Privacy in
            let previous = state.privacy
            state.privacy = privacy
            return previous
        }
        if isUserChange, previous.showFrequentFolders != privacy.showFrequentFolders {
            store.mutate { $0.hiddenFrequent.removeAll() }
        }
        if previous != privacy { publish() }
    }

    // MARK: Classification (off the caller's thread)

    private static func isDirectory(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
        return values?.isDirectory == true
    }

    /// The exclusions that need no disk access (NAV-142): the temporary roots, `/` and the root
    /// of a volume under `/Volumes`.
    private func isExcludedPath(_ path: String) -> Bool {
        for root in options.excludedRoots where !root.isEmpty {
            let normalized = root.hasSuffix("/") && root.count > 1 ? String(root.dropLast()) : root
            if path == normalized || path.hasPrefix(normalized == "/" ? "/" : normalized + "/") { return true }
        }
        if path == "/" { return true }
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        return components.count == 2 && components[0] == "Volumes"
    }

    private func isExcludedFolder(_ url: URL) -> Bool {
        if isExcludedPath(key(url)) { return true }
        if let values = try? url.resourceValues(forKeys: [.isVolumeKey]), values.isVolume == true { return true }
        // Package contents: any ancestor is a package.
        var ancestor = url.standardizedFileURL.deletingLastPathComponent()
        while ancestor.path != "/" && !ancestor.path.isEmpty {
            if let values = try? ancestor.resourceValues(forKeys: [.isPackageKey]), values.isPackage == true { return true }
            ancestor = ancestor.deletingLastPathComponent()
        }
        return false
    }

    private static func isRecentFileCandidate(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .contentTypeKey]) else { return false }
        if let type = values.contentType {
            let excluded: [UTType] = [.application, .applicationBundle, .unixExecutable, .executable]
            if excluded.contains(where: { type.conforms(to: $0) }) { return false }
        }
        if values.isDirectory == true && values.isPackage != true { return false }
        return true
    }

    /// Resolves the bookmarks a refresh may touch, off the caller's thread; `nil` for the ones
    /// in privacy-protected locations that ``backgroundAccess`` does not allow (NAV-151).
    private func resolveAllowed(_ bookmarks: [StoredBookmark]) async -> [BookmarkResolution?] {
        let environment = environment
        let access = backgroundAccess
        let allowed = bookmarks.map { mayTouch($0, access: access) }
        return await store.file.worker.run {
            zip(bookmarks, allowed).map { bookmark, allowed in allowed ? environment.resolve(bookmark) : nil }
        }
    }

    // MARK: Recording

    /// Records a navigation for Go ▸ Recent Folders (NAV-141). Returns whether it was recorded.
    @discardableResult
    public func recordNavigation(to folder: URL, origin: VisitOrigin) async -> Bool {
        guard origin == .user, privacy.showFrequentFolders else { return false }
        let environment = environment
        let prepared = await store.file.worker.run { () -> StoredBookmark? in
            guard Self.isDirectory(folder) else { return nil }
            return environment.bookmarks.bookmark(for: folder)
        }
        guard let bookmark = prepared else { return false }
        let date = environment.clock.now()
        let folderKey = key(bookmark)
        store.mutate { document in
            document.recentFolders.removeAll { key($0.bookmark) == folderKey }
            document.recentFolders.insert(DatedBookmark(bookmark: bookmark, date: date), at: 0)
            if document.recentFolders.count > Self.recentFolderLimit * 2 {
                document.recentFolders.removeLast(document.recentFolders.count - Self.recentFolderLimit * 2)
            }
        }
        publish()
        options.onFolderRecorded?(folder.standardizedFileURL)
        return true
    }

    /// Records a frequent-folder visit (PANE-042, NAV-142): call after the folder was shown for
    /// ``minimumVisitDwell`` or when an item inside it was opened. Returns whether it counted.
    @discardableResult
    public func recordFolderVisit(_ folder: URL, origin: VisitOrigin, isStartLocation: Bool = false) async -> Bool {
        guard origin == .user, !isStartLocation, privacy.showFrequentFolders else { return false }
        let folderKey = key(folder)
        guard !store.read({ $0.hiddenFrequent.contains(folderKey) }) else { return false }
        let environment = environment
        let prepared = await store.file.worker.run { () -> StoredBookmark? in
            guard Self.isDirectory(folder), !self.isExcludedFolder(folder) else { return nil }
            return environment.bookmarks.bookmark(for: folder)
        }
        guard let bookmark = prepared else { return false }
        let now = environment.clock.now()
        let scoring = options.scoring
        let visitsPerFolder = max(options.visitsPerFolder, 1)
        let trackedLimit = max(options.trackedFolderLimit, 1)
        store.mutate { document in
            let cutoff = now.addingTimeInterval(-scoring.retention)
            if let index = document.folders.firstIndex(where: { key($0.bookmark) == folderKey }) {
                document.folders[index].bookmark = bookmark
                document.folders[index].visits.append(now)
                document.folders[index].visits = Array(document.folders[index].visits.filter { $0 >= cutoff }.suffix(visitsPerFolder))
            } else {
                document.folders.append(FolderRecord(bookmark: bookmark, visits: [now]))
            }
            if document.folders.count > trackedLimit {
                document.folders.sort { scoring.score(visits: $0.visits, now: now) > scoring.score(visits: $1.visits, now: now) }
                document.folders.removeLast(document.folders.count - trackedLimit)
            }
        }
        publish()
        return true
    }

    /// Records a file opened from MacExplorer (PANE-046), also on non-indexed and network
    /// volumes. Folders, applications and executables are ignored. Returns whether it counted.
    @discardableResult
    public func recordFileOpened(_ file: URL) async -> Bool {
        guard privacy.showRecentFiles else { return false }
        let environment = environment
        let prepared = await store.file.worker.run { () -> StoredBookmark? in
            guard Self.isRecentFileCandidate(file) else { return nil }
            return environment.bookmarks.bookmark(for: file)
        }
        guard let bookmark = prepared else { return false }
        let now = environment.clock.now()
        let fileKey = key(bookmark)
        let limit = max(options.recentFileLimit, 1)
        store.mutate { document in
            var count = 1
            if let index = document.recentFiles.firstIndex(where: { key($0.bookmark) == fileKey }) {
                count = document.recentFiles[index].openCount + 1
                document.recentFiles.remove(at: index)
            }
            document.recentFiles.insert(FileRecord(bookmark: bookmark, lastOpened: now, openCount: count), at: 0)
            if document.recentFiles.count > limit { document.recentFiles.removeLast(document.recentFiles.count - limit) }
            // Opening a removed file again brings it back (PANE-047).
            document.hiddenRecents.removeValue(forKey: fileKey)
        }
        publish()
        return true
    }

    /// One-time seeding from Finder's `FXRecentFolders` on first launch (PANE-042, read-only).
    /// Each folder gets one visit, in Finder's order. Returns the number of seeded folders.
    /// A Finder entry whose folder lies in a protected location the refresh may not touch keeps
    /// Finder's bookmark unresolved (NAV-151).
    @discardableResult
    public func seedFromFinder(_ folders: [FinderPreferencesReader.RecentFolder]) async -> Int {
        guard !store.read(\.finderSeeded) else { return 0 }
        let environment = environment
        let access = backgroundAccess
        let bookmarks = await store.file.worker.run { () -> [StoredBookmark] in
            folders.compactMap { folder -> StoredBookmark? in
                // The path recorded in the bookmark is read without touching the folder.
                guard let data = folder.bookmark,
                      let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data)?.path, !path.isEmpty else { return nil }
                let reference = StoredBookmark(data: data, path: path)
                guard self.mayTouch(reference, access: access) else {
                    return self.isExcludedPath(reference.path) ? nil : reference
                }
                let resolution = environment.resolve(reference)
                guard resolution.status == .available, Self.isDirectory(resolution.url), !self.isExcludedFolder(resolution.url) else { return nil }
                return environment.bookmarks.bookmark(for: resolution.url)
            }
        }
        let now = environment.clock.now()
        let seeded = store.mutate { document -> Int in
            document.finderSeeded = true
            var count = 0
            for (offset, bookmark) in bookmarks.enumerated() {
                let folderKey = key(bookmark)
                guard !document.folders.contains(where: { key($0.bookmark) == folderKey }) else { continue }
                document.folders.append(FolderRecord(bookmark: bookmark, visits: [now.addingTimeInterval(-Double(offset) * 60)]))
                count += 1
            }
            return count
        }.result
        publish()
        return seeded
    }

    // MARK: Frequent folders

    /// The frecency score of a folder now (AutoSuggest ranking, NAV-060); 0 when untracked or
    /// while `privacy.showFrequentFolders` is off.
    public func frecencyScore(for folder: URL) -> Double {
        guard privacy.showFrequentFolders else { return 0 }
        let folderKey = key(folder)
        let now = environment.clock.now()
        return store.read { document in
            document.folders.first { key($0.bookmark) == folderKey }.map { options.scoring.score(visits: $0.visits, now: now) } ?? 0
        }
    }

    /// The number of distinct days within `days` on which the folder was visited (the
    /// name-index frecency rule of SRCH-106).
    public func distinctVisitDays(for folder: URL, within days: Int = 30) -> Int {
        let folderKey = key(folder)
        let now = environment.clock.now()
        let cutoff = now.addingTimeInterval(-Double(days) * FrecencyScoring.day)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return store.read { document in
            guard let record = document.folders.first(where: { key($0.bookmark) == folderKey }) else { return 0 }
            return Set(record.visits.filter { $0 >= cutoff }.map { calendar.startOfDay(for: $0) }).count
        }
    }

    /// The ranked frequent folders without touching the disk (last known paths): unpinned
    /// (`excluding`) and not removed, highest score first, at most `limit`.
    public func rankedFrequentFolders(limit: Int, excluding excludedPaths: Set<String> = []) -> [FrequentFolder] {
        guard privacy.showFrequentFolders, limit > 0 else { return [] }
        let now = environment.clock.now()
        let excluded = Set(excludedPaths.map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL.path })
        return store.read { document -> [FrequentFolder] in
            let hidden = Set(document.hiddenFrequent)
            return document.folders
                .compactMap { record -> FrequentFolder? in
                    let path = key(record.bookmark)
                    guard !hidden.contains(path), !excluded.contains(path), let last = record.visits.max() else { return nil }
                    return FrequentFolder(url: URL(fileURLWithPath: path, isDirectory: true), score: options.scoring.score(visits: record.visits, now: now), visitCount: record.visits.count, lastVisit: last)
                }
                .sorted { $0.score == $1.score ? $0.url.path < $1.url.path : $0.score > $1.score }
                .prefix(limit)
                .map { $0 }
        }
    }

    /// The frequent folders for Home, Go ▸ Frequent Folders and the Dock menu: bookmarks are
    /// resolved (moved folders follow), folders that no longer exist are dropped from the store,
    /// pinned (`excluding`) and removed folders are left out, at most `limit`
    /// (`navigation.home.frequentFolderLimit`, 0 shows none).
    ///
    /// Folders in privacy-protected locations are not resolved without ``backgroundAccess``
    /// (NAV-151): they keep their last known path and stay listed.
    public func frequentFolders(limit: Int, excluding excludedPaths: Set<String> = []) async -> [FrequentFolder] {
        guard privacy.showFrequentFolders, limit > 0 else { return [] }
        let records = store.read(\.folders)
        let resolutions = await resolveAllowed(records.map(\.bookmark))
        var refreshed: [String: StoredBookmark] = [:]
        var missing = Set<String>()
        for (record, resolution) in zip(records, resolutions) {
            guard let resolution else { continue }
            switch resolution.status {
            case .missing: missing.insert(key(record.bookmark))
            case .available, .volumeUnavailable:
                if let updated = resolution.updatedBookmark { refreshed[key(record.bookmark)] = updated }
            }
        }
        if !missing.isEmpty || !refreshed.isEmpty {
            store.mutate { document in
                document.folders.removeAll { missing.contains(key($0.bookmark)) }
                for index in document.folders.indices {
                    if let updated = refreshed[key(document.folders[index].bookmark)] { document.folders[index].bookmark = updated }
                }
            }
            publish()
        }
        let unavailable = Set(zip(records, resolutions).filter { $0.1?.status == .volumeUnavailable }.map { key($0.0.bookmark) })
        return rankedFrequentFolders(limit: Int.max, excluding: excludedPaths)
            .filter { !unavailable.contains($0.url.path) }
            .prefix(limit)
            .map { $0 }
    }

    /// "Remove from Quick Access" on a frequent tile / "Remove from List" (PANE-044, NAV-142).
    @discardableResult
    public func hideFrequent(_ folder: URL) -> HiddenFrequent {
        let folderKey = key(folder)
        let wasHidden = store.mutate { document -> Bool in
            if document.hiddenFrequent.contains(folderKey) { return true }
            document.hiddenFrequent.append(folderKey)
            return false
        }.result
        publish()
        return HiddenFrequent(path: folderKey, wasHidden: wasHidden)
    }

    /// Undoes ``hideFrequent(_:)`` (⌘Z).
    public func undoHideFrequent(_ token: HiddenFrequent) {
        guard !token.wasHidden else { return }
        if store.mutate({ $0.hiddenFrequent.removeAll { $0 == token.path } }).changed { publish() }
    }

    /// Whether a folder was removed from the frequent list.
    public func isFrequentHidden(_ folder: URL) -> Bool {
        let folderKey = key(folder)
        return store.read { $0.hiddenFrequent.contains(folderKey) }
    }

    // MARK: Recent folders (NAV-141)

    /// Go ▸ Recent Folders: the last 10 distinct folders, newest first; folders that no longer
    /// exist are removed (the menu is being opened). Empty while `privacy.showFrequentFolders`
    /// is off.
    /// Folders in privacy-protected locations are not resolved without ``backgroundAccess``
    /// (NAV-151) and are listed with their last known path.
    public func recentFolders(limit: Int = RecentItemsStore.recentFolderLimit) async -> [RecentFolder] {
        guard privacy.showFrequentFolders else { return [] }
        let records = store.read(\.recentFolders)
        let resolved = await resolveAllowed(records.map(\.bookmark))
        let resolutions = zip(records, resolved).map { record, resolution in
            resolution ?? BookmarkResolution(status: .available, url: URL(fileURLWithPath: key(record.bookmark), isDirectory: true))
        }
        var result: [RecentFolder] = []
        var keep: [DatedBookmark] = []
        var seen = Set<String>()
        for (record, resolution) in zip(records, resolutions) where resolution.status != .missing {
            var updated = record
            if let bookmark = resolution.updatedBookmark { updated.bookmark = bookmark }
            guard seen.insert(resolution.url.standardizedFileURL.path).inserted else { continue }
            keep.append(updated)
            if resolution.status == .available { result.append(RecentFolder(url: resolution.url, date: record.date)) }
        }
        let changed = store.mutate { document in
            let known = Set(records.map { key($0.bookmark) })
            let added = document.recentFolders.filter { !known.contains(key($0.bookmark)) }
            document.recentFolders = added + keep
        }.changed
        if changed { publish() }
        return Array(result.prefix(max(limit, 0)))
    }

    /// "Clear Menu" of Go ▸ Recent Folders (`go.clearRecentFolders`).
    public func clearRecentFolders() {
        if store.mutate({ $0.recentFolders.removeAll() }).changed { publish() }
    }

    // MARK: Recent files (PANE-046, PANE-047)

    private func isVisible(path: String, lastUsed: Date, document: Document) -> Bool {
        if let baseline = document.recentsBaseline, lastUsed <= baseline { return false }
        if let hiddenAt = document.hiddenRecents[path], lastUsed <= hiddenAt { return false }
        return true
    }

    private static func newestFirst(_ lhs: RecentFile, _ rhs: RecentFile) -> Bool {
        if lhs.dateAccessed != rhs.dateAccessed { return lhs.dateAccessed > rhs.dateAccessed }
        return lhs.url.path < rhs.url.path
    }

    /// The Recent list without touching the disk: MacExplorer's own records merged with
    /// `external` (Spotlight), de-duplicated by path with the newer date, removed entries and
    /// entries older than the Clear History baseline hidden, newest first, at most `limit`
    /// (`navigation.home.recentFileLimit`). Empty while `privacy.showRecentFiles` is off.
    public func visibleRecentFiles(merging external: [ExternalRecent] = [], limit: Int) -> [RecentFile] {
        guard privacy.showRecentFiles, limit > 0 else { return [] }
        return store.read { document -> [RecentFile] in
            var merged: [String: RecentFile] = [:]
            for record in document.recentFiles {
                let path = key(record.bookmark)
                merged[path] = RecentFile(url: URL(fileURLWithPath: path, isDirectory: false), dateAccessed: record.lastOpened, timesOpened: record.openCount, isAvailable: true)
            }
            for entry in external where !entry.isFolder && !entry.isApplication && entry.url.pathExtension.lowercased() != "app" {
                let path = key(entry.url)
                if var existing = merged[path] {
                    existing.dateAccessed = max(existing.dateAccessed, entry.lastUsed)
                    merged[path] = existing
                } else {
                    merged[path] = RecentFile(url: entry.url.standardizedFileURL, dateAccessed: entry.lastUsed, timesOpened: 0, isAvailable: true)
                }
            }
            var visible: [RecentFile] = []
            for (path, file) in merged where isVisible(path: path, lastUsed: file.dateAccessed, document: document) {
                visible.append(file)
            }
            visible.sort(by: Self.newestFirst)
            return Array(visible.prefix(limit))
        }
    }

    /// The Recent list for Home: like ``visibleRecentFiles(merging:limit:)``, with the own
    /// records' bookmarks resolved (renamed files follow) and missing or offline files marked
    /// unavailable (dimmed).
    ///
    /// Files in privacy-protected locations are not resolved without ``backgroundAccess``
    /// (NAV-151): they keep their last known path and count as available.
    public func recentFiles(merging external: [ExternalRecent] = [], limit: Int) async -> [RecentFile] {
        guard privacy.showRecentFiles, limit > 0 else { return [] }
        let records = store.read(\.recentFiles)
        let resolutions = await resolveAllowed(records.map(\.bookmark))
        var refreshed: [String: StoredBookmark] = [:]
        for (record, resolution) in zip(records, resolutions) {
            if let updated = resolution?.updatedBookmark { refreshed[key(record.bookmark)] = updated }
        }
        if !refreshed.isEmpty {
            store.mutate { document in
                for index in document.recentFiles.indices {
                    let path = key(document.recentFiles[index].bookmark)
                    guard let updated = refreshed[path] else { continue }
                    let newPath = key(updated)
                    document.recentFiles[index].bookmark = updated
                    if let hiddenAt = document.hiddenRecents.removeValue(forKey: path) { document.hiddenRecents[newPath] = hiddenAt }
                }
            }
            publish()
        }
        var availability: [String: Bool] = [:]
        for case let resolution? in resolutions { availability[resolution.url.standardizedFileURL.path] = resolution.isAvailable }
        let externalPaths = Set(external.map { key($0.url) })
        return visibleRecentFiles(merging: external, limit: limit).map { file in
            var copy = file
            if let available = availability[file.url.path] {
                copy.isAvailable = available || externalPaths.contains(file.url.path)
            }
            return copy
        }
    }

    /// "Remove from Recent" (PANE-047): hides the entries without touching the files. An entry
    /// reappears when the file is used again afterwards.
    @discardableResult
    public func hideRecent(_ files: [URL]) -> HiddenRecents {
        let now = environment.clock.now()
        let previous = store.mutate { document -> [String: Date?] in
            var previous: [String: Date?] = [:]
            for file in files {
                let path = key(file)
                previous[path] = .some(document.hiddenRecents[path])
                document.hiddenRecents[path] = now
            }
            return previous
        }.result
        publish()
        return HiddenRecents(previous: previous)
    }

    /// Undoes ``hideRecent(_:)`` (⌘Z).
    public func undoHideRecent(_ token: HiddenRecents) {
        let changed = store.mutate { document in
            for (path, date) in token.previous {
                if let date { document.hiddenRecents[path] = date } else { document.hiddenRecents.removeValue(forKey: path) }
            }
        }.changed
        if changed { publish() }
    }

    // MARK: Clear history (NAV-064)

    /// Clear MacExplorer History: sets the recents baseline to now (Spotlight's last-use dates
    /// cannot be erased), forgets MacExplorer's own recent files, the frequent folders and their
    /// exclusions, and Go ▸ Recent Folders. Pins, favorites and tags live elsewhere and stay.
    public func clearHistory() {
        let now = environment.clock.now()
        store.mutate { document in
            document.recentsBaseline = now
            document.recentFiles.removeAll()
            document.hiddenRecents.removeAll()
            document.folders.removeAll()
            document.hiddenFrequent.removeAll()
            document.recentFolders.removeAll()
        }
        publish()
    }

    /// The Clear History baseline, if set.
    public var recentsBaseline: Date? { store.read(\.recentsBaseline) }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        publish()
    }
}
