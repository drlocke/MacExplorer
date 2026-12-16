import CoreFoundation
import ExplorerCore
import Foundation

/// One row of the JSON, property list and XML outlines (PANE-091).
public struct StructuredNode: Sendable, Hashable {
    /// The value classes of the outlines.
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case object
        case dictionary
        case array
        case string
        case number
        case integer
        case real
        case boolean
        case null
        case date
        case data
        case element
        case attribute
        case text

        /// The localized type column ("String", "Number" / „Zeichenfolge“, „Zahl“).
        public var label: String {
            switch self {
            case .object: loc("preview.structured.type.object")
            case .dictionary: loc("preview.structured.type.dictionary")
            case .array: loc("preview.structured.type.array")
            case .string: loc("preview.structured.type.string")
            case .number, .integer, .real: loc("preview.structured.type.number")
            case .boolean: loc("preview.structured.type.boolean")
            case .null: loc("preview.structured.type.null")
            case .date: loc("preview.structured.type.date")
            case .data: loc("preview.structured.type.data")
            case .element: loc("preview.structured.type.element")
            case .attribute: loc("preview.structured.type.attribute")
            case .text: loc("preview.structured.type.text")
            }
        }

        /// Whether the node has children.
        public var isContainer: Bool { self == .object || self == .dictionary || self == .array || self == .element }
    }

    /// The key, array index or element name.
    public var key: String
    public var kind: Kind
    /// The displayed value of scalars; containers show their child count.
    public var value: String
    public var children: [StructuredNode]

    public init(key: String, kind: Kind, value: String = "", children: [StructuredNode] = []) {
        self.key = key
        self.kind = kind
        self.value = value
        self.children = children
    }

    /// The child with a key.
    public func child(_ key: String) -> StructuredNode? { children.first { $0.key == key } }

    /// The number of nodes in the tree (for limits).
    public var nodeCount: Int { 1 + children.reduce(0) { $0 + $1.nodeCount } }

    /// The deepest nesting the outlines show. Parsing, outlining and printing recurse per level,
    /// and worker and cooperative threads have 512 KB stacks, so deeper documents are rejected
    /// (JSON) or cut off (property lists, XML) instead of overflowing the stack.
    public static let maximumDepth = 100
}

// MARK: - JSON

/// An order-preserving JSON value (the outline and "Format" keep the file's key order, which
/// `JSONSerialization` does not).
public indirect enum JSONValue: Sendable, Hashable {
    case object([JSONMember])
    case array([JSONValue])
    case string(String)
    /// The number literal exactly as written.
    case number(String)
    case bool(Bool)
    case null
}

/// A key–value pair of a JSON object.
public struct JSONMember: Sendable, Hashable {
    public var key: String
    public var value: JSONValue

    public init(key: String, value: JSONValue) {
        self.key = key
        self.value = value
    }
}

/// A strict RFC 8259 parser that also accepts `//` and `/* */` comments and trailing commas
/// (JSONC files), preserving key order.
public struct JSONDocumentParser {
    public enum ParseError: Error, Sendable, Hashable {
        case unexpectedEnd
        case unexpectedCharacter(offset: Int)
        case invalidNumber(offset: Int)
        case invalidEscape(offset: Int)
        case tooDeep
    }

    /// The deepest nesting accepted (see ``StructuredNode/maximumDepth``).
    public static let maximumDepth = StructuredNode.maximumDepth

    private let bytes: [UInt8]
    private var index = 0

    public init(data: Data) { bytes = [UInt8](data) }

    /// Parses a complete document.
    public static func parse(_ data: Data) throws(ParseError) -> JSONValue {
        var parser = JSONDocumentParser(data: data)
        if parser.bytes.starts(with: [0xEF, 0xBB, 0xBF]) { parser.index = 3 }
        let value = try parser.parseValue(depth: 0)
        try parser.skipWhitespace()
        guard parser.index == parser.bytes.count else { throw .unexpectedCharacter(offset: parser.index) }
        return value
    }

    private mutating func skipWhitespace() throws(ParseError) {
        while index < bytes.count {
            switch bytes[index] {
            case 0x20, 0x09, 0x0A, 0x0D:
                index += 1
            case 0x2F where index + 1 < bytes.count && bytes[index + 1] == 0x2F:
                while index < bytes.count, bytes[index] != 0x0A { index += 1 }
            case 0x2F where index + 1 < bytes.count && bytes[index + 1] == 0x2A:
                index += 2
                while index + 1 < bytes.count, !(bytes[index] == 0x2A && bytes[index + 1] == 0x2F) { index += 1 }
                guard index + 1 < bytes.count else { throw .unexpectedEnd }
                index += 2
            default:
                return
            }
        }
    }

    private mutating func parseValue(depth: Int) throws(ParseError) -> JSONValue {
        guard depth < Self.maximumDepth else { throw .tooDeep }
        try skipWhitespace()
        guard index < bytes.count else { throw .unexpectedEnd }
        switch bytes[index] {
        case 0x7B: return try parseObject(depth: depth)
        case 0x5B: return try parseArray(depth: depth)
        case 0x22: return .string(try parseString())
        case 0x74: try expect("true"); return .bool(true)
        case 0x66: try expect("false"); return .bool(false)
        case 0x6E: try expect("null"); return .null
        case 0x2D, 0x30...0x39: return .number(try parseNumber())
        default: throw .unexpectedCharacter(offset: index)
        }
    }

    private mutating func expect(_ literal: String) throws(ParseError) {
        let pattern = Array(literal.utf8)
        guard index + pattern.count <= bytes.count, Array(bytes[index..<index + pattern.count]) == pattern else {
            throw .unexpectedCharacter(offset: index)
        }
        index += pattern.count
    }

    private mutating func parseObject(depth: Int) throws(ParseError) -> JSONValue {
        index += 1
        var members: [JSONMember] = []
        try skipWhitespace()
        if index < bytes.count, bytes[index] == 0x7D {
            index += 1
            return .object(members)
        }
        while true {
            try skipWhitespace()
            guard index < bytes.count else { throw .unexpectedEnd }
            if bytes[index] == 0x7D, !members.isEmpty { // trailing comma
                index += 1
                return .object(members)
            }
            guard bytes[index] == 0x22 else { throw .unexpectedCharacter(offset: index) }
            let key = try parseString()
            try skipWhitespace()
            guard index < bytes.count, bytes[index] == 0x3A else { throw index < bytes.count ? .unexpectedCharacter(offset: index) : .unexpectedEnd }
            index += 1
            let value = try parseValue(depth: depth + 1)
            members.append(JSONMember(key: key, value: value))
            try skipWhitespace()
            guard index < bytes.count else { throw .unexpectedEnd }
            if bytes[index] == 0x2C {
                index += 1
                continue
            }
            guard bytes[index] == 0x7D else { throw .unexpectedCharacter(offset: index) }
            index += 1
            return .object(members)
        }
    }

    private mutating func parseArray(depth: Int) throws(ParseError) -> JSONValue {
        index += 1
        var values: [JSONValue] = []
        try skipWhitespace()
        if index < bytes.count, bytes[index] == 0x5D {
            index += 1
            return .array(values)
        }
        while true {
            try skipWhitespace()
            guard index < bytes.count else { throw .unexpectedEnd }
            if bytes[index] == 0x5D, !values.isEmpty {
                index += 1
                return .array(values)
            }
            values.append(try parseValue(depth: depth + 1))
            try skipWhitespace()
            guard index < bytes.count else { throw .unexpectedEnd }
            if bytes[index] == 0x2C {
                index += 1
                continue
            }
            guard bytes[index] == 0x5D else { throw .unexpectedCharacter(offset: index) }
            index += 1
            return .array(values)
        }
    }

    private mutating func parseString() throws(ParseError) -> String {
        index += 1
        var scalars = String.UnicodeScalarView()
        var run: [UInt8] = []
        func flush(_ run: inout [UInt8], into scalars: inout String.UnicodeScalarView) {
            guard !run.isEmpty else { return }
            scalars.append(contentsOf: String(decoding: run, as: UTF8.self).unicodeScalars)
            run.removeAll(keepingCapacity: true)
        }
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x22 {
                index += 1
                flush(&run, into: &scalars)
                return String(scalars)
            }
            if byte == 0x5C {
                flush(&run, into: &scalars)
                guard index + 1 < bytes.count else { throw .unexpectedEnd }
                let escape = bytes[index + 1]
                index += 2
                switch escape {
                case 0x22: scalars.append("\"")
                case 0x5C: scalars.append("\\")
                case 0x2F: scalars.append("/")
                case 0x62: scalars.append("\u{08}")
                case 0x66: scalars.append("\u{0C}")
                case 0x6E: scalars.append("\n")
                case 0x72: scalars.append("\r")
                case 0x74: scalars.append("\t")
                case 0x75:
                    var code = try hex4()
                    if (0xD800...0xDBFF).contains(code), index + 1 < bytes.count, bytes[index] == 0x5C, bytes[index + 1] == 0x75 {
                        index += 2
                        let low = try hex4()
                        if (0xDC00...0xDFFF).contains(low) { code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00) }
                    }
                    scalars.append(Unicode.Scalar(code) ?? "\u{FFFD}")
                default:
                    throw .invalidEscape(offset: index - 1)
                }
                continue
            }
            run.append(byte)
            index += 1
        }
        throw .unexpectedEnd
    }

    private mutating func hex4() throws(ParseError) -> UInt32 {
        guard index + 4 <= bytes.count else { throw .unexpectedEnd }
        var value: UInt32 = 0
        for byte in bytes[index..<index + 4] {
            value <<= 4
            switch byte {
            case 0x30...0x39: value |= UInt32(byte - 0x30)
            case 0x41...0x46: value |= UInt32(byte - 0x37)
            case 0x61...0x66: value |= UInt32(byte - 0x57)
            default: throw .invalidEscape(offset: index)
            }
        }
        index += 4
        return value
    }

    private mutating func parseNumber() throws(ParseError) -> String {
        let start = index
        if bytes[index] == 0x2D { index += 1 }
        guard index < bytes.count, (0x30...0x39).contains(bytes[index]) else { throw .invalidNumber(offset: start) }
        while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
        if index < bytes.count, bytes[index] == 0x2E {
            index += 1
            guard index < bytes.count, (0x30...0x39).contains(bytes[index]) else { throw .invalidNumber(offset: start) }
            while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
        }
        if index < bytes.count, bytes[index] == 0x65 || bytes[index] == 0x45 {
            index += 1
            if index < bytes.count, bytes[index] == 0x2B || bytes[index] == 0x2D { index += 1 }
            guard index < bytes.count, (0x30...0x39).contains(bytes[index]) else { throw .invalidNumber(offset: start) }
            while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
        }
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }
}

extension JSONValue {
    /// The outline node of the value (PANE-091: a collapsible tree).
    public func node(key: String) -> StructuredNode {
        switch self {
        case .object(let members):
            return StructuredNode(key: key, kind: .object, value: loc("preview.structured.count \(members.count)"),
                                  children: members.map { $0.value.node(key: $0.key) })
        case .array(let values):
            return StructuredNode(key: key, kind: .array, value: loc("preview.structured.count \(values.count)"),
                                  children: values.enumerated().map { $0.element.node(key: String($0.offset)) })
        case .string(let text): return StructuredNode(key: key, kind: .string, value: text)
        case .number(let literal): return StructuredNode(key: key, kind: .number, value: literal)
        case .bool(let flag): return StructuredNode(key: key, kind: .boolean, value: flag ? "true" : "false")
        case .null: return StructuredNode(key: key, kind: .null, value: "null")
        }
    }

    /// The value pretty-printed with two-space indentation in its original key order ("Format",
    /// PANE-083).
    public func prettyPrinted() -> String {
        var output = ""
        write(into: &output, indent: 0)
        output.append("\n")
        return output
    }

    private func write(into output: inout String, indent: Int) {
        let padding = String(repeating: "  ", count: indent + 1)
        let closing = String(repeating: "  ", count: indent)
        switch self {
        case .object(let members):
            guard !members.isEmpty else { output.append("{}"); return }
            output.append("{\n")
            for (offset, member) in members.enumerated() {
                output.append(padding)
                output.append(Self.quoted(member.key))
                output.append(": ")
                member.value.write(into: &output, indent: indent + 1)
                output.append(offset == members.count - 1 ? "\n" : ",\n")
            }
            output.append(closing + "}")
        case .array(let values):
            guard !values.isEmpty else { output.append("[]"); return }
            output.append("[\n")
            for (offset, value) in values.enumerated() {
                output.append(padding)
                value.write(into: &output, indent: indent + 1)
                output.append(offset == values.count - 1 ? "\n" : ",\n")
            }
            output.append(closing + "]")
        case .string(let text): output.append(Self.quoted(text))
        case .number(let literal): output.append(literal)
        case .bool(let flag): output.append(flag ? "true" : "false")
        case .null: output.append("null")
        }
    }

    static func quoted(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result.append("\\\"")
            case "\\": result.append("\\\\")
            case "\n": result.append("\\n")
            case "\r": result.append("\\r")
            case "\t": result.append("\\t")
            case "\u{08}": result.append("\\b")
            case "\u{0C}": result.append("\\f")
            default:
                if scalar.value < 0x20 {
                    result.append(String(format: "\\u%04x", scalar.value))
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        result.append("\"")
        return result
    }
}

// MARK: - Property lists

/// Outlines of XML and binary property lists (PANE-091). Dictionary keys are listed in
/// natural order, so an XML and a binary plist with the same content give identical outlines.
public enum PropertyListOutline {
    /// The outline of property list data; throws when the data is not a property list.
    public static func outline(of data: Data, locale: Locale = LocalizationOverride.formattingLocale) throws -> StructuredNode {
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return node(for: object, key: loc("preview.structured.root"), locale: locale, depth: 0)
    }

    /// Whether data starts like a property list (binary `bplist` or an XML plist).
    public static func looksLikePropertyList(_ data: Data) -> Bool {
        if data.starts(with: Array("bplist".utf8)) { return true }
        let head = String(decoding: data.prefix(512), as: UTF8.self)
        return head.contains("<plist") || head.contains("-//Apple//DTD PLIST")
    }

    /// The node of one value; containers below ``StructuredNode/maximumDepth`` keep their count
    /// but list no children.
    static func node(for object: Any, key: String, locale: Locale, depth: Int) -> StructuredNode {
        let descends = depth < StructuredNode.maximumDepth
        switch object {
        case let dictionary as [String: Any]:
            let compare = NaturalCompare(locale: locale)
            let keys = descends ? dictionary.keys.sorted { compare.compare($0, $1) == .orderedAscending } : []
            return StructuredNode(key: key, kind: .dictionary, value: loc("preview.structured.count \(dictionary.count)"),
                                  children: keys.map { node(for: dictionary[$0] as Any, key: $0, locale: locale, depth: depth + 1) })
        case let array as [Any]:
            let children = descends ? array.enumerated().map { node(for: $0.element, key: String($0.offset), locale: locale, depth: depth + 1) } : []
            return StructuredNode(key: key, kind: .array, value: loc("preview.structured.count \(array.count)"), children: children)
        case let string as String:
            return StructuredNode(key: key, kind: .string, value: string)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return StructuredNode(key: key, kind: .boolean, value: number.boolValue ? loc("preview.structured.true") : loc("preview.structured.false"))
            }
            if CFNumberIsFloatType(number) {
                return StructuredNode(key: key, kind: .real, value: number.doubleValue.formatted(.number.locale(locale).grouping(.never)))
            }
            return StructuredNode(key: key, kind: .integer, value: number.int64Value.formatted(.number.locale(locale).grouping(.never)))
        case let date as Date:
            return StructuredNode(key: key, kind: .date, value: date.formatted(Date.FormatStyle(date: .numeric, time: .standard).locale(locale)))
        case let data as Data:
            let hex = data.prefix(24).map { String(format: "%02x", $0) }.joined()
            let suffix = data.count > 24 ? "…" : ""
            let bytes = loc("preview.structured.bytes \(data.count)")
            return StructuredNode(key: key, kind: .data, value: "\(bytes) <\(hex)\(suffix)>")
        default:
            return StructuredNode(key: key, kind: .string, value: String(describing: object))
        }
    }
}

// MARK: - XML

/// The outline of an XML document (PANE-091): elements with their attributes and text.
public enum XMLOutline {
    /// The number of nodes shown at most.
    public static let nodeLimit = 50_000

    /// The outline of XML data; throws when the data is not well-formed.
    public static func outline(of data: Data) throws -> StructuredNode {
        let document = try XMLDocument(data: data, options: [.nodePreserveCDATA])
        guard let root = document.rootElement() else { throw ExplorerError(.corrupt) }
        var budget = nodeLimit
        return node(for: root, budget: &budget, depth: 0)
    }

    /// The document pretty-printed ("Format", PANE-083).
    public static func prettyPrinted(_ data: Data) throws -> String {
        let document = try XMLDocument(data: data, options: [.nodePreserveCDATA, .nodePreserveWhitespace])
        return String(decoding: document.xmlData(options: [.nodePrettyPrint]), as: UTF8.self)
    }

    /// The node of one element; elements below ``StructuredNode/maximumDepth`` list no child
    /// elements.
    static func node(for element: XMLElement, budget: inout Int, depth: Int) -> StructuredNode {
        budget -= 1
        var children: [StructuredNode] = []
        for attribute in element.attributes ?? [] {
            children.append(StructuredNode(key: "@" + (attribute.name ?? ""), kind: .attribute, value: attribute.stringValue ?? ""))
        }
        var text = ""
        for child in element.children ?? [] {
            guard budget > 0 else { break }
            switch child.kind {
            case .element:
                if depth < StructuredNode.maximumDepth, let childElement = child as? XMLElement {
                    children.append(node(for: childElement, budget: &budget, depth: depth + 1))
                }
            case .text:
                let value = (child.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { text += text.isEmpty ? value : " " + value }
            default:
                break
            }
        }
        let hasElementChildren = children.contains { $0.kind == .element }
        if hasElementChildren, !text.isEmpty {
            children.append(StructuredNode(key: "#text", kind: .text, value: text))
            text = ""
        }
        return StructuredNode(key: element.name ?? "", kind: .element, value: text, children: children)
    }
}

// MARK: - CSV

/// A delimited table (PANE-091).
public struct DelimitedTable: Sendable, Hashable {
    public var delimiter: Character
    /// The rows (the first may be the header).
    public var rows: [[String]]
    /// The number of columns (the widest row).
    public var columnCount: Int
    /// More rows exist than were read ("Showing the first 10,000 rows.").
    public var isTruncated: Bool
}

/// RFC 4180 parsing with delimiter detection (comma, semicolon, tab).
public enum DelimitedTextParser {
    /// The candidate delimiters, in tie-break order.
    public static let candidates: [Character] = [",", ";", "\t", "|"]

    /// Detects the delimiter from the first lines (outside quotes): the candidate that occurs the
    /// same number of times on most lines, preferring higher counts.
    public static func detectDelimiter(in text: String, fileExtension: String = "") -> Character {
        if fileExtension == "tsv" || fileExtension == "tab" { return "\t" }
        let sample = sampleLines(text, count: 20)
        var best: (Character, Int, Int) = (",", 0, 0)
        for candidate in candidates {
            let counts = sample.map { countOutsideQuotes(candidate, in: $0) }.filter { $0 > 0 }
            guard !counts.isEmpty else { continue }
            let mode = Dictionary(grouping: counts, by: { $0 }).max { $0.value.count < $1.value.count || ($0.value.count == $1.value.count && $0.key < $1.key) }
            guard let mode else { continue }
            let consistency = mode.value.count
            if consistency > best.1 || (consistency == best.1 && mode.key > best.2) { best = (candidate, consistency, mode.key) }
        }
        return best.0
    }

    /// Parses up to `rowLimit` rows.
    public static func parse(_ text: String, delimiter: Character? = nil, fileExtension: String = "", rowLimit: Int = 10_000) -> DelimitedTable {
        let separator = delimiter ?? detectDelimiter(in: text, fileExtension: fileExtension)
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var fieldStarted = false
        var truncated = false
        var iterator = text.makeIterator()
        var pending: Character?
        func next() -> Character? {
            if let value = pending {
                pending = nil
                return value
            }
            return iterator.next()
        }
        while let character = next() {
            if inQuotes {
                if character == "\"" {
                    if let following = next() {
                        if following == "\"" {
                            field.append("\"")
                        } else {
                            inQuotes = false
                            pending = following
                        }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
                continue
            }
            if character == "\"", !fieldStarted {
                inQuotes = true
                fieldStarted = true
            } else if character == separator {
                row.append(field)
                field = ""
                fieldStarted = false
            } else if character == "\n" || character == "\r\n" || character == "\r" {
                row.append(field)
                field = ""
                fieldStarted = false
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
                if rows.count >= rowLimit {
                    truncated = true
                    break
                }
            } else {
                field.append(character)
                fieldStarted = true
            }
        }
        if !truncated, fieldStarted || !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        if truncated {
            // Anything but whitespace after the limit means more rows exist.
            var rest = false
            while let character = next() {
                if !character.isWhitespace { rest = true; break }
            }
            truncated = rest
        }
        return DelimitedTable(delimiter: separator, rows: rows, columnCount: rows.map(\.count).max() ?? 0, isTruncated: truncated)
    }

    static func sampleLines(_ text: String, count: Int) -> [Substring] {
        var lines: [Substring] = []
        var start = text.startIndex
        var index = text.startIndex
        while index < text.endIndex, lines.count < count {
            if text[index] == "\n" || text[index] == "\r\n" || text[index] == "\r" {
                lines.append(text[start..<index])
                start = text.index(after: index)
            }
            index = text.index(after: index)
        }
        if lines.count < count, start < text.endIndex { lines.append(text[start...]) }
        return lines
    }

    static func countOutsideQuotes(_ delimiter: Character, in line: Substring) -> Int {
        var count = 0
        var inQuotes = false
        for character in line {
            if character == "\"" { inQuotes.toggle() } else if character == delimiter, !inQuotes { count += 1 }
        }
        return count
    }
}
