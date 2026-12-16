// Localization quality gate for MacExplorer (OPS-G040, OPS-G041).
//
//   swift scripts/l10n-check.swift [--release] [repository root]
//
// Checks every String Catalog (*.xcstrings) under Packages/*/Sources and the app's
// Localizable, InfoPlist, ServicesMenu and AppShortcuts catalogs in App/Resources (MAC-G088):
//   1. Completeness: every key has an English and a German localization, and every value
//      (variations, substitutions and the phrase sets of AppShortcuts included) is non-empty and
//      in the state "translated".
//   2. Plurals: every plural variation has the forms "one" and "other", and a string that English
//      pluralizes is pluralized in German at the same variation path.
//   3. Placeholders, compared per variation path: English and German use the same placeholders
//      (%@, %lld, %1$@, substitutions %#@name@ …) in the base value, in every "other" form and
//      in every other variation; a plural form such as "one" may drop placeholders of its "other"
//      form ("One item" for "%lld items") but never add or change one; substitutions agree on
//      argNum and formatSpecifier, and every %#@name@ has its substitution.
//   4. Usage: every key used in Swift sources through `loc("…")` or `locKey("…")` exists in that
//      package's catalog, and no catalog key is unused. The app catalogs that are not keyed by
//      `loc` calls are compared with what they localize, in both directions (a missing and a
//      stale key fail):
//        InfoPlist     App/Info.plist: CFBundleName, CFBundleDisplayName, NSHumanReadableCopyright,
//                      every *UsageDescription key, every CFBundleTypeName of
//                      CFBundleDocumentTypes and every UTTypeDescription of the exported and
//                      imported type declarations (MAC-G080).
//        ServicesMenu  the `NSMenuItem ▸ default` titles of App/Info.plist's NSServices (MAC-G081).
//        AppShortcuts  the `phrases:` of the AppShortcut declarations in App/Sources, with
//                      `\(.applicationName)` written as `${applicationName}`; every key and
//                      every English and German phrase names the app, and each phrase uses the
//                      same ${…} parameters as its key (MAC-G082).
// --release also runs the release gate of OPS-G041: it fails while
// Packages/ExplorerCore/Sources/ExplorerCore/Resources/Localization/Glossary.json has a
// Windows-verbatim concept ("isWindowsVerbatim": true) whose status is not "verified".
// scripts/build.sh runs it for Release builds (make build, make dmg).
// Exits with status 1 when a check fails and 2 on a usage error.
import Foundation

let requiredLanguages = ["en", "de"]
let requiredPluralForms = ["one", "other"]
let glossaryPath = "Packages/ExplorerCore/Sources/ExplorerCore/Resources/Localization/Glossary.json"

// MARK: - Arguments

var releaseMode = false
var rootArgument: String?
for argument in CommandLine.arguments.dropFirst() {
    switch argument {
    case "--release":
        releaseMode = true
    case "-h", "--help":
        print("usage: swift scripts/l10n-check.swift [--release] [repository root]")
        exit(0)
    default:
        if argument.hasPrefix("-") || rootArgument != nil {
            FileHandle.standardError.write(Data("usage: swift scripts/l10n-check.swift [--release] [repository root]\n".utf8))
            exit(2)
        }
        rootArgument = argument
    }
}
let root = URL(fileURLWithPath: rootArgument ?? FileManager.default.currentDirectoryPath, isDirectory: true)
var failures: [String] = []

func makeRegex(_ pattern: String) -> NSRegularExpression {
    do {
        return try NSRegularExpression(pattern: pattern)
    } catch {
        FileHandle.standardError.write(Data("error: invalid regular expression \(pattern): \(error)\n".utf8))
        exit(2)
    }
}

// MARK: - Placeholders

/// A format placeholder of a value: `%@`, `%lld`, `%1$@`, `%.1f`, a substitution `%#@name@` or
/// the `%arg` of a substitution variation.
struct Placeholder: Hashable {
    /// The explicit position of `%2$@`; `nil` when the placeholder is not positional.
    var position: Int?
    /// The specification without the position (`@`, `lld`, `.1f`, `#@files@`, `arg`).
    var specification: String

    /// The placeholder as written, with its position (`%2$@`).
    var text: String { "%" + (position.map { "\($0)$" } ?? "") + specification }
}

let placeholderPattern = makeRegex(
    #"%(?:(\d+)\$)?(#@[A-Za-z0-9_]+@|arg\b|[-+ #0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(?:hh|h|ll|l|q|L|z|t|j)?[@dDiuUxXoOfFeEgGcCsSpaA%])"#
)

/// The placeholders of a value in order of appearance (`%%` is not a placeholder).
func placeholders(in text: String) -> [Placeholder] {
    let range = NSRange(text.startIndex..., in: text)
    return placeholderPattern.matches(in: text, range: range).compactMap { match in
        guard let specificationRange = Range(match.range(at: 2), in: text) else { return nil }
        let specification = String(text[specificationRange])
        if specification == "%" { return nil }
        let position = Range(match.range(at: 1), in: text).flatMap { Int(text[$0]) }
        return Placeholder(position: position, specification: specification)
    }
}

/// The placeholders as English and German must share them: positions are kept only when every
/// placeholder of both values is positional (a translation may reorder `%@ … %@` as
/// `%2$@ … %1$@`).
func comparable(_ english: [Placeholder], _ german: [Placeholder]) -> (english: [String], german: [String]) {
    let positional = (english + german).allSatisfy { $0.position != nil }
    func normalize(_ list: [Placeholder]) -> [String] {
        list.map { positional ? $0.text : "%" + $0.specification }.sorted()
    }
    return (normalize(english), normalize(german))
}

/// The arguments a value consumes: explicit positions as written, the others numbered in order
/// (printf semantics), so that a plural form dropping `%lld` before a `%@` is caught.
func consumedArguments(_ list: [Placeholder]) -> [String] {
    var next = 1
    var result: [String] = []
    for placeholder in list {
        if placeholder.specification == "arg" {
            result.append("arg")
        } else if let position = placeholder.position {
            result.append("\(position)$\(placeholder.specification)")
        } else {
            result.append("\(next)$\(placeholder.specification)")
            next += 1
        }
    }
    return result.sorted()
}

/// Whether every element of `part` occurs in `whole` at least as often (multiset inclusion).
func isSubMultiset(_ part: [String], of whole: [String]) -> Bool {
    var remaining = Dictionary(whole.map { ($0, 1) }, uniquingKeysWith: +)
    for element in part {
        guard let count = remaining[element], count > 0 else { return false }
        remaining[element] = count - 1
    }
    return true
}

// MARK: - Catalog entries

/// One value of a localization: its variation path ("value", "plural.one/",
/// "substitution.files/plural.other/" …), text and state.
struct Value {
    var path: String
    var text: String
    var state: String
}

/// One substitution of a localization.
struct Substitution {
    var argNum: Int?
    var formatSpecifier: String?
}

/// Collects every value of one localization entry (`stringUnit`, `variations`, `substitutions`).
func values(of localization: [String: Any], path: String = "") -> [Value] {
    var result: [Value] = []
    if let unit = localization["stringUnit"] as? [String: Any] {
        result.append(Value(path: path.isEmpty ? "value" : path, text: unit["value"] as? String ?? "", state: unit["state"] as? String ?? ""))
    }
    // The phrase set of an App Shortcut (AppShortcuts.xcstrings): one value per phrase.
    if let set = localization["stringSet"] as? [String: Any] {
        let state = set["state"] as? String ?? ""
        let phrases = set["values"] as? [String] ?? []
        if phrases.isEmpty {
            result.append(Value(path: "\(path)stringSet/", text: "", state: state))
        }
        for (index, phrase) in phrases.enumerated() {
            result.append(Value(path: "\(path)stringSet.\(index)/", text: phrase, state: state))
        }
    }
    if let variations = localization["variations"] as? [String: Any] {
        for (kind, cases) in variations.sorted(by: { $0.key < $1.key }) {
            guard let cases = cases as? [String: Any] else { continue }
            for (name, entry) in cases.sorted(by: { $0.key < $1.key }) {
                guard let entry = entry as? [String: Any] else { continue }
                result.append(contentsOf: values(of: entry, path: "\(path)\(kind).\(name)/"))
            }
        }
    }
    if let substitutions = localization["substitutions"] as? [String: Any] {
        for (name, entry) in substitutions.sorted(by: { $0.key < $1.key }) {
            guard let entry = entry as? [String: Any] else { continue }
            result.append(contentsOf: values(of: entry, path: "\(path)substitution.\(name)/"))
        }
    }
    return result
}

/// The substitutions of one localization by name.
func substitutions(of localization: [String: Any]) -> [String: Substitution] {
    guard let substitutions = localization["substitutions"] as? [String: Any] else { return [:] }
    var result: [String: Substitution] = [:]
    for (name, entry) in substitutions {
        guard let entry = entry as? [String: Any] else { continue }
        result[name] = Substitution(argNum: (entry["argNum"] as? NSNumber)?.intValue, formatSpecifier: entry["formatSpecifier"] as? String)
    }
    return result
}

let pluralSegment = makeRegex(#"plural\.([A-Za-z]+)/"#)

/// The plural case of the innermost plural segment of a path (`one` for "substitution.files/plural.one/").
func innermostPluralCase(of path: String) -> (prefix: String, form: String, suffix: String)? {
    let range = NSRange(path.startIndex..., in: path)
    guard let match = pluralSegment.matches(in: path, range: range).last,
          let whole = Range(match.range, in: path), let form = Range(match.range(at: 1), in: path) else { return nil }
    return (String(path[..<whole.lowerBound]), String(path[form]), String(path[whole.upperBound...]))
}

/// The path without its "plural.other/" segments: the principal form that English and German
/// share ("plural.other/" → "value", "substitution.files/plural.other/" → "substitution.files/").
/// `nil` for a path inside another plural form ("plural.one/"), which is compared with its own
/// "other" form instead.
func principalPath(of path: String) -> String? {
    var result = path
    while let plural = innermostPluralCase(of: result) {
        guard plural.form == "other" else { return nil }
        result = plural.prefix + plural.suffix
    }
    return result.isEmpty ? "value" : result
}

// MARK: - Catalog checks

/// What the keys of a catalog are compared with (check 4).
enum Usage {
    /// The `loc("…")`/`locKey("…")` calls of the Swift files below the directory.
    case locCalls(URL)
    /// Exactly the keys the catalog must hold; `source` says where they come from.
    case declared(Set<String>, source: String)
}

struct Catalog {
    let url: URL
    let table: String
    let keys: Set<String>
    /// `nil` when the keys cannot be compared (the source of the expected keys is unreadable,
    /// which is reported on its own).
    let usage: Usage?
}

func checkEntry(key: String, localizations: [String: Any], file: String) {
    var valuesByLanguage: [String: [Value]] = [:]
    var substitutionsByLanguage: [String: [String: Substitution]] = [:]
    for language in requiredLanguages {
        guard let localization = localizations[language] as? [String: Any] else {
            failures.append("\(file): '\(key)' has no \(language) value")
            continue
        }
        let entries = values(of: localization)
        if entries.isEmpty {
            failures.append("\(file): '\(key)' has an empty \(language) localization")
        }
        for item in entries {
            if item.state != "translated" {
                failures.append("\(file): '\(key)' [\(language) \(item.path)] state is '\(item.state)'")
            }
            if item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                failures.append("\(file): '\(key)' [\(language) \(item.path)] is empty")
            }
        }
        valuesByLanguage[language] = entries
        substitutionsByLanguage[language] = substitutions(of: localization)
        checkPluralForms(key: key, language: language, values: entries, file: file)
        checkSubstitutionReferences(key: key, language: language, values: entries, substitutions: substitutionsByLanguage[language] ?? [:], file: file)
    }
    guard let english = valuesByLanguage["en"], let german = valuesByLanguage["de"] else { return }
    checkGermanPluralization(key: key, english: english, german: german, file: file)
    checkPlaceholders(key: key, english: english, german: german, file: file)
    for (name, englishSubstitution) in (substitutionsByLanguage["en"] ?? [:]).sorted(by: { $0.key < $1.key }) {
        guard let germanSubstitution = substitutionsByLanguage["de"]?[name] else { continue }
        if englishSubstitution.argNum != germanSubstitution.argNum || englishSubstitution.formatSpecifier != germanSubstitution.formatSpecifier {
            failures.append("\(file): '\(key)' substitution '\(name)' differs (en argNum \(englishSubstitution.argNum.map(String.init) ?? "–") \(englishSubstitution.formatSpecifier ?? "–"), de argNum \(germanSubstitution.argNum.map(String.init) ?? "–") \(germanSubstitution.formatSpecifier ?? "–"))")
        }
    }
}

/// Every plural variation of a language has the forms "one" and "other".
func checkPluralForms(key: String, language: String, values: [Value], file: String) {
    var formsByGroup: [String: Set<String>] = [:]
    for item in values {
        guard let plural = innermostPluralCase(of: item.path) else { continue }
        formsByGroup["\(plural.prefix)plural", default: []].insert(plural.form)
    }
    for (group, forms) in formsByGroup.sorted(by: { $0.key < $1.key }) {
        for form in requiredPluralForms where !forms.contains(form) {
            failures.append("\(file): '\(key)' [\(language) \(group)] lacks the plural form '\(form)'")
        }
    }
}

/// A string English pluralizes is pluralized in German at the same variation path.
func checkGermanPluralization(key: String, english: [Value], german: [Value], file: String) {
    func groups(_ values: [Value]) -> Set<String> {
        Set(values.compactMap { innermostPluralCase(of: $0.path).map { "\($0.prefix)plural" } })
    }
    for group in groups(english).subtracting(groups(german)).sorted() {
        failures.append("\(file): '\(key)' [de \(group)] is not pluralized although English is (needs the forms \(requiredPluralForms.joined(separator: " and ")))")
    }
}

/// Every `%#@name@` of a language has its substitution.
func checkSubstitutionReferences(key: String, language: String, values: [Value], substitutions: [String: Substitution], file: String) {
    var referenced = Set<String>()
    for item in values {
        for placeholder in placeholders(in: item.text) where placeholder.specification.hasPrefix("#@") {
            referenced.insert(String(placeholder.specification.dropFirst(2).dropLast()))
        }
    }
    for name in referenced.subtracting(substitutions.keys).sorted() {
        failures.append("\(file): '\(key)' [\(language)] uses %#@\(name)@ without a substitution '\(name)'")
    }
}

/// Placeholder parity per variation path, and plural forms that only drop placeholders of their
/// "other" form.
func checkPlaceholders(key: String, english: [Value], german: [Value], file: String) {
    for (language, list) in [("en", english), ("de", german)] {
        let byPath = Dictionary(list.map { ($0.path, $0.text) }, uniquingKeysWith: { first, _ in first })
        for item in list {
            guard let plural = innermostPluralCase(of: item.path), plural.form != "other" else { continue }
            let otherPath = "\(plural.prefix)plural.other/\(plural.suffix)"
            guard let other = byPath[otherPath] else { continue }
            let form = consumedArguments(placeholders(in: item.text))
            let reference = consumedArguments(placeholders(in: other))
            if !isSubMultiset(form, of: reference) {
                failures.append("\(file): '\(key)' [\(language) \(item.path)] placeholders \(form) are not a subset of its 'other' form \(reference)")
            }
        }
    }
    var englishPrincipal: [String: String] = [:]
    for item in english { if let path = principalPath(of: item.path) { englishPrincipal[path] = item.text } }
    var germanPrincipal: [String: String] = [:]
    for item in german { if let path = principalPath(of: item.path) { germanPrincipal[path] = item.text } }
    for path in Set(englishPrincipal.keys).union(germanPrincipal.keys).sorted() {
        // A variation one language has and the other has not (for example a device variation)
        // is compared with the other language's base value; a substitution only one language
        // defines is already reported through its %#@name@ token.
        let fallback = path.hasPrefix("substitution.") ? nil : "value"
        guard let englishText = englishPrincipal[path] ?? fallback.flatMap({ englishPrincipal[$0] }),
              let germanText = germanPrincipal[path] ?? fallback.flatMap({ germanPrincipal[$0] }) else { continue }
        let (englishSet, germanSet) = comparable(placeholders(in: englishText), placeholders(in: germanText))
        if englishSet != germanSet {
            failures.append("\(file): '\(key)' placeholders differ at \(path) (en \(englishSet), de \(germanSet))")
        }
    }
}

let phraseParameter = makeRegex(#"\$\{([A-Za-z_][A-Za-z0-9_]*)\}"#)

/// The `${name}` parameters of an App Shortcut phrase, sorted.
func phraseParameters(in text: String) -> [String] {
    let range = NSRange(text.startIndex..., in: text)
    return phraseParameter.matches(in: text, range: range).compactMap { match in
        Range(match.range(at: 1), in: text).map { String(text[$0]) }
    }.sorted()
}

/// AppShortcuts (MAC-G082): every phrase is a phrase set, names the app and uses the parameters
/// of its key (a German phrase may reorder them, never drop or add one).
func checkPhrases(key: String, localizations: [String: Any], file: String) {
    let expected = phraseParameters(in: key)
    if !expected.contains("applicationName") {
        failures.append("\(file): '\(key)' does not contain ${applicationName} (every App Shortcut phrase names the app)")
    }
    for language in requiredLanguages {
        guard let localization = localizations[language] as? [String: Any] else { continue }
        guard localization["stringSet"] != nil else {
            failures.append("\(file): '\(key)' [\(language)] is not a phrase set (stringSet)")
            continue
        }
        for item in values(of: localization) where item.path.hasPrefix("stringSet") {
            let found = phraseParameters(in: item.text)
            if found != expected {
                failures.append("\(file): '\(key)' [\(language) \(item.path)] parameters \(found) differ from the key's \(expected)")
            }
        }
    }
}

func loadCatalog(_ url: URL, usage: Usage?, checksPhrases: Bool = false) -> Catalog? {
    guard let data = try? Data(contentsOf: url),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        failures.append("\(url.path): not valid JSON")
        return nil
    }
    let strings = json["strings"] as? [String: Any] ?? [:]
    for (key, rawEntry) in strings.sorted(by: { $0.key < $1.key }) {
        guard let entry = rawEntry as? [String: Any] else { continue }
        if (entry["shouldTranslate"] as? Bool) == false { continue }
        let localizations = entry["localizations"] as? [String: Any] ?? [:]
        checkEntry(key: key, localizations: localizations, file: url.lastPathComponent)
        if checksPhrases {
            checkPhrases(key: key, localizations: localizations, file: url.lastPathComponent)
        }
    }
    let table = url.deletingPathExtension().lastPathComponent
    return Catalog(url: url, table: table, keys: Set(strings.keys), usage: usage)
}

// MARK: - Source scan

/// Normalizes a catalog key so that it can be compared with a key written in source code: every
/// placeholder (and `%%`, a literal `%` in the source) becomes `%`.
func normalizedCatalogKey(_ key: String) -> String {
    let range = NSRange(key.startIndex..., in: key)
    return placeholderPattern.stringByReplacingMatches(in: key, range: range, withTemplate: "%")
}

/// Replaces every `\( … )` interpolation (with nested parentheses) by `%`.
func normalizedSourceKey(_ literal: String) -> String {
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
                if literal[cursor] == ")" { depth -= 1; if depth == 0 { break } }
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

let locCall = makeRegex(#"\b(?:loc|locKey)\(\s*"((?:[^"\\]|\\.)*)""#)

/// The Swift files below `directory` with their text, comment lines removed (documentation
/// examples are not usages).
func swiftSources(in directory: URL) -> [(file: URL, text: String)] {
    guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { return [] }
    var result: [(file: URL, text: String)] = []
    for case let file as URL in enumerator where file.pathExtension == "swift" {
        guard let rawText = try? String(contentsOf: file, encoding: .utf8) else { continue }
        let text = rawText.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        result.append((file, text))
    }
    return result
}

func sourceKeys(in directory: URL) -> [String: [String]] {
    var keys: [String: [String]] = [:]
    for (file, text) in swiftSources(in: directory) {
        let range = NSRange(text.startIndex..., in: text)
        for match in locCall.matches(in: text, range: range) {
            guard let r = Range(match.range(at: 1), in: text) else { continue }
            keys[normalizedSourceKey(String(text[r])), default: []].append(file.lastPathComponent)
        }
    }
    return keys
}

let phrasesArgument = makeRegex(#"\bphrases:\s*\[([^\]]*)\]"#)
let stringLiteral = makeRegex(#""((?:[^"\\]|\\.)*)""#)
/// `\(.applicationName)` and `\(\.$folder)` in a phrase literal.
let phraseInterpolation = makeRegex(#"\\\(\s*\\?\.\$?([A-Za-z_][A-Za-z0-9_]*)\s*\)"#)

/// The App Shortcut phrases of the `phrases: [...]` arguments in the Swift files below
/// `directory`, as AppShortcuts.xcstrings keys them (`\(.applicationName)` → `${applicationName}`).
func shortcutPhrases(in directory: URL) -> Set<String> {
    var phrases = Set<String>()
    for (_, text) in swiftSources(in: directory) {
        let range = NSRange(text.startIndex..., in: text)
        for argument in phrasesArgument.matches(in: text, range: range) {
            guard let list = Range(argument.range(at: 1), in: text) else { continue }
            let literals = String(text[list])
            let literalRange = NSRange(literals.startIndex..., in: literals)
            for literal in stringLiteral.matches(in: literals, range: literalRange) {
                guard let body = Range(literal.range(at: 1), in: literals) else { continue }
                let phrase = String(literals[body])
                let phraseRange = NSRange(phrase.startIndex..., in: phrase)
                phrases.insert(phraseInterpolation.stringByReplacingMatches(in: phrase, range: phraseRange, withTemplate: #"\${$1}"#))
            }
        }
    }
    return phrases
}

// MARK: - Info.plist

let infoPlistPath = "App/Info.plist"

/// App/Info.plist, or `nil` (reported) when it cannot be read.
func loadInfoPlist() -> [String: Any]? {
    let url = root.appendingPathComponent(infoPlistPath)
    guard let data = try? Data(contentsOf: url),
          let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
        failures.append("\(infoPlistPath): missing or not a property list, so the InfoPlist and ServicesMenu catalogs cannot be compared with it")
        return nil
    }
    return plist
}

/// The Info.plist strings InfoPlist.xcstrings localizes (MAC-G080): bundle names, copyright,
/// usage descriptions (keyed by the Info.plist key) and document type names and type
/// descriptions (keyed by their English value).
func infoPlistLocalizedKeys(_ plist: [String: Any]) -> Set<String> {
    var keys = Set<String>()
    for key in plist.keys where key.hasSuffix("UsageDescription") || ["CFBundleName", "CFBundleDisplayName", "NSHumanReadableCopyright"].contains(key) {
        keys.insert(key)
    }
    for type in plist["CFBundleDocumentTypes"] as? [[String: Any]] ?? [] {
        if let name = type["CFBundleTypeName"] as? String { keys.insert(name) }
    }
    for declarations in ["UTExportedTypeDeclarations", "UTImportedTypeDeclarations"] {
        for type in plist[declarations] as? [[String: Any]] ?? [] {
            if let description = type["UTTypeDescription"] as? String { keys.insert(description) }
        }
    }
    return keys
}

/// The Services menu titles ServicesMenu.xcstrings localizes (MAC-G081): `NSMenuItem ▸ default`.
func serviceMenuTitles(_ plist: [String: Any]) -> Set<String> {
    Set((plist["NSServices"] as? [[String: Any]] ?? []).compactMap { ($0["NSMenuItem"] as? [String: Any])?["default"] as? String })
}

// MARK: - Release gate (OPS-G041)

/// Fails while a Windows-verbatim concept of the glossary is not verified.
func checkReleaseGlossary() -> Int {
    let url = root.appendingPathComponent(glossaryPath)
    guard let data = try? Data(contentsOf: url),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let concepts = json["concepts"] as? [[String: Any]] else {
        failures.append("\(glossaryPath): missing or not a glossary (release gate, OPS-G041)")
        return 0
    }
    var verbatim = 0
    for concept in concepts where (concept["isWindowsVerbatim"] as? Bool) == true {
        verbatim += 1
        let status = concept["status"] as? String ?? "missing"
        guard status != "verified" else { continue }
        let id = concept["id"] as? String ?? "?"
        let english = concept["english"] as? String ?? "?"
        let german = concept["german"] as? String ?? "?"
        failures.append("Glossary.json: Windows-verbatim concept '\(id)' (“\(english)” / „\(german)“) has status '\(status)'; verify it against Windows and set it to verified before a release (OPS-G041)")
    }
    return verbatim
}

// MARK: - Run

var catalogs: [Catalog] = []
let packagesDirectory = root.appendingPathComponent("Packages")
if let packages = try? FileManager.default.contentsOfDirectory(at: packagesDirectory, includingPropertiesForKeys: nil) {
    for package in packages.sorted(by: { $0.path < $1.path }) {
        let name = package.lastPathComponent
        let catalogURL = package.appendingPathComponent("Sources/\(name)/Resources/\(name).xcstrings")
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { continue }
        if let catalog = loadCatalog(catalogURL, usage: .locCalls(package.appendingPathComponent("Sources/\(name)"))) {
            catalogs.append(catalog)
        }
    }
}

// The app catalogs (MAC-G080, MAC-G081, MAC-G082, MAC-G088).
let appSources = root.appendingPathComponent("App/Sources")
let appResources = root.appendingPathComponent("App/Resources")
let appLocalizable = appResources.appendingPathComponent("Localizable.xcstrings")
if FileManager.default.fileExists(atPath: appLocalizable.path), let catalog = loadCatalog(appLocalizable, usage: .locCalls(appSources)) {
    catalogs.append(catalog)
}
let infoPlistCatalog = appResources.appendingPathComponent("InfoPlist.xcstrings")
let servicesMenuCatalog = appResources.appendingPathComponent("ServicesMenu.xcstrings")
let appShortcutsCatalog = appResources.appendingPathComponent("AppShortcuts.xcstrings")
let plist = FileManager.default.fileExists(atPath: root.appendingPathComponent(infoPlistPath).path)
    || FileManager.default.fileExists(atPath: infoPlistCatalog.path)
    || FileManager.default.fileExists(atPath: servicesMenuCatalog.path) ? loadInfoPlist() : nil
let phrases = FileManager.default.fileExists(atPath: appSources.path) ? shortcutPhrases(in: appSources) : []

/// Loads an app catalog that localizes `expected`; a missing catalog fails when there is
/// something to localize.
func loadAppCatalog(_ url: URL, expected: Set<String>?, source: String, checksPhrases: Bool = false) {
    guard FileManager.default.fileExists(atPath: url.path) else {
        if let expected, !expected.isEmpty {
            failures.append("\(url.lastPathComponent) is missing, but \(source) has \(expected.count) string(s) to localize")
        }
        return
    }
    if let catalog = loadCatalog(url, usage: expected.map { .declared($0, source: source) }, checksPhrases: checksPhrases) {
        catalogs.append(catalog)
    }
}
loadAppCatalog(infoPlistCatalog, expected: plist.map(infoPlistLocalizedKeys), source: infoPlistPath)
loadAppCatalog(servicesMenuCatalog, expected: plist.map(serviceMenuTitles), source: "the NSServices of \(infoPlistPath)")
loadAppCatalog(appShortcutsCatalog, expected: phrases, source: "the App Shortcut phrases in App/Sources", checksPhrases: true)

if catalogs.isEmpty {
    failures.append("no String Catalog found under \(root.path)")
}

var keyCount = 0
for catalog in catalogs {
    keyCount += catalog.keys.count
    switch catalog.usage {
    case .locCalls(let directory)?:
        let used = sourceKeys(in: directory)
        let normalizedCatalog = Dictionary(grouping: catalog.keys, by: normalizedCatalogKey)
        for (key, files) in used.sorted(by: { $0.key < $1.key }) where normalizedCatalog[key] == nil {
            failures.append("\(catalog.table): key '\(key)' used in \(Set(files).sorted().joined(separator: ", ")) is missing from the catalog")
        }
        let usedKeys = Set(used.keys)
        for key in catalog.keys.sorted() where !usedKeys.contains(normalizedCatalogKey(key)) {
            failures.append("\(catalog.table): key '\(key)' is not used in source")
        }
    case .declared(let expected, let source)?:
        for key in expected.subtracting(catalog.keys).sorted() {
            failures.append("\(catalog.table): '\(key)' of \(source) is missing from the catalog")
        }
        for key in catalog.keys.subtracting(expected).sorted() {
            failures.append("\(catalog.table): key '\(key)' is not in \(source) (stale key)")
        }
    case nil:
        break
    }
}

let verbatimConcepts = releaseMode ? checkReleaseGlossary() : 0

if failures.isEmpty {
    print("✓ Localization OK: \(catalogs.count) catalogs, \(keyCount) keys, languages \(requiredLanguages.joined(separator: ", "))")
    if releaseMode {
        print("✓ Release gate OK: every Windows-verbatim glossary concept is verified (\(verbatimConcepts))")
    }
} else {
    for failure in failures.sorted() { print("✗ \(failure)") }
    print("✗ \(failures.count) localization problem(s)\(releaseMode ? " (release gate included)" : "")")
    exit(1)
}
