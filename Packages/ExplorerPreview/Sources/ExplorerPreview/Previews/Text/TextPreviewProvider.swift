import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// Which "Format" toggle a text preview offers (PANE-083).
public enum TextFormatKind: String, Sendable, Hashable {
    case json
    case xml
}

/// A decoded, highlighted text file (PANE-083).
public struct TextPreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .text
    public var item: PreviewItem
    /// The text with LF line breaks.
    public var text: String
    public var language: SyntaxLanguage
    public var tokens: [SyntaxToken]
    public var encoding: TextEncodingKind
    public var lineEnding: LineEnding
    public var lineCount: Int
    /// Bytes read (at most the 2 MB limit).
    public var shownBytes: Int
    /// The size of the file.
    public var totalBytes: Int64
    public var isTruncated: Bool
    public var formatKind: TextFormatKind?

    /// The header line: language · encoding · line endings · line count.
    public var headerSegments: [String] {
        var segments = [language.displayName, encoding.displayName]
        switch lineEnding {
        case .lf, .crlf, .cr: segments.append(lineEnding.symbol ?? "")
        case .mixed: segments.append(loc("preview.text.lineEndings.mixed"))
        case .none: break
        }
        segments.append(loc("preview.text.lineCount \(lineCount)"))
        return segments
    }

    /// "Preview truncated: showing the first %@ of %@. Open the file to see everything."
    public func truncationMessage(sizeFormatter: SizeFormatter = SizeFormatter(locale: LocalizationOverride.formattingLocale)) -> String? {
        guard isTruncated else { return nil }
        return loc("preview.text.truncated \(sizeFormatter.string(fromByteCount: Int64(shownBytes))) \(sizeFormatter.string(fromByteCount: totalBytes))")
    }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        TextPreviewViewController(content: self, context: context)
    }

    /// The pretty-printed form of the text, `nil` when it cannot be formatted.
    public static func formatted(_ text: String, kind: TextFormatKind) -> String? {
        let data = Data(text.utf8)
        switch kind {
        case .json: return (try? JSONDocumentParser.parse(data))?.prettyPrinted()
        case .xml: return try? XMLOutline.prettyPrinted(data)
        }
    }
}

/// A binary file shown as a hex dump (PANE-083: NUL bytes in the first 8 KB).
public struct HexPreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .hex
    public var item: PreviewItem
    public var data: Data
    public var totalBytes: Int64

    /// The number of dump rows (16 bytes each).
    public var rowCount: Int { (data.count + HexDump.bytesPerRow - 1) / HexDump.bytesPerRow }

    public var isTruncated: Bool { Int64(data.count) < totalBytes }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        HexPreviewViewController(content: self, context: context)
    }
}

/// Hex dump formatting: offset, 16 hex bytes in two groups, printable ASCII.
public enum HexDump {
    public static let bytesPerRow = 16
    /// The most bytes dumped.
    public static let byteLimit = 1024 * 1024

    /// "00000010"
    public static func offset(ofRow row: Int) -> String { String(format: "%08llx", Int64(row * bytesPerRow)) }

    /// "48 65 6c 6c 6f 20 57 6f  72 6c 64 0a"
    public static func hex(_ data: Data, row: Int) -> String {
        let bytes = slice(data, row: row)
        var parts: [String] = []
        for (offset, byte) in bytes.enumerated() {
            if offset == 8 { parts.append("") }
            parts.append(String(format: "%02x", byte))
        }
        return parts.joined(separator: " ")
    }

    /// "Hello World." (non-printable bytes as ".")
    public static func ascii(_ data: Data, row: Int) -> String {
        String(slice(data, row: row).map { $0 >= 0x20 && $0 < 0x7F ? Character(UnicodeScalar($0)) : "." })
    }

    /// A whole line: "00000000  48 65 …  |Hello…|".
    public static func line(_ data: Data, row: Int) -> String {
        "\(offset(ofRow: row))  \(hex(data, row: row).padding(toLength: 49, withPad: " ", startingAt: 0))  |\(ascii(data, row: row))|"
    }

    static func slice(_ data: Data, row: Int) -> Data {
        let start = data.startIndex + row * bytesPerRow
        guard start < data.endIndex else { return Data() }
        return data[start..<min(start + bytesPerRow, data.endIndex)]
    }
}

/// Plain text and source code (PANE-083): encoding detection, the 2 MB limit, highlighting for
/// the common languages, binary files as a hex dump.
public struct TextPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .text
    public init() {}
    public var displayName: String { loc("preview.previewer.text") }

    /// Extensions that are text although their type does not say so.
    static let textExtensions: Set<String> = {
        var set: Set<String> = ["txt", "text", "log", "out", "err", "md", "csv", "tsv", "conf", "cfg", "ini", "env", "properties", "gitignore",
                                "gitattributes", "gitmodules", "dockerignore", "npmignore", "editorconfig", "lock", "sum", "mod", "srt", "vtt",
                                "sub", "nfo", "diz", "tex", "bib", "rst", "adoc", "asciidoc", "org", "textile", "po", "pot", "strings", "gcode",
                                "gco", "service", "socket", "timer", "desktop", "reg", "inf", "manifest", "pem", "crt", "csr", "key", "pub", "asc"]
        for language in SyntaxLanguage.all { set.formUnion(language.extensions) }
        return set
    }()

    /// Well-known extensionless text files.
    static let textFileNames: Set<String> = {
        var set: Set<String> = ["readme", "license", "licence", "copying", "authors", "contributors", "changelog", "changes", "news",
                                "install", "todo", "notice", "patents", "version", "codeowners", "procfile", "brewfile"]
        for language in SyntaxLanguage.all { set.formUnion(language.fileNames.map { $0.lowercased() }) }
        return set
    }()

    /// Types that conform to `public.text` but render better elsewhere.
    static let excludedTypes: [UTType] = [.rtf, .rtfd, .flatRTFD, .html, .webArchive, .vCard]

    public func canPreview(_ item: PreviewItem) -> Bool {
        if Self.excludedTypes.contains(where: { item.conforms(to: $0) }) { return false }
        if ["rtf", "rtfd", "doc", "docx", "pages"].contains(item.fileExtension) { return false }
        if item.conforms(to: .plainText) || item.conforms(to: .sourceCode) || item.conforms(to: .script) || item.conforms(to: .json)
            || item.conforms(to: .xml) || item.conforms(to: .yaml) || item.conforms(to: .propertyList) || item.conforms(to: .delimitedText) {
            return true
        }
        if Self.textExtensions.contains(item.fileExtension) { return true }
        let name = item.url.lastPathComponent.lowercased()
        let stem = (name as NSString).deletingPathExtension
        return Self.textFileNames.contains(name) || (item.fileExtension.isEmpty && Self.textFileNames.contains(stem))
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let limit = context.settings.textByteLimit
        let (data, hint, size) = try await PreviewWork.shared.run { flag -> (Data, Data?, Int64) in
            let size = FileProbe.fileSize(url) ?? 0
            let data = try FileProbe.readPrefix(of: url, maximumLength: limit, cancellation: flag)
            return (data, FileProbe.extendedAttribute(FileProbe.textEncodingAttribute, of: url, followsLinks: true), size)
        }
        try Task.checkCancellation()
        let totalBytes = max(size, Int64(data.count))
        let isTruncated = totalBytes > Int64(data.count)
        guard let decoded = TextDecoder.decode(data, isTruncated: isTruncated, attributeHint: hint) else {
            throw PreviewError.failed(ExplorerError(.corrupt, url: url))
        }
        if decoded.isBinary {
            return HexPreviewContent(item: item, data: data.prefix(HexDump.byteLimit), totalBytes: totalBytes)
        }
        let firstLine = decoded.text.prefix { $0 != "\n" }
        let language = SyntaxLanguage.detect(fileName: url.lastPathComponent, contentType: item.contentType, firstLine: String(firstLine.prefix(200)))
        let text = decoded.text
        let tokens = SyntaxHighlighter.tokens(in: text, language: language, isCancelled: { Task.isCancelled })
        try Task.checkCancellation()
        let formatKind: TextFormatKind?
        switch language.id {
        case "json": formatKind = .json
        case "xml": formatKind = isTruncated ? nil : .xml
        default: formatKind = nil
        }
        return TextPreviewContent(
            item: item, text: text, language: language, tokens: tokens, encoding: decoded.encoding, lineEnding: decoded.lineEnding,
            lineCount: decoded.lineCount, shownBytes: data.count, totalBytes: totalBytes, isTruncated: isTruncated,
            formatKind: isTruncated && formatKind == .json ? nil : formatKind
        )
    }
}
