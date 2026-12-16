import Foundation

/// Localization quality checks shared by every package's `LocalizationTests` (MAC-G088,
/// OPS-G036…OPS-G041, A11Y-G019, plan §8).
///
/// The audit works on String Catalogs (`.xcstrings` JSON) and on compiled bundles:
/// - **completeness** — every key has every required language, marked `translated`, non-empty;
///   plural keys have `one` and `other`;
/// - **placeholder parity** between languages (`%@`, `%lld`, positional forms);
/// - **style** (OPS-G037) — no „Sie“ forms, no "...", no ASCII quotes around placeholders,
///   German quotes „…“ (never `"` or `”`), German "…" preceded by a no-break space, English
///   contractions with ’, positional placeholders when a string has several, plural variations
///   for counts;
/// - **glossary** conformance (OPS-G036, OPS-G039, PANE-168) — no forbidden variants;
/// - **spoken strings** (A11Y-G019) — no "…", "›" or emoji in accessibility keys: the keys
///   under `accessibility.`/`a11y.` and every key with a spoken segment (``isSpokenKey(_:)``);
/// - **usage** — no key used in source but missing from the catalog, no unused key;
/// - **bundles** — the compiled `en.lproj`/`de.lproj` tables have the same keys and placeholders.
///
/// This is a test utility: the catalog and bundle loaders read files.
public enum LocalizationAudit {
    /// The rule a finding violates.
    public enum Rule: String, Sendable, Hashable, CaseIterable {
        /// The catalog JSON cannot be parsed.
        case invalidCatalog
        /// A required language has no value.
        case missingLanguage
        /// A value is not marked `translated`.
        case notTranslated
        /// A value is empty.
        case emptyValue
        /// A plural variation lacks `one` or `other`.
        case missingPluralForm
        /// The languages use different placeholders.
        case placeholderMismatch
        /// German uses the formal „Sie“ instead of the informal „du“.
        case informalAddress
        /// "..." instead of "…".
        case asciiEllipsis
        /// ASCII quotes around a placeholder instead of typographic quotes.
        case asciiQuotesAroundPlaceholder
        /// German "…" without a preceding no-break space.
        case germanEllipsisSpacing
        /// German text with ASCII `"` or English closing quotes `”` instead of „…“ (OPS-G037 rule 2).
        case germanQuotes
        /// English "…" preceded by a space.
        case englishEllipsisSpacing
        /// `'` instead of `’` in an English contraction.
        case asciiApostrophe
        /// Several placeholders without positions (`%1$@`).
        case positionalPlaceholders
        /// An integer placeholder without a plural variation.
        case countWithoutPlural
        /// A spelling the glossary forbids.
        case forbiddenTerm
        /// A spoken string contains "…", "›" or emoji.
        case unspeakableCharacters
        /// The key does not start with a prefix the package owns.
        case keyPrefix
        /// A menu or button title is not in title case.
        case titleCase
        /// A key used in source is missing from the catalog.
        case missingKey
        /// A catalog key is not used in source.
        case unusedKey
        /// The compiled language tables have different keys.
        case bundleKeyMismatch
        /// The compiled language tables have different placeholders.
        case bundlePlaceholderMismatch
        /// A term quoting Windows verbatim is not verified yet (OPS-G041).
        case unverifiedWindowsVerbatim
        /// A quoted message has no verification status in the glossary (OPS-G038).
        case missingVerificationStatus
        /// The glossary records a verification status for a key no catalog has (OPS-G038).
        case staleVerificationStatus
    }

    /// One problem.
    public struct Finding: Sendable, Hashable, CustomStringConvertible {
        /// The rule that failed.
        public let rule: Rule
        /// The affected String Catalog key.
        public let key: String
        /// The affected language, `nil` for problems of the key itself.
        public let language: String?
        /// The English explanation of the problem.
        public let message: String

        /// A finding.
        public init(rule: Rule, key: String, language: String? = nil, message: String) {
            self.rule = rule
            self.key = key
            self.language = language
            self.message = message
        }

        public var description: String {
            "[\(rule.rawValue)] \(key)\(language.map { " (\($0))" } ?? ""): \(message)"
        }
    }

    /// What to check.
    public struct Options: Sendable {
        /// The required languages; the first is the development language.
        public var languages: [String]
        /// When set, every key must start with one of these prefixes (package ownership).
        public var allowedKeyPrefixes: [String]?
        /// Key prefixes of spoken strings (A11Y-G019).
        public var spokenKeyPrefixes: [String]
        /// Whether keys outside ``spokenKeyPrefixes`` whose segments mark them as spoken
        /// (`grid.accessibility.value`, `state.loading.announcement`, ``isSpokenKey(_:)``) are
        /// checked as spoken strings too (A11Y-G019).
        public var detectsSpokenKeySegments: Bool
        /// Keys with integer placeholders that are not counts (error codes, positions).
        public var nonCountKeys: Set<String>
        /// Regular expressions of keys whose English values must be in title case (menu items, buttons).
        public var titleCaseKeyPatterns: [String]
        /// The terminology glossary (`nil` skips the glossary check).
        public var glossary: Glossary?
        /// Keys exempt from the informal-address check (quoted third-party text).
        public var informalAddressAllowlist: Set<String>
        /// Whether the style rules run (OPS-G037).
        public var checksStyle: Bool

        /// Options; the defaults check English and German with the built-in glossary and every style rule.
        public init(
            languages: [String] = ["en", "de"],
            allowedKeyPrefixes: [String]? = nil,
            spokenKeyPrefixes: [String] = ["accessibility.", "a11y."],
            detectsSpokenKeySegments: Bool = true,
            nonCountKeys: Set<String> = [],
            titleCaseKeyPatterns: [String] = [],
            glossary: Glossary? = .builtIn,
            informalAddressAllowlist: Set<String> = [],
            checksStyle: Bool = true
        ) {
            self.languages = languages
            self.allowedKeyPrefixes = allowedKeyPrefixes
            self.spokenKeyPrefixes = spokenKeyPrefixes
            self.detectsSpokenKeySegments = detectsSpokenKeySegments
            self.nonCountKeys = nonCountKeys
            self.titleCaseKeyPatterns = titleCaseKeyPatterns
            self.glossary = glossary
            self.informalAddressAllowlist = informalAddressAllowlist
            self.checksStyle = checksStyle
        }
    }

    // MARK: - Catalog model

    /// A parsed String Catalog.
    public struct Catalog: Sendable {
        /// One localized value of an entry: its variation path ("value", "plural.one/",
        /// "substitution.count/plural.other/"), text and state.
        public struct Value: Sendable, Hashable {
            /// The variation path.
            public let path: String
            /// The localized text.
            public let text: String
            /// The localization state (`translated`, `new`, `needs_review` …).
            public let state: String
        }

        /// One key with its values per language.
        public struct Entry: Sendable {
            /// The key.
            public let key: String
            /// `false` for keys marked "Don't translate".
            public let shouldTranslate: Bool
            /// The values by language.
            public let values: [String: [Value]]
        }

        /// The catalog name used in findings.
        public let name: String
        /// Every key of the catalog.
        public let entries: [Entry]

        /// Parses the JSON of an `.xcstrings` file.
        public init(data: Data, name: String = "catalog") throws(ExplorerError) {
            let object: Any
            do {
                object = try JSONSerialization.jsonObject(with: data)
            } catch {
                throw ExplorerError(error)
            }
            guard let json = object as? [String: Any], let strings = json["strings"] as? [String: Any] else {
                throw ExplorerError(.corrupt, itemName: name)
            }
            self.name = name
            entries = strings.keys.sorted().map { key in
                let entry = strings[key] as? [String: Any] ?? [:]
                let localizations = entry["localizations"] as? [String: Any] ?? [:]
                var values: [String: [Value]] = [:]
                for (language, localization) in localizations {
                    values[language] = Self.values(of: localization as? [String: Any] ?? [:], path: "")
                }
                return Entry(key: key, shouldTranslate: (entry["shouldTranslate"] as? Bool) ?? true, values: values)
            }
        }

        /// Reads and parses an `.xcstrings` file.
        public init(contentsOf url: URL) throws(ExplorerError) {
            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch {
                throw ExplorerError(error, url: url)
            }
            try self.init(data: data, name: url.deletingPathExtension().lastPathComponent)
        }

        /// Every key.
        public var keys: [String] { entries.map(\.key) }

        private static func values(of localization: [String: Any], path: String) -> [Value] {
            var result: [Value] = []
            if let unit = localization["stringUnit"] as? [String: Any] {
                result.append(Value(path: path.isEmpty ? "value" : path, text: unit["value"] as? String ?? "", state: unit["state"] as? String ?? ""))
            }
            if let variations = localization["variations"] as? [String: Any] {
                for (kind, cases) in variations {
                    guard let cases = cases as? [String: Any] else { continue }
                    for (name, entry) in cases {
                        result += values(of: entry as? [String: Any] ?? [:], path: "\(path)\(kind).\(name)/")
                    }
                }
            }
            if let substitutions = localization["substitutions"] as? [String: Any] {
                for (name, entry) in substitutions {
                    result += values(of: entry as? [String: Any] ?? [:], path: "\(path)substitution.\(name)/")
                }
            }
            return result.sorted { $0.path < $1.path }
        }
    }

    // MARK: - Catalog audit

    /// Audits a catalog (completeness, placeholders, style, glossary, spoken strings, prefixes).
    public static func audit(_ catalog: Catalog, options: Options = Options()) -> [Finding] {
        var findings: [Finding] = []
        for entry in catalog.entries where entry.shouldTranslate {
            if let prefixes = options.allowedKeyPrefixes, !prefixes.contains(where: { entry.key.hasPrefix($0) }) {
                findings.append(Finding(rule: .keyPrefix, key: entry.key, message: "key does not start with an owned prefix"))
            }
            findings += completeness(of: entry, languages: options.languages)
            findings += placeholderParity(of: entry, languages: options.languages)
            if options.checksStyle { findings += style(of: entry, options: options) }
            if let glossary = options.glossary {
                for (language, values) in entry.values {
                    for value in values { findings += glossary.check(value.text, language: language, key: entry.key) }
                }
            }
            if options.spokenKeyPrefixes.contains(where: { entry.key.hasPrefix($0) })
                || (options.detectsSpokenKeySegments && isSpokenKey(entry.key)) {
                for (language, values) in entry.values {
                    for value in values where !isSpeakable(value.text) {
                        findings.append(Finding(rule: .unspeakableCharacters, key: entry.key, language: language,
                                                message: "spoken string contains “…”, “›” or an emoji: \(value.text)"))
                    }
                }
            }
        }
        return findings
    }

    private static func completeness(of entry: Catalog.Entry, languages: [String]) -> [Finding] {
        var findings: [Finding] = []
        for language in languages {
            guard let values = entry.values[language] else {
                findings.append(Finding(rule: .missingLanguage, key: entry.key, language: language, message: "no \(language) value"))
                continue
            }
            if values.isEmpty {
                findings.append(Finding(rule: .emptyValue, key: entry.key, language: language, message: "empty localization"))
            }
            for value in values {
                if value.state != "translated" {
                    findings.append(Finding(rule: .notTranslated, key: entry.key, language: language, message: "\(value.path) state is “\(value.state)”"))
                }
                if value.text.trimmingCharacters(in: .whitespaces).isEmpty {
                    findings.append(Finding(rule: .emptyValue, key: entry.key, language: language, message: "\(value.path) is empty"))
                }
            }
            let pluralGroups = Set(values.compactMap { value -> String? in
                guard let range = value.path.range(of: "plural.") else { return nil }
                return String(value.path[..<range.lowerBound])
            })
            for group in pluralGroups {
                for form in ["one", "other"] where !values.contains(where: { $0.path == "\(group)plural.\(form)/" }) {
                    findings.append(Finding(rule: .missingPluralForm, key: entry.key, language: language, message: "plural form “\(form)” is missing"))
                }
            }
        }
        return findings
    }

    private static func placeholderParity(of entry: Catalog.Entry, languages: [String]) -> [Finding] {
        guard let reference = languages.first, let referenceValues = entry.values[reference] else { return [] }
        let referenceMap = comparablePlaceholders(referenceValues)
        var findings: [Finding] = []
        for language in languages.dropFirst() {
            guard let values = entry.values[language] else { continue }
            let map = comparablePlaceholders(values)
            for (path, expected) in referenceMap where map[path] != nil && map[path] != expected {
                findings.append(Finding(rule: .placeholderMismatch, key: entry.key, language: language,
                                        message: "\(path) placeholders \(map[path] ?? []) differ from \(reference) \(expected)"))
            }
        }
        return findings
    }

    /// Placeholders of the base value and of every "other" plural form, by path.
    private static func comparablePlaceholders(_ values: [Catalog.Value]) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for value in values where value.path == "value" || value.path.hasSuffix(".other/") {
            result[value.path] = placeholders(in: value.text)
        }
        return result
    }

    private static func style(of entry: Catalog.Entry, options: Options) -> [Finding] {
        var findings: [Finding] = []
        let hasPlural = entry.values.values.contains { $0.contains { $0.path.contains("plural.") } }
        for (language, values) in entry.values {
            for value in values {
                let text = value.text
                if text.contains("...") {
                    findings.append(Finding(rule: .asciiEllipsis, key: entry.key, language: language, message: "uses “...” instead of “…”"))
                }
                if matches(#"["']%(\d+\$)?[-+ #0]*\d*(\.\d+)?(ll|l|h|hh|z|t|j|q)?[@dDiuUxXoOfFeEgGcCsSpaA]["']"#, text) {
                    findings.append(Finding(rule: .asciiQuotesAroundPlaceholder, key: entry.key, language: language,
                                            message: "ASCII quotes around a placeholder"))
                }
                let tokens = placeholderTokens(in: text).filter { !$0.hasPrefix("%#") }
                if tokens.count > 1, tokens.contains(where: { !$0.contains("$") }) {
                    findings.append(Finding(rule: .positionalPlaceholders, key: entry.key, language: language,
                                            message: "several placeholders without positions"))
                }
                if language == "de" {
                    if !options.informalAddressAllowlist.contains(entry.key), usesFormalAddress(text) {
                        findings.append(Finding(rule: .informalAddress, key: entry.key, language: language, message: "uses the formal „Sie“: \(text)"))
                    }
                    if !germanEllipsisIsSpaced(text) {
                        findings.append(Finding(rule: .germanEllipsisSpacing, key: entry.key, language: language,
                                                message: "German “…” needs a preceding no-break space"))
                    }
                    if !usesGermanQuotes(text) {
                        findings.append(Finding(rule: .germanQuotes, key: entry.key, language: language,
                                                message: "German quotes are „…“, never \" or ”: \(text)"))
                    }
                }
                if language == "en" {
                    if text.contains(" …") || text.contains("\u{00A0}…") {
                        findings.append(Finding(rule: .englishEllipsisSpacing, key: entry.key, language: language,
                                                message: "English has no space before “…”"))
                    }
                    if matches(#"[A-Za-z]'[A-Za-z]"#, text) {
                        findings.append(Finding(rule: .asciiApostrophe, key: entry.key, language: language,
                                                message: "use ’ instead of ' in contractions"))
                    }
                    if options.titleCaseKeyPatterns.contains(where: { matches($0, entry.key) }), !isTitleCase(text) {
                        findings.append(Finding(rule: .titleCase, key: entry.key, language: language, message: "menu and button titles use title case"))
                    }
                }
            }
        }
        let keyHasInteger = placeholderTokens(in: entry.key).contains { $0.hasSuffix("d") || $0.hasSuffix("i") || $0.hasSuffix("u") }
        if keyHasInteger, !hasPlural, !options.nonCountKeys.contains(entry.key) {
            findings.append(Finding(rule: .countWithoutPlural, key: entry.key, message: "count strings need plural variations"))
        }
        return findings
    }

    // MARK: - Usage

    /// Keys used in Swift sources through `loc("…")` and `locKey("…")` (comment lines skipped),
    /// normalized like the catalog keys (interpolations become `%`).
    public static func sourceKeys(inSwiftFilesAt directory: URL) throws(ExplorerError) -> Set<String> {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else {
            throw ExplorerError(.notFound, url: directory)
        }
        var keys = Set<String>()
        for case let file as URL in enumerator where file.pathExtension == "swift" {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            keys.formUnion(sourceKeys(inSwiftSource: text))
        }
        return keys
    }

    /// Keys used in one Swift source text.
    public static func sourceKeys(inSwiftSource source: String) -> Set<String> {
        let text = source.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        guard let regex = try? NSRegularExpression(pattern: #"\b(?:loc|locKey)\(\s*"((?:[^"\\]|\\.)*)""#) else { return [] }
        var keys = Set<String>()
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range(at: 1), in: text) else { continue }
            keys.insert(normalizedSourceKey(String(text[range])))
        }
        return keys
    }

    /// Missing keys (used but not in the catalog) and unused keys (in the catalog but not used).
    public static func auditUsage(of catalog: Catalog, sourceKeys: Set<String>) -> [Finding] {
        let catalogKeys = Dictionary(grouping: catalog.keys, by: normalizedCatalogKey)
        var findings: [Finding] = []
        for key in sourceKeys.sorted() where catalogKeys[key] == nil {
            findings.append(Finding(rule: .missingKey, key: key, message: "used in source but missing from \(catalog.name)"))
        }
        for key in catalog.keys where !sourceKeys.contains(normalizedCatalogKey(key)) {
            findings.append(Finding(rule: .unusedKey, key: key, message: "not used in source"))
        }
        return findings
    }

    /// A catalog key with every placeholder replaced by `%`.
    public static func normalizedCatalogKey(_ key: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: placeholderPattern) else { return key }
        return regex.stringByReplacingMatches(in: key, range: NSRange(key.startIndex..., in: key), withTemplate: "%")
    }

    /// A source literal with every `\( … )` interpolation replaced by `%`.
    public static func normalizedSourceKey(_ literal: String) -> String {
        var result = ""
        var index = literal.startIndex
        while index < literal.endIndex {
            let character = literal[index]
            let next = literal.index(after: index)
            if character == "\\", next < literal.endIndex, literal[next] == "(" {
                var depth = 0
                var cursor = next
                while cursor < literal.endIndex {
                    if literal[cursor] == "(" { depth += 1 }
                    if literal[cursor] == ")" {
                        depth -= 1
                        if depth == 0 { break }
                    }
                    cursor = literal.index(after: cursor)
                }
                result.append("%")
                index = cursor < literal.endIndex ? literal.index(after: cursor) : cursor
            } else {
                result.append(character)
                index = next
            }
        }
        return result
    }

    // MARK: - Compiled bundles

    /// Verifies that the compiled tables of every language in `bundle` have the same keys and
    /// the same placeholders (`<language>.lproj/<table>.strings` and `.stringsdict`).
    public static func auditBundle(_ bundle: Bundle, table: String, languages: [String] = ["en", "de"]) -> [Finding] {
        var tables: [String: [String: [String]]] = [:]
        var findings: [Finding] = []
        for language in languages {
            guard let path = bundle.path(forResource: language, ofType: "lproj"), let languageBundle = Bundle(path: path) else {
                findings.append(Finding(rule: .missingLanguage, key: table, language: language, message: "no \(language).lproj in \(bundle.bundlePath)"))
                continue
            }
            tables[language] = compiledPlaceholders(in: languageBundle, table: table)
        }
        guard let reference = languages.first, let referenceTable = tables[reference] else { return findings }
        for language in languages.dropFirst() {
            guard let other = tables[language] else { continue }
            for key in Set(referenceTable.keys).symmetricDifference(other.keys).sorted() {
                findings.append(Finding(rule: .bundleKeyMismatch, key: key, language: language,
                                        message: referenceTable[key] == nil ? "only in \(language)" : "missing in \(language)"))
            }
            for (key, placeholders) in referenceTable {
                if let otherPlaceholders = other[key], otherPlaceholders != placeholders {
                    findings.append(Finding(rule: .bundlePlaceholderMismatch, key: key, language: language,
                                            message: "\(otherPlaceholders) differ from \(reference) \(placeholders)"))
                }
            }
        }
        return findings
    }

    private static func compiledPlaceholders(in bundle: Bundle, table: String) -> [String: [String]] {
        var result: [String: [String]] = [:]
        if let url = bundle.url(forResource: table, withExtension: "strings"),
           let data = try? Data(contentsOf: url),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] {
            for (key, value) in plist { result[key] = placeholders(in: value) }
        }
        if let url = bundle.url(forResource: table, withExtension: "stringsdict"),
           let data = try? Data(contentsOf: url),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            for (key, value) in plist {
                guard let entry = value as? [String: Any] else { continue }
                var tokens = placeholders(in: entry["NSStringLocalizedFormatKey"] as? String ?? "")
                for (name, rule) in entry where name != "NSStringLocalizedFormatKey" {
                    if let other = (rule as? [String: Any])?["other"] as? String { tokens += placeholders(in: other).map { "\(name):\($0)" } }
                }
                result[key] = tokens.sorted()
            }
        }
        return result
    }

    // MARK: - Text rules

    /// The placeholder regular expression of `make l10n-check`.
    public static let placeholderPattern = #"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:ll|l|h|hh|z|t|j|L|q)?[@dDiuUxXoOfFeEgGcCsSpaA%]"#

    /// The placeholders of a text, positions removed and sorted (`%%` excluded).
    public static func placeholders(in text: String) -> [String] {
        placeholderTokens(in: text).map { $0.replacingOccurrences(of: #"\d+\$"#, with: "", options: .regularExpression) }.sorted()
    }

    /// The raw placeholder tokens of a text in order (`%%` excluded).
    static func placeholderTokens(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: placeholderPattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            let token = String(text[range])
            return token == "%%" ? nil : token
        }
    }

    /// Whether German text addresses the user formally („Sie können“, „Möchten Sie“, „Ihr“,
    /// „Ihnen“) instead of the du form (OPS-G037 rule 1).
    public static func usesFormalAddress(_ text: String) -> Bool {
        let patterns = [
            #"\bSie (können|müssen|haben|möchten|sollten|werden|wollen|dürfen)\b"#,
            #"\b(Möchten|Können|Wollen|Müssen|Sollten|Dürfen|Haben) Sie\b"#,
            #"\bIhr(e|en|em|er|es)?\b"#,
            #"\bIhnen\b"#,
            #"\b(für|an|von|bei|mit) Sie\b"#,
        ]
        return patterns.contains { matches($0, text) }
    }

    /// Whether every "…" in German text is preceded by a no-break space (or starts the text,
    /// follows an opening bracket or quote).
    public static func germanEllipsisIsSpaced(_ text: String) -> Bool {
        var previous: Character?
        for character in text {
            if character == "…", let previous, previous != "\u{00A0}", previous != "(", previous != "„", previous != "‚", previous != "[" {
                return false
            }
            previous = character
        }
        return true
    }

    /// Whether German text quotes with „…“ only: no ASCII `"` and no English closing `”`
    /// (OPS-G037 rule 2, SRCH-110).
    public static func usesGermanQuotes(_ text: String) -> Bool {
        !text.contains("\"") && !text.contains("\u{201D}")
    }

    /// Whether a key names a spoken string (A11Y-G019) by one of its dot-separated segments:
    /// `accessibility`, `a11y`, `announcement`, `announce`, `rotor` or `spoken` itself, a segment
    /// that starts with `a11y`, `accessibilityLabel`/`Value`/`Help`/`Title`, `axLabel`, or ends
    /// with `Spoken` (`grid.accessibility.value`, `state.loading.announcement`,
    /// `properties.security.lockSpoken`). In the Settings keys (`setting.…`, `settings.…`)
    /// `accessibility` names the Accessibility tab or section, whose labels are shown, not spoken.
    public static func isSpokenKey(_ key: String) -> Bool {
        let segments = key.split(separator: " ").first.map { $0.split(separator: ".").map(String.init) } ?? []
        let isSettingsKey = segments.first == "setting" || segments.first == "settings"
        let exact: Set<String> = ["a11y", "announcement", "announce", "rotor", "spoken"]
        let attributeNames: Set<String> = ["accessibilityLabel", "accessibilityValue", "accessibilityHelp", "accessibilityTitle", "axLabel"]
        for segment in segments {
            if segment == "accessibility" {
                if isSettingsKey { continue }
                return true
            }
            if exact.contains(segment) || attributeNames.contains(segment) { return true }
            if segment.hasPrefix("a11y") || segment.hasSuffix("Spoken") { return true }
        }
        return false
    }

    /// Whether a key belongs to the search UI (SRCH-110): a segment `search`, `saveSearch`,
    /// `searches`, `aqs` or `searchResults`, or a key of the tag views: `tag.` (placeholder,
    /// tooltips, banners, colours), `state.tag.` (empty states), `location.tag.`, and the
    /// add/remove texts of tag edits (`…addTag`, `…removeTag`).
    public static func isSearchKey(_ key: String) -> Bool {
        let segments = key.split(separator: " ").first.map { $0.split(separator: ".").map(String.init) } ?? []
        let names: Set<String> = ["search", "saveSearch", "searches", "aqs", "searchResults", "searching"]
        if segments.contains(where: { names.contains($0) || $0.hasPrefix("search") }) { return true }
        if segments.contains(where: { $0 == "addTag" || $0 == "removeTag" }) { return true }
        return ["tag.", "state.tag.", "location.tag."].contains { key.hasPrefix($0) }
    }

    /// The German style findings of the search UI (SRCH-110) in a catalog: every German value of
    /// a search key (``isSearchKey(_:)``) uses „Objekte“ (never „Elemente“), the informal „du“,
    /// German quotes „…“ and a no-break space before „…“.
    public static func auditGermanSearchStyle(_ catalog: Catalog, glossary: Glossary = .builtIn) -> [Finding] {
        var findings: [Finding] = []
        let itemOnly = Glossary(concepts: glossary.concepts.filter { $0.id == "item" })
        for entry in catalog.entries where entry.shouldTranslate && isSearchKey(entry.key) {
            for value in entry.values["de"] ?? [] {
                let text = value.text
                findings += itemOnly.check(text, language: "de", key: entry.key)
                if usesFormalAddress(text) {
                    findings.append(Finding(rule: .informalAddress, key: entry.key, language: "de", message: "uses the formal „Sie“: \(text)"))
                }
                if !usesGermanQuotes(text) {
                    findings.append(Finding(rule: .germanQuotes, key: entry.key, language: "de", message: "German quotes are „…“: \(text)"))
                }
                if !germanEllipsisIsSpaced(text) {
                    findings.append(Finding(rule: .germanEllipsisSpacing, key: entry.key, language: "de",
                                            message: "German “…” needs a preceding no-break space: \(text)"))
                }
            }
        }
        return findings
    }

    /// Whether a spoken string avoids "…", "›" and emoji (A11Y-G019).
    public static func isSpeakable(_ text: String) -> Bool {
        if text.contains("…") || text.contains("›") { return false }
        return !text.unicodeScalars.contains { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2100) }
    }

    /// A heuristic English title-case check: words of four or more letters start with a capital.
    public static func isTitleCase(_ text: String) -> Bool {
        let minor: Set<String> = ["with", "from", "into", "onto", "over", "than", "that", "this", "upon"]
        let words = text.split { !$0.isLetter && $0 != "’" && $0 != "'" }
        for word in words where word.count >= 4 && !minor.contains(word.lowercased()) {
            if let first = word.first, first.isLowercase { return false }
        }
        return true
    }

    static func matches(_ pattern: String, _ text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
