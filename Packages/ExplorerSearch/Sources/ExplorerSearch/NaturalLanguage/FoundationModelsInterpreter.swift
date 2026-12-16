#if arch(arm64) && canImport(FoundationModels)
import ExplorerCore
import Foundation
import FoundationModels

/// The structure the on-device model fills in (guided generation).
@Generable
struct GeneratedSearchQuery {
    @Guide(description: "Words the file name or contents should contain, without file types, dates or sizes")
    var searchWords: [String]
    @Guide(description: "File kinds among: document, picture, music, video, movie, folder, program, email, contact, calendar, link, playlist")
    var kinds: [String]
    @Guide(description: "File name extensions without the dot, for example pdf or docx")
    var fileExtensions: [String]
    @Guide(description: "When the file was modified, one of: today, yesterday, this week, last week, this month, last month, this year, last year, or empty")
    var modifiedPeriod: String
    @Guide(description: "File size, one of: empty, tiny, small, medium, large, huge, gigantic, or empty")
    var size: String
    @Guide(description: "Authors or people who created the files")
    var authors: [String]
    @Guide(description: "Finder tags or colour labels")
    var tags: [String]
}

/// Interprets queries with the on-device Foundation Models language model.
struct FoundationModelsInterpreter: NaturalLanguageInterpreting {
    var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    func interpret(_ text: String) async throws -> NaturalLanguageInterpretation {
        let session = LanguageModelSession(instructions: "You turn a file search request into structured search filters. Leave fields empty when the request does not mention them.")
        let response = try await session.respond(to: text, generating: GeneratedSearchQuery.self)
        let generated = response.content
        let kinds = generated.kinds.compactMap { value -> KindMap.Kind? in
            if case .kind(let kind)? = KindMap.kind(forAQSValue: value, language: .english) { return kind }
            return nil
        }
        return NaturalLanguageInterpretation(
            terms: generated.searchWords, kinds: kinds, fileExtensions: generated.fileExtensions,
            modifiedPeriod: DatePeriodResolver.period(forKeyword: generated.modifiedPeriod, language: .english),
            sizeBucket: AQSKeywordTable.sizeBucket(forValue: generated.size, language: .english), authors: generated.authors, tags: generated.tags
        )
    }
}
#endif
