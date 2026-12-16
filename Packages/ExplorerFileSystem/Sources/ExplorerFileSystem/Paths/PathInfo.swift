import Darwin
import ExplorerCore
import Foundation

/// Path and volume facts (PLAN §4.2): the volume of a URL, the same-volume test, `isPackage`,
/// true-case canonicalization of typed paths (NAV-004, NAV-G024) and the firmlink
/// normalization of system paths (NAV-008).
///
/// Every method is blocking; run it on an ``IOScheduler`` queue (the async forms do).
public struct PathInfo: Sendable {
    /// The firmlink table used for user-facing paths.
    public let firmlinks: FirmlinkTable
    let types: TypeDescriptions

    /// Creates the helper with the firmlink table of this Mac (`/usr/share/firmlinks`, with
    /// the built-in list as fallback).
    public init(firmlinks: FirmlinkTable = .current, typeDescriptions: TypeDescriptions = .shared) {
        self.firmlinks = firmlinks
        types = typeDescriptions
    }

    // MARK: - Volumes

    /// The facts about the volume that holds `url` (`statfs` plus volume resource keys of the
    /// mount point). Items on the Data volume of the startup disk report the user-facing root
    /// "/" and its name ("Macintosh HD"); the UUID is the one of the volume that stores them.
    public func volumeInfo(for url: URL) throws(ExplorerError) -> VolumeInfo {
        BlockingCallGuard.check()
        let path = nearestExistingPath(for: POSIX.path(url))
        let facts = try VolumeClassifier.mountFacts(forPath: path)
        let isStartupGroup = facts.mountPoint == "/" || facts.mountPoint == "/System/Volumes/Data"
        let presentedRoot = isStartupGroup ? "/" : facts.mountPoint
        var root = URL(filePath: presentedRoot, directoryHint: .isDirectory)
        var storage = URL(filePath: facts.mountPoint, directoryHint: .isDirectory)
        defer {
            root.removeAllCachedResourceValues()
            storage.removeAllCachedResourceValues()
        }
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeLocalizedNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey,
            .volumeSupportsCaseSensitiveNamesKey, .volumeMaximumFileSizeKey,
        ]
        let values = try? root.resourceValues(forKeys: keys)
        let uuid = (try? storage.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
        let nameMax = pathconf(facts.mountPoint, _PC_NAME_MAX)
        var maximumFileSize = values?.volumeMaximumFileSize.map(Int64.init)
        if maximumFileSize == nil, facts.fileSystemType == "msdos" { maximumFileSize = 4 * 1024 * 1024 * 1024 - 1 }
        let fallbackName = presentedRoot == "/" ? "/" : POSIX.lastComponent(presentedRoot)
        return VolumeInfo(
            mountPoint: root,
            name: values?.volumeLocalizedName ?? values?.volumeName ?? fallbackName,
            fileSystemType: facts.fileSystemType,
            volumeUUID: uuid,
            isLocal: facts.isLocal,
            isReadOnly: facts.isReadOnly && !isStartupGroup,
            isRemovable: values?.volumeIsRemovable ?? false,
            isEjectable: values?.volumeIsEjectable ?? false,
            isInternal: values?.volumeIsInternal ?? facts.isLocal,
            isCaseSensitive: values?.volumeSupportsCaseSensitiveNames ?? false,
            maximumFileSize: maximumFileSize,
            maximumNameLength: nameMax > 0 ? nameMax : nil,
            volumeClass: facts.volumeClass
        )
    }

    /// Async form of ``volumeInfo(for:)`` on the metadata lane.
    public func volumeInfo(for url: URL, scheduler: IOScheduler) async throws -> VolumeInfo {
        try await scheduler.run(.metadata, for: url) { try self.volumeInfo(for: url) }
    }

    /// The capacity of the volume that holds `url` (DEV-002).
    public func capacity(of url: URL) throws(ExplorerError) -> VolumeCapacity {
        BlockingCallGuard.check()
        var probe = URL(filePath: nearestExistingPath(for: POSIX.path(url)))
        defer { probe.removeAllCachedResourceValues() }
        do {
            let values = try probe.resourceValues(forKeys: [
                .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeIsLocalKey,
            ])
            let important = values.volumeIsLocal == true ? values.volumeAvailableCapacityForImportantUsage : nil
            return VolumeCapacity(total: Int64(values.volumeTotalCapacity ?? 0), available: Int64(values.volumeAvailableCapacity ?? 0),
                                  availableForImportantUsage: important)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    /// The mount point of the volume that holds `url` ("/" for the startup disk's volume group).
    public func volumeRoot(for url: URL) throws(ExplorerError) -> URL {
        let facts = try VolumeClassifier.mountFacts(forPath: nearestExistingPath(for: POSIX.path(url)))
        let root = facts.mountPoint == "/System/Volumes/Data" ? "/" : facts.mountPoint
        return URL(filePath: root, directoryHint: .isDirectory)
    }

    /// Whether two items are on the same volume (move = rename). Items that do not exist yet
    /// (a destination) are judged by their nearest existing ancestor.
    public func isSameVolume(_ first: URL, _ second: URL) throws(ExplorerError) -> Bool {
        BlockingCallGuard.check()
        let a = try POSIX.lstat(nearestExistingPath(for: POSIX.path(first)))
        let b = try POSIX.lstat(nearestExistingPath(for: POSIX.path(second)))
        return a.st_dev == b.st_dev
    }

    /// Whether the item at `url` is a package: a folder with the bundle bit or a package
    /// extension (`.app`, `.rtfd`, `.photoslibrary`, …).
    public func isPackage(_ url: URL) -> Bool {
        BlockingCallGuard.check()
        guard let record = try? AttributeList.record(atPath: POSIX.path(url)), record.isDirectory, !record.isMountPoint else { return false }
        return record.finderInfo?.hasBundle == true || types.isPackageExtension((record.name as NSString).pathExtension)
    }

    /// Whether two URLs denote the same object for location identity (NAV-001, NAV-008): device
    /// and inode of the resolved items, so `/tmp` equals `/private/tmp` and a link equals its
    /// folder; paths are compared in comparison form when an item does not exist.
    public func isSameItem(_ first: URL, _ second: URL) -> Bool {
        guard let a = try? FileIdentity.of(path: POSIX.path(first), followsLinks: true),
              let b = try? FileIdentity.of(path: POSIX.path(second), followsLinks: true) else {
            return comparisonPath(POSIX.path(first)) == comparisonPath(POSIX.path(second))
        }
        return a == b
    }

    /// The nearest folder that exists: the item itself or an ancestor ("/" at worst). Used
    /// when a tab's folder was deleted (NAV-152).
    public func nearestExistingAncestor(of url: URL) -> URL {
        URL(filePath: nearestExistingPath(for: POSIX.path(url)), directoryHint: .isDirectory)
    }

    func nearestExistingPath(for path: String) -> String {
        var path = Location.normalizedPath(path)
        while path != "/", !POSIX.exists(path) { path = POSIX.parent(path) }
        return path
    }

    // MARK: - True case (NAV-004, NAV-G024)

    /// The on-disk form of a typed absolute path.
    ///
    /// Resolution order (NAV-G024): each component's on-disk name comes from `getattrlist`
    /// (`ATTR_CMN_NAME`, not following links), which needs only search permission on the
    /// ancestors and never lists a directory, so it works below traverse-only folders; symbolic
    /// link components keep their link name (NAV-005). Only when that fails and the parent is
    /// readable, the component is matched against the parent's listing case-insensitively: a
    /// unique match wins, two or more matches without an exact one are the can't-find error
    /// (NAV-052). A component below an ancestor without search permission fails with
    /// ``ExplorerError/Kind/accessDenied`` naming that ancestor (NAV-151).
    public func canonicalCasePath(_ typedPath: String) throws(ExplorerError) -> String {
        BlockingCallGuard.check()
        let components = Location.normalizedPath(typedPath).split(separator: "/").map(String.init)
        var result = ""
        for typed in components {
            let parent = result.isEmpty ? "/" : result
            let candidate = POSIX.child(parent, typed)
            switch Self.onDiskName(of: candidate) {
            case .success(let entry):
                if entry.isMountPoint {
                    result = POSIX.child(parent, try Self.matchInListing(typed, parent: parent) ?? typed)
                } else {
                    result = POSIX.child(parent, entry.name)
                }
            case .failure(let error):
                switch error.posixCode {
                case ENOENT?:
                    guard let match = try Self.matchInListing(typed, parent: parent) else {
                        throw ExplorerError(.notFound, url: URL(filePath: candidate), itemName: FileNameCodec.display(typed),
                                            domain: NSPOSIXErrorDomain, code: Int(ENOENT), posixCode: ENOENT)
                    }
                    result = POSIX.child(parent, match)
                case EACCES?:
                    throw ExplorerError.posix(EACCES, url: URL(filePath: Self.firstUnsearchableAncestor(of: candidate) ?? parent))
                default:
                    throw error
                }
            }
        }
        return result.isEmpty ? "/" : result
    }

    /// Async form of ``canonicalCasePath(_:)`` on the metadata lane.
    public func canonicalCasePath(_ typedPath: String, scheduler: IOScheduler) async throws -> String {
        try await scheduler.run(.metadata, for: URL(filePath: typedPath)) { try self.canonicalCasePath(typedPath) }
    }

    private struct DiskName {
        var name: String
        var isMountPoint: Bool
    }

    private static func onDiskName(of path: String) -> Result<DiskName, ExplorerError> {
        do {
            let record = try AttributeList.record(atPath: path)
            return .success(DiskName(name: record.name, isMountPoint: record.isMountPoint))
        } catch {
            return .failure(error)
        }
    }

    /// The unique case-insensitive match of `name` in the listing of `parent`; `nil` when there
    /// is none or the listing is not readable; throws `notFound` for an ambiguous name.
    private static func matchInListing(_ name: String, parent: String) throws(ExplorerError) -> String? {
        guard let entries = try? POSIX.directoryEntries(parent) else { return nil }
        let names = entries.map(\.name)
        if let exact = names.first(where: { $0 == name }) { return exact }
        let matches = names.filter { $0.compare(name, options: [.caseInsensitive]) == .orderedSame }
        if matches.count > 1 {
            throw ExplorerError(.notFound, url: URL(filePath: POSIX.child(parent, name)), itemName: FileNameCodec.display(name))
        }
        return matches.first
    }

    /// The first ancestor of `path` that the current user cannot search (NAV-151 names it).
    static func firstUnsearchableAncestor(of path: String) -> String? {
        var current = "/"
        for component in Location.normalizedPath(path).split(separator: "/").dropLast() {
            current = POSIX.child(current, String(component))
            if !POSIX.access(current, X_OK) { return current }
        }
        return nil
    }

    /// Whether a folder that cannot be listed contains a child with exactly this name
    /// (`lstat`, search permission only; AutoSuggest in unlistable folders, NAV-G024).
    public func childExists(named name: String, inFolder folder: URL) -> Bool {
        BlockingCallGuard.check()
        return POSIX.exists(POSIX.child(Location.normalizedPath(POSIX.path(folder)), name))
    }

    // MARK: - Firmlinks (NAV-008)

    /// The user-facing form of a path from a system API, alias, external request or search
    /// result: `/System/Volumes/Data/<firmlinked>` becomes the firmlinked path (`/Users/…`).
    /// Other paths, including `/private/tmp`, stay as they are; explicit navigation to
    /// `/System/Volumes/Data` does not call this.
    public func userFacingPath(_ path: String) -> String {
        firmlinks.userFacingPath(Location.normalizedPath(path))
    }

    /// The comparison form of a path: user-facing firmlink form, and `/private/tmp`,
    /// `/private/var`, `/private/etc` as `/tmp`, `/var`, `/etc` (history, tab reuse, selection).
    public func comparisonPath(_ path: String) -> String {
        var path = userFacingPath(path)
        for alias in ["tmp", "var", "etc"] where Location.path(path, isInside: "/private/" + alias) {
            path = String(path.dropFirst("/private".count))
        }
        return path
    }
}

/// The firmlinks of the startup disk (`/usr/share/firmlinks`: "/Users<TAB>Users" means the
/// system path `/Users` is the Data volume's `Users`), NAV-008.
public struct FirmlinkTable: Sendable, Hashable {
    /// One firmlink.
    public struct Entry: Sendable, Hashable {
        /// The user-facing path ("/Users").
        public var linkPath: String
        /// The path relative to the Data volume root ("Users").
        public var dataRelativePath: String

        public init(linkPath: String, dataRelativePath: String) {
            self.linkPath = Location.normalizedPath(linkPath)
            self.dataRelativePath = dataRelativePath.split(separator: "/").joined(separator: "/")
        }
    }

    /// The mount point of the Data volume.
    public static let dataVolumeRoot = "/System/Volumes/Data"

    public var entries: [Entry]

    public init(entries: [Entry]) {
        // Longest data paths first so nested firmlinks win.
        self.entries = entries.sorted { $0.dataRelativePath.count > $1.dataRelativePath.count }
    }

    /// Parses the firmlinks file format (one "path<TAB>relative" per line).
    public init(fileContents: String) {
        let entries = fileContents.split(whereSeparator: \.isNewline).compactMap { line -> Entry? in
            let parts = line.split(separator: "\t", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0].hasPrefix("/"), !parts[1].isEmpty else { return nil }
            return Entry(linkPath: parts[0], dataRelativePath: parts[1])
        }
        self.init(entries: entries)
    }

    /// The table built into Core (used when the file is missing or unreadable).
    public static let builtIn = FirmlinkTable(entries: Location.firmlinkedPaths.map {
        Entry(linkPath: $0, dataRelativePath: String($0.dropFirst()))
    })

    /// Reads `url`, falling back to ``builtIn``.
    public static func load(from url: URL = URL(filePath: "/usr/share/firmlinks")) -> FirmlinkTable {
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return builtIn }
        let table = FirmlinkTable(fileContents: text)
        return table.entries.isEmpty ? builtIn : table
    }

    /// The table of this Mac, read once at first use.
    public static let current = load()

    /// The user-facing form of a normalized path.
    public func userFacingPath(_ path: String) -> String {
        let prefix = Self.dataVolumeRoot + "/"
        guard path.hasPrefix(prefix) else { return path }
        let relative = String(path.dropFirst(prefix.count))
        for entry in entries where relative == entry.dataRelativePath || relative.hasPrefix(entry.dataRelativePath + "/") {
            return entry.linkPath + relative.dropFirst(entry.dataRelativePath.count)
        }
        return path
    }
}
