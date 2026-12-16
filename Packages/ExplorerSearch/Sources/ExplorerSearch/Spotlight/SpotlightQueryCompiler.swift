import ExplorerCore
import Foundation

/// Compiles a ``SearchQuery`` (the AQS AST of ExplorerCore) into a Spotlight metadata query
/// string (SRCH-034 … SRCH-063, SRCH-099, Appendix C §C.5).
///
/// Every part of the query compiles to a Spotlight clause that is either **exact** (Spotlight
/// returns the same items as ExplorerCore's `AQSEvaluator`) or a **candidate filter** (a
/// superset). Top-level conjuncts that are not exact form the ``Compilation/residual``: the
/// Spotlight backend post-filters the candidates with the evaluator on exactly those conjuncts,
/// so both paths return the same items (SRCH-036, SRCH-037, Appendix C §C.5.2). Candidate
/// filters are used for:
/// - wildcard terms (`report??.docx` → `kMDItemFSName == "*report*"cd`; Spotlight's `?` is
///   literal),
/// - phrases in contents while `search.verifyExactPhrases` is on (Spotlight matches the words,
///   not the sequence),
/// - properties without a Spotlight attribute (`wordcount:>1000`) or with kind-dependent
///   values (`date:`, `kind:`, `orientation:`),
/// - text comparisons Spotlight cannot express (`<>`, `~!`, `~`, `<`/`>` on strings, phrases on
///   list properties) and folder restrictions (`folder:`, `foldername:`, `path:`).
///
/// File-system attributes that the index cannot answer are never queried (verified against the
/// real index by `SpotlightIntegrationTests`; on macOS 27 these clauses silently match nothing):
/// `kMDItemFSInvisible` (any comparison empties the whole query, so hidden items are removed by
/// the backends' result filter instead), `kMDItemPath` (positive comparisons match nothing; the
/// folder restrictions are candidates by name or decided by the evaluator) and
/// `kMDItemFSName == "*"` (the match-all clause is ``matchAllClause``).
///
/// Names are matched in both forms Spotlight stores: `kMDItemFSName` in POSIX form (`AC:DC`)
/// and `kMDItemDisplayName` in display form (`AC/DC`, NAV-G006). Relative dates arrive as
/// absolute intervals from the parser and compile to `$time.iso(…)` bounds, never to
/// `$time.this_week` (SRCH-054). The `d` modifier is dropped while diacritics are
/// distinguished (SRCH-103).
///
/// Spotlight's `d` modifier does not fold every mark (plan §6.6 open issue 10, verified against
/// the real index by `SpotlightIntegrationTests` on macOS 26/27): it folds é, è, ç, ñ, ï, ë, ø
/// and ß (= ss), but keeps ä, ö, ü and å, so `kMDItemFSName == "*grün*"cd` does not find
/// "Grun.txt". Values with marks therefore also match their base-letter form
/// (``baseLetterVariant(of:)``). Stored names are matched in NFC and NFD form alike. The reverse
/// direction ("grun" finding "Grün.txt") has no Spotlight expression short of enumerating every
/// accented spelling; it is a documented difference of indexed scopes (the crawler and the
/// evaluator fold both sides).
public struct SpotlightQueryCompiler: Sendable {
    /// The settings that influence compilation.
    public struct Options: Sendable, Hashable {
        /// `search.nameMatching` (SRCH-034).
        public var nameMatching: AQSEvaluator.NameMatching
        /// `search.distinguishDiacritics` (SRCH-103): drops the `d` modifier.
        public var distinguishesDiacritics: Bool
        /// `search.verifyExactPhrases` (SRCH-037): content phrases become candidate filters.
        public var verifiesExactPhrases: Bool
        /// `search.fuzzyNames` (SRCH-038): long name terms broaden to their first three characters.
        public var fuzzyNames: Bool
        /// `view.showFileNameExtensions` (SRCH-049): with extensions hidden, `name:` is a candidate filter.
        public var showsFileNameExtensions: Bool
        /// Hidden items are returned (SRCH-031). Spotlight cannot filter them (see the type
        /// description): the backends' ``ResultFilter`` removes them from the candidates.
        public var includesHiddenItems: Bool
        /// *System Files* (SRCH-067); otherwise `kMDItemPath != "<folder>/*"` for every system
        /// folder (where the index cannot compare paths this matches every item, and the result
        /// filter skips the system folders).
        public var includesSystemFiles: Bool
        /// The absolute system folders excluded while *System Files* is off.
        public var systemFolders: [String]

        /// Creates compiler options; the defaults are those of Appendix B.
        public init(
            nameMatching: AQSEvaluator.NameMatching = .anywhere, distinguishesDiacritics: Bool = false, verifiesExactPhrases: Bool = true,
            fuzzyNames: Bool = false, showsFileNameExtensions: Bool = true, includesHiddenItems: Bool = false,
            includesSystemFiles: Bool = true, systemFolders: [String] = []
        ) {
            self.nameMatching = nameMatching
            self.distinguishesDiacritics = distinguishesDiacritics
            self.verifiesExactPhrases = verifiesExactPhrases
            self.fuzzyNames = fuzzyNames
            self.showsFileNameExtensions = showsFileNameExtensions
            self.includesHiddenItems = includesHiddenItems
            self.includesSystemFiles = includesSystemFiles
            self.systemFolders = systemFolders
        }
    }

    /// The result of a compilation.
    public struct Compilation: Sendable, Hashable {
        /// The metadata query string, `nil` when the query can match nothing (Spotlight is not asked).
        public var queryString: String?
        /// The conjuncts the candidates must still satisfy (`.all` when the query string is exact).
        public var residual: SearchQuery

        /// Whether Spotlight's answer needs no post-filter.
        public var isExact: Bool { residual == .all }

        /// Whether the query cannot match anything.
        public var matchesNothing: Bool { queryString == nil }

        /// The predicate for `NSMetadataQuery`.
        public var predicate: SpotlightPredicate? { queryString.map(SpotlightPredicate.queryString) }
    }

    /// A compiled part: `text == nil` means "every item".
    struct Fragment: Hashable {
        var text: String?
        var isExact: Bool
        var isNever = false

        static let always = Fragment(text: nil, isExact: true)
        static let alwaysCandidate = Fragment(text: nil, isExact: false)
        static let never = Fragment(text: nil, isExact: true, isNever: true)

        static func clause(_ text: String, exact: Bool = true) -> Fragment { Fragment(text: text, isExact: exact) }
    }

    /// The clause that matches every item (NSMetadataQuery needs a predicate). Every item's
    /// content type conforms to `public.item`; `kMDItemFSName == "*"` matches nothing on macOS 27.
    public static let matchAllClause = #"(kMDItemContentTypeTree == "public.item")"#

    /// The compilation options.
    public var options: Options

    /// Creates a compiler.
    public init(options: Options = Options()) {
        self.options = options
    }

    /// Compiles `query` including the hidden-item and system-folder clauses.
    public func compile(_ query: SearchQuery) -> Compilation {
        var clauses: [String] = []
        var residual: [SearchQuery] = []
        for conjunct in query.conjuncts {
            let fragment = compileNode(conjunct)
            if fragment.isNever { return Compilation(queryString: nil, residual: .nothing) }
            if let text = fragment.text { clauses.append(text) }
            if !fragment.isExact { residual.append(conjunct) }
        }
        clauses += environmentClauses()
        let text = clauses.isEmpty ? Self.matchAllClause : clauses.joined(separator: " && ")
        let residualQuery: SearchQuery = residual.isEmpty ? .all : (residual.count == 1 ? residual[0] : .and(residual))
        return Compilation(queryString: text, residual: residualQuery)
    }

    /// The system-folder clauses (SRCH-067). Hidden items (SRCH-031) have no clause: the index
    /// cannot be asked for `kMDItemFSInvisible`, the result filter removes them.
    func environmentClauses() -> [String] {
        var clauses: [String] = []
        if !options.includesSystemFiles {
            for folder in options.systemFolders {
                let path = folder.hasSuffix("/") ? String(folder.dropLast()) : folder
                clauses.append("(kMDItemPath != \"\(Self.escape(path))/*\")")
            }
        }
        return clauses
    }

    // MARK: - Nodes

    func compileNode(_ node: SearchQuery) -> Fragment {
        switch node {
        case .all: return .always
        case .nothing: return .never
        case .and(let operands): return and(operands.map(compileNode))
        case .or(let operands): return or(operands.map(compileNode))
        case .not(let operand): return not(compileNode(operand))
        case .term(let term): return compileTerm(term)
        case .restriction(let restriction): return compileRestriction(restriction)
        }
    }

    func and(_ fragments: [Fragment]) -> Fragment {
        if fragments.contains(where: \.isNever) { return .never }
        let texts = fragments.compactMap(\.text)
        let exact = fragments.allSatisfy(\.isExact)
        guard !texts.isEmpty else { return Fragment(text: nil, isExact: exact) }
        return Fragment(text: texts.count == 1 ? texts[0] : "(" + texts.joined(separator: " && ") + ")", isExact: exact)
    }

    func or(_ fragments: [Fragment]) -> Fragment {
        let live = fragments.filter { !$0.isNever }
        guard !live.isEmpty else { return .never }
        if live.contains(where: { $0.text == nil && $0.isExact }) { return .always }
        if live.contains(where: { $0.text == nil }) { return .alwaysCandidate }
        let texts = live.compactMap(\.text)
        return Fragment(text: texts.count == 1 ? texts[0] : "(" + texts.joined(separator: " || ") + ")", isExact: live.allSatisfy(\.isExact))
    }

    func not(_ fragment: Fragment) -> Fragment {
        if fragment.isNever { return .always }
        guard fragment.isExact else { return .alwaysCandidate }
        guard let text = fragment.text else { return .never }
        return .clause("!" + (text.hasPrefix("(") ? text : "(" + text + ")"))
    }

    // MARK: - Terms (SRCH-034 … SRCH-038)

    /// The attributes a bare term matches besides the names (word-start matching).
    static let termAttributes = ["kMDItemTitle", "kMDItemAuthors", "kMDItemKeywords", "kMDItemUserTags", "kMDItemKind"]

    /// The base-letter form of `text` while diacritics are not distinguished (`grün` → `grun`,
    /// the folding of the evaluator), `nil` when diacritics are distinguished or the text has
    /// no marks. See the type description: Spotlight's `d` modifier keeps ä, ö, ü and å.
    func baseLetterVariant(of text: String) -> String? {
        guard !options.distinguishesDiacritics else { return nil }
        let composed = text.precomposedStringWithCanonicalMapping
        let folded = composed.folding(options: .diacriticInsensitive, locale: nil).precomposedStringWithCanonicalMapping
        return folded == composed ? nil : folded
    }

    /// A bare term, also in its base-letter form when it has marks (open issue 10).
    func compileTerm(_ term: SearchQuery.Term) -> Fragment {
        let fragment = compileTermForm(term)
        guard let variant = baseLetterVariant(of: term.text) else { return fragment }
        return or([fragment, compileTermForm(SearchQuery.Term(variant, isPhrase: term.isPhrase))])
    }

    func compileTermForm(_ term: SearchQuery.Term) -> Fragment {
        let display = FileNameCodec.display(fromPOSIX: term.text)
        guard !display.trimmingCharacters(in: .whitespaces).isEmpty else { return .always }
        if term.hasWildcards {
            // Anchored DOS pattern over the whole name: the longest literal segment is the
            // candidate filter, the evaluator decides (SRCH-036).
            let segment = FileNameCodec.display(fromPOSIX: term.longestLiteralSegment)
            guard !segment.isEmpty, !segment.contains("\\") else { return .alwaysCandidate }
            return Fragment(text: nameClauses(display: segment, prefix: true, suffix: true, words: false), isExact: false)
        }
        if display.contains("\\") {
            // Spotlight has no reliable escape for a literal backslash: search the longest part
            // without one and let the evaluator decide.
            let pieces: [Substring] = display.split(separator: Character("\\"))
            let segment = String(pieces.max { (lhs: Substring, rhs: Substring) in lhs.count < rhs.count } ?? "")
            guard !segment.isEmpty else { return .alwaysCandidate }
            let clause = nameClauses(display: segment, prefix: true, suffix: true, words: false) + " || "
                + (Self.termAttributes + ["kMDItemTextContent"]).map { "\($0) == \"\(Self.escape(segment))*\"\(modifiers(words: true))" }.joined(separator: " || ")
            return Fragment(text: "(" + clause + ")", isExact: false)
        }
        var exact = true
        var parts: [String] = []
        if options.fuzzyNames, !term.isPhrase, display.count >= 5 {
            // SRCH-038: fuzzy candidates share the first three characters; the evaluator checks the distance.
            parts.append(nameClauses(display: String(display.prefix(3)), prefix: true, suffix: true, words: false))
            exact = false
        } else if term.isPhrase || options.nameMatching == .anywhere {
            parts.append(nameClauses(display: display, prefix: true, suffix: true, words: false))
        } else {
            parts.append(nameClauses(display: display, prefix: false, suffix: true, words: true))
        }
        let value = Self.escape(display)
        let word = modifiers(words: true)
        for attribute in Self.termAttributes {
            parts.append("\(attribute) == \"\(value)*\"\(word)")
        }
        if term.isPhrase {
            parts.append("kMDItemTextContent == \"\(value)\"\(word)")
            if options.verifiesExactPhrases { exact = false }
        } else {
            parts.append("kMDItemTextContent == \"\(value)*\"\(word)")
        }
        return Fragment(text: "(" + parts.joined(separator: " || ") + ")", isExact: exact)
    }

    /// The name clauses for a display-form value: `kMDItemFSName` in POSIX form and
    /// `kMDItemDisplayName` in display form (and in POSIX form when the forms differ).
    func nameClauses(display: String, prefix: Bool, suffix: Bool, words: Bool) -> String {
        let posix = FileNameCodec.posix(fromDisplay: display)
        let flags = modifiers(words: words)
        func pattern(_ value: String) -> String {
            (prefix ? "*" : "") + Self.escape(value) + (suffix ? "*" : "")
        }
        var clauses = ["kMDItemFSName == \"\(pattern(posix))\"\(flags)", "kMDItemDisplayName == \"\(pattern(display))\"\(flags)"]
        if posix != display { clauses.append("kMDItemDisplayName == \"\(pattern(posix))\"\(flags)") }
        return clauses.joined(separator: " || ")
    }

    /// `cd` (case and diacritics ignored), `c` while diacritics are distinguished, plus `w` for
    /// word-based matching.
    func modifiers(words: Bool) -> String {
        (options.distinguishesDiacritics ? "c" : "cd") + (words ? "w" : "")
    }

    // MARK: - Restrictions (SRCH-041 … SRCH-063)

    func compileRestriction(_ restriction: SearchQuery.Restriction) -> Fragment {
        switch restriction.property {
        case .unavailable:
            // Properties without a macOS source have no value: positive restrictions match
            // nothing, negated ones everything (SRCH-046, SRCH-053, SRCH-060, SRCH-062).
            return .never
        case .store:
            guard case .store(let store) = restriction.value else { return .never }
            let positive: Fragment
            switch store {
            case .files: positive = .clause(#"(kMDItemContentType != "com.apple.mail.emlx")"#)
            case .mail: positive = .clause(#"(kMDItemContentType == "com.apple.mail.emlx")"#)
            case .unavailable: return .never
            }
            return restriction.comparison == .notEqual ? not(positive) : positive
        case .content:
            return compileContent(restriction)
        case .spotlightAttribute(let name):
            return compileValue(restriction, attributes: [name], exactText: true)
        case .properties(let keys, _):
            return compileProperties(keys, restriction)
        }
    }

    /// `content:`, also in the base-letter form of a value with marks (open issue 10).
    func compileContent(_ restriction: SearchQuery.Restriction) -> Fragment {
        let fragment = compileContentForm(restriction)
        let positive: Set<SearchQuery.Operator> = [.equal, .wordEqual, .contains, .startsWith, .wordStartsWith, .endsWith, .wildcard]
        guard positive.contains(restriction.comparison), case .text(let text, let isPhrase) = restriction.value,
              let variant = baseLetterVariant(of: text) else { return fragment }
        var folded = restriction
        folded.value = .text(variant, isPhrase: isPhrase)
        return or([fragment, compileContentForm(folded)])
    }

    func compileContentForm(_ restriction: SearchQuery.Restriction) -> Fragment {
        guard case .text(let text, let isPhrase) = restriction.value, !text.isEmpty else { return .alwaysCandidate }
        guard !text.contains("\\") else { return .alwaysCandidate }
        let value = Self.escape(text)
        let word = modifiers(words: true)
        let clause: Fragment
        switch restriction.comparison {
        case .equal, .wordEqual:
            clause = .clause("(kMDItemTextContent == \"\(value)\"\(word))", exact: !(isPhrase && options.verifiesExactPhrases))
        case .contains, .startsWith, .wordStartsWith, .endsWith, .wildcard:
            if isPhrase {
                clause = .clause("(kMDItemTextContent == \"\(value)\"\(word))", exact: !options.verifiesExactPhrases)
            } else {
                // Indexed scopes answer contents with Spotlight's word matching (SRCH-059);
                // only patterns and word endings are verified on the candidates.
                let trusted: Set<SearchQuery.Operator> = [.wordStartsWith, .contains, .startsWith]
                clause = .clause("(kMDItemTextContent == \"\(value)*\"\(word))", exact: trusted.contains(restriction.comparison))
            }
        case .notContains, .notEqual:
            let positive = Fragment.clause("(kMDItemTextContent == \"\(value)\(isPhrase ? "" : "*")\"\(word))", exact: !isPhrase || !options.verifiesExactPhrases)
            return not(positive)
        case .less, .lessOrEqual, .greater, .greaterOrEqual:
            return .never
        }
        return clause
    }

    func compileProperties(_ keys: [PropertyKey], _ restriction: SearchQuery.Restriction) -> Fragment {
        if keys.contains(.extension), case .text = restriction.value { return compileExtension(restriction) }
        if keys.contains(.type), case .text = restriction.value { return compileType(restriction) }
        if keys.contains(.uti), case .text(let text, _) = restriction.value { return compileUTI(text, restriction.comparison) }
        switch restriction.value {
        case .kind(let kind):
            return compileKind(kind, restriction.comparison)
        case .orientation:
            // Spotlight cannot compare width with height; items with dimensions are the candidates.
            return Fragment(text: "(kMDItemPixelWidth > 0)", isExact: false)
        case .unrated:
            let rated = Fragment.clause("(kMDItemStarRating > 0)")
            return restriction.comparison == .notEqual ? rated : not(rated)
        default:
            break
        }
        let pathLike: Set<PropertyKey> = [.folderPath, .folder, .folderName, .path]
        if !Set(keys).isDisjoint(with: pathLike) { return compilePath(keys, restriction) }
        if keys == [.owner] { return compileOwner(restriction) }
        var attributes: [String] = []
        var complete = true
        var needsVerification = false
        for key in keys {
            let names = PropertyRegistry.spotlightAttributes(for: key)
            if names.isEmpty { complete = false }
            attributes += names.filter { !attributes.contains($0) }
            // Kind-dependent or derived values are verified on the candidates.
            if PropertyRegistry.needsCandidateVerification(key) { needsVerification = true }
        }
        if keys.contains(.name), !options.showsFileNameExtensions { needsVerification = true }
        guard complete, !attributes.isEmpty else { return .alwaysCandidate }
        let isName = !Set(keys).isDisjoint(with: [.name, .fileName])
        var fragment = compileValue(restriction, attributes: attributes, exactText: !needsVerification, isName: isName)
        if needsVerification { fragment.isExact = false }
        return fragment
    }

    /// `ext:pdf` → `kMDItemFSName == "*.pdf"c` (SRCH-050).
    func compileExtension(_ restriction: SearchQuery.Restriction) -> Fragment {
        guard case .text(var text, _) = restriction.value else { return .alwaysCandidate }
        if text.hasPrefix(".") { text.removeFirst() }
        guard !text.isEmpty, !text.contains("\\") else { return .alwaysCandidate }
        let posix = FileNameCodec.posix(fromDisplay: text)
        let flags = options.distinguishesDiacritics ? "c" : "cd"
        switch restriction.comparison {
        case .equal, .wordStartsWith, .wordEqual:
            return .clause("(kMDItemFSName == \"*.\(Self.escape(posix))\"\(flags))")
        case .notEqual:
            return not(.clause("(kMDItemFSName == \"*.\(Self.escape(posix))\"\(flags))"))
        case .startsWith:
            return Fragment(text: "(kMDItemFSName == \"*.\(Self.escape(posix))*\"\(flags))", isExact: false)
        case .endsWith:
            return .clause("(kMDItemFSName == \"*\(Self.escape(posix))\"\(flags))", exact: false)
        default:
            return .alwaysCandidate
        }
    }

    /// `type:` matches the extension, the content type (conformance) or the localized kind text (SRCH-050).
    func compileType(_ restriction: SearchQuery.Restriction) -> Fragment {
        guard case .text(var text, _) = restriction.value else { return .alwaysCandidate }
        if text.hasPrefix(".") { text.removeFirst() }
        guard !text.isEmpty, !text.contains("\\") else { return .alwaysCandidate }
        let value = Self.escape(text)
        let flags = modifiers(words: false)
        let positive = Fragment(
            text: "(kMDItemFSName == \"*.\(Self.escape(FileNameCodec.posix(fromDisplay: text)))\"\(flags) || kMDItemContentTypeTree == \"\(value)\"c || kMDItemKind == \"*\(value)*\"\(flags))",
            isExact: false
        )
        switch restriction.comparison {
        case .notEqual, .notContains: return .alwaysCandidate
        default: return positive
        }
    }

    func compileUTI(_ text: String, _ comparison: SearchQuery.Operator) -> Fragment {
        guard !text.isEmpty, !text.contains("\\") else { return .alwaysCandidate }
        let clause = Fragment.clause("(kMDItemContentTypeTree == \"\(Self.escape(text))\"c)")
        switch comparison {
        case .equal, .wordStartsWith, .wordEqual: return clause
        case .notEqual: return not(clause)
        default: return .alwaysCandidate
        }
    }

    /// `kind:` → content type trees and extensions of the kind (SRCH-051). The candidates are
    /// verified with `KindMap` (more specific kinds win over Document, playlists are not Music).
    func compileKind(_ kind: KindMap.Kind, _ comparison: SearchQuery.Operator) -> Fragment {
        let positive: Fragment
        if kind.hasNoMacEquivalent {
            positive = .never
        } else if kind == .unknown {
            positive = .alwaysCandidate
        } else {
            var clauses = KindMap.contentTypeIdentifiers(for: kind).map { "kMDItemContentTypeTree == \"\(Self.escape($0))\"" }
            let flags = options.distinguishesDiacritics ? "c" : "cd"
            clauses += KindMap.fileExtensions(for: kind).map { "kMDItemFSName == \"*.\(Self.escape($0))\"\(flags)" }
            positive = clauses.isEmpty ? .alwaysCandidate : Fragment(text: "(" + clauses.joined(separator: " || ") + ")", isExact: false)
        }
        switch comparison {
        case .notEqual, .notContains:
            // The complement of a candidate set is no candidate set: verify every item.
            return positive.isNever ? .always : .alwaysCandidate
        default:
            return positive
        }
    }

    /// `owner:` compares account names; Spotlight stores the uid (`kMDItemFSOwnerUserID`), so an
    /// exactly named account is the candidate filter and the evaluator checks the name (SRCH-060).
    func compileOwner(_ restriction: SearchQuery.Restriction) -> Fragment {
        guard case .text(let text, _) = restriction.value else { return .alwaysCandidate }
        switch restriction.comparison {
        case .equal, .wordStartsWith, .wordEqual, .startsWith, .contains:
            guard let uid = AccountNames.userID(forName: text) else { return .alwaysCandidate }
            return Fragment(text: "(kMDItemFSOwnerUserID == \(uid))", isExact: restriction.comparison == .equal)
        default:
            return .alwaysCandidate
        }
    }

    /// `folder:`, `foldername:`, `path:` (SRCH-063). The index cannot compare `kMDItemPath` (see
    /// the type description), so an exact absolute path (`path:="/Users/alex/a.txt"`, the
    /// item-list tabs) is a candidate by its name and every other folder restriction is decided
    /// by the evaluator on the items of the scope. A top-level absolute `path:` already narrows
    /// the scope itself (``SearchPlan/pathRestriction``).
    func compilePath(_ keys: [PropertyKey], _ restriction: SearchQuery.Restriction) -> Fragment {
        guard keys == [.path], restriction.comparison == .equal, case .text(let text, _) = restriction.value, !text.contains("\\") else {
            return .alwaysCandidate
        }
        let posix = text.split(separator: "/", omittingEmptySubsequences: false).map { FileNameCodec.posix(fromDisplay: String($0)) }.joined(separator: "/")
        let name = (posix as NSString).lastPathComponent
        guard posix.hasPrefix("/"), !name.isEmpty, name != "/" else { return .alwaysCandidate }
        return Fragment(text: "(kMDItemFSName == \"\(Self.escape(name))\"\(modifiers(words: false)))", isExact: false)
    }

    // MARK: - Values

    /// Compiles a comparison of `attributes` (their union) with the restriction value.
    func compileValue(_ restriction: SearchQuery.Restriction, attributes: [String], exactText: Bool, isName: Bool = false) -> Fragment {
        let comparison = restriction.comparison
        func union(_ clause: (String) -> String) -> String {
            let parts = attributes.map(clause)
            return parts.count == 1 ? "(" + parts[0] + ")" : "(" + parts.joined(separator: " || ") + ")"
        }
        switch restriction.value {
        case .empty:
            let present = Fragment.clause(union { "\($0) == \"*\"" })
            return comparison == .notEqual ? present : not(present)
        case .text(let text, let isPhrase):
            let fragment = compileText(text, isPhrase: isPhrase, comparison: comparison, attributes: attributes, exactText: exactText, isName: isName)
            // Positive comparisons also match the base-letter form of a value with marks
            // (open issue 10); negative ones are decided by the evaluator anyway.
            let positive: Set<SearchQuery.Operator> = [.equal, .startsWith, .endsWith, .contains, .wordEqual, .wordStartsWith, .wildcard]
            guard positive.contains(comparison), let variant = baseLetterVariant(of: text) else { return fragment }
            return or([fragment, compileText(variant, isPhrase: isPhrase, comparison: comparison, attributes: attributes, exactText: exactText, isName: isName)])
        case .number(let range):
            return compileNumber(range, comparison: comparison, attributes: attributes)
        case .date(let range):
            let start = Self.timeLiteral(range.start)
            let end = Self.timeLiteral(range.end)
            let clause: (String) -> String
            switch comparison {
            case .less: clause = { "\($0) < \(start)" }
            case .lessOrEqual: clause = { "\($0) < \(end)" }
            case .greater: clause = { "\($0) >= \(end)" }
            case .greaterOrEqual: clause = { "\($0) >= \(start)" }
            case .notEqual: return not(.clause(union { "(\($0) >= \(start) && \($0) < \(end))" }))
            default: clause = { "(\($0) >= \(start) && \($0) < \(end))" }
            }
            return .clause(union(clause))
        case .bool(let flag):
            let value = flag ? 1 : 0
            let positive = Fragment.clause(union { "\($0) == \(value)" })
            return comparison == .notEqual ? not(positive) : positive
        case .dimensions(let width, let height):
            guard attributes.contains("kMDItemPixelWidth"), attributes.contains("kMDItemPixelHeight") else { return .alwaysCandidate }
            let positive = Fragment.clause("(kMDItemPixelWidth == \(width) && kMDItemPixelHeight == \(height))")
            return comparison == .notEqual ? not(positive) : positive
        case .kind(let kind):
            return compileKind(kind, comparison)
        case .orientation:
            return Fragment(text: "(kMDItemPixelWidth > 0)", isExact: false)
        case .store:
            return .alwaysCandidate
        case .unrated:
            let rated = Fragment.clause(union { "\($0) > 0" })
            return comparison == .notEqual ? rated : not(rated)
        }
    }

    func compileNumber(_ range: SearchQuery.NumericRange, comparison: SearchQuery.Operator, attributes: [String]) -> Fragment {
        let lower = Self.number(range.lower)
        let upper = Self.number(range.upper)
        let upperOperator = range.upperIsInclusive ? "<=" : "<"
        func union(_ clause: (String) -> String) -> String {
            let parts = attributes.map(clause)
            return parts.count == 1 ? "(" + parts[0] + ")" : "(" + parts.joined(separator: " || ") + ")"
        }
        func interval(_ attribute: String) -> String {
            if range.lower == range.upper { return "\(attribute) == \(lower)" }
            if range.upper == .infinity { return "\(attribute) >= \(lower)" }
            return "(\(attribute) >= \(lower) && \(attribute) \(upperOperator) \(upper))"
        }
        switch comparison {
        case .less: return .clause(union { "\($0) < \(lower)" })
        case .lessOrEqual:
            if range.upper == .infinity { return .clause(union { "\($0) >= -1e300" }) }
            return .clause(union { "\($0) \(upperOperator) \(upper)" })
        case .greater:
            if range.upper == .infinity { return .never }
            return .clause(union { "\($0) \(range.upperIsInclusive ? ">" : ">=") \(upper)" })
        case .greaterOrEqual: return .clause(union { "\($0) >= \(lower)" })
        case .notEqual: return not(.clause(union(interval)))
        default: return .clause(union(interval))
        }
    }

    func compileText(
        _ text: String, isPhrase: Bool, comparison: SearchQuery.Operator, attributes: [String], exactText: Bool, isName: Bool
    ) -> Fragment {
        guard !text.contains("\\") else { return .alwaysCandidate }
        // Names are compared in the form each attribute stores (NAV-G006).
        let displayValue = isName ? FileNameCodec.display(fromPOSIX: text) : text
        func value(for attribute: String) -> String {
            guard isName else { return Self.escape(text) }
            return Self.escape(attribute == "kMDItemFSName" ? FileNameCodec.posix(fromDisplay: displayValue) : displayValue)
        }
        let flags = modifiers(words: false)
        let wordFlags = modifiers(words: true)
        func union(_ clause: (String, String) -> String) -> String {
            var parts = attributes.map { clause($0, value(for: $0)) }
            if isName, attributes.contains("kMDItemDisplayName"), displayValue != FileNameCodec.posix(fromDisplay: displayValue) {
                parts.append(clause("kMDItemDisplayName", Self.escape(FileNameCodec.posix(fromDisplay: displayValue))))
            }
            return parts.count == 1 ? "(" + parts[0] + ")" : "(" + parts.joined(separator: " || ") + ")"
        }
        let present = Fragment(text: union { attribute, _ in "\(attribute) == \"*\"" }, isExact: false)
        switch comparison {
        case .equal:
            return .clause(union { "\($0) == \"\($1)\"\(flags)" }, exact: exactText)
        case .startsWith:
            return .clause(union { "\($0) == \"\($1)*\"\(flags)" }, exact: exactText)
        case .endsWith:
            return .clause(union { "\($0) == \"*\($1)\"\(flags)" }, exact: exactText)
        case .contains:
            return .clause(union { "\($0) == \"*\($1)*\"\(flags)" }, exact: exactText)
        case .wordEqual:
            return .clause(union { "\($0) == \"\($1)\"\(wordFlags)" }, exact: exactText && !isPhrase)
        case .wordStartsWith:
            // A word starts with the value; phrases are verified (Spotlight matches their words).
            return .clause(union { "\($0) == \"\($1)*\"\(wordFlags)" }, exact: exactText && !isPhrase)
        case .wildcard:
            let segment = SearchQuery.Term(text).longestLiteralSegment
            guard !segment.isEmpty else { return present }
            return Fragment(text: union { attribute, _ in "\(attribute) == \"*\(Self.escape(isName && attribute == "kMDItemFSName" ? FileNameCodec.posix(fromDisplay: segment) : segment))*\"\(flags)" }, isExact: false)
        case .notEqual, .notContains, .less, .lessOrEqual, .greater, .greaterOrEqual:
            // Multi-valued semantics and string order are the evaluator's (items without a value never match).
            return present
        }
    }

    // MARK: - Literals

    /// Escapes a literal for a quoted query-string value: `"` and `*` get a backslash; `?` is
    /// literal in Spotlight.
    public static func escape(_ literal: String) -> String {
        var result = ""
        result.reserveCapacity(literal.count)
        for character in literal.precomposedStringWithCanonicalMapping {
            if character == "\"" || character == "*" { result.append("\\") }
            result.append(character)
        }
        return result
    }

    /// `$time.iso(2024-01-01T00:00:00Z)`; open ends compile to far bounds.
    static func timeLiteral(_ date: Date) -> String {
        let clamped = min(max(date, Date(timeIntervalSince1970: -62_135_596_800)), Date(timeIntervalSince1970: 253_402_300_799))
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return "$time.iso(\(formatter.string(from: clamped)))"
    }

    static func number(_ value: Double) -> String {
        if value == .infinity { return "1e300" }
        if value == -.infinity { return "-1e300" }
        if value.rounded() == value, abs(value) < 1e15 { return String(Int64(value)) }
        return String(value)
    }
}
