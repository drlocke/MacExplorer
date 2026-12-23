import Foundation

/// One text an entry of Find Command or Folder… is found by.
public struct CommandFinderField: Hashable, Sendable {
    /// Where the text comes from; it decides how much a match counts.
    public enum Role: String, Hashable, Sendable, CaseIterable {
        /// The name the entry shows.
        case title
        /// The same name in the other language, or another title of the command.
        case otherTitle
        /// A word people know the function by ("Recycle Bin", "Unzip").
        case keyword
        /// Where the entry is: the menu, the section of Settings, the folder's path.
        case place

        /// The weight of a match.
        var weight: Double {
            switch self {
            case .title: 1
            case .otherTitle: 0.92
            case .keyword: 0.88
            case .place: 0.4
            }
        }
    }

    /// Where the text comes from.
    public let role: Role
    /// The prepared text.
    public let text: CommandFinderText

    /// A field.
    public init(role: Role, text: CommandFinderText) {
        self.role = role
        self.text = text
    }

    /// The fields of a text: one, and a second one for the spelling of umlauts as "ae", "oe", "ue".
    public static func fields(_ role: Role, _ string: String) -> [CommandFinderField] {
        CommandFinderText.variants(of: string).filter { !$0.scalars.isEmpty }.map { CommandFinderField(role: role, text: $0) }
    }
}

/// Finds and rates entries of Find Command or Folder… (PAL-003).
///
/// Every typed word has to occur in one of the entry's texts. From best to worst a word is found
/// as a whole word, as the start of a word ("umben" → "Umbenennen"), as the initials of a name
/// ("nf", "nefo" → "New Folder"), inside a word ("ordner" → "Unterordner") and, in the tolerant
/// pass, with one slip: two swapped, one missing, one extra or one wrong letter ("downlaods",
/// "nof" → "New Folder").
public enum CommandFinderMatcher {
    /// The best rating of a query against an entry's texts, `nil` when a word is missing.
    public static func score(_ query: CommandFinderQuery, in fields: [CommandFinderField], tolerant: Bool = false) -> Double? {
        guard !query.tokens.isEmpty else { return nil }
        var total = 0.0
        for token in query.tokens {
            var best = 0.0
            for field in fields {
                guard let hit = hit(token, in: field.text, usesInitials: query.tokens.count == 1, tolerant: tolerant) else { continue }
                best = max(best, hit.score * field.role.weight)
            }
            guard best > 0 else { return nil }
            total += best
        }
        total /= Double(query.tokens.count)
        // The typed words in their order at the start of a name beat the same words elsewhere.
        var phrase = 0.0
        for field in fields where field.role != .place && field.text.hasPrefix(query.joined[...], at: 0) {
            phrase = max(phrase, (field.text.scalars.count == query.joined.count ? 40 : 20) * field.role.weight)
        }
        let length = fields.first.map { min($0.text.scalars.count, 60) } ?? 0
        return total + phrase - Double(length) * 0.05
    }

    /// The matched letters of a title, as UTF-16 ranges in reading order.
    public static func highlights(_ query: CommandFinderQuery, in title: String) -> [NSRange] {
        let texts = CommandFinderText.variants(of: title)
        for tolerant in [false, true] {
            for text in texts {
                var ranges: [NSRange] = []
                for token in query.tokens {
                    guard let hit = hit(token, in: text, usesInitials: query.tokens.count == 1, tolerant: tolerant) else { continue }
                    ranges += hit.ranges.compactMap(text.sourceRange(of:))
                }
                if !ranges.isEmpty { return merged(ranges) }
            }
        }
        return []
    }

    /// The ranges in reading order without overlaps.
    private static func merged(_ ranges: [NSRange]) -> [NSRange] {
        var result: [NSRange] = []
        for range in ranges.sorted(by: { $0.location < $1.location }) {
            if let last = result.last, range.location <= NSMaxRange(last) {
                result[result.count - 1] = NSUnionRange(last, range)
            } else {
                result.append(range)
            }
        }
        return result
    }

    // MARK: One word

    /// How a word was found.
    struct Hit: Hashable {
        /// 0 … 100.
        var score: Double
        /// The matched letters.
        var ranges: [Range<Int>]
    }

    static func hit(_ token: [UInt32], in text: CommandFinderText, usesInitials: Bool, tolerant: Bool) -> Hit? {
        if let exact = wordHit(token[...], in: text) { return exact }
        let initials = usesInitials ? initialsHit(token, in: text) : nil
        if let initials { return initials }
        // Inside a word: two letters are inside too many names.
        if token.count >= 3, let position = text.firstPosition(of: token[...]) {
            return Hit(score: 45 + 10 * Double(token.count) / Double(max(text.scalars.count, 1)), ranges: [position..<(position + token.count)])
        }
        return tolerant ? tolerantHit(token, in: text, usesInitials: usesInitials) : nil
    }

    /// The word as a whole word or as the start of one; earlier words count a little more.
    private static func wordHit(_ token: ArraySlice<UInt32>, in text: CommandFinderText) -> Hit? {
        var best: Hit?
        for (index, word) in text.words.enumerated() where text.hasPrefix(token, at: word.lowerBound) {
            let end = word.lowerBound + token.count
            let share = Double(token.count) / Double(max(word.count, token.count))
            let score = (text.endsWord(at: end) ? 100 : 75 + 20 * share) - Double(min(index, 5)) * 2
            if score > best?.score ?? 0 { best = Hit(score: score, ranges: [word.lowerBound..<end]) }
        }
        return best
    }

    /// The most letters taken as initials.
    private static let initialsLimit = 8

    /// The letters as the starts of consecutive words ("nf", "nefo" → "New Folder"). One word
    /// may be left out ("cp" → "Copy as Path"); such a hit rates below every other exact one,
    /// because three letters fit many long names this way.
    static func initialsHit(_ token: [UInt32], in text: CommandFinderText) -> Hit? {
        guard (2...initialsLimit).contains(token.count), text.words.count >= 2 else { return nil }
        for start in text.words.indices {
            guard start < text.words.count - 1 else { break }
            for skips in 0...1 {
                guard let ranges = consume(token[...], from: start, skips: skips, in: text), ranges.count >= 2 else { continue }
                return Hit(score: 65 - Double(min(start, 4)) * 4 - Double(skips) * 30, ranges: ranges)
            }
        }
        return nil
    }

    /// Takes the letters from the starts of the words `index`, `index + 1` …, leaving out at most
    /// `skips` words after the first.
    private static func consume(_ token: ArraySlice<UInt32>, from index: Int, skips: Int, in text: CommandFinderText) -> [Range<Int>]? {
        guard !token.isEmpty else { return [] }
        guard index < text.words.count else { return nil }
        let word = text.words[index]
        var length = min(token.count, word.count)
        while length > 0 {
            if text.hasPrefix(token.prefix(length), at: word.lowerBound) {
                let rest = token.dropFirst(length)
                if let ranges = consume(rest, from: index + 1, skips: skips, in: text) {
                    return [word.lowerBound..<(word.lowerBound + length)] + ranges
                }
                if skips > 0, let ranges = consume(rest, from: index + 2, skips: skips - 1, in: text) {
                    return [word.lowerBound..<(word.lowerBound + length)] + ranges
                }
            }
            length -= 1
        }
        return nil
    }

    // MARK: Slips

    /// The word with one slip: two neighbouring letters swapped (from three letters on), or one
    /// letter missing, extra or wrong (from four letters on, never the first).
    private static func tolerantHit(_ token: [UInt32], in text: CommandFinderText, usesInitials: Bool) -> Hit? {
        guard token.count >= 3 else { return nil }
        for index in 0..<(token.count - 1) where token[index] != token[index + 1] {
            var swapped = token
            swapped.swapAt(index, index + 1)
            if var hit = wordHit(swapped[...], in: text) {
                hit.score *= 0.4
                return hit
            }
            // Swapped letters that spell every word of a name ("nof" → "New Folder") are hardly a
            // coincidence.
            if usesInitials, var hit = initialsHit(swapped, in: text) {
                hit.score *= hit.ranges.count == text.words.count ? 0.9 : 0.4
                return hit
            }
        }
        guard token.count >= 4 else { return nil }
        for word in text.words {
            guard let length = lengthWithOneSlip(token, at: word.lowerBound, in: text) else { continue }
            return Hit(score: 30, ranges: [word.lowerBound..<(word.lowerBound + length)])
        }
        return nil
    }

    /// The number of letters of the text that `token` covers from `start` on with exactly one
    /// missing, extra or wrong letter; `nil` when more is different.
    private static func lengthWithOneSlip(_ token: [UInt32], at start: Int, in text: CommandFinderText) -> Int? {
        var position = 0
        while position < token.count, start + position < text.scalars.count, text.scalars[start + position] == token[position] { position += 1 }
        guard position > 0, position < token.count else { return nil }
        let mismatch = start + position
        // One wrong letter.
        if mismatch < text.scalars.count, text.scalars[mismatch] != CommandFinderText.space, text.hasPrefix(token[(position + 1)...], at: mismatch + 1) { return token.count }
        // One extra letter was typed.
        if text.hasPrefix(token[(position + 1)...], at: mismatch) { return token.count - 1 }
        // One letter was left out.
        if mismatch < text.scalars.count, text.scalars[mismatch] != CommandFinderText.space, text.hasPrefix(token[position...], at: mismatch + 1) { return token.count + 1 }
        return nil
    }
}
