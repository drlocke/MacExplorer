import Foundation
import Testing
@testable import ExplorerCore

/// Aligned lines and changes inside a line (CMP-006, CMP-007).
struct TextComparisonTests {
    private func render(_ comparison: TextComparison) -> [String] {
        comparison.rows.map { row in
            let left = row.left.map { comparison.left[$0].text } ?? "-", right = row.right.map { comparison.right[$0].text } ?? "-"
            return switch row.kind {
            case .same: "= \(left)"
            case .changed: "~ \(left) | \(right)"
            case .onlyLeft: "< \(left)"
            case .onlyRight: "> \(right)"
            }
        }
    }

    @Test func linesAreAlignedAndDifferencesGrouped() {
        let left = "# Offer\n\nDelivery by 15 January 2027\nPayable in 30 days\nIncludes training on site\nContact: Alex\n"
        let right = "# Offer\n\nDelivery by 31 March 2027\nPayable in 30 days\nContact: Alex\nDraft, do not send\n"
        let comparison = TextComparison(left: left, right: right)
        #expect(render(comparison) == [
            "= # Offer", "= ", "~ Delivery by 15 January 2027 | Delivery by 31 March 2027", "= Payable in 30 days",
            "< Includes training on site", "= Contact: Alex", "> Draft, do not send",
        ])
        #expect(comparison.differences == [2 ..< 3, 4 ..< 5, 6 ..< 7])
        let changes = comparison.changes(in: comparison.rows[2])
        #expect(changes.left.map { ("Delivery by 15 January 2027" as NSString).substring(with: $0) } == ["15", "January"])
        #expect(changes.right.map { ("Delivery by 31 March 2027" as NSString).substring(with: $0) } == ["31", "March"])
    }

    @Test func anInsertedLineInsideAChangedBlockStaysAlone() {
        let comparison = TextComparison(left: "let a = 1\nlet b = 2\n", right: "let a = 10\nprint(\"new\")\nlet b = 20\n")
        #expect(render(comparison) == ["~ let a = 1 | let a = 10", "> print(\"new\")", "~ let b = 2 | let b = 20"])
        #expect(comparison.differences == [0 ..< 3])
    }

    @Test func optionsDecideWhatCounts() {
        let left = "  Hello   World\nsame\n", right = "Hello world\r\nsame\r\n"
        #expect(TextComparison(left: left, right: right, options: .init(ignoresWhitespace: true, ignoresCase: true)).differences.isEmpty)
        #expect(TextComparison(left: left, right: right, options: .init(ignoresWhitespace: true)).differences == [0 ..< 1])
        #expect(TextComparison(left: left, right: right, options: .init(ignoresWhitespace: true, ignoresCase: true, ignoresLineEndings: false)).differences == [0 ..< 2])
        let comparison = TextComparison(left: left, right: right)
        #expect(comparison.lineEnding(.left) == .lf)
        #expect(comparison.lineEnding(.right) == .crlf)
    }

    @Test func aMissingFinalLineBreakCountsOnlyWithLineEndings() {
        #expect(TextComparison(left: "a\n", right: "a").differences.isEmpty)
        #expect(TextComparison(left: "a\n", right: "a", options: .init(ignoresLineEndings: false)).differences == [0 ..< 1])
    }

    @Test(arguments: [("", ""), ("a\n", ""), ("", "a\nb\n"), ("a\nb\nc\nd", "d\nc\nb\na")] as [(String, String)])
    func everyLineAppearsExactlyOnceInOrder(_ left: String, _ right: String) {
        let comparison = TextComparison(left: left, right: right)
        #expect(comparison.rows.compactMap(\.left) == Array(comparison.left.indices))
        #expect(comparison.rows.compactMap(\.right) == Array(comparison.right.indices))
    }

    /// Random edits against a slow, certain check: every line once, in order, and same rows equal.
    @Test func randomTextsStayConsistent() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0 ..< 200 {
            let left = (0 ..< Int.random(in: 0 ... 40, using: &generator)).map { _ in String(Int.random(in: 0 ... 8, using: &generator)) }
            var right = left
            for _ in 0 ..< Int.random(in: 0 ... 8, using: &generator) {
                if Bool.random(using: &generator) || right.isEmpty {
                    right.insert(String(Int.random(in: 0 ... 8)), at: Int.random(in: 0 ... right.count, using: &generator))
                } else {
                    right.remove(at: Int.random(in: 0 ..< right.count, using: &generator))
                }
            }
            let comparison = TextComparison(left: left.joined(separator: "\n"), right: right.joined(separator: "\n"))
            #expect(comparison.rows.compactMap(\.left) == Array(comparison.left.indices))
            #expect(comparison.rows.compactMap(\.right) == Array(comparison.right.indices))
            for row in comparison.rows where row.kind == .same { #expect(comparison.text(of: row, side: .left) == comparison.text(of: row, side: .right)) }
        }
    }

    @Test func largeUnrelatedTextsFinishQuickly() {
        let left = (0 ..< 20_000).map { "left \($0 % 700)" }.joined(separator: "\n"), right = (0 ..< 20_000).map { "right \($0 % 600)" }.joined(separator: "\n")
        let start = ContinuousClock.now
        let comparison = TextComparison(left: left, right: right)
        #expect(comparison.differences == [0 ..< 20_000])
        #expect(ContinuousClock.now - start < .seconds(20))
    }
}
