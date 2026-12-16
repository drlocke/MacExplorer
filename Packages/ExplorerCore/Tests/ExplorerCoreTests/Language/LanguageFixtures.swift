import Foundation
import UniformTypeIdentifiers
@testable import ExplorerCore

/// Shared fixtures of the Language test suites (calendars, fixed clocks, file items).
enum LanguageFixtures {
    /// A Gregorian calendar with the locale's first weekday and the given time zone.
    static func calendar(locale identifier: String, timeZone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: identifier)
        calendar.timeZone = TimeZone(identifier: timeZone) ?? .gmt
        calendar.firstWeekday = identifier.hasPrefix("de") ? 2 : 1
        calendar.minimumDaysInFirstWeek = identifier.hasPrefix("de") ? 4 : 1
        return calendar
    }

    static let germanCalendar = calendar(locale: "de_DE", timeZone: "Europe/Berlin")
    static let americanCalendar = calendar(locale: "en_US", timeZone: "America/New_York")

    /// A date from components in a calendar.
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0, calendar: Calendar = germanCalendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)) ?? Date(timeIntervalSince1970: 0)
    }

    /// Wednesday, 23 September 2026, 10:00 in Berlin (the Appendix C worked example).
    static let wednesday = date(2026, 9, 23, 10)

    /// English parser at the fixed clock (German calendar unless given).
    static func parser(language: AQSKeywordTable.Language = .english, locale: String = "en_US", calendar: Calendar = germanCalendar, now: Date = wednesday) -> AQSParser {
        AQSParser(language: language, locale: Locale(identifier: locale), calendar: calendar, now: now)
    }

    /// A file item with the given properties.
    static func item(
        _ path: String,
        kind: ItemKind = .file,
        displayName: String? = nil,
        type: UTType? = nil,
        typeDescription: String = "",
        size: Int64? = nil,
        modified: Date? = nil,
        created: Date? = nil,
        accessed: Date? = nil,
        added: Date? = nil,
        tags: [String] = [],
        flags: ItemFlags = [],
        archivePath: String? = nil,
        extra: [PropertyKey: PropertyValue] = [:]
    ) -> FileItem {
        let url = URL(fileURLWithPath: path, isDirectory: kind == .folder)
        let name = url.lastPathComponent
        let contentType = type ?? (kind == .folder ? .folder : UTType(filenameExtension: url.pathExtension))
        return FileItem(
            url: url,
            name: name,
            displayName: displayName ?? FileNameCodec.display(fromPOSIX: name),
            kind: kind,
            contentType: contentType,
            typeDescription: typeDescription,
            size: kind == .folder ? nil : (size ?? 1_000),
            dateCreated: created,
            dateModified: modified,
            dateAccessed: accessed,
            dateAdded: added,
            flags: flags,
            tags: tags.map { FinderTag(name: $0) },
            archivePath: archivePath,
            extra: extra
        )
    }
}
