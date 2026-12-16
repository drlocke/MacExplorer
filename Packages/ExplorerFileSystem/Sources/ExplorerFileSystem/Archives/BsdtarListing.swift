import ExplorerCore
import Foundation

/// Parses the `mtree` listing that bsdtar writes for any archive it can read
/// (`tar -cf - --format=mtree --options=!all,type,mode,size,time,link @archive`, DEV-079).
///
/// The mtree form is unambiguous where `tar -tv` is not: names are escaped (`\040` for a space,
/// `\012` for a newline, `\134` for a backslash), and every attribute is a `key=value` pair.
/// Compressed sizes are not part of it and stay blank (D-53).
struct BsdtarListing: Sendable, Hashable {
    /// The entries with NFC-normalized paths.
    var entries: [ArchiveEntry]
    /// The path of each entry as stored in the archive (for extraction patterns), by normalized path.
    var storedPaths: [String: String]
    /// The stored path of each entry, in the order of ``entries``.
    var rawPaths: [String]

    /// Parses mtree text.
    init(mtree text: String) {
        var entries: [ArchiveEntry] = []
        var stored: [String: String] = [:]
        var raw: [String] = []
        var defaults: [String: String] = [:]
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let fields = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard let first = fields.first else { continue }
            if first == "/set" {
                for field in fields.dropFirst() { if let (key, value) = Self.keyValue(field) { defaults[key] = value } }
                continue
            }
            if first == "/unset" {
                for field in fields.dropFirst() { defaults[field] = nil }
                continue
            }
            var attributes = defaults
            for field in fields.dropFirst() { if let (key, value) = Self.keyValue(field) { attributes[key] = value } }
            let storedPath = Self.unescape(first)
            let normalized = Self.normalizedPath(storedPath)
            guard !normalized.isEmpty else { continue }
            let type = attributes["type"] ?? "file"
            guard type == "file" || type == "dir" || type == "link" else { continue }
            let mode = attributes["mode"].flatMap { UInt16($0, radix: 8) }
            let size = attributes["size"].flatMap { Int64($0) }
            let date = attributes["time"].flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
            let link = attributes["link"].map(Self.unescape)
            entries.append(ArchiveEntry(
                path: normalized, isDirectory: type == "dir", isSymbolicLink: type == "link", linkTarget: link,
                size: type == "file" ? (size ?? 0) : nil, dateModified: date, posixPermissions: mode
            ))
            stored[normalized] = storedPath
            raw.append(storedPath)
        }
        self.entries = entries
        storedPaths = stored
        rawPaths = raw
    }

    static func keyValue(_ field: String) -> (String, String)? {
        guard let equals = field.firstIndex(of: "=") else { return nil }
        return (String(field[..<equals]), String(field[field.index(after: equals)...]))
    }

    /// Removes the leading "./" or "/" and empty or "." components; NFC.
    static func normalizedPath(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: true).filter { $0 != "." }.joined(separator: "/")
            .precomposedStringWithCanonicalMapping
    }

    /// Decodes mtree escapes (`\ooo` octal bytes, `\\`), keeping invalid UTF-8 visible.
    static func unescape(_ text: String) -> String {
        var bytes: [UInt8] = []
        let source = Array(text.utf8)
        var index = 0
        while index < source.count {
            let byte = source[index]
            if byte == UInt8(ascii: "\\"), let octal = Self.octal(source, from: index + 1) {
                bytes.append(octal)
                index += 4
                continue
            }
            if byte == UInt8(ascii: "\\"), index + 1 < source.count, source[index + 1] == UInt8(ascii: "\\") {
                bytes.append(byte)
                index += 2
                continue
            }
            bytes.append(byte)
            index += 1
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func octal(_ bytes: [UInt8], from start: Int) -> UInt8? {
        guard start + 3 <= bytes.count else { return nil }
        var value = 0
        for offset in 0..<3 {
            let digit = Int(bytes[start + offset]) - Int(UInt8(ascii: "0"))
            guard digit >= 0, digit <= 7 else { return nil }
            value = value * 8 + digit
        }
        return value <= 255 ? UInt8(value) : nil
    }

    /// A bsdtar pattern that matches `path` literally (wildcards `* ? [` and `\` escaped).
    static func literalPattern(_ path: String) -> String {
        var result = ""
        for character in path {
            if "\\*?[".contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }
}
