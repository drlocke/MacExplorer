import Foundation

/// The natural ("logical") string order of Windows `StrCmpLogicalW` (VIEW-043, Appendix C §C.4.9).
///
/// Digit runs compare as numbers ("file2" < "file10"), case and width are ignored, umlauts sort
/// with their base letter ("Äpfel" next to "Apfel") and the order is total: two different
/// strings never compare equal. The order follows the collation of
/// `compare(_:options: [.numeric, .caseInsensitive, .widthInsensitive, .forcedOrdering], locale:)`
/// for file names: whitespace, then punctuation and symbols (CLDR root order for ASCII), then
/// digits, then letters in script order. With ``isNumeric`` off, digits compare one by one
/// (VIEW-047: file1, file10, file2).
///
/// Foundation's comparison is not a consistent order for arbitrary strings (probed: some
/// pairs compare "descending" in both directions, and triples violate transitivity), which
/// makes sorting results depend on the algorithm. `NaturalCompare` therefore uses its own
/// multi-level key — primary: folded weights with numeric runs; secondary: diacritics;
/// tertiary: case (lowercase first); last: the scalars — which is a strict total order.
/// ``SortKey`` precomputes the primary level once per string for fast sorting.
public struct NaturalCompare: Sendable, Hashable {
    /// Whether digit runs compare by value (`view.naturalSort`, default on).
    public var isNumeric: Bool
    /// The collation locale (folding rules).
    public var locale: Locale {
        didSet { foldsASCIIPlainly = Self.foldsASCIIPlainly(in: locale) }
    }
    /// Whether folding an ASCII string in ``locale`` only lowercases A–Z, so its primary key
    /// can be built without Foundation's folding (VIEWS-G286: the folding is most of the cost
    /// of a key, and it does not scale across threads).
    private var foldsASCIIPlainly: Bool

    /// A comparator; numeric (natural) order in the current locale by default.
    public init(numeric: Bool = true, locale: Locale = .autoupdatingCurrent) {
        self.isNumeric = numeric
        self.locale = locale
        foldsASCIIPlainly = Self.foldsASCIIPlainly(in: locale)
    }

    /// Case folding maps ASCII letters to ASCII lowercase except where the language has its
    /// own rules for "I" (Turkish and Azerbaijani dotless ı, Lithuanian dot retention).
    private static func foldsASCIIPlainly(in locale: Locale) -> Bool {
        guard let language = locale.language.languageCode?.identifier else { return true }
        return !["tr", "az", "lt"].contains(language)
    }

    /// The `String.CompareOptions` this order corresponds to.
    public var options: String.CompareOptions {
        isNumeric ? [.numeric, .caseInsensitive, .widthInsensitive, .forcedOrdering] : [.caseInsensitive, .widthInsensitive, .forcedOrdering]
    }

    /// A string with its precomputed primary collation level.
    public struct SortKey: Sendable, Hashable {
        /// The original string (used for the tie-breaking levels).
        public let string: String
        /// The primary level as an order-preserving string (compared by scalar value).
        let primary: String
    }

    /// The precomputed key of `string`.
    public func sortKey(for string: String) -> SortKey {
        SortKey(string: string, primary: primaryKey(for: string))
    }

    /// Compares two strings in natural order.
    public func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        if lhs == rhs { return .orderedSame }
        return compare(sortKey(for: lhs), sortKey(for: rhs))
    }

    /// Compares two precomputed keys.
    public func compare(_ lhs: SortKey, _ rhs: SortKey) -> ComparisonResult {
        if lhs.primary != rhs.primary { return lhs.primary < rhs.primary ? .orderedAscending : .orderedDescending }
        return tieBreak(lhs.string, rhs.string)
    }

    /// Whether `lhs` sorts before `rhs`.
    public func areInIncreasingOrder(_ lhs: String, _ rhs: String) -> Bool {
        compare(lhs, rhs) == .orderedAscending
    }

    /// Sorts strings in natural order (deterministic; equal strings keep their input order).
    public func sorted(_ strings: [String]) -> [String] {
        let keys = strings.map(sortKey(for:))
        let order = Array(keys.indices).sorted { lhs, rhs in
            let a = keys[lhs], b = keys[rhs]
            if a.primary != b.primary { return a.primary < b.primary }
            let result = tieBreak(a.string, b.string)
            return result == .orderedSame ? lhs < rhs : result == .orderedAscending
        }
        return order.map { strings[$0] }
    }

    // MARK: - Levels

    /// Secondary (diacritics), tertiary (case, lowercase first) and final (scalar) levels.
    func tieBreak(_ lhs: String, _ rhs: String) -> ComparisonResult {
        if lhs == rhs { return .orderedSame }
        let secondaryA = lhs.folding(options: [.caseInsensitive, .widthInsensitive], locale: locale)
        let secondaryB = rhs.folding(options: [.caseInsensitive, .widthInsensitive], locale: locale)
        if secondaryA != secondaryB { return secondaryA < secondaryB ? .orderedAscending : .orderedDescending }
        let tertiaryA = Self.caseWeights(lhs.folding(options: [.widthInsensitive], locale: locale))
        let tertiaryB = Self.caseWeights(rhs.folding(options: [.widthInsensitive], locale: locale))
        if tertiaryA != tertiaryB { return tertiaryA.lexicographicallyPrecedes(tertiaryB) ? .orderedAscending : .orderedDescending }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }

    /// Lowercase before uppercase for the same letter (the CLDR default).
    private static func caseWeights(_ text: String) -> [UInt32] {
        text.unicodeScalars.map { scalar in
            let lower = scalar.properties.lowercaseMapping.unicodeScalars.first?.value ?? scalar.value
            return lower &* 2 &+ (scalar.properties.isUppercase ? 1 : 0)
        }
    }

    // Token classes of the primary level; each token is a class marker followed by its value.
    private static let whitespaceMarker: UInt8 = 0x01
    private static let punctuationMarker: UInt8 = 0x02
    private static let digitMarker: UInt8 = 0x03
    private static let letterMarker: UInt8 = 0x04

    /// Class and value byte of every ASCII scalar (0 = not in the fast table).
    private static let asciiTable: [(UInt8, UInt8)] = {
        var table = [(UInt8, UInt8)](repeating: (0, 0), count: 128)
        // CLDR root order of ASCII punctuation and symbols (variable characters first, currency last).
        for (index, byte) in "_-,;:!?.'\"()[]{}@*/\\&#%`^+<=>|~$".utf8.enumerated() {
            table[Int(byte)] = (punctuationMarker, 0x21 + UInt8(index))
        }
        for byte in [UInt8(0x09), 0x0A, 0x0B, 0x0C, 0x0D, 0x20] { table[Int(byte)] = (whitespaceMarker, byte) }
        for byte in UInt8(ascii: "a")...UInt8(ascii: "z") { table[Int(byte)] = (letterMarker, byte) }
        for byte in UInt8(ascii: "A")...UInt8(ascii: "Z") { table[Int(byte)] = (letterMarker, byte + 0x20) }
        for byte in UInt8(ascii: "0")...UInt8(ascii: "9") { table[Int(byte)] = (digitMarker, byte) }
        return table
    }()

    /// The primary key of an all-ASCII folded string, built on bytes (the common fast path).
    private func asciiPrimaryKey(_ folded: String) -> String? {
        var contiguous = folded
        contiguous.makeContiguousUTF8()
        let result = contiguous.utf8.withContiguousStorageIfAvailable { bytes -> String? in
            var key: [UInt8] = []
            key.reserveCapacity(bytes.count * 2 + 4)
            var digitStart = -1
            func flush(_ end: Int) {
                guard digitStart >= 0 else { return }
                var first = digitStart
                while first < end, bytes[first] == UInt8(ascii: "0") { first += 1 }
                key.append(Self.digitMarker)
                key.append(UInt8(min(end - first + 1, 0x7F)))
                key.append(contentsOf: bytes[first..<end])
                digitStart = -1
            }
            for index in 0..<bytes.count {
                let byte = bytes[index]
                guard byte < 0x80 else { return nil }
                let (marker, value) = Self.asciiTable[Int(byte)]
                if marker == Self.digitMarker, isNumeric {
                    if digitStart < 0 { digitStart = index }
                    continue
                }
                flush(index)
                if marker != 0 {
                    key.append(marker)
                    key.append(value)
                } else {
                    key.append(Self.whitespaceMarker)
                    key.append(byte)
                }
            }
            flush(bytes.count)
            return String(decoding: key, as: UTF8.self)
        }
        return result ?? nil
    }

    /// Latin letters without a decomposition and their primary letters (DUCET expansions).
    private static let letterExpansions: [UInt32: String] = [
        0x00E6: "ae", 0x0153: "oe", 0x00F8: "o", 0x0111: "d", 0x00F0: "d", 0x0142: "l", 0x00FE: "th", 0x0127: "h",
        0x014B: "n", 0x0131: "i", 0x00DF: "ss",
    ]

    /// The primary level: folded case-, diacritic- and width-insensitively, tokens encoded as
    /// class marker + value so that the scalar order of the key is the collation order.
    func primaryKey(for string: String) -> String {
        // ASCII needs no diacritic or width folding, and the byte table already folds case.
        if foldsASCIIPlainly, let ascii = asciiPrimaryKey(string) { return ascii }
        return primaryKeyByFolding(string)
    }

    /// The primary key through Foundation's folding (every string the ASCII path cannot take).
    func primaryKeyByFolding(_ string: String) -> String {
        let folded = string.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
        if let ascii = asciiPrimaryKey(folded) { return ascii }
        var key = String.UnicodeScalarView()
        var digits: [UInt8] = []
        func flushDigits() {
            guard !digits.isEmpty else { return }
            let significant = digits.drop { $0 == UInt8(ascii: "0") }
            key.append(Unicode.Scalar(Self.digitMarker))
            key.append(Unicode.Scalar(UInt8(min(significant.count + 1, 0x7F))))
            for digit in significant { key.append(Unicode.Scalar(digit)) }
            digits.removeAll(keepingCapacity: true)
        }
        for scalar in folded.unicodeScalars {
            if scalar.isASCII {
                let (marker, value) = Self.asciiTable[Int(scalar.value)]
                if marker == Self.digitMarker, isNumeric {
                    digits.append(value)
                    continue
                }
                flushDigits()
                if marker != 0 {
                    key.append(Unicode.Scalar(marker))
                    key.append(Unicode.Scalar(value))
                } else {
                    // Control characters sort with whitespace.
                    key.append(Unicode.Scalar(Self.whitespaceMarker))
                    key.append(Unicode.Scalar(UInt8(scalar.value)))
                }
                continue
            }
            let properties = scalar.properties
            if properties.numericType == .decimal, let value = properties.numericValue, value >= 0, value < 10 {
                let byte = UInt8(ascii: "0") + UInt8(value)
                if isNumeric {
                    digits.append(byte)
                } else {
                    flushDigits()
                    key.append(Unicode.Scalar(Self.digitMarker))
                    key.append(Unicode.Scalar(byte))
                }
                continue
            }
            flushDigits()
            if let expansion = Self.letterExpansions[scalar.value] {
                for byte in expansion.utf8 {
                    key.append(Unicode.Scalar(Self.letterMarker))
                    key.append(Unicode.Scalar(byte))
                }
                continue
            }
            if properties.isWhitespace {
                key.append(Unicode.Scalar(Self.whitespaceMarker))
            } else if properties.isAlphabetic {
                key.append(Unicode.Scalar(Self.letterMarker))
            } else {
                key.append(Unicode.Scalar(Self.punctuationMarker))
            }
            key.append(scalar)
        }
        flushDigits()
        return String(key)
    }
}
