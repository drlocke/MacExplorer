import AppKit
import CoreGraphics
import ExplorerCore
import Foundation
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Recognizes text in images (scanned PDFs, photos of documents).
public protocol TextRecognizing: Sendable {
    func recognizeText(in image: CGImage) async throws -> String
}

/// The production recognizer: Vision `RecognizeTextRequest` (accurate, language correction).
public struct VisionTextRecognizer: TextRecognizing {
    public init() {}

    public func recognizeText(in image: CGImage) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let observations = try await ImageRequestHandler(image).perform(request)
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

/// The document families of the AI Actions document group (DEV-130, DEV-135).
public enum DocumentTextKind: String, Sendable, Hashable {
    case pdf
    /// RTF, RTFD, DOC, DOCX, ODT (AppKit text importers, off the main thread).
    case attributedText
    /// HTML and web archives (WebKit importer, main thread).
    case webDocument
    /// Plain text, Markdown, source code.
    case plainText
    /// PowerPoint (`ppt/slides/*.xml`).
    case presentation
    /// Excel (`xl/sharedStrings.xml`, inline strings).
    case spreadsheet
    /// Images (text recognition).
    case image

    /// The kind of a content type, `nil` when unsupported.
    public static func kind(of type: UTType) -> DocumentTextKind? {
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .html) || type.conforms(to: .webArchive) { return .webDocument }
        if type.conforms(to: .rtf) || type.conforms(to: .rtfd) || type.conforms(to: .flatRTFD) { return .attributedText }
        let identifier = type.identifier
        if identifier == "org.openxmlformats.wordprocessingml.document" || identifier == "com.microsoft.word.doc"
            || identifier == "org.oasis-open.opendocument.text" {
            return .attributedText
        }
        if identifier == "org.openxmlformats.presentationml.presentation" { return .presentation }
        if identifier == "org.openxmlformats.spreadsheetml.sheet" { return .spreadsheet }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .text) || type.conforms(to: .sourceCode) || type.conforms(to: .json) || type.conforms(to: .xml) {
            return .plainText
        }
        if let markdown = UTType("net.daringfireball.markdown"), type.conforms(to: markdown) { return .plainText }
        return nil
    }

    /// The kind of a file (content type, then extension).
    public static func kind(of url: URL) -> DocumentTextKind? {
        if let type = ImageRotator.contentType(of: url), let kind = kind(of: type) { return kind }
        if ["md", "markdown", "mdown"].contains(url.pathExtension.lowercased()) { return .plainText }
        return nil
    }
}

/// Extracts the text of documents for Summarize and Ask About This File (DEV-135, DEV-136).
///
/// Cloud-only files are never downloaded implicitly: they fail with `notDownloaded`, and the
/// panel asks the user to download first. Everything runs on a private queue with the
/// dataless-file policy off.
public final class DocumentTextExtractor: Sendable {
    /// The PDF pages recognized as images when a PDF has no text layer.
    public static let maximumRecognizedPages = 20

    private let archiveListing: (any ArchiveListing)?
    private let textRecognizer: any TextRecognizing
    private let queue = IntegrationSupport.makeQueue("documentText", qos: .userInitiated)

    /// - Parameters:
    ///   - archiveListing: reads ZIP entries of PPTX/XLSX (ExplorerFileSystem's `ArchiveReader`);
    ///     `nil` disables those formats.
    ///   - textRecognizer: recognizes text in images and scanned pages.
    public init(archiveListing: (any ArchiveListing)? = nil, textRecognizer: any TextRecognizing = VisionTextRecognizer()) {
        self.archiveListing = archiveListing
        self.textRecognizer = textRecognizer
    }

    /// The document's text; throws `unsupported` for unsupported types and `notDownloaded` for
    /// cloud-only files. Empty documents return an empty string.
    public func text(of url: URL) async throws(ExplorerError) -> String {
        guard let kind = DocumentTextKind.kind(of: url) else { throw ExplorerError(.unsupported, url: url) }
        if Self.isCloudOnly(url) { throw ExplorerError(.notDownloaded, url: url) }
        do {
            let text: String
            switch kind {
            case .pdf: text = try await pdfText(url)
            case .attributedText: text = try await IntegrationSupport.runWithoutMaterializing(on: queue) { try Self.attributedText(of: url, onMain: false) }
            case .webDocument: text = try await MainActor.run { try Self.attributedText(of: url, onMain: true) }
            case .plainText: text = try await IntegrationSupport.runWithoutMaterializing(on: queue) { try Self.plainText(of: url) }
            case .presentation: text = try await officeText(url, entryPrefix: "ppt/slides/slide", sectionTitle: { loc("ai.section.slide \($0)") })
            case .spreadsheet: text = try await spreadsheetText(url)
            case .image: text = try await imageText(url)
            }
            return Self.normalized(text)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    // MARK: - Formats

    static func isCloudOnly(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
              values.isUbiquitousItem == true
        else { return false }
        return values.ubiquitousItemDownloadingStatus == .notDownloaded
    }

    private func pdfText(_ url: URL) async throws -> String {
        let (text, pages) = try await IntegrationSupport.runWithoutMaterializing(on: queue) { () -> (String, [CGImage]) in
            guard let document = PDFDocument(url: url) else { throw ExplorerError(.corrupt, url: url) }
            let text = document.string ?? ""
            guard text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, document.pageCount > 0 else { return (text, []) }
            // No text layer (scanned): render the first pages for text recognition.
            let pages = (0..<min(document.pageCount, Self.maximumRecognizedPages)).compactMap { index -> CGImage? in
                guard let page = document.page(at: index) else { return nil }
                let bounds = page.bounds(for: .mediaBox)
                let size = NSSize(width: bounds.width * 2, height: bounds.height * 2)
                return page.thumbnail(of: size, for: .mediaBox).cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
            return (text, pages)
        }
        guard !pages.isEmpty else { return text }
        var recognized: [String] = []
        for page in pages { recognized.append(try await textRecognizer.recognizeText(in: page)) }
        return recognized.joined(separator: "\n\n")
    }

    static func attributedText(of url: URL, onMain: Bool) throws -> String {
        let data = try Data(contentsOf: url)
        var options: [NSAttributedString.DocumentReadingOptionKey: Any] = [:]
        if let type = documentType(of: url) { options[.documentType] = type }
        if onMain { options[.characterEncoding] = String.Encoding.utf8.rawValue }
        if url.pathExtension.lowercased() == "rtfd" || (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            return try NSAttributedString(url: url, options: options, documentAttributes: nil).string
        }
        return try NSAttributedString(data: data, options: options, documentAttributes: nil).string
    }

    static func documentType(of url: URL) -> NSAttributedString.DocumentType? {
        switch url.pathExtension.lowercased() {
        case "rtf": .rtf
        case "rtfd": .rtfd
        case "docx": .officeOpenXML
        case "doc": .docFormat
        case "odt": .openDocument
        case "html", "htm": .html
        case "webarchive": .webArchive
        default: nil
        }
    }

    /// Plain text with encoding detection: the declared/BOM encoding, UTF-8, then Windows Latin 1.
    static func plainText(of url: URL) throws -> String {
        var encoding = String.Encoding.utf8
        if let text = try? String(contentsOf: url, usedEncoding: &encoding) { return text }
        let data = try Data(contentsOf: url)
        if let text = String(data: data, encoding: .utf8) { return text }
        return String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }

    private func entries(of url: URL) async throws -> [String] {
        guard let archiveListing else { throw ExplorerError(.unsupported, url: url) }
        return try await archiveListing.contents(of: url, password: nil).entries.filter { !$0.isDirectory }.map(\.path)
    }

    private func entryData(_ path: String, of url: URL) async throws -> Data {
        guard let archiveListing else { throw ExplorerError(.unsupported, url: url) }
        var data = Data()
        for try await chunk in archiveListing.entryData(path, in: url, password: nil, maximumSize: 64 * 1024 * 1024) { data.append(chunk) }
        return data
    }

    /// The `<a:t>` text of the numbered slide parts, one section per slide.
    private func officeText(_ url: URL, entryPrefix: String, sectionTitle: (Int) -> String) async throws -> String {
        let parts = try await entries(of: url)
            .compactMap { path -> (Int, String)? in
                guard path.hasPrefix(entryPrefix), path.hasSuffix(".xml") else { return nil }
                let number = path.dropFirst(entryPrefix.count).dropLast(4)
                return Int(number).map { ($0, path) }
            }
            .sorted { $0.0 < $1.0 }
        var sections: [String] = []
        for (number, path) in parts {
            let text = OfficeXMLText.text(of: try await entryData(path, of: url), elementNames: ["a:t"])
            if !text.isEmpty { sections.append(sectionTitle(number) + "\n" + text) }
        }
        return sections.joined(separator: "\n\n")
    }

    /// Shared strings plus inline strings of every sheet.
    private func spreadsheetText(_ url: URL) async throws -> String {
        let paths = try await entries(of: url)
        var parts: [String] = []
        if paths.contains("xl/sharedStrings.xml") {
            parts.append(OfficeXMLText.text(of: try await entryData("xl/sharedStrings.xml", of: url), elementNames: ["t"]))
        }
        for path in paths.filter({ $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") }).sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            let inline = OfficeXMLText.text(of: try await entryData(path, of: url), elementNames: ["t"])
            if !inline.isEmpty { parts.append(inline) }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private func imageText(_ url: URL) async throws -> String {
        let image = try await IntegrationSupport.runWithoutMaterializing(on: queue) { try BackgroundActions.loadUpright(url) }
        return try await textRecognizer.recognizeText(in: image)
    }

    /// Collapses runs of blank lines and trims.
    static func normalized(_ text: String) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var result: [String] = []
        var blank = 0
        for line in lines {
            if line.isEmpty {
                blank += 1
                if blank == 1, !result.isEmpty { result.append("") }
            } else {
                blank = 0
                result.append(line)
            }
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Collects the character data of selected elements of an Office XML part (paragraphs of
/// `a:p`/`w:p` become lines).
final class OfficeXMLText: NSObject, XMLParserDelegate {
    private let elementNames: Set<String>
    private var inside = 0
    private var current = ""
    private var lines: [String] = []

    private init(elementNames: Set<String>) {
        self.elementNames = elementNames
    }

    static func text(of data: Data, elementNames: Set<String>) -> String {
        let collector = OfficeXMLText(elementNames: elementNames)
        let parser = XMLParser(data: data)
        parser.delegate = collector
        parser.shouldProcessNamespaces = false
        _ = parser.parse()
        collector.endParagraph()
        return collector.lines.joined(separator: "\n")
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        if elementNames.contains(elementName) { inside += 1 }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        if elementNames.contains(elementName) {
            inside = max(0, inside - 1)
            if elementName == "t" { endParagraph() }
        }
        if elementName == "a:p" || elementName == "w:p" || elementName == "si" { endParagraph() }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inside > 0 { current += string }
    }

    fileprivate func endParagraph() {
        let line = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !line.isEmpty { lines.append(line) }
        current = ""
    }
}
