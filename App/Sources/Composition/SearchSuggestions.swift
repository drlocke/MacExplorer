import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerSearch
import Foundation

/// The file and tag suggestions of the search field (SRCH-088, SEARCH-G017): ChromeUI's
/// `SearchSuggestionProviding` over ExplorerSearch's `SuggestionProvider`.
///
/// - Files: the scope is the one a search from the tab would use (a running search keeps its
///   scope; otherwise the default scope of the tab's location). Whether Spotlight answers is the
///   search planner's decision for that scope, so non-indexed folders suggest from the items the
///   tab already listed and never start a crawl.
/// - Tags: the tag registry plus every tag in use, with Spotlight item counts (cached by the
///   provider for a minute).
/// - Values (SRCH-064): the authors, tags and kinds of the scope with their item counts, from
///   Spotlight's value lists when the planner answers the scope from the index; for other scopes
///   the field counts the items the tab listed.
///
/// Every query runs off the main actor; the suggestions are computed from values captured on it.
final class SpotlightSearchSuggestions: SearchSuggestionProviding {
    private weak var app: AppModel?
    private let provider: SuggestionProvider
    private let engine: SearchEngine
    private let spotlight: any SpotlightQuerying

    /// The Spotlight attributes of the properties whose values the search field suggests.
    static let valueListAttributes: [PropertyKey: String] = [.authors: "kMDItemAuthors", .tags: "kMDItemUserTags", .kind: "kMDItemKind", .type: "kMDItemKind"]
    /// The most values suggested.
    static let valueLimit = 20

    /// - Parameters:
    ///   - app: the model (settings, tag registry, search locations).
    ///   - spotlight: runs the suggestion and tag-count queries (tests inject a fake).
    ///   - volumes: the volumes the planner sees (`nil` = the mounted volumes).
    ///   - homeDirectory: abbreviated as `~` in parent paths.
    init(app: AppModel, spotlight: any SpotlightQuerying, volumes: (any SearchVolumeProviding)? = nil, homeDirectory: URL) {
        self.app = app
        provider = SuggestionProvider(spotlight: spotlight, homeDirectory: homeDirectory)
        engine = SearchEngine(dependencies: SearchEngine.Dependencies(spotlight: spotlight, volumes: volumes, homeDirectory: homeDirectory))
        self.spotlight = spotlight
    }

    func fileSuggestions(for text: String, in tab: TabModel) async -> [SearchFileSuggestion] {
        guard let app, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        let scope = Self.scope(of: tab, app: app)
        let settings = SearchSettings(app.settings)
        var options = SearchOptions(snapshotOf: app.settings)
        options.includesSubfolders = scope.includesSubfolders
        let request = SearchRequest(query: text, scope: scope.location, options: options)
        let plan = await engine.plan(request, settings: settings, locations: app.searchLocations())
        let usesSpotlight = plan.backends.contains(.spotlight)
        let loaded = tab.contents.snapshot.items
        let results = await provider.fileSuggestions(for: text, scope: scope, settings: settings, usesSpotlight: usesSpotlight, loadedItems: loaded)
        return results.map { suggestion in
            SearchFileSuggestion(url: suggestion.item.url, displayName: suggestion.item.displayName, parentPath: suggestion.parentPath,
                                 isFolder: suggestion.item.isFolderLike && suggestion.item.kind != .package,
                                 matchedRange: suggestion.highlightRanges.first)
        }
    }

    func tagSuggestions(for text: String) async -> [SearchTagSuggestion] {
        guard let app else { return [] }
        let registry = app.stores.tags.tagRefs
        return await provider.tagSuggestions(for: text, registry: registry).map { SearchTagSuggestion(tag: $0.tag, count: $0.count) }
    }

    func valueSuggestions(for key: PropertyKey, in tab: TabModel) async -> [SearchValueSuggestion]? {
        guard let app, let attribute = Self.valueListAttributes[key] else { return nil }
        let scope = Self.scope(of: tab, app: app)
        let settings = SearchSettings(app.settings)
        var options = SearchOptions(snapshotOf: app.settings)
        options.includesSubfolders = scope.includesSubfolders
        let plan = await engine.plan(SearchRequest(query: "", scope: scope.location, options: options), settings: settings, locations: app.searchLocations())
        let scopes = plan.subPlans(.spotlight).flatMap(\.spotlightScopes)
        // Scopes that Spotlight does not answer: the field counts the tab's own items.
        guard !scopes.isEmpty, plan.subPlans.allSatisfy({ $0.backend == .spotlight }) else { return nil }
        let request = SpotlightQueryRequest(predicate: .queryString("(\(attribute) == \"*\")"), scopes: scopes, attributes: [NSMetadataItemPathKey],
                                            limit: 1, valueListAttributes: [attribute])
        var counts: [String: Int] = [:]
        do {
            for try await event in spotlight.run(request, control: nil) {
                guard case .finishedGathering(let lists) = event else { continue }
                for entry in lists[attribute] ?? [] where !entry.value.isEmpty { counts[entry.value, default: 0] += entry.count }
            }
        } catch {
            Log.search.error("Value list of \(attribute, privacy: .public) failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return nil
        }
        return Self.suggestions(from: counts, limit: Self.valueLimit)
    }

    /// The suggestions of value counts: most frequent first, then by name; values with spaces
    /// quoted as the search grammar needs them.
    static func suggestions(from counts: [String: Int], limit: Int) -> [SearchValueSuggestion] {
        counts.sorted { lhs, rhs in
            lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key.localizedStandardCompare(rhs.key) == .orderedAscending
        }
        .prefix(limit)
        .map { SearchValueSuggestion(value: $0.key.contains(" ") ? "\"\($0.key)\"" : $0.key, count: $0.value) }
    }

    /// Clears the cached tag counts (Clear Search History, SRCH-086).
    func invalidateCaches() {
        provider.invalidateCaches()
    }

    /// The scope a search typed in the tab would use: a running search keeps its scope, other
    /// locations use `search.defaultScope` or the location itself with subfolders (SEARCH-G001).
    static func scope(of tab: TabModel, app: AppModel) -> SearchScope {
        if case .search(let request) = tab.location {
            return SearchScope(location: request.scope, includesSubfolders: request.options.includesSubfolders)
        }
        return app.addressContext(for: tab).defaultSearchScope ?? SearchScope(location: tab.location, includesSubfolders: true)
    }
}
