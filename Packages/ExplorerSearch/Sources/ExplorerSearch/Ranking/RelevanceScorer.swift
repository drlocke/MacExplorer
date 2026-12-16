import ExplorerCore
import Foundation

/// Scores results 0–1000 for the relevance order and the *Search ranking* column (SRCH-025,
/// Appendix C `searchRank`).
///
/// Per positive term: exact full-name match 1000 > exact name without extension 950 > name
/// prefix 800 > wildcard name match 700 > word prefix in the name 600 > substring in the name
/// 400 > property match (tags, title, authors …) 250 > content match 100–240 (blended with
/// Spotlight's content relevance) > fuzzy name match 60. A query with several terms averages the
/// term scores and adds a bonus of 25 when the terms occur in the typed order in the name.
/// Queries without terms (only restrictions) score 250. Ties are broken by Date modified
/// (newest first), then by name.
public struct RelevanceScorer: Sendable {
    /// The score tiers.
    public enum Tier {
        /// The full name equals the term.
        public static let exactName = 1_000
        /// The name without its extension equals the term.
        public static let exactStem = 950
        /// The name starts with the term.
        public static let namePrefix = 800
        /// The name matches a wildcard term.
        public static let wildcardName = 700
        /// A word of the name starts with the term.
        public static let wordPrefix = 600
        /// The name contains the term.
        public static let substring = 400
        /// Another property (tags, title, authors …) matches; also restriction-only queries.
        public static let property = 250
        /// The lowest content-match score.
        public static let contentBase = 100
        /// The span added to ``contentBase`` by Spotlight's content relevance.
        public static let contentRange = 140
        /// Only a fuzzy name match (SRCH-038).
        public static let fuzzy = 60
        /// Bonus when several terms occur in the typed order in the name.
        public static let orderBonus = 25
    }

    struct CompiledTerm: Sendable {
        let folded: String
        let glob: SearchText.Glob?
    }

    let terms: [CompiledTerm]
    let distinguishesDiacritics: Bool

    /// Compiles the positive terms of `query`.
    public init(query: SearchQuery, distinguishesDiacritics: Bool = false) {
        self.distinguishesDiacritics = distinguishesDiacritics
        terms = query.positiveTerms.compactMap { term in
            let display = FileNameCodec.display(fromPOSIX: term.text)
            let folded = SearchText.fold(display, distinguishesDiacritics: distinguishesDiacritics)
            guard !folded.isEmpty else { return nil }
            return CompiledTerm(folded: folded, glob: term.hasWildcards ? SearchText.Glob(foldedPattern: folded) : nil)
        }
    }

    /// The score of one result.
    public func score(_ item: FileItem, matchedIn: Set<AQSEvaluator.MatchedIn>, isFuzzy: Bool = false, contentRelevance: Double? = nil) -> Int {
        let contentScore = Tier.contentBase + Int(((contentRelevance ?? 0).clamped(to: 0...1) * Double(Tier.contentRange)).rounded())
        guard !terms.isEmpty else {
            if matchedIn == [.contents] { return contentScore }
            return Tier.property
        }
        let name = SearchText.fold(item.displayName, distinguishesDiacritics: distinguishesDiacritics)
        let stem = SearchText.fold(Self.stem(of: item), distinguishesDiacritics: distinguishesDiacritics)
        var total = 0
        var allExact = true
        for term in terms {
            let value = termScore(term, name: name, stem: stem, rawName: item.displayName, matchedIn: matchedIn, isFuzzy: isFuzzy, contentScore: contentScore)
            if value != Tier.exactName { allExact = false }
            total += value
        }
        var result = total / terms.count
        if allExact { return Tier.exactName }
        if terms.count > 1, Self.occursInOrder(terms.map(\.folded), in: name) { result += Tier.orderBonus }
        return min(result, Tier.exactName - 1)
    }

    func termScore(
        _ term: CompiledTerm, name: String, stem: String, rawName: String, matchedIn: Set<AQSEvaluator.MatchedIn>, isFuzzy: Bool, contentScore: Int
    ) -> Int {
        if let glob = term.glob {
            return glob.matches(name) ? Tier.wildcardName : fallback(matchedIn, isFuzzy: isFuzzy, contentScore: contentScore)
        }
        if name == term.folded { return Tier.exactName }
        if stem == term.folded { return Tier.exactStem }
        if name.hasPrefix(term.folded) { return Tier.namePrefix }
        if SearchText.hasWordPrefix(rawName, foldedValue: term.folded, distinguishesDiacritics: distinguishesDiacritics) { return Tier.wordPrefix }
        if name.contains(term.folded) { return Tier.substring }
        return fallback(matchedIn, isFuzzy: isFuzzy, contentScore: contentScore)
    }

    func fallback(_ matchedIn: Set<AQSEvaluator.MatchedIn>, isFuzzy: Bool, contentScore: Int) -> Int {
        if matchedIn.contains(.tags) || matchedIn.contains(.property) { return Tier.property }
        if matchedIn.contains(.contents) { return contentScore }
        if isFuzzy { return Tier.fuzzy }
        return Tier.fuzzy
    }

    static func stem(of item: FileItem) -> String {
        guard !item.isFolderLike else { return item.displayName }
        let ext = (item.displayName as NSString).pathExtension
        guard !ext.isEmpty, item.displayName.count > ext.count + 1 else { return item.displayName }
        return String(item.displayName.dropLast(ext.count + 1))
    }

    static func occursInOrder(_ terms: [String], in name: String) -> Bool {
        var searchStart = name.startIndex
        for term in terms {
            guard let range = name.range(of: term, range: searchStart..<name.endIndex) else { return false }
            searchStart = range.upperBound
        }
        return true
    }

    /// The relevance order: higher score first, then Date modified newest first, then name.
    public static func isOrderedBefore(_ lhs: SearchHit, _ rhs: SearchHit) -> Bool {
        if lhs.rank != rhs.rank { return lhs.rank > rhs.rank }
        let left = lhs.item.dateModified ?? .distantPast
        let right = rhs.item.dateModified ?? .distantPast
        if left != right { return left > right }
        return lhs.item.displayName.localizedStandardCompare(rhs.item.displayName) == .orderedAscending
    }

    /// Sorts hits into the relevance order.
    public static func sorted(_ hits: [SearchHit]) -> [SearchHit] {
        hits.sorted(by: isOrderedBefore)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
