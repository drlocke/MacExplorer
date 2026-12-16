import Foundation

/// Splits Advanced Query Syntax text into tokens (SRCH-040, SRCH-045, SRCH-037, SRCH-008).
///
/// The lexer never fails: every character belongs to some token. It recognizes words, quoted
/// phrases (`""` is a literal quote), parentheses, property prefixes (`name:`), the operators
/// after a property (`=`, `<`, `>`, `<=`, `>=`, `<>`, `≠`, `≤`, `≥`, `-`, `NOT`, `~<`, `~>`,
/// `~=`, `~~`, `~!`, `~`, `$=`, `$$`, `$<`), stand-alone comparisons, the empty value `[]`, the
/// Boolean operators (`AND`, `OR`, `NOT` in upper case; `UND`, `ODER`, `NICHT` with German UI)
/// and the `-` prefix that negates a term. A `-` inside a word stays literal (`e-mail`,
/// `2024-05`).
///
/// Token ranges refer to the text passed to ``tokens(in:)``, so the search field can colour the
/// raw text it shows. ``AQSParser`` normalizes the text first (``normalize(_:)``).
public struct AQSLexer: Hashable, Sendable {
    /// An operator written directly after a property prefix, or at the start of a term.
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
        /// `~<`: starts with.
        case startsWith = "~<"
        /// `~>`: ends with.
        case endsWith = "~>"
        /// `~=`: contains.
        case contains = "~="
        /// `~!`: does not contain.
        case notContains = "~!"
        /// `~`: DOS wildcard match.
        case wildcard = "~"
        /// `$=`: a word equals.
        case wordEqual = "$="
        /// `$<`: a word starts with.
        case wordStartsWith = "$<"
        /// `-` or `NOT` after a property: negates the default match (`kind:-picture`).
        case negate = "-"
    }

    /// What a token is.
    public enum TokenKind: Hashable, Sendable {
        /// A bare word.
        case word(String)
        /// A quoted phrase without its quotes; `""` inside became `"`.
        case phrase(String)
        /// `(`.
        case leftParen
        /// `)`.
        case rightParen
        /// The keyword of a `keyword:` prefix (without the colon).
        case property(String)
        /// An operator after a property prefix or at the start of a term.
        case comparison(Operator)
        /// `[]`, the empty value (SRCH-044).
        case empty
        /// `AND` (`UND`).
        case and
        /// `OR` (`ODER`).
        case or
        /// `NOT` (`NICHT`).
        case not
        /// A `-` directly before a word, phrase, group or property (SRCH-045).
        case negation
    }

    /// A token with its source range.
    public struct Token: Hashable, Sendable {
        /// What the token is.
        public var kind: TokenKind
        /// The token's range in the lexed text.
        public var range: Range<String.Index>
        /// Whitespace (or the start of the text) precedes the token.
        public var precededBySpace: Bool
        /// The token belongs to the value part of the preceding property prefix.
        public var isAttachedToProperty: Bool
    }

    /// The UI language (German enables `UND`, `ODER`, `NICHT`).
    public var language: AQSKeywordTable.Language

    /// A lexer that accepts English keywords and those of `language`.
    public init(language: AQSKeywordTable.Language = .current) {
        self.language = language
    }

    // MARK: - Normalization

    /// The directional marks Windows inserts into dates (U+200E, U+200F, U+202A–U+202E,
    /// U+2066–U+2069).
    static func isDirectionalMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: true
        default: false
        }
    }

    /// Removes directional marks, applies NFC and collapses whitespace (SRCH-040).
    public static func normalize(_ text: String) -> String {
        let collapsed = removingDirectionalMarks(text).precomposedStringWithCanonicalMapping
        var result = ""
        var pendingSpace = false
        for character in collapsed {
            if character.isWhitespace {
                pendingSpace = !result.isEmpty
            } else {
                if pendingSpace { result.append(" ") }
                pendingSpace = false
                result.append(character)
            }
        }
        return result
    }

    /// The text without directional marks (other characters untouched).
    public static func removingDirectionalMarks(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars where !isDirectionalMark(scalar) {
            scalars.append(scalar)
        }
        return String(scalars)
    }

    // MARK: - Tokens

    /// The operators after a property, longest first.
    static let propertyOperators: [(String, Operator)] = [
        ("~<", .startsWith), ("~>", .endsWith), ("~=", .contains), ("~~", .contains), ("~!", .notContains),
        ("$=", .wordEqual), ("$$", .wordEqual), ("$<", .wordStartsWith),
        ("<=", .lessOrEqual), (">=", .greaterOrEqual), ("<>", .notEqual),
        ("≤", .lessOrEqual), ("≥", .greaterOrEqual), ("≠", .notEqual),
        ("<", .less), (">", .greater), ("=", .equal), ("~", .wildcard), ("-", .negate),
    ]

    /// The comparisons that may start a term (`<1990` after `year:>1980`).
    static let termOperators: [(String, Operator)] = [
        ("<=", .lessOrEqual), (">=", .greaterOrEqual), ("<>", .notEqual),
        ("≤", .lessOrEqual), ("≥", .greaterOrEqual), ("≠", .notEqual),
        ("<", .less), (">", .greater), ("=", .equal),
    ]

    /// Splits `text` into tokens.
    public func tokens(in text: String) -> [Token] {
        var scanner = Scanner(text: text, language: language)
        return scanner.run()
    }

    struct Scanner {
        let text: String
        let language: AQSKeywordTable.Language
        var index: String.Index
        var depth = 0
        var spaceBefore = true
        var tokens: [Token] = []

        init(text: String, language: AQSKeywordTable.Language) {
            self.text = text
            self.language = language
            index = text.startIndex
        }

        var atEnd: Bool { index >= text.endIndex }

        func character(at position: String.Index) -> Character? {
            position < text.endIndex ? text[position] : nil
        }

        func isDelimiter(_ position: String.Index) -> Bool {
            guard let character = character(at: position) else { return true }
            if character.isWhitespace { return true }
            if character == ")", depth > 0 { return true }
            return false
        }

        mutating func append(_ kind: TokenKind, from start: String.Index, attached: Bool = false) {
            tokens.append(Token(kind: kind, range: start..<index, precededBySpace: spaceBefore, isAttachedToProperty: attached))
            spaceBefore = false
        }

        mutating func run() -> [Token] {
            while !atEnd {
                let current = text[index]
                if current.isWhitespace {
                    spaceBefore = true
                    index = text.index(after: index)
                    continue
                }
                scanToken(attached: false)
            }
            return tokens
        }

        func hasPrefix(_ prefix: String, at position: String.Index) -> Bool {
            text[position...].hasPrefix(prefix)
        }

        mutating func scanToken(attached: Bool) {
            let start = index
            let current = text[index]
            switch current {
            case "(":
                index = text.index(after: index)
                depth += 1
                append(.leftParen, from: start, attached: attached)
            case ")" where depth > 0:
                index = text.index(after: index)
                depth -= 1
                append(.rightParen, from: start, attached: attached)
            case "\"":
                scanPhrase(attached: attached)
            case "[" where hasPrefix("[]", at: index) && isDelimiter(text.index(index, offsetBy: 2)):
                index = text.index(index, offsetBy: 2)
                append(.empty, from: start, attached: attached)
            case "-" where !attached && !isDelimiter(text.index(after: index)) && negationAllowed:
                index = text.index(after: index)
                append(.negation, from: start)
            default:
                if !attached, let (symbol, op) = AQSLexer.termOperators.first(where: { hasPrefix($0.0, at: index) }) {
                    index = text.index(index, offsetBy: symbol.count)
                    append(.comparison(op), from: start)
                    return
                }
                scanWordOrProperty(attached: attached)
            }
        }

        /// A `-` negates only at the start of a term (after whitespace, `(` or the start).
        var negationAllowed: Bool {
            if spaceBefore { return true }
            guard let last = tokens.last else { return true }
            if case .leftParen = last.kind { return true }
            if case .negation = last.kind { return true }
            return false
        }

        mutating func scanPhrase(attached: Bool) {
            let start = index
            index = text.index(after: index)
            var content = ""
            while !atEnd {
                let current = text[index]
                if current == "\"" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\"" {
                        content.append("\"")
                        index = text.index(after: next)
                        continue
                    }
                    index = next
                    append(.phrase(content), from: start, attached: attached)
                    return
                }
                content.append(current)
                index = text.index(after: index)
            }
            append(.phrase(content), from: start, attached: attached)
        }

        static func isIdentifierCharacter(_ character: Character) -> Bool {
            character.isLetter || character.isNumber || character == "." || character == "_" || character == "#"
        }

        mutating func scanWordOrProperty(attached: Bool) {
            let start = index
            if !attached {
                var cursor = index
                var hasLetter = false
                while cursor < text.endIndex, Self.isIdentifierCharacter(text[cursor]) {
                    if text[cursor].isLetter { hasLetter = true }
                    cursor = text.index(after: cursor)
                }
                if hasLetter, cursor > index, cursor < text.endIndex, text[cursor] == ":" {
                    let name = String(text[index..<cursor])
                    index = text.index(after: cursor)
                    append(.property(name), from: start)
                    scanPropertyValue()
                    return
                }
            }
            while !isDelimiter(index) {
                index = text.index(after: index)
            }
            let word = String(text[start..<index])
            if !attached, spaceBefore || tokens.last.map(isOpenParen) ?? true,
               let op = AQSKeywordTable.booleanOperator(word, language: language) {
                switch op {
                case .and: append(.and, from: start)
                case .or: append(.or, from: start)
                case .not: append(.not, from: start)
                }
                return
            }
            append(.word(word), from: start, attached: attached)
        }

        func isOpenParen(_ token: Token) -> Bool {
            if case .leftParen = token.kind { return true }
            return false
        }

        /// The operators and the value right after `keyword:`.
        mutating func scanPropertyValue() {
            var sawOperator = false
            while !atEnd {
                // `NOT` / `NICHT` directly after the colon.
                if let word = notWord(at: index) {
                    let start = index
                    index = text.index(index, offsetBy: word.count)
                    append(.comparison(.negate), from: start, attached: true)
                    sawOperator = true
                    skipSpaces()
                    continue
                }
                if let (symbol, op) = AQSLexer.propertyOperators.first(where: { hasPrefix($0.0, at: index) }) {
                    // A lone "-" followed by a space still negates (`kind:- -picture`).
                    let start = index
                    index = text.index(index, offsetBy: symbol.count)
                    append(.comparison(op), from: start, attached: true)
                    sawOperator = true
                    if atEnd { return }
                    if text[index].isWhitespace {
                        skipSpaces()
                    }
                    continue
                }
                break
            }
            guard !atEnd, !text[index].isWhitespace || sawOperator else { return }
            guard !atEnd else { return }
            if text[index] == ")", depth > 0 { return }
            scanToken(attached: true)
        }

        mutating func skipSpaces() {
            while !atEnd, text[index].isWhitespace {
                index = text.index(after: index)
                spaceBefore = true
            }
            spaceBefore = false
        }

        func notWord(at position: String.Index) -> String? {
            for word in ["NOT", "NICHT"] where hasPrefix(word, at: position) {
                if word == "NICHT", language != .german { continue }
                let end = text.index(position, offsetBy: word.count)
                if end < text.endIndex, text[end].isWhitespace { return word }
            }
            return nil
        }
    }

    // MARK: - Highlighting (SRCH-008)

    /// How the search field draws a range.
    public enum HighlightStyle: Hashable, Sendable {
        /// A recognized property keyword or a Boolean operator (link colour).
        case recognized
        /// A `word:` prefix that is not a keyword and is searched as text (secondary colour).
        case unrecognized
    }

    /// A range of the search field text and its style.
    public struct Highlight: Hashable, Sendable {
        /// The styled range.
        public var range: Range<String.Index>
        /// How the range is styled.
        public var style: HighlightStyle
    }

    /// The ranges to colour in the search field: recognized keywords and Boolean operators, and
    /// unknown `word:` prefixes. Plain text is not listed.
    public func highlights(in text: String) -> [Highlight] {
        tokens(in: text).compactMap { token in
            switch token.kind {
            case .property(let name):
                let known = AQSKeywordTable.resolve(name, language: language) != nil
                return Highlight(range: token.range, style: known ? .recognized : .unrecognized)
            case .and, .or, .not:
                return Highlight(range: token.range, style: .recognized)
            default:
                return nil
            }
        }
    }
}
