import ExplorerCore
import Foundation

/// The `search.*` and `view.*` settings that influence how a search runs, captured when the
/// search starts (a running search keeps its snapshot, SEARCH-G001).
///
/// The request's ``SearchOptions`` carry the per-search toggles (File Contents, System Files,
/// Zipped Folders, use of the index, hidden items); this value carries everything else.
public struct SearchSettings: Sendable, Hashable {
    /// `view.showHiddenItems` (SRCH-031).
    public var showsHiddenItems: Bool
    /// `view.showFileNameExtensions` (SRCH-049: `name:` ignores hidden extensions).
    public var showsFileNameExtensions: Bool
    /// `view.calculateFolderSizes` (folders with a known size match `size:`).
    public var calculatesFolderSizes: Bool
    /// `search.nameMatching` (SRCH-034).
    public var nameMatching: AQSEvaluator.NameMatching
    /// `search.distinguishDiacritics` (SRCH-103).
    public var distinguishesDiacritics: Bool
    /// `search.fuzzyNames` (SRCH-038).
    public var fuzzyNames: Bool
    /// `search.verifyExactPhrases` (SRCH-037).
    public var verifiesExactPhrases: Bool
    /// `search.bypassIndex` (SRCH-070).
    public var bypassesIndex: Bool
    /// `search.thisMacIncludesNonIndexedDrives` (SRCH-012).
    public var thisMacIncludesNonIndexedDrives: Bool
    /// `search.thisMacPersonalFoldersOnly` (SRCH-101).
    public var thisMacPersonalFoldersOnly: Bool
    /// `search.tagViewsIncludeServers` (SEARCH-G007).
    public var tagViewsIncludeServers: Bool
    /// `search.contentFileSizeLimitMB` (SRCH-066), clamped to 1–10,000.
    public var contentFileSizeLimitMB: Int
    /// `search.contentTypes` (SRCH-072).
    public var contentExtractors: Set<AppSettings.ContentExtractor>
    /// `search.textInImages` (SRCH-072).
    public var searchesTextInImages: Bool
    /// `search.nameIndex.enabled` (SRCH-106).
    public var usesNameIndex: Bool
    /// `search.liveResults` (SRCH-028); tag views are always live.
    public var liveResults: Bool

    /// Creates settings; the defaults are those of Appendix B.
    public init(
        showsHiddenItems: Bool = false,
        showsFileNameExtensions: Bool = true,
        calculatesFolderSizes: Bool = false,
        nameMatching: AQSEvaluator.NameMatching = .anywhere,
        distinguishesDiacritics: Bool = false,
        fuzzyNames: Bool = false,
        verifiesExactPhrases: Bool = true,
        bypassesIndex: Bool = false,
        thisMacIncludesNonIndexedDrives: Bool = true,
        thisMacPersonalFoldersOnly: Bool = false,
        tagViewsIncludeServers: Bool = false,
        contentFileSizeLimitMB: Int = 100,
        contentExtractors: Set<AppSettings.ContentExtractor> = Set(AppSettings.ContentExtractor.defaultSelection),
        searchesTextInImages: Bool = false,
        usesNameIndex: Bool = false,
        liveResults: Bool = true
    ) {
        self.showsHiddenItems = showsHiddenItems
        self.showsFileNameExtensions = showsFileNameExtensions
        self.calculatesFolderSizes = calculatesFolderSizes
        self.nameMatching = nameMatching
        self.distinguishesDiacritics = distinguishesDiacritics
        self.fuzzyNames = fuzzyNames
        self.verifiesExactPhrases = verifiesExactPhrases
        self.bypassesIndex = bypassesIndex
        self.thisMacIncludesNonIndexedDrives = thisMacIncludesNonIndexedDrives
        self.thisMacPersonalFoldersOnly = thisMacPersonalFoldersOnly
        self.tagViewsIncludeServers = tagViewsIncludeServers
        self.contentFileSizeLimitMB = min(max(contentFileSizeLimitMB, 1), 10_000)
        self.contentExtractors = contentExtractors
        self.searchesTextInImages = searchesTextInImages
        self.usesNameIndex = usesNameIndex
        self.liveResults = liveResults
    }

    /// The snapshot of the current settings.
    public init(_ settings: AppSettings) {
        self.init(
            showsHiddenItems: settings[AppSettings.Keys.viewShowHiddenItems],
            showsFileNameExtensions: settings[AppSettings.Keys.viewShowFileNameExtensions],
            calculatesFolderSizes: settings[AppSettings.Keys.viewCalculateFolderSizes],
            nameMatching: settings[AppSettings.Keys.searchNameMatching] == .wordStart ? .wordStart : .anywhere,
            distinguishesDiacritics: settings[AppSettings.Keys.searchDistinguishDiacritics],
            fuzzyNames: settings[AppSettings.Keys.searchFuzzyNames],
            verifiesExactPhrases: settings[AppSettings.Keys.searchVerifyExactPhrases],
            bypassesIndex: settings[AppSettings.Keys.searchBypassIndex],
            thisMacIncludesNonIndexedDrives: settings[AppSettings.Keys.searchThisMacIncludesNonIndexedDrives],
            thisMacPersonalFoldersOnly: settings[AppSettings.Keys.searchThisMacPersonalFoldersOnly],
            tagViewsIncludeServers: settings[AppSettings.Keys.searchTagViewsIncludeServers],
            contentFileSizeLimitMB: settings[AppSettings.Keys.searchContentFileSizeLimitMB],
            contentExtractors: Set(settings[AppSettings.Keys.searchContentTypes]),
            searchesTextInImages: settings[AppSettings.Keys.searchTextInImages],
            usesNameIndex: settings[AppSettings.Keys.searchNameIndexEnabled],
            liveResults: settings[AppSettings.Keys.searchLiveResults]
        )
    }

    /// The content size limit in bytes.
    public var contentFileSizeLimit: Int64 { Int64(contentFileSizeLimitMB) * 1_048_576 }

    /// The evaluator options for these settings.
    func evaluatorOptions(matchesContentsForTerms: Bool) -> AQSEvaluator.Options {
        AQSEvaluator.Options(
            nameMatching: nameMatching,
            distinguishesDiacritics: distinguishesDiacritics,
            fuzzyNames: fuzzyNames,
            showsFileNameExtensions: showsFileNameExtensions,
            matchesContentsForTerms: matchesContentsForTerms,
            calculatesFolderSizes: calculatesFolderSizes
        )
    }
}

extension SearchOptions {
    /// The per-search toggles as a snapshot of the settings (Search Options menu, Settings ▸
    /// Search): File Contents (`search.alwaysSearchContents`), System Files
    /// (`search.includeSystemFiles`), Zipped Folders (`search.includeCompressedFiles`) and the
    /// index (`search.bypassIndex`).
    public init(snapshotOf settings: AppSettings, includesSubfolders: Bool = true, includesHiddenItems: Bool = false) {
        self.init(
            includesSubfolders: includesSubfolders,
            includesFileContents: settings[AppSettings.Keys.searchAlwaysSearchContents],
            includesSystemFiles: settings[AppSettings.Keys.searchIncludeSystemFiles],
            includesArchives: settings[AppSettings.Keys.searchIncludeCompressedFiles],
            usesIndex: !settings[AppSettings.Keys.searchBypassIndex],
            includesHiddenItems: includesHiddenItems
        )
    }
}
