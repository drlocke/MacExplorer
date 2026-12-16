import ExplorerCore
import Foundation
import Synchronization

/// Matches terms and phrases against file contents in crawled scopes (SRCH-059, SRCH-066,
/// SRCH-072) and verifies content phrases of Spotlight candidates (SRCH-037).
///
/// Semantics, all on folded text (case, width and — unless diacritics are distinguished —
/// diacritics ignored, NFC):
/// - a bare term or `content:word` (word starts with) matches when a word of the contents
///   starts with the term,
/// - a phrase matches the words in sequence (white space collapsed, whole words),
/// - `~=` is a substring, `$=`/`=` a whole word, `~>` a word ending, `~` a DOS pattern over one
///   word; `~!` and `<>` hold when the positive form does not.
/// Files above the size limit (`search.contentFileSizeLimitMB`), unsupported or disabled
/// formats, dataless files and files whose extraction fails or times out never match.
public final class ContentMatcher: Sendable {
    /// Extracts the text of each format.
    public let extractor: TextExtractor
    /// Files larger than this are matched by name and properties only (SRCH-066).
    public let sizeLimit: Int64
    /// `search.distinguishDiacritics`.
    public let distinguishesDiacritics: Bool
    /// With a budget, phrases are verified for that many files only; later files pass
    /// unverified (SRCH-037: the first 500 results of a Spotlight search).
    private let phraseBudget: Mutex<Int?>
    private let cache = Mutex(TextCache())
    private let cacheLimit: Int

    struct TextCache {
        var entries: [String: (text: String, lastUse: UInt64)] = [:]
        var totalCharacters = 0
        var clock: UInt64 = 0
    }

    /// - Parameters:
    ///   - phraseVerificationLimit: `nil` verifies every phrase (crawled scopes); a number limits
    ///     the verification of Spotlight candidates.
    ///   - cacheLimit: the folded characters kept for files that several terms read.
    public init(
        extractor: TextExtractor = TextExtractor(), sizeLimit: Int64 = 100 * 1_048_576, distinguishesDiacritics: Bool = false,
        phraseVerificationLimit: Int? = nil, cacheLimit: Int = 16 * 1_048_576
    ) {
        self.extractor = extractor
        self.sizeLimit = sizeLimit
        self.distinguishesDiacritics = distinguishesDiacritics
        phraseBudget = Mutex(phraseVerificationLimit)
        self.cacheLimit = cacheLimit
    }

    /// The matcher of a search with these settings.
    public convenience init(settings: SearchSettings, phraseVerificationLimit: Int? = nil) {
        self.init(
            extractor: TextExtractor(settings: settings), sizeLimit: settings.contentFileSizeLimit,
            distinguishesDiacritics: settings.distinguishesDiacritics, phraseVerificationLimit: phraseVerificationLimit
        )
    }

    /// The closure form for `AQSEvaluator`.
    public var evaluatorMatcher: AQSEvaluator.ContentMatcher {
        { [self] item, query in matches(item, text: query.text, isPhrase: query.isPhrase, comparison: query.comparison) }
    }

    /// Whether the contents of an item can be searched at all.
    public func isSearchable(_ item: FileItem) -> Bool {
        guard item.archivePath == nil, !item.flags.contains(.dataless) else { return false }
        if let size = item.size, size > sizeLimit { return false }
        return extractor.extractor(for: item) != nil
    }

    /// Whether the contents of `item` satisfy a content query of the evaluator. Blocking; call
    /// it off the cooperative pool.
    public func matches(_ item: FileItem, _ query: AQSEvaluator.ContentQuery) -> Bool {
        matches(item, text: query.text, isPhrase: query.isPhrase, comparison: query.comparison)
    }

    /// Whether the contents of `item` satisfy `text` with `comparison` (a phrase: the words in
    /// sequence). Blocking; call it off the cooperative pool.
    public func matches(_ item: FileItem, text: String, isPhrase: Bool, comparison: SearchQuery.Operator) -> Bool {
        guard isSearchable(item) else { return false }
        if isPhrase, consumePhraseBudget() == false { return true }
        let needle = Self.normalizedNeedle(text, isPhrase: isPhrase, distinguishesDiacritics: distinguishesDiacritics)
        guard !needle.isEmpty else { return true }
        let test = Self.predicate(isPhrase: isPhrase, comparison: comparison, needle: needle)
        switch comparison {
        case .notContains, .notEqual:
            guard let found = search(item, needle: needle, isPhrase: isPhrase, test: test) else { return false }
            return !found
        case .less, .lessOrEqual, .greater, .greaterOrEqual:
            return false
        default:
            return search(item, needle: needle, isPhrase: isPhrase, test: test) ?? false
        }
    }

    /// Returns `false` when the budget is exhausted (the phrase passes unverified).
    private func consumePhraseBudget() -> Bool {
        phraseBudget.withLock { budget in
            guard let remaining = budget else { return true }
            guard remaining > 0 else { return false }
            budget = remaining - 1
            return true
        }
    }

    /// Scans the item: `true` found, `false` not found, `nil` unreadable. Small files are
    /// extracted completely and cached (several terms of one query read them once); large files
    /// are streamed and the scan stops at the first match.
    func search(_ item: FileItem, needle: String, isPhrase: Bool, test: @escaping (String) -> Bool) -> Bool? {
        let key = "\(SearchPaths.path(of: item.url))|\(item.dateModified?.timeIntervalSinceReferenceDate ?? 0)|\(item.size ?? -1)"
        if let cached = cachedText(key) { return test(cached) }
        let limit = cacheLimit / 4
        let isSmall = (item.size ?? Int64.max) <= Int64(limit)
        let distinguishesDiacritics = distinguishesDiacritics
        if isSmall {
            var collected = ""
            let result = extractor.scan(item, overlap: 0) { chunk in
                collected += chunk
                return false
            }
            switch result {
            case .completed, .stopped:
                let folded = SearchText.collapsingWhitespace(SearchText.fold(collected, distinguishesDiacritics: distinguishesDiacritics))
                storeText(key, folded)
                return test(folded)
            case .unsupported, .failed, .timedOut:
                return nil
            }
        }
        var found = false
        let overlap = needle.count * 2 + 16
        let result = extractor.scan(item, overlap: overlap) { chunk in
            let folded = SearchText.collapsingWhitespace(SearchText.fold(chunk, distinguishesDiacritics: distinguishesDiacritics))
            if test(folded) {
                found = true
                return true
            }
            return false
        }
        switch result {
        case .stopped: return found
        case .completed: return false
        case .unsupported, .failed, .timedOut: return found ? true : nil
        }
    }

    static func normalizedNeedle(_ text: String, isPhrase: Bool, distinguishesDiacritics: Bool) -> String {
        let folded = SearchText.fold(text, distinguishesDiacritics: distinguishesDiacritics)
        return SearchText.collapsingWhitespace(folded).trimmingCharacters(in: .whitespaces)
    }

    /// The test of one comparison on folded, whitespace-collapsed text.
    static func predicate(isPhrase: Bool, comparison: SearchQuery.Operator, needle: String) -> (String) -> Bool {
        if isPhrase {
            return { containsWord($0, needle) }
        }
        switch comparison {
        case .contains, .notContains:
            return { $0.contains(needle) }
        case .equal, .wordEqual, .notEqual:
            return { containsWord($0, needle) }
        case .endsWith:
            return { containsWordEnding($0, needle) }
        case .wildcard:
            let glob = SearchText.Glob(foldedPattern: needle)
            return { text in
                text.split(whereSeparator: { !SearchText.isWordCharacter($0) && $0 != "*" && $0 != "?" }).contains { glob.matches(String($0)) }
            }
        case .startsWith, .wordStartsWith, .less, .lessOrEqual, .greater, .greaterOrEqual:
            return { SearchText.containsWordPrefix($0, needle) }
        }
    }

    /// `needle` occurs with word boundaries on both sides.
    static func containsWord(_ haystack: String, _ needle: String) -> Bool {
        var searchRange = haystack.startIndex..<haystack.endIndex
        while let found = haystack.range(of: needle, options: [.literal], range: searchRange) {
            let startOK = found.lowerBound == haystack.startIndex || !SearchText.isWordCharacter(haystack[haystack.index(before: found.lowerBound)])
            let endOK = found.upperBound == haystack.endIndex || !SearchText.isWordCharacter(haystack[found.upperBound])
            if startOK && endOK { return true }
            guard found.lowerBound < haystack.endIndex else { break }
            searchRange = haystack.index(after: found.lowerBound)..<haystack.endIndex
        }
        return false
    }

    /// `needle` occurs at the end of a word.
    static func containsWordEnding(_ haystack: String, _ needle: String) -> Bool {
        var searchRange = haystack.startIndex..<haystack.endIndex
        while let found = haystack.range(of: needle, options: [.literal], range: searchRange) {
            if found.upperBound == haystack.endIndex || !SearchText.isWordCharacter(haystack[found.upperBound]) { return true }
            guard found.lowerBound < haystack.endIndex else { break }
            searchRange = haystack.index(after: found.lowerBound)..<haystack.endIndex
        }
        return false
    }

    // MARK: - Cache

    func cachedText(_ key: String) -> String? {
        cache.withLock { cache in
            guard let entry = cache.entries[key] else { return nil }
            cache.clock += 1
            cache.entries[key] = (entry.text, cache.clock)
            return entry.text
        }
    }

    func storeText(_ key: String, _ text: String) {
        let limit = cacheLimit
        cache.withLock { cache in
            cache.clock += 1
            if let old = cache.entries[key] { cache.totalCharacters -= old.text.count }
            cache.entries[key] = (text, cache.clock)
            cache.totalCharacters += text.count
            while cache.totalCharacters > limit, let oldest = cache.entries.min(by: { $0.value.lastUse < $1.value.lastUse }) {
                cache.totalCharacters -= oldest.value.text.count
                cache.entries.removeValue(forKey: oldest.key)
            }
        }
    }
}
