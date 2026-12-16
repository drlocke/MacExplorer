import Foundation

/// The Advanced Query Syntax keyword tables: property keywords, Boolean operators and the value
/// words of kinds, sizes, durations, ratings, Booleans, orientations and stores (SRCH-041,
/// SRCH-046, SRCH-047, SRCH-110, Appendix C §C.5).
///
/// Keyword tables are *data*, separate from the UI strings, so further languages can be added.
/// Resolution rules (Appendix C §C.5.1):
/// 1. Canonical names (`System.Size`) always resolve, in every language; raw Spotlight names
///    (`kMDItemPixelWidth`) pass through.
/// 2. Explicit English aliases always resolve; explicit German aliases (and their ASCII
///    transliterations such as `groesse`) resolve when the UI language is German.
/// 3. Derived keywords (the column title without spaces and punctuation, diacritics kept, plus
///    the transliteration) resolve for English always and for the UI language.
/// 4. Explicit aliases beat derived ones; between derived keywords the earlier row wins. An
///    explicit alias listed by several rows (`by`, `von`) means the union of those properties.
/// 5. Unknown keywords are plain search text.
public enum AQSKeywordTable {
    /// A keyword language.
    public enum Language: String, Hashable, Codable, Sendable, CaseIterable {
        /// English keywords (always accepted).
        case english = "en"
        /// German keywords.
        case german = "de"

        /// The language for an identifier such as `de`, `de-DE` or `en_US` (English fallback).
        public init(identifier: String) {
            self = identifier.lowercased().hasPrefix("de") ? .german : .english
        }

        /// The current UI language: a forced language (``LocalizationOverride``) or the language
        /// the ExplorerCore bundle resolves to.
        public static var current: Language {
            if let forced = LocalizationOverride.effectiveLanguage { return Language(identifier: forced) }
            let preferred = Bundle.preferredLocalizations(from: ExplorerCoreResources.bundle.localizations.isEmpty ? ["en", "de"] : ExplorerCoreResources.bundle.localizations).first
            return Language(identifier: preferred ?? "en")
        }

        /// The languages whose keywords are accepted: English always, plus the UI language.
        public var acceptedLanguages: [Language] { self == .english ? [.english] : [.english, self] }
    }

    /// The value type of a property, which decides the default operator and the accepted values
    /// (Appendix C §C.5.2).
    public enum ValueType: String, Hashable, Codable, Sendable {
        /// Text (default operator: word starts with).
        case string
        /// Multi-valued text such as authors and tags.
        case list
        /// Numbers (equality or interval match).
        case number
        /// Byte counts with units and the size buckets.
        case size
        /// Dates, date ranges and relative periods.
        case date
        /// Durations with units and the duration buckets.
        case duration
        /// Ratings: 0–5 stars or the Windows values 1–99.
        case rating
        /// Values of a fixed set (``PropertyEnumeration``).
        case enumeration
        /// `true`/`false` (German `ja`/`nein`).
        case bool
        /// Pixel dimensions `WxH`.
        case dimensions
        /// The multi-valued Windows kind (SRCH-051).
        case kind
    }

    /// What a keyword denotes.
    public enum Resolution: Hashable, Sendable {
        /// Catalog properties; several keys mean the union of their values (`tags` ∪ `keywords`,
        /// `authors` ∪ `artist`).
        case properties([PropertyKey], ValueType)
        /// `content:` / `contents:` / `inhalt:` (SRCH-059).
        case content
        /// `store:` (SRCH-048).
        case store
        /// A raw Spotlight attribute (`kMDItemPixelWidth`), read from `FileItem.extra` under a
        /// `PropertyKey` of the same name in crawled scopes.
        case spotlightAttribute(String)
        /// A keyword accepted without a macOS source (Windows-only canonical names, Outlook
        /// properties such as `isread:`); positive restrictions match nothing.
        case unavailable(String)
    }

    /// One row of the Appendix C property table (generated data in `AQSKeywordTable+Properties`).
    struct PropertyRow: Sendable {
        let key: PropertyKey
        let valueType: ValueType
        let english: [String]
        let german: [String]
        let canonicalName: String?
        let derivedEnglish: String?
        let derivedGerman: String?
    }

    /// Keywords accepted without a macOS source (SRCH-053, SRCH-060, SRCH-062).
    static let unavailableKeywords: [String] = [
        "due", "anniversary", "birthday", "status", "importance", "priority", "bcc", "isread", "is",
        "isflagged", "has", "followupflag", "iscompleted", "isrecurring", "isonline", "isdeleted",
        "firstname", "lastname", "jobtitle", "businesscity", "homephone", "mobilephone",
    ]

    /// Extra explicit English keywords that are not in the AQS column (SRCH-060 `documentformat`).
    static let extraEnglishKeywords: [String: [PropertyKey]] = [
        "documentformat": [.contentType],
    ]

    // MARK: - Lookup tables

    struct Tables: Sendable {
        var canonical: [String: [PropertyKey]] = [:]
        var explicitEnglish: [String: [PropertyKey]] = [:]
        var explicitGerman: [String: [PropertyKey]] = [:]
        var derivedEnglish: [String: PropertyKey] = [:]
        var derivedGerman: [String: PropertyKey] = [:]
        var valueTypes: [PropertyKey: ValueType] = [:]
        var canonicalNames: [PropertyKey: String] = [:]
        var preferredEnglish: [PropertyKey: String] = [:]
        var preferredGerman: [PropertyKey: String] = [:]
    }

    static let tables: Tables = {
        var tables = Tables()
        func add(_ keyword: String, _ key: PropertyKey, to dictionary: inout [String: [PropertyKey]]) {
            let normalized = normalizedKeyword(keyword)
            var keys = dictionary[normalized] ?? []
            if !keys.contains(key) { keys.append(key) }
            dictionary[normalized] = keys
        }
        for row in propertyRows {
            tables.valueTypes[row.key] = row.valueType
            if let canonical = row.canonicalName {
                add(canonical, row.key, to: &tables.canonical)
                tables.canonicalNames[row.key] = canonical
            }
            for keyword in row.english {
                add(keyword, row.key, to: &tables.explicitEnglish)
            }
            for keyword in row.german {
                add(keyword, row.key, to: &tables.explicitGerman)
                let ascii = transliterated(keyword)
                if ascii != keyword { add(ascii, row.key, to: &tables.explicitGerman) }
            }
            if let first = row.english.first { tables.preferredEnglish[row.key] = first }
            if let first = row.german.first { tables.preferredGerman[row.key] = first }
        }
        for (keyword, keys) in extraEnglishKeywords {
            for key in keys { add(keyword, key, to: &tables.explicitEnglish) }
        }
        for row in propertyRows {
            if let derived = row.derivedEnglish {
                let keyword = normalizedKeyword(derived)
                if tables.explicitEnglish[keyword] == nil, tables.derivedEnglish[keyword] == nil {
                    tables.derivedEnglish[keyword] = row.key
                }
                if tables.preferredEnglish[row.key] == nil, tables.derivedEnglish[keyword] == row.key {
                    tables.preferredEnglish[row.key] = keyword
                }
            }
            if let derived = row.derivedGerman {
                for candidate in [derived, transliterated(derived)] {
                    let keyword = normalizedKeyword(candidate)
                    if tables.explicitGerman[keyword] == nil, tables.explicitEnglish[keyword] == nil, tables.derivedGerman[keyword] == nil {
                        tables.derivedGerman[keyword] = row.key
                    }
                }
                let keyword = normalizedKeyword(derived)
                if tables.preferredGerman[row.key] == nil, tables.derivedGerman[keyword] == row.key {
                    tables.preferredGerman[row.key] = keyword
                }
            }
        }
        return tables
    }()

    // MARK: - Resolution

    /// Resolves a property keyword (the text before `:`), or returns `nil` for unknown keywords,
    /// which are searched as plain text.
    public static func resolve(_ keyword: String, language: Language = .current) -> Resolution? {
        let normalized = normalizedKeyword(keyword)
        guard !normalized.isEmpty else { return nil }
        let tables = self.tables

        if normalized.hasPrefix("system.") {
            if normalized == "system.search.store" { return .store }
            if let keys = tables.canonical[normalized] { return properties(keys) }
            let original = keyword.trimmingCharacters(in: .whitespaces)
            return .unavailable(String(original.dropFirst("System.".count)))
        }
        if normalized.hasPrefix("kmditem") || normalized.hasPrefix("_kmditem") {
            return .spotlightAttribute(keyword.trimmingCharacters(in: .whitespaces))
        }
        if let pseudo = pseudoResolution(normalized, language: language) { return pseudo }
        if let keys = tables.explicitEnglish[normalized] {
            if language == .german, let german = tables.explicitGerman[normalized] {
                return properties(keys + german.filter { !keys.contains($0) })
            }
            return properties(keys)
        }
        if language == .german, let keys = tables.explicitGerman[normalized] { return properties(keys) }
        if unavailableKeywords.contains(normalized) { return .unavailable(normalized) }
        if let key = tables.derivedEnglish[normalized] { return properties([key]) }
        if language == .german, let key = tables.derivedGerman[normalized] { return properties([key]) }
        return nil
    }

    static func pseudoResolution(_ normalized: String, language: Language) -> Resolution? {
        switch normalized {
        case "content", "contents": return .content
        case "inhalt" where language == .german: return .content
        case "store": return .store
        default: return nil
        }
    }

    /// Normalizes resolved keys: `tags` and `keywords` always mean their union (D-24, SRCH-057).
    static func properties(_ keys: [PropertyKey]) -> Resolution {
        var keys = keys
        if keys.contains(.tags) || keys.contains(.keywords) {
            for key in [PropertyKey.tags, .keywords] where !keys.contains(key) {
                keys.append(key)
            }
        }
        let type = valueType(of: keys[0]) ?? .string
        return .properties(keys, type)
    }

    /// The value type of a catalog property.
    public static func valueType(of key: PropertyKey) -> ValueType? {
        tables.valueTypes[key]
    }

    /// The canonical `System.*` name of a property, if Windows has one.
    public static func canonicalName(for key: PropertyKey) -> String? {
        tables.canonicalNames[key]
    }

    /// The property for a canonical name (`System.Author` → `authors`), used for `stackedby=`
    /// and `.search-ms` column lists.
    public static func propertyKey(forCanonicalName name: String) -> PropertyKey? {
        tables.canonical[normalizedKeyword(name)]?.first
    }

    /// The keyword the Refine menus insert for a property in a language (SRCH-075 … SRCH-078):
    /// the first explicit alias, otherwise the derived keyword; English is the fallback.
    public static func keyword(for key: PropertyKey, language: Language = .current) -> String? {
        switch language {
        case .german: tables.preferredGerman[key] ?? tables.preferredEnglish[key]
        case .english: tables.preferredEnglish[key]
        }
    }

    // MARK: - Explicit aliases (the single source for PropertyCatalog)

    /// The keyword rows by property key.
    static let rowsByKey: [PropertyKey: PropertyRow] = Dictionary(propertyRows.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })

    /// Whether the table has a keyword row for `key` (every `PropertyCatalog` key has one).
    public static func hasPropertyRow(for key: PropertyKey) -> Bool { rowsByKey[key] != nil }

    /// The explicit aliases of a property as listed in Appendix C: the English aliases, plus the
    /// German aliases for `.german` (English first, no duplicates). `PropertyDescriptor` reads its
    /// `aqsAliases` and `localizedAQSAliases` from here.
    public static func explicitAliases(for key: PropertyKey, language: Language) -> [String] {
        guard let row = rowsByKey[key] else { return [] }
        var result = row.english
        if language == .german {
            for alias in row.german where !result.contains(alias) { result.append(alias) }
        }
        return result
    }

    /// Every explicit keyword (normalized) and the properties it addresses: English always, plus
    /// German with its ASCII transliterations for `.german`. Pseudo-properties (`content:`,
    /// `store:`) and derived keywords are not included.
    public static func explicitKeywordIndex(language: Language) -> [String: [PropertyKey]] {
        var index = tables.explicitEnglish
        guard language == .german else { return index }
        for (keyword, keys) in tables.explicitGerman {
            var merged = index[keyword] ?? []
            for key in keys where !merged.contains(key) { merged.append(key) }
            index[keyword] = merged
        }
        return index
    }

    /// Every property keyword accepted in a language (for AutoSuggest and colouring), sorted.
    public static func allKeywords(language: Language = .current) -> [String] {
        var keywords = Set(tables.explicitEnglish.keys).union(tables.derivedEnglish.keys).union(["content", "contents", "store"])
        keywords.formUnion(unavailableKeywords)
        if language == .german {
            keywords.formUnion(tables.explicitGerman.keys)
            keywords.formUnion(tables.derivedGerman.keys)
            keywords.insert("inhalt")
        }
        return keywords.sorted()
    }

    // MARK: - Boolean operators

    /// A Boolean operator word.
    public enum BooleanOperator: String, Hashable, Sendable {
        /// `AND` (`UND`).
        case and
        /// `OR` (`ODER`).
        case or
        /// `NOT` (`NICHT`).
        case not
    }

    /// `AND`, `OR`, `NOT` (upper case only) and, with German UI, `UND`, `ODER`, `NICHT`
    /// (SRCH-040, SRCH-047). Lower-case words are search text.
    public static func booleanOperator(_ word: some StringProtocol, language: Language = .current) -> BooleanOperator? {
        switch word {
        case "AND": return .and
        case "OR": return .or
        case "NOT": return .not
        case "UND" where language == .german: return .and
        case "ODER" where language == .german: return .or
        case "NICHT" where language == .german: return .not
        default: return nil
        }
    }

    // MARK: - Normalization

    /// Lower case, NFC, surrounding whitespace removed.
    static func normalizedKeyword(_ keyword: String) -> String {
        keyword.trimmingCharacters(in: .whitespaces).precomposedStringWithCanonicalMapping.lowercased()
    }

    /// The ASCII transliteration of German letters (ä → ae, ö → oe, ü → ue, ß → ss).
    static func transliterated(_ text: String) -> String {
        var result = ""
        for character in text {
            switch character {
            case "ä": result += "ae"
            case "ö": result += "oe"
            case "ü": result += "ue"
            case "Ä": result += "Ae"
            case "Ö": result += "Oe"
            case "Ü": result += "Ue"
            case "ß": result += "ss"
            default: result.append(character)
            }
        }
        return result
    }

    /// A value word for table lookups: lower case, NFC, spaces and hyphens removed.
    static func normalizedValue(_ value: String) -> String {
        let lower = value.precomposedStringWithCanonicalMapping.lowercased()
        return String(lower.filter { $0 != " " && $0 != "-" && $0 != "_" })
    }
}
