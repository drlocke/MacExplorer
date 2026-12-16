import ExplorerCore
import Foundation

/// A search saved with Save Search… (SRCH-089) or a saved tag view (SEARCH-G016).
public struct SavedSearch: Hashable, Sendable {
    /// The query in Advanced Query Syntax, the scope and the options.
    public var request: SearchRequest
    /// The tag of a saved tag view (it reopens as a tag view with title and colour dot).
    public var tag: TagRef?
    /// The results view (layout, icon size, columns, sort, grouping).
    public var view: ViewSettings.Preset?
    /// The compiled Spotlight query string that Finder runs (`RawQuery`). Crawler-only parts of
    /// the query stay in the MacExplorer keys; Finder shows the Spotlight part only.
    public var rawQuery: String
    /// The Spotlight scopes (`kMDQueryScopeComputer`, `kMDQueryScopeHome` or folder paths).
    public var searchScopes: [String]

    public init(request: SearchRequest, tag: TagRef? = nil, view: ViewSettings.Preset? = nil, rawQuery: String, searchScopes: [String]? = nil) {
        self.request = request
        self.tag = tag
        self.view = view
        self.rawQuery = rawQuery
        self.searchScopes = searchScopes ?? Self.spotlightScopes(for: SearchScope(request))
    }

    /// `kMDQueryScopeComputer` (This Mac, tag views).
    public static let computerScope = "kMDQueryScopeComputer"
    /// `kMDQueryScopeHome`.
    public static let homeScope = "kMDQueryScopeHome"

    /// The Finder-compatible Spotlight scopes of a search scope.
    public static func spotlightScopes(for scope: SearchScope) -> [String] {
        switch scope.location {
        case .folder(let url): [url.standardizedFileURL.path]
        case .home: [homeScope]
        default: [computerScope]
        }
    }

    /// A saved tag view (SEARCH-G016): `RawQuery` = tag membership (plus the legacy colour-label
    /// clause where SEARCH-G013 rule 1 applies) AND the hygiene clauses (no Mail messages,
    /// contacts or chat transcripts), escaped per SEARCH-G013 rule 5. Names with `*` or `?`
    /// cannot be expressed exactly; Finder then gets a best-effort query and MacExplorer uses
    /// `MacExplorerTag`.
    ///
    /// The query has no `kMDItemFSInvisible` clause: on macOS 27 any comparison of that attribute
    /// empties the whole raw query, so a saved tag view would show nothing; hidden items are
    /// filtered after the query, like every Spotlight result of MacExplorer. For the same reason raw
    /// queries never use `kMDItemFSName == "*"` as match-all or positive `kMDItemPath`
    /// comparisons.
    public static func tagView(_ tag: TagRef, view: ViewSettings.Preset? = nil) -> SavedSearch {
        var membership = TagMatcher.savedSearchQuery(for: tag) ?? bestEffortTagQuery(for: tag)
        if TagMatcher.usesLegacyLabelClause(tag) {
            membership = "(\(membership)) || ((_kMDItemFinderLabel == \(tag.color.rawValue)) && (kMDItemUserTags != \"*\"))"
        }
        let hygiene = "(kMDItemContentType != \"com.apple.mail.emlx\") && (kMDItemContentType != \"com.apple.addressbook.person\") && (kMDItemContentType != \"com.apple.ichat.ichat\")"
        let request = SearchScope(location: .tag(tag)).request(query: "")
        return SavedSearch(request: request, tag: tag, view: view, rawQuery: "(\(membership)) && \(hygiene)", searchScopes: [computerScope])
    }

    /// The former signature: the query no longer depends on whether hidden items are shown
    /// (see ``tagView(_:view:)``), so `showsHiddenItems` has no effect.
    @available(*, deprecated, renamed: "tagView(_:view:)", message: "Hidden items are filtered after the query; drop the argument.")
    public static func tagView(_ tag: TagRef, view: ViewSettings.Preset? = nil, showsHiddenItems: Bool) -> SavedSearch {
        tagView(tag, view: view)
    }

    private static func bestEffortTagQuery(for tag: TagRef) -> String {
        var escaped = ""
        for character in tag.name.precomposedStringWithCanonicalMapping {
            if character == "\"" || character == "\\" { escaped.append("\\") }
            escaped.append(character)
        }
        return "kMDItemUserTags == \"\(escaped)\"c"
    }

    /// The location the saved search opens (a tag view or search results).
    public var location: Location {
        if let tag, request.query.isEmpty { return .tag(tag) }
        return .search(request)
    }
}

/// A Finder-created Smart Folder without MacExplorer keys: MacExplorer runs its `RawQuery`
/// directly and shows it read-only (SRCH-091).
public struct FinderSmartFolder: Hashable, Sendable {
    /// The Spotlight query string.
    public var rawQuery: String
    /// The Spotlight scopes.
    public var searchScopes: [String]
    /// The file name without extension.
    public var name: String
}

/// What a `.savedSearch` file contains.
public enum SavedSearchContent: Hashable, Sendable {
    /// A search saved by MacExplorer (query, scope, options and view restore exactly).
    case macExplorer(SavedSearch)
    /// A Finder Smart Folder.
    case finder(FinderSmartFolder)
}

/// Reads and writes Finder-compatible `.savedSearch` files (SRCH-089, SRCH-091, SEARCH-G016).
///
/// Files go to `~/Library/Saved Searches` (Finder's Smart Folder location; injectable). The
/// property list has Finder's keys (`CompatibleVersion`, `RawQuery`, `RawQueryDict {FinderFilesOnly,
/// RawQuery, SearchScopes, UserFilesOnly}`, `SearchCriteria`, `ViewSettings`) plus MacExplorer's
/// (`MacExplorerAQS`, `MacExplorerScope`, `MacExplorerOptions`, `MacExplorerView`,
/// `MacExplorerTag`), so Finder opens the file as a Smart Folder and MacExplorer restores the
/// search exactly.
public final class SavedSearchStore: Sendable {
    /// The file extension.
    public static let fileExtension = "savedSearch"

    /// The folder new saved searches go to.
    public let directory: URL
    private let worker = BlockingWorker(label: "de.macexplorer.stores.savedSearches")
    private let broadcaster = ChangeBroadcaster<[URL]>()

    /// A store writing to `directory` (default: `~/Library/Saved Searches` of the environment's
    /// home folder).
    public init(environment: StoreEnvironment, directory: URL? = nil) {
        self.directory = (directory ?? environment.homeDirectory.appendingPathComponent("Library/Saved Searches", isDirectory: true)).standardizedFileURL
    }

    // MARK: Names

    /// The suggested file name of Save Search… (SRCH-089): the query text, or the tag name of a
    /// tag view ("Rot.savedSearch"), with characters that cannot be part of a file name
    /// replaced; an empty query gives "Search" / „Suche“.
    public static func suggestedFileName(for search: SavedSearch) -> String {
        let base: String
        if let tag = search.tag, search.request.query.isEmpty {
            base = tag.name
        } else {
            base = search.request.query
        }
        var cleaned = base.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        if cleaned.isEmpty { cleaned = loc("savedSearch.defaultName") }
        if cleaned.count > 200 { cleaned = String(cleaned.prefix(200)) }
        return cleaned + "." + fileExtension
    }

    /// The URL Save Search… proposes in ``directory``.
    public func suggestedURL(for search: SavedSearch) -> URL {
        directory.appendingPathComponent(Self.suggestedFileName(for: search), isDirectory: false) // posix-name: "/" and ":" replaced
    }

    // MARK: Writing

    /// Writes `search` to `url` (atomically) and sets the Finder tags entered in the save panel.
    public func write(_ search: SavedSearch, to url: URL, tags: [String] = []) async throws {
        let data = try Self.encode(search)
        try await worker.runThrowing {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: [.atomic])
                if !tags.isEmpty {
                    var target = url
                    var values = URLResourceValues()
                    values.tagNames = tags
                    try target.setResourceValues(values)
                }
            } catch {
                throw ExplorerError(error, url: url)
            }
        }
        broadcaster.yield([url])
    }

    /// The property list of a saved search.
    public static func encode(_ search: SavedSearch) throws -> Data {
        var plist: [String: Any] = [
            "CompatibleVersion": 1,
            "RawQuery": search.rawQuery,
            "RawQueryDict": [
                "FinderFilesOnly": true,
                "RawQuery": search.rawQuery,
                "SearchScopes": search.searchScopes,
                "UserFilesOnly": true,
            ] as [String: Any],
            "SearchCriteria": [
                "CurrentFolderPath": search.searchScopes.filter { $0.hasPrefix("/") },
                "FXScopeArrayOfPaths": search.searchScopes,
                "FXCriteriaSlices": [Any](),
            ] as [String: Any],
            "ViewSettings": [String: Any](),
            "MacExplorerVersion": 1,
            "MacExplorerAQS": search.request.query,
        ]
        do {
            plist["MacExplorerScope"] = try propertyListObject(SearchScope(search.request))
            plist["MacExplorerOptions"] = try propertyListObject(search.request.options)
            if let view = search.view { plist["MacExplorerView"] = try propertyListObject(view) }
            if let tag = search.tag {
                plist["MacExplorerTag"] = ["name": tag.name, "colorIndex": tag.color.rawValue] as [String: Any]
            }
            return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        } catch {
            throw ExplorerError(.writeFailed, underlyingDescription: String(describing: error))
        }
    }

    private static func propertyListObject<T: Encodable>(_ value: T) throws -> Any {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(value)
        return try PropertyListSerialization.propertyList(from: data, format: nil)
    }

    private static func decodePropertyListObject<T: Decodable>(_ type: T.Type, from object: Any?) -> T? {
        guard let object, PropertyListSerialization.propertyList(object, isValidFor: .binary),
              let data = try? PropertyListSerialization.data(fromPropertyList: object, format: .binary, options: 0) else { return nil }
        return try? PropertyListDecoder().decode(type, from: data)
    }

    // MARK: Reading

    /// Reads a `.savedSearch` file: a MacExplorer search restores query, scope, options and view;
    /// a Finder Smart Folder yields its raw query (SRCH-091).
    public func read(_ url: URL) async throws -> SavedSearchContent {
        try await worker.runThrowing {
            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch {
                throw ExplorerError(error, url: url)
            }
            return try Self.decode(data, name: url.deletingPathExtension().lastPathComponent, url: url)
        }
    }

    /// Decodes the property list of a `.savedSearch` file.
    public static func decode(_ data: Data, name: String, url: URL? = nil) throws -> SavedSearchContent {
        guard let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else {
            throw ExplorerError(.corrupt, url: url)
        }
        let rawDictionary = plist["RawQueryDict"] as? [String: Any]
        let rawQuery = plist["RawQuery"] as? String ?? rawDictionary?["RawQuery"] as? String ?? ""
        let scopes = rawDictionary?["SearchScopes"] as? [String]
            ?? (plist["SearchCriteria"] as? [String: Any])?["FXScopeArrayOfPaths"] as? [String]
            ?? [SavedSearch.computerScope]
        let tag: TagRef? = (plist["MacExplorerTag"] as? [String: Any]).flatMap { dictionary in
            guard let name = dictionary["name"] as? String, !name.isEmpty else { return nil }
            let color = (dictionary["colorIndex"] as? Int).flatMap(TagColor.init(rawValue:)) ?? .none
            return TagRef(name: name, color: color)
        }
        if let aqs = plist["MacExplorerAQS"] as? String {
            let fallbackScope = tag.map { SearchScope(location: .tag($0)) } ?? .thisMac
            let scope = decodePropertyListObject(SearchScope.self, from: plist["MacExplorerScope"]) ?? fallbackScope
            let options = decodePropertyListObject(SearchOptions.self, from: plist["MacExplorerOptions"]) ?? SearchOptions()
            let view = decodePropertyListObject(ViewSettings.Preset.self, from: plist["MacExplorerView"])
            return .macExplorer(SavedSearch(request: scope.request(query: aqs, options: options), tag: tag, view: view, rawQuery: rawQuery, searchScopes: scopes))
        }
        if let tag {
            let view = decodePropertyListObject(ViewSettings.Preset.self, from: plist["MacExplorerView"])
            return .macExplorer(SavedSearch(request: SearchScope(location: .tag(tag)).request(query: ""), tag: tag, view: view, rawQuery: rawQuery, searchScopes: scopes))
        }
        guard !rawQuery.isEmpty else { throw ExplorerError(.corrupt, url: url) }
        return .finder(FinderSmartFolder(rawQuery: rawQuery, searchScopes: scopes, name: name))
    }

    /// The saved searches in ``directory``, sorted by name.
    public func savedSearchFiles() async -> [URL] {
        let directory = directory
        return await worker.run {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            return names.filter { ($0 as NSString).pathExtension.caseInsensitiveCompare(Self.fileExtension) == .orderedSame }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                .map { directory.appendingPathComponent($0, isDirectory: false) } // posix-name: readdir name
        }
    }

    /// Files written through this store (the navigation pane refreshes pinned saved searches).
    public func changes() -> AsyncStream<[URL]> { broadcaster.stream() }
}
