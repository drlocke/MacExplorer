import ExplorerCore
import ExplorerFileSystem
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// Why a Home entry is listed.
public nonisolated enum HomeEntryRole: String, Hashable, Sendable {
    /// A pinned Quick access folder (pin glyph, reorderable).
    case pinned
    /// A frequent folder after the pins (clock badge, PANE-042).
    case frequent
    /// A favourite file (PANE-045).
    case favorite
    /// A recently used file (PANE-046).
    case recent
    /// A favourite tag chip (MAC-G025).
    case tag
    /// A Recommended card (PANE-048).
    case recommended
    // Shared section entries (PANE-049) use the `favorite` role: their context menu is the
    // favourite file's (Appendix A §5.17) and the UI packages switch over this enum
    // exhaustively; their identities are `home.shared:<path>`.
}

/// Why a Recommended card is shown (PANE-048).
public nonisolated enum HomeRecommendationReason: String, Hashable, Sendable {
    /// Used at least 3 times within 14 days.
    case openedOften
    /// Added to Downloads within 7 days.
    case recentlyDownloaded
    /// Shared with the user through Messages, Mail or iCloud (only with
    /// `privacy.includeICloudFiles`).
    case sharedWithYou

    /// "You opened this often" / „Du hast diese Datei oft geöffnet“ …
    public var text: String {
        switch self {
        case .openedOften: loc("home.recommended.openedOften")
        case .recentlyDownloaded: loc("home.recommended.recentlyDownloaded")
        case .sharedWithYou: loc("home.recommended.sharedWithYou")
        }
    }
}

/// One entry of a Home section.
public nonisolated struct HomeEntry: Hashable, Sendable, Identifiable {
    /// The item; its identity is unique per section (`home.<role>:<path>`), its URL is the file's.
    public var item: FileItem
    /// Why it is listed.
    public var role: HomeEntryRole
    /// Whether the target exists (missing pins and favourites are dimmed, "Not available").
    public var isAvailable: Bool
    /// The pin of a pinned tile (Unpin, Move Up/Down, drag reordering).
    public var pinID: UUID?
    /// The tile subtitle: the `~`-abbreviated parent folder.
    public var subtitle: String?
    /// The reason line of a Recommended card.
    public var reason: HomeRecommendationReason?
    /// The item count of a tag chip.
    public var itemCount: Int?

    /// An entry (``HomeModel`` computes them; the Home page's tests build their own).
    public init(item: FileItem, role: HomeEntryRole, isAvailable: Bool, pinID: UUID? = nil, subtitle: String? = nil,
                reason: HomeRecommendationReason? = nil, itemCount: Int? = nil) {
        self.item = item
        self.role = role
        self.isAvailable = isAvailable
        self.pinID = pinID
        self.subtitle = subtitle
        self.reason = reason
        self.itemCount = itemCount
    }

    public var id: ItemID { item.id }
}

/// The Home page of the app (PANE-040 … PANE-050, MAC-G025, D-28): Quick access (pins, then
/// frequent folders), Tags, Favorites, Recent and the optional Recommended section, in the order
/// and visibility of `navigation.home.sections`, gated by the Privacy switches. Every window and
/// tab shows the same model; it updates live from the stores and the settings.
///
/// Section collapse state lives in `ui.home.expandedSections`. ``focusRecent(in:)`` implements
/// `go.recents` (D-33): Home with the Recent section expanded and focused.
@Observable
public final class HomeModel {
    /// The Quick access tiles: pins in pin order, then frequent folders.
    public private(set) var quickAccess: [HomeEntry] = []
    /// The favourite tag chips (only when tagged items exist).
    public private(set) var tags: [HomeEntry] = []
    /// The favourites, newest first.
    public private(set) var favorites: [HomeEntry] = []
    /// The recent files, newest first.
    public private(set) var recent: [HomeEntry] = []
    /// The Recommended cards (only with `privacy.showRecommended`).
    public private(set) var recommended: [HomeEntry] = []
    /// The iCloud Drive items shared with or by the user, newest first (PANE-049, only with
    /// `privacy.includeICloudFiles`): Name, Shared by, Date modified, Location.
    public private(set) var shared: [HomeEntry] = []
    /// Whether Spotlight does not index the home folder's volume, so Recent lists only files
    /// opened in MacExplorer (PANE-046: the section shows ``spotlightRecentsFootnote``).
    public private(set) var isSpotlightIndexingOff = false
    /// Whether the first computation finished.
    public private(set) var hasLoaded = false
    /// Increments with every change.
    public private(set) var revision = 0

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var tokens: [ObserverToken] = []
    @ObservationIgnored private let observers = ObserverList<Void>()
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshRequested = false
    @ObservationIgnored private let debounce: Debouncer
    @ObservationIgnored private var entriesByID: [ItemID: HomeEntry] = [:]

    /// The largest number of Recommended cards.
    public static let recommendationLimit = 8
    /// "You opened this often": at least this many opens (PANE-048) …
    public nonisolated static let openedOftenMinimumUseCount = 3
    /// … within this many days.
    public nonisolated static let openedOftenDays = 14
    /// "Recently downloaded": downloaded within this many days.
    public nonisolated static let recentDownloadDays = 7
    /// "Shared with you": received within this many days.
    public nonisolated static let sharedWithYouDays = 30
    /// The iCloud Drive files whose sharing state the Shared section reads (PANE-049).
    public nonisolated static let sharedCandidateLimit = 200

    init(app: AppModel) {
        self.app = app
        debounce = Debouncer(scheduler: app.scheduler, delay: 0.1)
    }

    // MARK: Lifecycle

    /// Whether the model observes its sources (it starts with the first Home session or the
    /// Windows 10 Quick access node).
    public var isActive: Bool { !tokens.isEmpty }

    /// Starts observing the stores and settings and computes the sections (idempotent).
    public func activate() {
        guard tokens.isEmpty, let app else { return }
        let stores = app.stores
        tokens.append(.observing(stores.quickAccess.changes(), skipsFirst: true) { [weak self] _ in self?.setNeedsRefresh() })
        tokens.append(.observing(stores.favorites.changes(), skipsFirst: true) { [weak self] _ in self?.setNeedsRefresh() })
        tokens.append(.observing(stores.recentItems.changes(), skipsFirst: true) { [weak self] _ in self?.setNeedsRefresh() })
        tokens.append(.observing(stores.tags.changes(), skipsFirst: true) { [weak self] _ in self?.setNeedsRefresh() })
        tokens.append(app.observeSettings(Self.observedKeys) { [weak self] in self?.setNeedsRefresh() })
        tokens.append(app.addObserver { [weak self] event in
            switch event {
            case .volumesChanged, .didBecomeActive: self?.setNeedsRefresh()
            default: break
            }
        })
        refresh()
    }

    /// Stops observing (tear-down).
    func deactivate() {
        for token in tokens { token.cancel() }
        tokens = []
        refreshTask?.cancel()
        refreshTask = nil
        debounce.cancel()
    }

    private static let observedKeys = [
        AppSettings.Keys.privacyShowRecentFiles.name, AppSettings.Keys.privacyShowFrequentFolders.name,
        AppSettings.Keys.privacyIncludeOtherAppsRecents.name, AppSettings.Keys.privacyIncludeICloudFiles.name,
        AppSettings.Keys.privacyShowRecommended.name, AppSettings.Keys.navigationHomeFrequentFolderLimit.name,
        AppSettings.Keys.navigationHomeRecentFileLimit.name, AppSettings.Keys.navigationHomeSections.name,
    ]

    /// Observes every recomputation.
    public func addObserver(_ handler: @escaping () -> Void) -> ObserverToken {
        observers.add { handler() }
    }

    /// Requests a recomputation (coalesced over 100 ms).
    public func setNeedsRefresh() {
        debounce.call { [weak self] in self?.refresh() }
    }

    /// Recomputes every section now (a running computation finishes first).
    public func refresh() {
        guard refreshTask == nil else {
            refreshRequested = true
            return
        }
        guard let inputs = makeInputs() else { return }
        refreshTask = Task { [weak self] in
            // The gathering runs without the model: the app may be released meanwhile.
            let gathered = await Self.gather(inputs)
            guard let self else { return }
            self.apply(gathered)
            self.refreshTask = nil
            if self.refreshRequested {
                self.refreshRequested = false
                self.refresh()
            }
        }
    }

    /// Waits until the sections are computed (the first Home load, tests).
    public func waitUntilLoaded() async {
        activate()
        while let task = refreshTask { await task.value }
    }

    // MARK: Sections

    /// The sections shown, in the order of `navigation.home.sections`: hidden sections, Recent
    /// with `privacy.showRecentFiles` off, Recommended with `privacy.showRecommended` off and
    /// empty Recommended, Tags and Shared sections are left out; an empty Favorites section
    /// stays (it shows its hint).
    public var visibleSections: [AppSettings.HomeSectionID] {
        let settings = app?.settings ?? AppSettings()
        return settings[AppSettings.Keys.navigationHomeSections].filter(\.visible).map(\.id).filter { id in
            switch id {
            case .recommended: settings[AppSettings.Keys.privacyShowRecommended] && !recommended.isEmpty
            case .quickAccess: true
            case .tags: !tags.isEmpty
            case .favorites: true
            case .recent: settings[AppSettings.Keys.privacyShowRecentFiles]
            case .shared: settings[AppSettings.Keys.privacyIncludeICloudFiles] && !shared.isEmpty
            }
        }
    }

    /// Whether the Recent section shows ``spotlightRecentsFootnote`` (PANE-046): recents of
    /// other apps are wanted, but Spotlight does not index the home folder's volume.
    public var showsSpotlightRecentsFootnote: Bool {
        let settings = app?.settings ?? AppSettings()
        return isSpotlightIndexingOff && settings[AppSettings.Keys.privacyShowRecentFiles] && settings[AppSettings.Keys.privacyIncludeOtherAppsRecents]
    }

    /// Whether `go.recents` is enabled: the Recent section can be shown (NAV-076, DEV-114).
    public var isRecentAvailable: Bool {
        let settings = app?.settings ?? AppSettings()
        return settings[AppSettings.Keys.privacyShowRecentFiles]
            && settings[AppSettings.Keys.navigationHomeSections].contains { $0.id == .recent && $0.visible }
    }

    /// The entries of a section.
    public func entries(of section: AppSettings.HomeSectionID) -> [HomeEntry] {
        switch section {
        case .recommended: recommended
        case .quickAccess: quickAccess
        case .tags: tags
        case .favorites: favorites
        case .recent: recent
        case .shared: shared
        }
    }

    /// The entry of an item identity.
    public func entry(for id: ItemID) -> HomeEntry? { entriesByID[id] }

    /// Every entry's item (the directory model of Home).
    public var allItems: [FileItem] {
        visibleSections.flatMap { entries(of: $0).map(\.item) }
    }

    /// The sections as ``LocationSection``s (Home location): Quick access and Tags as tiles,
    /// Favorites and Recent as details lists with the D-28 columns, Shared with Name, Shared by,
    /// Date modified and Location (Appendix C §C.2.2), Recommended as tiles.
    public var locationSections: [LocationSection] {
        visibleSections.map { id in
            let columns: [PropertyKey]
            let presentation: LocationSection.Presentation
            switch id {
            case .quickAccess, .tags, .recommended:
                presentation = .tiles
                columns = []
            case .favorites, .recent:
                presentation = .list
                columns = [.name, .dateAccessed, .location]
            case .shared:
                presentation = .list
                columns = Self.sharedColumns
            }
            return LocationSection(id: id.rawValue, title: Self.title(of: id), itemIDs: entries(of: id).map(\.id), presentation: presentation,
                                   isCollapsible: true, columns: columns)
        }
    }

    /// The columns of the Shared section (PANE-049).
    public nonisolated static let sharedColumns: [PropertyKey] = [.name, .sharedBy, .dateModified, .location]

    /// "Shared by Alex Appleseed" / „Geteilt von Alex Appleseed“, or "You" / „Du“ for items the
    /// user shared (PANE-049).
    public nonisolated static func sharedByText(_ sharing: CloudSharingInfo) -> String {
        if sharing.role == .owner { return loc("home.shared.you") }
        guard let owner = sharing.owner else { return loc("home.shared.sharedByUnknown") }
        let formatter = PersonNameComponentsFormatter()
        formatter.style = .default
        let name = formatter.string(from: owner)
        return name.isEmpty ? loc("home.shared.sharedByUnknown") : loc("home.shared.sharedBy \(name)")
    }

    /// The localized title of a section.
    public nonisolated static func title(of section: AppSettings.HomeSectionID) -> String {
        switch section {
        case .recommended: loc("home.section.recommended")
        case .quickAccess: loc("home.section.quickAccess")
        case .tags: loc("home.section.tags")
        case .favorites: loc("home.section.favorites")
        case .recent: loc("home.section.recent")
        case .shared: loc("home.section.shared")
        }
    }

    /// The hint of an empty Favorites section.
    public nonisolated static var favoritesEmptyHint: String { loc("home.favorites.empty") }
    /// The hint of an empty Recent section.
    public nonisolated static var recentEmptyHint: String { loc("home.recent.empty") }
    /// The footnote shown when Spotlight indexing is off for the home volume (PANE-046).
    public nonisolated static var spotlightRecentsFootnote: String { loc("home.recent.spotlightFootnote") }

    // MARK: Collapsing

    /// Whether a section is expanded (`ui.home.expandedSections`, default expanded).
    public func isExpanded(_ section: AppSettings.HomeSectionID) -> Bool {
        app?.settings[AppSettings.Keys.uiHomeExpandedSections][section.rawValue] ?? true
    }

    /// Expands or collapses a section in every window (remembered globally).
    public func setExpanded(_ expanded: Bool, section: AppSettings.HomeSectionID) {
        guard let app else { return }
        var state = app.settings[AppSettings.Keys.uiHomeExpandedSections]
        guard state[section.rawValue] != expanded else { return }
        state[section.rawValue] = expanded
        _ = app.stores.settings.set(state, for: AppSettings.Keys.uiHomeExpandedSections)
    }

    // MARK: go.recents

    /// `go.recents` (⇧⌘F, D-33): expands the Recent section, asks the tab to focus it (a one-shot
    /// view-state request) and shows Home; when Home is shown already no history entry is added.
    /// Returns `false` (nothing happens) while the Recent section cannot be shown.
    @discardableResult
    public func focusRecent(in tab: TabModel) async -> Bool {
        guard isRecentAvailable, app != nil else { return false }
        setExpanded(true, section: .recent)
        tab.requestedHomeSection = .recent
        if tab.location != .home { await tab.navigate(to: .home) }
        return true
    }

    // MARK: Computing

    /// What the gathering reads (captured on the main actor).
    private struct Inputs: Sendable {
        var settings: AppSettings
        var stores: StoreSet
        var fileSystem: any FileSystemAccess
        var details: any ItemDetailsLoading
        var lister: any FolderListing
        var recentQuery: (any RecentFilesQuerying)?
        var tagUsage: (any TagUsageReading)?
        var activity: (any HomeActivityProviding)?
        var indexState: (any SpotlightIndexStateReading)?
        var cloud: (any CloudStatusProviding)?
        var cloudRoots: any CloudRootProviding
        var homeVolume: (mountPoint: URL, isLocal: Bool)?
        var downloads: URL?
        var now: Date
    }

    /// The raw facts of one computation.
    private struct Gathered: Sendable {
        var settings: AppSettings
        var pins: [QuickAccessStore.ResolvedPin] = []
        var frequentFolders: [RecentItemsStore.FrequentFolder] = []
        var favorites: [FavoritesStore.ResolvedFavorite] = []
        var recentFiles: [RecentItemsStore.RecentFile] = []
        var recommendedCandidates: [RecentItemsStore.RecentFile] = []
        var downloads: [FileItem] = []
        /// Spotlight's answers (PANE-048, PANE-049).
        var openedOften: [HomeActivityItem] = []
        var downloaded: [HomeActivityItem] = []
        var sharedWithYou: [HomeActivityItem] = []
        var sharedCloudItems: [(item: HomeActivityItem, sharing: CloudSharingInfo)] = []
        var items: [String: FileItem] = [:]
        var tagCounts: [TagRegistryStore.TagUsage]?
        var isSpotlightIndexingOff = false
        var now: Date
    }

    private func makeInputs() -> Inputs? {
        guard let app else { return nil }
        let homeVolume = app.volumes.volume(containing: app.homeDirectory).map { ($0.mountPoint, $0.isLocal) }
        let locations = app.services.locations
        return Inputs(settings: app.settings, stores: app.stores, fileSystem: app.services.fileSystem, details: app.services.details,
                      lister: app.services.lister,
                      recentQuery: locations.recentFiles, tagUsage: locations.tagUsage, activity: locations.homeActivity,
                      indexState: locations.indexState, cloud: app.services.cloud, cloudRoots: app.services.cloudRoots, homeVolume: homeVolume,
                      downloads: app.specialFolders.url(for: .downloads), now: app.scheduler.date)
    }

    private nonisolated static func gather(_ inputs: Inputs) async -> Gathered {
        let settings = inputs.settings
        let stores = inputs.stores
        var result = Gathered(settings: settings, now: inputs.now)
        result.pins = await stores.quickAccess.resolvedPins()
        var pinnedPaths = Set<String>()
        var urls: [URL] = []
        for pin in result.pins {
            if let url = pin.url, pin.isAvailable, case .folder = pin.pin.target {
                pinnedPaths.insert(url.modelPath)
                urls.append(url)
            }
        }
        if settings[AppSettings.Keys.privacyShowFrequentFolders] {
            result.frequentFolders = await stores.recentItems.frequentFolders(limit: settings[AppSettings.Keys.navigationHomeFrequentFolderLimit],
                                                                              excluding: pinnedPaths)
        }
        result.favorites = await stores.favorites.resolvedFavorites()
        var external: [RecentItemsStore.ExternalRecent] = []
        if settings[AppSettings.Keys.privacyShowRecentFiles], settings[AppSettings.Keys.privacyIncludeOtherAppsRecents], let query = inputs.recentQuery {
            external = await query.recentFiles(since: inputs.now.addingTimeInterval(-30 * 86_400), limit: 200)
        }
        result.recentFiles = await stores.recentItems.recentFiles(merging: external, limit: settings[AppSettings.Keys.navigationHomeRecentFileLimit])
        let includesCloud = settings[AppSettings.Keys.privacyIncludeICloudFiles]
        if settings[AppSettings.Keys.privacyShowRecommended] {
            result.recommendedCandidates = stores.recentItems.visibleRecentFiles(limit: 100)
            if let folder = inputs.downloads { result.downloads = await children(of: folder, lister: inputs.lister) }
            if let activity = inputs.activity {
                result.openedOften = await activity.frequentlyOpenedFiles(since: inputs.now.addingTimeInterval(-Double(openedOftenDays) * 86_400), limit: 50)
                if let folder = inputs.downloads {
                    result.downloaded = await activity.recentDownloads(in: folder, since: inputs.now.addingTimeInterval(-Double(recentDownloadDays) * 86_400),
                                                                       limit: 50)
                }
                if includesCloud {
                    result.sharedWithYou = await activity.sharedWithYou(since: inputs.now.addingTimeInterval(-Double(sharedWithYouDays) * 86_400), limit: 50)
                }
            }
        }
        if includesCloud, let activity = inputs.activity, let cloud = inputs.cloud, let root = await inputs.cloudRoots.iCloudDriveFolder() {
            let candidates = await activity.cloudDocuments(in: root, limit: sharedCandidateLimit)
            let sharing = await cloud.sharing(of: candidates.map(\.url))
            result.sharedCloudItems = candidates.compactMap { candidate in sharing[candidate.url].map { (candidate, $0) } }
        }
        if let volume = inputs.homeVolume, let indexState = inputs.indexState {
            result.isSpotlightIndexingOff = await indexState.isIndexed(volumeAt: volume.mountPoint, isLocal: volume.isLocal) == false
        }
        urls += result.frequentFolders.map(\.url)
        urls += result.favorites.filter(\.isAvailable).map(\.url)
        urls += result.recentFiles.filter(\.isAvailable).map(\.url)
        urls += result.recommendedCandidates.map(\.url)
        urls += (result.openedOften + result.downloaded + result.sharedWithYou).map(\.url)
        urls += result.sharedCloudItems.map(\.item.url)
        result.items = await stat(urls, fileSystem: inputs.fileSystem, details: inputs.details)
        if let usage = inputs.tagUsage { result.tagCounts = await usage.tagUsage() }
        return result
    }

    private func apply(_ gathered: Gathered) {
        guard let app else { return }
        let settings = gathered.settings
        let home = app.homeDirectory.modelPath
        let items = gathered.items
        let recentDates = Dictionary(gathered.recentFiles.map { ($0.url.modelPath, $0.dateAccessed) }, uniquingKeysWith: { max($0, $1) })

        var quick = gathered.pins.map { pinEntry($0, items: items, home: home, app: app) }
        for folder in gathered.frequentFolders {
            guard let item = items[folder.url.modelPath] else { continue }
            quick.append(HomeEntry(item: decorate(item, role: .frequent), role: .frequent, isAvailable: true,
                                   subtitle: Self.parentText(of: item.url, home: home)))
        }
        let favoriteEntries = gathered.favorites.map { favorite -> HomeEntry in
            let path = favorite.url.modelPath
            let base = items[path] ?? Self.placeholder(for: favorite.url)
            let accessed = recentDates[path] ?? base.dateAccessed
            return HomeEntry(item: decorate(base, role: .favorite, dateAccessed: accessed), role: .favorite,
                             isAvailable: favorite.isAvailable && items[path] != nil, subtitle: Self.parentText(of: favorite.url, home: home))
        }.sorted { ($0.item.extra[.dateAccessed].flatMap(Self.date) ?? .distantPast) > ($1.item.extra[.dateAccessed].flatMap(Self.date) ?? .distantPast) }
        let recentEntries = gathered.recentFiles.map { file -> HomeEntry in
            let path = file.url.modelPath
            let base = items[path] ?? Self.placeholder(for: file.url)
            return HomeEntry(item: decorate(base, role: .recent, dateAccessed: file.dateAccessed), role: .recent,
                             isAvailable: file.isAvailable && items[path] != nil, subtitle: Self.parentText(of: file.url, home: home))
        }
        let recommendedEntries = recommendations(gathered, home: home)
        let tagEntries = tagChips(counts: gathered.tagCounts, registry: app.stores.tags)
        let sharedEntries = sharedItems(gathered, home: home)

        quickAccess = quick
        favorites = favoriteEntries
        recent = settings[AppSettings.Keys.privacyShowRecentFiles] ? recentEntries : []
        recommended = recommendedEntries
        tags = tagEntries
        shared = sharedEntries
        isSpotlightIndexingOff = gathered.isSpotlightIndexingOff
        var byID: [ItemID: HomeEntry] = [:]
        for entry in quick + favoriteEntries + recent + recommendedEntries + tagEntries + sharedEntries { byID[entry.id] = entry }
        entriesByID = byID
        hasLoaded = true
        revision += 1
        observers.send(())
    }

    private func pinEntry(_ pin: QuickAccessStore.ResolvedPin, items: [String: FileItem], home: String, app: AppModel) -> HomeEntry {
        let id = ItemID(rawValue: "home.pinned:" + pin.id.uuidString)
        switch pin.pin.target {
        case .folder:
            let url = pin.url ?? URL(filePath: pin.pin.target.bookmark?.path ?? "/")
            if let item = items[url.modelPath], pin.isAvailable {
                var tile = decorate(item, role: .pinned).withID(id)
                // Finder's name of the folder (Schreibtisch, Dokumente, Bilder on a German Mac;
                // a hidden extension left out), the one the navigation pane shows for the pin,
                // unless the item already carries a localized name.
                if let name = pin.displayName, !name.isEmpty, tile.displayName == FileNameCodec.display(tile.name) { tile.displayName = name }
                return HomeEntry(item: tile, role: .pinned, isAvailable: true, pinID: pin.id, subtitle: Self.parentText(of: url, home: home))
            }
            var placeholder = Self.placeholder(for: url, kind: .folder)
            placeholder.displayName = pin.displayName ?? FileNameCodec.displayName(of: url)
            return HomeEntry(item: placeholder.withID(id), role: .pinned, isAvailable: false, pinID: pin.id, subtitle: Self.parentText(of: url, home: home))
        case .location(let location):
            let title = app.titles.info(for: location, cachedTitle: nil).baseTitle
            let item = VirtualItems.item(id: id, target: .location(location), name: title, symbolName: location.symbolName)
            return HomeEntry(item: item, role: .pinned, isAvailable: true, pinID: pin.id)
        case .savedSearch(let bookmark):
            let url = pin.url ?? URL(filePath: bookmark.path)
            let name = (url.lastPathComponent as NSString).deletingPathExtension
            let item = FileItem(id: id, url: url, name: url.lastPathComponent, displayName: name, kind: .file)
            return HomeEntry(item: item, role: .pinned, isAvailable: pin.isAvailable, pinID: pin.id, subtitle: Self.parentText(of: url, home: home))
        }
    }

    private func decorate(_ item: FileItem, role: HomeEntryRole, dateAccessed: Date? = nil) -> FileItem {
        var copy = item.withID(ItemID(rawValue: "home.\(role.rawValue):" + item.url.modelPath))
        copy.extra[.location] = .string(item.url.deletingLastPathComponent().modelPath)
        if let dateAccessed { copy.extra[.dateAccessed] = .date(dateAccessed) }
        return copy
    }

    /// The Recommended cards (PANE-048): files opened at least three times within 14 days
    /// (MacExplorer's own counts and Spotlight's use counts), files downloaded within 7 days
    /// (the Downloads folder and Spotlight's download dates) and, with
    /// `privacy.includeICloudFiles`, files shared with the user within 30 days; each group
    /// newest first, at most ``recommendationLimit`` cards, every file once.
    private func recommendations(_ gathered: Gathered, home: String) -> [HomeEntry] {
        guard gathered.settings[AppSettings.Keys.privacyShowRecommended] else { return [] }
        let now = gathered.now
        var result: [HomeEntry] = []
        var seen = Set<String>()
        func add(_ item: FileItem, date: Date?, reason: HomeRecommendationReason) {
            guard !item.isFolderLike, seen.insert(item.url.modelPath).inserted else { return }
            result.append(HomeEntry(item: decorate(item, role: .recommended, dateAccessed: date), role: .recommended, isAvailable: true,
                                    subtitle: Self.parentText(of: item.url, home: home), reason: reason))
        }
        // Opened often: MacExplorer's counts and Spotlight's, by the last use.
        var often: [(item: FileItem, date: Date)] = []
        let window = Double(Self.openedOftenDays) * 86_400
        for file in gathered.recommendedCandidates
        where file.timesOpened >= Self.openedOftenMinimumUseCount && now.timeIntervalSince(file.dateAccessed) <= window {
            if let item = gathered.items[file.url.modelPath] { often.append((item, file.dateAccessed)) }
        }
        for activity in gathered.openedOften where (activity.useCount ?? 0) >= Self.openedOftenMinimumUseCount {
            guard let date = activity.date, now.timeIntervalSince(date) <= window, let item = gathered.items[activity.url.modelPath] else { continue }
            often.append((item, date))
        }
        for entry in often.sorted(by: { $0.date > $1.date }) { add(entry.item, date: entry.date, reason: .openedOften) }
        // Recently downloaded: the Downloads folder's dates added and Spotlight's download dates.
        var downloads: [(item: FileItem, date: Date)] = []
        let downloadWindow = Double(Self.recentDownloadDays) * 86_400
        for item in gathered.downloads where !item.isFolderLike && !item.isHidden {
            guard let date = item.dateAdded ?? item.dateCreated, now.timeIntervalSince(date) <= downloadWindow else { continue }
            downloads.append((item, date))
        }
        for activity in gathered.downloaded {
            guard let date = activity.date, now.timeIntervalSince(date) <= downloadWindow, let item = gathered.items[activity.url.modelPath] else { continue }
            downloads.append((item, date))
        }
        for entry in downloads.sorted(by: { $0.date > $1.date }) { add(entry.item, date: nil, reason: .recentlyDownloaded) }
        // Shared with you (iCloud files only with privacy.includeICloudFiles, gathered so).
        let sharedWindow = Double(Self.sharedWithYouDays) * 86_400
        for activity in gathered.sharedWithYou.sorted(by: { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }) {
            guard let date = activity.date, now.timeIntervalSince(date) <= sharedWindow, let item = gathered.items[activity.url.modelPath] else { continue }
            add(item, date: nil, reason: .sharedWithYou)
        }
        return Array(result.prefix(Self.recommendationLimit))
    }

    /// The Shared section (PANE-049): iCloud Drive items shared with or by the user, with
    /// Shared by, Date modified and Location, newest first. The entries use the favourite role
    /// (see ``HomeEntryRole``) and identities `home.shared:<path>`.
    private func sharedItems(_ gathered: Gathered, home: String) -> [HomeEntry] {
        guard gathered.settings[AppSettings.Keys.privacyIncludeICloudFiles] else { return [] }
        var seen = Set<String>()
        let entries = gathered.sharedCloudItems.compactMap { candidate -> HomeEntry? in
            guard let base = gathered.items[candidate.item.url.modelPath], seen.insert(base.url.modelPath).inserted else { return nil }
            var item = base.withID(ItemID(rawValue: "home.shared:" + base.url.modelPath))
            item.extra[.location] = .string(base.url.deletingLastPathComponent().modelPath)
            item.extra[.sharedBy] = .string(Self.sharedByText(candidate.sharing))
            if item.dateModified == nil, let date = candidate.item.date { item.dateModified = date }
            return HomeEntry(item: item, role: .favorite, isAvailable: true, subtitle: Self.parentText(of: base.url, home: home))
        }
        return entries.sorted { ($0.item.dateModified ?? .distantPast) > ($1.item.dateModified ?? .distantPast) }
    }

    private func tagChips(counts: [TagRegistryStore.TagUsage]?, registry: TagRegistryStore) -> [HomeEntry] {
        guard let counts, counts.contains(where: { $0.itemCount > 0 }) else { return [] }
        let byName = Dictionary(counts.map { (TagRef(name: $0.name).normalizedName, $0.itemCount) }, uniquingKeysWith: { $0 + $1 })
        return registry.favorites.map { entry in
            let ref = entry.tagRef
            let count = byName[ref.normalizedName] ?? 0
            let item = VirtualItems.item(id: ItemID(rawValue: "home.tag:" + ref.normalizedName), target: .location(.tag(ref)), name: entry.name,
                                         symbolName: "tag", tags: [FinderTag(name: entry.name, color: entry.color)],
                                         extra: [.itemCount: .integer(Int64(count))])
            return HomeEntry(item: item, role: .tag, isAvailable: true, itemCount: count)
        }
    }

    // MARK: Helpers

    nonisolated static func date(_ value: PropertyValue) -> Date? {
        if case .date(let date) = value { return date }
        return nil
    }

    /// The `~`-abbreviated parent folder of a URL (tile subtitles, the Location column).
    public nonisolated static func parentText(of url: URL, home: String) -> String {
        PathText.abbreviated(url.deletingLastPathComponent().modelPath, home: home)
    }

    nonisolated static func placeholder(for url: URL, kind: ItemKind = .file) -> FileItem {
        FileItem(url: url, name: url.lastPathComponent, displayName: FileNameCodec.displayName(of: url), kind: kind)
    }

    /// Stats URLs concurrently (at most 8 at once); missing items are left out. Folders get their
    /// localized name (PANE-165: a `.localized` system folder such as Documents is „Dokumente“ on
    /// a German Mac, as in the navigation pane, the listing and the breadcrumb).
    nonisolated static func stat(_ urls: [URL], fileSystem: any FileSystemAccess, details: (any ItemDetailsLoading)? = nil) async -> [String: FileItem] {
        @Sendable func load(_ url: URL) async -> FileItem? {
            guard var item = try? await fileSystem.item(at: url) else { return nil }
            if item.isFolderLike, let details, let loaded = try? await details.details(of: item, keys: .localizedName),
               let localized = loaded.localizedDisplayName {
                item.displayName = localized
            }
            return item
        }
        var unique: [String: URL] = [:]
        for url in urls { unique[url.modelPath] = url }
        let list = Array(unique.values)
        return await withTaskGroup(of: (String, FileItem?).self) { group in
            var result: [String: FileItem] = [:]
            var pending = list.makeIterator()
            var running = 0
            while running < 8, let url = pending.next() {
                group.addTask { (url.modelPath, await load(url)) }
                running += 1
            }
            while let (path, item) = await group.next() {
                if let item { result[path] = item }
                if let url = pending.next() {
                    group.addTask { (url.modelPath, await load(url)) }
                }
            }
            return result
        }
    }

    /// The visible items of a folder (every batch).
    nonisolated static func children(of folder: URL, lister: any FolderListing) async -> [FileItem] {
        var items: [FileItem] = []
        do {
            for try await batch in lister.list(folder, options: ListingOptions(includesHiddenItems: false)) { items += batch.items }
        } catch {
            return items
        }
        return items
    }
}

/// The provider of `Location.home`: the entries of ``HomeModel`` as items (unique identities
/// per section, real URLs) with the sections of the Home page.
public final class HomeLocationProvider: LocationProvider {
    public let identifier = "home"
    /// The Home model.
    public let home: HomeModel
    private let scheduler: any ModelScheduling

    init(home: HomeModel, scheduler: any ModelScheduling) {
        self.home = home
        self.scheduler = scheduler
    }

    public func handles(_ location: Location) -> Bool { location == .home }

    public func capabilities(for location: Location) -> LocationCapabilities {
        LocationCapabilities(
            canCreateItems: false, canPaste: false, canRenameItems: true, canMoveItemsToTrash: true, canDeleteItems: true, canCutItems: true,
            dropBehavior: .refuse, pasteDestination: nil, isSpringTarget: false, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: false, isLive: true, hasSections: true, viewTemplate: nil, itemsComeFromSeveralFolders: true
        )
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        let home = home
        return ComputedLocationSession(scheduler: scheduler, debounce: 0, observe: { changed in
            home.activate()
            return [home.addObserver(changed)]
        }, compute: {
            await home.waitUntilLoaded()
            return LocationSnapshot(items: home.allItems, sections: home.locationSections)
        })
    }
}
