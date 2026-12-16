import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// The AI Actions submenu (DEV-130): which actions apply to a selection.
public enum AIActionsCatalog {
    /// The command of an action.
    public static func command(for action: AppSettings.AIActionID) -> CommandID {
        switch action {
        case .removeBackground: .imageRemoveBackground
        case .blurBackground: .imageBlurBackground
        case .visualLookUp: .imageVisualLookUp
        case .summarize: .toolsSummarize
        case .askAboutFile: .toolsAskAboutFile
        }
    }

    /// Actions that need Apple Intelligence (hidden while it is unavailable, DEV-137).
    public static let appleIntelligenceActions: Set<AppSettings.AIActionID> = [.summarize, .askAboutFile]

    /// The actions of the submenu in menu order; empty = the submenu is hidden.
    ///
    /// Images (JPEG, PNG, HEIC, TIFF, WebP): Remove Background (any number), Blur Background
    /// and Visual Look Up (one image). Documents: Summarize and Ask About This File (one
    /// document). A mixed selection offers the actions all items support.
    public static func actions(
        for urls: [URL], enabled: Bool, disabledActions: Set<AppSettings.AIActionID>, modelAvailability: AIModelAvailability,
        visualLookUpSupported: Bool
    ) -> [AppSettings.AIActionID] {
        guard enabled, !urls.isEmpty else { return [] }
        let single = urls.count == 1
        let allImages = urls.allSatisfy(BackgroundActions.supports)
        let allDocuments = urls.allSatisfy { url in
            guard let kind = DocumentTextKind.kind(of: url) else { return false }
            return kind != .image || !BackgroundActions.supports(url)
        }
        var actions: [AppSettings.AIActionID] = []
        if allImages {
            actions.append(.removeBackground)
            if single { actions.append(.blurBackground) }
            if single, visualLookUpSupported { actions.append(.visualLookUp) }
        }
        if allDocuments, single {
            actions += [.summarize, .askAboutFile]
        }
        return actions.filter { action in
            !disabledActions.contains(action) && (!appleIntelligenceActions.contains(action) || modelAvailability.isAvailable)
        }
    }

    /// Settings ▸ Integrations ▸ AI actions while Apple Intelligence is unavailable: "Turn on
    /// Apple Intelligence in System Settings to use AI actions." plus the reason.
    public static func unavailableExplanation(_ availability: AIModelAvailability) -> [String]? {
        guard case .unavailable(let reason) = availability else { return nil }
        return [loc("ai.unavailable.turnOn")] + [reason.detail].compactMap { $0 }
    }
}

/// Progress of Summarize (DEV-135).
public enum SummaryEvent: Sendable, Hashable {
    /// Reading the document's text.
    case extractingText
    /// Summarizing part `index` of `count` (map phase of long documents).
    case summarizingPart(index: Int, count: Int)
    /// The summary so far (cumulative).
    case text(String)
    /// The complete summary.
    case finished(String)
}

/// Summarize and Ask About This File (DEV-135, DEV-136, DEV-137): on-device only, no network.
///
/// Answers use the app language (the instructions add "Antworte auf Deutsch." for German).
/// Long documents are summarized with map-reduce over chunks sized to the context window.
public final class AIActions: Sendable {
    private let model: any LanguageModelProviding
    private let extractor: DocumentTextExtractor

    /// - Parameters:
    ///   - model: the language model (tests inject a fake that records requests).
    ///   - extractor: extracts document text.
    public init(model: any LanguageModelProviding = SystemLanguageModelProvider(), extractor: DocumentTextExtractor = DocumentTextExtractor()) {
        self.model = model
        self.extractor = extractor
    }

    /// The model's availability (re-read at launch and on app activation).
    public var availability: AIModelAvailability { model.availability }

    /// Whether image questions are possible (they need prompt attachments of macOS 27; this
    /// build targets the macOS 26 SDK, so the option is not offered).
    public var supportsImageQuestions: Bool { false }

    /// The language MacExplorer's own strings use ("en" or "de"); answers follow it.
    public static var appLanguageCode: String { IntegrationSupport.appLanguage }

    /// The directive that makes the model answer in the app language.
    public static func languageDirective(for languageCode: String) -> String {
        languageCode == "de" ? "Antworte auf Deutsch." : "Answer in English."
    }

    /// The summary instructions for a language.
    public static func summaryInstructions(languageCode: String) -> String {
        "You summarize documents for the user of a file manager. Write a concise, faithful summary as plain text: "
            + "one short paragraph, followed by up to five bullet points with the key facts when the document has them. "
            + "Use only information from the document. " + languageDirective(for: languageCode)
    }

    /// "Summary created on this Mac." / „Zusammenfassung auf diesem Mac erstellt.“
    public static var onDeviceNote: String { loc("ai.summary.onDevice") }

    /// "There’s no text to summarize in “X”."
    public static func noTextMessage(_ name: String) -> String { loc("ai.summary.noText \(name)") }

    /// Streams the summary of a document (DEV-135).
    public func summarize(_ url: URL, languageCode: String = AIActions.appLanguageCode) -> AsyncThrowingStream<SummaryEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: SummaryEvent.self)
        let model = model, extractor = extractor
        let task = Task {
            do {
                guard model.availability.isAvailable else { throw ExplorerError(.unsupported, url: url) }
                continuation.yield(.extractingText)
                let text = try await extractor.text(of: url)
                guard !text.isEmpty else {
                    throw ExplorerError(.unsupported, url: url, underlyingDescription: Self.noTextMessage(url.lastPathComponent))
                }
                let summary = try await Self.mapReduce(text, model: model, languageCode: languageCode, continuation: continuation)
                continuation.yield(.finished(summary))
                continuation.finish()
            } catch {
                continuation.finish(throwing: ExplorerError(error, url: url))
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// Summarizes `text`: directly when it fits one chunk, otherwise each chunk first and then
    /// the partial summaries (recursively until they fit).
    static func mapReduce(_ text: String, model: any LanguageModelProviding, languageCode: String,
                          continuation: AsyncThrowingStream<SummaryEvent, any Error>.Continuation) async throws -> String {
        let chunker = TextChunker(maximumTokens: TextChunker.budget(forContextSize: model.contextSize))
        var parts = chunker.chunks(of: text)
        let instructions = summaryInstructions(languageCode: languageCode)
        while parts.count > 1 {
            var summaries: [String] = []
            for (index, part) in parts.enumerated() {
                try Task.checkCancellation()
                continuation.yield(.summarizingPart(index: index + 1, count: parts.count))
                let session = model.makeSession(instructions: instructions)
                summaries.append(try await session.respond(to: "Summarize this part of a longer document:\n\n" + part))
            }
            let combined = summaries.joined(separator: "\n\n")
            let next = chunker.chunks(of: combined)
            // Guarantee progress even if the partial summaries do not shrink.
            parts = next.count >= parts.count ? [String(combined.prefix(chunker.maximumCharacters))] : next
            if parts.count == 1 {
                return try await stream(prompt: "Combine these partial summaries of one document into a single summary:\n\n" + parts[0],
                                        instructions: instructions, model: model, continuation: continuation)
            }
        }
        guard let only = parts.first else { return "" }
        return try await stream(prompt: "Summarize this document:\n\n" + only, instructions: instructions, model: model, continuation: continuation)
    }

    static func stream(prompt: String, instructions: String, model: any LanguageModelProviding,
                       continuation: AsyncThrowingStream<SummaryEvent, any Error>.Continuation) async throws -> String {
        var latest = ""
        for try await snapshot in model.makeSession(instructions: instructions).streamResponse(to: prompt) {
            latest = snapshot
            continuation.yield(.text(snapshot))
        }
        return latest
    }

    /// Opens an Ask About This File session for a document (DEV-136); the panel keeps it while
    /// it is open.
    public func askSession(for url: URL, languageCode: String = AIActions.appLanguageCode) async throws(ExplorerError) -> DocumentQuestionSession {
        guard model.availability.isAvailable else { throw ExplorerError(.unsupported, url: url) }
        let text = try await extractor.text(of: url)
        guard !text.isEmpty else {
            throw ExplorerError(.unsupported, url: url, underlyingDescription: Self.noTextMessage(url.lastPathComponent))
        }
        return DocumentQuestionSession(url: url, text: text, model: model, languageCode: languageCode)
    }
}

/// One Ask About This File conversation (DEV-136): the document is split into numbered
/// sections; short documents go into the instructions whole, long ones contribute the sections
/// that match the question best (keyword ranking). Answers cite section numbers when possible.
public actor DocumentQuestionSession {
    public let url: URL
    public let sections: [String]
    private let model: any LanguageModelProviding
    private let languageCode: String
    private let fitsWhole: Bool
    private let budgetCharacters: Int
    private var session: (any LanguageModelSessioning)?

    init(url: URL, text: String, model: any LanguageModelProviding, languageCode: String) {
        self.url = url
        self.model = model
        self.languageCode = languageCode
        let budget = TextChunker.budget(forContextSize: model.contextSize)
        let sectionChunker = TextChunker(maximumTokens: max(64, budget / 4))
        self.sections = sectionChunker.chunks(of: text)
        self.budgetCharacters = Int(Double(budget) * TextChunker.charactersPerToken)
        self.fitsWhole = text.count <= budgetCharacters
    }

    /// The session's instructions (with the whole document when it fits).
    var instructions: String {
        var text = "You answer questions about the document “\(url.lastPathComponent)” for the user of a file manager. "
            + "Answer only from the document's sections below. Mention the section number you used, like [Section 2]. "
            + "If the document does not contain the answer, say so. " + AIActions.languageDirective(for: languageCode)
        if fitsWhole { text += "\n\n" + Self.labelled(sections.indices.map { ($0, sections[$0]) }) }
        return text
    }

    /// Asks a question; the answer streams as cumulative snapshots.
    public func ask(_ question: String) -> AsyncThrowingStream<String, any Error> {
        let prompt = fitsWhole ? question : "Relevant sections:\n\n" + Self.labelled(relevantSections(for: question)) + "\n\nQuestion: " + question
        let current = session ?? model.makeSession(instructions: instructions)
        session = current
        return current.streamResponse(to: prompt)
    }

    /// The sections most relevant to a question, in document order, within the budget.
    func relevantSections(for question: String) -> [(Int, String)] {
        let terms = Self.terms(question)
        let ranked = sections.indices.map { index -> (Int, Int) in
            let words = Self.terms(sections[index])
            return (index, terms.reduce(0) { $0 + (words.contains($1) ? 1 : 0) })
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        var chosen: [Int] = []
        var used = 0
        for (index, _) in ranked {
            let length = sections[index].count
            if used + length > budgetCharacters { continue }
            chosen.append(index)
            used += length
        }
        return chosen.sorted().map { ($0, sections[$0]) }
    }

    static func labelled(_ sections: [(Int, String)]) -> String {
        sections.map { "[Section \($0.0 + 1)]\n\($0.1)" }.joined(separator: "\n\n")
    }

    /// Lowercased words of at least three letters.
    static func terms(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 3 })
    }
}

/// The image analysis behind Visual Look Up (DEV-131). Production: VisionKit's `ImageAnalyzer`
/// with `.visualLookUp`, supplied by the image viewer that shows `ImageAnalysisOverlayView`;
/// tests inject a fake.
public protocol VisualLookUpAnalyzing: Sendable {
    /// Whether the device supports image analysis (`ImageAnalyzer.isSupported`).
    @MainActor var isSupported: Bool { get }
    /// Whether the image at `url` has Visual Look Up results.
    @MainActor func hasResults(for url: URL) async throws -> Bool
}

/// Visual Look Up (DEV-131): whether an image has Look Up subjects. The overlay itself is shown
/// by the image viewer (`ImageAnalysisOverlayView`); Apple servers are used for the results,
/// which the privacy note says.
///
/// ExplorerSystem deliberately does not link VisionKit: VisionKit loads ContactsUI and
/// ContactsUICore into the process (VisionKitCore → DataDetectors → QuickLookUI → ScreenTimeUI →
/// ContactsUI), and realizing their classes runs `+[CNContactStore initialize]`, which opens the
/// user's address book in any process with Contacts access (INSIGHTS.md, Platform). The analyzer
/// is therefore injected by the component that shows the overlay and links VisionKit anyway;
/// without one, Visual Look Up is unsupported.
public final class VisualLookUpService: Sendable {
    private let analyzer: (any VisualLookUpAnalyzing)?

    /// - Parameter analyzer: the VisionKit analysis; `nil` = Visual Look Up is unavailable.
    public init(analyzer: (any VisualLookUpAnalyzing)? = nil) {
        self.analyzer = analyzer
    }

    /// Whether the device supports image analysis.
    @MainActor
    public var isSupported: Bool { analyzer?.isSupported ?? false }

    /// Whether the image has Visual Look Up results.
    @MainActor
    public func hasResults(for url: URL) async throws(ExplorerError) -> Bool {
        guard let analyzer, analyzer.isSupported else { return false }
        do {
            return try await analyzer.hasResults(for: url)
        } catch {
            throw ExplorerError(error, url: url)
        }
    }

    /// "No results found for this image."
    public static var noResultsMessage: String { loc("ai.lookUp.noResults") }
    /// The consent before the web-search fallback: "This uploads the image to the search engine."
    public static var webSearchConsent: String { loc("ai.lookUp.webSearchConsent") }
    /// "Visual Look Up uses Apple servers to find results."
    public static var privacyNote: String { loc("ai.lookUp.privacyNote") }
}
