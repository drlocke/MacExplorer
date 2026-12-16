import ExplorerCore
import Foundation

/// The injectable roots and services every store needs: the store directory, the clock, the
/// user's home folder (for `~` paths and default folders) and the bookmark resolver.
///
/// Production code uses ``production``; tests build an environment on a `TemporaryDirectory`
/// with a temporary home, so no test touches the user's real data.
public struct StoreEnvironment: Sendable {
    /// Where the JSON files live.
    public var directory: StoreDirectory
    /// The time source.
    public var clock: StoreClock
    /// The user's home folder.
    public var homeDirectory: URL
    /// Bookmark creation and resolution.
    public var bookmarks: any BookmarkResolving
    /// Overrides the stores' coalescing interval (tests use a short one); `nil` keeps each
    /// store's specified interval.
    public var coalescingInterval: Duration?

    public init(
        directory: StoreDirectory,
        clock: StoreClock = .system,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        bookmarks: any BookmarkResolving = SystemBookmarkResolver(),
        coalescingInterval: Duration? = nil
    ) {
        self.directory = directory
        self.clock = clock
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.bookmarks = bookmarks
        self.coalescingInterval = coalescingInterval
    }

    /// `~/Library/Application Support/MacExplorer`, the system clock and the real home folder.
    public static var production: StoreEnvironment {
        StoreEnvironment(directory: .applicationSupport())
    }

    /// The interval a store uses: the override, else `specified`.
    func interval(_ specified: Duration) -> Duration { coalescingInterval ?? specified }

    /// The file configuration of a document in this environment.
    func fileConfiguration<Document: StoreDocument>(
        for type: Document.Type,
        fileName: String,
        interval specified: Duration = .seconds(1),
        migrations: [Int: SettingsMigration.Step] = [:]
    ) -> DocumentFile.Configuration {
        DocumentStore<Document>.fileConfiguration(
            directory: directory,
            fileName: fileName,
            coalescingInterval: interval(specified),
            clock: clock,
            migrations: migrations
        )
    }

    /// Resolves a bookmark with the environment's home folder.
    func resolve(_ bookmark: StoredBookmark) -> BookmarkResolution {
        bookmarks.resolve(bookmark, homeDirectory: homeDirectory)
    }
}

/// The persistence controls every store offers (Reset All Settings, quit, tests).
public protocol PersistentStore: Sendable {
    /// What happened when the store read its file.
    var loadStatus: StoreLoadStatus { get }
    /// Writes a pending change now.
    func flush() async
    /// Writes a pending change now, blocking the caller (`applicationWillTerminate`).
    func flushSynchronously()
    /// Removes the store's data: the file is deleted and the store returns to its defaults
    /// (MAC-G074 removes the selected stores through this API).
    func reset()
}

/// Folds text for case-insensitive, normalization-insensitive duplicate checks (NAV-062,
/// SRCH-084).
func foldedKey(_ text: String) -> String {
    text.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
}
