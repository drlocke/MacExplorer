import Foundation

/// Text folding and word logic shared by the ranking, content matching, suggestions and the
/// name index. The rules mirror ExplorerCore's `AQSEvaluator` (SRCH-034): case, width and —
/// unless diacritics are distinguished — diacritics are ignored; both sides are NFC-normalized;
/// words start after spaces, punctuation, `_` and `-`, at camelCase humps and at digit/letter
/// transitions.
enum SearchText {
    /// NFC, case- and width-folded, and diacritic-folded unless `distinguishesDiacritics`.
    static func fold(_ text: String, distinguishesDiacritics: Bool = false) -> String {
        var options: String.CompareOptions = [.caseInsensitive, .widthInsensitive]
        if !distinguishesDiacritics { options.insert(.diacriticInsensitive) }
        return text.precomposedStringWithCanonicalMapping.folding(options: options, locale: nil).precomposedStringWithCanonicalMapping
    }

    static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    /// The character offsets where words start.
    static func wordStartOffsets(in text: String) -> [Int] {
        var starts: [Int] = []
        var previous: Character?
        for (offset, character) in text.enumerated() {
            defer { previous = character }
            guard isWordCharacter(character) else { continue }
            guard let previous else {
                starts.append(offset)
                continue
            }
            if !isWordCharacter(previous)
                || (previous.isLowercase && character.isUppercase)
                || (previous.isLetter && character.isNumber)
                || (previous.isNumber && character.isLetter) {
                starts.append(offset)
            }
        }
        return starts
    }

    /// Whether a word of `text` starts with the folded value (`fold` is applied to `text`).
    static func hasWordPrefix(_ text: String, foldedValue: String, distinguishesDiacritics: Bool = false) -> Bool {
        guard !foldedValue.isEmpty else { return true }
        let characters = Array(text)
        for start in wordStartOffsets(in: text) {
            let suffix = String(characters[start...])
            if fold(suffix, distinguishesDiacritics: distinguishesDiacritics).hasPrefix(foldedValue) { return true }
        }
        return false
    }

    /// Whether `foldedNeedle` occurs in `foldedHaystack` at a word start: the preceding
    /// character is not a letter or digit (content matching works on plain folded text, where
    /// camelCase humps are gone).
    static func containsWordPrefix(_ foldedHaystack: String, _ foldedNeedle: String) -> Bool {
        guard !foldedNeedle.isEmpty else { return true }
        var searchRange = foldedHaystack.startIndex..<foldedHaystack.endIndex
        while let found = foldedHaystack.range(of: foldedNeedle, options: [.literal], range: searchRange) {
            if found.lowerBound == foldedHaystack.startIndex {
                return true
            }
            let before = foldedHaystack[foldedHaystack.index(before: found.lowerBound)]
            if !isWordCharacter(before) { return true }
            guard found.lowerBound < foldedHaystack.endIndex else { break }
            searchRange = foldedHaystack.index(after: found.lowerBound)..<foldedHaystack.endIndex
        }
        return false
    }

    /// Collapses every run of whitespace into one space (phrases in contents, SRCH-037).
    static func collapsingWhitespace(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var lastWasSpace = false
        for character in text {
            if character.isWhitespace {
                if !lastWasSpace { result.append(" ") }
                lastWasSpace = true
            } else {
                result.append(character)
                lastWasSpace = false
            }
        }
        return result
    }

    /// A compiled, anchored DOS wildcard pattern (`*` any run, `?` one character) over folded
    /// text (SRCH-036).
    struct Glob: Hashable, Sendable {
        enum Element: Hashable, Sendable {
            case literal(Character)
            case any
            case anyRun
        }

        let elements: [Element]

        init(foldedPattern: String) {
            var elements: [Element] = []
            for character in foldedPattern {
                switch character {
                case "*": if elements.last != .anyRun { elements.append(.anyRun) }
                case "?": elements.append(.any)
                default: elements.append(.literal(character))
                }
            }
            self.elements = elements
        }

        func matches(_ foldedText: String) -> Bool {
            let text = Array(foldedText)
            var textIndex = 0
            var patternIndex = 0
            var starPattern = -1
            var starText = 0
            while textIndex < text.count {
                if patternIndex < elements.count {
                    switch elements[patternIndex] {
                    case .anyRun:
                        starPattern = patternIndex
                        starText = textIndex
                        patternIndex += 1
                        continue
                    case .any:
                        textIndex += 1
                        patternIndex += 1
                        continue
                    case .literal(let character) where character == text[textIndex]:
                        textIndex += 1
                        patternIndex += 1
                        continue
                    default:
                        break
                    }
                }
                guard starPattern >= 0 else { return false }
                patternIndex = starPattern + 1
                starText += 1
                textIndex = starText
            }
            while patternIndex < elements.count, elements[patternIndex] == .anyRun { patternIndex += 1 }
            return patternIndex == elements.count
        }
    }
}
