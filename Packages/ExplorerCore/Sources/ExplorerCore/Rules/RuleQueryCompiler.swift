import Foundation

public extension PropertyKey {
    /// The name without its extension, filled in by ``RuleQueryCompiler/prepared(_:)`` before an
    /// item is matched.
    static let ruleBaseName = PropertyKey("rules.baseName")
}

/// Turns the conditions of a rule into a ``SearchQuery`` (RULE-004), so rules match with the
/// evaluator, the metadata and the contents reader of the search and never disagree with it.
///
/// Ages ("older than 30 days") become dates of the moment the query is built; build it again for
/// every run. "Matches search" is parsed with the search's own parser, so every property of the
/// search syntax works.
public struct RuleQueryCompiler: Sendable {
    /// The time ages are counted from.
    public var now: Date
    /// The calendar of ages and days.
    public var calendar: Calendar
    /// Parses search text.
    public var parse: @Sendable (String) -> SearchQuery

    /// A compiler.
    public init(now: Date, calendar: Calendar = .current, parse: @escaping @Sendable (String) -> SearchQuery = { AQSParser().parse($0) }) {
        self.now = now
        self.calendar = calendar
        self.parse = parse
    }

    /// The item with the values only rules compare.
    public static func prepared(_ item: FileItem) -> FileItem {
        var item = item
        item.extra[.ruleBaseName] = .string(NameGenerator.split(FileNameCodec.display(fromPOSIX: item.name), isFolder: item.isFolderLike).base)
        return item
    }

    /// The query of a group. An empty group matches every item, an incomplete condition none.
    public func query(for group: RuleConditionGroup) -> SearchQuery {
        guard !group.nodes.isEmpty else { return .all }
        let operands = group.nodes.map { node -> SearchQuery in
            switch node {
            case .condition(let condition): query(for: condition)
            case .group(let group): query(for: group)
            }
        }
        switch group.mode {
        case .all: return operands.count == 1 ? operands[0] : .and(operands)
        case .any: return operands.count == 1 ? operands[0] : .or(operands)
        case .none: return .not(operands.count == 1 ? operands[0] : .or(operands))
        }
    }

    /// The query of one condition.
    public func query(for condition: RuleCondition) -> SearchQuery {
        guard !condition.isUnsupported, !condition.isIncomplete else { return .nothing }
        let text = condition.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch condition.subject {
        case .name:
            return name(condition.comparison, text)
        case .fileExtension:
            let query = SearchQuery.or(condition.extensions.map { value in
                // "tar.gz" is more than the last extension.
                value.contains(".") ? restriction([.fileName], .endsWith, "." + value) : restriction([.extension], .equal, value)
            })
            return condition.comparison == .isNot ? .not(query) : query
        case .kind:
            return condition.comparison == .isNot ? .not(condition.kind.query) : condition.kind.query
        case .size:
            let bytes = (condition.size * condition.sizeUnit.bytes).rounded()
            return .restriction(.init(property: .properties([.size], .size), comparison: condition.comparison == .isSmallerThan ? .less : .greater,
                                      value: .number(.init(exactly: bytes))))
        case .dateCreated: return date(condition, [.dateCreated])
        case .dateModified: return date(condition, [.dateModified])
        case .dateAdded: return date(condition, [.dateAdded, .dateCreated])
        case .dateLastOpened: return date(condition, [.dateLastOpened, .dateAdded, .dateCreated])
        case .tags:
            let anyTag = SearchQuery.restriction(.init(property: .properties([.tags], .list), comparison: .equal, value: .empty))
            switch condition.comparison {
            case .isNot: return .not(restriction([.tags], .equal, text, type: .list))
            case .isSet: return .not(anyTag)
            case .isNotSet: return anyTag
            default: return restriction([.tags], .equal, text, type: .list)
            }
        case .contents:
            let query = SearchQuery.restriction(.init(property: .content, comparison: .contains, value: .text(text, isPhrase: true)))
            return condition.comparison == .doesNotContain ? .not(query) : query
        case .whereFrom:
            let query = restriction([.whereFrom], .contains, text, type: .list)
            return condition.comparison == .doesNotContain ? .not(query) : query
        case .folderPath:
            let query = restriction([.folderPath], .contains, text)
            return condition.comparison == .doesNotContain ? .not(query) : query
        case .search:
            return condition.comparison == .doesNotMatch ? .not(parse(text)) : parse(text)
        }
    }

    /// Names compare with and without the extension: "ends with 2026" finds "Report 2026.pdf",
    /// and "is report.pdf" as well as "is report".
    private func name(_ comparison: RuleCondition.Comparison, _ text: String) -> SearchQuery {
        func either(_ comparison: SearchQuery.Operator) -> SearchQuery {
            .or([restriction([.ruleBaseName], comparison, text), restriction([.fileName], comparison, text)])
        }
        switch comparison {
        case .doesNotContain: return .not(restriction([.fileName], .contains, text))
        case .is: return either(.equal)
        case .isNot: return .not(either(.equal))
        case .beginsWith: return restriction([.fileName], .startsWith, text)
        case .endsWith: return either(.endsWith)
        case .matches: return either(.wildcard)
        case .doesNotMatch: return .not(either(.wildcard))
        default: return restriction([.fileName], .contains, text)
        }
    }

    /// A date condition. An item without the first date (never opened, a volume without a date
    /// added) is compared by the next one.
    private func date(_ condition: RuleCondition, _ keys: [PropertyKey]) -> SearchQuery {
        let range: SearchQuery.DateRange
        let comparison: SearchQuery.Operator
        let day = calendar.startOfDay(for: condition.date)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        switch condition.comparison {
        case .isWithinLast: (range, comparison) = (.init(start: ageLimit(condition), end: ageLimit(condition)), .greaterOrEqual)
        case .isBefore: (range, comparison) = (.init(start: day, end: nextDay), .less)
        case .isAfter: (range, comparison) = (.init(start: day, end: nextDay), .greater)
        case .isOn: (range, comparison) = (.init(start: day, end: nextDay), .equal)
        default: (range, comparison) = (.init(start: ageLimit(condition), end: ageLimit(condition)), .less)
        }
        func compare(_ keys: ArraySlice<PropertyKey>) -> SearchQuery {
            guard let key = keys.first else { return .nothing }
            let property = SearchQuery.Property.properties([key], .date)
            let test = SearchQuery.restriction(.init(property: property, comparison: comparison, value: .date(range)))
            guard keys.count > 1 else { return test }
            return .or([test, .and([.restriction(.init(property: property, comparison: .equal, value: .empty)), compare(keys.dropFirst())])])
        }
        return compare(keys[...])
    }

    private func ageLimit(_ condition: RuleCondition) -> Date {
        calendar.date(byAdding: condition.ageUnit.component, value: -min(condition.age, 100_000), to: now) ?? now
    }

    private func restriction(_ keys: [PropertyKey], _ comparison: SearchQuery.Operator, _ text: String,
                             type: AQSKeywordTable.ValueType = .string) -> SearchQuery {
        .restriction(.init(property: .properties(keys, type), comparison: comparison, value: .text(text, isPhrase: true)))
    }
}

public extension RuleConditionGroup {
    /// Whether a condition asks for screenshots, whose marker is an extended attribute no
    /// property covers.
    var readsScreenCaptureMarker: Bool {
        allConditions.contains { $0.subject == .kind && $0.kind == .screenshot }
    }
}
