import Foundation
import UniformTypeIdentifiers

/// A small, exception-free evaluator for the predicate syntax File Provider extensions use in
/// `NSFileProviderUserInteractions` activation rules (MAC-G045).
///
/// `NSPredicate(format:)` raises Objective-C exceptions for malformed formats and unknown key
/// paths, which Swift cannot catch; third-party Info.plist content must never crash
/// MacExplorer. This parser supports comparisons (`==`, `!=`, `<`, `<=`, `>`, `>=`,
/// `BEGINSWITH`, `ENDSWITH`, `CONTAINS`, `LIKE`, `MATCHES`, `IN`, `UTI-CONFORMS-TO`,
/// `UTI-EQUALS`, with `[c]`/`[d]`/`[cd]`), `AND`/`OR`/`NOT` (also `&&`, `||`, `!`),
/// parentheses, `TRUEPREDICATE`/`FALSEPREDICATE`, strings, numbers, booleans, `nil` and
/// `{…}` lists. Anything else fails to parse, and a rule that fails is skipped.
public indirect enum ProviderPredicate: Sendable, Hashable {
    /// An operand value.
    public enum Value: Sendable, Hashable {
        case string(String)
        case number(Double)
        case bool(Bool)
        case null
        case list([Value])
    }

    /// An operand: a key path or a constant.
    public enum Operand: Sendable, Hashable {
        case keyPath(String)
        case constant(Value)
    }

    /// A comparison operator.
    public enum Operator: String, Sendable, Hashable {
        case equal, notEqual, less, lessOrEqual, greater, greaterOrEqual
        case beginsWith, endsWith, contains, like, matches, `in`, utiConformsTo, utiEquals
    }

    /// Comparison options (`[c]` case-insensitive, `[d]` diacritic-insensitive).
    public struct Options: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        /// `[c]`.
        public static let caseInsensitive = Options(rawValue: 1)
        /// `[d]`.
        public static let diacriticInsensitive = Options(rawValue: 2)
    }

    case constant(Bool)
    case not(ProviderPredicate)
    case and([ProviderPredicate])
    case or([ProviderPredicate])
    case comparison(Operand, Operator, Options, Operand)

    /// Parses a predicate format; `nil` when it is not in the supported subset.
    public static func parse(_ format: String) -> ProviderPredicate? {
        var parser = PredicateParser(tokens: PredicateLexer.tokens(format))
        guard let tokens = parser.tokens, let predicate = parser.parseOr(), parser.index == tokens.count else { return nil }
        return predicate
    }

    /// The key paths the predicate reads.
    public var keyPaths: Set<String> {
        switch self {
        case .constant: []
        case .not(let inner): inner.keyPaths
        case .and(let parts), .or(let parts): parts.reduce(into: Set<String>()) { $0.formUnion($1.keyPaths) }
        case .comparison(let lhs, _, _, let rhs): Set([lhs, rhs].compactMap { if case .keyPath(let path) = $0 { path } else { nil } })
        }
    }

    /// Evaluates the predicate; `nil` when a key path is unknown (the rule is skipped).
    public func evaluate(_ values: [String: Value]) -> Bool? {
        switch self {
        case .constant(let value): return value
        case .not(let inner): return inner.evaluate(values).map(!)
        case .and(let parts):
            var result = true
            for part in parts {
                guard let value = part.evaluate(values) else { return nil }
                result = result && value
            }
            return result
        case .or(let parts):
            var result = false
            for part in parts {
                guard let value = part.evaluate(values) else { return nil }
                result = result || value
            }
            return result
        case .comparison(let lhs, let op, let options, let rhs):
            guard let left = Self.resolve(lhs, values), let right = Self.resolve(rhs, values) else { return nil }
            return Self.compare(left, op, options, right)
        }
    }

    private static func resolve(_ operand: Operand, _ values: [String: Value]) -> Value? {
        switch operand {
        case .constant(let value): value
        case .keyPath(let path): values[path]
        }
    }

    private static func fold(_ text: String, _ options: Options) -> String {
        var compare: String.CompareOptions = []
        if options.contains(.caseInsensitive) { compare.insert(.caseInsensitive) }
        if options.contains(.diacriticInsensitive) { compare.insert(.diacriticInsensitive) }
        return compare.isEmpty ? text : text.folding(options: compare, locale: nil)
    }

    static func compare(_ lhs: Value, _ op: Operator, _ options: Options, _ rhs: Value) -> Bool {
        switch op {
        case .in:
            if case .list(let items) = rhs { return items.contains { equal(lhs, $0, options) } }
            if case .string(let container) = rhs, case .string(let element) = lhs {
                return fold(container, options).contains(fold(element, options))
            }
            return false
        case .equal: return equal(lhs, rhs, options)
        case .notEqual: return !equal(lhs, rhs, options)
        case .less, .lessOrEqual, .greater, .greaterOrEqual:
            let order: ComparisonResult
            switch (lhs, rhs) {
            case (.number(let a), .number(let b)): order = a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
            case (.string(let a), .string(let b)): order = fold(a, options).compare(fold(b, options))
            default: return false
            }
            switch op {
            case .less: return order == .orderedAscending
            case .lessOrEqual: return order != .orderedDescending
            case .greater: return order == .orderedDescending
            default: return order != .orderedAscending
            }
        case .beginsWith, .endsWith, .contains, .like, .matches, .utiConformsTo, .utiEquals:
            guard case .string(let left) = lhs, case .string(let right) = rhs else {
                if case .list(let items) = lhs, op == .contains { return items.contains { equal($0, rhs, options) } }
                return false
            }
            let a = fold(left, options)
            let b = fold(right, options)
            switch op {
            case .beginsWith: return a.hasPrefix(b)
            case .endsWith: return a.hasSuffix(b)
            case .contains: return a.contains(b)
            case .like: return matches(a, pattern: likePattern(b))
            case .matches: return matches(a, pattern: b)
            case .utiConformsTo:
                guard let type = UTType(left), let parent = UTType(right) else { return left.lowercased() == right.lowercased() }
                return type.conforms(to: parent)
            default:
                guard let type = UTType(left), let other = UTType(right) else { return left.lowercased() == right.lowercased() }
                return type == other
            }
        }
    }

    private static func equal(_ lhs: Value, _ rhs: Value, _ options: Options) -> Bool {
        switch (lhs, rhs) {
        case (.string(let a), .string(let b)): return fold(a, options) == fold(b, options)
        case (.number(let a), .number(let b)): return a == b
        case (.bool(let a), .bool(let b)): return a == b
        case (.bool(let a), .number(let b)), (.number(let b), .bool(let a)): return (a ? 1 : 0) == b
        case (.null, .null): return true
        default: return false
        }
    }

    private static func likePattern(_ like: String) -> String {
        var pattern = ""
        for character in like {
            switch character {
            case "*": pattern += ".*"
            case "?": pattern += "."
            default: pattern += NSRegularExpression.escapedPattern(for: String(character))
            }
        }
        return pattern
    }

    private static func matches(_ text: String, pattern: String) -> Bool {
        guard let expression = try? NSRegularExpression(pattern: "^(?:" + pattern + ")$", options: [.dotMatchesLineSeparators]) else {
            return false
        }
        return expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}

/// Tokens of a predicate format.
enum PredicateToken: Hashable {
    case identifier(String)
    case string(String)
    case number(Double)
    case symbol(String)
    /// An operator modifier such as `[c]` or `[cd]`.
    case modifier(String)
}

/// Splits a predicate format into tokens; `nil` for characters outside the supported syntax.
enum PredicateLexer {
    static func tokens(_ text: String) -> [PredicateToken]? {
        var tokens: [PredicateToken] = []
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace { index += 1; continue }
            if character == "\"" || character == "'" {
                var value = ""
                index += 1
                var closed = false
                while index < characters.count {
                    let current = characters[index]
                    if current == "\\", index + 1 < characters.count {
                        value.append(characters[index + 1])
                        index += 2
                        continue
                    }
                    if current == character { closed = true; index += 1; break }
                    value.append(current)
                    index += 1
                }
                guard closed else { return nil }
                tokens.append(.string(value))
                continue
            }
            if character == "[" {
                var value = ""
                index += 1
                while index < characters.count, characters[index] != "]" { value.append(characters[index]); index += 1 }
                guard index < characters.count else { return nil }
                index += 1
                tokens.append(.modifier(value.lowercased()))
                continue
            }
            if character.isNumber || (character == "-" && index + 1 < characters.count && characters[index + 1].isNumber
                                      && !(tokens.last.map(isOperand) ?? false)) {
                var value = String(character)
                index += 1
                while index < characters.count, characters[index].isNumber || characters[index] == "." {
                    value.append(characters[index])
                    index += 1
                }
                guard let number = Double(value) else { return nil }
                tokens.append(.number(number))
                continue
            }
            if character.isLetter || character == "_" || character == "@" {
                var value = ""
                while index < characters.count,
                      characters[index].isLetter || characters[index].isNumber || characters[index] == "_" || characters[index] == "."
                        || characters[index] == "-" || characters[index] == "@" {
                    value.append(characters[index])
                    index += 1
                }
                tokens.append(.identifier(value))
                continue
            }
            let two = index + 1 < characters.count ? String(characters[index...index + 1]) : ""
            if ["==", "!=", "<>", "<=", ">=", "=<", "=>", "&&", "||"].contains(two) {
                tokens.append(.symbol(two))
                index += 2
                continue
            }
            if "=<>!(){},".contains(character) {
                tokens.append(.symbol(String(character)))
                index += 1
                continue
            }
            return nil
        }
        return tokens
    }

    private static func isOperand(_ token: PredicateToken) -> Bool {
        switch token {
        case .identifier, .string, .number: true
        case .symbol(let symbol): symbol == ")" || symbol == "}"
        case .modifier: false
        }
    }
}

/// A recursive-descent parser over ``PredicateToken``s.
struct PredicateParser {
    let tokens: [PredicateToken]?
    var index = 0

    init(tokens: [PredicateToken]?) {
        self.tokens = tokens
    }

    private var current: PredicateToken? {
        guard let tokens, index < tokens.count else { return nil }
        return tokens[index]
    }

    private func isKeyword(_ token: PredicateToken?, _ words: Set<String>) -> Bool {
        if case .identifier(let name)? = token { return words.contains(name.uppercased()) }
        return false
    }

    mutating func parseOr() -> ProviderPredicate? {
        guard var parts = parseAnd().map({ [$0] }) else { return nil }
        while isKeyword(current, ["OR"]) || current == .symbol("||") {
            index += 1
            guard let next = parseAnd() else { return nil }
            parts.append(next)
        }
        return parts.count == 1 ? parts[0] : .or(parts)
    }

    mutating func parseAnd() -> ProviderPredicate? {
        guard var parts = parseNot().map({ [$0] }) else { return nil }
        while isKeyword(current, ["AND"]) || current == .symbol("&&") {
            index += 1
            guard let next = parseNot() else { return nil }
            parts.append(next)
        }
        return parts.count == 1 ? parts[0] : .and(parts)
    }

    mutating func parseNot() -> ProviderPredicate? {
        if isKeyword(current, ["NOT"]) || current == .symbol("!") {
            index += 1
            return parseNot().map { .not($0) }
        }
        return parsePrimary()
    }

    mutating func parsePrimary() -> ProviderPredicate? {
        if current == .symbol("(") {
            index += 1
            guard let inner = parseOr(), current == .symbol(")") else { return nil }
            index += 1
            return inner
        }
        if isKeyword(current, ["TRUEPREDICATE"]) { index += 1; return .constant(true) }
        if isKeyword(current, ["FALSEPREDICATE"]) { index += 1; return .constant(false) }
        guard let lhs = parseOperand(), let (op, options) = parseOperator(), let rhs = parseOperand() else { return nil }
        return .comparison(lhs, op, options, rhs)
    }

    mutating func parseOperand() -> ProviderPredicate.Operand? {
        guard let token = current else { return nil }
        switch token {
        case .string(let value):
            index += 1
            return .constant(.string(value))
        case .number(let value):
            index += 1
            return .constant(.number(value))
        case .identifier(let name):
            let upper = name.uppercased()
            if ["AND", "OR", "NOT", "IN", "CONTAINS", "BEGINSWITH", "ENDSWITH", "LIKE", "MATCHES", "UTI-CONFORMS-TO", "UTI-EQUALS"].contains(upper) {
                return nil
            }
            index += 1
            switch upper {
            case "TRUE", "YES": return .constant(.bool(true))
            case "FALSE", "NO": return .constant(.bool(false))
            case "NIL", "NULL": return .constant(.null)
            default:
                guard !name.hasPrefix("$"), !name.hasPrefix("@"), !name.hasSuffix(".") else { return nil }
                return .keyPath(name)
            }
        case .symbol("{"):
            index += 1
            var items: [ProviderPredicate.Value] = []
            while current != .symbol("}") {
                guard let item = parseOperand(), case .constant(let value) = item else { return nil }
                items.append(value)
                if current == .symbol(",") { index += 1 } else if current != .symbol("}") { return nil }
            }
            index += 1
            return .constant(.list(items))
        default:
            return nil
        }
    }

    mutating func parseOperator() -> (ProviderPredicate.Operator, ProviderPredicate.Options)? {
        guard let token = current else { return nil }
        let op: ProviderPredicate.Operator
        switch token {
        case .symbol("=="), .symbol("="): op = .equal
        case .symbol("!="), .symbol("<>"): op = .notEqual
        case .symbol("<"): op = .less
        case .symbol("<="), .symbol("=<"): op = .lessOrEqual
        case .symbol(">"): op = .greater
        case .symbol(">="), .symbol("=>"): op = .greaterOrEqual
        case .identifier(let name):
            switch name.uppercased() {
            case "BEGINSWITH": op = .beginsWith
            case "ENDSWITH": op = .endsWith
            case "CONTAINS": op = .contains
            case "LIKE": op = .like
            case "MATCHES": op = .matches
            case "IN": op = .in
            case "UTI-CONFORMS-TO": op = .utiConformsTo
            case "UTI-EQUALS": op = .utiEquals
            default: return nil
            }
        default: return nil
        }
        index += 1
        var options: ProviderPredicate.Options = []
        if case .modifier(let modifier)? = current {
            index += 1
            for flag in modifier {
                switch flag {
                case "c": options.insert(.caseInsensitive)
                case "d": options.insert(.diacriticInsensitive)
                case "n": continue
                default: return nil
                }
            }
        }
        return (op, options)
    }
}
