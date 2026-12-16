import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSearch

/// SRCH-040: "The golden suite has at least 300 cases, each asserting AST, Spotlight string and
/// evaluator result." Every case runs parser → `SpotlightQueryCompiler` → `AQSEvaluator` on
/// the fixture tree of ``AQSGolden``.
/// The cases run one after another: several hundred CPU-bound cases at once starve the
/// latency budgets of the performance suites that run in parallel (CrawlerPerformanceTests).
@Suite("AQS golden suite", .serialized)
struct AQSGoldenSuiteTests {
    @Test func theSuiteHasAtLeastThreeHundredCases() {
        #expect(AQSGolden.cases.count >= 300)
        #expect(AQSGolden.cases.contains { $0.language == .german })
        #expect(Set(AQSGolden.cases.map { "\($0.language)\u{0}\($0.query)" }).count == AQSGolden.cases.count, "no duplicate cases")
    }

    @Test(arguments: AQSGolden.cases)
    func astSpotlightStringAndEvaluatorResult(_ golden: AQSGolden.Case) {
        let query = AQSGolden.parser(golden.language).parse(golden.query)
        #expect(query.description == golden.ast, "AST of \(golden.query)")

        let compiled = AQSGolden.compiler.compile(query)
        #expect(compiled.queryString == golden.spotlight, "Spotlight string of \(golden.query)")
        #expect(compiled.isExact == golden.isExact, "exactness of \(golden.query)")
        if let string = compiled.queryString {
            #expect(NSPredicate(fromMetadataQueryString: string) != nil, "\(golden.query): Spotlight accepts \(string)")
        }

        #expect(AQSGolden.matches(query) == golden.matches.paths, "evaluator result of \(golden.query)")
    }

    @Test func exactSpotlightStringsNeverDisagreeWithTheEvaluatorOnTheTree() {
        // An exact compilation needs no post-filter, so the evaluator alone must give the same
        // answer whichever path runs; a query that compiles to "nothing" matches no item.
        for golden in AQSGolden.cases {
            let query = AQSGolden.parser(golden.language).parse(golden.query)
            let compiled = AQSGolden.compiler.compile(query)
            if compiled.matchesNothing {
                #expect(AQSGolden.matches(query).isEmpty, "\(golden.query) compiles to nothing but matches fixture items")
            }
            if compiled.isExact, compiled.queryString == SpotlightQueryCompiler.matchAllClause {
                #expect(AQSGolden.matches(query) == AQSGolden.tree.map(AQSGolden.relativePath), "\(golden.query) matches everything")
            }
        }
    }

    @Test func theFixtureTreeCoversTheQueriedProperties() {
        // Each property family of the suite has at least one item with a value.
        let keys: [PropertyKey] = [.authors, .title, .subject, .keywords, .pages, .slideCount, .dimensions, .width, .cameraMaker, .isoSpeed,
                                   .dateTaken, .rating, .flashMode, .fStop, .album, .genre, .year, .duration, .frameRate, .director, .from,
                                   .to, .cc, .hasAttachments, .dateSent, .dateReceived, .comments, .categories, .programName, .lastSavedBy,
                                   .lastPrinted, .focalLength35mm, .artist]
        for key in keys {
            #expect(AQSGolden.tree.contains { $0.extra[key] != nil }, "\(key.rawValue)")
        }
        #expect(AQSGolden.tree.contains { !$0.tags.isEmpty })
        #expect(AQSGolden.tree.contains { $0.kind == .folder } && AQSGolden.tree.contains { $0.kind == .package })
    }
}
