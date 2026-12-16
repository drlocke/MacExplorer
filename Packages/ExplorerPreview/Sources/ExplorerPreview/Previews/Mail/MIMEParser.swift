import CoreFoundation
import Foundation

/// One MIME entity (RFC 2045/2046): headers, the decoded body and, for multiparts, the parts.
public struct MIMEPart: Sendable, Hashable {
    /// The header fields in file order (names as written, values unfolded but not decoded).
    public var headers: [MIMEHeader]
    /// `type/subtype`, lowercased ("text/plain" by default, RFC 2045 §5.2).
    public var contentType: String
    /// The Content-Type parameters, keys lowercased (RFC 2231 continuations joined).
    public var parameters: [String: String]
    /// The body after transfer decoding (base64, quoted-printable).
    public var body: Data
    /// The parts of a multipart entity.
    public var parts: [MIMEPart]

    /// The first value of a header (case-insensitive name).
    public func header(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    /// The header decoded with RFC 2047 encoded words.
    public func decodedHeader(_ name: String) -> String? { header(name).map(MIMEParser.decodeEncodedWords) }

    /// Whether the entity is a multipart.
    public var isMultipart: Bool { contentType.hasPrefix("multipart/") }

    /// The Content-Disposition type ("attachment", "inline"), lowercased.
    public var disposition: String? {
        header("Content-Disposition").map { MIMEParser.parseValueAndParameters($0).value.lowercased() }
    }

    /// The file name from Content-Disposition `filename` or Content-Type `name`.
    public var fileName: String? {
        if let value = header("Content-Disposition") {
            let parameters = MIMEParser.parseValueAndParameters(value).parameters
            if let name = parameters["filename"], !name.isEmpty { return MIMEParser.decodeEncodedWords(name) }
        }
        return parameters["name"].map(MIMEParser.decodeEncodedWords)
    }

    /// The Content-ID without angle brackets.
    public var contentID: String? {
        header("Content-ID").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t")) }
    }

    /// The Content-Location (MHT resources).
    public var contentLocation: String? { header("Content-Location")?.trimmingCharacters(in: .whitespaces) }

    /// The body decoded as text with the declared charset (UTF-8, then Windows-1252 fallback).
    public var text: String {
        MIMEParser.decodeText(body, charset: parameters["charset"])
    }

    /// Every leaf entity in depth-first order.
    public var leaves: [MIMEPart] { isMultipart ? parts.flatMap(\.leaves) : [self] }
}

/// A header field.
public struct MIMEHeader: Sendable, Hashable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

/// An own MIME parser for mail previews and MHT archives (PANE-086, PANE-089).
public enum MIMEParser {
    /// The deepest multipart nesting accepted.
    public static let maximumDepth = 32

    /// Parses a message or entity.
    public static func parse(_ data: Data) -> MIMEPart { parse([UInt8](data)[...], depth: 0) }

    static func parse(_ bytes: ArraySlice<UInt8>, depth: Int) -> MIMEPart {
        let (headerBytes, bodyBytes) = splitHeader(bytes)
        let headers = parseHeaders(headerBytes)
        let typeHeader = headers.first { $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame }?.value ?? "text/plain"
        let (type, parameters) = parseValueAndParameters(typeHeader)
        let contentType = type.isEmpty ? "text/plain" : type.lowercased()
        let encoding = headers.first { $0.name.caseInsensitiveCompare("Content-Transfer-Encoding") == .orderedSame }?.value
            .trimmingCharacters(in: .whitespaces).lowercased()
        if contentType.hasPrefix("multipart/"), let boundary = parameters["boundary"], !boundary.isEmpty, depth < maximumDepth {
            let parts = splitMultipart(bodyBytes, boundary: boundary).map { parse($0, depth: depth + 1) }
            return MIMEPart(headers: headers, contentType: contentType, parameters: parameters, body: Data(), parts: parts)
        }
        let body: Data
        switch encoding {
        case "base64": body = decodeBase64(bodyBytes)
        case "quoted-printable": body = decodeQuotedPrintable(bodyBytes)
        default: body = Data(bodyBytes)
        }
        if contentType == "message/rfc822", depth < maximumDepth {
            return MIMEPart(headers: headers, contentType: contentType, parameters: parameters, body: body,
                            parts: [parse([UInt8](body)[...], depth: depth + 1)])
        }
        return MIMEPart(headers: headers, contentType: contentType, parameters: parameters, body: body, parts: [])
    }

    /// Splits at the first empty line (CRLF CRLF or LF LF).
    static func splitHeader(_ bytes: ArraySlice<UInt8>) -> (ArraySlice<UInt8>, ArraySlice<UInt8>) {
        var index = bytes.startIndex
        // A body without headers starts with an empty line.
        if bytes.starts(with: [0x0D, 0x0A]) { return (bytes[bytes.startIndex..<bytes.startIndex], bytes.dropFirst(2)) }
        if bytes.starts(with: [0x0A]) { return (bytes[bytes.startIndex..<bytes.startIndex], bytes.dropFirst(1)) }
        while index < bytes.endIndex {
            if bytes[index] == 0x0A {
                let next = index + 1
                if next < bytes.endIndex, bytes[next] == 0x0A { return (bytes[..<index], bytes[(next + 1)...]) }
                if next + 1 < bytes.endIndex, bytes[next] == 0x0D, bytes[next + 1] == 0x0A { return (bytes[..<index], bytes[(next + 2)...]) }
            }
            index += 1
        }
        return (bytes, bytes[bytes.endIndex...])
    }

    /// Header fields with folded lines joined (RFC 5322 §2.2.3).
    static func parseHeaders(_ bytes: ArraySlice<UInt8>) -> [MIMEHeader] {
        let text = String(decoding: bytes, as: UTF8.self)
        var headers: [MIMEHeader] = []
        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            if line.isEmpty { continue }
            if let first = line.first, first == " " || first == "\t" {
                if !headers.isEmpty { headers[headers.count - 1].value += " " + line.trimmingCharacters(in: .whitespaces) }
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers.append(MIMEHeader(name: String(line[..<colon]).trimmingCharacters(in: .whitespaces),
                                      value: String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)))
        }
        return headers
    }

    /// "text/html; charset=utf-8; name*=utf-8''b%C3%A4r.txt" → value and parameters.
    public static func parseValueAndParameters(_ header: String) -> (value: String, parameters: [String: String]) {
        var parts: [String] = []
        var current = ""
        var inQuotes = false
        var escaped = false
        for character in header {
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\", inQuotes {
                escaped = true
            } else if character == "\"" {
                inQuotes.toggle()
            } else if character == ";", !inQuotes {
                parts.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        parts.append(current)
        let value = parts.first?.trimmingCharacters(in: .whitespaces) ?? ""
        var parameters: [String: String] = [:]
        var continuations: [String: [(Int, String, Bool)]] = [:]
        for part in parts.dropFirst() {
            guard let equals = part.firstIndex(of: "=") else { continue }
            let key = part[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let rawValue = part[part.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if let star = key.firstIndex(of: "*") {
                let name = String(key[..<star])
                let suffix = key[key.index(after: star)...]
                let encoded = key.hasSuffix("*")
                let number = Int(suffix.trimmingCharacters(in: CharacterSet(charactersIn: "*"))) ?? 0
                continuations[name, default: []].append((number, rawValue, encoded))
            } else {
                parameters[key] = rawValue
            }
        }
        for (name, pieces) in continuations {
            var result = ""
            var charset: String?
            for (offset, piece) in pieces.sorted(by: { $0.0 < $1.0 }).enumerated() {
                var text = piece.1
                if piece.2 {
                    if offset == 0, let firstQuote = text.firstIndex(of: "'"), let secondQuote = text[text.index(after: firstQuote)...].firstIndex(of: "'") {
                        charset = String(text[..<firstQuote])
                        text = String(text[text.index(after: secondQuote)...])
                    }
                    text = percentDecode(text, charset: charset)
                }
                result += text
            }
            parameters[name] = result
        }
        return (value, parameters)
    }

    static func percentDecode(_ text: String, charset: String?) -> String {
        var bytes: [UInt8] = []
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "%", let end = text.index(index, offsetBy: 3, limitedBy: text.endIndex), let byte = UInt8(text[text.index(after: index)..<end], radix: 16) {
                bytes.append(byte)
                index = end
            } else {
                bytes.append(contentsOf: Array(String(text[index]).utf8))
                index = text.index(after: index)
            }
        }
        return decodeText(Data(bytes), charset: charset)
    }

    /// The parts between `--boundary` delimiter lines (preamble and epilogue ignored).
    static func splitMultipart(_ bytes: ArraySlice<UInt8>, boundary: String) -> [ArraySlice<UInt8>] {
        let delimiter = Array("--\(boundary)".utf8)
        var starts: [(Int, Int)] = [] // (line start, content start)
        var closing: Int?
        var lineStart = bytes.startIndex
        var index = bytes.startIndex
        while index <= bytes.endIndex {
            if index == bytes.endIndex || bytes[index] == 0x0A {
                let lineEnd = index > lineStart && bytes[index - 1] == 0x0D ? index - 1 : index
                let line = bytes[lineStart..<lineEnd]
                if line.starts(with: delimiter) {
                    let rest = line.dropFirst(delimiter.count)
                    if rest.starts(with: [0x2D, 0x2D]) {
                        closing = lineStart
                        break
                    }
                    if rest.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) { starts.append((lineStart, min(index + 1, bytes.endIndex))) }
                }
                lineStart = index + 1
            }
            index += 1
        }
        var parts: [ArraySlice<UInt8>] = []
        for (offset, start) in starts.enumerated() {
            var end = offset + 1 < starts.count ? starts[offset + 1].0 : (closing ?? bytes.endIndex)
            // The line break before a delimiter belongs to the delimiter.
            if end > start.1, bytes[end - 1] == 0x0A { end -= 1 }
            if end > start.1, bytes[end - 1] == 0x0D { end -= 1 }
            parts.append(bytes[start.1..<max(start.1, end)])
        }
        return parts
    }

    /// Base64 ignoring whitespace and invalid characters.
    public static func decodeBase64(_ bytes: some Sequence<UInt8>) -> Data {
        let filtered = bytes.filter { ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x61 && $0 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39) || $0 == 0x2B || $0 == 0x2F }
        var padded = filtered
        while padded.count % 4 != 0 { padded.append(0x3D) }
        return Data(base64Encoded: Data(padded)) ?? Data()
    }

    /// Quoted-printable (RFC 2045 §6.7) with soft line breaks.
    public static func decodeQuotedPrintable(_ bytes: some Collection<UInt8>) -> Data {
        let input = Array(bytes)
        var output = Data()
        output.reserveCapacity(input.count)
        var index = 0
        func hexValue(_ byte: UInt8) -> UInt8? {
            switch byte {
            case 0x30...0x39: byte - 0x30
            case 0x41...0x46: byte - 0x37
            case 0x61...0x66: byte - 0x57
            default: nil
            }
        }
        while index < input.count {
            let byte = input[index]
            if byte == 0x3D {
                if index + 1 < input.count, input[index + 1] == 0x0A {
                    index += 2
                    continue
                }
                if index + 2 < input.count, input[index + 1] == 0x0D, input[index + 2] == 0x0A {
                    index += 3
                    continue
                }
                if index + 2 < input.count, let high = hexValue(input[index + 1]), let low = hexValue(input[index + 2]) {
                    output.append(high << 4 | low)
                    index += 3
                    continue
                }
            }
            output.append(byte)
            index += 1
        }
        return output
    }

    /// Decodes RFC 2047 encoded words ("=?utf-8?Q?Gr=C3=BC=C3=9Fe?=" → "Grüße"); whitespace
    /// between adjacent encoded words is dropped.
    public static func decodeEncodedWords(_ text: String) -> String {
        guard text.contains("=?") else { return text }
        var result = ""
        var remainder = Substring(text)
        var lastWasEncoded = false
        while let start = remainder.range(of: "=?") {
            let prefix = remainder[..<start.lowerBound]
            let afterStart = remainder[start.upperBound...]
            let fields = afterStart.split(separator: "?", maxSplits: 3, omittingEmptySubsequences: false)
            guard fields.count >= 4, fields[3].hasPrefix("="), let charset = fields.first, fields[1].count == 1 else {
                result += remainder[..<start.upperBound]
                remainder = afterStart
                lastWasEncoded = false
                continue
            }
            if !(lastWasEncoded && prefix.allSatisfy(\.isWhitespace)) { result += prefix }
            let encoding = fields[1].uppercased()
            let payload = fields[2]
            let charsetName = charset.split(separator: "*").first.map(String.init) ?? String(charset)
            let decodedBytes: Data
            if encoding == "B" {
                decodedBytes = decodeBase64(Array(payload.utf8))
            } else {
                decodedBytes = decodeQuotedPrintable(Array(payload.replacingOccurrences(of: "_", with: " ").utf8))
            }
            result += decodeText(decodedBytes, charset: charsetName)
            let consumed = charset.count + 1 + fields[1].count + 1 + payload.count + 2
            remainder = afterStart.dropFirst(consumed)
            lastWasEncoded = true
        }
        result += remainder
        return result
    }

    /// Decodes text in a charset (IANA name), falling back to UTF-8 and Windows-1252.
    public static func decodeText(_ data: Data, charset: String?) -> String {
        if let charset {
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(charset.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) as CFString)
            if cfEncoding != kCFStringEncodingInvalidId {
                let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
                if let text = String(data: data, encoding: encoding) { return text }
            }
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        return String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }

    /// Parses an RFC 5322 date ("Tue, 25 Sep 2026 14:03:00 +0200").
    public static func parseDate(_ text: String) -> Date? {
        var cleaned = text.trimmingCharacters(in: .whitespaces)
        if let comment = cleaned.firstIndex(of: "(") { cleaned = String(cleaned[..<comment]).trimmingCharacters(in: .whitespaces) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm Z", "EEE, d MMM yy HH:mm:ss Z",
                       "EEE, d MMM yyyy HH:mm:ss zzz", "d MMM yyyy HH:mm Z"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: cleaned) { return date }
        }
        return nil
    }
}
