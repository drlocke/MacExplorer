import ExplorerCore
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation

/// What a tag view covers (SEARCH-G015): Spotlight finds tagged items only on indexed volumes.
public nonisolated struct TagViewCoverage: Hashable, Sendable {
    /// The mounted local volumes Spotlight does not index (the "Tagged items on drives
    /// Spotlight doesn't index" banner with [Scan These Drives]); network shares are never
    /// listed or scanned.
    public var unindexedVolumes: [VolumeRecord]
    /// Whether Spotlight indexes the startup volume (`false`: the full-view message with
    /// Spotlight Settings… and [Scan Home Folder]).
    public var isStartupVolumeIndexed: Bool
    /// The startup volume's name ("Macintosh HD") for the full-view message.
    public var startupVolumeName: String?
    /// The folders the tag view scans in addition to Spotlight (after Scan These Drives or Scan
    /// Home Folder).
    public var scannedRoots: [URL]

    /// A coverage.
    public init(unindexedVolumes: [VolumeRecord] = [], isStartupVolumeIndexed: Bool = true, startupVolumeName: String? = nil,
                scannedRoots: [URL] = []) {
        self.unindexedVolumes = unindexedVolumes
        self.isStartupVolumeIndexed = isStartupVolumeIndexed
        self.startupVolumeName = startupVolumeName
        self.scannedRoots = scannedRoots
    }

    /// Whether the banner about non-indexed drives applies (drives left to scan).
    public var offersDriveScan: Bool {
        let scanned = Set(scannedRoots.map(\.modelPath))
        return unindexedVolumes.contains { !scanned.contains($0.mountPoint.modelPath) }
    }

    /// "Tagged items on drives Spotlight doesn’t index aren’t shown: USB and Backup." (the banner).
    public var bannerText: String? {
        guard offersDriveScan else { return nil }
        let names = unindexedVolumes.map { VolumeNaming.displayName(for: $0) }
        let formatter = ListFormatter()
        formatter.locale = LocalizationOverride.formattingLocale
        return loc("location.tag.unindexedDrives \(formatter.string(from: names) ?? names.joined(separator: ", "))")
    }

    /// "Scan These Drives (slower)" / „Diese Laufwerke durchsuchen (langsamer)“.
    public static var scanDrivesTitle: String { loc("location.tag.scanDrives") }
    /// "Tags can’t be shown because Spotlight indexing is turned off for “Macintosh HD”." (the
    /// full-view message while the startup volume is not indexed), `nil` while it is.
    public var startupNotIndexedMessage: String? {
        guard !isStartupVolumeIndexed else { return nil }
        return loc("location.tag.startupNotIndexed \(startupVolumeName ?? "")")
    }
    /// "Scan Home Folder (slower)" / „Benutzerordner durchsuchen (langsamer)“.
    public static var scanHomeTitle: String { loc("location.tag.scanHome") }
}

/// The provider of tag views `Location.tag` and of `Location.allTags` (MAC-G020, SEARCH-G011,
/// SEARCH-G014).
///
/// - A tag view runs the live tag query of ExplorerSearch for the registry spelling of the tag
///   (always live, `search.liveResults` does not apply); dropping items applies the tag.
/// - All Tags lists every registry tag with its colour and item count; opening one shows its
///   view, dropping onto one applies it (MAC-G021).
public final class TagLocationProvider: LocationProvider {
    public let identifier = "tag"
    private let runner: any SearchRunning
    private let store: TagRegistryStore
    private let usage: (any TagUsageReading)?
    private let scheduler: any ModelScheduling
    /// The current settings (search options of the query).
    public var settings: () -> AppSettings
    /// The mounted volumes (SEARCH-G015 coverage).
    public var volumes: () -> VolumeList = { VolumeList() }
    /// The Spotlight state of volumes (`nil`: every volume counts as indexed).
    public var indexState: (any SpotlightIndexStateReading)?
    /// The home folder (Scan Home Folder).
    public var homeDirectory = URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
    /// The folders scanned in addition to Spotlight, per tag (normalized name).
    private var scanRoots: [String: [URL]] = [:]

    /// A provider.
    public init(runner: any SearchRunning, store: TagRegistryStore, usage: (any TagUsageReading)?, scheduler: any ModelScheduling,
                settings: @escaping () -> AppSettings) {
        self.runner = runner
        self.store = store
        self.usage = usage
        self.scheduler = scheduler
        self.settings = settings
    }

    // MARK: Coverage (SEARCH-G015)

    /// What the view of `tag` covers: the local volumes Spotlight does not index, whether the
    /// startup volume is indexed, and what the view scans in addition.
    public func coverage(for tag: TagRef) async -> TagViewCoverage {
        let scanned = scanRoots[TagRef(name: tag.name).normalizedName] ?? []
        guard let indexState else { return TagViewCoverage(scannedRoots: scanned) }
        var unindexed: [VolumeRecord] = []
        var startupIndexed = true
        var startupName: String?
        for volume in volumes().volumes where volume.isLocal && !volume.isNetworkVolume {
            let indexed = await indexState.isIndexed(volumeAt: volume.mountPoint, isLocal: true)
            if volume.isStartupVolume {
                startupIndexed = indexed != false
                startupName = VolumeNaming.displayName(for: volume)
            } else if indexed == false {
                unindexed.append(volume)
            }
        }
        return TagViewCoverage(unindexedVolumes: unindexed, isStartupVolumeIndexed: startupIndexed, startupVolumeName: startupName,
                               scannedRoots: scanned)
    }

    /// Scan These Drives / Scan Home Folder: the view of `tag` also crawls `roots` (slower,
    /// never network shares) from its next run on; the tab refreshes to apply it.
    public func scan(_ roots: [URL], for tag: TagRef) {
        let key = TagRef(name: tag.name).normalizedName
        var current = scanRoots[key] ?? []
        for root in roots where !current.contains(where: { $0.modelPath == root.modelPath }) { current.append(root) }
        scanRoots[key] = current
    }

    /// The folders the view of `tag` scans in addition to Spotlight.
    public func scannedRoots(for tag: TagRef) -> [URL] {
        scanRoots[TagRef(name: tag.name).normalizedName] ?? []
    }

    public func handles(_ location: Location) -> Bool {
        switch location {
        case .tag, .allTags: true
        default: false
        }
    }

    public func capabilities(for location: Location) -> LocationCapabilities {
        switch location {
        case .tag(let tag):
            return LocationCapabilities(
                canCreateItems: false, canPaste: false, canRenameItems: true, canMoveItemsToTrash: true, canDeleteItems: true, canCutItems: true,
                dropBehavior: .addTag(canonicalTag(tag)), pasteDestination: nil, isSpringTarget: false, supportsSearch: true, supportsFilters: true,
                supportsHiddenItems: false, isLive: true, hasSections: false, viewTemplate: .tagResults, itemsComeFromSeveralFolders: true
            )
        default:
            return LocationCapabilities(
                canCreateItems: false, canPaste: false, canRenameItems: false, canMoveItemsToTrash: false, canDeleteItems: false, canCutItems: false,
                dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: false, supportsSearch: true, supportsFilters: true,
                supportsHiddenItems: false, isLive: true, hasSections: false, viewTemplate: .allTags, itemsComeFromSeveralFolders: false
            )
        }
    }

    /// The registry spelling and colour of a tag (SEARCH-G013 rule 2).
    public func canonicalTag(_ tag: TagRef) -> TagRef {
        let canonical = store.canonicalTag(for: tag.name)
        return canonical.color == .none && tag.color != .none ? TagRef(name: canonical.name, color: tag.color) : canonical
    }

    /// The search request of a tag view.
    public func request(for tag: TagRef) -> SearchRequest {
        SearchRequest(query: "", scope: .tag(canonicalTag(tag)))
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        switch location {
        case .tag(let tag):
            let request = request(for: tag)
            let runner = runner
            let scheduler = scheduler
            let settings = settings
            let session = SearchResultsSession(request: request, run: SearchRun(request: request), runner: runner, scheduler: scheduler,
                                               settings: settings, locations: SearchEngine.Locations(), seed: nil, alwaysLive: true)
            let store = store
            session.tagColor = { store.entry(named: $0)?.color ?? .none }
            // Scan These Drives takes effect with the next run (refresh) of the view.
            session.locationsProvider = { [weak self] in SearchEngine.Locations(tagScanRoots: self?.scannedRoots(for: tag) ?? []) }
            return session
        case .allTags:
            let store = store
            let usage = usage
            return ComputedLocationSession(scheduler: scheduler, observe: { changed in
                [.observing(store.changes(), skipsFirst: true) { _ in changed() }]
            }, compute: {
                let counts = await usage?.tagUsage() ?? []
                return LocationSnapshot(items: Self.allTagsItems(entries: store.entries, usage: counts))
            })
        default:
            return EmptyLocationSession()
        }
    }

    /// The items of All Tags: every registry tag with its colour and item count.
    public nonisolated static func allTagsItems(entries: [TagRegistryEntry], usage: [TagRegistryStore.TagUsage]) -> [FileItem] {
        let counts = Dictionary(usage.map { (TagRef(name: $0.name).normalizedName, $0.itemCount) }, uniquingKeysWith: { $0 + $1 })
        return entries.map { entry in
            let ref = entry.tagRef
            var extra: [PropertyKey: PropertyValue] = [:]
            if let count = counts[ref.normalizedName] { extra[.itemCount] = .integer(Int64(count)) }
            return VirtualItems.item(id: VirtualItems.id("tag", ref.normalizedName), target: .location(.tag(ref)), name: entry.name,
                                     symbolName: entry.color == .none ? "circle" : "circle.fill", typeDescription: loc("location.tag.type"),
                                     tags: [FinderTag(name: entry.name, color: entry.color)], extra: extra)
        }
    }

    /// Whether a tag is still used on this Mac: a registry favourite or a name in the Spotlight
    /// value list. A tag view whose hits drained to zero shows the "no longer used" state when
    /// this is false (SEARCH-G014).
    public func isTagInUse(_ tag: TagRef) async -> Bool {
        let name = TagRef(name: tag.name).normalizedName
        if store.favorites.contains(where: { $0.tagRef.normalizedName == name }) { return true }
        guard let usage else { return true }
        return await usage.tagUsage().contains { TagRef(name: $0.name).normalizedName == name && $0.itemCount > 0 }
    }

    /// "The tag “Red” is no longer used on this Mac." (SEARCH-G014).
    public nonisolated static func noLongerUsedMessage(tagName: String) -> String { loc("location.tag.noLongerUsed \(tagName)") }
    /// "Show All Tags" (the button of the no-longer-used and empty states).
    public nonisolated static var showAllTagsTitle: String { loc("location.tag.showAllTags") }
}

extension TabModel {
    /// The coverage of the tag view this tab shows (SEARCH-G015), `nil` for other locations.
    public func tagViewCoverage() async -> TagViewCoverage? {
        guard case .tag(let tag) = location, let provider = app.virtualProviders.tag else { return nil }
        return await provider.coverage(for: tag)
    }

    /// Scan These Drives (SEARCH-G015): the tag view also crawls the local volumes Spotlight
    /// does not index, and runs again.
    public func scanUnindexedDrivesForTag() async {
        guard case .tag(let tag) = location, let provider = app.virtualProviders.tag else { return }
        let coverage = await provider.coverage(for: tag)
        guard !coverage.unindexedVolumes.isEmpty else { return }
        provider.scan(coverage.unindexedVolumes.map(\.mountPoint), for: tag)
        refresh()
    }

    /// Scan Home Folder (SEARCH-G015, startup volume not indexed): the tag view also crawls the
    /// home folder, and runs again.
    public func scanHomeFolderForTag() {
        guard case .tag(let tag) = location, let provider = app.virtualProviders.tag else { return }
        provider.scan([provider.homeDirectory], for: tag)
        refresh()
    }
}

/// Opens `.savedSearch` files (SRCH-090, SRCH-091, SEARCH-G016): MacExplorer searches re-run
/// their request (tag views restore the tag view); Finder smart folders run their raw Spotlight
/// query verbatim in their scopes (`SearchRequest.finderSmartFolder`), and the search box shows
/// the raw query read-only (``SearchSession/isQueryEditable``).
public final class SavedSearchProvider {
    /// What opening a saved search shows.
    public struct Opening: Hashable, Sendable {
        /// The location (a search, or a tag view).
        public var location: Location
        /// The saved results view (applied by the tab when present).
        public var view: ViewSettings.Preset?
    }

    private let store: SavedSearchStore
    /// The home folder that `kMDQueryScopeHome` of a Finder smart folder stands for.
    private let homeDirectory: URL

    /// A provider over the saved-search store; `homeDirectory` defaults to the user's.
    public init(store: SavedSearchStore, homeDirectory: URL? = nil) {
        self.store = store
        self.homeDirectory = homeDirectory ?? URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
    }

    /// Whether a file is a saved search.
    public nonisolated static func isSavedSearch(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == SavedSearchStore.fileExtension.lowercased()
    }

    /// Reads a saved search; throws ``ExplorerError`` `unsupported` for a Finder smart folder
    /// without a query and `readFailed`/`corrupt` for unreadable files.
    public func opening(ofSavedSearchAt url: URL) async throws -> Opening {
        switch try await store.read(url) {
        case .macExplorer(let search):
            return Opening(location: search.location, view: search.view)
        case .finder(let smartFolder):
            let raw = smartFolder.rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else {
                throw ExplorerError(.unsupported, url: url, itemName: (url.lastPathComponent as NSString).deletingPathExtension)
            }
            let request = SearchRequest.finderSmartFolder(rawQuery: raw, searchScopes: smartFolder.searchScopes, homeDirectory: homeDirectory)
            return Opening(location: .search(request), view: nil)
        }
    }
}
