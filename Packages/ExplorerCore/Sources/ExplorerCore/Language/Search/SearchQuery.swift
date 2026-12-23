import Foundation

/// The abstract syntax tree of an Advanced Query Syntax query (SRCH-040).
///
/// ``AQSParser`` produces it; two back ends consume it: ExplorerSearch's `SpotlightQueryCompiler`
/// and the in-memory ``AQSEvaluator``, so the Spotlight and crawler paths return the same items.
/// Relative dates are resolved to absolute intervals at parse time (SRCH-054), so the AST is a
/// plain value.
public indirect enum SearchQuery: Hashable, Sendable {
    /// Matches every item (the empty query, `kind:everything`).
    case all
    /// Matches no item.
    case nothing
    /// All operands must match (implicit AND, `AND`, value groups like `tags:(red blue)`).
    case and([SearchQuery])
    /// At least one operand must match.
    case or([SearchQuery])
    /// The operand must not match (`NOT x`, `-x`, `prop:-value`).
    case not(SearchQuery)
    /// A bare term: matched against names, text properties and, where searched, contents
    /// (SRCH-034).
    case term(Term)
    /// A property restriction `property:value` (SRCH-041).
    case restriction(Restriction)

    /// A bare search term.
    public struct Term: Hashable, Sendable {
        /// The text as typed (a `:` in it is read as `/` for names, NAV-G006).
        public var text: String
        /// Written as `"…"`: keywords, operators and wildcards inside are literal.
        public var isPhrase: Bool

        /// A term.
        public init(_ text: String, isPhrase: Bool = false) {
            self.text = text
            self.isPhrase = isPhrase
        }

        /// A DOS wildcard term (`*.pdf`, `report??.docx`) matched against the whole name.
        public var hasWildcards: Bool { !isPhrase && (text.contains("*") || text.contains("?")) }

        /// The longest run without wildcards (`report??.docx` → `report`): the Spotlight
        /// candidate filter of a wildcard term, whose candidates are post-filtered with the
        /// evaluator (SRCH-036).
        public var longestLiteralSegment: String {
            guard hasWildcards else { return text }
            var best = Substring()
            for segment in text.split(whereSeparator: { $0 == "*" || $0 == "?" }) where segment.count > best.count {
                best = segment
            }
            return String(best)
        }
    }

    /// The target of a restriction.
    public enum Property: Hashable, Sendable {
        /// Catalog properties; several keys mean the union of their values.
        case properties([PropertyKey], AQSKeywordTable.ValueType)
        /// File contents (`content:`).
        case content
        /// `store:`.
        case store
        /// A raw Spotlight attribute (`kMDItemPixelWidth`).
        case spotlightAttribute(String)
        /// A property without macOS source; positive restrictions match nothing.
        case unavailable(String)

        /// The catalog keys, if the property is a catalog property.
        public var keys: [PropertyKey] {
            if case .properties(let keys, _) = self { return keys }
            return []
        }
    }

    /// The comparison of a restriction. The default operator of `prop:value` is resolved by the
    /// parser: word-starts-with for strings and lists, equality or interval match otherwise
    /// (Appendix C §C.5.2).
    public enum Operator: String, Hashable, Codable, Sendable {
        /// `=`: equal.
        case equal = "="
        /// `<>`: not equal.
        case notEqual = "<>"
        /// `<`: less than.
        case less = "<"
        /// `<=`: less than or equal.
        case lessOrEqual = "<="
        /// `>`: greater than.
        case greater = ">"
        /// `>=`: greater than or equal.
        case greaterOrEqual = ">="
        /// `~<`
        case startsWith = "~<"
        /// `~>`
        case endsWith = "~>"
        /// `~=` / `~~`
        case contains = "~="
        /// `~!`
        case notContains = "~!"
        /// `~` and values with `*`/`?`: DOS wildcard pattern over the whole value.
        case wildcard = "~"
        /// `$=` / `$$`: the words in sequence equal the value.
        case wordEqual = "$="
        /// `$<` (string default): a word starts with the value.
        case wordStartsWith = "$<"
    }

    /// A numeric interval: `[lower, upper]` or `[lower, upper)`. Exact values have
    /// `lower == upper`; `upper` may be `.infinity`.
    public struct NumericRange: Hashable, Sendable {
        /// The lower bound (inclusive).
        public var lower: Double
        /// The upper bound; `.infinity` for open ranges.
        public var upper: Double
        /// Whether `upper` itself is in the range.
        public var upperIsInclusive: Bool

        /// A range; the upper bound is inclusive by default.
        public init(lower: Double, upper: Double, upperIsInclusive: Bool = true) {
            self.lower = lower
            self.upper = upper
            self.upperIsInclusive = upperIsInclusive
        }

        /// A single value.
        public init(exactly value: Double) {
            self.init(lower: value, upper: value, upperIsInclusive: true)
        }

        /// Whether `value` lies in the range.
        public func contains(_ value: Double) -> Bool {
            value >= lower && (upperIsInclusive ? value <= upper : value < upper)
        }
    }

    /// A half-open date interval `[start, end)` (a day, a minute, a relative period …).
    public struct DateRange: Hashable, Sendable {
        /// The first moment in the range.
        public var start: Date
        /// The first moment after the range (never before `start`).
        public var end: Date

        /// A range; an `end` before `start` yields an empty range at `start`.
        public init(start: Date, end: Date) {
            self.start = start
            self.end = max(start, end)
        }

        /// The range of a date interval.
        public init(_ interval: DateInterval) {
            self.init(start: interval.start, end: interval.end)
        }

        /// Whether `date` lies in `[start, end)`.
        public func contains(_ date: Date) -> Bool { date >= start && date < end }
    }

    /// The value of a restriction.
    public enum Value: Hashable, Sendable {
        /// Text or a phrase (string and list properties, contents, enumerations).
        case text(String, isPhrase: Bool)
        /// Numbers, sizes (bytes), durations (seconds) and ratings (0–5).
        case number(NumericRange)
        /// Dates and relative periods.
        case date(DateRange)
        /// Boolean properties (`is:`/`isflagged:true`).
        case bool(Bool)
        /// Pixel dimensions (`dimensions:1920x1080`).
        case dimensions(width: Int, height: Int)
        /// A kind value (`kind:picture`).
        case kind(AQSKeywordTable.Kind)
        /// An image orientation (`orientation:landscape`).
        case orientation(AQSKeywordTable.Orientation)
        /// A store value (`store:local`).
        case store(AQSKeywordTable.Store)
        /// `rating:unrated` (0 or missing).
        case unrated
        /// `[]`: no value (SRCH-044).
        case empty
    }

    /// A property restriction.
    public struct Restriction: Hashable, Sendable {
        /// The restricted property.
        public var property: Property
        /// The comparison operator.
        public var comparison: Operator
        /// The compared value.
        public var value: Value

        /// A restriction.
        public init(property: Property, comparison: Operator, value: Value) {
            self.property = property
            self.comparison = comparison
            self.value = value
        }
    }

    // MARK: - Helpers

    /// The operands of a top-level conjunction (`[self]` for anything else, `[]` for `.all`).
    public var conjuncts: [SearchQuery] {
        switch self {
        case .and(let operands): operands
        case .all: []
        default: [self]
        }
    }

    /// Whether this query is `previous AND additional terms` (SRCH-107): the results of
    /// `previous` can be filtered in memory before the query re-runs.
    public func isConjunctiveExtension(of previous: SearchQuery) -> Bool {
        var remaining = conjuncts
        let old = previous.conjuncts
        guard remaining.count > old.count else { return false }
        for operand in old {
            guard let index = remaining.firstIndex(of: operand) else { return false }
            remaining.remove(at: index)
        }
        return true
    }

    /// The query for an item whose contents cannot be read, because it is only in the cloud
    /// (RULE-014): it matches only what matches whatever the contents are. So neither "contains"
    /// nor "does not contain" is true for such an item. `termsMatchContents`: bare terms are also
    /// searched in contents.
    public func withoutContents(termsMatchContents: Bool = false, isNegated: Bool = false) -> SearchQuery {
        switch self {
        case .all, .nothing: return self
        case .and(let operands): return .and(operands.map { $0.withoutContents(termsMatchContents: termsMatchContents, isNegated: isNegated) })
        case .or(let operands): return .or(operands.map { $0.withoutContents(termsMatchContents: termsMatchContents, isNegated: isNegated) })
        case .not(let operand): return .not(operand.withoutContents(termsMatchContents: termsMatchContents, isNegated: !isNegated))
        case .term: return termsMatchContents && isNegated ? .all : self
        case .restriction(let restriction): return restriction.property == .content ? (isNegated ? .all : .nothing) : self
        }
    }

    /// Whether the query restricts contents (a `content:` restriction anywhere).
    public var restrictsContents: Bool {
        switch self {
        case .and(let operands), .or(let operands): operands.contains(where: \.restrictsContents)
        case .not(let operand): operand.restrictsContents
        case .restriction(let restriction): restriction.property == .content
        case .all, .nothing, .term: false
        }
    }

    /// The bare terms that are not negated (for hit highlighting, SRCH-024).
    public var positiveTerms: [Term] {
        switch self {
        case .and(let operands), .or(let operands): operands.flatMap(\.positiveTerms)
        case .term(let term): [term]
        case .not, .restriction, .all, .nothing: []
        }
    }

    /// Whether a folder listing alone answers the query (`*.pdf`, `size:>1mb`): it reads names and
    /// file-system attributes only, never contents or extended metadata.
    public var isAnsweredByListing: Bool {
        switch self {
        case .and(let operands), .or(let operands): operands.allSatisfy(\.isAnsweredByListing)
        case .not(let operand): operand.isAnsweredByListing
        case .restriction(let restriction):
            !restriction.property.keys.isEmpty && restriction.property.keys.allSatisfy { PropertyCatalog.descriptor(for: $0)?.tier == .t0 }
        case .term(let term): term.hasWildcards
        case .all, .nothing: true
        }
    }

    /// The catalog properties the query reads (for loading T2/T3 values before evaluation).
    public var referencedProperties: Set<PropertyKey> {
        switch self {
        case .and(let operands), .or(let operands): operands.reduce(into: Set()) { $0.formUnion($1.referencedProperties) }
        case .not(let operand): operand.referencedProperties
        case .restriction(let restriction): Set(restriction.property.keys)
        case .all, .nothing, .term: []
        }
    }

    /// The properties ``AQSEvaluator`` derives a property from when the item has no value of
    /// its own: orientation from the dimensions, width and height from the dimensions (and the
    /// other way round), the kind-dependent `date` from the date taken, the media creation date
    /// and the sent date (Appendix C `date`).
    public static let evaluationDependencies: [PropertyKey: Set<PropertyKey>] = [
        .orientation: [.dimensions, .width, .height],
        .width: [.dimensions],
        .height: [.dimensions],
        .dimensions: [.width, .height],
        .date: [.dateTaken, .mediaCreated, .dateSent],
    ]

    /// Every property the evaluator may read for this query: ``referencedProperties`` plus their
    /// ``evaluationDependencies``. Consumers that load metadata lazily (search, column filters)
    /// load these keys before evaluating.
    public var evaluatedProperties: Set<PropertyKey> {
        let referenced = referencedProperties
        return referenced.reduce(into: referenced) { $0.formUnion(Self.evaluationDependencies[$1] ?? []) }
    }
}

/// The name the search specification (§6.6.0) uses for the AST.
public typealias QueryNode = SearchQuery

// MARK: - Description (golden tests, logs)

extension SearchQuery: CustomStringConvertible {
    /// A compact S-expression: `AND("budget", size>=[1048577,134217728])`.
    public var description: String {
        switch self {
        case .all: return "ALL"
        case .nothing: return "NONE"
        case .and(let operands): return "AND(" + operands.map(\.description).joined(separator: ", ") + ")"
        case .or(let operands): return "OR(" + operands.map(\.description).joined(separator: ", ") + ")"
        case .not(let operand): return "NOT(" + operand.description + ")"
        case .term(let term): return term.isPhrase ? "'" + term.text + "'" : "\"" + term.text + "\""
        case .restriction(let restriction): return restriction.description
        }
    }
}

extension SearchQuery.Restriction: CustomStringConvertible {
    public var description: String {
        let property: String
        switch self.property {
        case .properties(let keys, _): property = keys.map(\.rawValue).joined(separator: "|")
        case .content: property = "content"
        case .store: property = "store"
        case .spotlightAttribute(let name): property = name
        case .unavailable(let name): property = "?" + name
        }
        return property + comparison.rawValue + value.description
    }
}

extension SearchQuery.Value: CustomStringConvertible {
    public var description: String {
        switch self {
        case .text(let text, let isPhrase): return isPhrase ? "'" + text + "'" : "\"" + text + "\""
        case .number(let range):
            if range.lower == range.upper { return Self.format(range.lower) }
            return "[" + Self.format(range.lower) + "," + Self.format(range.upper) + (range.upperIsInclusive ? "]" : ")")
        case .date(let range):
            return "[" + Self.format(range.start) + "," + Self.format(range.end) + ")"
        case .bool(let value): return value ? "true" : "false"
        case .dimensions(let width, let height): return "\(width)x\(height)"
        case .kind(let kind): return "kind(" + kind.rawValue + ")"
        case .orientation(let orientation): return orientation.rawValue
        case .store(let store): return "store(" + store.rawValue + ")"
        case .unrated: return "unrated"
        case .empty: return "[]"
        }
    }

    static func format(_ number: Double) -> String {
        if number == .infinity { return "inf" }
        if number == -.infinity { return "-inf" }
        if number.rounded() == number, abs(number) < 1e15 { return String(Int64(number)) }
        return String(number)
    }

    static func format(_ date: Date) -> String {
        if date == .distantPast { return "-inf" }
        if date == .distantFuture { return "inf" }
        return date.formatted(Date.ISO8601FormatStyle(timeZone: TimeZone(identifier: "UTC") ?? .gmt))
    }
}
