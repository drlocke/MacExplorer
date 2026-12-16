import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSearch

/// The content search engine for crawled scopes (SRCH-037, SRCH-059, SRCH-066, SRCH-072).
struct TextExtractorTests {
    let directory: TemporaryDirectory

    init() throws {
        directory = try TemporaryDirectory()
    }

    func item(_ url: URL) -> FileItem {
        FileManagerDirectoryEnumerator.makeItem(url) ?? FileItem(url: url, kind: .file)
    }

    func matcher(_ extractor: TextExtractor = TextExtractor()) -> ContentMatcher {
        ContentMatcher(extractor: extractor)
    }

    func contains(_ url: URL, _ term: String, isPhrase: Bool = false, extractor: TextExtractor = TextExtractor()) -> Bool {
        matcher(extractor).matches(item(url), text: term, isPhrase: isPhrase, comparison: isPhrase ? .contains : .wordStartsWith)
    }

    @Test func plainTextInEveryEncoding() throws {
        let utf8 = directory.url("utf8.txt")
        try Data("Die Rechnung für März".utf8).write(to: utf8)
        let utf16 = directory.url("utf16.txt")
        try "Größe invoice".data(using: .utf16)!.write(to: utf16)
        let latin1 = directory.url("latin1.txt")
        try "Straße Rechnungsdatum Übersicht".data(using: .isoLatin1)!.write(to: latin1)
        #expect(contains(utf8, "rechnung"))
        #expect(contains(utf8, "marz"))
        #expect(contains(utf16, "invoice"))
        // Folding maps ß to ss and drops the diaeresis, like the evaluator.
        #expect(contains(utf16, "grosse"))
        #expect(contains(utf16, "größe"))
        #expect(contains(latin1, "übersicht"))
        #expect(contains(latin1, "rechnungs"))
        #expect(!contains(latin1, "datum"))
    }

    @Test func structuredTextFormats() throws {
        let csv = try directory.createFile("data.csv", contents: "name,amount\ninvoice,42\n")
        let json = try directory.createFile("data.json", contents: #"{"title": "quarterly budget"}"#)
        let markdown = try directory.createFile("notes.md", contents: "# Heading\n\nSome *emphasis* invoice text.")
        let html = try directory.createFile("page.html", contents: "<html><head><title>T</title><style>.invoice{}</style></head><body><p class=\"secret\">Visible&nbsp;words &amp; more</p><script>var hidden = 1;</script></body></html>")
        let xml = try directory.createFile("feed.xml", contents: "<root><item>payload</item></root>")
        #expect(contains(csv, "invoice"))
        #expect(contains(json, "budget"))
        #expect(contains(markdown, "emphasis"))
        #expect(contains(html, "visible"))
        #expect(contains(html, "more"))
        #expect(!contains(html, "secret"))
        #expect(!contains(html, "hidden"))
        #expect(!contains(html, "invoice"))
        #expect(contains(xml, "payload"))
    }

    @Test func pdfRtfAndOfficeFormats() throws {
        let pdf = try Fixtures.writePDF(to: directory.url("doc.pdf"), pages: 3)
        #expect(contains(pdf, "page"))
        let rtf = try DocumentFixtures.writeRTF(to: directory.url("doc.rtf"), text: "Rich text with invoice words")
        #expect(contains(rtf, "invoice"))
        let docx = try DocumentFixtures.writeDOCX(to: directory.url("doc.docx"), in: directory, text: "The quarterly results are good")
        #expect(contains(docx, "quarterly results", isPhrase: true))
        #expect(contains(docx, "second"))
        let odt = try DocumentFixtures.writeODT(to: directory.url("doc.odt"), in: directory, text: "Open document invoice")
        #expect(contains(odt, "invoice"))
        let xlsx = try DocumentFixtures.writeXLSX(to: directory.url("sheet.xlsx"), in: directory, sharedString: "Revenue forecast")
        #expect(contains(xlsx, "forecast"))
        #expect(contains(xlsx, "inline"))
        let pptx = try DocumentFixtures.writePPTX(to: directory.url("deck.pptx"), in: directory, slideText: "Roadmap slide")
        #expect(contains(pptx, "roadmap"))
    }

    @Test func webArchivesUseTheMainResource() throws {
        let archive: [String: Any] = ["WebMainResource": [
            "WebResourceData": Data("<html><body><p>Archived invoice page</p></body></html>".utf8), "WebResourceTextEncodingName": "UTF-8",
            "WebResourceMIMEType": "text/html", "WebResourceURL": "https://example.com",
        ]]
        let url = directory.url("page.webarchive")
        try PropertyListSerialization.data(fromPropertyList: archive, format: .binary, options: 0).write(to: url)
        #expect(contains(url, "invoice"))
    }

    @Test func termsSpanningChunkBoundariesAreFound() throws {
        // SRCH-072: a term across the chunk boundary (1 KB chunks here, 1 MB in production).
        let url = directory.url("large.txt")
        var text = String(repeating: "x", count: 1_020)
        text += " boundaryterm tail"
        try Data(text.utf8).write(to: url)
        let extractor = TextExtractor(chunkSize: 1_024)
        #expect(contains(url, "boundaryterm", extractor: extractor))
        var chunks = 0
        _ = extractor.scan(item(url)) { _ in
            chunks += 1
            return false
        }
        #expect(chunks == 2)
    }

    @Test func multiByteCharactersAtChunkBoundariesSurvive() throws {
        let url = directory.url("umlauts.txt")
        let text = String(repeating: "ä", count: 700) + " größenordnung"
        try Data(text.utf8).write(to: url)
        #expect(contains(url, "größenordnung", extractor: TextExtractor(chunkSize: 1_025)))
    }

    @Test func timeoutsAndDisabledFormatsDoNotMatch() throws {
        let url = try directory.createFile("note.txt", contents: "invoice")
        #expect(!contains(url, "invoice", extractor: TextExtractor(timeout: .zero)))
        let pdf = try Fixtures.writePDF(to: directory.url("doc.pdf"))
        var formats = Set(AppSettings.ContentExtractor.defaultSelection)
        formats.remove(.pdf)
        #expect(!contains(pdf, "page", extractor: TextExtractor(enabledExtractors: formats)))
        #expect(TextExtractor(enabledExtractors: formats).extractor(for: item(pdf)) == nil)
    }

    @Test func imageTextOnlyWithTheSetting() throws {
        let url = try Fixtures.writeImage(to: directory.url("scan.png"))
        #expect(TextExtractor().extractor(for: item(url)) == nil)
        #expect(TextExtractor(recognizesTextInImages: true).extractor(for: item(url)) == .imageText)
    }

    @Test func formatKinds() {
        #expect(TextExtractor.extractorKind(fileExtension: "swift", contentType: .swiftSource) == .sourceCode)
        #expect(TextExtractor.extractorKind(fileExtension: "txt", contentType: .plainText) == .plainText)
        #expect(TextExtractor.extractorKind(fileExtension: "docx", contentType: nil) == .docx)
        #expect(TextExtractor.extractorKind(fileExtension: "bin", contentType: .data) == nil)
        #expect(TextExtractor.extractorKind(fileExtension: "htm", contentType: nil) == .html)
    }

    @Test func wholeTextOfAFile() throws {
        let url = try directory.createFile("t.txt", contents: "hello world")
        #expect(TextExtractor().text(of: item(url)) == "hello world")
        #expect(TextExtractor().text(of: FileItem(url: directory.url("missing.txt"), kind: .file)) == nil)
    }
}

struct ContentMatcherTests {
    let directory: TemporaryDirectory

    init() throws {
        directory = try TemporaryDirectory()
    }

    struct Query {
        var text: String
        var isPhrase: Bool
        var comparison: SearchQuery.Operator
    }

    func query(_ text: String, phrase: Bool = false, _ comparison: SearchQuery.Operator = .wordStartsWith) -> Query {
        Query(text: text, isPhrase: phrase, comparison: comparison)
    }

    @Test func comparisonSemantics() throws {
        let url = try directory.createFile("t.txt", contents: "The   quarterly\nresults of groundwork are final.")
        let item = try #require(FileManagerDirectoryEnumerator.makeItem(url))
        let matcher = ContentMatcher()
        #expect(matcher.matches(item, query("quart")))
        #expect(!matcher.matches(item, query("uarterly")))
        #expect(matcher.matches(item, query("quarterly results", phrase: true)))
        #expect(!matcher.matches(item, query("results quarterly", phrase: true)))
        #expect(!matcher.matches(item, query("quarterly resu", phrase: true)))
        #expect(matcher.matches(item, query("round", .contains)))
        #expect(!matcher.matches(item, query("round", .wordEqual)))
        #expect(matcher.matches(item, query("final", .wordEqual)))
        #expect(matcher.matches(item, query("work", .endsWith)))
        #expect(matcher.matches(item, query("zzz", .notContains)))
        #expect(!matcher.matches(item, query("round", .notContains)))
        #expect(matcher.matches(item, query("g*work", .wildcard)))
        #expect(!matcher.matches(item, query("a", .less)))
    }

    @Test func diacriticsFollowTheSetting() throws {
        let url = try directory.createFile("t.txt", contents: "Résumé attached")
        let item = try #require(FileManagerDirectoryEnumerator.makeItem(url))
        #expect(ContentMatcher().matches(item, query("resume")))
        #expect(!ContentMatcher(distinguishesDiacritics: true).matches(item, query("resume")))
        #expect(ContentMatcher(distinguishesDiacritics: true).matches(item, query("résumé")))
    }

    @Test func sizeLimitAndDatalessFiles() throws {
        let url = try directory.createFile("t.txt", contents: "invoice")
        var item = try #require(FileManagerDirectoryEnumerator.makeItem(url))
        #expect(!ContentMatcher(sizeLimit: 3).matches(item, query("invoice")))
        item.flags.insert(.dataless)
        #expect(!ContentMatcher().matches(item, query("invoice")))
        #expect(!ContentMatcher().isSearchable(item))
    }

    @Test func phraseVerificationBudget() throws {
        // SRCH-037: only the first N Spotlight candidates are verified; later ones pass.
        let url = try directory.createFile("t.txt", contents: "unrelated words")
        let item = try #require(FileManagerDirectoryEnumerator.makeItem(url))
        let matcher = ContentMatcher(phraseVerificationLimit: 2)
        #expect(!matcher.matches(item, query("exact phrase", phrase: true)))
        #expect(!matcher.matches(item, query("exact phrase", phrase: true)))
        #expect(matcher.matches(item, query("exact phrase", phrase: true)))
    }

    @Test func extractedTextIsCachedForFurtherTerms() throws {
        let url = try directory.createFile("t.txt", contents: "alpha beta")
        let item = try #require(FileManagerDirectoryEnumerator.makeItem(url))
        let matcher = ContentMatcher()
        #expect(matcher.matches(item, query("alpha")))
        try Data("gamma".utf8).write(to: url)
        // Same version (modification date and size unchanged in the item): the cache answers.
        #expect(matcher.matches(item, query("beta")))
    }
}

struct TextDecodingTests {
    @Test func detection() {
        #expect(TextDecoding.detect(Data([0xEF, 0xBB, 0xBF, 0x41])).encoding == .utf8)
        #expect(TextDecoding.detect(Data([0xEF, 0xBB, 0xBF, 0x41])).bomLength == 3)
        #expect(TextDecoding.detect(Data([0xFF, 0xFE, 0x41, 0x00])).encoding == .utf16LittleEndian)
        #expect(TextDecoding.detect(Data([0xFE, 0xFF, 0x00, 0x41])).encoding == .utf16BigEndian)
        #expect(TextDecoding.detect(Data("plain ascii".utf8)).encoding == .utf8)
        #expect(TextDecoding.detect("Stra\u{00DF}e".data(using: .isoLatin1)!).encoding != .utf8)
    }

    @Test func utf8Validation() {
        #expect(TextDecoding.isValidUTF8Prefix(Data("äöü".utf8)))
        #expect(TextDecoding.isValidUTF8Prefix(Data([0xC3])))
        #expect(!TextDecoding.isValidUTF8Prefix(Data([0xFF, 0x41])))
    }

    @Test func safeBoundaries() {
        let data = Data("aä".utf8)
        #expect(TextDecoding.safeBoundary(data, encoding: .utf8) == data.endIndex)
        let cut = data.prefix(2)
        #expect(TextDecoding.safeBoundary(cut, encoding: .utf8) == 1)
        #expect(TextDecoding.safeBoundary(Data([0x41, 0x00, 0x42]), encoding: .utf16LittleEndian) == 2)
    }
}

struct HTMLTextTests {
    @Test func stripsTagsScriptsAndEntities() {
        let text = HTMLText.strip("<p>A&amp;B</p><!-- c --><script>x()</script><style>p{}</style>&#65;&#x42;&euro;<br>end")
        #expect(text.contains("A&B"))
        #expect(!text.contains("x()"))
        #expect(!text.contains("p{}"))
        #expect(!text.contains(" c "))
        #expect(text.contains("AB€"))
        #expect(text.contains("end"))
    }
}

extension ContentMatcher {
    func matches(_ item: FileItem, _ query: ContentMatcherTests.Query) -> Bool {
        matches(item, text: query.text, isPhrase: query.isPhrase, comparison: query.comparison)
    }
}
