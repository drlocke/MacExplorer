import Foundation

/// Where a search runs: a location plus whether subfolders are included. This is the scope part
/// of ``SearchRequest`` (`scope` + `options.includesSubfolders`).
///
/// Conventions: This Mac is `.thisMac`; the Shared scope (all connected server volumes,
/// SEARCH-G005) is `.network` with subfolders; Home, Trash, Gallery, tag views, archives and
/// libraries use their own locations.
public struct SearchScope: Hashable, Codable, Sendable {
    /// The location searched (the first folder of a multi-folder scope).
    public var location: Location
    /// Whether subfolders are searched too (default).
    public var includesSubfolders: Bool
    /// The folders of a multi-folder scope (``roots(_:includesSubfolders:)``); empty otherwise.
    public var roots: [URL]

    /// A scope; subfolders are included by default.
    public init(location: Location, includesSubfolders: Bool = true) {
        self.location = location
        self.includesSubfolders = includesSubfolders
        roots = []
    }

    /// The scope of Search Again In ▸ Custom… (SRCH-013): the chosen folders (repeats removed).
    /// Several folders search all of them; one folder is an ordinary folder scope. An empty
    /// list is This Mac.
    public static func roots(_ urls: [URL], includesSubfolders: Bool = true) -> SearchScope {
        let unique = SearchRequest.uniqueRoots(urls)
        guard let first = unique.first else { return .thisMac }
        var scope = SearchScope(location: .folder(first), includesSubfolders: includesSubfolders)
        if unique.count > 1 { scope.roots = unique }
        return scope
    }

    /// Whether the scope covers several folders.
    public var isMultiRoot: Bool { roots.count > 1 }

    enum CodingKeys: String, CodingKey {
        case location, includesSubfolders, roots
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        location = try container.decode(Location.self, forKey: .location)
        includesSubfolders = try container.decode(Bool.self, forKey: .includesSubfolders)
        roots = try container.decodeIfPresent([URL].self, forKey: .roots) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(location, forKey: .location)
        try container.encode(includesSubfolders, forKey: .includesSubfolders)
        if !roots.isEmpty { try container.encode(roots, forKey: .roots) }
    }

    /// This Mac (SRCH-012).
    public static let thisMac = SearchScope(location: .thisMac)
    /// Connected server volumes (SEARCH-G005).
    public static let shared = SearchScope(location: .network)

    /// The scope of a request.
    public init(_ request: SearchRequest) {
        self.init(location: request.scope, includesSubfolders: request.options.includesSubfolders)
        roots = request.roots
    }

    /// A request for `query` in this scope with the given option snapshot.
    public func request(query: String, options: SearchOptions = SearchOptions()) -> SearchRequest {
        var options = options
        options.includesSubfolders = includesSubfolders
        return SearchRequest(query: query, scope: location, options: options, roots: roots)
    }
}

/// How a location decides the scope of a new search (SEARCH-G003).
public enum SearchScopeRule: Hashable, Sendable {
    /// The "When performing a search" setting decides (folders, libraries, devices).
    case followsSetting
    /// The location always searches this scope (This Mac page, Home, Trash, archives, tag views,
    /// search results …).
    case fixed(SearchScope)
}

extension Location {
    /// The scope rule of this location (SEARCH-G003).
    public var searchScopeRule: SearchScopeRule {
        switch self {
        case .folder, .library, .special, .device:
            return .followsSetting
        case .thisMac, .comparison, .servers:
            return .fixed(.thisMac)
        case .home:
            return .fixed(SearchScope(location: .home))
        case .gallery:
            return .fixed(SearchScope(location: .gallery))
        case .trash:
            return .fixed(SearchScope(location: .trash))
        case .archive(let url, let inner):
            return .fixed(SearchScope(location: .archive(archiveURL: url, innerPath: inner)))
        case .tag(let tag):
            return .fixed(SearchScope(location: .tag(tag)))
        case .search(let request):
            return .fixed(SearchScope(request))
        case .network:
            return .fixed(SearchScope(location: .network, includesSubfolders: false))
        case .networkHost(let host):
            return .fixed(SearchScope(location: .networkHost(host), includesSubfolders: false))
        case .libraries:
            return .fixed(SearchScope(location: .libraries, includesSubfolders: false))
        case .allTags:
            return .fixed(SearchScope(location: .allTags, includesSubfolders: false))
        case .storage(let view):
            return .fixed(SearchScope(location: .folder(view.folder)))
        }
    }
}

/// Resolves the initial scope of a new search, its placeholder and the scope-bar segments
/// (SEARCH-G001, SEARCH-G002 fallbacks, SEARCH-G003, SRCH-001, SRCH-074, SEARCH-G004).
///
/// Used for new searches only (typing into an empty box, ⌘F, forwarded keystrokes, URLs without
/// scope, Services); refinements, re-runs, history, session restore and saved searches keep
/// their scope.
public enum SearchScopeResolver {
    /// `search.defaultScope`.
    public enum Setting: String, Hashable, Codable, Sendable, CaseIterable {
        /// The current folder and its subfolders (default, Windows).
        case currentFolder
        /// This Mac (Finder's default).
        case thisMac
        /// The scope kind last chosen explicitly (`ui.search.previousScope`).
        case previous
    }

    /// A remembered scope choice (`ui.search.previousScope`, SEARCH-G002).
    public enum ScopeKind: String, Hashable, Codable, Sendable, CaseIterable {
        /// This Mac.
        case thisMac
        /// The current folder with its subfolders.
        case currentFolder
        /// The current folder without subfolders.
        case currentFolderOnly
        /// Connected server volumes.
        case shared
    }

    /// Facts about the location that the pure resolver cannot look up itself.
    public struct Context: Hashable, Sendable {
        /// The display name of the location ("Documents", the library name, the archive name).
        public var locationName: String
        /// Whether at least one server volume is mounted (the Shared segment and the `shared`
        /// fallback depend on it).
        public var hasSharedVolumes: Bool

        /// A context.
        public init(locationName: String, hasSharedVolumes: Bool = false) {
            self.locationName = locationName
            self.hasSharedVolumes = hasSharedVolumes
        }
    }

    /// One segment of the scope bar (SRCH-074).
    public struct Segment: Hashable, Sendable {
        /// What a segment stands for.
        public enum Kind: String, Hashable, Sendable {
            /// This Mac.
            case thisMac
            /// The current folder and its subfolders.
            case currentFolder
            /// The current folder without subfolders.
            case currentFolderOnly
            /// Connected server volumes (shown only while one is mounted).
            case shared
            /// The fixed scope of a special location (Home, Trash, Gallery, archive, tag).
            case location
        }

        /// What the segment stands for.
        public var kind: Kind
        /// The localized segment title ("This Mac", "Documents", "Current folder only").
        public var title: String
        /// The tooltip, `nil` when the title says everything.
        public var toolTip: String?
        /// The scope the segment selects.
        public var scope: SearchScope
    }

    /// The resolved scope with its presentation.
    public struct Resolution: Hashable, Sendable {
        /// The resolved scope.
        public var scope: SearchScope
        /// The remembered kind this scope corresponds to, if it is one of the four kinds.
        public var kind: ScopeKind?
        /// "Search Documents" / „Dokumente durchsuchen“; also the accessibility label.
        public var placeholder: String
        /// The segments of the scope bar in display order.
        public var segments: [Segment]
        /// The segment of the resolved scope, `nil` when no segment shows it.
        public var selectedSegment: Segment? {
            segments.first { $0.scope == scope }
        }
    }

    /// The scope of a new search at `location` (SEARCH-G001).
    public static func initialScope(location: Location, setting: Setting, previous: ScopeKind? = nil, context: Context) -> Resolution {
        switch location.searchScopeRule {
        case .fixed(let scope):
            return resolution(for: scope, at: location, context: context)
        case .followsSetting:
            let kind: ScopeKind
            switch setting {
            case .currentFolder: kind = .currentFolder
            case .thisMac: kind = .thisMac
            case .previous:
                switch previous {
                case nil: kind = .currentFolder
                case .shared? where !context.hasSharedVolumes: kind = .currentFolder
                case let stored?: kind = stored
                }
            }
            return resolution(for: scope(for: kind, at: location), at: location, context: context)
        }
    }

    /// The scope a remembered kind means at `location` (`currentFolder` = the folder where the
    /// new search starts).
    public static func scope(for kind: ScopeKind, at location: Location) -> SearchScope {
        switch kind {
        case .thisMac: .thisMac
        case .shared: .shared
        case .currentFolder: SearchScope(location: location, includesSubfolders: true)
        case .currentFolderOnly: SearchScope(location: location, includesSubfolders: false)
        }
    }

    /// Presentation of an explicit scope at a location (scope-bar clicks, Search Again In).
    public static func resolution(for scope: SearchScope, at location: Location, context: Context) -> Resolution {
        Resolution(
            scope: scope,
            kind: kind(of: scope, at: location),
            placeholder: placeholder(for: scope, context: context),
            segments: segments(for: location, context: context)
        )
    }

    /// The kind a scope corresponds to at a location.
    public static func kind(of scope: SearchScope, at location: Location) -> ScopeKind? {
        if scope == .thisMac { return .thisMac }
        if scope == .shared { return .shared }
        guard case .followsSetting = location.searchScopeRule, scope.location == location else { return nil }
        return scope.includesSubfolders ? .currentFolder : .currentFolderOnly
    }

    /// "Search <scope>" for a scope (SRCH-001).
    public static func placeholder(for scope: SearchScope, context: Context) -> String {
        switch scope.location {
        case .thisMac, .comparison, .servers: return loc("search.ui.placeholder.thisMac")
        case .home: return loc("search.ui.placeholder.home")
        case .trash: return loc("search.ui.placeholder.trash")
        case .gallery: return loc("search.ui.placeholder.gallery")
        case .network where scope.includesSubfolders: return loc("search.ui.placeholder.shared")
        case .network: return loc("search.ui.placeholder.network")
        case .libraries: return loc("search.ui.placeholder.libraries")
        case .allTags: return loc("search.ui.placeholder.tags")
        case .tag(let tag): return loc("search.ui.placeholder.tag \(tag.name)")
        case .search(let request):
            return placeholder(for: SearchScope(request), context: context)
        case .archive(let url, _):
            let name = context.locationName.isEmpty ? FileNameCodec.displayName(of: url) : context.locationName
            return loc("search.ui.placeholder \(name)")
        case .folder, .library, .special, .device, .networkHost, .storage:
            return loc("search.ui.placeholder \(context.locationName)")
        }
    }

    /// The tooltip of the search field (SEARCH-G004); `shortcut` is the formatted key equivalent
    /// ("⌘F").
    public static func toolTip(for scope: SearchScope, shortcut: String) -> String {
        scope == .thisMac ? loc("search.ui.field.tooltip.thisMac \(shortcut)") : loc("search.ui.field.tooltip.folder \(shortcut)")
    }

    /// The scope-bar segments of a location (SEARCH-G003 table, SRCH-074).
    public static func segments(for location: Location, context: Context) -> [Segment] {
        let thisMac = Segment(kind: .thisMac, title: loc("search.ui.scope.thisMac"), toolTip: loc("search.ui.scope.thisMac.tooltip"), scope: .thisMac)
        let shared = Segment(kind: .shared, title: loc("search.ui.scope.shared"), toolTip: loc("search.ui.scope.shared.tooltip"), scope: .shared)
        let name = context.locationName
        switch location {
        case .thisMac, .network, .networkHost, .libraries, .allTags, .comparison, .servers:
            return []
        case .folder, .special:
            var segments = [
                thisMac,
                Segment(kind: .currentFolder, title: loc("search.ui.scope.folder \(name)"), toolTip: nil, scope: SearchScope(location: location, includesSubfolders: true)),
                Segment(kind: .currentFolderOnly, title: loc("search.ui.scope.folderOnly \(name)"), toolTip: nil, scope: SearchScope(location: location, includesSubfolders: false)),
            ]
            if context.hasSharedVolumes { segments.append(shared) }
            return segments
        case .library, .device:
            return [thisMac, Segment(kind: .currentFolder, title: loc("search.ui.scope.folder \(name)"), toolTip: nil, scope: SearchScope(location: location, includesSubfolders: true))]
        case .home:
            return [thisMac, Segment(kind: .location, title: loc("search.ui.scope.home"), toolTip: nil, scope: SearchScope(location: .home))]
        case .trash:
            return [thisMac, Segment(kind: .location, title: loc("search.ui.scope.trash"), toolTip: nil, scope: SearchScope(location: .trash))]
        case .gallery:
            return [thisMac, Segment(kind: .location, title: loc("search.ui.scope.gallery"), toolTip: nil, scope: SearchScope(location: .gallery))]
        case .archive(let url, let inner):
            let archiveName = name.isEmpty ? FileNameCodec.displayName(of: url) : name
            return [thisMac, Segment(kind: .location, title: loc("search.ui.scope.folder \(archiveName)"), toolTip: nil,
                                     scope: SearchScope(location: .archive(archiveURL: url, innerPath: inner)))]
        case .tag(let tag):
            return [thisMac, Segment(kind: .location, title: loc("search.ui.scope.tag \(tag.name)"), toolTip: nil, scope: SearchScope(location: .tag(tag)))]
        case .search(let request):
            return segments(for: request.scope, context: context)
        case .storage(let view):
            return segments(for: .folder(view.folder), context: context)
        }
    }
}
