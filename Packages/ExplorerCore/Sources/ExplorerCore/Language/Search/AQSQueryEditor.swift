import Foundation

/// Edits query text for the Refine menus (SRCH-075 … SRCH-078): sets or replaces one filter
/// term while keeping the rest of the user's text unchanged, reports the active choice for check
/// marks and inserts property keywords in the UI language.
///
/// The editor works on the lexed text (directional marks removed, NFC), so the user's
/// spacing and spelling survive.
public enum AQSQueryEditor {
    /// A filter the Refine menus set.
    public enum Filter: Hashable, Sendable {
        /// Refine ▸ Date modified.
        case dateModified
        /// Refine ▸ Kind.
        case kind
        /// Refine ▸ Size.
        case size
        /// Any other catalog property (Refine ▸ Other Properties).
        case property(PropertyKey)

        /// The property the filter restricts.
        public var key: PropertyKey {
            switch self {
            case .dateModified: .dateModified
            case .kind: .kind
            case .size: .size
            case .property(let key): key
            }
        }
    }

    /// The Refine ▸ Date Modified choices in menu order (SRCH-075).
    public static let dateModifiedChoices: [DatePeriodResolver.Period] = [
        .today, .yesterday, .thisWeek, .lastWeek, .thisMonth, .lastMonth, .thisYear, .lastYear,
    ]

    /// The Refine ▸ Kind choices in menu order (SRCH-076).
    public static let kindChoices: [AQSKeywordTable.Kind] = AQSKeywordTable.Kind.allCases

    /// The Refine ▸ Size choices in menu order (SRCH-077).
    public static let sizeChoices: [AQSKeywordTable.SizeBucket] = AQSKeywordTable.SizeBucket.allCases

    /// The menu title of a Date Modified choice ("This Week" / „Diese Woche“).
    public static func title(for period: DatePeriodResolver.Period) -> String {
        switch period {
        case .today: loc("search.date.today")
        case .yesterday: loc("search.date.yesterday")
        case .thisWeek: loc("search.date.thisWeek")
        case .lastWeek: loc("search.date.lastWeek")
        case .thisMonth: loc("search.date.thisMonth")
        case .lastMonth: loc("search.date.lastMonth")
        case .thisYear: loc("search.date.thisYear")
        case .lastYear: loc("search.date.lastYear")
        default: DatePeriodResolver.keyword(for: period, language: AQSKeywordTable.Language.current) ?? ""
        }
    }

    // MARK: - Setting filters

    /// Sets `datemodified:<period>` (`änderungsdatum:<period>` with German UI).
    public static func setDateModified(_ period: DatePeriodResolver.Period, in text: String, language: AQSKeywordTable.Language = .current) -> String {
        let value = DatePeriodResolver.keyword(for: period, language: language) ?? "today"
        return setFilter(.dateModified, term: term(for: .dateModified, operator: "", value: value, language: language), in: text, language: language)
    }

    /// Sets `kind:=<value>` (`art:=<wert>` with German UI).
    public static func setKind(_ kind: AQSKeywordTable.Kind, in text: String, language: AQSKeywordTable.Language = .current) -> String {
        setFilter(.kind, term: term(for: .kind, operator: "=", value: kind.keywordValue(language: language), language: language), in: text, language: language)
    }

    /// Sets `size:<bucket>` (`größe:<wert>` with German UI).
    public static func setSize(_ bucket: AQSKeywordTable.SizeBucket, in text: String, language: AQSKeywordTable.Language = .current) -> String {
        setFilter(.size, term: term(for: .size, operator: "", value: bucket.keywordValue(language: language), language: language), in: text, language: language)
    }

    /// Replaces the first top-level term of the filter's property by `term`, or appends `term`.
    public static func setFilter(_ filter: Filter, term: String, in text: String, language: AQSKeywordTable.Language = .current) -> String {
        let prepared = preparedText(text)
        if let existing = topLevelRestriction(for: filter, in: prepared, language: language) {
            var result = prepared
            result.replaceSubrange(existing.range, with: term)
            return result
        }
        return append(term, to: prepared)
    }

    /// Removes the first top-level term of the filter's property (and one adjacent space).
    public static func removeFilter(_ filter: Filter, in text: String, language: AQSKeywordTable.Language = .current) -> String {
        let prepared = preparedText(text)
        guard let existing = topLevelRestriction(for: filter, in: prepared, language: language) else { return prepared }
        var result = prepared
        var range = existing.range
        if range.upperBound < result.endIndex, result[range.upperBound] == " " {
            range = range.lowerBound..<result.index(after: range.upperBound)
        } else if range.lowerBound > result.startIndex, result[result.index(before: range.lowerBound)] == " " {
            range = result.index(before: range.lowerBound)..<range.upperBound
        }
        result.removeSubrange(range)
        return result
    }

    // MARK: - Active choices (check marks)

    /// The Date Modified choice the query currently uses, if any.
    public static func activeDateModified(in text: String, language: AQSKeywordTable.Language = .current) -> DatePeriodResolver.Period? {
        guard let existing = topLevelRestriction(for: .dateModified, in: preparedText(text), language: language) else { return nil }
        return DatePeriodResolver.period(forKeyword: valueText(of: existing, in: preparedText(text)), language: language)
    }

    /// The Kind choice the query currently uses, if any.
    public static func activeKind(in text: String, language: AQSKeywordTable.Language = .current) -> AQSKeywordTable.Kind? {
        guard let existing = topLevelRestriction(for: .kind, in: preparedText(text), language: language),
              case .restriction(let restriction) = existing.query, case .kind(let kind) = restriction.value else { return nil }
        return kind
    }

    /// The Size choice the query currently uses, if any.
    public static func activeSize(in text: String, language: AQSKeywordTable.Language = .current) -> AQSKeywordTable.SizeBucket? {
        let prepared = preparedText(text)
        guard let existing = topLevelRestriction(for: .size, in: prepared, language: language) else { return nil }
        return AQSKeywordTable.sizeBucket(forValue: valueText(of: existing, in: prepared), language: language)
    }

    // MARK: - Inserting keywords (SRCH-078)

    /// Inserts `<keyword>:` in the UI language at a UTF-16 caret offset and returns the new text
    /// and the caret offset after the colon (where the value popover opens).
    public static func insertKeyword(for key: PropertyKey, in text: String, atUTF16Offset offset: Int, language: AQSKeywordTable.Language = .current) -> (text: String, caretUTF16Offset: Int) {
        let keyword = (AQSKeywordTable.keyword(for: key, language: language) ?? key.rawValue.lowercased()) + ":"
        let utf16 = text.utf16
        let clamped = min(max(0, offset), utf16.count)
        let index = String.Index(utf16Offset: clamped, in: text)
        var insertion = keyword
        if index > text.startIndex, let previous = text[..<index].last, !previous.isWhitespace, previous != "(" {
            insertion = " " + insertion
        }
        var result = text
        result.insert(contentsOf: insertion, at: index)
        return (result, clamped + insertion.utf16.count)
    }

    // MARK: - Helpers

    /// The term text for a property in the UI language.
    static func term(for key: PropertyKey, operator op: String, value: String, language: AQSKeywordTable.Language) -> String {
        let keyword = AQSKeywordTable.keyword(for: key, language: language) ?? key.rawValue.lowercased()
        return keyword + ":" + op + value
    }

    static func preparedText(_ text: String) -> String {
        AQSLexer.removingDirectionalMarks(text).precomposedStringWithCanonicalMapping
    }

    static func append(_ term: String, to text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return term }
        return text.last?.isWhitespace == true ? text + term : text + " " + term
    }

    static func topLevelRestriction(for filter: Filter, in text: String, language: AQSKeywordTable.Language) -> AQSParser.TopLevelRestriction? {
        let parser = AQSParser(language: language)
        let result = parser.parseDetailed(text, normalizing: false)
        return result.topLevelRestrictions.first { restriction in
            if case .properties(let keys, _) = restriction.resolution { return keys.contains(filter.key) }
            return false
        }
    }

    /// The raw value text of a restriction (after the colon and the operators, quotes removed).
    static func valueText(of restriction: AQSParser.TopLevelRestriction, in text: String) -> String {
        let source = text[restriction.range]
        guard let colon = source.firstIndex(of: ":") else { return "" }
        var value = source[source.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        while let first = value.first, "=<>~$-≠≤≥!".contains(first) { value.removeFirst() }
        if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 { value = String(value.dropFirst().dropLast()) }
        return value
    }
}
