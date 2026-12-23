import ExplorerCore
import Foundation

/// A small forward-only XML reader for the parts of a 3MF package.
///
/// A model part is one flat list of up to millions of `vertex` and `triangle` elements, for which
/// `XMLParser` creates a dictionary of strings each. This scanner works on the bytes and hands out
/// ranges. It knows no entities beyond the predefined ones and refuses document type
/// declarations (3MF forbids them), so a file can neither expand entities nor name other files.
struct ModelXMLScanner {
    enum Event {
        case start
        case end
    }

    private struct Attribute {
        /// The name without its namespace prefix.
        var name: Range<Int>
        var value: Range<Int>
    }

    let bytes: UnsafeBufferPointer<UInt8>
    private var position = 0
    private var depth = 0
    private var pendingEnd = false
    /// The name of the current element without its namespace prefix.
    private var name: Range<Int> = 0..<0
    private var attributes: [Attribute] = []
    private var sawElement = false

    init(_ bytes: UnsafeBufferPointer<UInt8>) {
        self.bytes = bytes
        attributes.reserveCapacity(16)
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { position = 3 }
    }

    /// The next start or end tag; `nil` after the root element was closed. An empty element
    /// (`<a/>`) gives both events. Throws ``ModelFileError/damaged`` for malformed or cut-off XML.
    mutating func next() throws(ModelFileError) -> Event? {
        if pendingEnd {
            pendingEnd = false
            depth -= 1
            return .end
        }
        while true {
            if sawElement, depth == 0 { return nil }
            while position < bytes.count, bytes[position] != 0x3C { position += 1 }
            guard position + 1 < bytes.count else { throw .damaged }
            position += 1
            switch bytes[position] {
            case 0x3F: // <?…?>
                try skip(past: "?>")
            case 0x21: // <!
                if hasPrefix("!--") {
                    position += 3
                    try skip(past: "-->")
                } else if hasPrefix("![CDATA[") {
                    try skip(past: "]]>")
                } else {
                    throw .damaged
                }
            case 0x2F: // </
                position += 1
                name = try scanName()
                skipSpace()
                guard position < bytes.count, bytes[position] == 0x3E, depth > 0 else { throw .damaged }
                position += 1
                depth -= 1
                return .end
            default:
                name = try scanName()
                try scanAttributes()
                depth += 1
                sawElement = true
                return .start
            }
        }
    }

    /// Whether the current element has this local name.
    func isElement(_ word: StaticString) -> Bool { matches(name, word) }

    /// The text of an attribute with the predefined entities resolved.
    func string(_ attribute: StaticString) -> String? {
        guard let range = value(attribute) else { return nil }
        let text = String(decoding: bytes[range], as: UTF8.self)
        guard text.contains("&") else { return text }
        return text.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// A number attribute; `nil` when it is missing or no finite number.
    func number(_ attribute: StaticString) -> Double? {
        value(attribute).flatMap { ModelByteScanner.number(bytes, $0) }
    }

    /// An unsigned integer attribute (indices, object numbers).
    func integer(_ attribute: StaticString) -> UInt32? {
        guard let range = value(attribute), !range.isEmpty, range.count <= 10 else { return nil }
        var result: UInt64 = 0
        for index in range {
            guard bytes[index] >= 0x30, bytes[index] <= 0x39 else { return nil }
            result = result * 10 + UInt64(bytes[index] - 0x30)
        }
        return UInt32(exactly: result)
    }

    /// The numbers of a space-separated list attribute; `nil` when it is missing.
    func numbers(_ attribute: StaticString) throws(ModelFileError) -> [Double]? {
        guard let range = value(attribute) else { return nil }
        var scanner = ModelByteScanner(bytes, range: range)
        var result: [Double] = []
        while let token = scanner.nextToken() {
            guard result.count < 64, let number = ModelByteScanner.number(bytes, token) else { throw .damaged }
            result.append(number)
        }
        return result
    }

    // MARK: - Bytes

    private func value(_ attribute: StaticString) -> Range<Int>? {
        for candidate in attributes where matches(candidate.name, attribute) { return candidate.value }
        return nil
    }

    private func matches(_ range: Range<Int>, _ word: StaticString) -> Bool {
        guard range.count == word.utf8CodeUnitCount else { return false }
        for offset in 0..<range.count where bytes[range.lowerBound + offset] != word.utf8Start[offset] { return false }
        return true
    }

    private func hasPrefix(_ word: StaticString) -> Bool {
        let length = word.utf8CodeUnitCount
        return position + length <= bytes.count && matches(position..<position + length, word)
    }

    private mutating func skip(past word: StaticString) throws(ModelFileError) {
        while position < bytes.count {
            if hasPrefix(word) {
                position += word.utf8CodeUnitCount
                return
            }
            position += 1
        }
        throw .damaged
    }

    @inline(__always)
    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D }

    private mutating func skipSpace() {
        while position < bytes.count, Self.isSpace(bytes[position]) { position += 1 }
    }

    /// The local part of the name at the position.
    private mutating func scanName() throws(ModelFileError) -> Range<Int> {
        var start = position
        while position < bytes.count {
            let byte = bytes[position]
            if Self.isSpace(byte) || byte == 0x3E || byte == 0x2F || byte == 0x3D { break }
            if byte == 0x3C || byte == 0x22 || byte == 0x27 { throw .damaged }
            position += 1
            if byte == 0x3A { start = position }
        }
        guard position > start, position < bytes.count else { throw .damaged }
        return start..<position
    }

    private mutating func scanAttributes() throws(ModelFileError) {
        attributes.removeAll(keepingCapacity: true)
        while true {
            skipSpace()
            guard position < bytes.count else { throw .damaged }
            if bytes[position] == 0x3E {
                position += 1
                return
            }
            if bytes[position] == 0x2F {
                guard position + 1 < bytes.count, bytes[position + 1] == 0x3E else { throw .damaged }
                position += 2
                pendingEnd = true
                return
            }
            let attribute = try scanName()
            skipSpace()
            guard position < bytes.count, bytes[position] == 0x3D else { throw .damaged }
            position += 1
            skipSpace()
            guard position < bytes.count, bytes[position] == 0x22 || bytes[position] == 0x27 else { throw .damaged }
            let quote = bytes[position]
            position += 1
            let start = position
            while position < bytes.count, bytes[position] != quote {
                if bytes[position] == 0x3C { throw .damaged }
                position += 1
            }
            guard position < bytes.count else { throw .damaged }
            guard attributes.count < 256 else { throw .damaged }
            attributes.append(Attribute(name: attribute, value: start..<position))
            position += 1
        }
    }
}
