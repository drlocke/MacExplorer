import Foundation

/// What a text comparison ignores (CMP-007).
public struct TextComparisonOptions: Hashable, Codable, Sendable {
    /// Spaces and tabs: runs count as one, none count at the ends of a line.
    public var ignoresWhitespace: Bool
    /// Upper and lower case.
    public var ignoresCase: Bool
    /// The kind of line ending (LF, CRLF, CR).
    public var ignoresLineEndings: Bool

    /// Options; line endings are ignored by default.
    public init(ignoresWhitespace: Bool = false, ignoresCase: Bool = false, ignoresLineEndings: Bool = true) {
        self.ignoresWhitespace = ignoresWhitespace
        self.ignoresCase = ignoresCase
        self.ignoresLineEndings = ignoresLineEndings
    }
}

/// Two texts with aligned lines (CMP-006).
public struct TextComparison: Hashable, Sendable {
    /// A line ending.
    public enum LineEnding: String, Hashable, Sendable {
        /// The last line of a text without a final line break.
        case none = ""
        /// Unix and macOS.
        case lf = "\n"
        /// Windows.
        case crlf = "\r\n"
        /// Classic Mac OS.
        case cr = "\r"

        /// "LF", "CRLF", "CR"; `nil` for ``none``.
        public var name: String? {
            switch self {
            case .none: nil
            case .lf: "LF"
            case .crlf: "CRLF"
            case .cr: "CR"
            }
        }
    }

    /// A line.
    public struct Line: Hashable, Sendable {
        /// The text without its line ending.
        public var text: String
        /// The line ending.
        public var ending: LineEnding

        /// A line.
        public init(text: String, ending: LineEnding) {
            self.text = text
            self.ending = ending
        }
    }

    /// What a row shows.
    public enum RowKind: Hashable, Sendable {
        /// The same line on both sides (with the options).
        case same
        /// Two different lines that belong together.
        case changed
        /// A line only on the left.
        case onlyLeft
        /// A line only on the right.
        case onlyRight
    }

    /// One row: the line indices of both sides.
    public struct Row: Hashable, Sendable {
        /// What the row shows.
        public var kind: RowKind
        /// The index of the left line.
        public var left: Int?
        /// The index of the right line.
        public var right: Int?
    }

    /// The left lines.
    public let left: [Line]
    /// The right lines.
    public let right: [Line]
    /// The options used.
    public let options: TextComparisonOptions
    /// The aligned rows.
    public let rows: [Row]
    /// The differences: runs of rows that are not the same.
    public let differences: [Range<Int>]

    /// Compares two texts.
    public init(left: String, right: String, options: TextComparisonOptions = TextComparisonOptions()) {
        self.init(left: Self.lines(of: left), right: Self.lines(of: right), options: options)
    }

    /// Compares two texts that are already split into lines (another run with other options).
    public init(left: [Line], right: [Line], options: TextComparisonOptions) {
        self.left = left
        self.right = right
        self.options = options
        var identifiers: [String: Int] = [:]
        func identifier(_ line: Line) -> Int {
            let key = Self.key(line, options: options)
            if let known = identifiers[key] { return known }
            identifiers[key] = identifiers.count
            return identifiers.count - 1
        }
        let matches = SequenceAlignment.matches(left.map(identifier), right.map(identifier))
        var rows: [Row] = []
        rows.reserveCapacity(max(left.count, right.count))
        var next = (0, 0)
        for (l, r) in matches + [(left.count, right.count)] {
            rows += Self.pairUp(left, next.0 ..< l, right, next.1 ..< r)
            if l < left.count, r < right.count { rows.append(Row(kind: .same, left: l, right: r)) }
            next = (l + 1, r + 1)
        }
        self.rows = rows
        var differences: [Range<Int>] = []
        for (index, row) in rows.enumerated() where row.kind != .same {
            if let last = differences.last, last.upperBound == index {
                differences[differences.count - 1] = last.lowerBound ..< index + 1
            } else {
                differences.append(index ..< index + 1)
            }
        }
        self.differences = differences
    }

    /// The number of rows of a kind.
    public func count(of kind: RowKind) -> Int { rows.reduce(0) { $0 + ($1.kind == kind ? 1 : 0) } }

    /// The most frequent line ending of a side, `nil` for a text without line breaks.
    public func lineEnding(_ side: ComparisonSide) -> LineEnding? {
        var counts: [LineEnding: Int] = [:]
        for line in side == .left ? left : right where line.ending != .none { counts[line.ending, default: 0] += 1 }
        return counts.max { $0.value < $1.value }?.key
    }

    /// The text of a side of a row.
    public func text(of row: Row, side: ComparisonSide) -> String? {
        switch side {
        case .left: row.left.map { left[$0].text }
        case .right: row.right.map { right[$0].text }
        }
    }

    // MARK: Lines

    /// Splits a text into lines. A text that ends with a line break has no empty last line.
    public static func lines(of text: String) -> [Line] {
        var result: [Line] = []
        let units = Array(text.utf16)
        var start = 0
        var index = 0
        func slice(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        while index < units.count {
            switch units[index] {
            case 0x0A:
                result.append(Line(text: slice(start ..< index), ending: .lf))
                index += 1
                start = index
            case 0x0D:
                let isWindows = index + 1 < units.count && units[index + 1] == 0x0A
                result.append(Line(text: slice(start ..< index), ending: isWindows ? .crlf : .cr))
                index += isWindows ? 2 : 1
                start = index
            default:
                index += 1
            }
        }
        if start < units.count { result.append(Line(text: slice(start ..< units.count), ending: .none)) }
        return result
    }

    private static func key(_ line: Line, options: TextComparisonOptions) -> String {
        let key = normalized(line.text, options: options)
        // A missing final line break is a difference of its own kind only while endings count.
        return options.ignoresLineEndings ? key : key + line.ending.rawValue
    }

    static func normalized(_ text: String, options: TextComparisonOptions) -> String {
        var text = text
        if options.ignoresWhitespace { text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        if options.ignoresCase { text = text.lowercased() }
        return text
    }

    // MARK: Rows of a changed block

    /// The largest block (left × right lines) that is aligned by similarity.
    private static let similarityLimit = 4_000
    /// Lines at least this similar are shown next to each other.
    private static let similarityThreshold = 0.4

    /// The rows of a block without common lines: similar lines next to each other, the others
    /// alone. Large blocks are paired in order.
    private static func pairUp(_ left: [Line], _ l: Range<Int>, _ right: [Line], _ r: Range<Int>) -> [Row] {
        if l.isEmpty { return r.map { Row(kind: .onlyRight, left: nil, right: $0) } }
        if r.isEmpty { return l.map { Row(kind: .onlyLeft, left: $0, right: nil) } }
        let n = l.count, m = r.count
        guard n * m <= similarityLimit else {
            return (0 ..< max(n, m)).map { offset in
                let a = offset < n ? l.lowerBound + offset : nil, b = offset < m ? r.lowerBound + offset : nil
                return Row(kind: a == nil ? .onlyRight : (b == nil ? .onlyLeft : .changed), left: a, right: b)
            }
        }
        let leftWords = l.map { Set(tokens(of: left[$0].text)) }, rightWords = r.map { Set(tokens(of: right[$0].text)) }
        var score = [[Double]](repeating: [Double](repeating: 0, count: m + 1), count: n + 1)
        var similar = [[Double]](repeating: [Double](repeating: 0, count: m), count: n)
        for a in stride(from: n - 1, through: 0, by: -1) {
            for b in stride(from: m - 1, through: 0, by: -1) {
                let similarity = Self.similarity(leftWords[a], rightWords[b])
                similar[a][b] = similarity
                let paired = similarity >= similarityThreshold ? score[a + 1][b + 1] + similarity : -1
                score[a][b] = max(score[a + 1][b], score[a][b + 1], paired)
            }
        }
        var rows: [Row] = []
        var a = 0, b = 0
        while a < n || b < m {
            if a < n, b < m, similar[a][b] >= similarityThreshold, score[a][b] == score[a + 1][b + 1] + similar[a][b] {
                rows.append(Row(kind: .changed, left: l.lowerBound + a, right: r.lowerBound + b))
                a += 1
                b += 1
            } else if a < n, b == m || score[a][b] == score[a + 1][b] {
                rows.append(Row(kind: .onlyLeft, left: l.lowerBound + a, right: nil))
                a += 1
            } else {
                rows.append(Row(kind: .onlyRight, left: nil, right: r.lowerBound + b))
                b += 1
            }
        }
        return rows
    }

    private static func similarity(_ a: Set<Substring>, _ b: Set<Substring>) -> Double {
        // Two empty or blank lines belong together.
        if a.isEmpty, b.isEmpty { return 1 }
        return 2 * Double(a.intersection(b).count) / Double(a.count + b.count)
    }

    // MARK: Changes inside a line

    /// The changed parts of a ``RowKind/changed`` row as UTF-16 ranges of both texts.
    public func changes(in row: Row) -> (left: [NSRange], right: [NSRange]) {
        guard row.kind == .changed, let l = row.left, let r = row.right else { return ([], []) }
        return Self.changes(from: left[l].text, to: right[r].text, options: options)
    }

    /// The longest line whose words are compared one by one.
    private static let inlineLimit = 20_000

    static func changes(from left: String, to right: String, options: TextComparisonOptions) -> (left: [NSRange], right: [NSRange]) {
        guard left.utf16.count <= inlineLimit, right.utf16.count <= inlineLimit else {
            return ([NSRange(location: 0, length: left.utf16.count)], [NSRange(location: 0, length: right.utf16.count)])
        }
        let leftParts = parts(of: left), rightParts = parts(of: right)
        var identifiers: [String: Int] = [:]
        func identifier(_ part: Substring) -> Int {
            var key = String(part)
            if options.ignoresWhitespace, part.first?.isWhitespace == true { key = " " }
            if options.ignoresCase { key = key.lowercased() }
            if let known = identifiers[key] { return known }
            identifiers[key] = identifiers.count
            return identifiers.count - 1
        }
        let matches = SequenceAlignment.matches(leftParts.map(identifier), rightParts.map(identifier))
        func ranges(_ parts: [Substring], in text: String, matched: Set<Int>) -> [NSRange] {
            var result: [NSRange] = []
            for (index, part) in parts.enumerated() where !matched.contains(index) {
                if options.ignoresWhitespace, part.first?.isWhitespace == true { continue }
                let range = NSRange(part.startIndex ..< part.endIndex, in: text)
                if let last = result.last, NSMaxRange(last) == range.location {
                    result[result.count - 1].length += range.length
                } else {
                    result.append(range)
                }
            }
            return result
        }
        return (ranges(leftParts, in: left, matched: Set(matches.map(\.0))), ranges(rightParts, in: right, matched: Set(matches.map(\.1))))
    }

    /// The words of a line, for the similarity of two lines.
    private static func tokens(of text: String) -> [Substring] {
        parts(of: text).filter { $0.first?.isWhitespace == false }
    }

    /// Splits a line into words, runs of white space and single other characters.
    private static func parts(of text: String) -> [Substring] {
        enum Class { case word, space, other }
        func kind(_ character: Character) -> Class {
            if character.isLetter || character.isNumber || character == "_" { return .word }
            return character.isWhitespace ? .space : .other
        }
        var result: [Substring] = []
        var start = text.startIndex
        var current: Class?
        var index = text.startIndex
        while index < text.endIndex {
            let next = kind(text[index])
            if let current, current != next || current == .other {
                result.append(text[start ..< index])
                start = index
            }
            current = next
            index = text.index(after: index)
        }
        if start < text.endIndex { result.append(text[start...]) }
        return result
    }
}
