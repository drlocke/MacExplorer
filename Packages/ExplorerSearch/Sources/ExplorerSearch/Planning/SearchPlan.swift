import ExplorerCore
import Foundation

/// Where a Spotlight query looks (`NSMetadataQuery.searchScopes`).
public enum SpotlightScope: Sendable, Hashable {
    /// `NSMetadataQueryLocalComputerScope`: every local volume (This Mac, tag views).
    case localComputer
    /// `NSMetadataQueryIndexedLocalComputerScope`: indexed local volumes only (Home, SRCH-014).
    case indexedLocalComputer
    /// `NSMetadataQueryIndexedNetworkScope`: servers with Spotlight server search.
    case indexedNetwork
    /// One folder and its subfolders.
    case folder(URL)
}

/// One unit of work of a search: one backend over some roots (SRCH-099).
public struct SearchSubPlan: Sendable, Hashable {
    /// The backend of a sub-plan.
    public enum Backend: String, Sendable, Hashable, CaseIterable {
        /// The Spotlight index.
        case spotlight
        /// The folder crawler.
        case crawler
        /// MacExplorer's name index (SRCH-106) as the listing source.
        case nameIndex
        /// The entries of one archive (a search inside an opened archive, SRCH-017).
        case archive
        /// A live tag query (SEARCH-G007, SEARCH-G010).
        case tag
    }

    /// The backend that runs the sub-plan.
    public var backend: Backend
    /// Crawler and name index: the folders to walk. Spotlight: the folder scopes (also in
    /// ``spotlightScopes``). Archive: the archive.
    public var roots: [URL]
    /// Spotlight and tag sub-plans: the query scopes.
    public var spotlightScopes: [SpotlightScope]
    /// Whether subfolders are searched (SRCH-010) or only direct children (SRCH-011).
    public var isRecursive: Bool
    /// The mount point of the roots' volume (volume-relative system folders, SRCH-067).
    public var volumeRoot: URL?
    /// The performance class of the roots' volume (parallelism, metadata policy).
    public var volumeClass: VolumeClass
    /// Bare terms also match file contents (always for Spotlight; crawler with *File Contents*).
    public var matchesContentsForTerms: Bool
    /// *System Files*: system folders and package contents are searched (SRCH-067).
    public var includesSystemFiles: Bool
    /// *Zipped (Compressed) Folders*: archives met are searched (SRCH-068).
    public var includesArchives: Bool
    /// Hidden items are returned (SRCH-031).
    public var includesHiddenItems: Bool
    /// The crawl may cross mount points (This Mac only, SRCH-033).
    public var crossesMountPoints: Bool
    /// The roots are Trash folders: `.Trashes` is not skipped (SRCH-018).
    public var searchesTrash: Bool
    /// The archive and the folder inside it (archive sub-plans).
    public var archiveInnerPath: String?
    /// The tag of a tag sub-plan.
    public var tag: TagRef?
    /// Concurrent directory reads (SSD 8, rotational 2, network 2; SRCH-033, SRCH-016).
    public var parallelism: Int

    /// Creates a sub-plan; the defaults describe a recursive local crawl.
    public init(
        backend: Backend, roots: [URL] = [], spotlightScopes: [SpotlightScope] = [], isRecursive: Bool = true, volumeRoot: URL? = nil,
        volumeClass: VolumeClass = .localFast, matchesContentsForTerms: Bool = false, includesSystemFiles: Bool = true,
        includesArchives: Bool = false, includesHiddenItems: Bool = false, crossesMountPoints: Bool = false, searchesTrash: Bool = false,
        archiveInnerPath: String? = nil, tag: TagRef? = nil, parallelism: Int? = nil
    ) {
        self.backend = backend
        self.roots = roots
        self.spotlightScopes = spotlightScopes
        self.isRecursive = isRecursive
        self.volumeRoot = volumeRoot
        self.volumeClass = volumeClass
        self.matchesContentsForTerms = matchesContentsForTerms
        self.includesSystemFiles = includesSystemFiles
        self.includesArchives = includesArchives
        self.includesHiddenItems = includesHiddenItems
        self.crossesMountPoints = crossesMountPoints
        self.searchesTrash = searchesTrash
        self.archiveInnerPath = archiveInnerPath
        self.tag = tag
        self.parallelism = parallelism ?? SearchPlanner.parallelism(for: volumeClass)
    }

    /// The source this sub-plan reports its hits with.
    public var source: SearchSource {
        switch backend {
        case .spotlight, .tag: .spotlight
        case .crawler: .crawler
        case .nameIndex: .nameIndex
        case .archive: .archive
        }
    }
}

/// The sub-plans of one search (SRCH-099).
public struct SearchPlan: Sendable, Hashable {
    /// One sub-plan per backend and root group.
    public var subPlans: [SearchSubPlan]
    /// Roots crawled because Spotlight does not index them (SRCH-022; empty with the index bypassed).
    public var nonIndexedRoots: [URL]
    /// Whether a network location is crawled ("Searching network location…", SRCH-016).
    public var searchesNetwork: Bool
    /// An absolute `path:` restriction compiled into the scope (SRCH-063).
    public var pathRestriction: URL?
    /// A condition every result must also meet (the Gallery's photos and videos, SRCH-018).
    public var implicitFilter: SearchQuery?

    /// Creates a plan.
    public init(
        subPlans: [SearchSubPlan] = [], nonIndexedRoots: [URL] = [], searchesNetwork: Bool = false, pathRestriction: URL? = nil,
        implicitFilter: SearchQuery? = nil
    ) {
        self.subPlans = subPlans
        self.nonIndexedRoots = nonIndexedRoots
        self.searchesNetwork = searchesNetwork
        self.pathRestriction = pathRestriction
        self.implicitFilter = implicitFilter
    }

    /// Whether nothing will be searched.
    public var isEmpty: Bool { subPlans.isEmpty }

    /// The backends of the sub-plans.
    public var backends: [SearchSubPlan.Backend] { subPlans.map(\.backend) }

    /// The sub-plans of one backend.
    public func subPlans(_ backend: SearchSubPlan.Backend) -> [SearchSubPlan] {
        subPlans.filter { $0.backend == backend }
    }
}
