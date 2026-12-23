import ExplorerCore
import Foundation

/// The backend that produced a hit (SRCH-099: "Searched with Spotlight", "Searched by scanning
/// folders").
public enum SearchSource: String, Sendable, Hashable, Codable, CaseIterable {
    /// The Spotlight index (`NSMetadataQuery`).
    case spotlight
    /// MacExplorer's folder crawler (non-indexed locations, bypassed index).
    case crawler
    /// Entries inside archives (SRCH-017).
    case archive
    /// MacExplorer's own name index (SRCH-106).
    case nameIndex
}

/// One search result: the item plus how it was found (SRCH-099, SRCH-025).
public struct SearchHit: Sendable, Hashable, Identifiable {
    /// The item. Archive entries have `kind == .archiveEntry`/`.archiveFolder`, the archive's URL
    /// and `archivePath`; their `extra[.folder]` holds "archive.zip/sub" (SRCH-017, SRCH-023).
    /// `extra[.searchRank]` holds ``rank``.
    public var item: FileItem
    /// Every backend that reported the item (a file found by Spotlight and the crawler appears
    /// once with both sources).
    public var sources: Set<SearchSource>
    /// Where the query matched ("Matched in: Name", SRCH-099).
    public var matchedIn: Set<AQSEvaluator.MatchedIn>
    /// The item matched only through fuzzy name matching (SRCH-038); it ranks below exact hits.
    public var isFuzzy: Bool
    /// The relevance score 0–1000 (SRCH-025, `searchRank`).
    public var rank: Int
    /// Spotlight's content relevance 0–1 for content queries (`NSMetadataQueryResultContentRelevanceAttribute`).
    public var contentRelevance: Double?

    /// Creates a hit.
    public init(
        item: FileItem, sources: Set<SearchSource>, matchedIn: Set<AQSEvaluator.MatchedIn> = [], isFuzzy: Bool = false,
        rank: Int = 0, contentRelevance: Double? = nil
    ) {
        self.item = item
        self.sources = sources
        self.matchedIn = matchedIn
        self.isFuzzy = isFuzzy
        self.rank = rank
        self.contentRelevance = contentRelevance
    }

    /// The item's identity.
    public var id: ItemID { item.id }

    /// The "Matched in:" values in display order (Name, Tags, Contents, Property).
    public var orderedMatchedIn: [AQSEvaluator.MatchedIn] {
        AQSEvaluator.MatchedIn.allCases.filter { matchedIn.contains($0) }
    }
}

/// Why a folder could not be searched (SRCH-032).
public enum SkippedFolderReason: String, Sendable, Hashable, Codable, CaseIterable {
    /// POSIX permissions (`EACCES`).
    case permissionDenied
    /// macOS privacy protection (`EPERM`/TCC): "Grant Full Disk Access…" applies.
    case privacyDenied
    /// A network path did not answer (timeout, connection lost).
    case unreachable
    /// The folder disappeared during the search.
    case notFound
    /// Any other read error.
    case readFailed
}

/// A folder the crawler skipped.
public struct SkippedFolder: Sendable, Hashable {
    /// The skipped folder.
    public var url: URL
    /// Why it was skipped.
    public var reason: SkippedFolderReason

    /// Creates a skipped folder.
    public init(url: URL, reason: SkippedFolderReason) {
        self.url = url
        self.reason = reason
    }
}

/// Why an archive was not searched (SRCH-017).
public enum SkippedArchiveReason: String, Sendable, Hashable, Codable, CaseIterable {
    /// Entry names are encrypted (7z/RAR header encryption) or the archive needs a password.
    case encrypted
    /// More than ``ArchiveSearchProvider/Limits/maximumEntries`` entries.
    case tooManyEntries
    /// A declared uncompressed/compressed ratio above ``ArchiveSearchProvider/Limits/maximumCompressionRatio`` (DEV-090).
    case suspiciousCompressionRatio
    /// The archive could not be listed (corrupt, unsupported format).
    case unreadable
    /// The archive is only in the cloud; a search never downloads it (DEV-067).
    case cloudOnly
}

/// An archive the archive search skipped.
public struct SkippedArchive: Sendable, Hashable {
    /// The skipped archive.
    public var url: URL
    /// Why it was skipped.
    public var reason: SkippedArchiveReason

    /// Creates a skipped archive.
    public init(url: URL, reason: SkippedArchiveReason) {
        self.url = url
        self.reason = reason
    }
}

/// Progress of a running search (SRCH-020).
public struct SearchProgress: Sendable, Hashable {
    /// Results found so far (after de-duplication).
    public var hitCount: Int
    /// Folders the crawler has read.
    public var scannedFolders: Int
    /// Items the crawler and the name index have examined.
    public var scannedItems: Int
    /// Whether a network location is being crawled ("Searching network location…", SRCH-016).
    public var isSearchingNetwork: Bool

    /// Creates progress counters.
    public init(hitCount: Int = 0, scannedFolders: Int = 0, scannedItems: Int = 0, isSearchingNetwork: Bool = false) {
        self.hitCount = hitCount
        self.scannedFolders = scannedFolders
        self.scannedItems = scannedItems
        self.isSearchingNetwork = isSearchingNetwork
    }
}

/// What a finished (gathered) search reports besides its results (SRCH-022, SRCH-032, SRCH-099).
public struct SearchSummary: Sendable, Hashable {
    /// The backends that ran (status bar "Searched with Spotlight" / "Searched by scanning folders").
    public var sourcesUsed: Set<SearchSource>
    /// Roots crawled because Spotlight does not index them (non-indexed notice, SRCH-022); empty
    /// when the index was bypassed on purpose.
    public var nonIndexedRoots: [URL]
    /// Folders that could not be read (footnote "Some folders couldn't be searched.").
    public var skippedFolders: [SkippedFolder]
    /// Archives that were skipped ("Some archives couldn't be searched.").
    public var skippedArchives: [SkippedArchive]
    /// The number of results.
    public var hitCount: Int
    /// Whether a network location was crawled.
    public var searchedNetwork: Bool

    /// Creates a summary.
    public init(
        sourcesUsed: Set<SearchSource> = [], nonIndexedRoots: [URL] = [], skippedFolders: [SkippedFolder] = [],
        skippedArchives: [SkippedArchive] = [], hitCount: Int = 0, searchedNetwork: Bool = false
    ) {
        self.sourcesUsed = sourcesUsed
        self.nonIndexedRoots = nonIndexedRoots
        self.skippedFolders = skippedFolders
        self.skippedArchives = skippedArchives
        self.hitCount = hitCount
        self.searchedNetwork = searchedNetwork
    }

    /// Whether the "Grant Full Disk Access…" button applies: a skipped folder failed with `EPERM` (SRCH-032).
    public var needsFullDiskAccess: Bool {
        skippedFolders.contains { $0.reason == .privacyDenied }
    }

    /// The System Settings pane for Spotlight (SRCH-022, SRCH-069).
    public static let spotlightSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Spotlight-Settings.extension")
}

/// The events of a running search (SRCH-020, SRCH-028).
public enum SearchEvent: Sendable {
    /// The plan chose these sub-plans (first event).
    case planned(SearchPlan)
    /// New results, in batches (the first batch as soon as it exists, then at most every 200 ms
    /// or 500 hits).
    case added([SearchHit])
    /// Results whose attributes or sources changed (live updates, a second backend found them).
    case updated([SearchHit])
    /// Results that disappeared or no longer match (live updates).
    case removed([ItemID])
    /// Counters while gathering (at most 5 per second).
    case progress(SearchProgress)
    /// Every sub-plan finished gathering. Without live updates the stream ends after this event.
    case finished(SearchSummary)
}

// MARK: - Localized texts (SRCH-016, SRCH-020, SRCH-032, SRCH-099, SRCH-110)

extension SearchHit {
    /// "Matched in: Name, Contents" / „Übereinstimmung in: Name, Inhalt“ for the details pane
    /// (SRCH-099, SRCH-108); `nil` when nothing specific matched (restriction-only queries).
    public var matchedInText: String? {
        let names = orderedMatchedIn.map(\.localizedName)
        guard !names.isEmpty else { return nil }
        return loc("search.ui.matchedIn \(names.joined(separator: ", "))")
    }
}

extension SearchProgress {
    /// "Searching…" / „Suche läuft …“, or "Searching network location…" / „Netzwerkort wird
    /// durchsucht …“ while a network share is crawled (SRCH-016, SRCH-020).
    public var statusText: String {
        isSearchingNetwork ? loc("search.ui.status.network") : loc("search.ui.status.searching")
    }
}

extension SearchSummary {
    /// "Searched with Spotlight", "Searched by scanning folders" or both (SRCH-099).
    public var sourceStatusText: String? {
        let usedSpotlight = sourcesUsed.contains(.spotlight)
        let usedScanning = sourcesUsed.contains(.crawler) || sourcesUsed.contains(.nameIndex) || sourcesUsed.contains(.archive)
        switch (usedSpotlight, usedScanning) {
        case (true, true): return loc("search.ui.status.source.both")
        case (true, false): return loc("search.ui.status.source.spotlight")
        case (false, true): return loc("search.ui.status.source.crawler")
        case (false, false): return nil
        }
    }

    /// "Some folders couldn't be searched." when folders were skipped (SRCH-032).
    public var skippedFoldersMessage: String? {
        skippedFolders.isEmpty ? nil : loc("search.ui.skipped.folders")
    }

    /// "Some archives couldn't be searched." when archives were skipped (SRCH-017).
    public var skippedArchivesMessage: String? {
        skippedArchives.isEmpty ? nil : loc("search.ui.skipped.archives")
    }

    /// The title of the Full Disk Access button, when it applies (SRCH-032).
    public var grantFullDiskAccessTitle: String? {
        needsFullDiskAccess ? loc("search.ui.skipped.grantAccess") : nil
    }
}

extension SkippedFolderReason {
    /// The reason shown in the footnote's disclosure list (SRCH-032).
    public var localizedDescription: String {
        switch self {
        case .permissionDenied: loc("search.ui.skipped.reason.permissionDenied")
        case .privacyDenied: loc("search.ui.skipped.reason.privacyDenied")
        case .unreachable: loc("search.ui.skipped.reason.unreachable")
        case .notFound: loc("search.ui.skipped.reason.notFound")
        case .readFailed: loc("search.ui.skipped.reason.readFailed")
        }
    }
}

extension SkippedArchiveReason {
    /// The reason shown in the footnote's disclosure list (SRCH-017).
    public var localizedDescription: String {
        switch self {
        case .encrypted: loc("search.ui.skipped.reason.encrypted")
        case .tooManyEntries: loc("search.ui.skipped.reason.tooManyEntries")
        case .suspiciousCompressionRatio: loc("search.ui.skipped.reason.compressionRatio")
        case .unreadable: loc("search.ui.skipped.reason.unreadableArchive")
        case .cloudOnly: ExplorerError(.notDownloaded).message
        }
    }
}
