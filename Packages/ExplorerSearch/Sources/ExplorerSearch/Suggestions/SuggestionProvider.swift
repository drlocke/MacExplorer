import ExplorerCore
import Foundation
import Synchronization

/// The data of the search box drop-down (SRCH-088, SEARCH-G017, SRCH-084): file suggestions,
/// tag suggestions with item counts and the filtered recent searches.
///
/// - Files: in indexed scopes a Spotlight query for names with a word starting with the text
///   (`kMDItemFSName == "t*"cdw`), most recently used first, at most 8; in crawled scopes the
///   current folder's loaded items only (no crawl).
/// - Tags: up to 5 tags whose name, or whose colour name in the UI language or English, starts
///   with the text; counts from one cached value-list query (`kMDItemUserTags`) over This Mac.
/// - Recent searches: the history entries (from ExplorerStores) that start with the text at a
///   word start, at most 10.
public final class SuggestionProvider: Sendable {
    /// One file suggestion row.
    public struct FileSuggestion: Sendable, Hashable, Identifiable {
        /// The suggested file or folder.
        public var item: FileItem
        /// The matched ranges in `item.displayName`.
        public var highlightRanges: [Range<String.Index>]
        /// The parent folder path with `~` for the home folder.
        public var parentPath: String

        /// The item's identity.
        public var id: ItemID { item.id }
    }

    /// One tag suggestion row.
    public struct TagSuggestion: Sendable, Hashable, Identifiable {
        /// The suggested tag (registry spelling and colour when known).
        public var tag: TagRef
        /// The number of items with the tag on This Mac (Spotlight value list).
        public var count: Int

        /// The tag's normalized name.
        public var id: String { tag.normalizedName }
    }

    /// The maximum rows per section (open issue 13).
    public static let fileLimit = 8
    /// The maximum number of tag rows.
    public static let tagLimit = 5
    /// The maximum number of recent searches.
    public static let recentLimit = 10

    let spotlight: any SpotlightQuerying
    let homeDirectory: URL
    let tagCacheLifetime: Duration
    private let tagCounts = Mutex<(values: [String: Int], time: ContinuousClock.Instant)?>(nil)

    /// - Parameters:
    ///   - spotlight: runs the suggestion and tag-count queries.
    ///   - homeDirectory: abbreviated as `~` in parent paths.
    ///   - tagCacheLifetime: how long tag counts are reused.
    public init(
        spotlight: any SpotlightQuerying = MetadataQueryRunner(), homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
        tagCacheLifetime: Duration = .seconds(60)
    ) {
        self.spotlight = spotlight
        self.homeDirectory = homeDirectory
        self.tagCacheLifetime = tagCacheLifetime
    }

    /// Clears the cached tag counts (Clear Search History clears the suggestion caches, SRCH-086).
    public func invalidateCaches() {
        tagCounts.withLock { $0 = nil }
    }

    // MARK: - Files (SRCH-088)

    /// File suggestions for `text` in `scope`.
    ///
    /// - Parameters:
    ///   - usesSpotlight: whether the scope is indexed (the planner's decision for its root).
    ///   - loadedItems: the current folder's loaded items (crawled scopes).
    public func fileSuggestions(
        for text: String, scope: SearchScope, settings: SearchSettings, usesSpotlight: Bool, loadedItems: [FileItem] = [], limit: Int = SuggestionProvider.fileLimit
    ) async -> [FileSuggestion] {
        let term = text.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty, limit > 0 else { return [] }
        let folded = SearchText.fold(FileNameCodec.display(fromPOSIX: term), distinguishesDiacritics: settings.distinguishesDiacritics)
        let filter = ResultFilter(
            showsHiddenItems: settings.showsHiddenItems, includesSystemFiles: true, homeDirectory: homeDirectory,
            roots: Self.roots(of: scope), directChildrenOnly: !scope.includesSubfolders && Self.roots(of: scope).count == 1
        )
        var items: [FileItem] = []
        if usesSpotlight, let scopes = Self.spotlightScopes(for: scope) {
            let request = Self.fileRequest(for: term, scopes: scopes, settings: settings, limit: limit * 3)
            do {
                for try await event in spotlight.run(request, control: nil) {
                    guard case .results(let results) = event else { continue }
                    items += results.map { SpotlightItemFactory.item(from: $0) }
                }
            } catch {
                Log.search.error("File suggestions failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
            let folderRoots: [String]? = if case .folder(let url) = scope.location { [SearchPaths.path(of: url)] } else { nil }
            items = items.filter { item in
                if let folderRoots, !folderRoots.contains(where: { SearchPaths.isPath(SearchPaths.path(of: item.url), inside: $0) }) { return false }
                return filter.accepts(item) && SearchText.hasWordPrefix(item.displayName, foldedValue: folded, distinguishesDiacritics: settings.distinguishesDiacritics)
            }
        } else {
            items = loadedItems
                .filter { filter.showsHiddenItems || !ResultFilter.isHidden($0) }
                .filter { SearchText.hasWordPrefix($0.displayName, foldedValue: folded, distinguishesDiacritics: settings.distinguishesDiacritics) }
                .sorted { ($0.dateAccessed ?? $0.dateModified ?? .distantPast) > ($1.dateAccessed ?? $1.dateModified ?? .distantPast) }
        }
        var seen = Set<ItemID>()
        let highlighter = AQSEvaluator(query: .term(SearchQuery.Term(term)), options: AQSEvaluator.Options(nameMatching: .wordStart, distinguishesDiacritics: settings.distinguishesDiacritics))
        let context = PropertyValueContext(homeDirectory: homeDirectory)
        return items.filter { seen.insert($0.id).inserted }.prefix(limit).map { item in
            FileSuggestion(
                item: item, highlightRanges: highlighter.nameHighlightRanges(in: item.displayName),
                parentPath: context.abbreviatingHome(item.url.deletingLastPathComponent().path(percentEncoded: false).trimmingTrailingSlash)
            )
        }
    }

    /// The Spotlight request of file suggestions: names with a word starting with the text,
    /// newest use first. Hidden items are filtered from the results (the index cannot be asked
    /// for `kMDItemFSInvisible`, see ``SpotlightQueryCompiler``).
    public static func fileRequest(for text: String, scopes: [SpotlightScope], settings: SearchSettings, limit: Int) -> SpotlightQueryRequest {
        let display = FileNameCodec.display(fromPOSIX: text)
        let flags = settings.distinguishesDiacritics ? "cw" : "cdw"
        let clause =
            "(kMDItemFSName == \"\(SpotlightQueryCompiler.escape(FileNameCodec.posix(fromDisplay: display)))*\"\(flags) || kMDItemDisplayName == \"\(SpotlightQueryCompiler.escape(display))*\"\(flags))"
        return SpotlightQueryRequest(
            predicate: .queryString(clause), scopes: scopes, attributes: SpotlightItemFactory.baseAttributes,
            sortAttribute: "kMDItemLastUsedDate", sortAscending: false, limit: limit
        )
    }

    static func roots(of scope: SearchScope) -> [URL] {
        if case .folder(let url) = scope.location { return [url] }
        if case .storage(let view) = scope.location { return [view.folder] }
        return [URL(fileURLWithPath: "/", isDirectory: true)]
    }

    static func spotlightScopes(for scope: SearchScope) -> [SpotlightScope]? {
        switch scope.location {
        case .folder(let url): [.folder(url)]
        case .storage(let view): [.folder(view.folder)]
        case .thisMac: [.localComputer]
        case .home, .search, .library, .special, .gallery, .tag: [.indexedLocalComputer]
        case .network: [.indexedNetwork]
        case .trash, .archive, .networkHost, .libraries, .allTags, .device, .comparison, .servers: nil
        }
    }

    // MARK: - Tags (SEARCH-G017)

    /// Tag suggestions for `text`: registry tags and tags in use whose name or colour name
    /// starts with the text, most used first.
    public func tagSuggestions(for text: String, registry: [TagRef], limit: Int = SuggestionProvider.tagLimit) async -> [TagSuggestion] {
        let prefix = text.trimmingCharacters(in: .whitespaces)
        guard !prefix.isEmpty, limit > 0 else { return [] }
        let counts = await tagValueCounts()
        var candidates: [String: TagRef] = [:]
        for tag in registry { candidates[tag.normalizedName] = tag }
        for name in counts.keys where candidates[TagRef(name: name).normalizedName] == nil {
            candidates[TagRef(name: name).normalizedName] = TagRef(name: name)
        }
        var countsByName: [String: Int] = [:]
        for (name, count) in counts { countsByName[TagRef(name: name).normalizedName, default: 0] += count }
        var suggestions: [TagSuggestion] = []
        for tag in candidates.values where Self.tag(tag, matchesPrefix: prefix) {
            suggestions.append(TagSuggestion(tag: tag, count: countsByName[tag.normalizedName] ?? 0))
        }
        suggestions.sort { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.tag.name.localizedStandardCompare(rhs.tag.name) == .orderedAscending
        }
        return Array(suggestions.prefix(limit))
    }

    /// Whether a tag's name, or its colour name in the UI language or English, starts with the
    /// prefix (case- and normalization-insensitive).
    public static func tag(_ tag: TagRef, matchesPrefix prefix: String) -> Bool {
        let folded = TagRef(name: prefix).normalizedName
        if tag.normalizedName.hasPrefix(folded) { return true }
        let colorNames = [TagMatcher.colorName(for: tag.color), TagMatcher.colorName(for: tag.color, language: "en")].compactMap { $0 }
        return colorNames.contains { TagRef(name: $0).normalizedName.hasPrefix(folded) }
    }

    /// The item counts of every tag in use (cached for the lifetime).
    func tagValueCounts() async -> [String: Int] {
        let lifetime = tagCacheLifetime
        if let cached = tagCounts.withLock({ $0 }), ContinuousClock.now - cached.time < lifetime { return cached.values }
        let request = SpotlightQueryRequest(
            predicate: .queryString(#"(kMDItemUserTags == "*")"#), scopes: [.localComputer], attributes: [NSMetadataItemPathKey],
            limit: 1, valueListAttributes: ["kMDItemUserTags"]
        )
        var values: [String: Int] = [:]
        do {
            for try await event in spotlight.run(request, control: nil) {
                guard case .finishedGathering(let lists) = event else { continue }
                for entry in lists["kMDItemUserTags"] ?? [] { values[entry.value, default: 0] += entry.count }
            }
        } catch {
            Log.search.error("Tag value list failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
        let snapshot = values
        tagCounts.withLock { $0 = (snapshot, ContinuousClock.now) }
        return values
    }

    // MARK: - Recent searches (SRCH-084)

    /// The history entries shown for the text: all (up to `limit`) for an empty box, otherwise
    /// those with a word starting with the text; case-insensitive duplicates merged.
    public static func recentSearches(_ history: [String], matching text: String, limit: Int = SuggestionProvider.recentLimit) -> [String] {
        let prefix = SearchText.fold(text.trimmingCharacters(in: .whitespaces))
        var seen = Set<String>()
        var result: [String] = []
        for entry in history {
            let key = SearchText.fold(entry)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            if !prefix.isEmpty, !SearchText.hasWordPrefix(entry, foldedValue: prefix) { continue }
            result.append(entry)
            if result.count >= limit { break }
        }
        return result
    }
}

extension String {
    var trimmingTrailingSlash: String {
        count > 1 && hasSuffix("/") ? String(dropLast()) : self
    }
}
