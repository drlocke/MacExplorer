import Foundation

/// Encodes and decodes search URLs (SRCH-092, SRCH-098, NAV-050, SEARCH-G011).
///
/// Grammar (plan §7): `macexplorer://search?q=<AQS>&scope=<value>&recursive=<0|1>`, where
/// `scope` is an absolute POSIX path or `thisMac`, `home`, `shared`, `trash`; `recursive`
/// defaults to 1. Tag views are `macexplorer://search?tag=<name>` (a refined tag view adds `q=`).
/// All values are percent-encoded UTF-8. MacExplorer extensions keep every other scope
/// round-trippable: `scope=gallery`, `library=<id>`, `archive=<path>&inner=<path>`,
/// `color=<0…7>` for tags, the further folders of a multi-folder search as repeated
/// `root=<path>` after `scope=<first folder>` (SRCH-013), and the search options `contents`,
/// `system`, `archives`, `index`, `hidden` (0/1, written only when they differ from the
/// defaults), and `raw=<Spotlight query>` for Finder smart folders (SRCH-091). `query=` is
/// accepted as an alias of `q=`.
///
/// Windows `search-ms:` URIs are accepted: `query=` → AQS, `crumb=location:<path>` (with
/// `,recursive`/`,nonrecursive`), other `crumb=<property>:<value>` → AQS terms,
/// `displayname=` → title, `stackedby=` → Group By, `syntax=nqs` → natural language.
public enum SearchURLCodec {
    /// The URL scheme of search URLs.
    public static let scheme = "macexplorer"
    /// The host of search URLs.
    public static let host = "search"

    /// A decoded search URL.
    public struct Decoded: Hashable, Sendable {
        /// The AQS text.
        public var query: String
        /// The explicit scope, or `nil` when the URL has none (the default scope of the current
        /// location applies, SEARCH-G001).
        public var scope: SearchScope?
        /// A tag view (`tag=`).
        public var tag: TagRef?
        /// `displayname=` of a `search-ms:` URI (the tab title).
        public var displayName: String?
        /// `stackedby=` mapped to a Group By property (SRCH-098).
        public var groupBy: PropertyKey?
        /// `syntax=nqs`: treat the query as natural language when that is enabled.
        public var isNaturalLanguage: Bool
        /// Option overrides carried by the URL.
        public var options: SearchOptions?
        /// A raw Spotlight query (`raw=`, a Finder smart folder, SRCH-091).
        public var rawSpotlightQuery: String?

        /// A decoded URL.
        public init(query: String, scope: SearchScope? = nil, tag: TagRef? = nil, displayName: String? = nil,
                    groupBy: PropertyKey? = nil, isNaturalLanguage: Bool = false, options: SearchOptions? = nil,
                    rawSpotlightQuery: String? = nil) {
            self.query = query
            self.scope = scope
            self.tag = tag
            self.displayName = displayName
            self.groupBy = groupBy
            self.isNaturalLanguage = isNaturalLanguage
            self.options = options
            self.rawSpotlightQuery = rawSpotlightQuery
        }

        /// The location to open: a tag view (refined when a query is present) or search results.
        ///
        /// - Parameters:
        ///   - defaultScope: the scope used when the URL has none (from ``SearchScopeResolver``).
        ///   - options: the current option snapshot; overrides from the URL are applied.
        public func location(defaultScope: SearchScope, options baseOptions: SearchOptions = SearchOptions()) -> Location {
            let effectiveOptions = options ?? baseOptions
            if let tag {
                if query.isEmpty { return .tag(tag) }
                return .search(SearchScope(location: .tag(tag)).request(query: query, options: effectiveOptions))
            }
            var request = (scope ?? defaultScope).request(query: query, options: effectiveOptions)
            request.rawSpotlightQuery = rawSpotlightQuery
            return .search(request)
        }
    }

    // MARK: - Encoding

    /// The URL of a search.
    public static func url(for request: SearchRequest) -> URL? {
        var items: [(String, String)] = [("q", request.query)]
        switch request.scope {
        case .thisMac: items.append(("scope", "thisMac"))
        case .home: items.append(("scope", "home"))
        case .network: items.append(("scope", "shared"))
        case .trash: items.append(("scope", "trash"))
        case .gallery: items.append(("scope", "gallery"))
        case .folder(let url):
            items.append(("scope", normalizedPath(url)))
            for root in request.roots.dropFirst() { items.append(("root", normalizedPath(root))) }
        case .library(let id): items.append(("library", id.rawValue))
        case .archive(let url, let inner):
            items.append(("archive", normalizedPath(url)))
            if !inner.isEmpty { items.append(("inner", inner)) }
        case .tag(let tag):
            items = [("tag", tag.name)]
            if tag.color != .none { items.append(("color", String(tag.color.rawValue))) }
            if !request.query.isEmpty { items.append(("q", request.query)) }
        case .special(let id): items.append(("special", id.rawValue))
        case .libraries, .allTags, .networkHost, .search, .device, .storage, .comparison, .servers:
            return nil
        }
        if !request.options.includesSubfolders { items.append(("recursive", "0")) }
        items.append(contentsOf: optionItems(request.options))
        if let raw = request.rawSpotlightQuery { items.append(("raw", raw)) }
        return build(items)
    }

    /// The URL of a tag view (`macexplorer://search?tag=Red`).
    public static func url(for tag: TagRef) -> URL? {
        var items = [("tag", tag.name)]
        if tag.color != .none { items.append(("color", String(tag.color.rawValue))) }
        return build(items)
    }

    /// The URL of a search or tag location, `nil` for other locations.
    public static func url(for location: Location) -> URL? {
        switch location {
        case .search(let request): url(for: request)
        case .tag(let tag): url(for: tag)
        default: nil
        }
    }

    /// The POSIX path without a trailing slash (the root stays `/`).
    static func normalizedPath(_ url: URL) -> String {
        var path = url.path(percentEncoded: false)
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    static func optionItems(_ options: SearchOptions) -> [(String, String)] {
        let defaults = SearchOptions()
        var items: [(String, String)] = []
        if options.includesFileContents != defaults.includesFileContents { items.append(("contents", options.includesFileContents ? "1" : "0")) }
        if options.includesSystemFiles != defaults.includesSystemFiles { items.append(("system", options.includesSystemFiles ? "1" : "0")) }
        if options.includesArchives != defaults.includesArchives { items.append(("archives", options.includesArchives ? "1" : "0")) }
        if options.usesIndex != defaults.usesIndex { items.append(("index", options.usesIndex ? "1" : "0")) }
        if options.includesHiddenItems != defaults.includesHiddenItems { items.append(("hidden", options.includesHiddenItems ? "1" : "0")) }
        return items
    }

    /// Only unreserved characters stay unencoded, so `&`, `=`, `+`, `/` and `#` never break the
    /// query string.
    static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func encode(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }

    static func build(_ items: [(String, String)]) -> URL? {
        let query = items.map { encode($0.0) + "=" + encode($0.1) }.joined(separator: "&")
        return URL(string: "\(scheme)://\(host)?\(query)")
    }

    // MARK: - Decoding

    /// Decodes a `macexplorer://search?…` URL or a `search-ms:` URI; `nil` for other text.
    ///
    /// - Parameter windowsPathMapper: maps a Windows path (`C:\Users`, `\\server\share`,
    ///   `knownfolder:{GUID}`) to a Mac folder; unmappable paths leave the scope unset (the
    ///   current folder is used, SRCH-092).
    public static func decode(_ text: String, windowsPathMapper: (String) -> URL? = { _ in nil }) -> Decoded? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("search-ms:") {
            return decodeSearchMS(String(trimmed.dropFirst("search-ms:".count)), windowsPathMapper: windowsPathMapper)
        }
        guard lower.hasPrefix("\(scheme)://\(host)") else { return nil }
        let rest = trimmed.dropFirst("\(scheme)://\(host)".count)
        guard rest.isEmpty || rest.hasPrefix("?") || rest.hasPrefix("/?") || rest == "/" else { return nil }
        let queryString = rest.drop { $0 == "/" || $0 == "?" }
        let parameters = parse(String(queryString))
        return decodeMacExplorer(parameters)
    }

    /// Splits `a=b&c=d` into decoded pairs (`+` stays a literal plus).
    static func parse(_ query: String) -> [(String, String)] {
        query.split(separator: "&", omittingEmptySubsequences: true).map { pair in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let name = String(parts[0]).removingPercentEncoding ?? String(parts[0])
            let value = parts.count > 1 ? (String(parts[1]).removingPercentEncoding ?? String(parts[1])) : ""
            return (name.lowercased(), value.precomposedStringWithCanonicalMapping)
        }
    }

    static func decodeMacExplorer(_ parameters: [(String, String)]) -> Decoded {
        func value(_ name: String) -> String? { parameters.last { $0.0 == name }?.1 }
        var decoded = Decoded(query: value("q") ?? value("query") ?? "")
        decoded.rawSpotlightQuery = value("raw").flatMap { $0.isEmpty ? nil : $0 }
        let recursive = value("recursive").map { $0 != "0" && $0.lowercased() != "false" } ?? true
        if let tagName = value("tag") {
            let color = value("color").flatMap(Int.init).flatMap(TagColor.init(rawValue:)) ?? .none
            decoded.tag = TagRef(name: tagName, color: color)
        } else if let scope = value("scope") {
            switch scope.lowercased() {
            case "thismac": decoded.scope = .thisMac
            case "home": decoded.scope = SearchScope(location: .home)
            case "shared": decoded.scope = .shared
            case "trash": decoded.scope = SearchScope(location: .trash)
            case "gallery": decoded.scope = SearchScope(location: .gallery)
            default:
                if scope.hasPrefix("/") {
                    let extra = parameters.filter { $0.0 == "root" && $0.1.hasPrefix("/") }.map { URL(fileURLWithPath: $0.1, isDirectory: true) }
                    decoded.scope = .roots([URL(fileURLWithPath: scope, isDirectory: true)] + extra, includesSubfolders: recursive)
                }
            }
        } else if let library = value("library") {
            decoded.scope = SearchScope(location: .library(LibraryID(rawValue: library)), includesSubfolders: recursive)
        } else if let archive = value("archive"), archive.hasPrefix("/") {
            decoded.scope = SearchScope(location: .archive(archiveURL: URL(fileURLWithPath: archive), innerPath: value("inner") ?? ""), includesSubfolders: recursive)
        } else if let special = value("special").flatMap(SpecialFolderID.init(rawValue:)) {
            decoded.scope = SearchScope(location: .special(special), includesSubfolders: recursive)
        }
        var options = SearchOptions()
        var hasOptions = !recursive
        func flag(_ name: String) -> Bool? { value(name).map { $0 == "1" || $0.lowercased() == "true" } }
        if let contents = flag("contents") { options.includesFileContents = contents; hasOptions = true }
        if let system = flag("system") { options.includesSystemFiles = system; hasOptions = true }
        if let archives = flag("archives") { options.includesArchives = archives; hasOptions = true }
        if let index = flag("index") { options.usesIndex = index; hasOptions = true }
        if let hidden = flag("hidden") { options.includesHiddenItems = hidden; hasOptions = true }
        options.includesSubfolders = recursive
        if hasOptions { decoded.options = options }
        return decoded
    }

    static func decodeSearchMS(_ body: String, windowsPathMapper: (String) -> URL?) -> Decoded {
        let parameters = parse(body)
        var terms: [String] = []
        var decoded = Decoded(query: "")
        for (name, value) in parameters {
            switch name {
            case "query":
                terms.insert(value, at: 0)
            case "crumb":
                if let location = value.range(of: "location:", options: [.anchored, .caseInsensitive]) {
                    var path = String(value[location.upperBound...])
                    var recursive = true
                    for suffix in [",recursive", ",nonrecursive"] where path.lowercased().hasSuffix(suffix) {
                        recursive = suffix == ",recursive"
                        path.removeLast(suffix.count)
                    }
                    if let url = windowsPathMapper(path) {
                        decoded.scope = SearchScope(location: .folder(url), includesSubfolders: recursive)
                    }
                } else if let colon = value.firstIndex(of: ":") {
                    let property = value[..<colon]
                    let restriction = value[value.index(after: colon)...]
                    let quoted = restriction.contains(" ") ? "\"" + restriction.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : String(restriction)
                    terms.append(property + ":" + quoted)
                }
            case "displayname":
                decoded.displayName = value
            case "stackedby", "groupby":
                decoded.groupBy = AQSKeywordTable.propertyKey(forCanonicalName: value)
            case "syntax":
                decoded.isNaturalLanguage = value.lowercased() == "nqs"
            default:
                break
            }
        }
        decoded.query = terms.filter { !$0.isEmpty }.joined(separator: " ")
        return decoded
    }
}
