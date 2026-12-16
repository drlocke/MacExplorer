import Foundation
import Testing
@testable import ExplorerCore

@Suite("AQS lexer")
struct AQSLexerTests {
    let lexer = AQSLexer(language: .english)

    func kinds(_ text: String, language: AQSKeywordTable.Language = .english) -> [AQSLexer.TokenKind] {
        AQSLexer(language: language).tokens(in: text).map(\.kind)
    }

    @Test func wordsAndWhitespace() {
        #expect(kinds("budget 2024") == [.word("budget"), .word("2024")])
        #expect(kinds("  a   b  ") == [.word("a"), .word("b")])
        #expect(kinds("") == [])
    }

    @Test func phrasesWithDoubledQuotes() {
        #expect(kinds("\"The \"\"blue\"\" team\"") == [.phrase("The \"blue\" team")])
        #expect(kinds("\"annual report\" 2024") == [.phrase("annual report"), .word("2024")])
        #expect(kinds("\"unterminated phrase") == [.phrase("unterminated phrase")])
        #expect(kinds("\"kind:document\"") == [.phrase("kind:document")])
        #expect(kinds("\"\"") == [.phrase("")])
    }

    @Test func booleanOperatorsOnlyInUpperCase() {
        #expect(kinds("a AND b OR c") == [.word("a"), .and, .word("b"), .or, .word("c")])
        #expect(kinds("a and b or c") == [.word("a"), .word("and"), .word("b"), .word("or"), .word("c")])
        #expect(kinds("NOT x") == [.not, .word("x")])
        #expect(kinds("ANDROID") == [.word("ANDROID")])
    }

    @Test func germanOperatorsNeedGermanUI() {
        #expect(kinds("rot UND blau", language: .german) == [.word("rot"), .and, .word("blau")])
        #expect(kinds("rot ODER blau", language: .german) == [.word("rot"), .or, .word("blau")])
        #expect(kinds("NICHT blau", language: .german) == [.not, .word("blau")])
        #expect(kinds("rot UND blau", language: .english) == [.word("rot"), .word("UND"), .word("blau")])
        #expect(kinds("rot AND blau", language: .german) == [.word("rot"), .and, .word("blau")])
    }

    @Test func negationOnlyAtTermStart() {
        #expect(kinds("report -draft") == [.word("report"), .negation, .word("draft")])
        #expect(kinds("-kind:folder") == [.negation, .property("kind"), .word("folder")])
        #expect(kinds("-\"a b\"") == [.negation, .phrase("a b")])
        #expect(kinds("e-mail") == [.word("e-mail")])
        #expect(kinds("2024-05") == [.word("2024-05")])
        #expect(kinds("a - b") == [.word("a"), .word("-"), .word("b")])
        #expect(kinds("(-x)") == [.leftParen, .negation, .word("x"), .rightParen])
    }

    @Test func parenthesesAndDepth() {
        #expect(kinds("(a OR b) c") == [.leftParen, .word("a"), .or, .word("b"), .rightParen, .word("c")])
        #expect(kinds("(report") == [.leftParen, .word("report")])
        #expect(kinds("report)") == [.word("report)")])
        #expect(kinds("a)b") == [.word("a)b")])
    }

    @Test func propertiesAndOperators() {
        #expect(kinds("size:>500") == [.property("size"), .comparison(.greater), .word("500")])
        #expect(kinds("size:>=5") == [.property("size"), .comparison(.greaterOrEqual), .word("5")])
        #expect(kinds("kind:<>picture") == [.property("kind"), .comparison(.notEqual), .word("picture")])
        #expect(kinds("kind:≠picture") == [.property("kind"), .comparison(.notEqual), .word("picture")])
        #expect(kinds("kind:-picture") == [.property("kind"), .comparison(.negate), .word("picture")])
        #expect(kinds("kind:- -picture") == [.property("kind"), .comparison(.negate), .comparison(.negate), .word("picture")])
        #expect(kinds("kind:NOT picture") == [.property("kind"), .comparison(.negate), .word("picture")])
        #expect(kinds("name:~<\"Inv\"") == [.property("name"), .comparison(.startsWith), .phrase("Inv")])
        #expect(kinds("name:~>x") == [.property("name"), .comparison(.endsWith), .word("x")])
        #expect(kinds("subject:~=round") == [.property("subject"), .comparison(.contains), .word("round")])
        #expect(kinds("subject:~~round") == [.property("subject"), .comparison(.contains), .word("round")])
        #expect(kinds("name:~!draft") == [.property("name"), .comparison(.notContains), .word("draft")])
        #expect(kinds("name:~\"Mic?osoft W*d\"") == [.property("name"), .comparison(.wildcard), .phrase("Mic?osoft W*d")])
        #expect(kinds("author:$=\"Sanjay Jacobs\"") == [.property("author"), .comparison(.wordEqual), .phrase("Sanjay Jacobs")])
        #expect(kinds("author:$$x") == [.property("author"), .comparison(.wordEqual), .word("x")])
        #expect(kinds("author:$<x") == [.property("author"), .comparison(.wordStartsWith), .word("x")])
        #expect(kinds("size:≤5") == [.property("size"), .comparison(.lessOrEqual), .word("5")])
        #expect(kinds("size:≥5") == [.property("size"), .comparison(.greaterOrEqual), .word("5")])
        #expect(kinds("size:<=5") == [.property("size"), .comparison(.lessOrEqual), .word("5")])
        #expect(kinds("ext:=\".txt\"") == [.property("ext"), .comparison(.equal), .phrase(".txt")])
    }

    @Test func propertyValuesKeepColonsAndRanges() {
        #expect(kinds("length:>3:00") == [.property("length"), .comparison(.greater), .word("3:00")])
        #expect(kinds("size:5kb..10kb") == [.property("size"), .word("5kb..10kb")])
        #expect(kinds("System.ItemDate:System.StructuredQueryType.DateTime#Today") == [.property("System.ItemDate"), .word("System.StructuredQueryType.DateTime#Today")])
    }

    @Test func valueGroupsAndEmptyValues() {
        #expect(kinds("author:(john OR joanne)") == [.property("author"), .leftParen, .word("john"), .or, .word("joanne"), .rightParen])
        #expect(kinds("tags:[]") == [.property("tags"), .empty])
        #expect(kinds("datetaken:-[]") == [.property("datetaken"), .comparison(.negate), .empty])
        #expect(kinds("[] x") == [.empty, .word("x")])
        #expect(kinds("[]x") == [.word("[]x")])
    }

    @Test func propertyShapes() {
        #expect(kinds("AC:DC") == [.property("AC"), .word("DC")])
        #expect(kinds("12:30") == [.word("12:30")])
        #expect(kinds("kind:") == [.property("kind")])
        #expect(kinds("kind: picture") == [.property("kind"), .word("picture")])
        #expect(kinds("größe:groß") == [.property("größe"), .word("groß")])
        #expect(kinds("35mmfocallength:>50") == [.property("35mmfocallength"), .comparison(.greater), .word("50")])
    }

    @Test func standaloneComparisons() {
        #expect(kinds("year:>1980 <1990") == [.property("year"), .comparison(.greater), .word("1980"), .comparison(.less), .word("1990")])
        #expect(kinds("<html>") == [.comparison(.less), .word("html>")])
    }

    @Test func attachmentAndSpacingFlags() {
        let tokens = lexer.tokens(in: "a kind:picture")
        #expect(tokens.map(\.precededBySpace) == [true, true, false])
        #expect(tokens.map(\.isAttachedToProperty) == [false, false, true])
    }

    @Test func rangesPointIntoTheText() {
        let text = "report kind:picture"
        let tokens = lexer.tokens(in: text)
        #expect(tokens.map { String(text[$0.range]) } == ["report", "kind:", "picture"])
    }

    @Test func normalizationRemovesMarksAndCollapsesWhitespace() {
        #expect(AQSLexer.normalize("\u{200E}1/1/2024\u{200F}") == "1/1/2024")
        #expect(AQSLexer.normalize("a\u{202A}b\u{202E}c\u{2066}d\u{2069}") == "abcd")
        #expect(AQSLexer.normalize("  a \n\t b  ") == "a b")
        #expect(AQSLexer.normalize("Re\u{0301}sume\u{0301}") == "Résumé")
        #expect(AQSLexer.removingDirectionalMarks("x\u{200E} y") == "x y")
    }

    @Test func highlightsForTheSearchField() {
        let text = "report kind:picture foo:bar AND x"
        let highlights = lexer.highlights(in: text)
        #expect(highlights.map { String(text[$0.range]) } == ["kind:", "foo:", "AND"])
        #expect(highlights.map(\.style) == [.recognized, .unrecognized, .recognized])
        let german = AQSLexer(language: .german).highlights(in: "größe:groß UND x")
        #expect(german.map(\.style) == [.recognized, .recognized])
        let english = AQSLexer(language: .english).highlights(in: "größe:groß")
        #expect(english.map(\.style) == [.unrecognized])
    }
}
