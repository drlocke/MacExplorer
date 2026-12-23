import Darwin
import ExplorerCore
import ExplorerFileSystem
import Foundation
import Synchronization

// MARK: - Categories

/// The categories of Clean Up… (DEV-021, PANE-145) in sheet order.
///
/// Thresholds (the DEV-021 ↔ PANE-145 open issue, resolved for DEV-021 as the owner of the
/// sheet): large files are 1 GB (1 024³ bytes) or more; old Downloads are items added to the
/// Downloads folder more than 90 days ago, whatever their size.
public nonisolated enum CleanUpCategoryID: String, CaseIterable, Sendable, Hashable {
    /// This volume's Trash (Empty Trash on This Volume, permanent, with the usual confirmation).
    case volumeTrash
    /// MacExplorer's own caches: the thumbnail memory cache, temporary copies of archive items
    /// and remote desktop files (removed at once; MacExplorer creates them again).
    case appCaches
    /// The user's `~/Library/Caches` without MacExplorer's own folder (deleted permanently after
    /// the usual confirmation; unchecked by default).
    case userCaches
    /// Files of 1 GB or more, reviewed in a list (moved to the Trash, undoable).
    case largeFiles
    /// Items in Downloads older than 90 days, reviewed in a list (moved to the Trash, undoable).
    case oldDownloads

    /// Whether the category is checked when the sheet opens (Windows Disk Cleanup checks only
    /// what is rebuilt automatically).
    public var isCheckedByDefault: Bool { self == .appCaches }

    /// Whether the sheet lists the category's items for review.
    public var listsItems: Bool { self == .largeFiles || self == .oldDownloads }

    /// Whether [Clean Up] moves the items to the Trash (undoable) rather than deleting them.
    public var movesToTrash: Bool { listsItems }
}

/// One item a category would clean up.
public nonisolated struct CleanUpItem: Sendable, Hashable {
    /// The item.
    public var url: URL
    /// Its allocated size in bytes (folders: everything inside).
    public var size: Int64
    /// When it was added to its folder (Downloads) or last modified.
    public var date: Date?

    /// An item.
    public init(url: URL, size: Int64, date: Date? = nil) {
        self.url = url
        self.size = size
        self.date = date
    }

    /// The file name.
    public var name: String { url.lastPathComponent }
}

/// The scan result of one category.
public nonisolated struct CleanUpCategory: Sendable, Hashable {
    /// The category.
    public var id: CleanUpCategoryID
    /// The items (the trash folder for the Trash).
    public var items: [CleanUpItem]
    /// Bytes freed besides the items (the thumbnail memory cache).
    public var extraBytes: Int64
    /// The number of items in the Trash (for the confirmation).
    public var itemCount: Int
    /// Whether the folder could not be read (the size is unknown).
    public var isUnreadable: Bool

    /// A category result.
    public init(id: CleanUpCategoryID, items: [CleanUpItem] = [], extraBytes: Int64 = 0, itemCount: Int? = nil, isUnreadable: Bool = false) {
        self.id = id
        self.items = items
        self.extraBytes = extraBytes
        self.itemCount = itemCount ?? items.count
        self.isUnreadable = isUnreadable
    }

    /// The bytes of every item plus the extra bytes.
    public var size: Int64 { items.reduce(extraBytes) { $0 + $1.size } }

    /// Whether there is anything to clean up.
    public var isEmpty: Bool { size == 0 && itemCount == 0 }
}

// MARK: - Scope

/// What Clean Up looks at for one volume.
public nonisolated struct CleanUpScope: Sendable, Hashable {
    /// The volume's mount point.
    public var volumeRoot: URL
    /// The volume's display name.
    public var volumeName: String
    /// The user's home folder.
    public var homeDirectory: URL
    /// Whether the home folder is on this volume (then caches, large files in the home folder
    /// and old Downloads are offered; on other volumes the Trash and its large files).
    public var holdsHome: Bool
    /// This volume's trash folders of the current user (`~/.Trash`, `.Trashes/<uid>`).
    public var trashFolders: [URL]
    /// MacExplorer's own cache folders (archive item copies, `~/Library/Caches/<bundle id>`).
    public var appCacheFolders: [URL]
    /// Now (old Downloads, stale cache entries).
    public var now: Date
    /// Large files start here (1 GB).
    public var largeFileMinimum: Int64 = 1 << 30
    /// Downloads older than this are offered (90 days).
    public var downloadsAge: TimeInterval = 90 * 24 * 60 * 60
    /// MacExplorer cache entries untouched for this long are removed (a day; younger entries
    /// may belong to documents that are still open in another app).
    public var appCacheAge: TimeInterval = 24 * 60 * 60

    /// A scope.
    public init(volumeRoot: URL, volumeName: String, homeDirectory: URL, holdsHome: Bool, trashFolders: [URL], appCacheFolders: [URL],
                now: Date = Date()) {
        self.volumeRoot = volumeRoot
        self.volumeName = volumeName
        self.homeDirectory = homeDirectory
        self.holdsHome = holdsHome
        self.trashFolders = trashFolders
        self.appCacheFolders = appCacheFolders
        self.now = now
    }

    /// `~/Library/Caches`.
    public var userCachesFolder: URL { homeDirectory.appending(components: "Library", "Caches", directoryHint: .isDirectory) }
    /// `~/Library` (never searched for large files: app data).
    public var libraryFolder: URL { homeDirectory.appending(component: "Library", directoryHint: .isDirectory) }
    /// `~/Downloads`.
    public var downloadsFolder: URL { homeDirectory.appending(component: "Downloads", directoryHint: .isDirectory) }
    /// Where large files are searched: the home folder on its volume, the whole volume elsewhere.
    public var largeFilesRoot: URL { holdsHome ? homeDirectory : volumeRoot }

    /// The categories offered for this volume.
    public var categories: [CleanUpCategoryID] {
        holdsHome ? CleanUpCategoryID.allCases : [.volumeTrash, .largeFiles]
    }
}

// MARK: - Path safety

/// The path rule of Clean Up (DEV-021): nothing outside the user's home folder, the volume's
/// Trash and MacExplorer's caches is ever deleted, and every category stays inside its own
/// folder. Paths are compared after standardizing (`..` removed) and with the parent folder's
/// symbolic links resolved, so a link inside an allowed folder cannot lead outside.
public nonisolated struct CleanUpSafety: Sendable {
    /// The scope.
    public let scope: CleanUpScope
    private let resolve: @Sendable (URL) -> URL

    /// The rule for `scope`; `resolve` resolves symbolic links (the file system's).
    public init(scope: CleanUpScope, resolve: @escaping @Sendable (URL) -> URL) {
        self.scope = scope
        self.resolve = resolve
    }

    /// The canonical form of a path: standardized, no trailing slash, and the `/private`
    /// prefix of `/var`, `/tmp` and `/etc` removed (both sides are compared the same way).
    public static func canonicalPath(_ url: URL) -> String {
        var path = Location.normalizedPath(url.standardizedFileURL.path(percentEncoded: false))
        for prefix in ["/private/var/", "/private/tmp/", "/private/etc/"] where path.hasPrefix(prefix) {
            path.removeFirst("/private".count)
        }
        for exact in ["/private/var", "/private/tmp", "/private/etc"] where path == exact {
            path.removeFirst("/private".count)
        }
        return path
    }

    /// Whether `path` lies strictly inside `folder` (never the folder itself).
    static func path(_ path: String, isStrictlyInside folder: URL) -> Bool {
        let root = canonicalPath(folder)
        return path.hasPrefix(root == "/" ? "/" : root + "/") && path != root
    }

    /// Whether Clean Up may remove or move `url` for `category`.
    public func allows(_ url: URL, for category: CleanUpCategoryID) -> Bool {
        let lexical = Self.canonicalPath(url)
        guard !lexical.split(separator: "/").contains(".."), url.isFileURL else { return false }
        let parent = Self.canonicalPath(resolve(url.deletingLastPathComponent()))
        let resolved = parent == "/" ? "/" + url.lastPathComponent : parent + "/" + url.lastPathComponent
        return [lexical, resolved].allSatisfy { isAllowed($0, for: category) }
    }

    /// Whether Empty Trash may run for this volume (only its own trash folders).
    public var allowsEmptyingTrash: Bool {
        !scope.trashFolders.isEmpty && scope.trashFolders.allSatisfy { trash in
            let path = Self.canonicalPath(trash)
            return Self.path(path, isStrictlyInside: scope.homeDirectory) || Self.path(path, isStrictlyInside: scope.volumeRoot)
        }
    }

    private func isAllowed(_ path: String, for category: CleanUpCategoryID) -> Bool {
        // The global rule: the home folder, the volume's Trash and MacExplorer's caches only
        // (large files of another volume may move to that volume's Trash).
        var roots = [scope.homeDirectory] + scope.trashFolders + scope.appCacheFolders
        if category == .largeFiles, !scope.holdsHome { roots.append(scope.volumeRoot) }
        guard roots.contains(where: { Self.path(path, isStrictlyInside: $0) }) else { return false }
        switch category {
        case .volumeTrash:
            return scope.trashFolders.contains { Self.path(path, isStrictlyInside: $0) }
        case .appCaches:
            return scope.appCacheFolders.contains { Self.path(path, isStrictlyInside: $0) }
        case .userCaches:
            return Self.path(path, isStrictlyInside: scope.userCachesFolder)
                && !scope.appCacheFolders.contains { Self.path(path, isStrictlyInside: $0) || Self.canonicalPath($0) == path }
        case .largeFiles:
            // Hidden items (trash folders of every user, `.Spotlight-V100`, dot folders) are
            // never offered, like the search skips them.
            let root = Self.canonicalPath(scope.largeFilesRoot)
            let relative = path.dropFirst(root == "/" ? 1 : root.count + 1)
            return Self.path(path, isStrictlyInside: scope.largeFilesRoot)
                && !relative.split(separator: "/").contains { $0.hasPrefix(".") }
                && !Self.path(path, isStrictlyInside: scope.libraryFolder)
                && !scope.trashFolders.contains { Self.path(path, isStrictlyInside: $0) }
        case .oldDownloads:
            return Self.path(path, isStrictlyInside: scope.downloadsFolder)
        }
    }
}

// MARK: - File system

/// One directory entry as Clean Up sees it.
public nonisolated struct CleanUpEntry: Sendable, Hashable {
    /// The item.
    public var url: URL
    /// Its allocated size (folders: everything inside, links: the link itself).
    public var size: Int64
    /// The last modification.
    public var dateModified: Date?
    /// When it was put into its folder (`kMDItemDateAdded`).
    public var dateAdded: Date?
    /// Whether it is a symbolic link (never followed).
    public var isSymbolicLink: Bool

    /// An entry.
    public init(url: URL, size: Int64, dateModified: Date? = nil, dateAdded: Date? = nil, isSymbolicLink: Bool = false) {
        self.url = url
        self.size = size
        self.dateModified = dateModified
        self.dateAdded = dateAdded
        self.isSymbolicLink = isSymbolicLink
    }
}

/// The file system calls of Clean Up (DEV-021); tests inject a fake to prove the path rule.
public nonisolated protocol CleanUpFileSystem: Sendable {
    /// The direct children of a folder with their total sizes; `nil` when it cannot be read.
    /// `isCancelled` is polled while sizes are added up.
    func children(of folder: URL, isCancelled: @Sendable () -> Bool) -> [CleanUpEntry]?
    /// Regular files of at least `minimumSize` bytes below `root`: hidden items, package
    /// contents, dataless (cloud-only) files and the `excluding` folders are skipped, and
    /// symbolic links are never followed.
    func largeFiles(below root: URL, minimumSize: Int64, excluding: [URL], isCancelled: @Sendable () -> Bool) -> [CleanUpEntry]
    /// The path with its symbolic links resolved.
    func resolvingSymbolicLinks(_ url: URL) -> URL
    /// Removes an item for good without following symbolic links (MacExplorer's caches).
    func removeItem(at url: URL) throws(ExplorerError)
}

/// The production file system of Clean Up (FileManager and `lstat`; called on the scanner's
/// private queue, never on the main thread or the cooperative pool).
public nonisolated struct LiveCleanUpFileSystem: CleanUpFileSystem {
    /// The file system.
    public init() {}

    private static let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .totalFileAllocatedSizeKey,
                                                 .fileAllocatedSizeKey, .contentModificationDateKey, .addedToDirectoryDateKey, .isHiddenKey]

    public func children(of folder: URL, isCancelled: @Sendable () -> Bool) -> [CleanUpEntry]? {
        BlockingCallGuard.check()
        let manager = FileManager.default // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
        guard let urls = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: Self.keys, options: []) else { return nil } // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
        var entries: [CleanUpEntry] = []
        for url in urls {
            if isCancelled() { break }
            guard let values = try? url.resourceValues(forKeys: Set(Self.keys)) else { continue } // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
            let isLink = values.isSymbolicLink ?? false
            var size = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
            if values.isDirectory == true, !isLink { size = Self.folderSize(url, isCancelled: isCancelled) }
            entries.append(CleanUpEntry(url: url, size: size, dateModified: values.contentModificationDate, dateAdded: values.addedToDirectoryDate,
                                        isSymbolicLink: isLink))
        }
        return entries
    }

    /// The allocated size of everything inside a folder (links are not followed).
    static func folderSize(_ folder: URL, isCancelled: @Sendable () -> Bool) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
        else { return 0 }
        var total: Int64 = 0
        var visited = 0
        for case let url as URL in enumerator {
            visited += 1
            if visited.isMultiple(of: 256), isCancelled() { break }
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue } // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return total
    }

    public func largeFiles(below root: URL, minimumSize: Int64, excluding: [URL], isCancelled: @Sendable () -> Bool) -> [CleanUpEntry] {
        BlockingCallGuard.check()
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey,
                                      .contentModificationDateKey]
        let excluded = Set(excluding.map(CleanUpSafety.canonicalPath))
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
                                                              options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                              errorHandler: { _, _ in true }) else { return [] }
        var found: [CleanUpEntry] = []
        var visited = 0
        for case let url as URL in enumerator {
            visited += 1
            if visited.isMultiple(of: 256), isCancelled() { break }
            if excluded.contains(CleanUpSafety.canonicalPath(url)) {
                enumerator.skipDescendants()
                continue
            }
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true, values.isSymbolicLink != true, // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
                  Int64(values.fileSize ?? 0) >= minimumSize, !Self.isDataless(url) else { continue }
            found.append(CleanUpEntry(url: url, size: Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0),
                                      dateModified: values.contentModificationDate))
        }
        return found
    }

    /// Whether a file is dataless (cloud-only, DEV-067): its size would not be freed.
    static func isDataless(_ url: URL) -> Bool {
        var info = Darwin.stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { return false } // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
        return info.st_flags & UInt32(SF_DATALESS) != 0
    }

    public func resolvingSymbolicLinks(_ url: URL) -> URL {
        url.resolvingSymlinksInPath()
    }

    public func removeItem(at url: URL) throws(ExplorerError) {
        BlockingCallGuard.check()
        Self.makeWritable(url)
        do {
            try FileManager.default.removeItem(at: url) // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    /// Restores the owner's write permission below a folder (temporary copies of archive items
    /// are read-only, DEV-080) without following symbolic links.
    static func makeWritable(_ url: URL) {
        func restore(_ path: String) -> Bool {
            var info = Darwin.stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { return false } // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
            let isDirectory = info.st_mode & S_IFMT == S_IFDIR
            chmod(path, mode_t(info.st_mode & 0o7777) | S_IWUSR | (isDirectory ? S_IRWXU : 0))
            return isDirectory
        }
        let path = url.path(percentEncoded: false)
        guard restore(path), let enumerator = FileManager.default.enumerator(atPath: path) else { return } // lint:allow CleanUpFileSystem adapter, runs on the scanner queue
        while let relative = enumerator.nextObject() as? String {
            _ = restore((path as NSString).appendingPathComponent(relative)) // posix-name: path relative to the enumerated folder
        }
    }
}

// MARK: - Scanner

/// Computes the categories of a scope off the main thread (a private serial queue: the calls
/// block) and delivers each one as soon as it is known (DEV-021: "computed off the main thread").
public nonisolated final class CleanUpScanner: Sendable {
    /// The file system.
    public let fileSystem: any CleanUpFileSystem
    /// The bytes of the thumbnail memory cache (MacExplorer caches).
    public let thumbnailBytes: @Sendable () -> Int64
    private let queue = DispatchQueue(label: "de.macexplorer.dialogs.cleanUp")

    /// A scanner.
    public init(fileSystem: any CleanUpFileSystem = LiveCleanUpFileSystem(), thumbnailBytes: @escaping @Sendable () -> Int64 = { 0 }) {
        self.fileSystem = fileSystem
        self.thumbnailBytes = thumbnailBytes
    }

    /// The categories of `scope` in sheet order, each as soon as it is computed; the stream
    /// ends after the last one or when the consumer stops listening (the scan stops too). Folders
    /// that are only in the cloud are not loaded for it (DEV-067).
    public func scan(_ scope: CleanUpScope) -> AsyncStream<CleanUpCategory> {
        let (stream, continuation) = AsyncStream.makeStream(of: CleanUpCategory.self)
        let cancelled = CancellationFlag()
        continuation.onTermination = { _ in cancelled.cancel() }
        let fileSystem = fileSystem
        let thumbnails = thumbnailBytes
        queue.async {
            withIOPolicy(.doNotMaterialize) {
                for id in scope.categories {
                    if cancelled.isCancelled { break }
                    continuation.yield(Self.category(id, in: scope, fileSystem: fileSystem, thumbnailBytes: thumbnails,
                                                     isCancelled: { cancelled.isCancelled }))
                }
            }
            continuation.finish()
        }
        return stream
    }

    /// One category of a scope (synchronous; the scanner's queue calls it).
    static func category(_ id: CleanUpCategoryID, in scope: CleanUpScope, fileSystem: any CleanUpFileSystem, thumbnailBytes: @Sendable () -> Int64,
                         isCancelled: @escaping @Sendable () -> Bool) -> CleanUpCategory {
        let safety = CleanUpSafety(scope: scope, resolve: { fileSystem.resolvingSymbolicLinks($0) })
        switch id {
        case .volumeTrash:
            var size: Int64 = 0
            var count = 0
            var unreadable = scope.trashFolders.isEmpty
            for folder in scope.trashFolders {
                guard let entries = fileSystem.children(of: folder, isCancelled: isCancelled) else {
                    unreadable = true
                    continue
                }
                count += entries.count
                size += entries.reduce(0) { $0 + $1.size }
            }
            let items = scope.trashFolders.map { CleanUpItem(url: $0, size: 0) }
            var category = CleanUpCategory(id: id, items: items, extraBytes: size, itemCount: count, isUnreadable: unreadable && count == 0)
            if category.isUnreadable { category.extraBytes = 0 }
            return category
        case .appCaches:
            var items: [CleanUpItem] = []
            for folder in scope.appCacheFolders {
                for entry in fileSystem.children(of: folder, isCancelled: isCancelled) ?? [] {
                    let date = entry.dateModified ?? .distantPast
                    guard scope.now.timeIntervalSince(date) >= scope.appCacheAge, safety.allows(entry.url, for: id) else { continue }
                    items.append(CleanUpItem(url: entry.url, size: entry.size, date: entry.dateModified))
                }
            }
            return CleanUpCategory(id: id, items: items, extraBytes: max(0, thumbnailBytes()))
        case .userCaches:
            guard let entries = fileSystem.children(of: scope.userCachesFolder, isCancelled: isCancelled) else {
                return CleanUpCategory(id: id, isUnreadable: true)
            }
            let items = entries.filter { safety.allows($0.url, for: id) }.map { CleanUpItem(url: $0.url, size: $0.size, date: $0.dateModified) }
            return CleanUpCategory(id: id, items: items.sorted { $0.size > $1.size })
        case .largeFiles:
            var excluded = scope.trashFolders + scope.appCacheFolders
            if scope.holdsHome { excluded.append(scope.libraryFolder) }
            let entries = fileSystem.largeFiles(below: scope.largeFilesRoot, minimumSize: scope.largeFileMinimum, excluding: excluded,
                                                isCancelled: isCancelled)
            let items = entries.filter { $0.size > 0 && safety.allows($0.url, for: id) }
                .map { CleanUpItem(url: $0.url, size: $0.size, date: $0.dateModified) }
            return CleanUpCategory(id: id, items: items.sorted { $0.size > $1.size })
        case .oldDownloads:
            guard let entries = fileSystem.children(of: scope.downloadsFolder, isCancelled: isCancelled) else {
                return CleanUpCategory(id: id, isUnreadable: true)
            }
            let items = entries.compactMap { entry -> CleanUpItem? in
                guard let date = entry.dateAdded ?? entry.dateModified, scope.now.timeIntervalSince(date) > scope.downloadsAge,
                      safety.allows(entry.url, for: id) else { return nil }
                return CleanUpItem(url: entry.url, size: entry.size, date: date)
            }
            return CleanUpCategory(id: id, items: items.sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) })
        }
    }
}

/// A flag the scan polls (set when the sheet closes).
nonisolated final class CancellationFlag: Sendable {
    private let flag = Atomic<Bool>(false)

    func cancel() { flag.store(true, ordering: .relaxed) }

    var isCancelled: Bool { flag.load(ordering: .relaxed) }
}

// MARK: - Plan

/// What [Clean Up] does for the checked categories (DEV-021), every path checked against
/// ``CleanUpSafety``.
public nonisolated struct CleanUpPlan: Sendable, Hashable {
    /// The volume whose Trash is emptied, `nil` = not checked.
    public var emptiedTrashVolume: URL?
    /// The number of items in that Trash (for the confirmation).
    public var trashItemCount = 0
    /// Whether the thumbnail memory cache is cleared.
    public var clearsThumbnails = false
    /// MacExplorer cache entries removed at once.
    public var appCacheItems: [URL] = []
    /// User cache folders deleted permanently (after the confirmation).
    public var userCacheItems: [URL] = []
    /// Large files and old Downloads moved to the Trash (undoable).
    public var trashedItems: [URL] = []
    /// Paths the safety rule refused (logged, never touched).
    public var refusedItems: [URL] = []

    /// An empty plan.
    public init() {}

    /// Whether the plan does nothing.
    public var isEmpty: Bool {
        emptiedTrashVolume == nil && !clearsThumbnails && appCacheItems.isEmpty && userCacheItems.isEmpty && trashedItems.isEmpty
    }

    /// The plan of the checked categories; `excluded` are list items the user unchecked.
    public static func make(categories: [CleanUpCategory], checked: Set<CleanUpCategoryID>, excluded: Set<URL>, safety: CleanUpSafety) -> CleanUpPlan {
        var plan = CleanUpPlan()
        func allowed(_ items: [CleanUpItem], _ id: CleanUpCategoryID) -> [URL] {
            var urls: [URL] = []
            for item in items where !excluded.contains(item.url) {
                if safety.allows(item.url, for: id) { urls.append(item.url) } else { plan.refusedItems.append(item.url) }
            }
            return urls
        }
        for category in categories where checked.contains(category.id) {
            switch category.id {
            case .volumeTrash:
                if safety.allowsEmptyingTrash, category.itemCount > 0 || category.size > 0 {
                    plan.emptiedTrashVolume = safety.scope.volumeRoot
                    plan.trashItemCount = max(category.itemCount, 1)
                }
            case .appCaches:
                plan.clearsThumbnails = category.extraBytes > 0
                plan.appCacheItems = allowed(category.items, .appCaches)
            case .userCaches:
                plan.userCacheItems = allowed(category.items, .userCaches)
            case .largeFiles, .oldDownloads:
                plan.trashedItems += allowed(category.items, category.id).filter { !plan.trashedItems.contains($0) }
            }
        }
        return plan
    }
}
