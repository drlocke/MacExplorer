import CoreFoundation
import ExplorerCore
import Foundation

/// A list of Finder's shared file lists (sidebar and Connect to Server).
public enum SharedFileListName: String, Sendable, Hashable, CaseIterable {
    /// The sidebar's Favorites (`kLSSharedFileListFavoriteItems`).
    case favoriteItems = "com.apple.LSSharedFileList.FavoriteItems"
    /// The sidebar's Locations (`kLSSharedFileListFavoriteVolumes`).
    case favoriteVolumes = "com.apple.LSSharedFileList.FavoriteVolumes"
    /// Connect to Server favourites (MAC-G031).
    case favoriteServers = "com.apple.LSSharedFileList.FavoriteServers"
    /// Connect to Server recent servers (MAC-G031).
    case recentServers = "com.apple.LSSharedFileList.RecentServers"

    /// The data symbol of the list name, where the SDK declares one.
    var symbolName: String? {
        switch self {
        case .favoriteItems: "kLSSharedFileListFavoriteItems"
        case .favoriteVolumes: "kLSSharedFileListFavoriteVolumes"
        case .favoriteServers, .recentServers: nil
        }
    }

    /// The file name of the list's store below `~/Library/Application Support/com.apple.sharedfilelist`.
    func storeFileNames() -> [String] {
        ["sfl4", "sfl3", "sfl2"].map { "\(rawValue).\($0)" }
    }
}

/// One entry of a shared file list.
public struct SharedFileListItem: Sendable, Hashable {
    /// The display name Finder shows (localized: „Programme“).
    public var name: String?
    /// The resolved URL (file URLs, `nwnode://`, `x-finder:`, `com-apple-sfl:`, `smb://` …).
    public var url: URL?
    /// `com.apple.LSSharedFileList.SpecialItemIdentifier` (`…IsTrash`, `FileProvider` …).
    public var specialIdentifier: String?
    /// `com.apple.LSSharedFileList.ItemIsHidden`: the entry exists but Finder does not show it
    /// (a Location switched off in Finder's settings).
    public var isHidden: Bool

    public init(name: String?, url: URL?, specialIdentifier: String? = nil, isHidden: Bool = false) {
        self.name = name
        self.url = url
        self.specialIdentifier = specialIdentifier
        self.isHidden = isHidden
    }
}

/// Access to Finder's shared file lists; tests inject a fake so the real sidebar is never changed.
public protocol SharedFileListAccessing: Sendable {
    /// Whether the API is available on this system.
    var isAvailable: Bool { get }
    /// The items of a list in Finder order (no user interaction, no mounting).
    func snapshot(of list: SharedFileListName) throws(ExplorerError) -> [SharedFileListItem]
    /// Appends a file URL to a list.
    func insert(_ url: URL, into list: SharedFileListName) throws(ExplorerError)
    /// Removes the items whose resolved URL is `url`; returns whether one was removed.
    @discardableResult
    func remove(_ url: URL, from list: SharedFileListName) throws(ExplorerError) -> Bool
}

/// The production access on the deprecated `LSSharedFileList` API, used only by the
/// experimental mirroring of pins into Finder's sidebar (MAC-G032); the read-only import reads
/// the store file instead (D-69, ``SharedFileListArchiveReader``).
///
/// The API is deprecated since macOS 10.11 and marked "No longer supported"; every function and
/// constant is resolved with `dlsym` at run time, so the build has no deprecation warnings and
/// the feature disables itself when the symbols disappear. Works without Full Disk Access
/// (verified on macOS 27).
public struct DeprecatedSharedFileListAPI: SharedFileListAccessing {
    private typealias Create = @convention(c) (CFAllocator?, CFString, CFTypeRef?) -> Unmanaged<AnyObject>?
    private typealias Snapshot = @convention(c) (AnyObject, UnsafeMutablePointer<UInt32>?) -> Unmanaged<CFArray>?
    private typealias CopyName = @convention(c) (AnyObject) -> Unmanaged<CFString>?
    private typealias CopyURL = @convention(c) (AnyObject, UInt32, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
    private typealias CopyProperty = @convention(c) (AnyObject, CFString) -> Unmanaged<CFTypeRef>?
    private typealias Insert = @convention(c) (AnyObject, AnyObject?, CFString?, OpaquePointer?, CFURL, CFDictionary?, CFArray?) -> Unmanaged<AnyObject>?
    private typealias Remove = @convention(c) (AnyObject, AnyObject) -> OSStatus

    /// `kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes`.
    static let resolutionFlags: UInt32 = 0x1 | 0x2

    public init() {}

    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        guard let handle = dlopen(nil, RTLD_NOW) else { return nil }
        return dlsym(handle, name)
    }

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        symbol(name).map { unsafeBitCast($0, to: type) }
    }

    public var isAvailable: Bool {
        ["LSSharedFileListCreate", "LSSharedFileListCopySnapshot", "LSSharedFileListItemCopyResolvedURL"].allSatisfy { Self.symbol($0) != nil }
    }

    private func makeList(_ list: SharedFileListName) throws(ExplorerError) -> AnyObject {
        guard let create = Self.function("LSSharedFileListCreate", as: Create.self) else {
            throw ExplorerError(.unsupported, itemName: list.rawValue)
        }
        var name = list.rawValue as CFString
        if let symbolName = list.symbolName, let pointer = Self.symbol(symbolName) {
            name = pointer.assumingMemoryBound(to: Unmanaged<CFString>.self).pointee.takeUnretainedValue()
        }
        guard let object = create(nil, name, nil)?.takeRetainedValue() else {
            throw ExplorerError(.unsupported, itemName: list.rawValue)
        }
        return object
    }

    private func rawItems(of list: AnyObject) throws(ExplorerError) -> [AnyObject] {
        guard let snapshot = Self.function("LSSharedFileListCopySnapshot", as: Snapshot.self) else {
            throw ExplorerError(.unsupported)
        }
        var seed: UInt32 = 0
        return (snapshot(list, &seed)?.takeRetainedValue() as? [AnyObject]) ?? []
    }

    private func resolvedURL(of item: AnyObject) -> URL? {
        guard let copyURL = Self.function("LSSharedFileListItemCopyResolvedURL", as: CopyURL.self) else { return nil }
        return copyURL(item, Self.resolutionFlags, nil)?.takeRetainedValue() as URL?
    }

    public func snapshot(of list: SharedFileListName) throws(ExplorerError) -> [SharedFileListItem] {
        let object = try makeList(list)
        let copyName = Self.function("LSSharedFileListItemCopyDisplayName", as: CopyName.self)
        let copyProperty = Self.function("LSSharedFileListItemCopyProperty", as: CopyProperty.self)
        return try rawItems(of: object).map { item in
            let name = copyName?(item)?.takeRetainedValue() as String?
            let special = copyProperty?(item, "com.apple.LSSharedFileList.SpecialItemIdentifier" as CFString)?.takeRetainedValue() as? String
            return SharedFileListItem(name: name, url: resolvedURL(of: item), specialIdentifier: special)
        }
    }

    public func insert(_ url: URL, into list: SharedFileListName) throws(ExplorerError) {
        let object = try makeList(list)
        guard let insert = Self.function("LSSharedFileListInsertItemURL", as: Insert.self),
              let lastPointer = Self.symbol("kLSSharedFileListItemLast")
        else { throw ExplorerError(.unsupported, url: url) }
        let last = lastPointer.assumingMemoryBound(to: Unmanaged<AnyObject>.self).pointee.takeUnretainedValue()
        guard insert(object, last, nil, nil, url as CFURL, nil, nil) != nil else {
            throw ExplorerError(.writeFailed, url: url)
        }
    }

    @discardableResult
    public func remove(_ url: URL, from list: SharedFileListName) throws(ExplorerError) -> Bool {
        let object = try makeList(list)
        guard let remove = Self.function("LSSharedFileListItemRemove", as: Remove.self) else {
            throw ExplorerError(.unsupported, url: url)
        }
        let target = IntegrationSupport.canonicalPath(url)
        var removed = false
        for item in try rawItems(of: object) {
            guard let resolved = resolvedURL(of: item), resolved.isFileURL, IntegrationSupport.canonicalPath(resolved) == target else { continue }
            if remove(object, item) == noErr { removed = true }
        }
        return removed
    }
}

/// Decodes Finder's NSKeyedArchiver list store (`*.sfl4`/`*.sfl3`/`*.sfl2`), the source of the
/// read-only sidebar import (MAC-G030, MAC-G031, D-69). The store is TCC-protected (reading it
/// needs Full Disk Access) and is never written.
public enum SharedFileListArchiveReader {
    /// The store folder.
    public static func storeFolder(homeDirectory: URL) -> URL {
        homeDirectory.appendingPathComponent("Library/Application Support/com.apple.sharedfilelist", isDirectory: true)
    }

    /// Reads a list from the newest store file that exists.
    public static func items(of list: SharedFileListName, homeDirectory: URL) throws(ExplorerError) -> [SharedFileListItem] {
        let folder = storeFolder(homeDirectory: homeDirectory)
        for name in list.storeFileNames() {
            let url = folder.appendingPathComponent(name) // posix-name: fixed store file names (<list>.sfl4/3/2)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch {
                throw ExplorerError(error, url: url, context: .privacyProtectedLocation)
            }
            return try items(fromArchive: data)
        }
        throw ExplorerError(.notFound, itemName: list.rawValue)
    }

    /// Decodes the archive: a root dictionary with `items`, each item a dictionary with
    /// `Bookmark` (bookmark data), optional `Name` and `CustomItemProperties`.
    public static func items(fromArchive data: Data) throws(ExplorerError) -> [SharedFileListItem] {
        let root: Any?
        do {
            let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
            unarchiver.requiresSecureCoding = false
            root = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey)
            unarchiver.finishDecoding()
        } catch {
            throw ExplorerError(.corrupt, underlyingDescription: String(describing: error))
        }
        guard let dictionary = root as? [String: Any], let items = dictionary["items"] as? [[String: Any]] else {
            throw ExplorerError(.corrupt)
        }
        return items.map { item in
            var url: URL?
            if let bookmark = item["Bookmark"] as? Data {
                var stale = false
                url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale)
            }
            let properties = item["CustomItemProperties"] as? [String: Any]
            let special = properties?["com.apple.LSSharedFileList.SpecialItemIdentifier"] as? String
            let hidden = PreferenceValue.bool(properties?["com.apple.LSSharedFileList.ItemIsHidden"]) ?? false
            let name = (item["Name"] as? String) ?? url.map { FileManager.default.displayName(atPath: $0.path) }
            return SharedFileListItem(name: name, url: url, specialIdentifier: special, isHidden: hidden)
        }
    }
}
