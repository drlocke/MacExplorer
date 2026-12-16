import ExplorerCore
import Foundation

/// A search compiled for in-memory evaluation: the query, the evaluator options of the search's
/// settings, the result filter rules and the relevance scorer.
///
/// The backends use it for every candidate; the model uses it to re-evaluate items reported by
/// file-system watchers of crawled roots (SRCH-028), to filter shown results in memory when a
/// refinement extends the query (SRCH-107) and to re-filter results when hidden items are
/// toggled (SRCH-031).
public struct SearchMatcher: Sendable {
    /// The parsed query (without the scope's implicit filter).
    public let query: SearchQuery
    /// A condition every result must also meet (the Gallery's photos and videos, SRCH-018).
    public let implicitFilter: SearchQuery?
    /// The settings snapshot of the search.
    public let settings: SearchSettings
    /// Bare terms also match contents (indexed scopes; crawled scopes with *File Contents*).
    public let matchesContentsForTerms: Bool
    /// Scores the hits (SRCH-025).
    public let scorer: RelevanceScorer
    let contentMatcher: ContentMatcher?

    /// Creates a matcher; `contentMatcher` answers content checks (crawled scopes).
    public init(
        query: SearchQuery, settings: SearchSettings, matchesContentsForTerms: Bool = false, implicitFilter: SearchQuery? = nil,
        contentMatcher: ContentMatcher? = nil
    ) {
        self.query = query
        self.settings = settings
        self.matchesContentsForTerms = matchesContentsForTerms
        self.implicitFilter = implicitFilter
        self.contentMatcher = contentMatcher
        scorer = RelevanceScorer(query: query, distinguishesDiacritics: settings.distinguishesDiacritics)
    }

    /// The evaluator options of this search.
    public var evaluatorOptions: AQSEvaluator.Options {
        settings.evaluatorOptions(matchesContentsForTerms: matchesContentsForTerms)
    }

    /// The properties the query reads that ``MetadataProvider`` loads (T2/T3 extended properties),
    /// including the ones the evaluator derives values from (`orientation:portrait` compares the
    /// dimensions, SRCH-061).
    public var metadataKeys: Set<PropertyKey> {
        var keys = query.evaluatedProperties
        if let implicitFilter { keys.formUnion(implicitFilter.evaluatedProperties) }
        return keys.filter(PropertyRegistry.isProvided)
    }

    /// Whether the query or the implicit filter compares the owner (SRCH-060): crawled listings
    /// carry no owner, so the crawler reads it for the candidates (one `lstat` each).
    public var readsOwner: Bool {
        query.evaluatedProperties.contains(.owner) || implicitFilter?.evaluatedProperties.contains(.owner) == true
    }

    /// Whether the query or the implicit filter restricts Finder tags, so crawled directory reads
    /// must deliver the tags (``DirectoryEnumerationOptions/includesTags``).
    public var readsTags: Bool {
        query.referencedProperties.contains(.tags) || implicitFilter?.referencedProperties.contains(.tags) == true
    }

    /// Evaluates an item (blocking when contents are searched). Returns `nil` when it does not match.
    public func hit(for item: FileItem, source: SearchSource, contentRelevance: Double? = nil) -> SearchHit? {
        if let implicitFilter, !AQSEvaluator(query: implicitFilter, options: evaluatorOptions).matches(item) { return nil }
        let evaluator = AQSEvaluator(query: query, options: evaluatorOptions, contentMatcher: contentMatcher?.evaluatorMatcher)
        let evaluation = evaluator.evaluate(item)
        guard evaluation.matches else { return nil }
        return makeHit(item, source: source, matchedIn: evaluation.matchedIn, isFuzzy: evaluation.isFuzzy, contentRelevance: contentRelevance)
    }

    /// A hit for an item another component already matched (Spotlight), with its explanation.
    func makeHit(_ item: FileItem, source: SearchSource, matchedIn: Set<AQSEvaluator.MatchedIn>, isFuzzy: Bool, contentRelevance: Double?) -> SearchHit {
        var item = item
        let rank = scorer.score(item, matchedIn: matchedIn, isFuzzy: isFuzzy, contentRelevance: contentRelevance)
        item.extra[.searchRank] = .integer(Int64(rank))
        return SearchHit(item: item, sources: [source], matchedIn: matchedIn, isFuzzy: isFuzzy, rank: rank, contentRelevance: contentRelevance)
    }

    /// Whether an item passes the conjuncts that need neither contents nor extended metadata
    /// (the cheap first stage of the crawler, before metadata is loaded).
    func passesCheapConjuncts(_ item: FileItem) -> Bool {
        let cheap = query.conjuncts.filter { !Self.isExpensive($0, contentsForTerms: matchesContentsForTerms) }
        guard !cheap.isEmpty else { return true }
        var options = evaluatorOptions
        options.matchesContentsForTerms = false
        return AQSEvaluator(query: cheap.count == 1 ? cheap[0] : .and(cheap), options: options).matches(item)
    }

    /// Whether a query part needs contents or T2/T3 metadata to be evaluated.
    static func isExpensive(_ query: SearchQuery, contentsForTerms: Bool) -> Bool {
        if query.restrictsContents { return true }
        if !query.referencedProperties.filter(PropertyRegistry.isProvided).isEmpty { return true }
        if contentsForTerms, containsTerms(query) { return true }
        return false
    }

    static func containsTerms(_ query: SearchQuery) -> Bool {
        switch query {
        case .term: true
        case .and(let operands), .or(let operands): operands.contains(where: containsTerms)
        case .not(let operand): containsTerms(operand)
        case .restriction, .all, .nothing: false
        }
    }

    /// Whether content checks appear only in positive positions (then a match found without
    /// contents is final and extraction can be skipped).
    static func contentIsMonotone(_ query: SearchQuery, negated: Bool = false) -> Bool {
        switch query {
        case .and(let operands), .or(let operands):
            return operands.allSatisfy { contentIsMonotone($0, negated: negated) }
        case .not(let operand):
            return contentIsMonotone(operand, negated: !negated)
        case .term:
            return !negated
        case .restriction(let restriction):
            guard restriction.property == .content else { return true }
            return !negated && restriction.comparison != .notContains && restriction.comparison != .notEqual
        case .all, .nothing:
            return true
        }
    }

    /// Explains why Spotlight returned an item ("Matched in", SRCH-099): the parts that match
    /// locally, plus Contents for `content:` restrictions and for terms that match nothing else.
    func explainSpotlightMatch(_ item: FileItem) -> (matchedIn: Set<AQSEvaluator.MatchedIn>, isFuzzy: Bool) {
        var options = evaluatorOptions
        options.matchesContentsForTerms = false
        let evaluation = AQSEvaluator(query: query, options: options).evaluate(item)
        var matchedIn = evaluation.matchedIn
        if query.restrictsContents { matchedIn.insert(.contents) }
        for term in query.positiveTerms where !term.hasWildcards {
            let local = AQSEvaluator(query: .term(term), options: options).evaluate(item)
            if !local.matches || local.matchedIn.isEmpty { matchedIn.insert(.contents) }
        }
        return (matchedIn, evaluation.matches && evaluation.isFuzzy)
    }
}
