import Foundation

/// Parses Advanced Query Syntax into a ``SearchQuery`` (SRCH-035 … SRCH-048, SRCH-051 …
/// SRCH-055).
///
/// Grammar: `query ::= basic | ( query ) | query AND query | query query | query OR query |
/// NOT query`. Whitespace is AND; `AND`, `OR` and `NOT` are operators only in upper case (with
/// German UI also `UND`, `ODER`, `NICHT`); mixed AND/OR bind strictly left to right
/// (`apple AND pear OR plum` = `(apple AND pear) OR plum`).
///
/// The parser never fails: tokens that do not parse are searched as plain text (`(report`,
/// `kind:`, `foo:bar`, `size:abc`). Relative dates are resolved with the configured clock,
/// calendar and locale; German keywords and values are accepted when ``language`` is German.
public struct AQSParser: Sendable {
    /// The keyword language besides English (German keywords and values when `.german`).
    public var language: AQSKeywordTable.Language
    /// The locale of dates and numbers typed in the query.
    public var locale: Locale
    /// The calendar of relative dates (first weekday, time zone).
    public var calendar: Calendar
    /// The reference time of relative dates.
    public var now: Date

    /// A parser for the current UI language, locale and calendar at the current time.
    public init(
        language: AQSKeywordTable.Language = .current,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent,
        now: Date = Date()
    ) {
        self.language = language
        self.locale = locale
        self.calendar = calendar
        self.now = now
    }

    /// A top-level (not negated, not grouped) property restriction and its source range, used by
    /// ``AQSQueryEditor`` to replace a filter in place.
    public struct TopLevelRestriction: Hashable, Sendable {
        /// The resolved property keyword.
        public var resolution: AQSKeywordTable.Resolution
        /// The range of `keyword:value` in the parsed text.
        public var range: Range<String.Index>
        /// The parsed restriction (`.all` for `kind:everything`).
        public var query: SearchQuery
    }

    /// The result of ``parseDetailed(_:normalizing:)``.
    public struct ParseResult: Sendable {
        /// The parsed query.
        public var query: SearchQuery
        /// The text the ranges refer to (normalized when requested).
        public var text: String
        /// The restrictions at the top level of the query, in text order.
        public var topLevelRestrictions: [TopLevelRestriction]
    }

    /// Parses query text (normalized first: directional marks removed, NFC, whitespace
    /// collapsed). An empty query matches everything.
    public func parse(_ text: String) -> SearchQuery {
        parseDetailed(text).query
    }

    /// Parses query text and reports the top-level restrictions with their ranges.
    ///
    /// - Parameter normalizing: `false` keeps the text as given (except directional marks,
    ///   which are always ignored), so the ranges refer to the caller's text.
    public func parseDetailed(_ text: String, normalizing: Bool = true) -> ParseResult {
        let prepared = normalizing ? AQSLexer.normalize(text) : AQSLexer.removingDirectionalMarks(text).precomposedStringWithCanonicalMapping
        let tokens = AQSLexer(language: language).tokens(in: prepared)
        var state = State(parser: self, text: prepared, tokens: tokens)
        let query = state.parseSequence(depth: 0, context: nil) ?? .all
        return ParseResult(query: query, text: prepared, topLevelRestrictions: state.topLevel.filter { !$0.negated }.map(\.restriction))
    }

    // MARK: - Parser state

    struct PropertyContext {
        var resolution: AQSKeywordTable.Resolution
        var operators: [AQSLexer.Operator]
    }

    struct RecordedRestriction {
        var restriction: TopLevelRestriction
        var negated: Bool
    }

    struct State {
        let parser: AQSParser
        let text: String
        let tokens: [AQSLexer.Token]
        var index = 0
        var matchingParen: [Int: Int] = [:]
        var lastContext: PropertyContext?
        var topLevel: [RecordedRestriction] = []

        init(parser: AQSParser, text: String, tokens: [AQSLexer.Token]) {
            self.parser = parser
            self.text = text
            self.tokens = tokens
            var stack: [Int] = []
            for (position, token) in tokens.enumerated() {
                switch token.kind {
                case .leftParen: stack.append(position)
                case .rightParen:
                    if let open = stack.popLast() { matchingParen[open] = position }
                default: break
                }
            }
        }

        var current: AQSLexer.Token? { index < tokens.count ? tokens[index] : nil }

        func raw(_ token: AQSLexer.Token) -> String { String(text[token.range]) }

        func token(at position: Int) -> AQSLexer.Token? { position < tokens.count ? tokens[position] : nil }

        // MARK: Sequences

        mutating func parseSequence(depth: Int, context: PropertyContext?) -> SearchQuery? {
            var result: SearchQuery?
            var pending: (AQSKeywordTable.BooleanOperator, AQSLexer.Token)?
            while let token = current {
                if case .rightParen = token.kind {
                    if depth > 0 { break }
                    index += 1
                    result = combine(.and, result, .term(SearchQuery.Term(raw(token))))
                    continue
                }
                if token.kind == .and || token.kind == .or {
                    let op: AQSKeywordTable.BooleanOperator = token.kind == .and ? .and : .or
                    if result == nil || pending != nil {
                        index += 1
                        result = combine(pending?.0 ?? .and, result, .term(SearchQuery.Term(raw(token))))
                        pending = nil
                        continue
                    }
                    pending = (op, token)
                    index += 1
                    continue
                }
                let before = index
                guard let operand = parseUnary(depth: depth, context: context) else {
                    if index == before { index += 1 }
                    continue
                }
                result = combine(pending?.0 ?? .and, result, operand)
                pending = nil
            }
            if let pending {
                result = combine(.and, result, .term(SearchQuery.Term(raw(pending.1))))
            }
            return result
        }

        func combine(_ op: AQSKeywordTable.BooleanOperator, _ lhs: SearchQuery?, _ rhs: SearchQuery) -> SearchQuery {
            guard let lhs else { return rhs }
            switch op {
            case .or:
                return .or(Self.operands(of: lhs, or: true) + Self.operands(of: rhs, or: true))
            case .and, .not:
                return .and(Self.operands(of: lhs, or: false) + Self.operands(of: rhs, or: false))
            }
        }

        static func operands(of query: SearchQuery, or: Bool) -> [SearchQuery] {
            switch (query, or) {
            case (.or(let operands), true): operands
            case (.and(let operands), false): operands
            default: [query]
            }
        }

        // MARK: Unary

        mutating func parseUnary(depth: Int, context: PropertyContext?) -> SearchQuery? {
            guard let token = current else { return nil }
            switch token.kind {
            case .not, .negation:
                index += 1
                let recorded = topLevel.count
                let operand = token.kind == .not ? parseUnary(depth: depth, context: context) : parsePrimary(depth: depth, context: context)
                for position in recorded..<topLevel.count { topLevel[position].negated = true }
                guard let operand else { return .term(SearchQuery.Term(raw(token))) }
                return .not(operand)
            default:
                return parsePrimary(depth: depth, context: context)
            }
        }

        // MARK: Primary

        mutating func parsePrimary(depth: Int, context: PropertyContext?) -> SearchQuery? {
            guard let token = current else { return nil }
            switch token.kind {
            case .leftParen:
                guard let close = matchingParen[index] else {
                    // Unbalanced "(": searched as text, joined with an adjacent word.
                    index += 1
                    if let next = current, !next.precededBySpace, case .word(let word) = next.kind {
                        index += 1
                        return .term(SearchQuery.Term("(" + word))
                    }
                    return .term(SearchQuery.Term("("))
                }
                index += 1
                let inner = parseSequence(depth: depth + 1, context: context)
                index = close + 1
                return inner
            case .rightParen:
                index += 1
                return nil
            case .word(let word):
                index += 1
                if let context { return restriction(context: context, valueTokens: [token], fallback: word) }
                return .term(SearchQuery.Term(word))
            case .phrase(let phrase):
                index += 1
                if let context { return restriction(context: context, valueTokens: [token], fallback: phrase) }
                return .term(SearchQuery.Term(phrase, isPhrase: true))
            case .empty:
                index += 1
                if let context { return restriction(context: context, valueTokens: [token], fallback: "[]") }
                return .term(SearchQuery.Term("[]"))
            case .comparison(let op):
                return parseStandaloneComparison(op, token: token, depth: depth, context: context)
            case .property(let name):
                return parseRestriction(name: name, token: token, depth: depth)
            case .and, .or, .not, .negation:
                index += 1
                return .term(SearchQuery.Term(raw(token)))
            }
        }

        /// `<1990` after `year:>1980`: the comparison applies to the last property of the
        /// sequence (or of the enclosing group); otherwise it is text.
        mutating func parseStandaloneComparison(_ op: AQSLexer.Operator, token: AQSLexer.Token, depth: Int, context: PropertyContext?) -> SearchQuery? {
            index += 1
            let inherited = context ?? lastContext
            if let inherited, let valueToken = current, !valueToken.precededBySpace {
                switch valueToken.kind {
                case .word, .phrase:
                    index += 1
                    let merged = PropertyContext(resolution: inherited.resolution, operators: [op])
                    return restriction(context: merged, valueTokens: [valueToken], fallback: raw(token) + raw(valueToken), extendable: true)
                default:
                    break
                }
            }
            if let next = current, !next.precededBySpace, case .word(let word) = next.kind {
                index += 1
                return .term(SearchQuery.Term(raw(token) + word))
            }
            return .term(SearchQuery.Term(raw(token)))
        }

        // MARK: Restrictions

        mutating func parseRestriction(name: String, token propertyToken: AQSLexer.Token, depth: Int) -> SearchQuery? {
            index += 1
            var operators: [AQSLexer.Operator] = []
            var lastToken = propertyToken
            while let next = current, next.isAttachedToProperty, case .comparison(let op) = next.kind {
                operators.append(op)
                lastToken = next
                index += 1
            }
            let valueToken = current.flatMap { $0.isAttachedToProperty ? $0 : nil }
            let resolution = AQSKeywordTable.resolve(name, language: parser.language)

            guard let valueToken else {
                // `kind:` or `size:>` without a value: text.
                return .term(SearchQuery.Term(String(text[propertyToken.range.lowerBound..<lastToken.range.upperBound])))
            }
            guard let resolution else {
                // Unknown keyword: `foo:bar` is searched as the text "foo:bar" (SRCH-041).
                switch valueToken.kind {
                case .leftParen:
                    return .term(SearchQuery.Term(String(text[propertyToken.range.lowerBound..<lastToken.range.upperBound])))
                case .phrase(let phrase):
                    index += 1
                    return .term(SearchQuery.Term(String(text[propertyToken.range.lowerBound..<lastToken.range.upperBound]) + phrase))
                default:
                    index += 1
                    return .term(SearchQuery.Term(String(text[propertyToken.range.lowerBound..<valueToken.range.upperBound])))
                }
            }
            let context = PropertyContext(resolution: resolution, operators: operators)
            lastContext = context

            if case .leftParen = valueToken.kind {
                guard let close = matchingParen[index] else {
                    return .term(SearchQuery.Term(String(text[propertyToken.range.lowerBound..<lastToken.range.upperBound])))
                }
                index += 1
                let inner = parseSequence(depth: depth + 1, context: PropertyContext(resolution: resolution, operators: operators.filter { $0 != .negate }))
                index = close + 1
                lastContext = context
                guard let inner else { return nil }
                let group: SearchQuery = operators.contains(.negate) ? .not(inner) : inner
                if depth == 0, let end = token(at: close)?.range.upperBound {
                    topLevel.append(RecordedRestriction(
                        restriction: TopLevelRestriction(resolution: resolution, range: propertyToken.range.lowerBound..<end, query: group),
                        negated: false
                    ))
                }
                return group
            }
            index += 1
            let startIndex = index
            let result = restriction(context: context, valueTokens: [valueToken], fallback: String(text[propertyToken.range.lowerBound..<valueToken.range.upperBound]), extendable: true)
            if depth == 0 {
                let lastConsumed = tokens[max(startIndex - 1, index - 1)]
                topLevel.append(RecordedRestriction(
                    restriction: TopLevelRestriction(resolution: resolution, range: propertyToken.range.lowerBound..<lastConsumed.range.upperBound, query: result),
                    negated: false
                ))
            }
            return result
        }

        /// Builds a restriction from value tokens. With `extendable`, following words are
        /// consumed while they form a longer valid value (`this week`, `4 stars`,
        /// `10/15/2002 19:00`, `sehr klein`).
        mutating func restriction(context: PropertyContext, valueTokens: [AQSLexer.Token], fallback: String, extendable: Bool = true) -> SearchQuery {
            guard let first = valueTokens.first else { return .term(SearchQuery.Term(fallback)) }
            let valueType = Self.valueType(of: context.resolution)
            let isPhrase: Bool
            let firstText: String
            switch first.kind {
            case .phrase(let phrase):
                isPhrase = true
                firstText = phrase
            case .word(let word):
                isPhrase = false
                firstText = word
            case .empty:
                return build(context: context, value: .empty, isPhrase: false) ?? .term(SearchQuery.Term(fallback))
            default:
                return .term(SearchQuery.Term(fallback))
            }

            if extendable, !isPhrase, Self.acceptsMultipleWords(valueType, resolution: context.resolution) {
                var extra: [String] = []
                var position = index
                while extra.count < 4, let next = token(at: position), next.precededBySpace, case .word(let word) = next.kind {
                    extra.append(word)
                    position += 1
                }
                for count in stride(from: extra.count, through: 1, by: -1) {
                    let candidate = ([firstText] + extra.prefix(count)).joined(separator: " ")
                    if let value = parser.parseValue(candidate, isPhrase: false, type: valueType, resolution: context.resolution),
                       let query = build(context: context, value: value, isPhrase: false) {
                        index += count
                        return query
                    }
                }
            }
            guard let value = parser.parseValue(firstText, isPhrase: isPhrase, type: valueType, resolution: context.resolution),
                  let query = build(context: context, value: value, isPhrase: isPhrase) else {
                return .term(SearchQuery.Term(fallback))
            }
            return query
        }

        static func valueType(of resolution: AQSKeywordTable.Resolution) -> AQSKeywordTable.ValueType {
            switch resolution {
            case .properties(_, let type): type
            case .content, .store, .unavailable: .string
            case .spotlightAttribute: .string
            }
        }

        static func acceptsMultipleWords(_ type: AQSKeywordTable.ValueType, resolution: AQSKeywordTable.Resolution) -> Bool {
            switch type {
            case .date, .duration, .rating, .kind, .size, .enumeration, .bool: true
            case .string, .list, .number, .dimensions: false
            }
        }

        /// Applies the operators to a parsed value.
        func build(context: PropertyContext, value: ParsedValue, isPhrase: Bool) -> SearchQuery? {
            let negated = context.operators.contains(.negate)
            let explicit = context.operators.last { $0 != .negate }
            let base: SearchQuery
            switch value {
            case .everything:
                base = .all
            case .value(let value):
                guard let restriction = makeRestriction(context.resolution, explicit: explicit, value: value, isPhrase: isPhrase) else { return nil }
                base = .restriction(restriction)
            case .empty:
                let comparison: SearchQuery.Operator = explicit == .notEqual ? .notEqual : .equal
                base = .restriction(SearchQuery.Restriction(property: Self.property(context.resolution), comparison: comparison, value: .empty))
            }
            return negated ? .not(base) : base
        }

        static func property(_ resolution: AQSKeywordTable.Resolution) -> SearchQuery.Property {
            switch resolution {
            case .properties(let keys, let type): .properties(keys, type)
            case .content: .content
            case .store: .store
            case .spotlightAttribute(let name): .spotlightAttribute(name)
            case .unavailable(let name): .unavailable(name)
            }
        }

        func makeRestriction(_ resolution: AQSKeywordTable.Resolution, explicit: AQSLexer.Operator?, value: SearchQuery.Value, isPhrase: Bool) -> SearchQuery.Restriction? {
            let property = Self.property(resolution)
            let comparison: SearchQuery.Operator
            if let explicit {
                guard let mapped = Self.map(explicit) else { return nil }
                comparison = mapped
            } else {
                comparison = Self.defaultOperator(for: value, resolution: resolution, isPhrase: isPhrase)
            }
            return SearchQuery.Restriction(property: property, comparison: comparison, value: value)
        }

        static func map(_ op: AQSLexer.Operator) -> SearchQuery.Operator? {
            switch op {
            case .equal: .equal
            case .notEqual: .notEqual
            case .less: .less
            case .lessOrEqual: .lessOrEqual
            case .greater: .greater
            case .greaterOrEqual: .greaterOrEqual
            case .startsWith: .startsWith
            case .endsWith: .endsWith
            case .contains: .contains
            case .notContains: .notContains
            case .wildcard: .wildcard
            case .wordEqual: .wordEqual
            case .wordStartsWith: .wordStartsWith
            case .negate: nil
            }
        }

        /// The default operator (Appendix C §C.5.2): word starts with for text, a DOS pattern
        /// for text with `*`/`?`, equality or interval match for everything else.
        static func defaultOperator(for value: SearchQuery.Value, resolution: AQSKeywordTable.Resolution, isPhrase: Bool) -> SearchQuery.Operator {
            switch value {
            case .text(let text, _):
                if !isPhrase, text.contains("*") || text.contains("?") { return .wildcard }
                if case .content = resolution { return .contains }
                // A phrase restricted to a name or path matches as a substring (SRCH-037, SRCH-049).
                if isPhrase, case .properties(let keys, _) = resolution, !Set(keys).isDisjoint(with: AQSParser.nameLikeKeys) {
                    return .contains
                }
                return .wordStartsWith
            default:
                return .equal
            }
        }
    }

    /// Properties whose phrases match as substrings.
    static let nameLikeKeys: Set<PropertyKey> = [.name, .fileName, .folderName, .folderPath, .folder, .path]

    // MARK: - Values

    /// A parsed value before operators are applied.
    enum ParsedValue {
        case value(SearchQuery.Value)
        case empty
        /// `kind:everything`.
        case everything
    }

    func parseValue(_ text: String, isPhrase: Bool, type: AQSKeywordTable.ValueType, resolution: AQSKeywordTable.Resolution) -> ParsedValue? {
        if !isPhrase, text == "[]" { return .empty }
        switch resolution {
        case .content, .unavailable:
            return .value(.text(text, isPhrase: isPhrase))
        case .store:
            return AQSKeywordTable.store(forValue: text).map { .value(.store($0)) }
        case .spotlightAttribute:
            if !isPhrase, let range = parseRange(text, parse: numberRange) { return .value(.number(range)) }
            return .value(.text(text, isPhrase: isPhrase))
        case .properties(let keys, _):
            return parseTypedValue(text, isPhrase: isPhrase, type: type, keys: keys)
        }
    }

    func parseTypedValue(_ text: String, isPhrase: Bool, type: AQSKeywordTable.ValueType, keys: [PropertyKey]) -> ParsedValue? {
        switch type {
        case .string, .list:
            return .value(.text(text, isPhrase: isPhrase))
        case .number:
            return parseRange(text, parse: numberRange).map { .value(.number($0)) }
        case .size:
            return parseRange(text, parse: sizeRange).map { .value(.number($0)) }
        case .duration:
            return parseRange(text, parse: durationRange).map { .value(.number($0)) }
        case .rating:
            if AQSKeywordTable.isUnratedWord(text, language: language) { return .value(.unrated) }
            return parseRange(text, parse: ratingRange).map { .value(.number($0)) }
        case .date:
            return parseDateRange(text).map { .value(.date($0)) }
        case .bool:
            return AQSKeywordTable.boolValue(text, language: language).map { .value(.bool($0)) }
        case .dimensions:
            return Self.dimensions(text).map { .value(.dimensions(width: $0.0, height: $0.1)) }
        case .kind:
            if AQSKeywordTable.isEverythingKind(text, language: language) { return .everything }
            return AQSKeywordTable.kind(forValue: text, language: language).map { .value(.kind($0)) }
        case .enumeration:
            if keys.contains(.orientation) {
                return AQSKeywordTable.orientation(forValue: text, language: language).map { .value(.orientation($0)) }
            }
            if keys.contains(.flashMode), let flag = AQSKeywordTable.boolValue(text, language: language) {
                return .value(.bool(flag))
            }
            return .value(.text(text, isPhrase: isPhrase))
        }
    }

    /// Splits `a..b` and combines the bounds; single values are returned as they parse.
    func parseRange(_ text: String, parse: (String) -> SearchQuery.NumericRange?) -> SearchQuery.NumericRange? {
        if let separator = text.range(of: ".."), separator.lowerBound > text.startIndex, separator.upperBound < text.endIndex {
            let lowerText = String(text[..<separator.lowerBound]).trimmingCharacters(in: .whitespaces)
            let upperText = String(text[separator.upperBound...]).trimmingCharacters(in: .whitespaces)
            guard let lower = parse(lowerText), let upper = parse(upperText), lower.lower <= upper.upper else { return nil }
            return SearchQuery.NumericRange(lower: lower.lower, upper: upper.upper, upperIsInclusive: upper.upperIsInclusive)
        }
        return parse(text)
    }

    func parseDateRange(_ text: String) -> SearchQuery.DateRange? {
        if let separator = text.range(of: ".."), separator.lowerBound > text.startIndex, separator.upperBound < text.endIndex {
            let lowerText = String(text[..<separator.lowerBound]).trimmingCharacters(in: .whitespaces)
            let upperText = String(text[separator.upperBound...]).trimmingCharacters(in: .whitespaces)
            guard let lower = singleDate(lowerText), let upper = singleDate(upperText), lower.start <= upper.end else { return nil }
            return SearchQuery.DateRange(start: lower.start, end: upper.end)
        }
        return singleDate(text)
    }

    func singleDate(_ text: String) -> SearchQuery.DateRange? {
        if let period = DatePeriodResolver.period(forKeyword: text, language: language) {
            return SearchQuery.DateRange(DatePeriodResolver(now: now, calendar: calendar).interval(for: period))
        }
        return AQSDateParser(locale: locale, calendar: calendar, now: now).parse(text).map { SearchQuery.DateRange($0) }
    }

    // MARK: Numbers

    /// A number with `.` or `,` as decimal separator.
    func number(_ text: String, commaIsDecimal: Bool = true) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "," || $0 == "-" || $0 == "+") }) else { return nil }
        var normalized = trimmed
        if trimmed.contains(",") {
            guard commaIsDecimal, !trimmed.contains(".") else { return nil }
            normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        }
        guard let value = Double(normalized), value.isFinite else { return nil }
        return value
    }

    func numberRange(_ text: String) -> SearchQuery.NumericRange? {
        number(text).map { SearchQuery.NumericRange(exactly: $0) }
    }

    /// Sizes: bucket words, bytes, or a number with B/KB/MB/GB/TB (always binary). `,` is a
    /// decimal separator only when the locale's decimal separator is `,` (SRCH-052).
    func sizeRange(_ text: String) -> SearchQuery.NumericRange? {
        if let bucket = AQSKeywordTable.sizeBucket(forValue: text, language: language) {
            let range = bucket.byteRange
            return SearchQuery.NumericRange(lower: Double(range.lower), upper: range.upper.map(Double.init) ?? .infinity)
        }
        let lower = text.lowercased().trimmingCharacters(in: .whitespaces)
        let units: [(String, Double)] = [("tb", 1_099_511_627_776), ("gb", 1_073_741_824), ("mb", 1_048_576), ("kb", 1_024), ("b", 1)]
        var multiplier = 1.0
        var digits = lower
        for (suffix, factor) in units where lower.hasSuffix(suffix) {
            multiplier = factor
            digits = String(lower.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        let commaIsDecimal = (locale.decimalSeparator ?? ".") == ","
        guard let value = number(digits, commaIsDecimal: commaIsDecimal), value >= 0 else { return nil }
        let bytes = (value * multiplier).rounded()
        return SearchQuery.NumericRange(exactly: bytes)
    }

    /// Durations: bucket words, `hh:mm:ss`, `mm:ss` or seconds.
    func durationRange(_ text: String) -> SearchQuery.NumericRange? {
        if let bucket = AQSKeywordTable.durationBucket(forValue: text, language: language) {
            let range = bucket.secondsRange
            return SearchQuery.NumericRange(lower: range.lower, upper: range.upper ?? .infinity, upperIsInclusive: range.upper == nil)
        }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2 || parts.count == 3 {
            let numbers = parts.map { Int($0) }
            guard numbers.allSatisfy({ $0 != nil }) else { return nil }
            let values = numbers.compactMap { $0 }
            guard values.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
            let seconds = values.reduce(0) { $0 * 60 + $1 }
            return SearchQuery.NumericRange(exactly: Double(seconds))
        }
        return number(text).map { SearchQuery.NumericRange(exactly: $0) }
    }

    /// Ratings: 0–5, `N stars`/`N sterne`, and Windows 1–99 values (Appendix C §C.3.4).
    func ratingRange(_ text: String) -> SearchQuery.NumericRange? {
        var words = text.split(separator: " ").map(String.init)
        var hasStarWord = false
        if words.count == 2, AQSKeywordTable.isStarWord(words[1], language: language) {
            words.removeLast()
            hasStarWord = true
        }
        guard words.count == 1, let value = Int(words[0]), value >= 0 else { return nil }
        if hasStarWord, value > 5 { return nil }
        let stars: Int
        switch value {
        case 0...5: stars = value
        case 6...12: stars = 1
        case 13...37: stars = 2
        case 38...62: stars = 3
        case 63...87: stars = 4
        case 88...99: stars = 5
        default: return nil
        }
        return SearchQuery.NumericRange(exactly: Double(stars))
    }

    /// `1920x1080`, `8X10`.
    static func dimensions(_ text: String) -> (Int, Int)? {
        let parts = text.lowercased().replacingOccurrences(of: "×", with: "x").split(separator: "x").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let width = Int(parts[0]), let height = Int(parts[1]) else { return nil }
        return (width, height)
    }
}
