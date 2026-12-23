import Foundation

/// A text prepared for Find Command or Folder… (PAL-003): folded to lowercase letters and digits
/// without accents, split into words, with the way back to the original characters so that the
/// matched letters can be highlighted.
///
/// Preparing a text allocates; matching a prepared text does not. The entries of the finder are
/// prepared once and matched on every key press.
public struct CommandFinderText: Hashable, Sendable {
    /// The original text.
    public let string: String
    /// The folded letters and digits; words are separated by one space.
    let scalars: [UInt32]
    /// The words as ranges of ``scalars``: a new word starts after a separator and at a capital
    /// letter inside a name ("MacExplorer" has the words "mac" and "explorer").
    let words: [Range<Int>]
    /// The UTF-16 range in ``string`` of the character each folded letter comes from.
    private let sources: [Range<Int32>]

    /// The separator between the words of ``scalars``.
    static let space: UInt32 = 0x20

    /// A prepared text. `transliteratesUmlauts` folds "ö" to "oe" instead of "o".
    public init(_ string: String, transliteratesUmlauts: Bool = false) {
        self.string = string
        var scalars: [UInt32] = []
        var sources: [Range<Int32>] = []
        var starts: [Int] = []
        scalars.reserveCapacity(string.utf16.count)
        sources.reserveCapacity(string.utf16.count)
        var offset: Int32 = 0
        var needsSpace = false
        var previousIsLowercase = false
        for character in string {
            let length = Int32(character.utf16.count)
            let source = offset..<(offset + length)
            offset += length
            let folded = Self.fold(character, transliteratesUmlauts: transliteratesUmlauts)
            guard !folded.isEmpty else {
                needsSpace = !scalars.isEmpty
                previousIsLowercase = false
                continue
            }
            if needsSpace {
                scalars.append(Self.space)
                sources.append(source.lowerBound..<source.lowerBound)
            }
            let isUppercase = character.isUppercase
            if scalars.isEmpty || needsSpace || (isUppercase && previousIsLowercase) { starts.append(scalars.count) }
            needsSpace = false
            previousIsLowercase = !isUppercase && character.isLetter
            for scalar in folded {
                scalars.append(scalar)
                sources.append(source)
            }
        }
        self.scalars = scalars
        self.sources = sources
        words = starts.enumerated().map { index, start in
            var end = index + 1 < starts.count ? starts[index + 1] : scalars.count
            if end > start, end < scalars.count, scalars[end - 1] == Self.space { end -= 1 }
            return start..<end
        }
    }

    /// The prepared texts of a string: the text without accents and, when it has umlauts, also
    /// the spelling "loeschen" for "löschen".
    public static func variants(of string: String) -> [CommandFinderText] {
        let text = CommandFinderText(string)
        guard string.contains(where: { umlauts[$0] != nil }) else { return [text] }
        return [text, CommandFinderText(string, transliteratesUmlauts: true)]
    }

    private static let umlauts: [Character: String] = ["ä": "ae", "ö": "oe", "ü": "ue", "Ä": "ae", "Ö": "oe", "Ü": "ue"]

    /// The folded letters of a character: nothing for separators and punctuation.
    private static func fold(_ character: Character, transliteratesUmlauts: Bool) -> [UInt32] {
        if let ascii = character.asciiValue {
            switch ascii {
            case 0x41...0x5A: return [UInt32(ascii) + 0x20]
            case 0x61...0x7A, 0x30...0x39: return [UInt32(ascii)]
            default: return []
            }
        }
        if character == "ß" || character == "ẞ" { return [0x73, 0x73] }
        if transliteratesUmlauts, let text = umlauts[character] { return text.unicodeScalars.map(\.value) }
        let folded = String(character).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(\.value)
    }

    /// Whether the letters from `index` on start with `token` (which has no spaces, so a match
    /// never leaves the word group).
    func hasPrefix(_ token: ArraySlice<UInt32>, at index: Int) -> Bool {
        guard index + token.count <= scalars.count else { return false }
        var position = index
        for scalar in token {
            if scalars[position] != scalar { return false }
            position += 1
        }
        return true
    }

    /// Whether the letters of a range end a word (the next one is a separator or the end).
    func endsWord(at end: Int) -> Bool {
        end == scalars.count || scalars[end] == Self.space
    }

    /// The first position of `token` anywhere in the text.
    func firstPosition(of token: ArraySlice<UInt32>) -> Int? {
        guard let first = token.first, scalars.count >= token.count else { return nil }
        for index in 0...(scalars.count - token.count) where scalars[index] == first && hasPrefix(token, at: index) { return index }
        return nil
    }

    /// The UTF-16 range in ``string`` of a range of folded letters.
    func sourceRange(of range: Range<Int>) -> NSRange? {
        guard !range.isEmpty, range.upperBound <= sources.count else { return nil }
        let start = Int(sources[range.lowerBound].lowerBound)
        let end = Int(sources[range.upperBound - 1].upperBound)
        return NSRange(location: start, length: end - start)
    }
}

/// What was typed into Find Command or Folder…, prepared for matching: the words without case
/// and accents.
public struct CommandFinderQuery: Hashable, Sendable {
    /// The typed text without surrounding white space.
    public let text: String
    /// The folded words.
    let tokens: [[UInt32]]
    /// The folded words joined by spaces.
    let joined: [UInt32]

    /// A query.
    public init(_ text: String) {
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let folded = CommandFinderText(self.text)
        joined = folded.scalars
        tokens = folded.scalars.split(separator: CommandFinderText.space).map(Array.init)
    }

    /// Whether nothing was typed.
    public var isEmpty: Bool { text.isEmpty }

    /// Whether the text looks like a path or an address and not like a name to look for.
    public enum AddressForm: Hashable, Sendable {
        /// A name.
        case none
        /// Two names with a slash between them ("Documents/Invoices", but also "AC/DC").
        case possible
        /// Starts like a path: `/`, `~`, `\\`, a drive letter (`C:`), a variable (`%TEMP%`, `$HOME`)
        /// or a scheme (`shell:`, `smb://`).
        case certain
    }

    /// Whether the text is a path or an address.
    public var addressForm: AddressForm {
        guard let first = text.first else { return .none }
        if first == "/" || first == "~" || text.hasPrefix("\\\\") { return .certain }
        if first == "%" || first == "$", text.count > 1 { return .certain }
        if text.contains("://") || text.lowercased().hasPrefix("shell:") { return .certain }
        let head = Array(text.prefix(3))
        if head.count >= 2, first.isASCII, first.isLetter, head[1] == ":", head.count == 2 || head[2] == "\\" || head[2] == "/" { return .certain }
        return text.contains("/") && !text.contains(" / ") ? .possible : .none
    }
}
