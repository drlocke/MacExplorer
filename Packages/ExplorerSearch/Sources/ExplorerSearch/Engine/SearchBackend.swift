import ExplorerCore
import Foundation

/// What a backend reports while it runs one sub-plan.
public enum BackendEvent: Sendable {
    /// Matching items found.
    case hits([SearchHit])
    /// Items whose attributes changed and that still match (live queries).
    case updated([SearchHit])
    /// Items that disappeared or no longer match (live queries).
    case removed([ItemID])
    /// A folder that could not be read (SRCH-032).
    case skippedFolder(SkippedFolder)
    /// An archive that could not be searched (SRCH-017).
    case skippedArchive(SkippedArchive)
    /// Folders and items examined so far (increments).
    case scanned(folders: Int, items: Int)
    /// The initial gathering is complete; live backends keep reporting changes afterwards.
    case gathered
}

/// Runs one sub-plan of a search (SRCH-099).
public protocol SearchBackend: Sendable {
    /// Streams the events of the sub-plan; cancelling the consumer stops the backend.
    func run(_ subPlan: SearchSubPlan, job: SearchJob) -> AsyncThrowingStream<BackendEvent, any Error>
}

/// Everything a backend needs to evaluate one search.
public struct SearchJob: Sendable {
    /// The request as the user made it.
    public var request: SearchRequest
    /// The parsed query.
    public var query: SearchQuery
    /// The settings snapshot.
    public var settings: SearchSettings
    /// The whole plan (implicit filters, other sub-plans).
    public var plan: SearchPlan
    /// The user's home folder (Trash and Library rules).
    public var homeDirectory: URL
    /// Reads extended properties of candidates.
    public var metadata: MetadataProvider
    /// Content matching in crawled scopes.
    public var contentMatcher: ContentMatcher
    /// Content phrase verification of Spotlight candidates (first 500, SRCH-037).
    public var phraseVerifier: ContentMatcher
    /// Searches archives met by the crawler or found by the Spotlight follow-up pass.
    public var archives: ArchiveSearchProvider?
    /// Whether live backends keep running after gathering (`search.liveResults`; tag views always).
    public var isLive: Bool

    /// Creates a job.
    public init(
        request: SearchRequest, query: SearchQuery, settings: SearchSettings, plan: SearchPlan, homeDirectory: URL, metadata: MetadataProvider,
        contentMatcher: ContentMatcher, phraseVerifier: ContentMatcher, archives: ArchiveSearchProvider?, isLive: Bool
    ) {
        self.request = request
        self.query = query
        self.settings = settings
        self.plan = plan
        self.homeDirectory = homeDirectory
        self.metadata = metadata
        self.contentMatcher = contentMatcher
        self.phraseVerifier = phraseVerifier
        self.archives = archives
        self.isLive = isLive
    }

    /// Whether hidden items are returned (SRCH-031).
    public var includesHiddenItems: Bool { settings.showsHiddenItems || request.options.includesHiddenItems }

    /// The matcher of a sub-plan.
    func matcher(for subPlan: SearchSubPlan, contentMatcher: ContentMatcher? = nil) -> SearchMatcher {
        SearchMatcher(
            query: query, settings: settings, matchesContentsForTerms: subPlan.matchesContentsForTerms, implicitFilter: plan.implicitFilter,
            contentMatcher: contentMatcher ?? self.contentMatcher
        )
    }

    /// The system folders skipped while *System Files* is off, except the ones that contain a
    /// root of the sub-plan (a search started inside `/Library` keeps its subtree, SRCH-067).
    func systemFolders(for subPlan: SearchSubPlan) -> [String] {
        // Tag views skip package contents only (SEARCH-G007), not the system folders.
        guard !subPlan.includesSystemFiles, subPlan.backend != .tag else { return [] }
        var volumeRoots = Set<String>()
        if let volumeRoot = subPlan.volumeRoot { volumeRoots.insert(SearchPaths.path(of: volumeRoot)) }
        if subPlan.spotlightScopes.contains(where: { if case .folder = $0 { return false } else { return true } }) { volumeRoots.insert("/") }
        if volumeRoots.isEmpty { volumeRoots.insert("/") }
        var folders: [String] = []
        for root in volumeRoots.sorted() {
            for folder in SearchPaths.systemFolders(volumeRoot: root, homeDirectory: homeDirectory) where !folders.contains(folder) {
                folders.append(folder)
            }
        }
        let roots = subPlan.roots.map { SearchPaths.canonicalPath($0.path(percentEncoded: false)) }
        return folders.filter { folder in !roots.contains { SearchPaths.isPath($0, inside: folder) } }
    }

    /// The result filter of a sub-plan.
    func resultFilter(for subPlan: SearchSubPlan, roots: [URL]? = nil) -> ResultFilter {
        ResultFilter(
            showsHiddenItems: subPlan.includesHiddenItems, includesSystemFiles: subPlan.includesSystemFiles, searchesTrash: subPlan.searchesTrash,
            homeDirectory: homeDirectory, roots: roots ?? subPlan.roots, directChildrenOnly: !subPlan.isRecursive,
            systemFolders: systemFolders(for: subPlan)
        )
    }
}
