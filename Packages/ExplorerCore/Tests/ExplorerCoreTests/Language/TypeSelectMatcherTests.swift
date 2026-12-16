import Foundation
import Testing
@testable import ExplorerCore

/// Type-ahead matching and timing (NAV-093, VIEW-187, NAV-G006).
@Suite("Type select matcher")
struct TypeSelectMatcherTests {
    static let names = ["Apple.txt", "Recipe.txt", "Record.txt", "Report.txt", "Résumé.pdf", "@home", "AC/DC.txt", "rust.rs"]

    @Test func prefixFromTheFirstItem() {
        var matcher = TypeSelectMatcher()
        #expect(matcher.handle("r", at: 0, names: Self.names, focusedIndex: 3) == 1)
        #expect(matcher.handle("e", at: 0.3, names: Self.names, focusedIndex: 1) == 1)
        #expect(matcher.handle("p", at: 0.6, names: Self.names, focusedIndex: 1) == 3)
        #expect(matcher.prefix == "rep")
    }

    @Test func newPrefixAfterThePause() {
        var matcher = TypeSelectMatcher(delay: 1.0)
        #expect(matcher.handle("rep", at: 0, names: Self.names, focusedIndex: nil) == 3)
        #expect(matcher.handle("a", at: 1.2, names: Self.names, focusedIndex: 3) == 0)
        #expect(matcher.prefix == "a")
        #expect(matcher.handle("c", at: 1.5, names: Self.names, focusedIndex: 0) == 6)
    }

    @Test func repeatingOneCharacterCycles() {
        var matcher = TypeSelectMatcher()
        var focused: Int? = nil
        var visited: [Int] = []
        for step in 0..<5 {
            let index = matcher.handle("r", at: Double(step) * 0.2, names: Self.names, focusedIndex: focused)
            visited.append(index ?? -1)
            focused = index
        }
        #expect(visited == [1, 2, 3, 4, 7])
        let wrapped = matcher.handle("r", at: 1.1, names: Self.names, focusedIndex: 7)
        #expect(wrapped == 1)
    }

    @Test func caseDiacriticsAndColons() {
        #expect(TypeSelectMatcher.matches("Résumé.pdf", prefix: "res"))
        #expect(TypeSelectMatcher.matches("Résumé.pdf", prefix: "RÉS"))
        #expect(TypeSelectMatcher.matches("resume", prefix: "résu"))
        #expect(TypeSelectMatcher.matches("AC/DC.txt", prefix: "AC:"))
        #expect(TypeSelectMatcher.matches("AC/DC.txt", prefix: "ac/"))
        #expect(!TypeSelectMatcher.matches("Apple", prefix: "pple"))
        #expect(!TypeSelectMatcher.matches("Apple", prefix: ""))
        var matcher = TypeSelectMatcher()
        #expect(matcher.handle("@", at: 0, names: Self.names, focusedIndex: nil) == 5)
    }

    @Test func noMatchKeepsTheSelection() {
        var matcher = TypeSelectMatcher()
        #expect(matcher.handle("xyz", at: 0, names: Self.names, focusedIndex: 2) == nil)
        #expect(matcher.handle("\u{7F}", at: 0.1, names: Self.names, focusedIndex: 2) == nil)
        #expect(matcher.prefix == "xyz")
        #expect(TypeSelectMatcher.nextMatch(for: "q", in: Self.names, after: 1) == nil)
        #expect(TypeSelectMatcher.nextMatch(for: "r", in: [], after: 0) == nil)
        #expect(TypeSelectMatcher.nextMatch(for: "r", in: Self.names, after: 99) == 1)
    }

    @Test func spaceOnlyWhileTyping() {
        var matcher = TypeSelectMatcher(delay: 1.0)
        #expect(!matcher.isTyping(at: 0))
        _ = matcher.handle("re", at: 10, names: Self.names, focusedIndex: nil)
        #expect(matcher.isTyping(at: 10.5))
        #expect(!matcher.isTyping(at: 11.5))
        #expect(matcher.handle(" ", at: 10.6, names: ["re x", "rex"], focusedIndex: nil) == 0)
        matcher.reset()
        #expect(matcher.prefix.isEmpty)
        #expect(!matcher.isTyping(at: 10.7))
    }

    @Test func delayIsClampedToTheSettingRange() {
        #expect(TypeSelectMatcher(delay: 0.1).delay == 0.5)
        #expect(TypeSelectMatcher(delay: 9).delay == 5.0)
        #expect(TypeSelectMatcher().delay == 1.0)
    }
}
