import AppKit
import ExplorerCore
import Foundation
import PDFKit
import UniformTypeIdentifiers

/// Reads the `PDF:` properties with PDFKit: page count and the document information dictionary.
enum PDFMetadataReader {
    static let keys: Set<PropertyKey> = [.pages, .title, .authors, .subject, .keywords, .programName, .contentCreated, .dateLastSaved]

    static func read(_ url: URL) -> [PropertyKey: PropertyValue] {
        guard let document = PDFDocument(url: url) else { return [:] }
        var result: [PropertyKey: PropertyValue] = [.pages: .integer(Int64(document.pageCount))]
        let attributes = document.documentAttributes ?? [:]
        func text(_ key: PDFDocumentAttribute) -> String? {
            guard let value = attributes[AnyHashable(key)] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let title = text(.titleAttribute) { result[.title] = .string(title) }
        if let author = text(.authorAttribute) { result[.authors] = .strings(OfficeDocumentReader.splitList(author, separators: [";"])) }
        if let subject = text(.subjectAttribute) { result[.subject] = .string(subject) }
        if let keywords = attributes[AnyHashable(PDFDocumentAttribute.keywordsAttribute)] {
            let list: [String]
            if let array = keywords as? [String] {
                list = array.flatMap { OfficeDocumentReader.splitList($0, separators: [",", ";"]) }
            } else if let string = keywords as? String {
                list = OfficeDocumentReader.splitList(string, separators: [",", ";"])
            } else {
                list = []
            }
            if !list.isEmpty { result[.keywords] = .strings(list) }
        }
        if let creator = text(.creatorAttribute) { result[.programName] = .string(creator) }
        if let created = attributes[AnyHashable(PDFDocumentAttribute.creationDateAttribute)] as? Date { result[.contentCreated] = .date(created) }
        if let modified = attributes[AnyHashable(PDFDocumentAttribute.modificationDateAttribute)] as? Date { result[.dateLastSaved] = .date(modified) }
        return result
    }
}

/// Reads the `OOXML:` properties: Office Open XML core, extended (app) and custom properties
/// (`docProps/core.xml`, `docProps/app.xml`, `docProps/custom.xml`), ODF `meta.xml`, and the
/// document attributes of RTF and Word 97 files through `NSAttributedString` (C.1.5 – C.1.7).
enum OfficeDocumentReader {
    static let keys: Set<PropertyKey> = [
        .title, .subject, .authors, .keywords, .comments, .lastSavedBy, .revisionNumber, .contentCreated, .dateLastSaved,
        .lastPrinted, .categories, .contentStatus, .language, .version, .programName, .pages, .wordCount, .characterCount,
        .lineCount, .paragraphCount, .slideCount, .noteCount, .hiddenSlideCount, .multimediaClipCount, .presentationFormat,
        .template, .totalEditingTime, .company, .manager, .scale, .linksDirty,
    ]

    /// Whether a file is an Office Open XML or OpenDocument package (by type or extension).
    static func isZipDocument(_ url: URL, contentType: UTType?) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ooxmlExtensions.contains(ext) || odfExtensions.contains(ext) { return true }
        guard let contentType else { return false }
        return contentType.identifier.hasPrefix("org.openxmlformats.") || contentType.identifier.hasPrefix("org.oasis-open.opendocument.")
    }

    static let ooxmlExtensions: Set<String> = ["docx", "docm", "dotx", "dotm", "xlsx", "xlsm", "xltx", "xltm", "pptx", "pptm", "potx", "ppsx", "ppsm"]
    static let odfExtensions: Set<String> = ["odt", "ott", "ods", "ots", "odp", "otp", "odg"]
    static let attributedStringExtensions: Set<String> = ["rtf", "doc", "wordml"]

    static func read(_ url: URL, contentType: UTType?) -> [PropertyKey: PropertyValue] {
        let ext = url.pathExtension.lowercased()
        if attributedStringExtensions.contains(ext) || contentType?.conforms(to: .rtf) == true {
            return readAttributedStringDocument(url)
        }
        guard let reader = try? ZipReader(url: url, maximumEntries: 100_000) else { return [:] }
        if reader.entry("meta.xml") != nil, reader.entry("docProps/core.xml") == nil {
            return readODF(reader)
        }
        return readOOXML(reader)
    }

    // MARK: OOXML

    static func readOOXML(_ reader: ZipReader) -> [PropertyKey: PropertyValue] {
        var result: [PropertyKey: PropertyValue] = [:]
        if let core = reader.data(at: "docProps/core.xml", maximumSize: 4 * 1_048_576) {
            let fields = XMLText.simpleFields(of: core)
            func first(_ name: String) -> String? { fields[name]?.first }
            if let value = first("dc:title") { result[.title] = .string(value) }
            if let value = first("dc:subject") { result[.subject] = .string(value) }
            if let value = first("dc:creator") { result[.authors] = .strings(splitList(value, separators: [";"])) }
            if let value = first("cp:keywords") {
                let list = splitList(value, separators: [",", ";"])
                if !list.isEmpty { result[.keywords] = .strings(list) }
            }
            if let value = first("dc:description") { result[.comments] = .string(value) }
            if let value = first("cp:lastModifiedBy") { result[.lastSavedBy] = .string(value) }
            if let value = first("cp:revision") { result[.revisionNumber] = .string(value) }
            if let value = first("dcterms:created").flatMap(ImageMetadataReader.iso8601Date) { result[.contentCreated] = .date(value) }
            if let value = first("dcterms:modified").flatMap(ImageMetadataReader.iso8601Date) { result[.dateLastSaved] = .date(value) }
            if let value = first("cp:lastPrinted").flatMap(ImageMetadataReader.iso8601Date) { result[.lastPrinted] = .date(value) }
            if let value = first("cp:category") {
                let list = splitList(value, separators: [";", ","])
                if !list.isEmpty { result[.categories] = .strings(list) }
            }
            if let value = first("cp:contentStatus") { result[.contentStatus] = .string(value) }
            if let value = first("dc:language") { result[.language] = .strings([value]) }
            if let value = first("cp:version") { result[.version] = .string(value) }
        }
        if let app = reader.data(at: "docProps/app.xml", maximumSize: 4 * 1_048_576) {
            let fields = XMLText.simpleFields(of: app)
            func first(_ name: String) -> String? { fields[name]?.first }
            func count(_ name: String) -> PropertyValue? { first(name).flatMap { Int64($0) }.map(PropertyValue.integer) }
            if let value = first("Application") { result[.programName] = .string(value) }
            if let value = count("Pages") { result[.pages] = value }
            if let value = count("Words") { result[.wordCount] = value }
            if let value = count("Characters") { result[.characterCount] = value }
            if let value = count("Lines") { result[.lineCount] = value }
            if let value = count("Paragraphs") { result[.paragraphCount] = value }
            if let value = count("Slides") { result[.slideCount] = value }
            if let value = count("Notes") { result[.noteCount] = value }
            if let value = count("HiddenSlides") { result[.hiddenSlideCount] = value }
            if let value = count("MMClips") { result[.multimediaClipCount] = value }
            if let value = first("PresentationFormat") { result[.presentationFormat] = .string(value) }
            if let value = first("Template") { result[.template] = .string(value) }
            if let minutes = first("TotalTime").flatMap(Double.init) { result[.totalEditingTime] = .duration(minutes * 60) }
            if let value = first("Company") { result[.company] = .string(value) }
            if let value = first("Manager") { result[.manager] = .string(value) }
            if let value = first("ScaleCrop").flatMap(bool) { result[.scale] = .bool(value) }
            if let value = first("LinksUpToDate").flatMap(bool) { result[.linksDirty] = .bool(!value) }
        }
        return result
    }

    /// The custom document properties of `docProps/custom.xml` (PANE-134).
    static func customProperties(_ url: URL) -> [CustomDocumentProperty] {
        guard let reader = try? ZipReader(url: url, maximumEntries: 100_000),
              let data = reader.data(at: "docProps/custom.xml", maximumSize: 4 * 1_048_576) else { return [] }
        return XMLText.elements(of: data, named: ["property"]).compactMap { element in
            guard let name = element.attributes["name"], !name.isEmpty else { return nil }
            let type = element.attributes["__valueType"] ?? "lpwstr"
            let value: PropertyValue
            switch type {
            case "i1", "i2", "i4", "i8", "int", "ui1", "ui2", "ui4", "ui8", "uint":
                value = Int64(element.text).map(PropertyValue.integer) ?? .string(element.text)
            case "r4", "r8", "decimal":
                value = Double(element.text).map(PropertyValue.number) ?? .string(element.text)
            case "bool":
                value = bool(element.text).map(PropertyValue.bool) ?? .string(element.text)
            case "filetime", "date":
                value = ImageMetadataReader.iso8601Date(element.text).map(PropertyValue.date) ?? .string(element.text)
            default:
                value = .string(element.text)
            }
            return CustomDocumentProperty(name: name, valueType: type, value: value)
        }
    }

    // MARK: ODF

    static func readODF(_ reader: ZipReader) -> [PropertyKey: PropertyValue] {
        guard let meta = reader.data(at: "meta.xml", maximumSize: 4 * 1_048_576) else { return [:] }
        var result: [PropertyKey: PropertyValue] = [:]
        let fields = XMLText.simpleFields(of: meta, below: "office:meta")
        func first(_ name: String) -> String? { fields[name]?.first }
        if let value = first("dc:title") { result[.title] = .string(value) }
        if let value = first("dc:subject") { result[.subject] = .string(value) }
        let creators = (fields["meta:initial-creator"] ?? []) + (fields["dc:creator"] ?? [])
        var uniqueCreators: [String] = []
        for creator in creators where !uniqueCreators.contains(creator) { uniqueCreators.append(creator) }
        if let initial = fields["meta:initial-creator"]?.first { result[.authors] = .strings([initial]) } else if !uniqueCreators.isEmpty {
            result[.authors] = .strings([uniqueCreators[0]])
        }
        if let last = fields["dc:creator"]?.first { result[.lastSavedBy] = .string(last) }
        let keywords = (fields["meta:keyword"] ?? []).flatMap { splitList($0, separators: [",", ";"]) }
        if !keywords.isEmpty { result[.keywords] = .strings(keywords) }
        if let value = first("dc:description") { result[.comments] = .string(value) }
        if let value = first("meta:creation-date").flatMap(ImageMetadataReader.iso8601Date) { result[.contentCreated] = .date(value) }
        if let value = first("dc:date").flatMap(ImageMetadataReader.iso8601Date) { result[.dateLastSaved] = .date(value) }
        if let value = first("meta:print-date").flatMap(ImageMetadataReader.iso8601Date) { result[.lastPrinted] = .date(value) }
        if let value = first("dc:language") { result[.language] = .strings([value]) }
        if let value = first("meta:generator") { result[.programName] = .string(value) }
        if let value = first("meta:editing-cycles") { result[.revisionNumber] = .string(value) }
        if let value = first("meta:editing-duration").flatMap(isoDuration) { result[.totalEditingTime] = .duration(value) }
        for element in XMLText.elements(of: meta, named: ["meta:document-statistic"]) {
            func count(_ name: String) -> PropertyValue? { element.attributes[name].flatMap { Int64($0) }.map(PropertyValue.integer) }
            if let value = count("meta:page-count") { result[.pages] = value }
            if let value = count("meta:word-count") { result[.wordCount] = value }
            if let value = count("meta:character-count") { result[.characterCount] = value }
            if let value = count("meta:paragraph-count") { result[.paragraphCount] = value }
        }
        return result
    }

    /// Parses an ISO 8601 duration such as "PT1H23M4S" or "P1DT2H" into seconds.
    static func isoDuration(_ text: String) -> Double? {
        guard text.hasPrefix("P") else { return nil }
        var seconds = 0.0
        var number = ""
        var inTime = false
        for character in text.dropFirst() {
            if character == "T" { inTime = true; continue }
            if character.isNumber || character == "." || character == "," {
                number.append(character == "," ? "." : character)
                continue
            }
            guard let value = Double(number) else { return nil }
            number = ""
            switch character {
            case "Y": seconds += value * 365 * 86_400
            case "M": seconds += inTime ? value * 60 : value * 30 * 86_400
            case "W": seconds += value * 7 * 86_400
            case "D": seconds += value * 86_400
            case "H": seconds += value * 3_600
            case "S": seconds += value
            default: return nil
            }
        }
        return number.isEmpty ? seconds : nil
    }

    // MARK: RTF and Word 97

    static func readAttributedStringDocument(_ url: URL) -> [PropertyKey: PropertyValue] {
        var attributes: NSDictionary?
        guard (try? NSAttributedString(url: url, options: [:], documentAttributes: &attributes)) != nil,
              let document = attributes as? [NSAttributedString.DocumentAttributeKey: Any] else { return [:] }
        var result: [PropertyKey: PropertyValue] = [:]
        func text(_ key: NSAttributedString.DocumentAttributeKey) -> String? {
            guard let value = document[key] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let value = text(.title) { result[.title] = .string(value) }
        if let value = text(.subject) { result[.subject] = .string(value) }
        if let value = text(.author) { result[.authors] = .strings(splitList(value, separators: [";"])) }
        if let keywords = document[.keywords] as? [String], !keywords.isEmpty { result[.keywords] = .strings(keywords) }
        if let value = text(.comment) { result[.comments] = .string(value) }
        if let value = text(.company) { result[.company] = .string(value) }
        if let value = text(.manager) { result[.manager] = .string(value) }
        if let value = document[.creationTime] as? Date { result[.contentCreated] = .date(value) }
        if let value = document[.modificationTime] as? Date { result[.dateLastSaved] = .date(value) }
        return result
    }

    // MARK: Helpers

    static func splitList(_ text: String, separators: Set<Character>) -> [String] {
        text.split(whereSeparator: { separators.contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func bool(_ text: String) -> Bool? {
        switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes": true
        case "false", "0", "no": false
        default: nil
        }
    }
}

/// A custom property of an Office document (`docProps/custom.xml`, PANE-134).
public struct CustomDocumentProperty: Sendable, Hashable {
    /// The property name as the document stores it.
    public var name: String
    /// The OOXML value type (`lpwstr`, `i4`, `bool`, `filetime` …).
    public var valueType: String
    /// The typed value.
    public var value: PropertyValue

    /// Creates a custom property.
    public init(name: String, valueType: String, value: PropertyValue) {
        self.name = name
        self.valueType = valueType
        self.value = value
    }
}

/// Reads the `MAIL:` properties of `.eml` and `.emlx` files: From, To, Cc, Subject, Date, the
/// first Received header and whether the message has attachments (C.1.15).
enum MailHeaderReader {
    static let keys: Set<PropertyKey> = [.from, .to, .cc, .subject, .dateSent, .dateReceived, .hasAttachments]

    static func isMailFile(_ url: URL, contentType: UTType?) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "eml" || ext == "emlx" { return true }
        guard let contentType else { return false }
        return contentType.identifier == "com.apple.mail.emlx" || contentType.identifier == "com.apple.mail.email"
    }

    static func read(_ url: URL) -> [PropertyKey: PropertyValue] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [:] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4 * 1_048_576) else { return [:] }
        return values(of: data, isEMLX: url.pathExtension.lowercased() == "emlx")
    }

    static func values(of rawData: Data, isEMLX: Bool) -> [PropertyKey: PropertyValue] {
        var data = rawData
        var trailingPlist: Data?
        if isEMLX, let newline = data.firstIndex(of: 0x0A), let length = Int(String(decoding: data[data.startIndex..<newline], as: UTF8.self).trimmingCharacters(in: .whitespaces)) {
            let start = data.index(after: newline)
            let end = min(data.endIndex, start + length)
            if end < data.endIndex { trailingPlist = data[end...] }
            data = data[start..<end]
        }
        let text = String(decoding: data, as: UTF8.self)
        let (headers, body) = parseHeaders(text)
        var result: [PropertyKey: PropertyValue] = [:]
        func addresses(_ name: String) -> [String] {
            headers.filter { $0.name == name }.flatMap { splitAddresses(decodeEncodedWords($0.value)) }
        }
        let from = addresses("from")
        if !from.isEmpty { result[.from] = .strings(from) }
        let to = addresses("to")
        if !to.isEmpty { result[.to] = .strings(to) }
        let cc = addresses("cc")
        if !cc.isEmpty { result[.cc] = .strings(cc) }
        if let subject = headers.first(where: { $0.name == "subject" }) {
            let decoded = decodeEncodedWords(subject.value).trimmingCharacters(in: .whitespaces)
            if !decoded.isEmpty { result[.subject] = .string(decoded) }
        }
        if let date = headers.first(where: { $0.name == "date" }).flatMap({ rfc2822Date($0.value) }) {
            result[.dateSent] = .date(date)
        }
        if let plist = trailingPlist,
           let dictionary = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
           let received = dictionary["date-received"] as? Double {
            result[.dateReceived] = .date(Date(timeIntervalSince1970: received))
        } else if let received = headers.first(where: { $0.name == "received" }), let semicolon = received.value.lastIndex(of: ";"),
                  let date = rfc2822Date(String(received.value[received.value.index(after: semicolon)...])) {
            result[.dateReceived] = .date(date)
        }
        result[.hasAttachments] = .bool(hasAttachment(body))
        return result
    }

    /// Unfolds the header block (continuation lines start with white space); names are lowercased.
    static func parseHeaders(_ text: String) -> (headers: [(name: String, value: String)], body: Substring) {
        var headers: [(name: String, value: String)] = []
        var body = Substring()
        var index = text.startIndex
        while index < text.endIndex {
            let lineEnd = text[index...].firstIndex(where: { $0 == "\n" || $0 == "\r\n" }) ?? text.endIndex
            let line = text[index..<lineEnd]
            let next = lineEnd < text.endIndex ? text.index(after: lineEnd) : text.endIndex
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                body = text[next...]
                break
            }
            if let first = line.first, first == " " || first == "\t", !headers.isEmpty {
                headers[headers.count - 1].value += " " + line.trimmingCharacters(in: .whitespaces)
            } else if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers.append((name, value))
            }
            index = next
        }
        return (headers, body)
    }

    /// Splits an address list at commas outside quotes and angle brackets.
    static func splitAddresses(_ value: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        var angleDepth = 0
        for character in value {
            switch character {
            case "\"": inQuotes.toggle(); current.append(character)
            case "<": angleDepth += 1; current.append(character)
            case ">": angleDepth = max(0, angleDepth - 1); current.append(character)
            case "," where !inQuotes && angleDepth == 0:
                result.append(current)
                current = ""
            default: current.append(character)
            }
        }
        result.append(current)
        return result.map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\"", with: "") }.filter { !$0.isEmpty }
    }

    /// Decodes RFC 2047 encoded words (`=?UTF-8?B?…?=`, `=?ISO-8859-1?Q?…?=`).
    static func decodeEncodedWords(_ value: String) -> String {
        guard value.contains("=?") else { return value }
        var result = ""
        var rest = Substring(value)
        while let start = rest.range(of: "=?") {
            result += rest[..<start.lowerBound]
            let afterStart = rest[start.upperBound...]
            let parts = afterStart.split(separator: "?", maxSplits: 3, omittingEmptySubsequences: false)
            guard parts.count >= 4, parts[3].hasPrefix("=") else {
                result += "=?"
                rest = afterStart
                continue
            }
            let charset = String(parts[0])
            let encoding = parts[1].uppercased()
            let encoded = String(parts[2])
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
            let stringEncoding = cfEncoding == kCFStringEncodingInvalidId ? String.Encoding.utf8 : String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
            var decodedData: Data?
            if encoding == "B" {
                decodedData = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters)
            } else if encoding == "Q" {
                decodedData = quotedPrintable(encoded.replacingOccurrences(of: "_", with: " "))
            }
            result += decodedData.flatMap { String(data: $0, encoding: stringEncoding) } ?? encoded
            let consumed = parts[0].count + parts[1].count + parts[2].count + 3 + 1
            rest = afterStart.dropFirst(consumed)
            // White space between adjacent encoded words is removed (RFC 2047 §6.2).
            if rest.drop(while: { $0 == " " || $0 == "\t" }).hasPrefix("=?") { rest = rest.drop(while: { $0 == " " || $0 == "\t" }) }
        }
        result += rest
        return result
    }

    static func quotedPrintable(_ text: String) -> Data {
        var bytes: [UInt8] = []
        let characters = Array(text.utf8)
        var index = 0
        while index < characters.count {
            let byte = characters[index]
            if byte == UInt8(ascii: "="), index + 2 < characters.count,
               let value = UInt8(String(decoding: characters[(index + 1)...(index + 2)], as: UTF8.self), radix: 16) {
                bytes.append(value)
                index += 3
            } else {
                bytes.append(byte)
                index += 1
            }
        }
        return Data(bytes)
    }

    /// Parses an RFC 2822 date ("Tue, 14 May 2024 10:30:00 +0200", optional weekday and seconds).
    static func rfc2822Date(_ text: String) -> Date? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let comment = trimmed.firstIndex(of: "(") { trimmed = String(trimmed[..<comment]).trimmingCharacters(in: .whitespaces) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm Z", "d MMM yyyy HH:mm Z", "EEE, d MMM yy HH:mm:ss Z"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }

    /// Whether the body has a MIME part with `Content-Disposition: attachment` or a named part
    /// of a `multipart/mixed` message.
    static func hasAttachment(_ body: Substring) -> Bool {
        let lower = body.lowercased()
        if lower.contains("content-disposition: attachment") || lower.contains("content-disposition:attachment") { return true }
        return lower.contains("content-disposition: inline;") && lower.contains("filename=")
    }
}

/// Reads the `BNDL:` properties of bundles: versions, names, copyright, Get Info string and the
/// executable architectures (C.1.14).
enum BundleInfoReader {
    static let keys: Set<PropertyKey> = [.version, .fileVersion, .productVersion, .productName, .copyright, .fileDescription, .architecture]

    static func read(_ url: URL) -> [PropertyKey: PropertyValue] {
        guard let bundle = Bundle(url: url) else { return [:] }
        let info = bundle.infoDictionary ?? [:]
        var result: [PropertyKey: PropertyValue] = [:]
        func text(_ key: String) -> String? {
            guard let value = (bundle.localizedInfoDictionary?[key] ?? info[key]) as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let value = text("CFBundleShortVersionString") {
            result[.version] = .string(value)
            result[.productVersion] = .string(value)
        }
        if let value = text("CFBundleVersion") { result[.fileVersion] = .string(value) }
        if let value = text("CFBundleDisplayName") ?? text("CFBundleName") { result[.productName] = .string(value) }
        if let value = text("NSHumanReadableCopyright") { result[.copyright] = .string(value) }
        if let value = text("CFBundleGetInfoString") { result[.fileDescription] = .string(value) }
        if let architectures = bundle.executableArchitectures?.map(\.intValue), !architectures.isEmpty {
            let arm = architectures.contains(Int(NSBundleExecutableArchitectureARM64))
            let intel = architectures.contains(Int(NSBundleExecutableArchitectureX86_64))
            if arm && intel {
                result[.architecture] = .string("universal")
            } else if arm {
                result[.architecture] = .string("appleSilicon")
            } else if intel {
                result[.architecture] = .string("intel")
            }
        }
        return result
    }
}

/// Reads the `xattr:` fallbacks that belong to the metadata chains: the Finder comment, the star
/// rating and the download origin (C.1.4, C.1.5).
enum ExtendedAttributeReader {
    static let keys: Set<PropertyKey> = [.comments, .rating, .whereFrom]

    static func read(_ url: URL) -> [PropertyKey: PropertyValue] {
        var result: [PropertyKey: PropertyValue] = [:]
        if let comment = plistValue("com.apple.metadata:kMDItemFinderComment", of: url) as? String, !comment.isEmpty {
            result[.comments] = .string(comment)
        }
        if let rating = plistValue("com.apple.metadata:kMDItemStarRating", of: url) as? NSNumber {
            result[.rating] = .rating(min(max(rating.intValue, 0), 5))
        }
        if let origins = plistValue("com.apple.metadata:kMDItemWhereFroms", of: url) as? [String] {
            let list = origins.filter { !$0.isEmpty }
            if !list.isEmpty { result[.whereFrom] = .strings(list) }
        }
        return result
    }

    /// The property-list value of an extended attribute (without following symbolic links).
    static func plistValue(_ name: String, of url: URL) -> Any? {
        guard let data = attribute(name, of: url) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil)
    }

    static func attribute(_ name: String, of url: URL) -> Data? {
        url.withUnsafeFileSystemRepresentation { path -> Data? in
            guard let path else { return nil }
            let size = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
            guard size > 0, size < 16 * 1_048_576 else { return nil }
            var data = Data(count: size)
            let read = data.withUnsafeMutableBytes { buffer in
                getxattr(path, name, buffer.baseAddress, size, 0, XATTR_NOFOLLOW)
            }
            guard read > 0 else { return nil }
            return data.prefix(read)
        }
    }
}
