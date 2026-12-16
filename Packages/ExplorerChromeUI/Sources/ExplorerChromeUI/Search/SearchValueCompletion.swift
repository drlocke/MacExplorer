import ExplorerCore
import Foundation

/// The value completion of the search field (SRCH-064): after a known filter keyword and its
/// colon (`datemodified:`, `kind:`, `size:`, `tags:`, `author:`, `type:` … in the UI language)
/// the field offers the keyword's values. Date keywords open the calendar popover
/// (``SearchDatePopover``); kinds, sizes, durations and the text properties list their values
/// in the drop-down, the text properties with the number of items in the scope.
nonisolated enum SearchValueCompletion {
    /// A keyword that waits for its value: the typed text ends with `<keyword>:`.
    struct Pending: Hashable {
        /// The property the keyword names (the first one for keyword unions such as `tags`).
        var key: PropertyKey
        /// The value type (it decides the popover or the list).
        var valueType: AQSKeywordTable.ValueType
        /// The text up to and including the colon; the chosen value is appended to it.
        var prefix: String

        /// Whether the calendar popover completes the keyword.
        var usesCalendar: Bool { valueType == .date }
    }

    /// The text properties whose values the drop-down lists (besides every list-valued one).
    static let listedTextProperties: Set<PropertyKey> = [.type, .extension, .album, .company]

    /// The keyword at the end of `text` that waits for its value, `nil` when the text does not
    /// end with a known keyword and its colon (a leading `-` or `(` of the term is allowed).
    static func pending(in text: String, language: AQSKeywordTable.Language = .current) -> Pending? {
        guard text.hasSuffix(":"), !text.hasSuffix("::") else { return nil }
        let start = text.lastIndex(where: \.isWhitespace).map { text.index(after: $0) } ?? text.startIndex
        var token = text[start...].dropLast()
        while let first = token.first, first == "-" || first == "(" { token = token.dropFirst() }
        guard !token.isEmpty, !token.contains(":"), !token.contains("\"") else { return nil }
        guard case .properties(let keys, let type)? = AQSKeywordTable.resolve(String(token), language: language), let key = keys.first else {
            return nil
        }
        let pending = Pending(key: key, valueType: type, prefix: text)
        return offersValues(pending) ? pending : nil
    }

    /// Whether the field has values for a keyword.
    static func offersValues(_ pending: Pending) -> Bool {
        switch pending.valueType {
        case .date, .kind, .size, .duration, .list, .enumeration, .bool: true
        case .string: listedTextProperties.contains(pending.key)
        case .number, .rating, .dimensions: false
        }
    }

    /// The text with a value appended to the keyword: quoted when it contains spaces or
    /// characters AQS reads as syntax.
    static func inserting(_ value: String, into pending: Pending) -> String {
        pending.prefix + quotedIfNeeded(value)
    }

    /// `"Plain Text"` for values with spaces, quotes (escaped), parentheses or colons.
    static func quotedIfNeeded(_ value: String) -> String {
        let special = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "()\":<>="))
        guard value.rangeOfCharacter(from: special) != nil else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    // MARK: Lists

    /// One value of the drop-down.
    struct Value: Hashable {
        /// The row title.
        var title: String
        /// The text inserted after the colon (already in AQS form, for example `=picture`).
        var insertion: String
        /// The number of items with the value, when known.
        var count: Int?
    }

    /// The most values listed for a text property.
    static let valueLimit = 12

    /// The fixed values of kinds, sizes, durations and Yes/No; `nil` for text properties, whose
    /// values come from the scope (``counted(_:key:)`` or the suggestion provider).
    static func fixedValues(for pending: Pending, language: AQSKeywordTable.Language, decimalUnits: Bool, items: [FileItem]) -> [Value]? {
        switch pending.valueType {
        case .kind:
            var counts: [AQSKeywordTable.Kind: Int] = [:]
            for item in items {
                for kind in KindMap.kinds(for: item) { counts[kind, default: 0] += 1 }
            }
            return AQSQueryEditor.kindChoices.map { kind in
                Value(title: kind.localizedTitle, insertion: "=" + kind.keywordValue(language: language), count: items.isEmpty ? nil : counts[kind] ?? 0)
            }
        case .size:
            var counts: [AQSKeywordTable.SizeBucket: Int] = [:]
            for item in items where !item.isFolderLike {
                if let size = item.size { counts[AQSKeywordTable.SizeBucket.bucket(for: size), default: 0] += 1 }
            }
            return AQSQueryEditor.sizeChoices.map { bucket in
                Value(title: bucket.localizedTitle(decimalUnits: decimalUnits), insertion: bucket.keywordValue(language: language),
                      count: items.isEmpty ? nil : counts[bucket] ?? 0)
            }
        case .duration:
            return AQSKeywordTable.DurationBucket.allCases.map { bucket in
                let values = language == .german ? bucket.germanValues : bucket.englishValues
                return Value(title: bucket.localizedTitle, insertion: values.first ?? bucket.rawValue, count: nil)
            }
        case .bool:
            return [
                Value(title: loc("search.ui.value.yes"), insertion: language == .german ? "ja" : "yes", count: nil),
                Value(title: loc("search.ui.value.no"), insertion: language == .german ? "nein" : "no", count: nil),
            ]
        default:
            return nil
        }
    }

    /// The values of a text property among `items` with their counts, most frequent first, then
    /// in natural order; at most ``valueLimit``.
    static func counted(_ items: [FileItem], key: PropertyKey) -> [SearchValueSuggestion] {
        var counts: [String: Int] = [:]
        var spelling: [String: String] = [:]
        func add(_ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let folded = trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            counts[folded, default: 0] += 1
            if spelling[folded] == nil { spelling[folded] = trimmed }
        }
        for item in items {
            if key == .tags {
                for tag in item.tags { add(tag.name) }
                continue
            }
            switch item.propertyValue(for: key) {
            case .string(let value): add(value)
            case .strings(let values): for value in Set(values) { add(value) }
            default: continue
            }
        }
        return counts.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return (spelling[lhs.key] ?? lhs.key).localizedStandardCompare(spelling[rhs.key] ?? rhs.key) == .orderedAscending
        }.prefix(valueLimit).map { SearchValueSuggestion(value: spelling[$0.key] ?? $0.key, count: $0.value) }
    }

    // MARK: Dates

    /// The period choices of the calendar popover, in Windows' Search Builder order.
    static let dateChoices: [DatePeriodResolver.Period] = [
        .today, .yesterday, .thisWeek, .lastWeek, .thisMonth, .lastMonth, .thisYear, .lastYear, .bucket(.earlierThisYear), .bucket(.longTimeAgo),
    ]

    /// The title of a period choice ("This week" / „Diese Woche“).
    static func title(of period: DatePeriodResolver.Period) -> String {
        switch period {
        case .today: loc("search.ui.date.today")
        case .yesterday: loc("search.ui.date.yesterday")
        case .thisWeek: loc("search.ui.date.thisWeek")
        case .lastWeek: loc("search.ui.date.lastWeek")
        case .thisMonth: loc("search.ui.date.thisMonth")
        case .lastMonth: loc("search.ui.date.lastMonth")
        case .thisYear: loc("search.ui.date.thisYear")
        case .lastYear: loc("search.ui.date.lastYear")
        case .bucket(.earlierThisYear): loc("search.ui.date.earlierThisYear")
        case .bucket(.longTimeAgo): loc("search.ui.date.longTimeAgo")
        default: DatePeriodResolver.keyword(for: period, language: .current) ?? ""
        }
    }

    /// The value text of a period in the query language (`last week` / `letzte woche`).
    static func value(of period: DatePeriodResolver.Period, language: AQSKeywordTable.Language) -> String {
        DatePeriodResolver.keyword(for: period, language: language) ?? "today"
    }

    /// A day or a day range in the locale's short date with a four-digit year (D-22): de_DE
    /// `01.09.2026..15.09.2026`, en_US `9/1/2026..9/15/2026`; one day without a range.
    static func dateText(from start: Date, to end: Date, locale: Locale, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = DateFormatterStyle.windowsDatePattern(locale: locale) // lint:allow the locale's own short-date pattern (D-22)
        let first = min(start, end)
        let last = max(start, end)
        guard !calendar.isDate(first, inSameDayAs: last) else { return formatter.string(from: first) }
        return formatter.string(from: first) + ".." + formatter.string(from: last)
    }
}
