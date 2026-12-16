import Darwin
import ExplorerCore
import Foundation

/// Reads and writes the metadata that lives outside a file's contents (D-24, D-25, D-26): Finder
/// tags, the Finder comment, the Spotlight star rating of non-image files, the hidden, locked,
/// extension-hidden, stationery, backup-exclusion and pinned flags, quarantine, Where from and
/// the dates. Changes are applied in place (they are atomic system calls). Blocking; runs on the
/// job's I/O queue.
enum FinderMetadataWriter {
    static let commentAttribute = "com.apple.metadata:kMDItemFinderComment"
    static let ratingAttribute = "com.apple.metadata:kMDItemStarRating"
    static let whereFromAttribute = "com.apple.metadata:kMDItemWhereFroms"
    static let downloadedDateAttribute = "com.apple.metadata:kMDItemDownloadedDate"
    static let quarantineAttribute = "com.apple.quarantine"
    static let pinnedAttribute = "com.apple.fileprovider.pinned#PX"
    static let finderInfoAttribute = "com.apple.FinderInfo"
    static let tagsAttribute = FinderTag.userTagsAttributeName
    /// The legacy color label in the Finder flags (bits 1–3).
    static let labelMask: UInt16 = 0x000E
    /// `kIsStationery` in the Finder flags (bytes 8–9 of the Finder info, big-endian).
    static let stationeryFlag: UInt16 = 0x0800

    /// The fields this writer handles.
    static let fields: Set<PropertyField> = [
        .tags, .finderComment, .rating, .hidden, .locked, .extensionHidden, .stationery, .excludedFromBackup, .quarantine, .pinned,
        .spotlightIndexing, .dateCreated, .dateModified, .whereFrom, .dateDownloaded,
    ]

    /// The marker file that keeps Spotlight out of a folder (PANE-115).
    static let neverIndexName = ".metadata_never_index"

    // MARK: Reading

    /// The current value of `field` as the change that restores it.
    static func current(_ field: PropertyField, of url: URL) throws(ExplorerError) -> PropertyChange {
        switch field {
        case .tags:
            return .tags(try tags(of: url))
        case .finderComment:
            return .finderComment(try WriterXattr.get(commentAttribute, of: url).flatMap(decodeString))
        case .rating:
            return .rating(try WriterXattr.get(ratingAttribute, of: url).flatMap(decodeInt))
        case .hidden:
            return .hidden(try WriterPOSIX.linkStatus(url).st_flags & UInt32(UF_HIDDEN) != 0)
        case .locked:
            return .locked(try WriterPOSIX.linkStatus(url).st_flags & UInt32(UF_IMMUTABLE) != 0)
        case .extensionHidden:
            return .extensionHidden(try resourceValues(url, [.hasHiddenExtensionKey]).hasHiddenExtension ?? false)
        case .stationery:
            let info = try WriterXattr.get(finderInfoAttribute, of: url, followLinks: false)
            return .stationery(info.map { finderFlags(of: $0) & stationeryFlag != 0 } ?? false)
        case .excludedFromBackup:
            return .excludedFromBackup(try resourceValues(url, [.isExcludedFromBackupKey]).isExcludedFromBackup ?? false)
        case .quarantine:
            return .quarantine(try WriterXattr.get(quarantineAttribute, of: url, followLinks: false))
        case .pinned:
            return .pinned(try WriterXattr.get(pinnedAttribute, of: url, followLinks: false) != nil)
        case .spotlightIndexing:
            return .spotlightIndexing(!WriterPOSIX.exists(url.appending(component: neverIndexName))) // posix-name: fixed marker name
        case .dateCreated:
            return .dateCreated(WriterPOSIX.creationDate(try WriterPOSIX.linkStatus(url)))
        case .dateModified:
            return .dateModified(WriterPOSIX.modificationDate(try WriterPOSIX.linkStatus(url)))
        case .whereFrom:
            return .whereFrom(try WriterXattr.get(whereFromAttribute, of: url, followLinks: false))
        case .dateDownloaded:
            return .dateDownloaded(try WriterXattr.get(downloadedDateAttribute, of: url, followLinks: false))
        default:
            throw ExplorerError(.unsupported, url: url, itemName: field.rawValue)
        }
    }

    /// The Finder tags of an item with their colors (`_kMDItemUserTags`, "Name\n<color>").
    static func tags(of url: URL) throws(ExplorerError) -> [FinderTag] {
        guard let data = try WriterXattr.get(tagsAttribute, of: url, followLinks: false),
              let values = WriterXattr.propertyListValue(data) as? [String] else { return [] }
        return values.map(FinderTagCoding.decode).filter { !$0.name.isEmpty }
    }

    // MARK: Writing

    /// Applies one change in place.
    static func apply(_ change: PropertyChange, to url: URL) throws(ExplorerError) {
        switch change {
        case .tags(let tags):
            try setTags(deduplicated(tags), on: url)
        case .addTags(let added):
            var tags = try self.tags(of: url)
            for tag in added where !tags.contains(where: { TagMatcher.namesMatch($0.name, tag.name) }) { tags.append(tag) }
            try setTags(deduplicated(tags), on: url)
        case .removeTags(let removed):
            let tags = try self.tags(of: url).filter { tag in !removed.contains { TagMatcher.namesMatch($0, tag.name) } }
            try setTags(tags, on: url)
        case .renameTag(let old, let new):
            var tags = try self.tags(of: url)
            guard let index = tags.firstIndex(where: { TagMatcher.namesMatch($0.name, old) }) else { return }
            let color = new.color == .none ? tags[index].color : new.color
            tags[index] = FinderTag(name: new.name, color: color)
            try setTags(deduplicated(tags), on: url)
        case .recolorTag(let name, let color):
            var tags = try self.tags(of: url)
            guard let index = tags.firstIndex(where: { TagMatcher.namesMatch($0.name, name) }), tags[index].color != color else { return }
            tags[index].color = color
            try setTags(tags, on: url)
        case .finderComment(let text):
            if let value = text, !value.isEmpty {
                try WriterXattr.set(commentAttribute, try WriterXattr.propertyListData(value), on: url)
            } else {
                try WriterXattr.remove(commentAttribute, from: url)
            }
        case .rating(let stars):
            if let value = stars, value > 0 {
                try WriterXattr.set(ratingAttribute, try WriterXattr.propertyListData(min(value, 5)), on: url)
            } else {
                try WriterXattr.remove(ratingAttribute, from: url)
            }
        case .hidden(let hidden):
            try setFlag(UInt32(UF_HIDDEN), hidden, on: url)
        case .locked(let locked):
            try setFlag(UInt32(UF_IMMUTABLE), locked, on: url)
        case .extensionHidden(let hidden):
            var values = URLResourceValues()
            values.hasHiddenExtension = hidden
            try setResourceValues(values, on: url)
        case .stationery(let stationery):
            try setStationery(stationery, on: url)
        case .excludedFromBackup(let excluded):
            var values = URLResourceValues()
            values.isExcludedFromBackup = excluded
            try setResourceValues(values, on: url)
        case .quarantine(let value):
            try WriterXattr.assign(quarantineAttribute, value, on: url, followLinks: false)
        case .pinned(let pinned):
            try WriterXattr.assign(pinnedAttribute, pinned ? Data("1".utf8) : nil, on: url, followLinks: false)
        case .spotlightIndexing(let allowed):
            try setSpotlightIndexing(allowed, in: url)
        case .dateCreated(let date):
            var values = URLResourceValues()
            values.creationDate = date
            try setResourceValues(values, on: url)
        case .dateModified(let date):
            var values = URLResourceValues()
            values.contentModificationDate = date
            try setResourceValues(values, on: url)
        case .whereFrom(let value):
            try WriterXattr.assign(whereFromAttribute, value, on: url, followLinks: false)
        case .dateDownloaded(let value):
            try WriterXattr.assign(downloadedDateAttribute, value, on: url, followLinks: false)
        default:
            throw ExplorerError(.unsupported, url: url, itemName: change.field.rawValue)
        }
    }

    /// Writes the Finder tags with their colors as `_kMDItemUserTags` (a binary property list of
    /// "Name\n<color>" strings, as Finder writes it) and keeps the legacy color label of the
    /// Finder info on the last colored tag. `NSURL`'s `tagNamesKey` setter is not used: it writes
    /// every tag without its color.
    static func setTags(_ tags: [FinderTag], on url: URL) throws(ExplorerError) {
        let cleaned = tags.filter { !$0.name.isEmpty }
        if cleaned.isEmpty {
            try WriterXattr.remove(tagsAttribute, from: url, followLinks: false)
        } else {
            try WriterXattr.set(tagsAttribute, try WriterXattr.propertyListData(cleaned.map(FinderTagCoding.encode)), on: url, followLinks: false)
        }
        let label = cleaned.last(where: { $0.color != .none })?.color ?? .none
        try setLabel(label, on: url)
    }

    /// Creates or removes `.metadata_never_index` in a folder.
    private static func setSpotlightIndexing(_ allowed: Bool, in folder: URL) throws(ExplorerError) {
        guard WriterPOSIX.isDirectory(try WriterPOSIX.status(folder)) else { throw ExplorerError(.unsupported, url: folder) }
        let marker = folder.appending(component: neverIndexName) // posix-name: fixed marker name
        if allowed {
            guard unlink(marker.path) == 0 || errno == ENOENT else { throw ExplorerError.posix(errno, url: marker) }
        } else if !WriterPOSIX.exists(marker) {
            try WriterPOSIX.writeNewFile(marker, data: Data())
        }
    }

    /// Tags without repeated names (the first spelling and color win, MAC-G021).
    static func deduplicated(_ tags: [FinderTag]) -> [FinderTag] {
        var result: [FinderTag] = []
        for tag in tags where !tag.name.isEmpty && !result.contains(where: { TagMatcher.namesMatch($0.name, tag.name) }) {
            result.append(tag)
        }
        return result
    }

    /// Sets the legacy color label bits of the Finder info.
    private static func setLabel(_ color: TagColor, on url: URL) throws(ExplorerError) {
        let existing = try WriterXattr.get(finderInfoAttribute, of: url, followLinks: false)
        guard existing != nil || color != .none else { return }
        var info = existing ?? Data(count: 32)
        if info.count < 32 { info.append(Data(count: 32 - info.count)) }
        let flags = finderFlags(of: info)
        let updated = (flags & ~labelMask) | (UInt16(color.rawValue) << 1)
        guard updated != flags else { return }
        try writeFinderFlags(updated, into: &info, on: url)
    }

    /// The legacy color label of the Finder info.
    static func label(of url: URL) -> TagColor {
        guard let info = try? WriterXattr.get(finderInfoAttribute, of: url, followLinks: false) else { return .none }
        return TagColor(rawValue: Int((finderFlags(of: info) & labelMask) >> 1)) ?? .none
    }

    private static func setFlag(_ flag: UInt32, _ on: Bool, on url: URL) throws(ExplorerError) {
        let flags = try WriterPOSIX.flags(url)
        let updated = on ? flags | flag : flags & ~flag
        guard updated != flags else { return }
        try WriterPOSIX.setFlags(updated, on: url)
    }

    private static func setStationery(_ stationery: Bool, on url: URL) throws(ExplorerError) {
        var info = try WriterXattr.get(finderInfoAttribute, of: url, followLinks: false) ?? Data(count: 32)
        if info.count < 32 { info.append(Data(count: 32 - info.count)) }
        var flags = finderFlags(of: info)
        flags = stationery ? flags | stationeryFlag : flags & ~stationeryFlag
        try writeFinderFlags(flags, into: &info, on: url)
    }

    /// Stores the Finder flags (bytes 8–9, big-endian) and writes the Finder info, removing it
    /// when it is all zeros.
    private static func writeFinderFlags(_ flags: UInt16, into info: inout Data, on url: URL) throws(ExplorerError) {
        info[info.startIndex + 8] = UInt8(flags >> 8)
        info[info.startIndex + 9] = UInt8(flags & 0xFF)
        if info.allSatisfy({ $0 == 0 }) {
            try WriterXattr.remove(finderInfoAttribute, from: url, followLinks: false)
        } else {
            try WriterXattr.set(finderInfoAttribute, info, on: url, followLinks: false)
        }
    }

    static func finderFlags(of info: Data) -> UInt16 {
        guard info.count >= 10 else { return 0 }
        return UInt16(info[info.startIndex + 8]) << 8 | UInt16(info[info.startIndex + 9])
    }

    // MARK: Helpers

    private static func resourceValues(_ url: URL, _ keys: Set<URLResourceKey>) throws(ExplorerError) -> URLResourceValues {
        // A fresh URL: resource values are cached per URL object.
        let fresh = URL(fileURLWithPath: url.path)
        do {
            return try fresh.resourceValues(forKeys: keys)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    private static func setResourceValues(_ values: URLResourceValues, on url: URL) throws(ExplorerError) {
        var target = URL(fileURLWithPath: url.path)
        do {
            try target.setResourceValues(values)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    static func decodeString(_ data: Data) -> String? {
        if let value = WriterXattr.propertyListValue(data) as? String { return value }
        return String(data: data, encoding: .utf8)
    }

    static func decodeInt(_ data: Data) -> Int? {
        if let value = WriterXattr.propertyListValue(data) as? NSNumber { return value.intValue }
        return String(data: data, encoding: .utf8).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}
