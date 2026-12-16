import ExplorerCore
import Foundation
#if arch(arm64) && canImport(FoundationModels)
import FoundationModels
#endif

/// Whether the on-device language model can be used (DEV-137).
public enum AIModelAvailability: Sendable, Hashable {
    case available
    case unavailable(AIUnavailableReason)

    public var isAvailable: Bool { self == .available }
}

/// Why the Apple Intelligence actions are hidden (DEV-137).
public enum AIUnavailableReason: String, Sendable, Hashable {
    /// The Mac does not support Apple Intelligence.
    case deviceNotEligible
    /// Apple Intelligence is turned off in System Settings.
    case appleIntelligenceNotEnabled
    /// The model is still downloading or preparing.
    case modelNotReady
    /// This build or architecture has no Foundation Models support (Intel Macs).
    case notSupportedOnThisMac

    /// The reason line under the Settings explanation, `nil` when the main line says it all.
    public var detail: String? {
        switch self {
        case .deviceNotEligible: loc("ai.unavailable.deviceNotEligible")
        case .modelNotReady: loc("ai.unavailable.modelNotReady")
        case .notSupportedOnThisMac: loc("ai.unavailable.notSupported")
        case .appleIntelligenceNotEnabled: nil
        }
    }
}

/// A conversation with the language model; tests inject fakes that record prompts.
public protocol LanguageModelSessioning: Sendable {
    /// The complete answer to a prompt.
    func respond(to prompt: String) async throws -> String
    /// The answer as cumulative snapshots (each element is the whole text so far).
    func streamResponse(to prompt: String) -> AsyncThrowingStream<String, any Error>
}

/// The on-device language model; tests inject fakes (§6.8.20 rule 6).
public protocol LanguageModelProviding: Sendable {
    /// Checked at launch and on app activation.
    var availability: AIModelAvailability { get }
    /// Whether the model supports a language ("en", "de").
    func supportsLanguage(_ languageCode: String) -> Bool
    /// The context window in tokens.
    var contextSize: Int { get }
    /// The token count of a text, `nil` when the system cannot measure it (before macOS 26.4).
    func tokenCount(for text: String) async -> Int?
    /// A new session with instructions.
    func makeSession(instructions: String) -> any LanguageModelSessioning
}

/// The production model: `SystemLanguageModel.default` of Foundation Models on Apple silicon;
/// on other architectures it always reports ``AIUnavailableReason/notSupportedOnThisMac``.
public struct SystemLanguageModelProvider: LanguageModelProviding {
    /// The context window of the on-device model in tokens, used when the system reports none.
    public static let fallbackContextSize = 4096

    public init() {}

    #if arch(arm64) && canImport(FoundationModels)
    public var availability: AIModelAvailability {
        switch SystemLanguageModel.default.availability {
        case .available: return .available
        case .unavailable(.deviceNotEligible): return .unavailable(.deviceNotEligible)
        case .unavailable(.appleIntelligenceNotEnabled): return .unavailable(.appleIntelligenceNotEnabled)
        case .unavailable(.modelNotReady): return .unavailable(.modelNotReady)
        case .unavailable: return .unavailable(.modelNotReady)
        }
    }

    public func supportsLanguage(_ languageCode: String) -> Bool {
        SystemLanguageModel.default.supportedLanguages.contains { $0.languageCode?.identifier == languageCode }
    }

    /// The model's context window; the on-device model's 4,096 tokens when the system reports
    /// none (seen on macOS 27.0.1: `contextSize` 0 while the model reports itself available).
    public var contextSize: Int {
        let reported = SystemLanguageModel.default.contextSize
        return reported > 0 ? reported : Self.fallbackContextSize
    }

    public func tokenCount(for text: String) async -> Int? {
        if #available(macOS 26.4, *) {
            return try? await SystemLanguageModel.default.tokenCount(for: text)
        }
        return nil
    }

    public func makeSession(instructions: String) -> any LanguageModelSessioning {
        FoundationModelSession(session: LanguageModelSession(instructions: instructions))
    }
    #else
    public var availability: AIModelAvailability { .unavailable(.notSupportedOnThisMac) }
    public func supportsLanguage(_ languageCode: String) -> Bool { false }
    public var contextSize: Int { Self.fallbackContextSize }
    public func tokenCount(for text: String) async -> Int? { nil }
    public func makeSession(instructions: String) -> any LanguageModelSessioning { UnavailableSession() }
    #endif
}

#if arch(arm64) && canImport(FoundationModels)
/// A Foundation Models session (one request at a time, as the framework requires).
final class FoundationModelSession: LanguageModelSessioning, @unchecked Sendable {
    private let session: LanguageModelSession

    init(session: LanguageModelSession) {
        self.session = session
    }

    func respond(to prompt: String) async throws -> String {
        try await session.respond(to: prompt).content
    }

    func streamResponse(to prompt: String) -> AsyncThrowingStream<String, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: String.self)
        let session = session
        let task = Task {
            do {
                for try await snapshot in session.streamResponse(to: prompt) {
                    continuation.yield(snapshot.content)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }
}
#else
/// The session of a build without Foundation Models.
struct UnavailableSession: LanguageModelSessioning {
    func respond(to prompt: String) async throws -> String { throw ExplorerError(.unsupported) }
    func streamResponse(to prompt: String) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { $0.finish(throwing: ExplorerError(.unsupported)) }
    }
}
#endif

/// Splits text into chunks that fit the model's context window (DEV-135): paragraphs first,
/// then sentences, then hard cuts; the size is estimated from characters (3 characters per
/// token, conservative for German) unless the system can count tokens.
public struct TextChunker: Sendable {
    /// Characters per token of the estimate.
    public static let charactersPerToken = 3.0

    /// The maximum tokens of one chunk.
    public var maximumTokens: Int

    public init(maximumTokens: Int) {
        self.maximumTokens = max(64, maximumTokens)
    }

    /// The chunk budget for a context window: 55 % for the document, the rest for
    /// instructions, prompt and answer.
    public static func budget(forContextSize contextSize: Int) -> Int {
        Int(Double(max(512, contextSize)) * 0.55)
    }

    /// The estimated token count of a text.
    public static func estimatedTokens(_ text: String) -> Int {
        Int((Double(text.count) / charactersPerToken).rounded(.up))
    }

    var maximumCharacters: Int { Int(Double(maximumTokens) * Self.charactersPerToken) }

    /// The chunks of `text`, each at most ``maximumTokens`` (estimated).
    public func chunks(of text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard trimmed.count > maximumCharacters else { return [trimmed] }
        var chunks: [String] = []
        var current = ""
        func flush() {
            let value = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { chunks.append(value) }
            current = ""
        }
        func append(_ piece: String, separator: String) {
            if current.count + piece.count + separator.count > maximumCharacters { flush() }
            current += current.isEmpty ? piece : separator + piece
        }
        for paragraph in trimmed.components(separatedBy: "\n\n") where !paragraph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if paragraph.count <= maximumCharacters {
                append(paragraph, separator: "\n\n")
                continue
            }
            for sentence in Self.sentences(of: paragraph) {
                if sentence.count <= maximumCharacters {
                    append(sentence, separator: " ")
                } else {
                    flush()
                    var rest = Substring(sentence)
                    while !rest.isEmpty {
                        let piece = rest.prefix(maximumCharacters)
                        chunks.append(String(piece))
                        rest = rest.dropFirst(piece.count)
                    }
                }
            }
        }
        flush()
        return chunks
    }

    static func sentences(of text: String) -> [String] {
        var result: [String] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.bySentences, .localized]) { substring, _, _, _ in
            if let sentence = substring?.trimmingCharacters(in: .whitespacesAndNewlines), !sentence.isEmpty { result.append(sentence) }
        }
        return result.isEmpty ? [text] : result
    }
}
