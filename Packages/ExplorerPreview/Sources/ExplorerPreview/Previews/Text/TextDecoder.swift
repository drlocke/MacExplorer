import CoreFoundation
import Foundation

/// The encodings the text preview recognizes (PANE-083).
public enum TextEncodingKind: String, Sendable, Hashable, CaseIterable {
    case utf8
    case utf16LittleEndian
    case utf16BigEndian
    case utf32LittleEndian
    case utf32BigEndian
    case windows1252
    case isoLatin1
    case macRoman
    case other

    /// The name shown in the header ("UTF-8", "UTF-16", "Windows-1252").
    public var displayName: String {
        switch self {
        case .utf8: "UTF-8"
        case .utf16LittleEndian, .utf16BigEndian: "UTF-16"
        case .utf32LittleEndian, .utf32BigEndian: "UTF-32"
        case .windows1252: "Windows-1252"
        case .isoLatin1: "ISO-8859-1"
        case .macRoman: "Mac OS Roman"
        case .other: "—"
        }
    }

    /// The Foundation encoding.
    public var stringEncoding: String.Encoding? {
        switch self {
        case .utf8: .utf8
        case .utf16LittleEndian: .utf16LittleEndian
        case .utf16BigEndian: .utf16BigEndian
        case .utf32LittleEndian: .utf32LittleEndian
        case .utf32BigEndian: .utf32BigEndian
        case .windows1252: .windowsCP1252
        case .isoLatin1: .isoLatin1
        case .macRoman: .macOSRoman
        case .other: nil
        }
    }

    init(_ encoding: String.Encoding) {
        switch encoding {
        case .utf8, .ascii: self = .utf8
        case .utf16LittleEndian: self = .utf16LittleEndian
        case .utf16BigEndian, .utf16: self = .utf16BigEndian
        case .utf32LittleEndian: self = .utf32LittleEndian
        case .utf32BigEndian, .utf32: self = .utf32BigEndian
        case .windowsCP1252: self = .windows1252
        case .isoLatin1: self = .isoLatin1
        case .macOSRoman: self = .macRoman
        default: self = .other
        }
    }
}

/// The line-ending convention of a text.
public enum LineEnding: String, Sendable, Hashable, CaseIterable {
    case lf
    case crlf
    case cr
    case mixed
    /// A single line without a line break.
    case none

    /// "LF", "CRLF", "CR" (the header of PANE-083); mixed and none are localized by the view.
    public var symbol: String? {
        switch self {
        case .lf: "LF"
        case .crlf: "CRLF"
        case .cr: "CR"
        case .mixed, .none: nil
        }
    }
}

/// A decoded text file (PANE-083).
public struct DecodedText: Sendable, Hashable {
    /// The text with line breaks normalized to LF and without a byte order mark.
    public var text: String
    public var encoding: TextEncodingKind
    /// Whether the file started with a byte order mark.
    public var hadByteOrderMark: Bool
    public var lineEnding: LineEnding
    /// The number of lines (a final line break does not start a new line).
    public var lineCount: Int
    /// The data contains NUL bytes in its first 8 KB (shown as a hex dump).
    public var isBinary: Bool
    /// Characters had to be replaced (lossy decoding).
    public var usedLossyConversion: Bool
}

/// Encoding detection and decoding of text previews (PANE-083).
///
/// Order: byte order marks (UTF-8, UTF-16 LE/BE, UTF-32 LE/BE) → the `com.apple.TextEncoding`
/// attribute written by TextEdit → NUL bytes in the first 8 KB mean binary → valid UTF-8 →
/// Windows-1252 (0x80 is "€", unless a byte undefined in Windows-1252 occurs) → ISO-8859-1.
/// Detection is deterministic so the encoding fixtures of CHECK PANE-083 always decode alike.
public enum TextDecoder {
    /// The prefix checked for NUL bytes.
    public static let binarySniffLength = 8 * 1024
    /// Bytes that Windows-1252 leaves undefined.
    static let undefinedInWindows1252: Set<UInt8> = [0x81, 0x8D, 0x8F, 0x90, 0x9D]

    /// Decodes text data. `isTruncated` allows an incomplete character at the end (the first
    /// 2 MB of a larger file). `attributeHint` is the raw `com.apple.TextEncoding` value.
    public static func decode(_ data: Data, isTruncated: Bool = false, attributeHint: Data? = nil) -> DecodedText? {
        let bytes = [UInt8](data)
        if let (encoding, bomLength) = byteOrderMark(bytes) {
            var body = Array(bytes.dropFirst(bomLength))
            if isTruncated { body = trimIncompleteTail(body, encoding: encoding) }
            guard let stringEncoding = encoding.stringEncoding,
                  let text = String(bytes: body, encoding: stringEncoding) else { return nil }
            return makeResult(text, encoding: encoding, hadBOM: true, lossy: false)
        }
        if let hint = attributeHint.flatMap(encoding(fromAttribute:)), hint != .utf16LittleEndian, hint != .utf16BigEndian {
            var body = bytes
            if isTruncated { body = trimIncompleteTail(body, encoding: TextEncodingKind(hint)) }
            if !containsNUL(body.prefix(binarySniffLength)), let text = String(bytes: body, encoding: hint) {
                return makeResult(text, encoding: TextEncodingKind(hint), hadBOM: false, lossy: false)
            }
        }
        if containsNUL(bytes.prefix(binarySniffLength)) {
            return DecodedText(text: "", encoding: .other, hadByteOrderMark: false, lineEnding: .none, lineCount: 0,
                               isBinary: true, usedLossyConversion: false)
        }
        var body = bytes
        if isTruncated { body = trimIncompleteTail(body, encoding: .utf8) }
        if let text = String(validating: body, as: UTF8.self) {
            return makeResult(text, encoding: .utf8, hadBOM: false, lossy: false)
        }
        if !bytes.contains(where: { undefinedInWindows1252.contains($0) }), let text = String(bytes: bytes, encoding: .windowsCP1252) {
            return makeResult(text, encoding: .windows1252, hadBOM: false, lossy: false)
        }
        if let text = String(bytes: bytes, encoding: .isoLatin1) {
            return makeResult(text, encoding: .isoLatin1, hadBOM: false, lossy: false)
        }
        return makeResult(String(decoding: bytes, as: UTF8.self), encoding: .utf8, hadBOM: false, lossy: true)
    }

    /// Whether data looks binary (a NUL byte in the first 8 KB and no UTF-16/32 byte order mark).
    public static func isBinary(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(binarySniffLength))
        if byteOrderMark(bytes) != nil { return false }
        return containsNUL(bytes[...])
    }

    /// The encoding of a `com.apple.TextEncoding` value ("utf-8;134217984": IANA name;CFStringEncoding).
    public static func encoding(fromAttribute data: Data) -> String.Encoding? {
        guard let value = String(data: data, encoding: .utf8) else { return nil }
        let parts = value.split(separator: ";", omittingEmptySubsequences: false)
        if parts.count > 1, let number = UInt32(parts[1].trimmingCharacters(in: .whitespaces)) {
            let converted = CFStringConvertEncodingToNSStringEncoding(number)
            if converted != UInt(kCFStringEncodingInvalidId) { return String.Encoding(rawValue: converted) }
        }
        if let name = parts.first, !name.isEmpty {
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(String(name) as CFString)
            if cfEncoding != kCFStringEncodingInvalidId {
                return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
            }
        }
        return nil
    }

    /// The line-ending convention and line count of a text (before normalization).
    public static func lineInfo(of text: String) -> (LineEnding, Int) {
        var lf = 0, crlf = 0, cr = 0
        var previousWasCR = false
        var lastWasBreak = false
        var hasContent = false
        for scalar in text.unicodeScalars {
            hasContent = true
            switch scalar {
            case "\n":
                if previousWasCR { crlf += 1; cr -= 1 } else { lf += 1 }
                previousWasCR = false
                lastWasBreak = true
            case "\r":
                cr += 1
                previousWasCR = true
                lastWasBreak = true
            default:
                previousWasCR = false
                lastWasBreak = false
            }
        }
        let breaks = lf + crlf + cr
        let lines = hasContent ? breaks + (lastWasBreak ? 0 : 1) : 0
        let kinds = [lf > 0, crlf > 0, cr > 0].filter { $0 }.count
        let ending: LineEnding
        switch kinds {
        case 0: ending = .none
        case 1: ending = lf > 0 ? .lf : (crlf > 0 ? .crlf : .cr)
        default: ending = .mixed
        }
        return (ending, lines)
    }

    /// Replaces CRLF and CR by LF.
    public static func normalizingLineEndings(_ text: String) -> String {
        // Byte-level check: "\r\n" is one `Character`, so `contains("\r")` misses CRLF text.
        guard text.utf8.contains(0x0D) else { return text }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    // MARK: - Helpers

    private static func makeResult(_ text: String, encoding: TextEncodingKind, hadBOM: Bool, lossy: Bool) -> DecodedText {
        var body = text
        // A BOM that was decoded as a character (UTF-8 BOM inside a hinted decode).
        if body.unicodeScalars.first == "\u{FEFF}" { body.unicodeScalars.removeFirst() }
        let (ending, lines) = lineInfo(of: body)
        return DecodedText(text: normalizingLineEndings(body), encoding: encoding, hadByteOrderMark: hadBOM, lineEnding: ending,
                           lineCount: lines, isBinary: false, usedLossyConversion: lossy)
    }

    static func byteOrderMark(_ bytes: some Collection<UInt8>) -> (TextEncodingKind, Int)? {
        let prefix = Array(bytes.prefix(4))
        if prefix.starts(with: [0xEF, 0xBB, 0xBF]) { return (.utf8, 3) }
        if prefix.starts(with: [0xFF, 0xFE, 0x00, 0x00]) { return (.utf32LittleEndian, 4) }
        if prefix.starts(with: [0x00, 0x00, 0xFE, 0xFF]) { return (.utf32BigEndian, 4) }
        if prefix.starts(with: [0xFF, 0xFE]) { return (.utf16LittleEndian, 2) }
        if prefix.starts(with: [0xFE, 0xFF]) { return (.utf16BigEndian, 2) }
        return nil
    }

    private static func containsNUL(_ bytes: ArraySlice<UInt8>) -> Bool { bytes.contains(0) }

    /// Drops an incomplete character at the end of truncated data.
    static func trimIncompleteTail(_ bytes: [UInt8], encoding: TextEncodingKind) -> [UInt8] {
        switch encoding {
        case .utf8:
            // Find the start of the last sequence and check that it is complete.
            var index = bytes.count - 1
            var continuation = 0
            while index >= 0, continuation < 4, bytes[index] & 0xC0 == 0x80 {
                index -= 1
                continuation += 1
            }
            guard index >= 0 else { return bytes }
            let lead = bytes[index]
            let expected: Int = lead < 0x80 ? 1 : lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : lead >= 0xC0 ? 2 : 1
            return continuation + 1 < expected ? Array(bytes[..<index]) : bytes
        case .utf16LittleEndian, .utf16BigEndian:
            var trimmed = bytes.count % 2 == 0 ? bytes : Array(bytes.dropLast())
            if trimmed.count >= 2 {
                let last = encoding == .utf16LittleEndian
                    ? UInt16(trimmed[trimmed.count - 1]) << 8 | UInt16(trimmed[trimmed.count - 2])
                    : UInt16(trimmed[trimmed.count - 2]) << 8 | UInt16(trimmed[trimmed.count - 1])
                if (0xD800...0xDBFF).contains(last) { trimmed.removeLast(2) }
            }
            return trimmed
        case .utf32LittleEndian, .utf32BigEndian:
            return Array(bytes.prefix(bytes.count - bytes.count % 4))
        default:
            return bytes
        }
    }
}
