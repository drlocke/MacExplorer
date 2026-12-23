import ExplorerCore
import Foundation

/// Chooses the backends of a search, one sub-plan per root (SRCH-099).
///
/// Rules:
/// - Spotlight answers roots on volumes with indexing on (or Spotlight server search) outside
///   known non-indexed subtrees (`~/Library`, `*.noindex` folders, folders whose probe failed);
///   the crawler covers everything else (SRCH-022). With `search.bypassIndex` or a request that
///   does not use the index, every folder scope is crawled (SRCH-070) — except Home and tag
///   views, which are index-only by definition.
/// - Current folder only (SRCH-011) lists the direct children with the crawler unless the query
///   needs Spotlight's content index (a `content:` restriction or bare terms in an indexed
///   folder); then Spotlight is scoped to the folder and only direct children are kept.
/// - This Mac (SRCH-012): every local volume; indexed volumes through Spotlight's local computer
///   scope, non-indexed ones crawled while `search.thisMacIncludesNonIndexedDrives` is on. With
///   `search.thisMacPersonalFoldersOnly` only the home folder and external volumes (SRCH-101).
///   Network volumes are never part of This Mac; they form the Shared scope (SEARCH-G005).
/// - An absolute `path:` restriction becomes the scope (SRCH-063).
/// - Crawled roots inside a location of MacExplorer's name index are answered by the index
///   (SRCH-106).
///
/// The planner is pure: the volume table, the location roots and the index facts are inputs.
public struct SearchPlanner: Sendable {
    /// Facts about this Mac that the pure planner cannot look up itself.
    public struct Context: Sendable, Hashable {
        /// The mounted volumes with their Spotlight state.
        public var volumes: [SearchVolume]
        /// The user's home folder.
        public var homeDirectory: URL
        /// The included folders of every library (SRCH-015).
        public var libraryRoots: [LibraryID: [URL]]
        /// The Trash folders of every volume (SRCH-018).
        public var trashRoots: [URL]
        /// The Gallery's collection folders (SRCH-018).
        public var galleryRoots: [URL]
        /// The folders of the union locations (Applications, Utilities).
        public var specialFolderRoots: [SpecialFolderID: [URL]]
        /// Folders known not to be indexed although their volume is (failed probes, SRCH-022).
        public var knownUnindexedFolders: [URL]
        /// Ready locations of MacExplorer's name index (SRCH-106).
        public var nameIndexLocations: [URL]
        /// Search Again In ▸ Custom… (SRCH-013): these folders replace the request's scope.
        public var customRoots: [URL]
        /// Tag views: non-indexed volumes the user chose to scan (SEARCH-G015 "Scan These Drives").
        public var tagScanRoots: [URL]
        /// Subtrees Spotlight never indexes on any volume (``SearchPaths/temporaryRoots``).
        public var neverIndexedPaths: [String]

        /// Creates a planning context.
        public init(
            volumes: [SearchVolume], homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
            libraryRoots: [LibraryID: [URL]] = [:], trashRoots: [URL] = [], galleryRoots: [URL] = [],
            specialFolderRoots: [SpecialFolderID: [URL]] = [:], knownUnindexedFolders: [URL] = [], nameIndexLocations: [URL] = [],
            customRoots: [URL] = [], tagScanRoots: [URL] = [], neverIndexedPaths: [String] = SearchPaths.temporaryRoots
        ) {
            self.neverIndexedPaths = neverIndexedPaths
            self.volumes = volumes
            self.homeDirectory = homeDirectory
            self.libraryRoots = libraryRoots
            self.trashRoots = trashRoots
            self.galleryRoots = galleryRoots
            self.specialFolderRoots = specialFolderRoots
            self.knownUnindexedFolders = knownUnindexedFolders
            self.nameIndexLocations = nameIndexLocations
            self.customRoots = customRoots
            self.tagScanRoots = tagScanRoots
        }

        /// The union folders of Finder's Applications and Utilities (DEV-114, D-52).
        public static func defaultSpecialFolderRoots(homeDirectory: URL) -> [SpecialFolderID: [URL]] {
            [
                .applications: [
                    URL(fileURLWithPath: "/Applications", isDirectory: true), homeDirectory.appending(path: "Applications", directoryHint: .isDirectory),
                    URL(fileURLWithPath: "/System/Applications", isDirectory: true),
                ],
                .utilities: [
                    URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true), URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
                ],
            ]
        }

        /// The Trash folders: `~/.Trash` and `<volume>/.Trashes/<uid>` of every local volume (SRCH-018).
        public static func defaultTrashRoots(homeDirectory: URL, volumes: [SearchVolume], userID: uid_t = getuid()) -> [URL] {
            var roots = [homeDirectory.appending(path: ".Trash", directoryHint: .isDirectory)]
            for volume in volumes where !volume.isBootVolume && !volume.isNetwork && !volume.isSystemVolumeGroupMember {
                roots.append(volume.mountPoint.appending(path: ".Trashes/\(userID)", directoryHint: .isDirectory))
            }
            return roots
        }

        /// The volume that holds `url` (the longest matching mount point).
        public func volume(containing url: URL) -> SearchVolume? {
            let path = SearchPaths.canonicalPath(url.path(percentEncoded: false))
            return volumes
                .filter { !$0.isSystemVolumeGroupMember && SearchPaths.isPath(path, inside: $0.mountPath) }
                .max { $0.mountPath.count < $1.mountPath.count }
        }
    }

    /// Creates a planner.
    public init() {}

    /// Concurrent directory reads per volume class (SRCH-033: SSD 8, rotational 2, network 2).
    public static func parallelism(for volumeClass: VolumeClass) -> Int {
        switch volumeClass {
        case .localFast: 8
        case .cloud: 4
        case .localRotational, .localSlow, .network: 2
        }
    }

    /// Plans `request` whose parsed query is `query`.
    public func plan(_ request: SearchRequest, query: SearchQuery, settings: SearchSettings, context: Context) -> SearchPlan {
        var builder = Builder(request: request, query: query, settings: settings, context: context)
        if let raw = request.rawSpotlightQuery, !raw.isEmpty {
            builder.planRawQuery(scope: request.scope, roots: request.roots)
        } else {
            builder.build(scope: request.scope, recursive: request.options.includesSubfolders, roots: request.roots)
        }
        return builder.plan
    }

    /// An absolute `path:` value among the top-level conjuncts (SRCH-063).
    public static func pathRestriction(in query: SearchQuery) -> URL? {
        for conjunct in query.conjuncts {
            guard case .restriction(let restriction) = conjunct, restriction.property.keys == [.path],
                  restriction.comparison == .wordStartsWith || restriction.comparison == .equal,
                  case .text(let text, _) = restriction.value, text.hasPrefix("/") else { continue }
            return URL(fileURLWithPath: (text as NSString).standardizingPath, isDirectory: true)
        }
        return nil
    }

    /// Whether Spotlight indexes `url`: its volume answers queries and it lies outside the known
    /// non-indexed subtrees (`~/Library`, `*.noindex`, the temporary folders, folders whose
    /// probe failed; SRCH-022).
    public static func isIndexed(_ url: URL, context: Context) -> Bool {
        guard let volume = context.volume(containing: url), volume.indexStatus.answersQueries else { return false }
        let path = SearchPaths.canonicalPath(url.path(percentEncoded: false))
        let homeLibrary = SearchPaths.path(of: context.homeDirectory) + "/Library"
        if SearchPaths.isPath(path, inside: homeLibrary) { return false }
        if context.neverIndexedPaths.contains(where: { SearchPaths.isPath(path, inside: $0) }) { return false }
        if SearchPaths.components(path).contains(where: { $0.lowercased().hasSuffix(".noindex") }) { return false }
        for folder in context.knownUnindexedFolders where SearchPaths.isPath(path, inside: SearchPaths.path(of: folder)) {
            return false
        }
        return true
    }

    // MARK: - Builder

    struct Builder {
        let request: SearchRequest
        let query: SearchQuery
        let settings: SearchSettings
        let context: Context
        var plan = SearchPlan()

        init(request: SearchRequest, query: SearchQuery, settings: SearchSettings, context: Context) {
            self.request = request
            self.query = query
            self.settings = settings
            self.context = context
        }

        var options: SearchOptions { request.options }
        var usesIndex: Bool { options.usesIndex && !settings.bypassesIndex }
        var includesHidden: Bool { settings.showsHiddenItems || options.includesHiddenItems }
        /// Crawled roots match contents for bare terms only with *File Contents* on (SRCH-066).
        var crawlerMatchesContents: Bool { options.includesFileContents }

        /// Whether the query needs Spotlight's content index (SRCH-011).
        var needsContentIndex: Bool { query.restrictsContents || !query.positiveTerms.isEmpty }

        /// Plans `scope`; the folders of a multi-folder search (`roots`, or the injected custom
        /// roots) replace it (SRCH-013).
        mutating func build(scope: Location, recursive: Bool, roots: [URL] = []) {
            let pathRestriction = SearchPlanner.pathRestriction(in: query)
            plan.pathRestriction = pathRestriction
            let customRoots = context.customRoots.isEmpty ? roots : context.customRoots
            if !customRoots.isEmpty {
                planFolders(restricted(customRoots, by: pathRestriction), recursive: recursive)
                return
            }
            switch scope {
            case .folder(let url):
                planFolders(restricted([url], by: pathRestriction), recursive: recursive)
            case .storage(let view):
                planFolders(restricted([view.folder], by: pathRestriction), recursive: recursive)
            case .library(let id):
                planFolders(restricted(context.libraryRoots[id] ?? [], by: pathRestriction), recursive: recursive)
            case .special(let id):
                planFolders(restricted(context.specialFolderRoots[id] ?? [], by: pathRestriction), recursive: recursive)
            case .gallery:
                plan.implicitFilter = .or([
                    .restriction(.init(property: .properties([.kind], .kind), comparison: .equal, value: .kind(.picture))),
                    .restriction(.init(property: .properties([.kind], .kind), comparison: .equal, value: .kind(.video))),
                ])
                planFolders(restricted(context.galleryRoots, by: pathRestriction), recursive: true)
            case .trash:
                for root in restricted(context.trashRoots, by: pathRestriction) {
                    plan.subPlans.append(crawlerSubPlan(root: root, recursive: true, searchesTrash: true))
                }
            case .thisMac:
                if let pathRestriction {
                    planFolders([pathRestriction], recursive: true)
                } else {
                    planThisMac()
                }
            case .network:
                guard recursive else { return }
                if let pathRestriction {
                    planFolders([pathRestriction], recursive: true)
                } else {
                    planFolders(context.volumes.filter { $0.isNetwork && !$0.isSystemVolumeGroupMember }.map(\.mountPoint), recursive: true)
                }
            case .home:
                let scopes: [SpotlightScope] = pathRestriction.map { [.folder($0)] } ?? [.indexedLocalComputer]
                plan.subPlans.append(spotlightSubPlan(scopes: scopes, recursive: true, volume: nil))
            case .tag(let tag):
                var scopes: [SpotlightScope] = [.localComputer]
                if settings.tagViewsIncludeServers { scopes.append(.indexedNetwork) }
                if let pathRestriction { scopes = [.folder(pathRestriction)] }
                var subPlan = SearchSubPlan(
                    backend: .tag, spotlightScopes: scopes, isRecursive: true, matchesContentsForTerms: true,
                    includesSystemFiles: options.includesSystemFiles, includesHiddenItems: includesHidden, tag: tag
                )
                subPlan.parallelism = 1
                plan.subPlans.append(subPlan)
                // "Scan These Drives (slower)": the crawler checks the tags of non-indexed volumes (SEARCH-G015).
                for root in context.tagScanRoots {
                    var crawl = crawlerSubPlan(root: root, recursive: true, searchesTrash: false)
                    crawl.tag = tag
                    crawl.matchesContentsForTerms = false
                    plan.subPlans.append(crawl)
                }
            case .archive(let archiveURL, let innerPath):
                var subPlan = SearchSubPlan(
                    backend: .archive, roots: [archiveURL], isRecursive: recursive, includesSystemFiles: true,
                    includesArchives: true, includesHiddenItems: includesHidden, archiveInnerPath: innerPath
                )
                subPlan.parallelism = 1
                plan.subPlans.append(subPlan)
            case .search(let inner):
                build(scope: inner.scope, recursive: inner.options.includesSubfolders, roots: inner.roots)
            case .networkHost, .libraries, .allTags, .device, .comparison, .servers:
                // The Network page, host share lists, the Libraries root, All Tags and devices
                // filter their own listing by name (SRCH-001); the engine has nothing to search.
                return
            }
        }

        /// A Finder smart folder (SRCH-091): its raw query runs in Spotlight only, in the folders
        /// of the request or the scope (This Mac, the servers, a folder), always with subfolders.
        mutating func planRawQuery(scope: Location, roots: [URL]) {
            let scopes: [SpotlightScope]
            if !roots.isEmpty {
                scopes = roots.map { .folder($0) }
            } else {
                switch scope {
                case .folder(let url): scopes = [.folder(url)]
                case .network: scopes = [.indexedNetwork]
                case .home: scopes = [.folder(context.homeDirectory)]
                default: scopes = [.localComputer]
                }
            }
            let folders = scopes.compactMap { scope -> URL? in
                if case .folder(let url) = scope { return url }
                return nil
            }
            plan.subPlans.append(spotlightSubPlan(scopes: scopes, recursive: true, volume: folders.first.flatMap(context.volume(containing:)),
                                                  roots: folders))
        }

        /// Replaces the roots with an absolute `path:` value that lies inside one of them.
        func restricted(_ roots: [URL], by pathRestriction: URL?) -> [URL] {
            guard let pathRestriction else { return roots }
            let path = SearchPaths.canonicalPath(pathRestriction.path(percentEncoded: false))
            var result: [URL] = []
            for root in roots {
                let rootPath = SearchPaths.canonicalPath(root.path(percentEncoded: false))
                if SearchPaths.isPath(path, inside: rootPath) {
                    result.append(pathRestriction)
                } else if SearchPaths.isPath(rootPath, inside: path) {
                    result.append(root)
                }
            }
            var seen = Set<String>()
            return result.filter { seen.insert(SearchPaths.path(of: $0)).inserted }
        }

        mutating func planFolders(_ roots: [URL], recursive: Bool) {
            var spotlightByVolume: [String: (volume: SearchVolume?, roots: [URL])] = [:]
            var spotlightOrder: [String] = []
            for root in roots {
                let volume = context.volume(containing: root)
                let indexed = usesIndex && SearchPlanner.isIndexed(root, context: context)
                let useSpotlight = indexed && (recursive || needsContentIndex)
                if useSpotlight {
                    let key = volume?.mountPath ?? ""
                    if spotlightByVolume[key] == nil {
                        spotlightByVolume[key] = (volume, [])
                        spotlightOrder.append(key)
                    }
                    spotlightByVolume[key]?.roots.append(root)
                    continue
                }
                if usesIndex, !indexed { plan.nonIndexedRoots.append(root) }
                if settings.usesNameIndex, context.nameIndexLocations.contains(where: { location in
                    SearchPaths.isPath(SearchPaths.path(of: root), inside: SearchPaths.path(of: location))
                }) {
                    var subPlan = crawlerSubPlan(root: root, recursive: recursive, searchesTrash: false)
                    subPlan.backend = .nameIndex
                    plan.subPlans.append(subPlan)
                } else {
                    plan.subPlans.append(crawlerSubPlan(root: root, recursive: recursive, searchesTrash: false))
                }
            }
            for key in spotlightOrder {
                guard let entry = spotlightByVolume[key] else { continue }
                plan.subPlans.insert(
                    spotlightSubPlan(scopes: entry.roots.map { .folder($0) }, recursive: recursive, volume: entry.volume, roots: entry.roots),
                    at: plan.subPlans.firstIndex { $0.backend != .spotlight } ?? plan.subPlans.count
                )
            }
        }

        mutating func planThisMac() {
            let candidates = context.volumes.filter { !$0.isNetwork && !$0.isSystemVolumeGroupMember }
            if settings.thisMacPersonalFoldersOnly {
                // Classic indexing: the home folder and the external volumes (SRCH-101).
                planFolders([context.homeDirectory] + candidates.filter(\.isExternal).map(\.mountPoint), recursive: true)
                return
            }
            guard usesIndex else {
                for volume in candidates {
                    plan.subPlans.append(crawlerSubPlan(root: volume.mountPoint, recursive: true, searchesTrash: false))
                }
                return
            }
            let indexed = candidates.filter(\.indexStatus.answersQueries)
            if !indexed.isEmpty || candidates.isEmpty {
                plan.subPlans.append(spotlightSubPlan(scopes: [.localComputer], recursive: true, volume: indexed.first(where: \.isBootVolume)))
            }
            for volume in candidates where !volume.indexStatus.answersQueries {
                guard settings.thisMacIncludesNonIndexedDrives else { continue }
                plan.nonIndexedRoots.append(volume.mountPoint)
                plan.subPlans.append(crawlerSubPlan(root: volume.mountPoint, recursive: true, searchesTrash: false))
            }
        }

        func spotlightSubPlan(scopes: [SpotlightScope], recursive: Bool, volume: SearchVolume?, roots: [URL] = []) -> SearchSubPlan {
            SearchSubPlan(
                backend: .spotlight, roots: roots, spotlightScopes: scopes, isRecursive: recursive, volumeRoot: volume?.mountPoint,
                volumeClass: volume?.info.volumeClass ?? .localFast, matchesContentsForTerms: true,
                includesSystemFiles: options.includesSystemFiles, includesArchives: options.includesArchives,
                includesHiddenItems: includesHidden, parallelism: 1
            )
        }

        mutating func crawlerSubPlan(root: URL, recursive: Bool, searchesTrash: Bool) -> SearchSubPlan {
            let volume = context.volume(containing: root)
            let volumeClass = volume?.info.volumeClass ?? .localFast
            if volume?.isNetwork == true || volumeClass == .network { plan.searchesNetwork = true }
            return SearchSubPlan(
                backend: .crawler, roots: [root], isRecursive: recursive, volumeRoot: volume?.mountPoint, volumeClass: volumeClass,
                matchesContentsForTerms: crawlerMatchesContents, includesSystemFiles: options.includesSystemFiles,
                includesArchives: options.includesArchives, includesHiddenItems: includesHidden, crossesMountPoints: false,
                searchesTrash: searchesTrash
            )
        }
    }
}
