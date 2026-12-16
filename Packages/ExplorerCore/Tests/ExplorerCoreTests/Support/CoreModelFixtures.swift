import Foundation
import UniformTypeIdentifiers
@testable import ExplorerCore

/// Builders for in-memory items and fixed locales, calendars and dates used by the model tests.
enum CoreModelFixtures {
    static let enUS = Locale(identifier: "en_US")
    static let deDE = Locale(identifier: "de_DE")
    static let enGB = Locale(identifier: "en_GB")
    static let berlin = TimeZone(identifier: "Europe/Berlin") ?? .gmt
    static let root = URL(fileURLWithPath: "/Fixture", isDirectory: true)
    static let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)

    /// A Gregorian calendar in Berlin time with the first weekday of `locale`.
    static func calendar(_ locale: Locale) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = berlin
        calendar.firstWeekday = locale.identifier.hasPrefix("de") ? 2 : 1
        return calendar
    }

    /// A date in Berlin time.
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date()
    }

    /// A file item; the content type follows the extension unless given.
    static func file(
        _ name: String,
        in folder: URL = root,
        size: Int64? = 1_000,
        modified: Date? = nil,
        created: Date? = nil,
        kind: ItemKind = .file,
        type: String? = nil,
        contentType: UTType? = nil,
        flags: ItemFlags = [],
        tags: [FinderTag] = [],
        cloud: CloudItemStatus? = nil,
        extra: [PropertyKey: PropertyValue] = [:]
    ) -> FileItem {
        let url = folder.appendingPathComponent(name, isDirectory: kind.isContainer || kind == .package)
        let resolvedType = contentType ?? UTType(filenameExtension: (name as NSString).pathExtension)
        return FileItem(
            url: url, name: name, kind: kind, contentType: resolvedType,
            typeDescription: type ?? resolvedType?.localizedDescription ?? "", size: size, allocatedSize: size,
            dateCreated: created, dateModified: modified, flags: flags, tags: tags, cloudStatus: cloud, extra: extra
        )
    }

    /// A folder item (no size).
    static func folder(_ name: String, in folder: URL = root, modified: Date? = nil) -> FileItem {
        let url = folder.appendingPathComponent(name, isDirectory: true)
        return FileItem(url: url, name: name, kind: .folder, contentType: .folder, typeDescription: "Folder", size: nil, dateModified: modified)
    }
}
