import AppKit
import ExplorerCore
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// The content search engine for non-indexed locations, the IFilter equivalent (SRCH-072).
///
/// Formats: plain text and source code, CSV, JSON, XML, HTML (tags stripped), Markdown; PDF;
/// RTF, RTFD, DOC; DOCX, ODT, XLSX, PPTX, ODS, ODP (XML text nodes of the ZIP package); web
/// archives (the main resource's HTML); optionally text in images (Vision, `search.textInImages`).
/// Text files are read in 1 MB chunks with an overlap so that matches spanning chunks are found;
/// the encoding comes from a BOM, UTF-8 validation or `NSString.stringEncoding(for:…)`. Every
/// extraction runs with the dataless policy off (cloud-only files are never downloaded) and
/// stops at the time limit (10 s by default); failures count as "not matched". Blocking; the
/// content matcher calls it on private dispatch queues.
public struct TextExtractor: Sendable {
    /// The formats searched (`search.contentTypes`).
    public var enabledExtractors: Set<AppSettings.ContentExtractor>
    /// `search.textInImages`: also recognize text in images (slow).
    public var recognizesTextInImages: Bool
    /// The time limit of one file.
    public var timeout: Duration
    /// The chunk size of streamed text files.
    public var chunkSize: Int

    /// Creates an extractor; the defaults are those of Appendix B.
    public init(
        enabledExtractors: Set<AppSettings.ContentExtractor> = Set(AppSettings.ContentExtractor.defaultSelection),
        recognizesTextInImages: Bool = false, timeout: Duration = .seconds(10), chunkSize: Int = 1_048_576
    ) {
        self.enabledExtractors = enabledExtractors
        self.recognizesTextInImages = recognizesTextInImages
        self.timeout = timeout
        self.chunkSize = max(1_024, chunkSize)
    }

    /// The extractor settings of a search.
    public init(settings: SearchSettings) {
        self.init(enabledExtractors: settings.contentExtractors, recognizesTextInImages: settings.searchesTextInImages)
    }

    /// The outcome of scanning a file.
    public enum ScanResult: Sendable, Hashable {
        /// The visitor stopped the scan (a match was found).
        case stopped
        /// Every chunk was visited.
        case completed
        /// The format is not supported or not enabled.
        case unsupported
        /// The file could not be read (permissions, corrupt, dataless, encrypted).
        case failed
        /// The time limit was reached.
        case timedOut
    }

    // MARK: - Format selection

    /// The extractor for a file, `nil` when its format is not supported or not enabled.
    public func extractor(for item: FileItem) -> AppSettings.ContentExtractor? {
        guard !item.isFolderLike || item.kind == .package else { return nil }
        guard let candidate = Self.extractorKind(fileExtension: item.fileExtension.lowercased(), contentType: item.contentType ?? UTType(filenameExtension: item.fileExtension)) else {
            return nil
        }
        // Text recognition in images is controlled by `search.textInImages` alone.
        if candidate == .imageText { return recognizesTextInImages ? .imageText : nil }
        return enabledExtractors.contains(candidate) ? candidate : nil
    }

    /// The built-in extractor kind of a format (independent of the enabled set).
    public static func extractorKind(fileExtension: String, contentType: UTType?) -> AppSettings.ContentExtractor? {
        switch fileExtension {
        case "csv", "tsv": return .csv
        case "json", "geojson", "jsonl": return .json
        case "xml", "plist", "svg", "xsd", "xsl", "xslt", "rss", "atom", "xhtml": return fileExtension == "xhtml" ? .html : .xml
        case "html", "htm": return .html
        case "md", "markdown", "mdown", "mkd": return .markdown
        case "pdf": return .pdf
        case "rtf": return .rtf
        case "rtfd": return .rtfd
        case "doc": return .doc
        case "docx", "docm", "dotx": return .docx
        case "odt", "ott": return .odt
        case "webarchive": return .webArchive
        case "xlsx", "xlsm": return .xlsx
        case "pptx", "pptm", "ppsx": return .pptx
        case "ods": return .ods
        case "odp": return .odp
        default: break
        }
        guard let contentType else { return nil }
        if contentType.conforms(to: .pdf) { return .pdf }
        if contentType.conforms(to: .rtfd) || contentType.conforms(to: .flatRTFD) { return .rtfd }
        if contentType.conforms(to: .rtf) { return .rtf }
        if contentType.conforms(to: .html) { return .html }
        if contentType.conforms(to: .xml) { return .xml }
        if contentType.conforms(to: .json) { return .json }
        if contentType.conforms(to: .commaSeparatedText) || contentType.conforms(to: .tabSeparatedText) { return .csv }
        if contentType.conforms(to: .sourceCode) || contentType.conforms(to: .script) || contentType.conforms(to: .shellScript) { return .sourceCode }
        if contentType.conforms(to: .image) { return .imageText }
        if contentType.conforms(to: .plainText) || contentType.conforms(to: .text) { return .plainText }
        return nil
    }

    // MARK: - Scanning

    /// Streams the text of a file to `visitor` in chunks; the visitor returns `true` to stop.
    /// Consecutive chunks of streamed text files overlap by `overlap` characters.
    public func scan(_ item: FileItem, overlap: Int = 256, cancellation: (@Sendable () -> Bool)? = nil, visitor: @escaping (String) -> Bool) -> ScanResult {
        guard !item.flags.contains(.dataless) else { return .failed }
        guard let extractor = extractor(for: item) else { return .unsupported }
        let deadline = ContinuousClock.now.advanced(by: timeout)
        let isCancelled: () -> Bool = { cancellation?() ?? false }
        return withIOPolicy(.doNotMaterialize) {
            scan(item.url, as: extractor, overlap: max(0, overlap), deadline: deadline, isCancelled: isCancelled, visitor: visitor)
        }
    }

    /// The whole text of a file (at most `maximumLength` characters), `nil` when it cannot be read.
    public func text(of item: FileItem, maximumLength: Int = 16 * 1_048_576) -> String? {
        var result = ""
        let outcome = scan(item, overlap: 0) { chunk in
            result += chunk
            return result.count >= maximumLength
        }
        switch outcome {
        case .stopped, .completed: return String(result.prefix(maximumLength))
        case .unsupported, .failed, .timedOut: return nil
        }
    }

    func scan(
        _ url: URL, as extractor: AppSettings.ContentExtractor, overlap: Int, deadline: ContinuousClock.Instant, isCancelled: () -> Bool,
        visitor: (String) -> Bool
    ) -> ScanResult {
        switch extractor {
        case .plainText, .sourceCode, .csv, .json, .markdown, .xml:
            return scanTextFile(url, overlap: overlap, deadline: deadline, isCancelled: isCancelled, transform: nil, visitor: visitor)
        case .html:
            // Tags are removed from the whole document (a tag can span chunks).
            guard let data = Self.readAll(url, limit: 64 * 1_048_576), let html = TextDecoding.decode(data) else { return .failed }
            return visitor(HTMLText.strip(html)) ? .stopped : .completed
        case .pdf:
            return scanPDF(url, deadline: deadline, isCancelled: isCancelled, visitor: visitor)
        case .rtf, .rtfd, .doc:
            guard let text = Self.attributedStringText(url) else { return .failed }
            return visitor(text) ? .stopped : .completed
        case .webArchive:
            guard let text = Self.webArchiveText(url) else { return .failed }
            return visitor(text) ? .stopped : .completed
        case .docx, .odt, .xlsx, .pptx, .ods, .odp:
            guard let text = Self.packageText(url, format: extractor) else { return .failed }
            return visitor(text) ? .stopped : .completed
        case .imageText:
            guard let text = Self.recognizedText(url) else { return .failed }
            return visitor(text) ? .stopped : .completed
        }
    }

    // MARK: Text files

    func scanTextFile(
        _ url: URL, overlap: Int, deadline: ContinuousClock.Instant, isCancelled: () -> Bool, transform: ((String) -> String)?,
        visitor: (String) -> Bool
    ) -> ScanResult {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .failed }
        defer { try? handle.close() }
        guard let first = try? handle.read(upToCount: chunkSize) else { return .failed }
        if first.isEmpty { return .completed }
        let detection = TextDecoding.detect(first)
        var carry = Data()
        var pending = first.dropFirst(detection.bomLength)
        var tail = ""
        while true {
            if isCancelled() { return .stopped }
            if ContinuousClock.now >= deadline { return .timedOut }
            let next = (try? handle.read(upToCount: chunkSize)) ?? Data()
            var bytes = carry + pending
            carry = Data()
            if !next.isEmpty {
                // Keep an incomplete character for the next chunk.
                let cut = TextDecoding.safeBoundary(bytes, encoding: detection.encoding)
                carry = bytes[cut...]
                bytes = bytes[bytes.startIndex..<cut]
            }
            guard let decoded = String(data: Data(bytes), encoding: detection.encoding) ?? TextDecoding.lossyDecode(Data(bytes), encoding: detection.encoding) else {
                return .failed
            }
            let text = transform.map { $0(decoded) } ?? decoded
            if visitor(tail + text) { return .stopped }
            tail = overlap > 0 ? String((tail + text).suffix(overlap)) : ""
            if next.isEmpty {
                if !carry.isEmpty, let rest = TextDecoding.lossyDecode(carry, encoding: detection.encoding), visitor(tail + rest) { return .stopped }
                return .completed
            }
            pending = next[...]
        }
    }

    static func readAll(_ url: URL, limit: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: limit)
    }

    // MARK: PDF

    func scanPDF(_ url: URL, deadline: ContinuousClock.Instant, isCancelled: () -> Bool, visitor: (String) -> Bool) -> ScanResult {
        guard let document = PDFDocument(url: url), !document.isLocked else { return .failed }
        for index in 0..<document.pageCount {
            if isCancelled() { return .stopped }
            if ContinuousClock.now >= deadline { return .timedOut }
            guard let text = document.page(at: index)?.string, !text.isEmpty else { continue }
            if visitor(text) { return .stopped }
        }
        return .completed
    }

    // MARK: Rich text

    static func attributedStringText(_ url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        var options: [NSAttributedString.DocumentReadingOptionKey: Any] = [:]
        switch ext {
        case "rtf": options[.documentType] = NSAttributedString.DocumentType.rtf
        case "rtfd": options[.documentType] = NSAttributedString.DocumentType.rtfd
        case "doc": options[.documentType] = NSAttributedString.DocumentType.docFormat
        default: break
        }
        guard let string = try? NSAttributedString(url: url, options: options, documentAttributes: nil) else { return nil }
        return string.string
    }

    /// The text of a web archive's main resource (a property list; WebKit is not used, it
    /// needs the main thread).
    static func webArchiveText(_ url: URL) -> String? {
        guard let data = readAll(url, limit: 64 * 1_048_576),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let main = plist["WebMainResource"] as? [String: Any], let resource = main["WebResourceData"] as? Data else { return nil }
        let encodingName = main["WebResourceTextEncodingName"] as? String
        var text: String?
        if let encodingName {
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(encodingName as CFString)
            if cfEncoding != kCFStringEncodingInvalidId {
                text = String(data: resource, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding)))
            }
        }
        guard let html = text ?? TextDecoding.decode(resource) else { return nil }
        return HTMLText.strip(html)
    }

    // MARK: Office and OpenDocument packages

    /// The text nodes of the content parts of a ZIP-based document.
    static func packageText(_ url: URL, format: AppSettings.ContentExtractor) -> String? {
        guard let reader = try? ZipReader(url: url, maximumEntries: 100_000) else { return nil }
        let limit: Int64 = 128 * 1_048_576
        var parts: [String] = []
        switch format {
        case .docx:
            let names = ["word/document.xml"] + reader.entries(where: { $0.hasPrefix("word/") && ($0.contains("header") || $0.contains("footer") || $0.hasSuffix("footnotes.xml") || $0.hasSuffix("endnotes.xml") || $0.hasSuffix("comments.xml")) && $0.hasSuffix(".xml") }).map(\.path)
            for name in names {
                if let data = reader.data(at: name, maximumSize: limit) { parts.append(XMLText.text(of: data, elements: ["w:t", "w:delText"])) }
            }
        case .xlsx:
            if let shared = reader.data(at: "xl/sharedStrings.xml", maximumSize: limit) { parts.append(XMLText.text(of: shared, elements: ["t"])) }
            for sheet in reader.entries(where: { $0.hasPrefix("xl/worksheets/") && $0.hasSuffix(".xml") }) {
                // Inline strings and cell values (numbers and formulas as text).
                if let data = try? reader.data(of: sheet, maximumSize: limit) { parts.append(XMLText.text(of: data, elements: ["t", "v"])) }
            }
        case .pptx:
            let slides = reader.entries(where: { ($0.hasPrefix("ppt/slides/slide") || $0.hasPrefix("ppt/notesSlides/")) && $0.hasSuffix(".xml") })
                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            for slide in slides {
                if let data = try? reader.data(of: slide, maximumSize: limit) { parts.append(XMLText.text(of: data, elements: ["a:t"])) }
            }
        case .odt, .ods, .odp:
            if let content = reader.data(at: "content.xml", maximumSize: limit) {
                parts.append(XMLText.text(of: content, elements: ["office:body"]))
            }
        default:
            return nil
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    // MARK: Images

    /// Text recognized in an image (Vision, accurate level, language correction on).
    static func recognizedText(_ url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }
}

/// Encoding detection for text files (SRCH-072): BOM, UTF-8 validation, then Foundation's
/// detector, Windows Latin 1 as the last resort.
enum TextDecoding {
    struct Detection {
        var encoding: String.Encoding
        var bomLength: Int
    }

    static func detect(_ sample: Data) -> Detection {
        let bytes = [UInt8](sample.prefix(4))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { return Detection(encoding: .utf8, bomLength: 3) }
        if bytes.starts(with: [0xFF, 0xFE, 0x00, 0x00]) { return Detection(encoding: .utf32LittleEndian, bomLength: 4) }
        if bytes.starts(with: [0x00, 0x00, 0xFE, 0xFF]) { return Detection(encoding: .utf32BigEndian, bomLength: 4) }
        if bytes.starts(with: [0xFF, 0xFE]) { return Detection(encoding: .utf16LittleEndian, bomLength: 2) }
        if bytes.starts(with: [0xFE, 0xFF]) { return Detection(encoding: .utf16BigEndian, bomLength: 2) }
        if isValidUTF8Prefix(sample) { return Detection(encoding: .utf8, bomLength: 0) }
        var converted: NSString?
        var lossy: ObjCBool = false
        let raw = NSString.stringEncoding(
            for: sample.prefix(65_536), encodingOptions: [.suggestedEncodingsKey: [String.Encoding.windowsCP1252.rawValue, String.Encoding.isoLatin1.rawValue], .allowLossyKey: false],
            convertedString: &converted, usedLossyConversion: &lossy
        )
        if raw != 0 { return Detection(encoding: String.Encoding(rawValue: raw), bomLength: 0) }
        return Detection(encoding: .windowsCP1252, bomLength: 0)
    }

    /// Whether the bytes are valid UTF-8, ignoring an incomplete character at the end.
    static func isValidUTF8Prefix(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            let length: Int
            switch byte {
            case 0x00...0x7F: length = 1
            case 0xC2...0xDF: length = 2
            case 0xE0...0xEF: length = 3
            case 0xF0...0xF4: length = 4
            default: return false
            }
            if index + length > bytes.count { return true }
            for offset in 1..<length where bytes[index + offset] & 0xC0 != 0x80 { return false }
            index += length
        }
        return true
    }

    /// The largest index ≤ count at which the bytes can be split without breaking a character.
    static func safeBoundary(_ data: Data, encoding: String.Encoding) -> Data.Index {
        let end = data.endIndex
        switch encoding {
        case .utf8:
            var index = end
            var steps = 0
            while index > data.startIndex, steps < 4 {
                let previous = data.index(before: index)
                let byte = data[previous]
                if byte & 0xC0 == 0x80 {
                    index = previous
                    steps += 1
                    continue
                }
                if byte >= 0xC0 {
                    // A lead byte: split before it unless its sequence is complete.
                    let length = byte >= 0xF0 ? 4 : (byte >= 0xE0 ? 3 : 2)
                    return data.distance(from: previous, to: end) >= length ? end : previous
                }
                return end
            }
            return end
        case .utf16, .utf16LittleEndian, .utf16BigEndian, .unicode:
            let count = data.count - data.count % 2
            var boundary = data.index(data.startIndex, offsetBy: count)
            // Do not split a surrogate pair.
            if count >= 2 {
                let littleEndian = encoding != .utf16BigEndian
                let high = littleEndian ? data[data.index(boundary, offsetBy: -1)] : data[data.index(boundary, offsetBy: -2)]
                if (0xD8...0xDB).contains(high) { boundary = data.index(boundary, offsetBy: -2) }
            }
            return boundary
        case .utf32, .utf32LittleEndian, .utf32BigEndian:
            return data.index(data.startIndex, offsetBy: data.count - data.count % 4)
        default:
            return end
        }
    }

    static func lossyDecode(_ data: Data, encoding: String.Encoding) -> String? {
        if encoding == .utf8 { return String(decoding: data, as: UTF8.self) }
        return String(data: data, encoding: encoding) ?? String(data: data, encoding: .windowsCP1252)
    }

    /// Decodes a whole document (HTML, web archives).
    static func decode(_ data: Data) -> String? {
        let detection = detect(data.prefix(1_048_576))
        let body = data.dropFirst(detection.bomLength)
        return String(data: Data(body), encoding: detection.encoding) ?? lossyDecode(Data(body), encoding: detection.encoding)
    }
}

/// Removes tags, scripts, styles and comments from HTML and decodes character references.
enum HTMLText {
    static func strip(_ html: String) -> String {
        var result = ""
        result.reserveCapacity(html.utf8.count / 2)
        var index = html.startIndex
        let lower = html.lowercased()
        func skip(through marker: String, from start: String.Index) -> String.Index {
            guard let range = lower.range(of: marker, range: start..<lower.endIndex) else { return html.endIndex }
            return range.upperBound
        }
        while index < html.endIndex {
            let character = html[index]
            if character == "<" {
                let rest = lower[index...]
                if rest.hasPrefix("<!--") {
                    index = skip(through: "-->", from: index)
                } else if rest.hasPrefix("<script") {
                    index = skip(through: "</script>", from: index)
                } else if rest.hasPrefix("<style") {
                    index = skip(through: "</style>", from: index)
                } else {
                    let end = html[index...].firstIndex(of: ">").map { html.index(after: $0) } ?? html.endIndex
                    let tag = lower[index..<end]
                    if tag.hasPrefix("<br") || tag.hasPrefix("<p") || tag.hasPrefix("</p") || tag.hasPrefix("<div") || tag.hasPrefix("</div")
                        || tag.hasPrefix("<li") || tag.hasPrefix("<tr") || tag.hasPrefix("<td") || tag.hasPrefix("<h") || tag.hasPrefix("</h") {
                        result.append("\n")
                    } else {
                        result.append(" ")
                    }
                    index = end
                }
                continue
            }
            if character == "&", let semicolon = html[index...].prefix(12).firstIndex(of: ";") {
                let entity = String(html[html.index(after: index)..<semicolon])
                if let decoded = decodeEntity(entity) {
                    result.append(decoded)
                    index = html.index(after: semicolon)
                    continue
                }
            }
            result.append(character)
            index = html.index(after: index)
        }
        return result
    }

    static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "auml": "ä", "ouml": "ö", "uuml": "ü", "Auml": "Ä",
        "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß", "eacute": "é", "egrave": "è", "aacute": "á", "agrave": "à", "ccedil": "ç", "ntilde": "ñ",
        "copy": "©", "reg": "®", "euro": "€", "mdash": "—", "ndash": "–", "hellip": "…", "laquo": "«", "raquo": "»", "bdquo": "„",
        "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’",
    ]

    static func decodeEntity(_ entity: String) -> String? {
        if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
            return UInt32(entity.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
        if entity.hasPrefix("#") {
            return UInt32(entity.dropFirst()).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
        return namedEntities[entity]
    }
}
