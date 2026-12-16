import AppKit
import Foundation

/// The token classes of the highlighter.
public enum SyntaxTokenKind: String, Sendable, Hashable, CaseIterable {
    case keyword
    case type
    case string
    case number
    case comment
    case preprocessor
    case attribute
    case builtin
    case variable
    /// Markup tag names.
    case tag
    /// Markup attribute names.
    case attributeName

    /// The colour of the token: dynamic system colours, so the theme follows light and dark
    /// appearance and Increase Contrast automatically (PANE-083).
    @MainActor
    public var color: NSColor {
        switch self {
        case .keyword: .systemPink
        case .type: .systemPurple
        case .string: .systemRed
        case .number: .systemBlue
        case .comment: .systemGray
        case .preprocessor: .systemOrange
        case .attribute: .systemOrange
        case .builtin: .systemTeal
        case .variable: .systemTeal
        case .tag: .systemBlue
        case .attributeName: .systemPurple
        }
    }
}

/// One highlighted range (UTF-16 offsets into the text).
public struct SyntaxToken: Sendable, Hashable {
    public var location: Int
    public var length: Int
    public var kind: SyntaxTokenKind

    public init(location: Int, length: Int, kind: SyntaxTokenKind) {
        self.location = location
        self.length = length
        self.kind = kind
    }

    public var range: NSRange { NSRange(location: location, length: length) }
}

/// The own lightweight highlighter (PANE-083): one linear pass over the UTF-16 code units
/// with the lexical rules of a ``SyntaxLanguage`` (comments, strings, numbers, keywords, types,
/// attributes, preprocessor lines, markup tags). No regular expressions, no third-party code.
public enum SyntaxHighlighter {
    /// The highest number of code units that are highlighted (the rest stays plain), so a 2 MB
    /// file never makes the preview wait.
    public static let defaultLimit = 1_000_000

    /// Tokenizes `text`. Stops at `limit` code units and when `isCancelled` returns true.
    public static func tokens(in text: String, language: SyntaxLanguage, limit: Int = defaultLimit,
                              isCancelled: () -> Bool = { false }) -> [SyntaxToken] {
        guard !language.isPlainText else { return [] }
        var scanner = Scanner(units: Array(text.utf16.prefix(limit)), language: language)
        return scanner.run(isCancelled: isCancelled)
    }

    /// An attributed string with the tokens applied over a base font and colour.
    @MainActor
    public static func attributedString(_ text: String, tokens: [SyntaxToken], font: NSFont) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.textColor])
        let length = result.length
        result.beginEditing()
        for token in tokens where token.location + token.length <= length {
            result.addAttribute(.foregroundColor, value: token.kind.color, range: token.range)
        }
        result.endEditing()
        return result
    }

    private struct Scanner {
        let units: [UInt16]
        let language: SyntaxLanguage
        var index = 0
        var tokens: [SyntaxToken] = []
        var atLineStart = true
        let lineCommentUnits: [[UInt16]]
        let blockCommentUnits: [([UInt16], [UInt16])]
        let stringUnits: [(open: [UInt16], close: [UInt16], escape: UInt16?, multiline: Bool)]
        let attributeUnits: Set<UInt16>
        let variableUnits: Set<UInt16>
        let identifierUnits: Set<UInt16>
        let linePrefixUnits: [([UInt16], SyntaxTokenKind)]

        init(units: [UInt16], language: SyntaxLanguage) {
            self.units = units
            self.language = language
            lineCommentUnits = language.lineComments.map { Array($0.utf16) }
            blockCommentUnits = language.blockComments.map { (Array($0.0.utf16), Array($0.1.utf16)) }
            stringUnits = language.strings.map { rule in
                (Array(rule.open.utf16), Array(rule.close.utf16), rule.escape.flatMap { $0.utf16.first }, rule.multiline)
            }
            attributeUnits = Set(language.attributePrefixes.compactMap { $0.utf16.first })
            variableUnits = Set(language.variablePrefixes.compactMap { $0.utf16.first })
            identifierUnits = Set(language.identifierCharacters.compactMap { $0.utf16.first })
            linePrefixUnits = language.linePrefixRules.map { (Array($0.0.utf16), $0.1) }
        }

        static let newline: UInt16 = 0x0A
        static let carriageReturn: UInt16 = 0x0D

        mutating func run(isCancelled: () -> Bool) -> [SyntaxToken] {
            var steps = 0
            while index < units.count {
                steps += 1
                if steps & 0x3FFF == 0, isCancelled() { break }
                let unit = units[index]
                if unit == Self.newline || unit == Self.carriageReturn {
                    atLineStart = true
                    index += 1
                    continue
                }
                if atLineStart, !linePrefixUnits.isEmpty, matchLinePrefix() { continue }
                if unit == 0x20 || unit == 0x09 {
                    index += 1
                    continue
                }
                let wasLineStart = atLineStart
                atLineStart = false
                if language.isMarkup {
                    if scanMarkup() { continue }
                    index += 1
                    continue
                }
                if scanComment() { continue }
                if wasLineStart, language.hasPreprocessor, unit == 0x23 { // #
                    let start = index
                    skipToLineEnd()
                    add(start, .preprocessor)
                    continue
                }
                if scanString() { continue }
                if isDigit(unit) || (unit == 0x2E && index + 1 < units.count && isDigit(units[index + 1]) && !isIdentifier(previous)) {
                    if !isIdentifier(previous) {
                        scanNumber()
                        continue
                    }
                }
                if attributeUnits.contains(unit), index + 1 < units.count, isIdentifierStart(units[index + 1]) {
                    let start = index
                    index += 1
                    skipIdentifier()
                    add(start, .attribute)
                    continue
                }
                if variableUnits.contains(unit), index + 1 < units.count {
                    let start = index
                    index += 1
                    if units[index] == 0x7B { // ${…}
                        while index < units.count, units[index] != 0x7D, units[index] != Self.newline { index += 1 }
                        if index < units.count, units[index] == 0x7D { index += 1 }
                    } else {
                        skipIdentifier()
                        if index == start + 1, index < units.count, !isSpace(units[index]) { index += 1 }
                    }
                    add(start, .variable)
                    continue
                }
                if isIdentifierStart(unit) {
                    let start = index
                    skipIdentifier()
                    classifyWord(start)
                    continue
                }
                index += 1
            }
            return tokens
        }

        var previous: UInt16 { index > 0 ? units[index - 1] : 0x20 }

        func isDigit(_ unit: UInt16) -> Bool { unit >= 0x30 && unit <= 0x39 }
        func isSpace(_ unit: UInt16) -> Bool { unit == 0x20 || unit == 0x09 || unit == Self.newline || unit == Self.carriageReturn }

        func isIdentifierStart(_ unit: UInt16) -> Bool {
            (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A) || unit == 0x5F || unit >= 0x80
        }

        func isIdentifier(_ unit: UInt16) -> Bool {
            isIdentifierStart(unit) || isDigit(unit) || identifierUnits.contains(unit)
        }

        mutating func skipIdentifier() {
            while index < units.count, isIdentifier(units[index]) { index += 1 }
            // Ruby/Clojure style trailing ? and ! belong to the word.
        }

        mutating func skipToLineEnd() {
            while index < units.count, units[index] != Self.newline, units[index] != Self.carriageReturn { index += 1 }
        }

        mutating func add(_ start: Int, _ kind: SyntaxTokenKind) {
            let length = index - start
            guard length > 0 else { return }
            if let last = tokens.last, last.kind == kind, last.location + last.length == start {
                tokens[tokens.count - 1].length += length
            } else {
                tokens.append(SyntaxToken(location: start, length: length, kind: kind))
            }
        }

        func matches(_ pattern: [UInt16], at position: Int, caseInsensitive: Bool = false) -> Bool {
            guard !pattern.isEmpty, position + pattern.count <= units.count else { return false }
            for offset in 0..<pattern.count {
                var lhs = units[position + offset], rhs = pattern[offset]
                if caseInsensitive {
                    if lhs >= 0x41 && lhs <= 0x5A { lhs += 0x20 }
                    if rhs >= 0x41 && rhs <= 0x5A { rhs += 0x20 }
                }
                if lhs != rhs { return false }
            }
            return true
        }

        mutating func matchLinePrefix() -> Bool {
            for (prefix, kind) in linePrefixUnits where matches(prefix, at: index) {
                let start = index
                skipToLineEnd()
                add(start, kind)
                atLineStart = false
                return true
            }
            return false
        }

        mutating func scanComment() -> Bool {
            for (open, close) in blockCommentUnits where matches(open, at: index) {
                let start = index
                index += open.count
                var depth = 1
                while index < units.count {
                    if language.nestedBlockComments, matches(open, at: index) {
                        depth += 1
                        index += open.count
                        continue
                    }
                    if matches(close, at: index) {
                        depth -= 1
                        index += close.count
                        if depth == 0 { break }
                        continue
                    }
                    index += 1
                }
                add(start, .comment)
                return true
            }
            for prefix in lineCommentUnits where matches(prefix, at: index, caseInsensitive: language.caseInsensitive) {
                let start = index
                skipToLineEnd()
                add(start, .comment)
                return true
            }
            return false
        }

        mutating func scanString() -> Bool {
            for rule in stringUnits where matches(rule.open, at: index) {
                // A quote directly after an identifier character is an apostrophe (Rust lifetimes, English text).
                if rule.open == [0x27], isIdentifier(previous), language.id != "sql" { return false }
                let start = index
                index += rule.open.count
                while index < units.count {
                    let unit = units[index]
                    if let escape = rule.escape, unit == escape {
                        index += 2
                        continue
                    }
                    if matches(rule.close, at: index) {
                        index += rule.close.count
                        break
                    }
                    if !rule.multiline, unit == Self.newline || unit == Self.carriageReturn { break }
                    index += 1
                }
                index = min(index, units.count)
                add(start, .string)
                return true
            }
            return false
        }

        mutating func scanNumber() {
            let start = index
            if units[index] == 0x30, index + 1 < units.count, [0x78, 0x58, 0x62, 0x42, 0x6F, 0x4F].contains(units[index + 1]) {
                index += 2
                while index < units.count, isHexDigit(units[index]) || units[index] == 0x5F { index += 1 }
            } else {
                while index < units.count {
                    let unit = units[index]
                    if isDigit(unit) || unit == 0x5F || unit == 0x2E && index + 1 < units.count && isDigit(units[index + 1]) {
                        index += 1
                    } else if (unit == 0x65 || unit == 0x45), index + 1 < units.count,
                              isDigit(units[index + 1]) || ((units[index + 1] == 0x2B || units[index + 1] == 0x2D) && index + 2 < units.count && isDigit(units[index + 2])) {
                        index += 2
                    } else {
                        break
                    }
                }
            }
            // Suffixes (u, l, f, n, i32 …).
            while index < units.count, isIdentifier(units[index]), index - start < 64 { index += 1 }
            add(start, .number)
        }

        func isHexDigit(_ unit: UInt16) -> Bool {
            isDigit(unit) || (unit >= 0x41 && unit <= 0x46) || (unit >= 0x61 && unit <= 0x66)
        }

        mutating func classifyWord(_ start: Int) {
            let word = String(decoding: units[start..<index], as: UTF16.self)
            let key = language.caseInsensitive ? word.lowercased() : word
            if language.keywords.contains(key) {
                add(start, .keyword)
            } else if language.types.contains(key) {
                add(start, .type)
            } else if language.builtins.contains(key) {
                add(start, .builtin)
            } else if language.capitalizedAreTypes, units[start] >= 0x41 && units[start] <= 0x5A {
                add(start, .type)
            }
        }

        // MARK: Markup

        mutating func scanMarkup() -> Bool {
            if scanComment() { return true }
            let unit = units[index]
            if unit == 0x26 { // &entity;
                let start = index
                var cursor = index + 1
                while cursor < units.count, cursor - start < 12, isIdentifier(units[cursor]) || units[cursor] == 0x23 { cursor += 1 }
                if cursor < units.count, units[cursor] == 0x3B {
                    index = cursor + 1
                    add(start, .builtin)
                    return true
                }
                return false
            }
            guard unit == 0x3C else { return false } // <
            let start = index
            index += 1
            if index < units.count, units[index] == 0x2F || units[index] == 0x3F || units[index] == 0x21 { index += 1 }
            while index < units.count, isIdentifier(units[index]) || units[index] == 0x3A || units[index] == 0x2D || units[index] == 0x2E { index += 1 }
            add(start, .tag)
            // Attributes until the closing >.
            while index < units.count, units[index] != 0x3E {
                let current = units[index]
                if current == 0x22 || current == 0x27 {
                    let quoteStart = index
                    index += 1
                    while index < units.count, units[index] != current { index += 1 }
                    index = min(index + 1, units.count)
                    add(quoteStart, .string)
                } else if isIdentifierStart(current) {
                    let nameStart = index
                    while index < units.count, isIdentifier(units[index]) || units[index] == 0x3A || units[index] == 0x2D || units[index] == 0x2E { index += 1 }
                    add(nameStart, .attributeName)
                } else if current == 0x2F || current == 0x3F {
                    let slashStart = index
                    index += 1
                    add(slashStart, .tag)
                } else {
                    if current == Self.newline { atLineStart = true }
                    index += 1
                }
            }
            if index < units.count {
                let closeStart = index
                index += 1
                add(closeStart, .tag)
            }
            return true
        }
    }
}
