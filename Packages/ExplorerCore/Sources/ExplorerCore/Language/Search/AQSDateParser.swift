import Foundation

/// Parses absolute dates of AQS values into intervals (SRCH-055).
///
/// Accepted forms:
/// - the locale's numeric short format in its component order (`1/26/2010` in en_US,
///   `26.01.2010` in de_DE; `/`, `.` and `-` separate),
/// - medium and long forms with month names in the locale's language or English
///   (`Jan 26, 2010`, `26. Januar 2010`),
/// - an optional time (`10/15/2002 19:00`, `7:00 PM`, `19:00:30`, `19:00 Uhr`),
/// - ISO 8601 with or without time and zone (`2010-01-26`, `2010-01-26T10:00:00Z`),
///   `yyyy` (that year) and `yyyy-MM` (that month).
///
/// The precision decides the interval: a day → `[start of day, next day)`, a minute →
/// `[minute, +60 s)`. Two-digit years use a 50-year window around the current year.
public struct AQSDateParser: Sendable {
    /// The locale of date formats and month names.
    public var locale: Locale
    /// The calendar dates are interpreted in.
    public var calendar: Calendar
    /// The reference for two-digit years.
    public var now: Date

    /// A parser for the current locale and calendar.
    public init(locale: Locale = .autoupdatingCurrent, calendar: Calendar = .autoupdatingCurrent, now: Date = Date()) {
        self.locale = locale
        self.calendar = calendar
        self.now = now
    }

    /// The precision of a parsed date.
    enum Precision {
        case year, month, day, minute, second
    }

    /// The interval an absolute date denotes, or `nil` when `text` is not a date.
    public func parse(_ text: String) -> DateInterval? {
        let cleaned = AQSLexer.removingDirectionalMarks(text).trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty, cleaned.contains(where: \.isNumber) else { return nil }
        if let iso = parseISO(cleaned) { return iso }
        return parseLocalized(cleaned)
    }

    // MARK: - ISO 8601

    func parseISO(_ text: String) -> DateInterval? {
        let pattern = #"^(\d{4})(?:-(\d{1,2})(?:-(\d{1,2})(?:[T ](\d{1,2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?\s*(Z|[+-]\d{2}(?::?\d{2})?)?)?)?)?$"#
        guard let groups = Self.match(pattern, in: text) else { return nil }
        guard let year = Int(groups[1] ?? "") else { return nil }
        var components = DateComponents(year: year)
        var precision = Precision.year
        var zone = calendar.timeZone
        if let month = groups[2].flatMap(Int.init) {
            components.month = month
            precision = .month
        }
        if let day = groups[3].flatMap(Int.init) {
            components.day = day
            precision = .day
        }
        if let hour = groups[4].flatMap(Int.init), let minute = groups[5].flatMap(Int.init) {
            components.hour = hour
            components.minute = minute
            precision = .minute
            if let second = groups[6].flatMap(Int.init) {
                components.second = second
                precision = .second
            }
            if let designator = groups[7] {
                guard let parsed = Self.timeZone(fromISODesignator: designator) else { return nil }
                zone = parsed
            }
        }
        return interval(for: components, precision: precision, timeZone: zone)
    }

    static func timeZone(fromISODesignator designator: String) -> TimeZone? {
        if designator == "Z" { return TimeZone(secondsFromGMT: 0) }
        let sign = designator.hasPrefix("-") ? -1 : 1
        let digits = designator.dropFirst().filter(\.isNumber)
        guard digits.count == 2 || digits.count == 4 else { return nil }
        let hours = Int(digits.prefix(2)) ?? 0
        let minutes = digits.count == 4 ? Int(digits.suffix(2)) ?? 0 : 0
        return TimeZone(secondsFromGMT: sign * (hours * 3600 + minutes * 60))
    }

    // MARK: - Localized forms

    func parseLocalized(_ text: String) -> DateInterval? {
        let (datePart, time) = splitTime(text)
        guard let datePart, !datePart.isEmpty else { return nil }
        guard var components = parseNumericDate(datePart) ?? parseNamedDate(datePart) else { return nil }
        // "January 2010" names a month.
        var precision = components.day == nil ? Precision.month : Precision.day
        if let time {
            guard precision == .day else { return nil }
            components.hour = time.hour
            components.minute = time.minute
            precision = .minute
            if let second = time.second {
                components.second = second
                precision = .second
            }
        }
        return interval(for: components, precision: precision, timeZone: calendar.timeZone)
    }

    struct TimeOfDay {
        var hour: Int
        var minute: Int
        var second: Int?
    }

    /// Splits a trailing time (`19:00`, `7:00 PM`, `19:00:30`, `19:00 Uhr`) from the date.
    func splitTime(_ text: String) -> (String?, TimeOfDay?) {
        let pattern = #"^(.*?)[\s,]+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.|uhr)?$"#
        guard let groups = Self.match(pattern, in: text, caseInsensitive: true),
              var hour = groups[2].flatMap(Int.init), let minute = groups[3].flatMap(Int.init), minute < 60 else {
            if let groups = Self.match(#"^(.*?)[\s,]+(\d{1,2})\s*(am|pm)$"#, in: text, caseInsensitive: true),
               var hour = groups[2].flatMap(Int.init), let marker = groups[3]?.lowercased() {
                guard (1...12).contains(hour) else { return (nil, nil) }
                if marker == "pm", hour < 12 { hour += 12 }
                if marker == "am", hour == 12 { hour = 0 }
                return (groups[1], TimeOfDay(hour: hour, minute: 0, second: nil))
            }
            return (text, nil)
        }
        let second = groups[4].flatMap(Int.init)
        if let second, second >= 60 { return (nil, nil) }
        if let marker = groups[5]?.lowercased(), marker != "uhr" {
            guard (1...12).contains(hour) else { return (nil, nil) }
            let isPM = marker.hasPrefix("p")
            if isPM, hour < 12 { hour += 12 }
            if !isPM, hour == 12 { hour = 0 }
        }
        guard hour < 24 else { return (nil, nil) }
        return (groups[1], TimeOfDay(hour: hour, minute: minute, second: second))
    }

    /// The order of day, month and year in the locale's numeric short date.
    var componentOrder: [Character] {
        let format = DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: locale) ?? "M/d/y"
        var order: [Character] = []
        for character in format where "yMd".contains(character) && !order.contains(character) {
            order.append(character)
        }
        return order.count == 3 ? order : ["M", "d", "y"]
    }

    func parseNumericDate(_ text: String) -> DateComponents? {
        guard let groups = Self.match(#"^(\d{1,4})\s*([./-])\s*(\d{1,2})\s*\2\s*(\d{1,4})\.?$"#, in: text) else { return nil }
        let numbers = [groups[1], groups[3], groups[4]].compactMap { $0 }
        guard numbers.count == 3 else { return nil }
        var order = componentOrder
        // A four-digit first number is always a year (`2010/01/26`).
        if numbers[0].count == 4 { order = ["y", "M", "d"] }
        var components = DateComponents()
        for (letter, digits) in zip(order, numbers) {
            guard let value = Int(digits) else { return nil }
            switch letter {
            case "y": components.year = resolveYear(value, digits: digits.count)
            case "M": components.month = value
            default: components.day = value
            }
        }
        return components
    }

    func parseNamedDate(_ text: String) -> DateComponents? {
        let separators = CharacterSet(charactersIn: " ,.")
        let parts = text.components(separatedBy: separators).filter { !$0.isEmpty }
        guard (2...3).contains(parts.count) else { return nil }
        var month: Int?
        var numbers: [(Int, Int)] = []
        for part in parts {
            if let value = Int(part) {
                numbers.append((value, part.count))
            } else if month == nil, let found = monthNumber(for: part) {
                month = found
            } else {
                return nil
            }
        }
        guard let month, !numbers.isEmpty else { return nil }
        var components = DateComponents(month: month)
        if numbers.count == 2 {
            let (first, second) = (numbers[0], numbers[1])
            if first.1 == 4 || first.0 > 31 {
                components.year = resolveYear(first.0, digits: first.1)
                components.day = second.0
            } else {
                components.day = first.0
                components.year = resolveYear(second.0, digits: second.1)
            }
        } else {
            let only = numbers[0]
            guard only.1 == 4 else { return nil }
            components.year = only.0
            return components
        }
        return components
    }

    /// The month number for a full or abbreviated name in the locale's language or English.
    func monthNumber(for word: String) -> Int? {
        let normalized = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        var formatters: [DateFormatter] = []
        for identifier in [locale.identifier, "en_US_POSIX"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: identifier)
            formatters.append(formatter)
        }
        for formatter in formatters {
            let lists = [formatter.monthSymbols, formatter.shortMonthSymbols, formatter.standaloneMonthSymbols, formatter.shortStandaloneMonthSymbols]
            for list in lists.compactMap({ $0 }) {
                if let index = list.firstIndex(where: { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) == normalized }) {
                    return index + 1
                }
            }
        }
        return nil
    }

    /// Two-digit years use a 50-year window around the current year.
    func resolveYear(_ value: Int, digits: Int) -> Int {
        guard digits <= 2 else { return value }
        let current = calendar.component(.year, from: now)
        let century = current / 100 * 100
        let candidates = [century - 100 + value, century + value, century + 100 + value]
        return candidates.first { $0 >= current - 50 && $0 <= current + 49 } ?? century + value
    }

    // MARK: - Intervals

    func interval(for components: DateComponents, precision: Precision, timeZone: TimeZone) -> DateInterval? {
        var calendar = self.calendar
        calendar.timeZone = timeZone
        var components = components
        components.calendar = calendar
        components.timeZone = timeZone
        if components.month == nil { components.month = 1 }
        if components.day == nil { components.day = 1 }
        guard let month = components.month, (1...12).contains(month),
              let day = components.day, (1...31).contains(day),
              let start = calendar.date(from: components) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: start)
        guard check.year == components.year, check.month == month, check.day == day else { return nil }
        let unit: Calendar.Component
        switch precision {
        case .year: unit = .year
        case .month: unit = .month
        case .day: unit = .day
        case .minute: unit = .minute
        case .second: unit = .second
        }
        guard let end = calendar.date(byAdding: unit, value: 1, to: start) else { return nil }
        return DateInterval(start: start, end: end)
    }

    static func match(_ pattern: String, in text: String, caseInsensitive: Bool = false) -> [String?]? {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let result = expression.firstMatch(in: text, range: range) else { return nil }
        return (0..<result.numberOfRanges).map { index in
            Range(result.range(at: index), in: text).map { String(text[$0]) }
        }
    }
}
