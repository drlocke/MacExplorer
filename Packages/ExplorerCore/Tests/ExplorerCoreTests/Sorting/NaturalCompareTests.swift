import Foundation
import Testing
@testable import ExplorerCore

struct NaturalCompareTests {
    private let english = NaturalCompare(numeric: true, locale: CoreModelFixtures.enUS)
    private let german = NaturalCompare(numeric: true, locale: CoreModelFixtures.deDE)

    @Test func logicalFixtureOrder() {
        let expected = ["2string", "3string", "20string", "st2ring", "st3ring", "st20ring", "string2", "string3", "string20"]
        #expect(english.sorted(expected.shuffled()) == expected)
        #expect(german.sorted(expected.reversed()) == expected)
    }

    @Test func numbersCompareByValue() {
        #expect(english.sorted(["file10", "file2", "file1"]) == ["file1", "file2", "file10"])
        #expect(english.sorted(["New folder (10)", "New folder", "New folder (2)"]) == ["New folder", "New folder (2)", "New folder (10)"])
    }

    @Test func umlautsSortWithTheirBaseLetter() {
        let sorted = german.sorted(["Birne", "Apfel", "Äpfel", "Zitrone", "Aprikose"])
        #expect(sorted == ["Apfel", "Äpfel", "Aprikose", "Birne", "Zitrone"])
    }

    @Test func caseAndWidthAreIgnoredButOrderIsTotal() {
        #expect(english.compare("report", "REPORT") != .orderedSame)
        #expect(english.compare("ｒｅｐｏｒｔ", "report") != .orderedSame)
        #expect(english.sorted(["b", "A", "a", "B"]).map { $0.lowercased() } == ["a", "a", "b", "b"])
    }

    @Test func differentNamesNeverCompareEqual() {
        let names = ["a", "A", "á", "a1", "a01", "a001", "ａ", "a 1", "a-1", "a_1", "a.1", "a1b", "A1B"]
        for lhs in names {
            for rhs in names where lhs != rhs {
                #expect(english.compare(lhs, rhs) != .orderedSame, "\(lhs) vs \(rhs)")
            }
        }
    }

    @Test func sortingIsDeterministicAcrossRuns() {
        let names = (0..<500).map { "Item \($0 % 37) - \(["alpha", "Beta", "gamma", "Ä"][$0 % 4]) \($0)" }
        let first = english.sorted(names.shuffled())
        let second = english.sorted(names.shuffled())
        #expect(first == second)
    }

    /// ASCII keys are built without Foundation's folding (VIEWS-G286); they must equal the
    /// folded keys, and Turkic and Lithuanian locales, whose "I" folds differently, keep folding.
    @Test(arguments: ["en_US", "de_DE", "fr_FR", "ja_JP", "tr_TR", "az_AZ", "lt_LT"])
    func asciiKeysEqualTheFoldedKeys(identifier: String) {
        let locale = Locale(identifier: identifier)
        var ascii = (0..<128).map { String(Character(Unicode.Scalar(UInt8($0)))) }
        ascii += ["Report 2026-Q1 (Final).PDF", "IMG_0042.JPG", "new folder", "New Folder (10)", "README", "a\tb", "x~$#!"]
        for numeric in [true, false] {
            let collation = NaturalCompare(numeric: numeric, locale: locale)
            for text in ascii {
                #expect(collation.primaryKey(for: text) == collation.primaryKeyByFolding(text), "\(identifier) \(text.debugDescription)")
            }
        }
        let turkish = NaturalCompare(numeric: true, locale: Locale(identifier: "tr_TR"))
        #expect(turkish.sortKey(for: "I") == NaturalCompare.SortKey(string: "I", primary: turkish.primaryKeyByFolding("I")))
    }

    @Test func nonNumericOrderIsLiteral() {
        let literal = NaturalCompare(numeric: false, locale: CoreModelFixtures.enUS)
        #expect(literal.sorted(["file2", "file10", "file1"]) == ["file1", "file10", "file2"])
        #expect(!literal.options.contains(.numeric))
        #expect(english.options.contains(.numeric))
    }

    @Test(arguments: [CoreModelFixtures.enUS, CoreModelFixtures.deDE])
    func orderIsAStrictTotalOrderEvenForUnusualStrings(locale: Locale) {
        let collation = NaturalCompare(numeric: true, locale: locale)
        var generator = SystemRandomNumberGenerator()
        let alphabet = Array("aAbBäÄoÖzZß0123456789 -_.,()~$#!é😀ΩжあÅ")
        let names = (0..<120).map { _ in
            String((0..<Int.random(in: 1...10, using: &generator)).map { _ in alphabet.randomElement(using: &generator) ?? "a" })
        }
        let keys = names.map(collation.sortKey(for:))
        for (i, a) in keys.enumerated() {
            for (j, b) in keys.enumerated() {
                let ab = collation.compare(a, b), ba = collation.compare(b, a)
                if names[i] == names[j] {
                    #expect(ab == .orderedSame)
                } else {
                    #expect(ab != .orderedSame && ab != ba, "\(names[i].debugDescription) vs \(names[j].debugDescription)")
                }
            }
        }
        let sorted = collation.sorted(names)
        for index in sorted.indices.dropFirst() {
            #expect(collation.compare(sorted[index - 1], sorted[index]) != .orderedDescending)
        }
    }

    @Test func orderAgreesWithFoundationForTypicalNames() {
        let names = [
            "Report 2024.pdf", "report 2024 final.pdf", "Report-2023.pdf", "Report_2022.pdf", "Photo (1).jpg", "Photo (12).jpg",
            "Photo (2).jpg", "IMG_0001.HEIC", "IMG_0010.HEIC", "IMG_0002.HEIC", "Äpfel.txt", "Apfel.txt", "Zebra.txt", "zeta.txt",
            "New folder", "New folder (2)", "New folder (10)", "a b", "ab", "a-b", "a.b", "a_b", "Übersicht", "Uber", "über",
        ]
        let collation = NaturalCompare(numeric: true, locale: CoreModelFixtures.enUS)
        let foundation = names.sorted {
            $0.compare($1, options: [.numeric, .caseInsensitive, .widthInsensitive, .forcedOrdering], range: nil, locale: CoreModelFixtures.enUS) == .orderedAscending
        }
        #expect(collation.sorted(names) == foundation)
    }
}
