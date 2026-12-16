import ExplorerCore
import Foundation

/// What a language model understood from a natural-language query (SRCH-065).
public struct NaturalLanguageInterpretation: Sendable, Hashable, Codable {
    /// Words searched as plain terms ("taxes").
    public var terms: [String]
    /// Windows kinds (`kind:=document`).
    public var kinds: [KindMap.Kind]
    /// File name extensions without the dot (`ext:pdf`).
    public var fileExtensions: [String]
    /// A relative modification period (`datemodified:"last week"`).
    public var modifiedPeriod: DatePeriodResolver.Period?
    /// A size bucket (`size:large`).
    public var sizeBucket: AQSKeywordTable.SizeBucket?
    /// Authors (`author:"Alex"`).
    public var authors: [String]
    /// Finder tags (`tags:red`).
    public var tags: [String]

    /// Creates an interpretation; every part is optional.
    public init(
        terms: [String] = [], kinds: [KindMap.Kind] = [], fileExtensions: [String] = [], modifiedPeriod: DatePeriodResolver.Period? = nil,
        sizeBucket: AQSKeywordTable.SizeBucket? = nil, authors: [String] = [], tags: [String] = []
    ) {
        self.terms = terms
        self.kinds = kinds
        self.fileExtensions = fileExtensions
        self.modifiedPeriod = modifiedPeriod
        self.sizeBucket = sizeBucket
        self.authors = authors
        self.tags = tags
    }

    /// Whether nothing was understood.
    public var isEmpty: Bool {
        terms.isEmpty && kinds.isEmpty && fileExtensions.isEmpty && modifiedPeriod == nil && sizeBucket == nil && authors.isEmpty && tags.isEmpty
    }

    enum CodingKeys: String, CodingKey { case terms, kinds, fileExtensions, modifiedPeriod, sizeBucket, authors, tags }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        terms = try container.decodeIfPresent([String].self, forKey: .terms) ?? []
        kinds = try container.decodeIfPresent([KindMap.Kind].self, forKey: .kinds) ?? []
        fileExtensions = try container.decodeIfPresent([String].self, forKey: .fileExtensions) ?? []
        modifiedPeriod = try container.decodeIfPresent(String.self, forKey: .modifiedPeriod).flatMap { DatePeriodResolver.period(forKeyword: $0, language: .english) }
        sizeBucket = try container.decodeIfPresent(AQSKeywordTable.SizeBucket.self, forKey: .sizeBucket)
        authors = try container.decodeIfPresent([String].self, forKey: .authors) ?? []
        tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(terms, forKey: .terms)
        try container.encode(kinds, forKey: .kinds)
        try container.encode(fileExtensions, forKey: .fileExtensions)
        try container.encodeIfPresent(modifiedPeriod.flatMap { DatePeriodResolver.keyword(for: $0, language: .english) }, forKey: .modifiedPeriod)
        try container.encodeIfPresent(sizeBucket, forKey: .sizeBucket)
        try container.encode(authors, forKey: .authors)
        try container.encode(tags, forKey: .tags)
    }
}

/// A language model that interprets natural-language queries (production: Foundation Models on
/// Macs with Apple Intelligence; tests inject a fake).
public protocol NaturalLanguageInterpreting: Sendable {
    /// Whether the model can run on this Mac now.
    var isAvailable: Bool { get }
    /// Interprets a query; throws when the model fails.
    func interpret(_ text: String) async throws -> NaturalLanguageInterpretation
}

/// Translates natural-language queries into AQS (SRCH-065, `search.naturalLanguage`).
///
/// "pdfs from last week about taxes" → `kind:=document ext:pdf datemodified:"last week" taxes`.
/// The AQS text replaces the field text so the user can edit it before it runs; a failed or
/// empty translation falls back to the literal text. The setting is hidden on Macs without
/// Apple Intelligence (``isAvailable``). Partial: the opt-in semantic index of the spec (image
/// labels, document embeddings) is not built.
public struct NaturalLanguageQueryTranslator: Sendable {
    /// The outcome of a translation.
    public struct Translation: Sendable, Hashable {
        /// The AQS text to show and run.
        public var aqs: String
        /// Whether the model produced it (false: the literal fallback).
        public var usedModel: Bool
    }

    /// The language model, `nil` when none exists on this Mac.
    public let interpreter: (any NaturalLanguageInterpreting)?

    /// - Parameter interpreter: the language model (tests inject a fake).
    public init(interpreter: (any NaturalLanguageInterpreting)? = NaturalLanguageQueryTranslator.systemInterpreter()) {
        self.interpreter = interpreter
    }

    /// The Foundation Models interpreter when the framework exists, `nil` otherwise.
    public static func systemInterpreter() -> (any NaturalLanguageInterpreting)? {
        #if arch(arm64) && canImport(FoundationModels)
        return FoundationModelsInterpreter()
        #else
        return nil
        #endif
    }

    /// Whether natural-language search can be offered (the setting and the sparkle toggle are
    /// hidden otherwise).
    public var isAvailable: Bool { interpreter?.isAvailable ?? false }

    /// Translates `text`; falls back to the literal text when the model is unavailable, fails or
    /// understands nothing.
    public func translate(_ text: String, language: AQSKeywordTable.Language = .current) async -> Translation {
        let literal = Translation(aqs: text, usedModel: false)
        guard let interpreter, interpreter.isAvailable, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return literal }
        do {
            let interpretation = try await interpreter.interpret(text)
            guard !interpretation.isEmpty else { return literal }
            let aqs = Self.aqs(from: interpretation, language: language)
            return aqs.isEmpty ? literal : Translation(aqs: aqs, usedModel: true)
        } catch {
            Log.search.info("Natural language translation failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return literal
        }
    }

    /// The AQS text of an interpretation with the keywords of `language` (pure).
    public static func aqs(from interpretation: NaturalLanguageInterpretation, language: AQSKeywordTable.Language) -> String {
        var parts: [String] = []
        let kindKeyword = AQSKeywordTable.keyword(for: .kind, language: language) ?? "kind"
        for kind in interpretation.kinds where kind.hasMacEquivalent {
            parts.append("\(kindKeyword):=\(kind.keywordValue(language: language))")
        }
        let extensionKeyword = AQSKeywordTable.keyword(for: .extension, language: language) ?? "ext"
        let extensions = interpretation.fileExtensions.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased() }.filter { !$0.isEmpty }
        if extensions.count == 1 {
            parts.append("\(extensionKeyword):\(extensions[0])")
        } else if extensions.count > 1 {
            parts.append("\(extensionKeyword):(" + extensions.joined(separator: " OR ") + ")")
        }
        if let period = interpretation.modifiedPeriod, let value = DatePeriodResolver.keyword(for: period, language: language) {
            let keyword = AQSKeywordTable.keyword(for: .dateModified, language: language) ?? "datemodified"
            parts.append("\(keyword):" + quoted(value))
        }
        if let bucket = interpretation.sizeBucket {
            let keyword = AQSKeywordTable.keyword(for: .size, language: language) ?? "size"
            parts.append("\(keyword):\(bucket.keywordValue(language: language))")
        }
        let authorKeyword = AQSKeywordTable.keyword(for: .authors, language: language) ?? "author"
        for author in interpretation.authors where !author.isEmpty { parts.append("\(authorKeyword):" + quoted(author)) }
        let tagKeyword = AQSKeywordTable.keyword(for: .tags, language: language) ?? "tags"
        for tag in interpretation.tags where !tag.isEmpty { parts.append("\(tagKeyword):" + quoted(tag)) }
        for term in interpretation.terms where !term.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(quoted(term)) }
        return parts.joined(separator: " ")
    }

    /// Quotes a value with spaces or AQS characters (doubling inner quotes, SRCH-037).
    static func quoted(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        let special = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "():\"<>=*?"))
        guard trimmed.rangeOfCharacter(from: special) != nil else { return trimmed }
        return "\"" + trimmed.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
