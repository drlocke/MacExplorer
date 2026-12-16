import Foundation
import UniformTypeIdentifiers

/// Evaluates a ``SearchQuery`` against ``FileItem`` values (SRCH-034 … SRCH-052).
///
/// The crawler, archive search, tag views and in-memory refinement use the evaluator; Spotlight
/// scopes post-filter their candidates with it, so both paths return the same items.
///
/// Matching rules:
/// - Bare terms match the display name and the on-disk name (both in display form, so `AC:DC`
///   finds `AC/DC.txt`, NAV-G006), anywhere in the name or at word starts
///   (``Options/nameMatching``); title, authors, tags and keywords and the type text match at
///   word starts; contents match only through ``contentMatcher`` and
///   ``Options/matchesContentsForTerms``.
/// - Case, width and (unless ``Options/distinguishesDiacritics``) diacritics are ignored; both
///   sides are NFC-normalized.
/// - A term with `*` or `?` is an anchored DOS pattern over the whole name.
/// - Multi-valued properties match when at least one value satisfies a positive comparison;
///   `<>` and `~!` hold when no value satisfies the positive counterpart. Items without a value
///   never match a comparison (only `[]` finds them).
public struct AQSEvaluator: Sendable {
    /// `search.nameMatching`.
    public enum NameMatching: String, Hashable, Codable, Sendable, CaseIterable {
        /// Substring anywhere in the name (default).
        case anywhere
        /// Only at the start of words (Windows classic).
        case wordStart
    }

    /// The settings that influence matching.
    public struct Options: Hashable, Sendable {
        /// `search.nameMatching`: substring anywhere or word starts only.
        public var nameMatching: NameMatching
        /// `search.distinguishDiacritics`.
        public var distinguishesDiacritics: Bool
        /// `search.fuzzyNames` (SRCH-038).
        public var fuzzyNames: Bool
        /// `view.showFileNameExtensions`: with extensions hidden, `name:` does not see them.
        public var showsFileNameExtensions: Bool
        /// Bare terms also match contents through ``AQSEvaluator/contentMatcher`` (indexed scopes,
        /// *File Contents* on).
        public var matchesContentsForTerms: Bool
        /// *Calculate folder sizes*: folders with a known size match `size:`.
        public var calculatesFolderSizes: Bool

        /// Options; the defaults match anywhere, ignore diacritics and see file name extensions.
        public init(
            nameMatching: NameMatching = .anywhere,
            distinguishesDiacritics: Bool = false,
            fuzzyNames: Bool = false,
            showsFileNameExtensions: Bool = true,
            matchesContentsForTerms: Bool = false,
            calculatesFolderSizes: Bool = false
        ) {
            self.nameMatching = nameMatching
            self.distinguishesDiacritics = distinguishesDiacritics
            self.fuzzyNames = fuzzyNames
            self.showsFileNameExtensions = showsFileNameExtensions
            self.matchesContentsForTerms = matchesContentsForTerms
            self.calculatesFolderSizes = calculatesFolderSizes
        }
    }

    /// Where an item matched ("Matched in:", SRCH-099).
    public enum MatchedIn: String, Hashable, Codable, Sendable, CaseIterable {
        /// The display or on-disk name.
        case name
        /// A Finder tag or keyword.
        case tags
        /// The file contents.
        case contents
        /// Another property (title, authors, type …).
        case property

        /// "Name", "Tags", "Contents", "Property" / „Name“, „Tags“, „Inhalt“, „Eigenschaft“.
        public var localizedName: String {
            switch self {
            case .name: loc("aqs.matchedIn.name")
            case .tags: loc("aqs.matchedIn.tags")
            case .contents: loc("aqs.matchedIn.contents")
            case .property: loc("aqs.matchedIn.property")
            }
        }
    }

    /// The outcome for one item.
    public struct Evaluation: Hashable, Sendable {
        /// Whether the item matches the query.
        public var matches: Bool
        /// The item matched only through fuzzy name matching (ranks below exact hits).
        public var isFuzzy: Bool
        /// Where the item matched ("Matched in:", SRCH-099).
        public var matchedIn: Set<MatchedIn>

        /// The result for an item that does not match.
        public static let noMatch = Evaluation(matches: false, isFuzzy: false, matchedIn: [])
    }

    /// A content restriction or term handed to the content matcher.
    public struct ContentQuery: Hashable, Sendable {
        /// The text to find in the contents.
        public var text: String
        /// Whether the text was written as a phrase (`"…"`).
        public var isPhrase: Bool
        /// How the contents are compared (contains, starts with …).
        public var comparison: SearchQuery.Operator
    }

    /// Checks file contents (ExplorerSearch `ContentMatcher`); `false` when unknown.
    public typealias ContentMatcher = @Sendable (FileItem, ContentQuery) -> Bool
    /// Computes the Windows kinds of an item (defaults to ``AQSKeywordTable/Kind/kinds(of:)``).
    public typealias KindResolver = @Sendable (FileItem) -> Set<AQSKeywordTable.Kind>

    /// The query being evaluated.
    public let query: SearchQuery
    /// The matching options.
    public var options: Options
    /// Checks contents; `nil` when contents cannot be searched in this scope.
    public var contentMatcher: ContentMatcher?
    /// Computes the kinds of an item for `kind:`.
    public var kindResolver: KindResolver
    let root: Node

    /// An evaluator; the kind resolver defaults to ``KindMap``'s classification (`Kind.kinds(of:)`).
    public init(
        query: SearchQuery,
        options: Options = Options(),
        contentMatcher: ContentMatcher? = nil,
        kindResolver: KindResolver? = nil
    ) {
        self.query = query
        self.options = options
        self.contentMatcher = contentMatcher
        self.kindResolver = kindResolver ?? { AQSKeywordTable.Kind.kinds(of: $0) }
        root = Node(query, options: options)
    }

    /// Whether the item matches.
    public func matches(_ item: FileItem) -> Bool {
        evaluate(item).matches
    }

    /// Whether the item matches, with fuzzy and "matched in" details.
    public func evaluate(_ item: FileItem) -> Evaluation {
        let context = ItemContext(item: item, evaluator: self)
        return evaluate(root, context)
    }

    /// A `@Sendable` predicate for streams and filters.
    public var predicate: @Sendable (FileItem) -> Bool {
        let evaluator = self
        return { evaluator.matches($0) }
    }

    /// The ranges of the positive name terms in a displayed name, for hit highlighting
    /// (SRCH-024). Ranges refer to `displayName`.
    public func nameHighlightRanges(in displayName: String) -> [Range<String.Index>] {
        var options: String.CompareOptions = [.caseInsensitive, .widthInsensitive]
        if !self.options.distinguishesDiacritics { options.insert(.diacriticInsensitive) }
        let starts = Set(Text.wordStarts(in: displayName))
        var ranges: [Range<String.Index>] = []
        for term in query.positiveTerms where !term.hasWildcards {
            let needle = FileNameCodec.display(fromPOSIX: term.text)
            guard !needle.isEmpty else { continue }
            var searchRange = displayName.startIndex..<displayName.endIndex
            while let found = displayName.range(of: needle, options: options, range: searchRange) {
                if term.isPhrase || self.options.nameMatching == .anywhere || starts.contains(found.lowerBound) {
                    ranges.append(found)
                }
                guard found.upperBound < displayName.endIndex else { break }
                searchRange = found.upperBound..<displayName.endIndex
            }
        }
        return ranges.sorted { $0.lowerBound < $1.lowerBound }
    }

    // MARK: - Evaluation

    func evaluate(_ node: Node, _ context: ItemContext) -> Evaluation {
        switch node {
        case .all:
            return Evaluation(matches: true, isFuzzy: false, matchedIn: [])
        case .nothing:
            return .noMatch
        case .and(let operands):
            var result = Evaluation(matches: true, isFuzzy: false, matchedIn: [])
            for operand in operands {
                let evaluation = evaluate(operand, context)
                guard evaluation.matches else { return .noMatch }
                result.isFuzzy = result.isFuzzy || evaluation.isFuzzy
                result.matchedIn.formUnion(evaluation.matchedIn)
            }
            return result
        case .or(let operands):
            var result = Evaluation.noMatch
            var exact = false
            for operand in operands {
                let evaluation = evaluate(operand, context)
                guard evaluation.matches else { continue }
                result.matches = true
                if !evaluation.isFuzzy { exact = true }
                result.matchedIn.formUnion(evaluation.matchedIn)
            }
            result.isFuzzy = result.matches && !exact
            return result
        case .not(let operand):
            return evaluate(operand, context).matches ? .noMatch : Evaluation(matches: true, isFuzzy: false, matchedIn: [])
        case .term(let term):
            return evaluateTerm(term, context)
        case .restriction(let restriction):
            return evaluateRestriction(restriction, context)
        }
    }

    // MARK: Terms (SRCH-034 … SRCH-038)

    func evaluateTerm(_ term: CompiledTerm, _ context: ItemContext) -> Evaluation {
        let names = context.names
        if let glob = term.glob {
            let matched = names.contains { glob.matches(Text.fold($0, distinguishesDiacritics: options.distinguishesDiacritics)) }
            return matched ? Evaluation(matches: true, isFuzzy: false, matchedIn: [.name]) : .noMatch
        }
        guard !term.foldedName.isEmpty else { return Evaluation(matches: true, isFuzzy: false, matchedIn: []) }
        var matchedIn: Set<MatchedIn> = []
        let nameMatches = names.contains { name in
            if term.isPhrase || options.nameMatching == .anywhere {
                return Text.fold(name, distinguishesDiacritics: options.distinguishesDiacritics).contains(term.foldedName)
            }
            return Text.hasWordPrefix(name, term.foldedName, distinguishesDiacritics: options.distinguishesDiacritics)
        }
        if nameMatches { matchedIn.insert(.name) }

        let tagValues = context.strings(for: [.tags, .keywords])
        if tagValues.contains(where: { Text.hasWordPrefix($0, term.folded, distinguishesDiacritics: options.distinguishesDiacritics) }) {
            matchedIn.insert(.tags)
        }
        let propertyValues = context.strings(for: [.title, .authors]) + [context.item.typeDescription]
        if propertyValues.contains(where: { Text.hasWordPrefix($0, term.folded, distinguishesDiacritics: options.distinguishesDiacritics) }) {
            matchedIn.insert(.property)
        }
        if options.matchesContentsForTerms, let contentMatcher,
           contentMatcher(context.item, ContentQuery(text: term.term.text, isPhrase: term.isPhrase, comparison: term.isPhrase ? .contains : .wordStartsWith)) {
            matchedIn.insert(.contents)
        }
        if !matchedIn.isEmpty { return Evaluation(matches: true, isFuzzy: false, matchedIn: matchedIn) }

        if options.fuzzyNames, !term.isPhrase, term.foldedName.count >= 5 {
            let fuzzy = names.contains { name in
                Text.words(of: name, distinguishesDiacritics: options.distinguishesDiacritics).contains { Text.isWithinOneEdit($0, term.foldedName) }
            }
            if fuzzy { return Evaluation(matches: true, isFuzzy: true, matchedIn: [.name]) }
        }
        return .noMatch
    }
}
