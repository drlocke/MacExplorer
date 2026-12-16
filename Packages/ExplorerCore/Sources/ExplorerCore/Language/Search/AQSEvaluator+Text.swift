import Foundation

extension AQSEvaluator {
    /// Text folding and matching shared by terms and string restrictions (SRCH-034, SRCH-036,
    /// SRCH-038, SRCH-043).
    enum Text {
        /// NFC, case- and width-folded, and diacritic-folded unless diacritics are distinguished.
        static func fold(_ text: String, distinguishesDiacritics: Bool) -> String {
            var options: String.CompareOptions = [.caseInsensitive, .widthInsensitive]
            if !distinguishesDiacritics { options.insert(.diacriticInsensitive) }
            return text.precomposedStringWithCanonicalMapping.folding(options: options, locale: nil).precomposedStringWithCanonicalMapping
        }

        /// The indices where words start: after spaces, punctuation, symbols, `_` and `-`, at
        /// camelCase humps and at digit/letter transitions.
        static func wordStarts(in text: String) -> [String.Index] {
            var starts: [String.Index] = []
            var previous: Character?
            var index = text.startIndex
            while index < text.endIndex {
                let character = text[index]
                if isWordCharacter(character) {
                    if let previous {
                        if !isWordCharacter(previous) {
                            starts.append(index)
                        } else if previous.isLowercase, character.isUppercase {
                            starts.append(index)
                        } else if previous.isLetter, character.isNumber {
                            starts.append(index)
                        } else if previous.isNumber, character.isLetter {
                            starts.append(index)
                        }
                    } else {
                        starts.append(index)
                    }
                }
                previous = character
                index = text.index(after: index)
            }
            return starts
        }

        static func isWordCharacter(_ character: Character) -> Bool {
            character.isLetter || character.isNumber
        }

        /// The words of `text` (split at the boundaries of ``wordStarts(in:)``), folded.
        static func words(of text: String, distinguishesDiacritics: Bool) -> [String] {
            let starts = wordStarts(in: text)
            var words: [String] = []
            for (position, start) in starts.enumerated() {
                let limit = position + 1 < starts.count ? starts[position + 1] : text.endIndex
                var end = start
                while end < limit, isWordCharacter(text[end]) { end = text.index(after: end) }
                if end > start { words.append(fold(String(text[start..<end]), distinguishesDiacritics: distinguishesDiacritics)) }
            }
            return words
        }

        /// Whether a word of `text` starts with `foldedValue` (a value with spaces may span
        /// words: `annual rep` matches `2024 annual report`).
        static func hasWordPrefix(_ text: String, _ foldedValue: String, distinguishesDiacritics: Bool) -> Bool {
            guard !foldedValue.isEmpty else { return true }
            for start in wordStarts(in: text) {
                if fold(String(text[start...]), distinguishesDiacritics: distinguishesDiacritics).hasPrefix(foldedValue) { return true }
            }
            return false
        }

        /// Whether the words of `foldedValueWords` occur as consecutive whole words of `text`.
        static func hasWordSequence(_ text: String, _ foldedValueWords: [String], distinguishesDiacritics: Bool) -> Bool {
            guard !foldedValueWords.isEmpty else { return false }
            let words = words(of: text, distinguishesDiacritics: distinguishesDiacritics)
            guard words.count >= foldedValueWords.count else { return false }
            for start in 0...(words.count - foldedValueWords.count) where Array(words[start..<(start + foldedValueWords.count)]) == foldedValueWords {
                return true
            }
            return false
        }

        // MARK: Wildcards

        /// A compiled DOS wildcard pattern (`*` = any run, `?` = one character), anchored.
        struct Glob: Hashable, Sendable {
            enum Element: Hashable, Sendable {
                case literal(Character)
                case any
                case anyRun
            }

            let elements: [Element]

            init(pattern foldedPattern: String) {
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

            /// The longest literal run, used as a Spotlight candidate filter.
            var longestLiteral: String {
                var best = ""
                var current = ""
                for element in elements {
                    if case .literal(let character) = element {
                        current.append(character)
                    } else {
                        if current.count > best.count { best = current }
                        current = ""
                    }
                }
                return current.count > best.count ? current : best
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

        // MARK: Fuzzy matching

        /// Whether two words are within Damerau–Levenshtein distance 1 (one insertion, deletion,
        /// substitution or transposition of adjacent characters).
        static func isWithinOneEdit(_ lhs: String, _ rhs: String) -> Bool {
            let a = Array(lhs)
            let b = Array(rhs)
            if a == b { return true }
            if abs(a.count - b.count) > 1 { return false }
            if a.count == b.count {
                var differences: [Int] = []
                for index in a.indices where a[index] != b[index] {
                    differences.append(index)
                    if differences.count > 2 { return false }
                }
                if differences.count == 1 { return true }
                if differences.count == 2 {
                    let (first, second) = (differences[0], differences[1])
                    return second == first + 1 && a[first] == b[second] && a[second] == b[first]
                }
                return false
            }
            let (shorter, longer) = a.count < b.count ? (a, b) : (b, a)
            var i = 0
            var j = 0
            var skipped = false
            while i < shorter.count, j < longer.count {
                if shorter[i] == longer[j] {
                    i += 1
                    j += 1
                } else {
                    if skipped { return false }
                    skipped = true
                    j += 1
                }
            }
            return true
        }
    }
}
