import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The OPS message catalogue (OPS-G038): every English/German pair quoted in the OPS
/// specification (§6.4, `docs/plan/features/04-ops.md`) is a string of one of the app's String
/// Catalogs — the dialog strings of ExplorerDialogsUI under `ops.` keys, the progress, recovery,
/// name and summary texts of ExplorerOperations, the clipboard and status texts of the model —
/// with exactly the specified German text. A quoted string that is in no catalog fails the test
/// unless it is listed below as an example that is not a catalog string, or as a sentence of the
/// in-app help, which is English only (D-61) and must then be on its help page.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct OpsCatalogTests {
    static let repositoryRoot = LocalizationTests.packageRoot.deletingLastPathComponent().deletingLastPathComponent()
    static let specification = repositoryRoot.appendingPathComponent("docs/plan/features/04-ops.md")

    /// Quoted pairs that are not catalog strings, with the reason.
    static let notCatalogStrings: [String: String] = [
        "No items": "an example of the separate zero-count keys; the catalogs use whole sentences (\"No items copied.\")",
    ]

    /// Quoted sentences of the in-app help with the page (relative to the repository) that must
    /// say them. The help is English only (D-61, D-76), so their German text belongs to no
    /// catalog; the specification quotes it for a later translation (docs/LOCALIZATION.md).
    static let englishOnlyHelp: [String: String] = [
        "MacExplorer never auto-corrects file names, paths or search text.": "App/Help/en/files.html",
    ]

    // MARK: Parsing

    /// The `"English" / „Deutsch“` pairs of a specification text (German quotes may nest).
    static func quotedPairs(in text: String) -> [(english: String, german: String)] {
        var pairs: [(String, String)] = []
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            guard characters[index] == "\"", index == 0 || characters[index - 1] != "/" else {
                index += 1
                continue
            }
            var end = index + 1
            while end < characters.count, characters[end] != "\"", characters[end] != "\n" { end += 1 }
            guard end < characters.count, characters[end] == "\"" else {
                index = end
                continue
            }
            let english = String(characters[(index + 1)..<end])
            let separator = Array(" / „")
            let germanStart = end + 1 + separator.count
            guard germanStart <= characters.count, Array(characters[(end + 1)..<min(germanStart, characters.count)]) == separator else {
                index = end + 1
                continue
            }
            var depth = 1
            var cursor = germanStart
            while cursor < characters.count, depth > 0, characters[cursor] != "\n" {
                if characters[cursor] == "„" { depth += 1 }
                if characters[cursor] == "“" { depth -= 1 }
                cursor += 1
            }
            if depth == 0, !english.isEmpty { pairs.append((english, String(characters[germanStart..<(cursor - 1)]))) }
            index = cursor
        }
        return pairs
    }

    /// Typographic variants count as equal (straight vs. curly quotes and apostrophes, no-break
    /// spaces, positional placeholders).
    static func normalized(_ text: String) -> String {
        var result = text
        for (from, to) in [("’", "'"), ("“", "\""), ("”", "\""), ("„", "\""), ("\u{00A0}", " "), ("\u{202F}", " ")] {
            result = result.replacingOccurrences(of: from, with: to)
        }
        result = result.replacingOccurrences(of: #"%\d+\$"#, with: "%", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Catalogs

    /// One English/German value pair of a catalog key (plural forms and substitutions give one
    /// pair each).
    struct Entry {
        let catalog: String
        let key: String
        let english: String
        let german: String

        /// Matches a concrete example ("3 items copied") against the value's placeholders.
        var englishPattern: NSRegularExpression? { OpsCatalogTests.pattern(english) }
        var germanPattern: NSRegularExpression? { OpsCatalogTests.pattern(german) }
    }

    /// The String Catalogs of every package and of the app.
    static func catalogURLs() throws -> [URL] {
        let manager = FileManager.default
        var urls: [URL] = []
        let packages = repositoryRoot.appendingPathComponent("Packages")
        for package in try manager.contentsOfDirectory(atPath: packages.path(percentEncoded: false)).sorted() {
            let resources = packages.appendingPathComponent(package).appendingPathComponent("Sources").appendingPathComponent(package)
                .appendingPathComponent("Resources")
            let names = (try? manager.contentsOfDirectory(atPath: resources.path(percentEncoded: false))) ?? []
            urls += names.filter { $0.hasSuffix(".xcstrings") }.sorted().map { resources.appendingPathComponent($0) }
        }
        let app = repositoryRoot.appendingPathComponent("App/Resources")
        let names = (try? manager.contentsOfDirectory(atPath: app.path(percentEncoded: false))) ?? []
        urls += names.filter { $0.hasSuffix(".xcstrings") }.sorted().map { app.appendingPathComponent($0) }
        return urls
    }

    /// Every value of a localization in a stable order (plural forms and substitutions sorted).
    static func values(of localization: Any?) -> [String] {
        guard let dictionary = localization as? [String: Any] else { return [] }
        var result: [String] = []
        if let unit = dictionary["stringUnit"] as? [String: Any], let value = unit["value"] as? String { result.append(value) }
        for key in dictionary.keys.sorted() where key != "stringUnit" {
            if let nested = dictionary[key] as? [String: Any] { result += values(of: nested) }
        }
        return result
    }

    static func catalogEntries() throws -> [Entry] {
        var entries: [Entry] = []
        for url in try catalogURLs() {
            let data = try Data(contentsOf: url)
            let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            let strings = try #require(catalog["strings"] as? [String: [String: Any]])
            let name = url.deletingPathExtension().lastPathComponent
            for (key, entry) in strings {
                guard let localizations = entry["localizations"] as? [String: Any] else { continue }
                for (english, german) in zip(values(of: localizations["en"]), values(of: localizations["de"])) {
                    entries.append(Entry(catalog: name, key: key, english: normalized(english), german: normalized(german)))
                }
            }
        }
        return entries
    }

    /// A pattern over a catalog value whose placeholders stand for concrete values (`%lld` for a
    /// number, `%@` for any text); `nil` without placeholders or with fewer than four letters of
    /// its own (a bare "%@" would match everything).
    static func pattern(_ value: String) -> NSRegularExpression? {
        guard value.contains("%"), let placeholder = try? NSRegularExpression(pattern: #"%(lld|ld|d|@|f|\.\d+f|#@\w+@)"#) else { return nil }
        let range = NSRange(value.startIndex..., in: value)
        let literal = placeholder.stringByReplacingMatches(in: value, range: range, withTemplate: "")
        guard literal.filter(\.isLetter).count >= 4 else { return nil }
        var pattern = "^"
        var last = value.startIndex
        for match in placeholder.matches(in: value, range: range) {
            guard let matchRange = Range(match.range, in: value) else { continue }
            pattern += NSRegularExpression.escapedPattern(for: String(value[last..<matchRange.lowerBound]))
            let token = String(value[matchRange])
            pattern += token.hasSuffix("d") ? "[0-9][0-9., ]*" : ".+?"
            last = matchRange.upperBound
        }
        pattern += NSRegularExpression.escapedPattern(for: String(value[last...])) + "$"
        return try? NSRegularExpression(pattern: pattern)
    }

    static func matches(_ pattern: NSRegularExpression?, _ text: String) -> Bool {
        pattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    // MARK: Matching

    /// How a quoted pair was found.
    enum Outcome: Equatable {
        /// Found with the specified German text, in these catalogs.
        case matched(Set<String>)
        /// The English text exists, the German differs (the catalog values).
        case mismatch([String])
        /// No catalog has the English text.
        case missing
    }

    /// The catalog index of one test run.
    final class Index {
        let entries: [Entry]
        let byEnglish: [String: [Entry]]
        let patterned: [(entry: Entry, english: NSRegularExpression, german: NSRegularExpression?)]

        init(_ entries: [Entry]) {
            self.entries = entries
            byEnglish = Dictionary(grouping: entries, by: \.english)
            patterned = entries.compactMap { entry in entry.englishPattern.map { (entry, $0, entry.germanPattern) } }
        }

        /// One English/German unit (a whole string or one of its sentences).
        func match(_ english: String, _ german: String, allowsContainment: Bool) -> Outcome {
            var seen: [String] = []
            if let exact = byEnglish[english] {
                let found = exact.filter { $0.german == german }
                if !found.isEmpty { return .matched(Set(found.map(\.catalog))) }
                seen += exact.map { "\($0.catalog)/\($0.key): \($0.german)" }
            }
            if allowsContainment {
                let containing = entries.filter { $0.english.contains(english) }
                let found = containing.filter { $0.german.contains(german) }
                if !found.isEmpty { return .matched(Set(found.map(\.catalog))) }
                seen += containing.prefix(3).map { "\($0.catalog)/\($0.key): \($0.german)" }
            }
            let examples = patterned.filter { OpsCatalogTests.matches($0.english, english) }
            let found = examples.filter { OpsCatalogTests.matches($0.german, german) }
            if !found.isEmpty { return .matched(Set(found.map(\.entry.catalog))) }
            seen += examples.prefix(3).map { "\($0.entry.catalog)/\($0.entry.key): \($0.entry.german)" }
            return seen.isEmpty ? .missing : .mismatch(seen)
        }

        /// A quoted pair: the whole text, else sentence by sentence. Fragments ("…move these
        /// %lld items…", "Moving …" / „… verschoben“) are matched inside longer values; file
        /// names ("New Text Document.txt") without their extension.
        func evaluate(english rawEnglish: String, german rawGerman: String) -> Outcome {
            var english = OpsCatalogTests.normalized(rawEnglish)
            var german = OpsCatalogTests.normalized(rawGerman)
            let isFragment = [english, german].contains { $0.hasPrefix("…") || $0.hasSuffix(" …") }
            if isFragment {
                let trim = CharacterSet(charactersIn: "… ")
                english = english.trimmingCharacters(in: trim)
                german = german.trimmingCharacters(in: trim)
            }
            if let englishExtension = english.firstMatch(of: /\.[a-z0-9]{2,7}$/), let germanExtension = german.firstMatch(of: /\.[a-z0-9]{2,7}$/),
               englishExtension.output == germanExtension.output {
                english.removeSubrange(englishExtension.range)
                german.removeSubrange(germanExtension.range)
            }
            let whole = match(english, german, allowsContainment: isFragment || english.split(separator: " ").count >= 3)
            if case .matched = whole { return whole }
            let englishSentences = OpsCatalogTests.sentences(english)
            let germanSentences = OpsCatalogTests.sentences(german)
            guard englishSentences.count > 1, englishSentences.count == germanSentences.count else { return whole }
            var catalogs = Set<String>()
            for (englishSentence, germanSentence) in zip(englishSentences, germanSentences) {
                guard case .matched(let found) = match(englishSentence, germanSentence, allowsContainment: true) else { return whole }
                catalogs.formUnion(found)
            }
            return .matched(catalogs)
        }
    }

    /// The sentences of a text ("Stop moving? Items already moved stay in …").
    static func sentences(_ text: String) -> [String] {
        guard let boundary = try? NSRegularExpression(pattern: #"(?<=[.?!])\s+(?=[A-Z"%])"#) else { return [text] }
        let marked = boundary.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\n")
        return marked.split(separator: "\n").map(String.init)
    }

    // MARK: Tests

    @Test func everyStringQuotedInTheOpsSpecificationExistsInACatalogWithItsGermanText() throws {
        let text = try String(contentsOf: Self.specification, encoding: .utf8)
        let index = Index(try Self.catalogEntries())
        let pairs = Self.quotedPairs(in: text)
        #expect(pairs.count >= 200, "the specification quotes the OPS strings (\(pairs.count) pairs)")
        var missing: [String] = []
        var mismatches: [String] = []
        var catalogs: [String: Int] = [:]
        for pair in pairs {
            switch index.evaluate(english: pair.english, german: pair.german) {
            case .matched(let found):
                for catalog in found { catalogs[catalog, default: 0] += 1 }
            case .mismatch(let values):
                mismatches.append("\"\(pair.english)\": spec „\(pair.german)“, catalogs \(values)")
            case .missing:
                if Self.notCatalogStrings[pair.english] == nil, Self.englishOnlyHelp[pair.english] == nil {
                    missing.append("\"\(pair.english)\" / „\(pair.german)“")
                }
            }
        }
        #expect(missing.isEmpty, "quoted in §6.4 but in no String Catalog: \(missing)")
        #expect(mismatches.isEmpty, "German differs from the specification: \(mismatches)")
        #expect(catalogs["ExplorerDialogsUI", default: 0] >= 45, "the OPS dialogs quote the specification (\(catalogs))")
        #expect(catalogs["ExplorerOperations", default: 0] >= 10, "the engine's progress, recovery and name texts are compared too (\(catalogs))")
        for exception in Array(Self.notCatalogStrings.keys) + Array(Self.englishOnlyHelp.keys) {
            #expect(pairs.contains { $0.english == exception }, "\"\(exception)\" is no longer quoted; remove it from the lists")
        }
    }

    /// The visible text of a help page: tags removed, the entities the pages use decoded and
    /// white space collapsed.
    static func visibleText(ofHTML html: String) -> String {
        var text = html.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        for (entity, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&rsquo;", "’"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    /// OPS-G038 / OPS-G001: a sentence the specification quotes for the in-app help is on its
    /// English help page (D-61), and no catalog carries it under another German text.
    @Test func theEnglishOnlyHelpSentencesAreOnTheirHelpPages() throws {
        let index = Index(try Self.catalogEntries())
        let specified = Dictionary(Self.quotedPairs(in: try String(contentsOf: Self.specification, encoding: .utf8)).map { ($0.english, $0.german) },
                                   uniquingKeysWith: { first, _ in first })
        for (sentence, page) in Self.englishOnlyHelp.sorted(by: { $0.key < $1.key }) {
            let html = try String(contentsOf: Self.repositoryRoot.appendingPathComponent(page), encoding: .utf8)
            #expect(Self.normalized(Self.visibleText(ofHTML: html)).contains(Self.normalized(sentence)), "\(page) says \"\(sentence)\"")
            let german = try #require(specified[sentence], "the specification quotes \"\(sentence)\"")
            if case .mismatch(let values) = index.evaluate(english: sentence, german: german) {
                Issue.record("a catalog that has \"\(sentence)\" must have the specified German text „\(german)“: \(values)")
            }
        }
    }

    @Test func theHelpPageReaderComparesTheVisibleText() {
        let html = "<p id=\"x\"><strong>Name fields</strong> never\n  change what you type &amp; MacExplorer&rsquo;s paths.</p>"
        #expect(Self.visibleText(ofHTML: html).contains("Name fields never change what you type & MacExplorer’s paths."))
        #expect(Self.normalized(Self.visibleText(ofHTML: html)).contains("MacExplorer's paths"))
    }

    @Test func theMatcherHandlesExamplesFragmentsSentencesAndFileNames() {
        let index = Index([
            Entry(catalog: "A", key: "copied %lld", english: "%lld items copied", german: "%lld Objekte kopiert"),
            Entry(catalog: "A", key: "trash %lld", english: "Are you sure you want to move these %lld items to the Trash?",
                  german: "Möchtest du diese %lld Objekte wirklich in den Papierkorb legen?"),
            Entry(catalog: "B", key: "stop", english: "Stop moving?", german: "Bewegen stoppen?"),
            Entry(catalog: "B", key: "stop.informative %@", english: "Items already moved stay in \"%@\".", german: "Bereits bewegte Objekte bleiben in \"%@\"."),
            Entry(catalog: "C", key: "template.text", english: "New Text Document", german: "Neues Textdokument"),
            Entry(catalog: "C", key: "bare %@", english: "%@", german: "%@"),
        ])
        #expect(index.evaluate(english: "3 items copied", german: "3 Objekte kopiert") == .matched(["A"]))
        #expect(index.evaluate(english: "…move these %lld items…", german: "…diese %lld Objekte…") == .matched(["A"]))
        #expect(index.evaluate(english: "Stop moving? Items already moved stay in “%@”.", german: "Bewegen stoppen? Bereits bewegte Objekte bleiben in „%@“.")
            == .matched(["B"]))
        #expect(index.evaluate(english: "New Text Document.txt", german: "Neues Textdokument.txt") == .matched(["C"]))
        #expect(index.evaluate(english: "Stop moving?", german: "Bewegen anhalten?") == .mismatch(["B/stop: Bewegen stoppen?"]))
        #expect(index.evaluate(english: "Waiting to Upload", german: "Auf Upload warten") == .missing, "a bare placeholder matches nothing")
        #expect(index.evaluate(english: "No items copied", german: "Keine Objekte kopiert") == .missing, "%lld stands for a number")
    }

    @Test func theOpsDialogStringsAreUnderOpsKeys() throws {
        let data = try Data(contentsOf: LocalizationTests.catalogURL)
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let keys = try #require((catalog["strings"] as? [String: Any]).map { Array($0.keys) })
        let legacy = ["conflict.", "conflicts.", "fileOperations.", "interrupted.", "rename.", "undo."]
        #expect(keys.filter { key in legacy.contains { key.hasPrefix($0) } }.isEmpty, "no OPS string outside ops.")
        for key in ["ops.conflict.title", "ops.conflicts.question", "ops.folderReplace.title", "ops.progress.windowTitle",
                    "ops.summary.copyList", "ops.rename.conflict.merge", "ops.undo.skipStep"] {
            #expect(keys.contains(key), "\(key)")
        }
        #expect(LocalizationOverride.withLanguage("de") { loc("ops.conflict.title") } == "Dateien ersetzen oder überspringen")
        #expect(LocalizationOverride.withLanguage("en") { loc("ops.progress.windowTitle") } == "File Operations")
    }

    @Test func thePairParserHandlesNestedGermanQuotes() {
        let pairs = Self.quotedPairs(in: #"text "Select “%@” and click First Aid." / „Wähle „%@“ aus und klicke auf „Erste Hilfe“.“; "newer"/"larger" / „neuer“"#)
        #expect(pairs.count == 1)
        #expect(pairs.first?.german == "Wähle „%@“ aus und klicke auf „Erste Hilfe“.")
    }
}
