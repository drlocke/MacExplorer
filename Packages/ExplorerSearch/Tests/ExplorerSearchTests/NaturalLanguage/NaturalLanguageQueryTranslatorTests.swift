import ExplorerCore
import Foundation
import Synchronization
import Testing
@testable import ExplorerSearch

/// A scripted language model session.
final class FakeInterpreter: NaturalLanguageInterpreting, Sendable {
    let isAvailable: Bool
    private let outcome: Result<NaturalLanguageInterpretation, ExplorerError>
    private let calls = Mutex<[String]>([])

    init(isAvailable: Bool = true, outcome: Result<NaturalLanguageInterpretation, ExplorerError>) {
        self.isAvailable = isAvailable
        self.outcome = outcome
    }

    var requests: [String] { calls.withLock { $0 } }

    func interpret(_ text: String) async throws -> NaturalLanguageInterpretation {
        calls.withLock { $0.append(text) }
        return try outcome.get()
    }
}

/// Natural language search (SRCH-065).
@Suite(.timeLimit(.minutes(3)))
struct NaturalLanguageQueryTranslatorTests {
    @Test func unavailableModelsHideTheFeatureAndKeepTheText() async {
        let none = NaturalLanguageQueryTranslator(interpreter: nil)
        #expect(!none.isAvailable)
        #expect(await none.translate("pdfs from last week") == .init(aqs: "pdfs from last week", usedModel: false))
        let unavailable = FakeInterpreter(isAvailable: false, outcome: .success(NaturalLanguageInterpretation(fileExtensions: ["pdf"])))
        let translator = NaturalLanguageQueryTranslator(interpreter: unavailable)
        #expect(!translator.isAvailable)
        #expect(await translator.translate("pdfs from last week").usedModel == false)
        #expect(unavailable.requests.isEmpty)
    }

    @Test func pdfsFromLastWeekBecomeAnEditableAQSQuery() async {
        let interpreter = FakeInterpreter(outcome: .success(NaturalLanguageInterpretation(fileExtensions: ["pdf"], modifiedPeriod: .lastWeek)))
        let translator = NaturalLanguageQueryTranslator(interpreter: interpreter)
        #expect(translator.isAvailable)
        let translation = await translator.translate("pdfs from last week", language: .english)
        #expect(translation.usedModel)
        #expect(translation.aqs == #"ext:pdf datemodified:"last week""#)
        #expect(interpreter.requests == ["pdfs from last week"])
        let query = TestSupport.parse(translation.aqs)
        #expect(query.referencedProperties.isSuperset(of: [.extension, .dateModified]))
    }

    @Test func theSpecExampleWithKindAndTerms() {
        let interpretation = NaturalLanguageInterpretation(terms: ["taxes"], kinds: [.document], fileExtensions: [".PDF"], modifiedPeriod: .lastWeek)
        let english = NaturalLanguageQueryTranslator.aqs(from: interpretation, language: .english)
        #expect(english == #"kind:=document ext:pdf datemodified:"last week" taxes"#)
        // German keywords parse to the same query in German.
        let german = NaturalLanguageQueryTranslator.aqs(from: interpretation, language: .german)
        #expect(german != english)
        #expect(TestSupport.parse(german, language: .german) == TestSupport.parse(english))
    }

    @Test func everyPartIsTranslated() {
        let interpretation = NaturalLanguageInterpretation(
            terms: ["budget plan", " "], kinds: [.picture, .game], fileExtensions: ["jpg", "heic", ""], modifiedPeriod: .thisYear, sizeBucket: .large,
            authors: ["Alex \"AJ\" Doe"], tags: ["Red", ""]
        )
        let aqs = NaturalLanguageQueryTranslator.aqs(from: interpretation, language: .english)
        // Kinds without a Mac equivalent are dropped; quotes inside values are doubled.
        #expect(aqs == #"kind:=picture ext:(jpg OR heic) datemodified:"this year" size:large author:"Alex ""AJ"" Doe" tag:Red "budget plan""#)
        let query = TestSupport.parse(aqs)
        #expect(query.referencedProperties.isSuperset(of: [.kind, .extension, .dateModified, .size, .authors, .tags]))
    }

    @Test func failuresAndEmptyInterpretationsRunTheLiteralText() async {
        let failing = NaturalLanguageQueryTranslator(interpreter: FakeInterpreter(outcome: .failure(ExplorerError(.timeout))))
        #expect(await failing.translate("photos of the beach") == .init(aqs: "photos of the beach", usedModel: false))
        let empty = NaturalLanguageQueryTranslator(interpreter: FakeInterpreter(outcome: .success(NaturalLanguageInterpretation())))
        #expect(await empty.translate("hmm") == .init(aqs: "hmm", usedModel: false))
        let onlyUnmappable = NaturalLanguageQueryTranslator(interpreter: FakeInterpreter(outcome: .success(NaturalLanguageInterpretation(kinds: [.game]))))
        #expect(await onlyUnmappable.translate("games") == .init(aqs: "games", usedModel: false))
        let blank = FakeInterpreter(outcome: .success(NaturalLanguageInterpretation(terms: ["x"])))
        #expect(await NaturalLanguageQueryTranslator(interpreter: blank).translate("   ").usedModel == false)
        #expect(blank.requests.isEmpty)
    }

    @Test func interpretationsRoundTripThroughJSON() throws {
        let interpretation = NaturalLanguageInterpretation(
            terms: ["a"], kinds: [.music], fileExtensions: ["mp3"], modifiedPeriod: .yesterday, sizeBucket: .small, authors: ["B"], tags: ["C"]
        )
        let data = try JSONEncoder().encode(interpretation)
        #expect(try JSONDecoder().decode(NaturalLanguageInterpretation.self, from: data) == interpretation)
        let partial = try JSONDecoder().decode(NaturalLanguageInterpretation.self, from: Data(#"{"fileExtensions":["pdf"],"modifiedPeriod":"last week"}"#.utf8))
        #expect(partial == NaturalLanguageInterpretation(fileExtensions: ["pdf"], modifiedPeriod: .lastWeek))
        #expect(!partial.isEmpty)
        #expect(NaturalLanguageInterpretation().isEmpty)
    }

    @Test func quoting() {
        #expect(NaturalLanguageQueryTranslator.quoted("plain") == "plain")
        #expect(NaturalLanguageQueryTranslator.quoted(" two words ") == "\"two words\"")
        #expect(NaturalLanguageQueryTranslator.quoted("a:b") == "\"a:b\"")
        #expect(NaturalLanguageQueryTranslator.quoted("say \"hi\"") == "\"say \"\"hi\"\"\"")
    }
}
