import ExplorerCore
import ExplorerSearch
import Foundation

// MARK: - Highlighter

/// The hit highlighting of one search (SRCH-024): the name ranges come from the same evaluator
/// that matched the hits (``AQSEvaluator/nameHighlightRanges(in:)``), the snippet needles from
/// the query's positive terms (when bare terms search contents) and its `content:` restrictions.
public nonisolated struct SearchHighlighter: Sendable {
    /// The evaluator of the search's query.
    public let evaluator: AQSEvaluator
    /// The texts a content snippet is looked up for, in query order (empty: no snippets).
    public let contentNeedles: [String]

    /// A highlighter for a parsed query.
    public init(query: SearchQuery, options: AQSEvaluator.Options, matchesContentsForTerms: Bool) {
        evaluator = AQSEvaluator(query: query, options: options)
        var needles: [String] = []
        Self.collectNeedles(of: query, termsSearchContents: matchesContentsForTerms, into: &needles)
        var seen = Set<String>()
        contentNeedles = needles.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// A highlighter for a search as the engine runs it (the same parse and options).
    public init(request: SearchRequest, runner: any SearchRunning, settings: AppSettings) {
        let matcher = runner.matcher(for: request, settings: SearchSettings(settings), query: nil)
        self.init(query: matcher.query, options: matcher.evaluatorOptions, matchesContentsForTerms: matcher.matchesContentsForTerms)
    }

    /// The ranges of the matched name terms in a displayed name.
    public func nameRanges(in displayName: String) -> [Range<String.Index>] {
        evaluator.nameHighlightRanges(in: displayName)
    }

    /// Whether content snippets exist for this search.
    public var hasSnippets: Bool { !contentNeedles.isEmpty }

    private static func collectNeedles(of query: SearchQuery, termsSearchContents: Bool, into needles: inout [String]) {
        switch query {
        case .and(let operands), .or(let operands):
            for operand in operands { collectNeedles(of: operand, termsSearchContents: termsSearchContents, into: &needles) }
        case .term(let term):
            guard termsSearchContents else { return }
            needles.append(term.hasWildcards ? term.longestLiteralSegment : term.text)
        case .restriction(let restriction):
            guard restriction.property == .content, restriction.comparison != .notEqual, restriction.comparison != .notContains,
                  case .text(let text, _) = restriction.value else { return }
            needles.append(text)
        case .not, .all, .nothing:
            return
        }
    }
}

// MARK: - Snippets

/// One line of file contents around the first content hit (the Content layout's snippet line,
/// VIEW-009, SRCH-024).
public nonisolated struct ContentSnippet: Hashable, Sendable {
    /// The characters kept on each side of the hit.
    public static let defaultRadius = 60

    /// The text: whitespace collapsed to single spaces, "…" where it was cut.
    public var text: String
    /// The hit ranges inside ``text``.
    public var highlights: [Range<String.Index>]

    /// A snippet.
    public init(text: String, highlights: [Range<String.Index>]) {
        self.text = text
        self.highlights = highlights
    }

    /// The hit ranges as `NSRange`s of ``text`` (attributed strings).
    public var highlightNSRanges: [NSRange] { highlights.map { NSRange($0, in: text) } }

    /// The snippet around the earliest occurrence of any needle in `contents`: case-, width-
    /// and (unless `distinguishesDiacritics`) diacritic-insensitive; `radius` characters before
    /// and twice that after, cut at word boundaries. `nil` when no needle occurs.
    public static func make(from contents: String, needles: [String], radius: Int = defaultRadius, distinguishesDiacritics: Bool = false) -> ContentSnippet? {
        let options = compareOptions(distinguishesDiacritics: distinguishesDiacritics)
        var earliest: Range<String.Index>?
        for needle in needles where !needle.isEmpty {
            guard let found = contents.range(of: needle, options: options) else { continue }
            if earliest.map({ found.lowerBound < $0.lowerBound }) ?? true { earliest = found }
        }
        guard let hit = earliest else { return nil }
        var start = contents.index(hit.lowerBound, offsetBy: -radius, limitedBy: contents.startIndex) ?? contents.startIndex
        var end = contents.index(hit.upperBound, offsetBy: radius * 2, limitedBy: contents.endIndex) ?? contents.endIndex
        // Cut at word boundaries (never inside the hit).
        if start > contents.startIndex, let space = contents[start..<hit.lowerBound].firstIndex(where: \.isWhitespace) {
            start = contents.index(after: space)
        }
        if end < contents.endIndex, let space = contents[hit.upperBound..<end].lastIndex(where: \.isWhitespace) {
            end = space
        }
        var text = collapsingWhitespace(String(contents[start..<end]))
        if start > contents.startIndex { text = "…" + text }
        if end < contents.endIndex { text += "…" }
        var highlights: [Range<String.Index>] = []
        for needle in needles where !needle.isEmpty {
            var searchRange = text.startIndex..<text.endIndex
            while let found = text.range(of: collapsingWhitespace(needle), options: options, range: searchRange) {
                highlights.append(found)
                guard found.upperBound < text.endIndex else { break }
                searchRange = found.upperBound..<text.endIndex
            }
        }
        highlights.sort { $0.lowerBound < $1.lowerBound }
        return ContentSnippet(text: text, highlights: highlights)
    }

    private static func compareOptions(distinguishesDiacritics: Bool) -> String.CompareOptions {
        var options: String.CompareOptions = [.caseInsensitive, .widthInsensitive]
        if !distinguishesDiacritics { options.insert(.diacriticInsensitive) }
        return options
    }

    private static func collapsingWhitespace(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }
}

/// Extracts content snippets of search hits (ExplorerSearch `TextExtractor`, SRCH-072): only the
/// formats the extractor supports, never downloading cloud-only files, bounded by its time limit.
public nonisolated protocol ContentSnippetExtracting: Sendable {
    /// The snippet around the first occurrence of a needle in the item's contents, `nil` for
    /// unsupported formats, unreadable files and files without an occurrence. Cancelling the
    /// calling task stops the extraction at the next chunk.
    func snippet(of item: FileItem, needles: [String], settings: SearchSettings) async -> ContentSnippet?
}

/// The production snippet extractor: `TextExtractor.scan` on a private serial queue (blocking
/// reads never run on the cooperative pool), stopped at the first chunk with a hit.
public nonisolated final class LiveContentSnippets: ContentSnippetExtracting {
    private let queue = DispatchQueue(label: "de.macexplorer.model.snippets", qos: .utility)

    /// An extractor.
    public init() {}

    public func snippet(of item: FileItem, needles: [String], settings: SearchSettings) async -> ContentSnippet? {
        guard !needles.isEmpty else { return nil }
        let extractor = TextExtractor(settings: settings)
        guard extractor.extractor(for: item) != nil else { return nil }
        let cancelled = CancellationFlag()
        let distinguishesDiacritics = settings.distinguishesDiacritics
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<ContentSnippet?, Never>) in
                queue.async {
                    var result: ContentSnippet?
                    _ = extractor.scan(item, cancellation: { cancelled.isSet }) { chunk in
                        result = ContentSnippet.make(from: chunk, needles: needles, distinguishesDiacritics: distinguishesDiacritics)
                        return result != nil
                    }
                    continuation.resume(returning: cancelled.isSet ? nil : result)
                }
            }
        } onCancel: {
            cancelled.set()
        }
    }
}

/// A thread-safe one-way flag.
nonisolated final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool { lock.withLock { value } }

    func set() { lock.withLock { value = true } }
}
