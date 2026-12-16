import AppKit
import CoreGraphics
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// A language model that records every session and request; it never touches the network.
final class RecordingLanguageModel: LanguageModelProviding, @unchecked Sendable {
    struct Request: Hashable {
        var instructions: String
        var prompt: String
        var streamed: Bool
    }

    private let lock = NSLock()
    private var _requests: [Request] = []
    private var _sessions = 0
    var availability: AIModelAvailability
    let contextSize: Int

    init(availability: AIModelAvailability = .available, contextSize: Int = 4096) {
        self.availability = availability
        self.contextSize = contextSize
    }

    var requests: [Request] { lock.withLock { _requests } }
    var sessionCount: Int { lock.withLock { _sessions } }

    func supportsLanguage(_ languageCode: String) -> Bool { ["en", "de"].contains(languageCode) }
    func tokenCount(for text: String) async -> Int? { nil }

    func makeSession(instructions: String) -> any LanguageModelSessioning {
        lock.withLock { _sessions += 1 }
        return Session(model: self, instructions: instructions)
    }

    fileprivate func record(_ request: Request) -> Int {
        lock.withLock {
            _requests.append(request)
            return _requests.count
        }
    }

    struct Session: LanguageModelSessioning {
        let model: RecordingLanguageModel
        let instructions: String

        func respond(to prompt: String) async throws -> String {
            let number = model.record(Request(instructions: instructions, prompt: prompt, streamed: false))
            return "Partial summary \(number)."
        }

        func streamResponse(to prompt: String) -> AsyncThrowingStream<String, any Error> {
            _ = model.record(Request(instructions: instructions, prompt: prompt, streamed: true))
            return AsyncThrowingStream { continuation in
                for snapshot in ["The", "The document", "The document is short."] { continuation.yield(snapshot) }
                continuation.finish()
            }
        }
    }
}

/// Reads ZIP entries with `/usr/bin/unzip` (stands in for ExplorerFileSystem's ArchiveReader).
struct UnzipArchiveListing: ArchiveListing {
    func contents(of archive: URL, password: ArchivePassword?) async throws -> ArchiveContents {
        let names = try Fixtures.run("/usr/bin/unzip", ["-Z1", archive.path]).split(whereSeparator: \.isNewline).map(String.init)
        return ArchiveContents(archiveURL: archive, format: .zip, entries: names.map { ArchiveEntry(path: $0, isDirectory: $0.hasSuffix("/")) })
    }

    func entryData(_ entryPath: String, in archive: URL, password: ArchivePassword?, maximumSize: Int64?) -> AsyncThrowingStream<Data, any Error> {
        AsyncThrowingStream { continuation in
            do {
                continuation.yield(Data(try Fixtures.run("/usr/bin/unzip", ["-p", archive.path, entryPath]).utf8))
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }
}

struct FixedTextRecognizer: TextRecognizing {
    var text: String
    func recognizeText(in image: CGImage) async throws -> String { text }
}

enum DocumentFixtures {
    static func office(_ files: [String: String], to url: URL, in directory: TemporaryDirectory) throws -> URL {
        let folder = directory.url(UUID().uuidString)
        for (path, contents) in files {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents.write(to: file, atomically: true, encoding: .utf8)
        }
        return try Fixtures.writeZip(of: folder, to: url)
    }

    static func slide(_ texts: [String]) -> String {
        let runs = texts.map { "<a:p><a:r><a:t>\($0)</a:t></a:r></a:p>" }.joined()
        return #"<?xml version="1.0"?><p:sld xmlns:p="p" xmlns:a="a"><p:cSld><p:spTree><p:sp><p:txBody>"# + runs
            + "</p:txBody></p:sp></p:spTree></p:cSld></p:sld>"
    }

    static func attributed(_ text: String, type: NSAttributedString.DocumentType, to url: URL) throws -> URL {
        let string = NSAttributedString(string: text)
        let data = try string.data(from: NSRange(location: 0, length: string.length), documentAttributes: [.documentType: type])
        try data.write(to: url)
        return url
    }
}

@Suite(.timeLimit(.minutes(3)))
struct DocumentTextExtractorTests {
    let extractor = DocumentTextExtractor(archiveListing: UnzipArchiveListing(), textRecognizer: FixedTextRecognizer(text: "Recognized text"))

    @Test func pdfPlainTextAndMarkdown() async throws {
        let directory = try TemporaryDirectory()
        let pdf = try Fixtures.writePDF(to: directory.url("Report.pdf"), pages: 2)
        let pdfText = try await extractor.text(of: pdf)
        #expect(pdfText.contains("Page 1") && pdfText.contains("Page 2"))
        let markdown = try directory.createFile("Notes.md", contents: "# Title\n\n\n\nSome *markdown* text.\r\n")
        #expect(try await extractor.text(of: markdown) == "# Title\n\nSome *markdown* text.")
        let latin1 = directory.url("latin1.txt")
        try Data([0x47, 0x72, 0xFC, 0xDF, 0x65]).write(to: latin1)
        #expect(try await extractor.text(of: latin1) == "Grüße")
        let swift = try directory.createFile("main.swift", contents: "let greeting = \"Hi\"")
        #expect(try await extractor.text(of: swift) == "let greeting = \"Hi\"")
    }

    @Test func wordRTFAndHTMLDocuments() async throws {
        let directory = try TemporaryDirectory()
        let docx = try DocumentFixtures.attributed("Quarterly report\nRevenue grew.", type: .officeOpenXML, to: directory.url("Report.docx"))
        #expect(try await extractor.text(of: docx) == "Quarterly report\nRevenue grew.")
        let rtf = try DocumentFixtures.attributed("Rich text body", type: .rtf, to: directory.url("Letter.rtf"))
        #expect(try await extractor.text(of: rtf) == "Rich text body")
        let html = try directory.createFile("Page.html", contents: "<html><body><h1>Title</h1><p>Body text</p></body></html>")
        let htmlText = try await extractor.text(of: html)
        #expect(htmlText.contains("Title") && htmlText.contains("Body text"))
    }

    @Test func presentationsAndSpreadsheets() async throws {
        let directory = try TemporaryDirectory()
        let pptx = try DocumentFixtures.office([
            "ppt/slides/slide1.xml": DocumentFixtures.slide(["Welcome", "Agenda"]),
            "ppt/slides/slide2.xml": DocumentFixtures.slide(["Results"]),
            "ppt/slides/slide10.xml": DocumentFixtures.slide(["Thanks"]),
            "ppt/slides/_rels/slide1.xml.rels": "<Relationships/>",
        ], to: directory.url("Deck.pptx"), in: directory)
        let deck = try await LocalizationOverride.withLanguage("en") { try await extractor.text(of: pptx) }
        #expect(deck == "Slide 1\nWelcome\nAgenda\n\nSlide 2\nResults\n\nSlide 10\nThanks")
        let xlsx = try DocumentFixtures.office([
            "xl/sharedStrings.xml": "<sst><si><t>Revenue</t></si><si><t>Costs</t></si></sst>",
            "xl/worksheets/sheet1.xml": "<worksheet><sheetData><row><c t=\"inlineStr\"><is><t>Inline note</t></is></c></row></sheetData></worksheet>",
        ], to: directory.url("Budget.xlsx"), in: directory)
        #expect(try await extractor.text(of: xlsx) == "Revenue\nCosts\n\nInline note")
        let withoutArchives = DocumentTextExtractor(archiveListing: nil, textRecognizer: FixedTextRecognizer(text: ""))
        await #expect(throws: ExplorerError.self) { try await withoutArchives.text(of: xlsx) }
    }

    @Test func imagesAndScannedPagesAreRecognized() async throws {
        let directory = try TemporaryDirectory()
        let image = try Fixtures.writeImage(to: directory.url("Scan.png"), type: .png)
        #expect(try await extractor.text(of: image) == "Recognized text")
        let unsupported = try directory.createFile("archive.zip", contents: "PK")
        await #expect(throws: ExplorerError.self) { try await extractor.text(of: unsupported) }
    }

    @Test func documentKinds() {
        #expect(DocumentTextKind.kind(of: URL(fileURLWithPath: "/a.pdf")) == .pdf)
        #expect(DocumentTextKind.kind(of: URL(fileURLWithPath: "/a.docx")) == .attributedText)
        #expect(DocumentTextKind.kind(of: URL(fileURLWithPath: "/a.odt")) == .attributedText)
        #expect(DocumentTextKind.kind(of: URL(fileURLWithPath: "/a.pptx")) == .presentation)
        #expect(DocumentTextKind.kind(of: URL(fileURLWithPath: "/a.xlsx")) == .spreadsheet)
        #expect(DocumentTextKind.kind(of: URL(fileURLWithPath: "/a.markdown")) == .plainText)
        #expect(DocumentTextKind.kind(of: URL(fileURLWithPath: "/a.htm")) == .webDocument)
        #expect(DocumentTextKind.kind(of: URL(fileURLWithPath: "/a.heic")) == .image)
        #expect(DocumentTextKind.kind(of: URL(fileURLWithPath: "/a.dmg")) == nil)
    }
}

@Suite(.timeLimit(.minutes(3)))
struct AIActionsTests {
    let directory: TemporaryDirectory
    init() throws { directory = try TemporaryDirectory() }

    func actions(_ model: RecordingLanguageModel) -> AIActions {
        AIActions(model: model, extractor: DocumentTextExtractor(archiveListing: UnzipArchiveListing(), textRecognizer: FixedTextRecognizer(text: "")))
    }

    func collect(_ stream: AsyncThrowingStream<SummaryEvent, any Error>) async throws -> [SummaryEvent] {
        var events: [SummaryEvent] = []
        for try await event in stream { events.append(event) }
        return events
    }

    @Test func theSubmenuContentsFollowTheSelectionAndSettings() throws {
        let photo = directory.url("a.jpg"), png = directory.url("b.png"), pdf = directory.url("c.pdf"), text = directory.url("d.txt")
        let archive = directory.url("e.zip")
        func actions(_ urls: [URL], enabled: Bool = true, disabled: Set<AppSettings.AIActionID> = [], model: AIModelAvailability = .available,
                     lookUp: Bool = true) -> [AppSettings.AIActionID] {
            AIActionsCatalog.actions(for: urls, enabled: enabled, disabledActions: disabled, modelAvailability: model, visualLookUpSupported: lookUp)
        }
        #expect(actions([photo]) == [.removeBackground, .blurBackground, .visualLookUp])
        #expect(actions([photo, png]) == [.removeBackground])
        #expect(actions([pdf]) == [.summarize, .askAboutFile])
        #expect(actions([text]) == [.summarize, .askAboutFile])
        #expect(actions([pdf, text]).isEmpty)
        #expect(actions([photo, pdf]).isEmpty)
        #expect(actions([archive]).isEmpty)
        #expect(actions([photo], enabled: false).isEmpty)
        #expect(actions([photo], disabled: [.blurBackground]) == [.removeBackground, .visualLookUp])
        #expect(actions([pdf], model: .unavailable(.appleIntelligenceNotEnabled)).isEmpty)
        #expect(actions([photo], model: .unavailable(.appleIntelligenceNotEnabled)) == [.removeBackground, .blurBackground, .visualLookUp])
        #expect(actions([photo], lookUp: false) == [.removeBackground, .blurBackground])
        #expect(AIActionsCatalog.command(for: .summarize) == .toolsSummarize)
        #expect(AIActionsCatalog.command(for: .visualLookUp) == .imageVisualLookUp)
    }

    @Test func theUnavailableExplanationIsLocalized() {
        #expect(AIActionsCatalog.unavailableExplanation(.available) == nil)
        LocalizationOverride.withLanguage("en") {
            #expect(AIActionsCatalog.unavailableExplanation(.unavailable(.appleIntelligenceNotEnabled))
                == ["Turn on Apple Intelligence in System Settings to use AI actions."])
            #expect(AIActionsCatalog.unavailableExplanation(.unavailable(.deviceNotEligible))?.last == "This Mac doesn’t support Apple Intelligence.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(AIActionsCatalog.unavailableExplanation(.unavailable(.appleIntelligenceNotEnabled))
                == ["Aktiviere Apple Intelligence in den Systemeinstellungen, um KI-Aktionen zu verwenden."])
            #expect(AIActionsCatalog.unavailableExplanation(.unavailable(.modelNotReady))?.count == 2)
        }
    }

    @Test func aShortDocumentIsSummarizedInOneStreamingRequest() async throws {
        let model = RecordingLanguageModel()
        let file = try directory.createFile("Notes.md", contents: "# Plan\n\nShip the release on Friday.")
        let events = try await collect(actions(model).summarize(file, languageCode: "en"))
        #expect(events.first == .extractingText)
        #expect(events.last == .finished("The document is short."))
        #expect(events.contains(.text("The document")))
        #expect(model.requests.count == 1)
        #expect(model.requests[0].streamed)
        #expect(model.requests[0].prompt.contains("Ship the release on Friday."))
        #expect(model.requests[0].instructions.hasSuffix("Answer in English."))
    }

    @Test func germanRequestsGermanOutput() async throws {
        let model = RecordingLanguageModel()
        let file = try directory.createFile("Notiz.txt", contents: "Die Besprechung ist am Montag.")
        _ = try await collect(actions(model).summarize(file, languageCode: "de"))
        #expect(model.requests.first?.instructions.hasSuffix("Antworte auf Deutsch.") == true)
        #expect(LocalizationOverride.withLanguage("de") { AIActions.appLanguageCode } == "de")
    }

    @Test func aLongDocumentIsSummarizedWithMapReduce() async throws {
        let model = RecordingLanguageModel(contextSize: 600)
        let paragraph = String(repeating: "This sentence describes one detail of the long report. ", count: 12)
        let text = (1...12).map { "Section \($0). " + paragraph }.joined(separator: "\n\n")
        let file = try directory.createFile("Long.txt", contents: text)
        let events = try await collect(actions(model).summarize(file, languageCode: "en"))
        let mapCalls = model.requests.filter { !$0.streamed }
        #expect(mapCalls.count > 1, "the fake records more than one request")
        #expect(model.requests.last?.streamed == true)
        #expect(model.requests.last?.prompt.hasPrefix("Combine these partial summaries") == true)
        #expect(events.contains { if case .summarizingPart(1, _) = $0 { true } else { false } })
        #expect(events.last == .finished("The document is short."))
    }

    @Test func emptyDocumentsAndAnUnavailableModelFail() async throws {
        let empty = try directory.createFile("Empty.txt", contents: "   \n")
        do {
            _ = try await collect(actions(RecordingLanguageModel()).summarize(empty))
            Issue.record("expected no text")
        } catch let error as ExplorerError {
            #expect(error.underlyingDescription == AIActions.noTextMessage("Empty.txt"))
        }
        LocalizationOverride.withLanguage("en") { #expect(AIActions.noTextMessage("X.pdf") == "There’s no text to summarize in “X.pdf”.") }
        LocalizationOverride.withLanguage("de") { #expect(AIActions.noTextMessage("X.pdf") == "„X.pdf“ enthält keinen Text zum Zusammenfassen.") }
        let unavailable = RecordingLanguageModel(availability: .unavailable(.appleIntelligenceNotEnabled))
        let file = try directory.createFile("Text.txt", contents: "Content")
        await #expect(throws: (any Error).self) { _ = try await collect(actions(unavailable).summarize(file)) }
        #expect(unavailable.requests.isEmpty)
        LocalizationOverride.withLanguage("de") { #expect(AIActions.onDeviceNote == "Zusammenfassung auf diesem Mac erstellt.") }
    }

    @Test func askKeepsOneSessionPerFileAndSendsTheDocument() async throws {
        let model = RecordingLanguageModel()
        let file = try directory.createFile("Contract.txt", contents: "The contract ends on 31 December. Payment is due monthly.")
        let session = try await actions(model).askSession(for: file, languageCode: "en")
        for try await _ in await session.ask("When does the contract end?") {}
        for try await _ in await session.ask("How is payment due?") {}
        #expect(model.sessionCount == 1)
        #expect(model.requests.count == 2)
        #expect(model.requests[0].instructions.contains("The contract ends on 31 December."))
        #expect(model.requests[0].instructions.contains("[Section 1]"))
        #expect(model.requests[1].prompt == "How is payment due?")
        #expect(!actions(model).supportsImageQuestions, "image questions need macOS 27")
    }

    @Test func longDocumentsSendTheMostRelevantSections() async throws {
        let model = RecordingLanguageModel(contextSize: 700)
        let filler = String(repeating: "General remarks about the project and its many unrelated aspects. ", count: 10)
        let text = (1...10).map { index in index == 7 ? "Budget: the warranty lasts three years." : "Part \(index). " + filler }.joined(separator: "\n\n")
        let file = try directory.createFile("Manual.txt", contents: text)
        let session = try await actions(model).askSession(for: file, languageCode: "de")
        for try await _ in await session.ask("How long does the warranty last?") {}
        let prompt = try #require(model.requests.first?.prompt)
        #expect(prompt.contains("the warranty lasts three years"))
        #expect(prompt.hasSuffix("Question: How long does the warranty last?"))
        #expect(model.requests.first?.instructions.hasSuffix("Antworte auf Deutsch.") == true)
        #expect(!(model.requests.first?.instructions.contains("[Section 1]") ?? true))
    }

    @Test func chunking() {
        let chunker = TextChunker(maximumTokens: 100)
        #expect(chunker.chunks(of: "  ").isEmpty)
        #expect(chunker.chunks(of: "short") == ["short"])
        let long = (1...40).map { "Sentence number \($0) is here." }.joined(separator: " ")
        let chunks = chunker.chunks(of: long)
        #expect(chunks.count > 1)
        #expect(chunks.allSatisfy { $0.count <= chunker.maximumCharacters })
        #expect(chunks.joined(separator: " ").contains("Sentence number 40"))
        let unbroken = String(repeating: "x", count: 1000)
        #expect(TextChunker(maximumTokens: 100).chunks(of: unbroken).count == 4)
        #expect(TextChunker.budget(forContextSize: 4096) == 2252)
        #expect(TextChunker.estimatedTokens("abcdef") == 2)
    }

    @Test func visualLookUpTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(VisualLookUpService.noResultsMessage == "No results found for this image.")
            #expect(VisualLookUpService.webSearchConsent == "This uploads the image to the search engine.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(VisualLookUpService.noResultsMessage == "Für dieses Bild wurden keine Ergebnisse gefunden.")
            #expect(VisualLookUpService.webSearchConsent == "Dabei wird das Bild zur Suchmaschine hochgeladen.")
        }
    }

    @Test func theSystemModelReportsItsAvailabilityWithoutCrashing() {
        let model = SystemLanguageModelProvider()
        switch model.availability {
        case .available: #expect(model.contextSize > 0)
        case .unavailable(let reason): #expect(AIUnavailableReason.allCasesForTest.contains(reason))
        }
    }
}

extension AIUnavailableReason {
    static let allCasesForTest: [AIUnavailableReason] = [.deviceNotEligible, .appleIntelligenceNotEnabled, .modelNotReady, .notSupportedOnThisMac]
}
