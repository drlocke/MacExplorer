import Foundation
import Testing
@testable import ExplorerCore

/// Refine menus (SRCH-075 … SRCH-078).
@Suite("Query editor")
struct QueryEditorTests {
    typealias E = AQSQueryEditor

    // MARK: Date Modified (SRCH-075)

    @Test func dateMenuOrderAndTitles() {
        #expect(E.dateModifiedChoices == [.today, .yesterday, .thisWeek, .lastWeek, .thisMonth, .lastMonth, .thisYear, .lastYear])
        let english = LocalizationOverride.withLanguage("en") { E.dateModifiedChoices.map(E.title(for:)) }
        #expect(english == ["Today", "Yesterday", "This Week", "Last Week", "This Month", "Last Month", "This Year", "Last Year"])
        let german = LocalizationOverride.withLanguage("de") { E.dateModifiedChoices.map(E.title(for:)) }
        #expect(german == ["Heute", "Gestern", "Diese Woche", "Letzte Woche", "Dieser Monat", "Letzter Monat", "Dieses Jahr", "Letztes Jahr"])
    }

    @Test func setDateModifiedAppendsThenReplaces() {
        let first = E.setDateModified(.thisWeek, in: "report size:large", language: .english)
        #expect(first == "report size:large datemodified:this week")
        let second = E.setDateModified(.lastWeek, in: first, language: .english)
        #expect(second == "report size:large datemodified:last week")
        #expect(E.activeDateModified(in: second, language: .english) == .lastWeek)
        #expect(E.activeDateModified(in: "report", language: .english) == nil)
    }

    @Test func germanDateModified() {
        let first = E.setDateModified(.thisWeek, in: "report size:large", language: .german)
        #expect(first == "report size:large änderungsdatum:diese woche")
        let second = E.setDateModified(.lastMonth, in: first, language: .german)
        #expect(second == "report size:large änderungsdatum:letzten monat")
        #expect(E.activeDateModified(in: second, language: .german) == .lastMonth)
        // An English keyword typed with German UI is replaced too.
        #expect(E.setDateModified(.today, in: "x datemodified:yesterday y", language: .german) == "x änderungsdatum:heute y")
    }

    @Test func replacesAnyAliasAndKeepsFormatting() {
        #expect(E.setDateModified(.today, in: "a   modified:last year   b", language: .english) == "a   datemodified:today   b")
        #expect(E.setDateModified(.today, in: "datemodified:\"this week\" b", language: .english) == "datemodified:today b")
        #expect(E.setDateModified(.today, in: "", language: .english) == "datemodified:today")
        #expect(E.setDateModified(.today, in: "report ", language: .english) == "report datemodified:today")
        // Negated and grouped terms are not replaced.
        #expect(E.setDateModified(.today, in: "-datemodified:yesterday", language: .english) == "-datemodified:yesterday datemodified:today")
        #expect(E.setDateModified(.today, in: "(datemodified:yesterday)", language: .english) == "(datemodified:yesterday) datemodified:today")
        #expect(E.setDateModified(.today, in: "\u{200E}x", language: .english) == "x datemodified:today")
    }

    // MARK: Kind (SRCH-076)

    @Test func kind() {
        let picture = E.setKind(.picture, in: "report", language: .english)
        #expect(picture == "report kind:=picture")
        #expect(E.activeKind(in: picture, language: .english) == .picture)
        let document = E.setKind(.document, in: picture, language: .english)
        #expect(document == "report kind:=document")
        let german = E.setKind(.picture, in: "report", language: .german)
        #expect(german == "report art:=bild")
        #expect(E.setKind(.document, in: german, language: .german) == "report art:=dokument")
        #expect(E.activeKind(in: "art:bild", language: .german) == .picture)
        #expect(E.kindChoices.count == 23)
        #expect(E.setKind(.recordedTV, in: "", language: .german) == "art:=tv-aufzeichnung")
    }

    // MARK: Size (SRCH-077)

    @Test func size() {
        #expect(E.setSize(.large, in: "report", language: .english) == "report size:large")
        #expect(E.setSize(.large, in: "report", language: .german) == "report größe:groß")
        #expect(E.setSize(.small, in: "report größe:groß", language: .german) == "report größe:klein")
        #expect(E.activeSize(in: "x size:huge", language: .english) == .huge)
        #expect(E.activeSize(in: "x größe:sehrgroß", language: .german) == .huge)
        #expect(E.activeSize(in: "x size:>5mb", language: .english) == nil)
        #expect(E.sizeChoices == AQSKeywordTable.SizeBucket.allCases)
        let parser = LanguageFixtures.parser()
        let query = parser.parse(E.setSize(.large, in: "", language: .english))
        let items = [134_217_728, 134_217_729, 1_073_741_824, 1_073_741_825].map { LanguageFixtures.item("/Fixture/\($0).bin", size: Int64($0)) }
        let matched = items.filter { AQSEvaluator(query: query).matches($0) }.map(\.name)
        #expect(matched == ["134217729.bin", "1073741824.bin"])
    }

    // MARK: Remove and insert (SRCH-078)

    @Test func removeFilter() {
        #expect(E.removeFilter(.size, in: "report size:large x", language: .english) == "report x")
        #expect(E.removeFilter(.size, in: "report size:large", language: .english) == "report")
        #expect(E.removeFilter(.size, in: "report", language: .english) == "report")
        #expect(E.removeFilter(.property(.authors), in: "author:king y", language: .english) == "y")
    }

    @Test func insertKeyword() {
        let english = E.insertKeyword(for: .authors, in: "report", atUTF16Offset: 6, language: .english)
        #expect(english.text == "report author:")
        #expect(english.caretUTF16Offset == 14)
        let german = E.insertKeyword(for: .authors, in: "report", atUTF16Offset: 6, language: .german)
        #expect(german.text == "report autor:")
        let atStart = E.insertKeyword(for: .folderPath, in: "", atUTF16Offset: 0, language: .english)
        #expect(atStart.text == "folder:")
        #expect(atStart.caretUTF16Offset == 7)
        let afterSpace = E.insertKeyword(for: .dateTaken, in: "a ", atUTF16Offset: 2, language: .german)
        #expect(afterSpace.text == "a aufnahmedatum:")
        let clamped = E.insertKeyword(for: .name, in: "a", atUTF16Offset: 99, language: .english)
        #expect(clamped.text == "a name:")
        #expect(E.setFilter(.property(.authors), term: "author:king", in: "author:queen", language: .english) == "author:king")
    }
}
