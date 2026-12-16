import CoreServices
import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// Reads Spotlight attributes of one file (`MDItemCopyAttributes`); injectable for tests.
public protocol SpotlightAttributeReading: Sendable {
    /// The values of `names` for the file at `url` (missing attributes are absent). Blocking.
    func attributes(_ names: [String], of url: URL) -> [String: SpotlightValue]
}

/// The production Spotlight attribute reader (`MDItemCreateWithURL` + `MDItemCopyAttributes`).
public struct MDItemAttributeReader: SpotlightAttributeReading {
    /// Creates a reader.
    public init() {}

    /// Reads the attributes through `MDItem` (blocking; call from a private queue).
    public func attributes(_ names: [String], of url: URL) -> [String: SpotlightValue] {
        guard !names.isEmpty, let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
              let raw = MDItemCopyAttributes(item, names as CFArray) as? [String: Any] else { return [:] }
        var result: [String: SpotlightValue] = [:]
        for (name, value) in raw {
            if let converted = SpotlightValue(value) { result[name] = converted }
        }
        return result
    }
}

/// Extended properties for columns, the details pane and the search post-filter (plan §4.2,
/// Appendix C §C.0.2 providers `MD:`, `IIO:`, `AV:`, `PDF:`, `OOXML:`, `MAIL:`, `BNDL:` and the
/// `xattr:` fallbacks of those chains).
///
/// Values are read lazily per requested ``PropertyKey`` set, one reader family at a time in the
/// precedence order of the catalog's Source column (the first family that yields a value wins),
/// and cached per file version (path, modification date, size). Blocking readers (Spotlight,
/// ImageIO, PDFKit, ZIP/XML, mail headers, bundles, xattrs) run on private serial queues with
/// the dataless policy off, never on the cooperative pool or the main actor; AVFoundation uses
/// its asynchronous loading API.
public final class MetadataProvider: Sendable {
    /// A file version: values are cached per path, modification date and size.
    struct FileKey: Hashable, Sendable {
        var path: String
        var modified: Date?
        var size: Int64?
    }

    struct CacheEntry: Sendable {
        /// The values read so far per family (families that were read and yielded nothing are
        /// cached as empty dictionaries, so they are not read again).
        var families: [MetadataFamily: [PropertyKey: PropertyValue]] = [:]
        var lastUse: UInt64 = 0
    }

    struct Cache: Sendable {
        var entries: [FileKey: CacheEntry] = [:]
        var clock: UInt64 = 0
    }

    private let spotlight: any SpotlightAttributeReading
    /// The private queues of the blocking readers (dataless policy off, DEV-067).
    let pool: BlockingWorkPool
    private let cache = Mutex(Cache())
    private let cacheLimit: Int
    private let mediaTimeout: Duration

    /// - Parameters:
    ///   - spotlight: the Spotlight attribute reader (tests inject a fake).
    ///   - cacheLimit: the number of file versions kept in memory.
    ///   - parallelism: the number of private queues for blocking readers.
    ///   - mediaTimeout: the time limit of one AVFoundation read (network files can stall).
    public init(
        spotlight: any SpotlightAttributeReading = MDItemAttributeReader(), cacheLimit: Int = 20_000, parallelism: Int = 4,
        mediaTimeout: Duration = .seconds(10)
    ) {
        self.spotlight = spotlight
        self.cacheLimit = max(16, cacheLimit)
        pool = BlockingWorkPool(label: "metadata", width: parallelism)
        self.mediaTimeout = mediaTimeout
    }

    /// The properties this provider can produce (the catalog keys with an ExplorerSearch source).
    public static var providedKeys: Set<PropertyKey> { PropertyRegistry.providedKeys }

    /// Reads the requested properties of an item. Keys this provider cannot produce and keys
    /// without a value are absent from the result.
    ///
    /// - Parameter allowsSpotlight: `false` skips the `MD:` family (non-indexed and network
    ///   volumes, where Spotlight has no values, VIEWS-G273).
    public func values(for item: FileItem, keys: Set<PropertyKey>, allowsSpotlight: Bool = true) async -> [PropertyKey: PropertyValue] {
        guard item.archivePath == nil, item.kind != .virtual else { return [:] }
        let wanted = keys.filter(PropertyRegistry.isProvided)
        guard !wanted.isEmpty else { return [:] }
        let fileKey = FileKey(path: SearchPaths.path(of: item.url), modified: item.dateModified, size: item.size)
        var result: [PropertyKey: PropertyValue] = [:]
        var families = cachedFamilies(fileKey)
        for key in wanted.sorted() {
            for family in PropertyRegistry.families(for: key) where applies(family, to: item, allowsSpotlight: allowsSpotlight) {
                if families[family] == nil {
                    let values = await read(family, item: item, keys: wanted)
                    families[family] = values
                    store(fileKey, family: family, values: values)
                }
                if let value = families[family]?[key], !value.isNone {
                    result[key] = value
                    break
                }
            }
        }
        return result
    }

    /// Reads the requested properties of the file at `url` (stats the file for the cache key).
    public func values(forFileAt url: URL, keys: Set<PropertyKey>, allowsSpotlight: Bool = true) async -> [PropertyKey: PropertyValue] {
        let item = await pool.perform { _ in Self.statItem(url) }
        return await values(for: item, keys: keys, allowsSpotlight: allowsSpotlight)
    }

    /// Returns the items with the requested properties merged into `extra` (values already in
    /// `extra` are kept).
    public func loading(_ keys: Set<PropertyKey>, into items: [FileItem], allowsSpotlight: Bool = true) async -> [FileItem] {
        var result: [FileItem] = []
        result.reserveCapacity(items.count)
        for var item in items {
            let missing = keys.filter { item.extra[$0] == nil }
            if !missing.isEmpty {
                for (key, value) in await values(for: item, keys: missing, allowsSpotlight: allowsSpotlight) { item.extra[key] = value }
            }
            result.append(item)
        }
        return result
    }

    /// The custom properties of an Office document (`docProps/custom.xml`, PANE-134).
    public func customDocumentProperties(of url: URL) async -> [CustomDocumentProperty] {
        await pool.perform { _ in
            withIOPolicy(.doNotMaterialize) { OfficeDocumentReader.customProperties(url) }
        }
    }

    /// Forgets the cached values of a file (after a change event or a metadata edit).
    public func invalidate(_ url: URL) {
        let path = SearchPaths.path(of: url)
        cache.withLock { cache in
            for key in cache.entries.keys where key.path == path { cache.entries.removeValue(forKey: key) }
        }
    }

    /// Forgets every cached value.
    public func removeAll() {
        cache.withLock { $0.entries.removeAll() }
    }

    /// The number of cached file versions (tests, diagnostics).
    public var cachedFileCount: Int { cache.withLock { $0.entries.count } }

    // MARK: - Families

    /// Whether a reader family can have values for the item (by content type and kind).
    func applies(_ family: MetadataFamily, to item: FileItem, allowsSpotlight: Bool) -> Bool {
        let type = item.contentType ?? UTType(filenameExtension: item.fileExtension)
        switch family {
        case .spotlight:
            return allowsSpotlight
        case .image:
            return !item.isFolderLike && type?.conforms(to: .image) == true
        case .media:
            return !item.isFolderLike && (type?.conforms(to: .audiovisualContent) == true || type?.conforms(to: .audio) == true)
        case .pdf:
            return !item.isFolderLike && type?.conforms(to: .pdf) == true
        case .document:
            guard !item.isFolderLike else { return false }
            return OfficeDocumentReader.isZipDocument(item.url, contentType: type)
                || OfficeDocumentReader.attributedStringExtensions.contains(item.fileExtension.lowercased())
                || type?.conforms(to: .rtf) == true
        case .mail:
            return !item.isFolderLike && MailHeaderReader.isMailFile(item.url, contentType: type)
        case .bundle:
            return item.kind == .package || item.flags.contains(.package)
        case .extendedAttributes:
            return true
        }
    }

    func read(_ family: MetadataFamily, item: FileItem, keys: Set<PropertyKey>) async -> [PropertyKey: PropertyValue] {
        let url = item.url
        let type = item.contentType ?? UTType(filenameExtension: item.fileExtension)
        switch family {
        case .media:
            guard !item.flags.contains(.dataless) else { return [:] }
            return await Self.withTimeout(mediaTimeout) { await MediaMetadataReader.read(url) } ?? [:]
        case .spotlight:
            let attributes = keys.flatMap(PropertyRegistry.readableSpotlightAttributes(for:))
            let reader = spotlight
            let raw = await pool.perform { _ in reader.attributes(Array(Set(attributes)).sorted(), of: url) }
            var values: [PropertyKey: PropertyValue] = [:]
            for key in keys {
                let names = PropertyRegistry.readableSpotlightAttributes(for: key)
                let found = names.compactMap { raw[$0] }
                guard !found.isEmpty else { continue }
                let value = PropertyRegistry.value(fromSpotlight: found, for: key)
                if !value.isNone { values[key] = value }
            }
            return values
        case .image, .pdf, .document, .mail, .bundle, .extendedAttributes:
            if item.flags.contains(.dataless), family != .extendedAttributes, family != .bundle { return [:] }
            return await pool.perform { _ in
                withIOPolicy(.doNotMaterialize) {
                    switch family {
                    case .image: ImageMetadataReader.read(url)
                    case .pdf: PDFMetadataReader.read(url)
                    case .document: OfficeDocumentReader.read(url, contentType: type)
                    case .mail: MailHeaderReader.read(url)
                    case .bundle: BundleInfoReader.read(url)
                    case .extendedAttributes: ExtendedAttributeReader.read(url)
                    case .spotlight, .media: [:]
                    }
                }
            }
        }
    }

    // MARK: - Cache

    func cachedFamilies(_ key: FileKey) -> [MetadataFamily: [PropertyKey: PropertyValue]] {
        cache.withLock { cache in
            guard var entry = cache.entries[key] else { return [:] }
            cache.clock += 1
            entry.lastUse = cache.clock
            cache.entries[key] = entry
            return entry.families
        }
    }

    func store(_ key: FileKey, family: MetadataFamily, values: [PropertyKey: PropertyValue]) {
        let limit = cacheLimit
        cache.withLock { cache in
            cache.clock += 1
            var entry = cache.entries[key] ?? CacheEntry()
            entry.families[family] = values
            entry.lastUse = cache.clock
            cache.entries[key] = entry
            if cache.entries.count > limit {
                // Evict the least recently used quarter.
                let victims = cache.entries.sorted { $0.value.lastUse < $1.value.lastUse }.prefix(limit / 4).map(\.key)
                for victim in victims { cache.entries.removeValue(forKey: victim) }
            }
        }
    }

    // MARK: - Helpers

    static func statItem(_ url: URL) -> FileItem {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .totalFileSizeKey, .contentTypeKey, .isDirectoryKey, .isPackageKey]
        let values = try? url.resourceValues(forKeys: keys)
        let kind: ItemKind = values?.isPackage == true ? .package : (values?.isDirectory == true ? .folder : .file)
        return FileItem(
            url: url, kind: kind, contentType: values?.contentType, size: values?.totalFileSize.map(Int64.init),
            dateModified: values?.contentModificationDate, flags: kind == .package ? [.package] : []
        )
    }

    /// Runs `operation` and returns `nil` when it takes longer than `timeout` (the operation is
    /// cancelled then and its late result is discarded).
    static func withTimeout<T: Sendable>(_ timeout: Duration, _ operation: @escaping @Sendable () async -> T) async -> T? {
        await AsyncTimeout.run(timeout, operation)
    }
}
