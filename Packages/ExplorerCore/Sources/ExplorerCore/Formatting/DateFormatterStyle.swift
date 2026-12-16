import Foundation
import Synchronization

/// The date formats of `view.dateFormat`, the single date model of the app (D-22, D-66,
/// Appendix C §C.4.3, VIEWS-G247).
///
/// - ``short`` (default, Windows style): the locale's short date with a four-digit year and the
///   short time, joined by one space without a comma: "9/25/2026 2:03 PM", „25.09.2026 14:03“.
/// - ``relative``: the Windows style with the relative word for today, yesterday and tomorrow
///   (German also „Vorgestern“ and „Übermorgen“): "Today 2:03 PM", „Heute 14:03“.
/// - ``medium`` (macOS style): `Date.FormatStyle(date: .abbreviated, time: .shortened)`.
///
/// Patterns are derived from the locale, never hard-coded (MAC-G087). Sorting, grouping and
/// filtering always use the raw `Date`.
public enum DateFormatterStyle: String, Sendable, Hashable, Codable, CaseIterable {
    /// The Windows style (default, D-22).
    case short
    /// The Windows style with relative day words.
    case relative
    /// The macOS style.
    case medium

    /// Whether durations, dimensions and GPS values use the Windows forms (short, relative) or
    /// the macOS forms (medium) (Appendix C open issue 24, proposed mapping).
    public var usesWindowsValueForms: Bool { self != .medium }

    /// The notifications after which visible dates and relative date buckets must be re-rendered.
    public static let invalidatingNotifications: [Notification.Name] = [
        .NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange, NSLocale.currentLocaleDidChangeNotification,
    ]

    /// The next moment at which relative words and buckets change (the next midnight).
    public static func nextRefreshDate(after now: Date, calendar: Calendar = .autoupdatingCurrent) -> Date {
        let start = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? now.addingTimeInterval(86_400)
    }

    // MARK: - Visible strings

    /// The date string of a column, the details pane, Tiles, Content and info tips.
    public func string(
        from date: Date,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        now: Date = Date()
    ) -> String {
        switch self {
        case .short:
            return Self.windowsString(from: date, locale: locale, timeZone: timeZone)
        case .relative:
            guard let word = Self.relativeDayWord(for: date, locale: locale, timeZone: timeZone, now: now) else {
                return Self.windowsString(from: date, locale: locale, timeZone: timeZone)
            }
            return word + " " + Self.windowsTimeString(from: date, locale: locale, timeZone: timeZone)
        case .medium:
            var style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
            style.timeZone = timeZone
            return date.formatted(style)
        }
    }

    /// Properties ▸ General (PANE-113): the complete date with seconds.
    public static func propertiesString(
        from date: Date, locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        var style = Date.FormatStyle(date: .complete, time: .standard, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// The spoken date for VoiceOver (A11Y-G002, A11Y-G019): the full date without relative
    /// words ("September 25, 2026 at 2:03 PM"), or with ``relative`` the lowercased relative day
    /// word and the time ("yesterday at 2:03 PM", „gestern um 14:03“).
    public func spokenString(
        from date: Date,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        now: Date = Date()
    ) -> String {
        if self == .relative, let word = Self.relativeDayWord(for: date, locale: locale, timeZone: timeZone, now: now) {
            var timeStyle = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
            timeStyle.timeZone = timeZone
            let time = date.formatted(timeStyle)
            let lowered = word.prefix(1).lowercased(with: locale) + word.dropFirst()
            return FormattingLocalization.loc("a11y.item.relativeDateTime \(lowered) \(time)", locale: locale)
        }
        var style = Date.FormatStyle(date: .long, time: .shortened, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// Whether `spokenString` uses a relative word for `date`.
    public func isSpokenRelative(_ date: Date, locale: Locale, timeZone: TimeZone, now: Date) -> Bool {
        self == .relative && Self.relativeDayWord(for: date, locale: locale, timeZone: timeZone, now: now) != nil
    }

    // MARK: - Windows style (D-22)

    /// The Windows date pattern of `locale`: the short date pattern with a four-digit year, one
    /// space, the short time pattern ("M/d/yyyy h:mm a", "dd.MM.yyyy HH:mm").
    public static func windowsPattern(locale: Locale) -> String {
        windowsDatePattern(locale: locale) + " " + windowsTimePattern(locale: locale)
    }

    /// The short date pattern with the year widened to four digits.
    public static func windowsDatePattern(locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .short
        formatter.timeStyle = .none
        return widenYear(formatter.dateFormat ?? "yyyy-MM-dd")
    }

    /// The short time pattern (narrow no-break spaces become spaces, as Windows prints them).
    public static func windowsTimePattern(locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return (formatter.dateFormat ?? "HH:mm").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// Replaces a two-digit year field ("yy") by "yyyy"; other year fields stay.
    static func widenYear(_ pattern: String) -> String {
        var result = ""
        var index = pattern.startIndex
        var inQuote = false
        while index < pattern.endIndex {
            let character = pattern[index]
            if character == "'" {
                inQuote.toggle()
                result.append(character)
                index = pattern.index(after: index)
                continue
            }
            if !inQuote, character == "y" {
                var end = index
                while end < pattern.endIndex, pattern[end] == "y" { end = pattern.index(after: end) }
                let run = pattern.distance(from: index, to: end)
                result += run == 2 ? "yyyy" : String(repeating: "y", count: run)
                index = end
                continue
            }
            result.append(character)
            index = pattern.index(after: index)
        }
        return result
    }

    private static let formatterCache = Mutex<[String: DateFormatter]>([:])

    private static func format(_ date: Date, pattern: String, locale: Locale, timeZone: TimeZone) -> String {
        let cacheKey = "\(locale.identifier)|\(timeZone.identifier)|\(pattern)"
        return formatterCache.withLock { cache in
            let formatter: DateFormatter
            if let cached = cache[cacheKey] {
                formatter = cached
            } else {
                formatter = DateFormatter()
                formatter.locale = locale
                formatter.timeZone = timeZone
                formatter.dateFormat = pattern
                if cache.count > 64 { cache.removeAll() }
                cache[cacheKey] = formatter
            }
            return formatter.string(from: date)
        }
    }

    static func windowsString(from date: Date, locale: Locale, timeZone: TimeZone) -> String {
        format(date, pattern: windowsPattern(locale: locale), locale: locale, timeZone: timeZone)
    }

    static func windowsTimeString(from date: Date, locale: Locale, timeZone: TimeZone) -> String {
        format(date, pattern: windowsTimePattern(locale: locale), locale: locale, timeZone: timeZone)
    }

    // MARK: - Relative day words

    /// The locale's relative word for the day of `date` relative to `now` ("Today", "Yesterday",
    /// „Vorgestern“ …), `nil` when the locale has no word for that day.
    ///
    /// `DateFormatter.doesRelativeDateFormatting` always compares with the real clock, so the
    /// word is taken from a proxy date at the same day offset from the real current day; `now`
    /// stays injectable for tests and midnight re-rendering.
    public static func relativeDayWord(
        for date: Date, locale: Locale, timeZone: TimeZone, now: Date = Date()
    ) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = timeZone
        let startOfDate = calendar.startOfDay(for: date)
        let startOfNow = calendar.startOfDay(for: now)
        guard let offset = calendar.dateComponents([.day], from: startOfNow, to: startOfDate).day, abs(offset) <= 2 else {
            return nil
        }
        let realNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
        guard let proxy = calendar.date(byAdding: .day, value: offset, to: realNoon) else { return nil }
        let relative = DateFormatter()
        relative.locale = locale
        relative.timeZone = timeZone
        relative.dateStyle = .short
        relative.timeStyle = .none
        relative.doesRelativeDateFormatting = true
        let absolute = DateFormatter()
        absolute.locale = locale
        absolute.timeZone = timeZone
        absolute.dateStyle = .short
        absolute.timeStyle = .none
        let word = relative.string(from: proxy)
        return word == absolute.string(from: proxy) ? nil : word
    }
}
