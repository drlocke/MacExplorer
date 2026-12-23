import Darwin
import ExplorerCore
import Foundation

/// The number of items in a folder (Appendix C `itemCount`, VIEWS-G242 "12 items").
public struct FolderItemCount: Sendable, Hashable {
    /// The items counted.
    public var count: Int
    /// Counting hit its time budget, so the folder holds more items ("More than 1,000 items" /
    /// „Mehr als 1.000 Objekte“).
    public var isLowerBound: Bool

    public init(count: Int, isLowerBound: Bool = false) {
        self.count = count
        self.isLowerBound = isLowerBound
    }
}

/// Counts the items of folders for "Show item info", the Tiles and details pane `itemCount`
/// value and the navigation pane's expand chevrons (T3, visible items only, VIEWS-G271).
///
/// - With every item visible (hidden items shown and protected files not hidden) the count is
///   `ATTR_DIR_ENTRYCOUNT` from one `getattrlist` (O(1) on APFS and HFS+).
/// - Otherwise names, flags and FinderInfo are read with `getattrlistbulk` and filtered like
///   the listing (hidden items, protected operating system files, VIEW-110) for at most
///   ``timeBudget`` (200 ms); a count that hits the budget is a lower bound.
/// - Inside dataless (cloud-only) folders nothing is enumerated and the result is `nil` (the
///   cell shows "—", VIEWS-G274).
///
/// Counting on network volumes is off unless `view.network.countFolderItems` is on; the caller
/// decides (VIEWS-G273). Every call runs on the metadata lane of the ``IOScheduler`` with the
/// dataless policy off.
///
/// The root of an automount map (`/home` with `auto_home`, ``AutomountMaps``) is never opened:
/// reading it asks `automountd`, which can block for good. It counts as a folder without
/// visible subfolders and without an item count, answered without any I/O.
public struct FolderItemCounter: Sendable {
    /// The default time budget of one count (VIEWS-G242).
    public static let defaultTimeBudget: Duration = .milliseconds(200)

    /// Which items count.
    public struct Visibility: Sendable, Hashable {
        /// "Hidden items" is on.
        public var showsHiddenItems: Bool
        /// "Hide protected operating system files (Recommended)" is on (VIEW-110).
        public var hidesProtectedSystemFiles: Bool

        public init(showsHiddenItems: Bool = false, hidesProtectedSystemFiles: Bool = true) {
            self.showsHiddenItems = showsHiddenItems
            self.hidesProtectedSystemFiles = hidesProtectedSystemFiles
        }

        /// Nothing is filtered, so the directory's entry count is the answer.
        var countsEveryEntry: Bool { showsHiddenItems && !hidesProtectedSystemFiles }
    }

    public let scheduler: IOScheduler
    public let timeBudget: Duration
    let types: TypeDescriptions

    public init(scheduler: IOScheduler = .shared, timeBudget: Duration = FolderItemCounter.defaultTimeBudget,
                typeDescriptions: TypeDescriptions = .shared) {
        self.scheduler = scheduler
        self.timeBudget = timeBudget
        types = typeDescriptions
    }

    /// The number of visible items in `folder`; `nil` for a dataless folder. Throws
    /// ``ExplorerError`` for a missing or unreadable folder and for items that are not folders.
    public func itemCount(of folder: URL, visibility: Visibility = Visibility()) async throws -> FolderItemCount? {
        if isAutomountMapRoot(folder) { return nil }
        let counter = self
        return try await scheduler.run(.metadata, for: folder) {
            try counter.countSynchronously(path: Location.normalizedPath(POSIX.path(folder)), visibility: visibility)
        }
    }

    /// Whether `folder` contains a visible subfolder (packages count as files). For a dataless
    /// folder, which is not read, and when the time budget runs out first the answer is `true`:
    /// the chevron is shown and expanding reveals the truth.
    public func hasSubfolders(_ folder: URL, visibility: Visibility = Visibility()) async throws -> Bool {
        if isAutomountMapRoot(folder) { return false }
        let counter = self
        return try await scheduler.run(.metadata, for: folder) {
            try counter.hasSubfoldersSynchronously(path: Location.normalizedPath(POSIX.path(folder)), visibility: visibility)
        }
    }

    /// Whether `folder` is the root of an automount map, which is never enumerated (no I/O).
    func isAutomountMapRoot(_ folder: URL) -> Bool {
        scheduler.automountMaps.isMapRoot(POSIX.path(folder))
    }

    // MARK: - Blocking implementation

    func countSynchronously(path: String, visibility: Visibility) throws(ExplorerError) -> FolderItemCount? {
        BlockingCallGuard.check()
        guard try Self.checkFolder(path) else { return nil }
        if visibility.countsEveryEntry, let count = Self.entryCount(atPath: path) {
            return FolderItemCount(count: count)
        }
        var count = 0
        let outcome = try scan(path: path) { record in
            if isVisible(record, parentPath: path, visibility: visibility) { count += 1 }
            return true
        }
        return FolderItemCount(count: count, isLowerBound: outcome == .budgetExceeded)
    }

    func hasSubfoldersSynchronously(path: String, visibility: Visibility) throws(ExplorerError) -> Bool {
        BlockingCallGuard.check()
        guard try Self.checkFolder(path) else { return true }
        var found = false
        let outcome = try scan(path: path) { record in
            guard record.objectType == .directory, isVisible(record, parentPath: path, visibility: visibility) else { return true }
            let isPackage = record.finderInfo?.hasBundle == true || types.isPackageExtension((record.name as NSString).pathExtension)
            if isPackage { return true }
            found = true
            return false
        }
        return found || outcome == .budgetExceeded
    }

    /// Checks that `path` is a folder; `false` when it is dataless (nothing is enumerated).
    static func checkFolder(_ path: String) throws(ExplorerError) -> Bool {
        let record = try AttributeList.record(atPath: path)
        guard record.isDirectory else { throw ExplorerError.posix(ENOTDIR, url: URL(filePath: path)) }
        return !record.isDataless
    }

    /// `ATTR_DIR_ENTRYCOUNT` of a folder (not following links), `nil` when the file system does
    /// not return it.
    static func entryCount(atPath path: String) -> Int? {
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = ATTR_CMN_RETURNED_ATTRS
        list.dirattr = attrgroup_t(ATTR_DIR_ENTRYCOUNT)
        let size = 256
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
        defer { buffer.deallocate() }
        guard getattrlist(path, &list, buffer, size, UInt32(FSOPT_NOFOLLOW)) == 0 else { return nil }
        let length = Int(buffer.loadUnaligned(as: UInt32.self))
        var reader = AttributeList.Reader(buffer: UnsafeRawBufferPointer(start: buffer, count: min(length, size)), offset: 4)
        guard let returned = reader.attributeSet(), returned.dirattr & attrgroup_t(ATTR_DIR_ENTRYCOUNT) != 0,
              let count = reader.uint32() else {
            return nil
        }
        return Int(count)
    }

    private func isVisible(_ record: AttributeRecord, parentPath: String, visibility: Visibility) -> Bool {
        if record.error != 0, record.objectType == .none { return visibility.showsHiddenItems }
        let name = record.name
        // Legacy iCloud stubs are listed as the real item (DEV-074).
        if LegacyCloudPlaceholder.isStubName(name) { return true }
        let isHidden = name.hasPrefix(".") || record.flags & FileFlags.userHidden != 0 || record.finderInfo?.isInvisible == true
            || ProtectedItems.isMetadataName(name)
        guard isHidden else { return true }
        guard visibility.showsHiddenItems else { return false }
        let isProtected = ProtectedItems.isProtected(name: name, path: POSIX.child(parentPath, name), bsdFlags: record.flags)
        return !(isProtected && visibility.hidesProtectedSystemFiles)
    }

    private enum ScanOutcome {
        case completed
        case stopped
        case budgetExceeded
    }

    /// Reads the entries of `path` in bulk until `handle` returns `false`, the folder is
    /// complete or the time budget is used up.
    private func scan(path: String, handle: (AttributeRecord) -> Bool) throws(ExplorerError) -> ScanOutcome {
        let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard descriptor >= 0 else { throw DirectoryLister.listingError(errno, path: path) }
        defer { close(descriptor) }
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_NAME | ATTR_CMN_OBJTYPE | ATTR_CMN_FNDRINFO | ATTR_CMN_FLAGS | ATTR_CMN_ERROR)
            | ATTR_CMN_RETURNED_ATTRS
        let size = 64 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buffer.deallocate() }
        let deadline = ContinuousClock.now + timeBudget
        while true {
            if ContinuousClock.now >= deadline { return .budgetExceeded }
            let count = getattrlistbulk(descriptor, &list, buffer, size, 0)
            if count < 0 {
                let code = errno
                if code == EINTR { continue }
                throw DirectoryLister.listingError(code, path: path)
            }
            if count == 0 { return .completed }
            var offset = 0
            for _ in 0..<Int(count) {
                guard offset + 4 <= size else { break }
                let length = Int(buffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                guard length > 0, offset + length <= size else { break }
                let record = AttributeList.parse(entry: UnsafeRawBufferPointer(start: buffer + offset, count: length))
                offset += length
                if !record.name.isEmpty, !handle(record) { return .stopped }
            }
        }
    }
}
