import ExplorerCore
import ExplorerFileSystem
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// One tab (TAB-023): its location, Back/Forward history, contents, selection, rename and search
/// state, load state and placeholders. View settings are never per tab: they come from the
/// per-folder store, so two tabs on one folder show the same view (VIEW-076); tabs on one folder
/// share one ``DirectoryModel`` (VIEWS-G281).
///
/// Navigation is asynchronous and optimistic (NAV-154): the address bar, title and history
/// update at once, the content loads in the background, and a failed navigation is rolled back
/// with the "Location is not available" sheet (NAV-150) or shows a placeholder (NAV-151).
@Observable
public final class TabModel: Identifiable {
    /// The tab identity (stable across moves between windows).
    public let id: UUID
    /// The app (held strongly: tasks of the tab may outlive its window).
    @ObservationIgnored public let app: AppModel
    /// The window that contains the tab.
    @ObservationIgnored public internal(set) weak var window: WindowModel? {
        didSet { split?.companion.window = window }
    }
    /// The second folder shown beside this one (TAB-083); only a tab of the strip has one.
    public internal(set) var split: TabSplit?
    /// The tab whose second folder this is; `nil` for the tabs of the strip.
    @ObservationIgnored public internal(set) weak var host: TabModel?
    /// The second folder that was closed last: Two Folders brings it back.
    @ObservationIgnored var lastSplit: TabState.Split?

    /// The Back/Forward history (its current entry is the location).
    public private(set) var history: NavigationHistory
    /// The contents (sorted, grouped, filtered).
    public let contents: FolderContents
    /// The selection.
    public let selection: SelectionModel
    /// The inline rename state machine.
    public let rename: RenameCoordinator
    /// The search of the tab.
    public let search: SearchSession
    /// The loading of extended values for the tab's visible rows (VIEWS-G272).
    public let metadata: MetadataScheduler
    /// The folder and package sizes of the Size column (VIEW-029, VIEWS-G252).
    public let folderSizes: FolderSizeScheduler
    /// The Git status and last-commit columns (DEV-125).
    public let git: GitStatusScheduler
    /// The directory model shown.
    public private(set) var directory: DirectoryModel?
    /// What the location supports.
    public private(set) var capabilities: LocationCapabilities = .none
    /// The resolved per-folder view settings.
    public private(set) var resolvedView = ResolvedViewSettings.fallback
    /// The view a workspace asks for, applied when the folder's view is resolved (TAB-085).
    @ObservationIgnored var requestedView: Workspace.FolderView?
    /// A placeholder instead of the items.
    public private(set) var placeholder: TabPlaceholder?
    /// Whether ``placeholder`` says that the folder is only in the cloud: the folder loads when
    /// its background tab is shown, and the placeholder goes then (DEV-067).
    @ObservationIgnored private var isCloudOnlyPlaceholder = false
    /// The non-blocking banner under the address bar.
    public private(set) var banner: NavigationBanner?
    /// Whether a navigation waits for its first response.
    public private(set) var isNavigating = false
    /// The title facts of the location (TAB-019).
    public private(set) var titleInfo: TabTitleInfo {
        didSet { titleLanguage = LocalizationOverride.effectiveLanguage }
    }
    /// The language override ``titleInfo`` was computed in (others, like the search box's
    /// placeholder, reuse the title only in the same language).
    @ObservationIgnored private(set) var titleLanguage = LocalizationOverride.effectiveLanguage
    /// The activity tier (TABS-G10).
    public private(set) var activityTier: TabActivityTier = .cold
    /// Whether the tab is shown in its window: the active tab, with both folders of a split.
    public internal(set) var isActiveInWindow = false {
        didSet { split?.companion.isActiveInWindow = isActiveInWindow }
    }
    /// The scroll anchor the view reported last (used when no view exists).
    public var scrollAnchor: NavigationHistory.ScrollAnchor?
    /// Folders expanded in Details (VIEWS-G237); ``inlineExpansion`` follows every change.
    public var expandedFolders: [ItemID] = [] {
        didSet {
            guard expandedFolders != oldValue else { return }
            storageInlineExpansion?.syncExpandedFolders()
            app.foreignProgress.visibleFoldersChanged()
            if !isApplyingExpansion { scheduleExpansionRecording() }
        }
    }
    /// Whether ``expandedFolders`` is being restored (a restore is not recorded again).
    @ObservationIgnored private var isApplyingExpansion = false
    /// The pending write of the folder's expansion memory (VIEWS-G237).
    @ObservationIgnored private var expansionRecording: ScheduledWork?
    /// The delay after an expansion change before it is stored per folder.
    static let expansionRecordingDelay: TimeInterval = 1

    /// The inline expansion of folder rows in Details (VIEWS-G230 … VIEWS-G235), created on
    /// first use; once created, the selection spans its levels.
    public var inlineExpansion: InlineExpansion {
        if let storageInlineExpansion { return storageInlineExpansion }
        let expansion = InlineExpansion(tab: self)
        storageInlineExpansion = expansion
        selection.rowSource = expansion
        expansion.syncExpandedFolders()
        return expansion
    }
    @ObservationIgnored private var storageInlineExpansion: InlineExpansion?

    /// The comparisons this tab shows and can go back to (CMP-001).
    @ObservationIgnored public private(set) lazy var comparisons = TabComparisons(tab: self)

    /// The comparison shown, `nil` at every other location.
    public var comparison: ComparisonModel? {
        guard case .comparison(let request) = location else { return nil }
        return comparisons.model(for: request)
    }

    /// Releases the cached children of collapsed Details tree rows (VIEWS-G284).
    func releaseCollapsedExpansionNodes() {
        storageInlineExpansion?.releaseCollapsedNodes()
    }
    /// The expanded navigation-pane nodes (per tab, B.3.3).
    public var navigationPaneExpansion: [String]
    /// The navigation pane scroll offset.
    public var navigationPaneScroll: Double?
    /// The Gallery Collection filter (PANE-058).
    public var galleryCollectionFilter: String?
    /// A one-shot request of `go.recents` (D-33): the Home page scrolls to, expands and focuses
    /// this section, then clears the request with ``consumeRequestedHomeSection()``. View state
    /// only: it is not part of the location, the history entry or the session.
    public var requestedHomeSection: AppSettings.HomeSectionID?
    /// The restored "Not connected" state (TAB-070): nothing is mounted until activation.
    public private(set) var notConnectedRemountURL: URL?
    /// Whether the tab loaded its location once (restored background tabs load on activation,
    /// VIEWS-G283).
    public private(set) var hasStarted = false
    /// Why the tab closed, `nil` while it is open (a closed window gives its tabs its reason).
    public internal(set) var closeReason: CloseReason? {
        didSet {
            split?.companion.closeReason = closeReason
            if closeReason != nil { comparisons.stopAll() }
        }
    }
    /// The sync state of a cloud folder (the address bar's cloud indicator, NAV-021); `nil`
    /// outside iCloud Drive and File Provider domains.
    public private(set) var folderSyncState: FolderSyncState?

    /// The content view of the tab while it exists (VIEWS-G283).
    @ObservationIgnored public weak var browserView: (any BrowserViewControlling)? {
        didSet { if browserView != nil, let state = pendingRestore { restoreWhenReady(state) } }
    }

    @ObservationIgnored private var committedLease: DirectoryModelLease?
    @ObservationIgnored private var pendingLease: DirectoryModelLease?
    @ObservationIgnored private var directoryToken: ObserverToken?
    @ObservationIgnored private var navigationGeneration = 0
    @ObservationIgnored private var bannerWork: ScheduledWork?
    @ObservationIgnored private var bannerHandler: ((String) async -> Void)?
    @ObservationIgnored private var syncStateWork: ScheduledWork?
    @ObservationIgnored private var visitWork: ScheduledWork?
    @ObservationIgnored private var pendingRestore: NavigationHistory.ViewState? {
        didSet { if pendingRestore != nil { pendingScrollAnchor = nil } }
    }
    /// A scroll position restored while the folder was still loading: later batches can insert
    /// rows above its item, so it is applied again with the final order (VIEWS-G281), unless
    /// the selection changed meanwhile (the user moved on; ``pendingScrollSelectionRevision``).
    @ObservationIgnored private var pendingScrollAnchor: NavigationHistory.ScrollAnchor?
    @ObservationIgnored private var pendingScrollSelectionRevision = 0
    @ObservationIgnored private var pendingCentering: ItemID?
    @ObservationIgnored private var contentsToken: ObserverToken?
    @ObservationIgnored private var settledContentsToken: ObserverToken?
    @ObservationIgnored private var inFlightToken: ObserverToken?
    @ObservationIgnored private var viewTask: Task<Void, Never>?
    @ObservationIgnored private var pendingRenameID: ItemID?
    /// Called with the target of every navigation request of the tab — ``navigate(to:selecting:centering:origin:)``,
    /// Back, Forward, Up and history jumps — before it loads (the single entry point of NAV-001;
    /// tests observe it as a spy).
    @ObservationIgnored var navigationRequestObserver: ((Location) -> Void)?
    /// "The tag “Red” is no longer used on this Mac." while the tag view this tab shows is
    /// empty because no item has the tag any more (a tag deleted in Finder; SEARCH-G014). The
    /// view shows it with Show All Tags (``showAllTags()``) instead of the ordinary empty state;
    /// `nil` otherwise.
    public private(set) var tagNoLongerUsedMessage: String?
    @ObservationIgnored private var tagUsageTask: Task<Void, Never>?
    @ObservationIgnored private var navigationSignpostToken: ObserverToken?
    @ObservationIgnored private var pendingNavigationSignposts: [ModelSignposts.Token] = []
    @ObservationIgnored private var dormantIdentityTask: Task<Void, Never>?
    @ObservationIgnored private var dormantIdentityFolder: String?
    /// The history entry the dormant identity watch belongs to.
    @ObservationIgnored private var dormantIdentityEntryID: UUID?
    /// A sync-state read waits until the tab is shown (TABS-G12).
    @ObservationIgnored var needsSyncStateRefresh = false

    /// How long a banner is shown.
    public static let bannerDuration: TimeInterval = 5
    /// A folder counts as visited after 2 s (RecentItemsStore dwell).
    public static let visitDwell: TimeInterval = 2

    /// A tab from a stored state (new tabs use `TabState(location:)`).
    public init(state: TabState, app: AppModel) {
        id = state.id
        self.app = app
        history = state.history
        let arrangement = app.arrangementSettings(for: state.location, filters: state.columnFilters)
        contents = FolderContents(settings: arrangement, scheduler: app.scheduler)
        selection = SelectionModel(contents: contents, scheduler: app.scheduler)
        rename = RenameCoordinator(app: app)
        search = SearchSession(app: app)
        metadata = MetadataScheduler(app: app)
        folderSizes = FolderSizeScheduler(app: app)
        git = GitStatusScheduler(app: app)
        navigationPaneExpansion = state.navigationPaneExpansion
        navigationPaneScroll = state.navigationPaneScroll
        galleryCollectionFilter = state.galleryCollectionFilter
        titleInfo = app.titles.info(for: state.location, cachedTitle: state.cachedTitle)
        expandedFolders = state.history.current.viewState.expandedFolders
        contents.contextProvider = { [weak app] in app?.arrangementContext() ?? ContentsArranger.Context() }
        let inFlight = app.operations.inFlight
        contents.inFlightItems = { [weak inFlight] folder in inFlight?.items(in: folder) ?? [] }
        contents.inFlightFraction = { [weak inFlight] id in inFlight?.progress(of: id) }
        rename.tab = self
        search.tab = self
        metadata.tab = self
        folderSizes.tab = self
        git.tab = self
        search.restore(request: state.search)
        configureSelection()
        if let stored = state.split { split = TabSplit(state: stored, host: self) }
        contentsToken = contents.addObserver { [weak self] change in self?.contentsDidChange(change) }
        settledContentsToken = contents.addSettledObserver { [weak self] change in self?.contentsDidSettle(change) }
        inFlightToken = inFlight.addObserver { [weak self] change in
            guard let self, let folder = self.directory?.location.folderURL, InFlightItems.key(folder) == change.folder else { return }
            if change.rowsChanged { self.contents.inFlightItemsChanged() } else { self.contents.inFlightProgressChanged(change.ids) }
        }
    }

    private func configureSelection() {
        let settings = app.settings
        selection.sizeUnits = settings[AppSettings.Keys.viewSizeUnits]
        selection.showsFileNameExtensions = settings[AppSettings.Keys.viewShowFileNameExtensions]
        selection.typeAheadDelay = app.typeAheadDelay
        selection.announce = { [weak self] text in
            guard let self, let window = self.window else { return }
            self.app.announcements.announce(Announcement(category: .selection, key: self.id.uuidString, text: text, priority: .low,
                                                         scope: .tab(windowID: window.id, tabID: self.id)))
        }
        selection.onPendingSelectionApplied = { [weak self] ids, reveals in
            guard let self else { return }
            if reveals { self.browserView?.reveal(ids, selects: true, position: .minimal) }
            if let rename = self.pendingRenameID, ids.first == rename {
                self.pendingRenameID = nil
                self.rename.begin(item: rename)
            }
        }
        selection.onFocusMoved = { [weak self] item in
            self?.app.folderChangeAnnouncer.noteFocusMoved(to: item, tab: self)
        }
    }

    // MARK: Reading

    /// The location shown.
    public var location: Location { history.location }
    /// The resolved view settings.
    public var viewSettings: ViewSettings { resolvedView.settings }
    /// Back is possible.
    public var canGoBack: Bool { history.canGoBack }
    /// Forward is possible.
    public var canGoForward: Bool { history.canGoForward }
    /// Up is possible (NAV-002).
    public var canGoUp: Bool { location.hasParent(in: app.volumeSnapshot, serversUnderNetwork: app.serversUnderNetwork) }
    /// The column filters of the current history entry (VIEW-065).
    public var columnFilters: [ColumnFilterSelection] {
        get { contents.settings.columnFilters }
        set {
            contents.settings.columnFilters = newValue.filter(\.isActive)
            var state = history.current.viewState
            state.columnFilters = contents.settings.columnFilters
            history.updateCurrentViewState(state)
            folderSizes.reconsider()
        }
    }

    /// The folder of the location (`nil` for virtual locations).
    public var folderURL: URL? { location.folderURL }

    /// The folder that receives pastes, drops and new items.
    public var pasteDestination: URL? { capabilities.pasteDestination }

    /// The state of the tab for `session.json`.
    public func makeState() -> TabState {
        var copy = history
        copy.updateCurrentViewState(captureViewState())
        copy.updateCurrentTitle(titleInfo.cacheTitle)
        return TabState(id: id, history: copy, search: search.request, navigationPaneExpansion: navigationPaneExpansion,
                        navigationPaneScroll: navigationPaneScroll, galleryCollectionFilter: galleryCollectionFilter,
                        cachedTitle: titleInfo.cacheTitle, cachedIcon: titleInfo.cachedIcon, split: split?.state)
    }

    /// A restored background tab that has not loaded was validated (TABS-G14): a moved folder,
    /// or the nearest existing ancestor of a deleted one, replaces its stored location; the
    /// title follows.
    func adoptRestoredState(_ restored: TabState) {
        guard !hasStarted else { return }
        history = restored.history
        dormantIdentityEntryID = nil
        titleInfo = app.titles.info(for: location, cachedTitle: restored.cachedTitle ?? history.current.cachedTitle)
        window?.tabTitlesChanged()
    }

    /// Selects items produced by an operation once they appear (OPS-011); with `renaming` the
    /// single new item enters rename mode (New Folder, Paste as New File, OPS-095).
    public func expectResults(_ ids: [ItemID], renaming: Bool) {
        pendingRenameID = renaming ? ids.first : nil
        selection.expectSelection(of: ids)
    }

    /// Duplicate Tab (TAB-009): the full history with view states, selection, search, filters
    /// and navigation-pane expansion under a new identity.
    public func duplicatedState() -> TabState {
        makeState().duplicated()
    }

    /// The view state to store when leaving the location (NAV-081).
    public func captureViewState() -> NavigationHistory.ViewState {
        NavigationHistory.ViewState(
            selection: selection.selectedItems.map(\.id),
            focusedItem: selection.focusedID,
            scrollAnchor: browserView?.scrollAnchor ?? scrollAnchor,
            expandedFolders: expandedFolders,
            columnFilters: contents.settings.columnFilters
        )
    }

    /// Takes the pending Home section request (the Home page calls it once it scrolled).
    public func consumeRequestedHomeSection() -> AppSettings.HomeSectionID? {
        defer { requestedHomeSection = nil }
        return requestedHomeSection
    }

    /// Rewrites history entries whose location `transform` maps to a new one (a renamed tag,
    /// SEARCH-G014); when the current entry changed, the tab reloads it without a new entry.
    public func retargetHistory(_ transform: (Location) -> Location?) {
        let before = location
        history.updateEntries { entry in
            guard let target = transform(entry.location) else { return nil }
            var copy = entry
            copy.location = target
            copy.cachedTitle = nil
            return copy
        }
        if location.isSameLocation(as: before) {
            updateTitle()
            return
        }
        let state = captureViewState()
        Task { _ = await self.load(kind: .replace, historyBefore: nil, restoring: state, origin: .programmatic) }
    }

    // MARK: Starting

    /// Loads the restored location (a restored or new tab). `notConnected` keeps the tab
    /// unloaded until activation (TAB-070); `origin` is who opened the tab (external requests
    /// record recent folders, restored tabs do not).
    public func start(notConnected: (volumeName: String?, remountURL: URL?)? = nil, origin: NavigationOrigin = .restoration) {
        guard !hasStarted else { return }
        hasStarted = true
        stopDormantIdentityWatch()
        if let notConnected {
            notConnectedRemountURL = notConnected.remountURL
            placeholder = .notConnected(title: NavigationTexts.notConnectedTitle, buttonTitle: NavigationTexts.connectTitle,
                                        volumeName: notConnected.volumeName)
            updateTitle()
            return
        }
        let state = history.current.viewState
        // A new tab's first navigation (external requests, new tabs and windows, restoration).
        reportNavigationRequest(history.current.location)
        // Before the page is shown, which starts the comparison.
        if origin == .user { comparison?.openedByUser() }
        Task { _ = await self.load(kind: .restore, historyBefore: nil, restoring: state, origin: origin) }
    }

    /// Reports a navigation request to the spies (NAV-001: one call per action, whatever the
    /// entry point).
    private func reportNavigationRequest(_ target: Location) {
        navigationRequestObserver?(target)
        app.navigationRequestObserver?(self, target)
    }

    /// [Connect] on a "Not connected" tab (TAB-070): mounts with the system UI, then loads.
    public func connect() async {
        guard let remount = notConnectedRemountURL, let mounter = app.services.networkMounter else {
            notConnectedRemountURL = nil
            placeholder = nil
            _ = await load(kind: .restore, historyBefore: nil, restoring: history.current.viewState, origin: .user)
            return
        }
        do {
            _ = try await mounter.mount(remount)
            notConnectedRemountURL = nil
            placeholder = nil
            _ = await load(kind: .restore, historyBefore: nil, restoring: history.current.viewState, origin: .user)
        } catch {
            let explorerError = (error as? ExplorerError) ?? ExplorerError(error, url: remount)
            if case .network(.userCancelled) = explorerError.kind { return }
            app.feedback.report(explorerError.message, category: .navigation, kind: .error, windowID: window?.id, beep: true)
        }
    }

    // MARK: Navigation

    private enum NavigationKind: Equatable {
        case push, back, forward, replace, restore, spring
    }

    /// Navigates to a location (push). The same location refreshes instead (NAV-085).
    ///
    /// - Parameters:
    ///   - target: the location.
    ///   - selecting: items to select after loading (Up selects the child, reveals select files).
    ///   - centering: scrolls the first selected item to the centre (Up, NAV-081).
    ///   - origin: who navigated.
    @discardableResult
    public func navigate(to target: Location, selecting ids: [ItemID] = [], centering: Bool = false, origin: NavigationOrigin = .user) async -> NavigationOutcome {
        reportNavigationRequest(target)
        if target.isSameLocation(as: location), directory != nil, placeholder == nil {
            refresh()
            if !ids.isEmpty { selection.expectSelection(of: ids) }
            return .refreshed
        }
        let before = history
        let leaving = captureViewState()
        let state = ids.isEmpty ? NavigationHistory.ViewState.empty : NavigationHistory.ViewState(selection: ids, focusedItem: ids.first)
        history.push(target, bookmark: await app.bookmarkData(for: target), viewState: state, cachedTitle: nil, leavingState: leaving)
        pendingCentering = centering ? ids.first : nil
        return await load(kind: .push, historyBefore: before, restoring: state, origin: origin)
    }

    /// Replaces the current entry (renamed folder, deleted-folder fallback, unmounted volume,
    /// refined search; NAV-080, NAV-152, NAV-153).
    @discardableResult
    public func replaceLocation(with target: Location, viewState: NavigationHistory.ViewState? = nil, origin: NavigationOrigin = .programmatic) async -> NavigationOutcome {
        let state = viewState ?? .empty
        history.replaceCurrent(target, bookmark: await app.bookmarkData(for: target), viewState: state, cachedTitle: nil)
        return await load(kind: .replace, historyBefore: nil, restoring: state, origin: origin)
    }

    /// Back (⌘[, NAV-070) with validation of the target entry (NAV-084).
    @discardableResult
    public func goBack() async -> NavigationOutcome {
        await step(forward: false)
    }

    /// Forward (⌘]).
    @discardableResult
    public func goForward() async -> NavigationOutcome {
        await step(forward: true)
    }

    /// Up (⌘↑, NAV-072): the parent location with the child the user came from selected,
    /// focused and centred.
    @discardableResult
    public func goUp() async -> NavigationOutcome {
        guard let up = NavigationHistory.upTarget(from: location, in: app.volumeSnapshot, serversUnderNetwork: app.serversUnderNetwork) else {
            return .ignored
        }
        return await navigate(to: up.location, selecting: up.selecting.map { [$0] } ?? [], centering: true)
    }

    /// Jumps to a history entry (Back/Forward menus, NAV-074).
    @discardableResult
    public func jump(toEntry entryID: UUID) async -> NavigationOutcome {
        let before = history
        guard let entry = history.jump(to: entryID, leavingState: captureViewState()) else { return .ignored }
        reportNavigationRequest(entry.location)
        return await load(kind: .back, historyBefore: before, restoring: entry.viewState, origin: .user)
    }

    private func step(forward: Bool) async -> NavigationOutcome {
        guard forward ? history.canGoForward : history.canGoBack else { return .ignored }
        let candidates = forward ? history.forward : Array(history.back.reversed())
        var missing: Set<UUID> = []
        var moved: [UUID: (Location, Data?)] = [:]
        for entry in candidates {
            switch await app.validateHistoryEntry(entry) {
            case .exists:
                break
            case .volumeUnavailable(let remountURL):
                // The entry stays; the Location-not-available sheet offers Reconnect (NAV-084).
                if let remountURL, let path = entry.location.folderPath { app.rememberRemountURL(remountURL, forPath: path) }
            case .moved(let location, let bookmark):
                moved[entry.id] = (location, bookmark)
            case .missing:
                missing.insert(entry.id)
                continue
            }
            break
        }
        if !moved.isEmpty {
            history.updateEntries { entry in
                guard let (location, bookmark) = moved[entry.id] else { return nil }
                var copy = entry
                copy.location = location
                copy.bookmark = bookmark ?? entry.bookmark
                copy.cachedTitle = nil
                return copy
            }
        }
        let leaving = captureViewState()
        let result = forward
            ? history.goForward(leavingState: leaving, skippingMissing: { missing.contains($0.id) })
            : history.goBack(leavingState: leaving, skippingMissing: { missing.contains($0.id) })
        if let first = result.removed.first {
            showBanner(NavigationTexts.noLongerExists(name: first.cachedTitle ?? app.titles.info(for: first.location, cachedTitle: nil).baseTitle))
        }
        guard let entry = result.entry else { return .ignored }
        reportNavigationRequest(entry.location)
        var before = history
        // The rollback of a failed step keeps the entry and moves the cursor back (NAV-150).
        if forward { _ = before.goBack() } else { _ = before.goForward() }
        return await load(kind: forward ? .forward : .back, historyBefore: before, restoring: entry.viewState, origin: .user)
    }

    /// Removes a search entry that was never committed: Back to the searched location without
    /// leaving the search in the Forward list (SRCH-007).
    func dropUncommittedSearchEntry() async {
        let searchEntry = history.current.id
        _ = await goBack()
        history.removeEntry(id: searchEntry)
    }

    /// Refresh (⌘R, F5; VIEW-203): re-enumerates and drops cached properties and thumbnails;
    /// search results re-run (SRCH-028). A tab that shows a failure placeholder (access denied, privacy,
    /// unavailable, another failure) loads its location again — the shared directory model of
    /// the folder is re-enumerated, so a permission granted meanwhile shows the items.
    public func refresh() {
        if case .search = location {
            search.rerun()
            return
        }
        if let comparison {
            comparison.refresh()
            return
        }
        folderSizes.invalidateAll()
        if let url = folderURL {
            app.services.metadata.invalidate(url)
            if let thumbnails = app.thumbnails { Task { await thumbnails.invalidate(itemsUnder: url) } }
            app.capacities.refreshVolume(containing: url, reason: .userRefresh)
        } else if location == .thisMac {
            for volume in app.volumes.volumes { app.capacities.refresh(volume, reason: .userRefresh) }
        }
        // Read before the reload, which clears the placeholder of a folder that is only in the cloud.
        let showedFailure = placeholder?.isFailure == true
        directory?.reload(invalidatingCaches: true)
        if showedFailure {
            let state = captureViewState()
            Task { _ = await self.load(kind: .replace, historyBefore: nil, restoring: state, origin: .user) }
        }
    }

    /// [Search Again] of the "Search results were cleared to free memory." placeholder
    /// (VIEWS-G281): the search runs again.
    func searchAgainAfterClearing() {
        guard case .searchResultsCleared? = placeholder else { return }
        placeholder = nil
        directory?.load()
        if let model = directory { model.setActivity(app.activity.locationActivity(forModel: model)) }
    }

    /// Stop (⌘., ⎋; NAV-022): cancels the enumeration and keeps the delivered items; a running
    /// recursive expansion of Details stops too and keeps the rows it showed (VIEWS-G232).
    public func stop() {
        storageInlineExpansion?.cancelRecursiveExpansion()
        if case .search = location, search.isRunning {
            search.stop()
            return
        }
        if let comparison, comparison.isWorking {
            comparison.cancel()
            return
        }
        directory?.stopLoading()
        isNavigating = false
    }

    // MARK: Loading

    private func load(kind: NavigationKind, historyBefore: NavigationHistory?, restoring state: NavigationHistory.ViewState, origin: NavigationOrigin) async -> NavigationOutcome {
        navigationGeneration += 1
        let generation = navigationGeneration
        pendingLease?.release()
        pendingLease = nil
        rename.cancel()
        let target = location
        if origin == .user { comparison?.openedByUser() }
        placeholder = nil
        notConnectedRemountURL = nil
        updateTitle()
        // Results of a search the tab leaves are kept, and a search it returns to starts with
        // them (SRCH-007).
        if let leaving = committedLease?.model, !leaving.location.isSameLocation(as: target) { search.rememberResults(of: leaving) }
        if kind == .back || kind == .forward { search.seedRememberedResults(for: target) }
        guard let lease = app.directoryModels.acquire(target) else {
            attach(lease: nil)
            placeholder = .failed(message: loc("navigation.unsupported"))
            return .failed(LocationFailure(kind: .unsupported, error: ExplorerError(.unsupported)))
        }
        trackNavigation(to: target, model: lease.model, generation: generation)
        pendingLease = lease
        contents.settings = app.arrangementSettings(for: target, filters: state.columnFilters)
        attach(directory: lease.model)
        pendingRestore = state
        isNavigating = true
        resolveView(for: target, directory: lease.model)
        let response = await lease.model.firstResponse()
        guard generation == navigationGeneration else { return .superseded }
        isNavigating = false
        switch response {
        case .loaded, .stopped, .loading, .idle:
            commit(lease: lease, origin: origin, target: target, restoring: state)
            return .committed
        case .failed(let failure):
            let canRollBack = historyBefore != nil && committedLease != nil && (kind == .push || kind == .back || kind == .forward)
            if failure.rollsBackNavigation, canRollBack, let historyBefore {
                rollBack(to: historyBefore)
                await presentRollbackFailure(failure, target: target, retry: { [weak self] in
                    guard let self else { return }
                    switch kind {
                    case .push: _ = await self.navigate(to: target, origin: origin)
                    case .back: _ = await self.goBack()
                    case .forward: _ = await self.goForward()
                    case .replace, .restore, .spring: _ = await self.replaceLocation(with: target, origin: origin)
                    }
                })
                return .rolledBack(failure)
            }
            commit(lease: lease, origin: origin, target: target, restoring: state)
            showFailure(failure, target: target)
            return .failed(failure)
        }
    }

    private func commit(lease: DirectoryModelLease, origin: NavigationOrigin, target: Location, restoring state: NavigationHistory.ViewState) {
        if committedLease !== lease { committedLease?.release() }
        committedLease = lease
        pendingLease = nil
        recordBookmarkIfMissing(for: target)
        search.follow(target)
        refreshTagUsage()
        if lease.model.table.count > 0 || lease.model.loadState == .loaded { restoreWhenReady(state) }
        app.didCommitNavigation(of: self, to: target, origin: origin)
        scheduleVisit(target, origin: origin)
        refreshFolderSyncState()
    }

    /// A history entry that started without a bookmark (a new tab or window, an external
    /// request) gets one once its folder loaded, so Back still finds it after a rename (NAV-084).
    private func recordBookmarkIfMissing(for target: Location) {
        guard history.current.bookmark == nil, target.folderURL != nil else { return }
        let entryID = history.current.id
        Task { [weak self] in
            guard let self, let bookmark = await self.app.bookmarkData(for: target) else { return }
            self.history.updateEntries { entry in
                guard entry.id == entryID, entry.bookmark == nil, entry.location.isSameLocation(as: target) else { return nil }
                var copy = entry
                copy.bookmark = bookmark
                return copy
            }
        }
    }

    private func rollBack(to previous: NavigationHistory) {
        pendingLease?.release()
        pendingLease = nil
        history = previous
        attach(directory: committedLease?.model)
        contents.settings = app.arrangementSettings(for: location, filters: history.current.viewState.columnFilters)
        if let model = committedLease?.model { resolveView(for: location, directory: model) }
        updateTitle()
        restoreWhenReady(history.current.viewState)
    }

    private func presentRollbackFailure(_ failure: LocationFailure, target: Location, retry: @escaping () async -> Void) async {
        guard let dialogs = app.dialogs else { return }
        let anchor = DialogAnchor.window(window?.id)
        switch failure.kind {
        case .ancestorDenied(let blocking):
            let name = app.titles.info(for: .folderLocation(blocking), cachedTitle: nil).baseTitle
            await dialogs.showAccessDenied(AccessDeniedRequest(blockingFolder: blocking, message: NavigationTexts.accessDenied(name: name)), anchor: anchor)
        case .unavailable(let remount):
            var remountURL = remount
            if remountURL == nil { remountURL = await app.remountURL(for: target) }
            let request = LocationUnavailableRequest(
                location: target, title: NavigationTexts.unavailableTitle,
                message: NavigationTexts.unavailableMessage(path: app.editText(for: target)),
                offersReconnect: remountURL != nil, remountURL: remountURL
            )
            switch await dialogs.showLocationUnavailable(request, anchor: anchor) {
            case .ok:
                break
            case .tryAgain:
                await retry()
            case .reconnect:
                guard let remountURL, let mounter = app.services.networkMounter else { return }
                if (try? await mounter.mount(remountURL)) != nil { await retry() }
            }
        default:
            break
        }
    }

    private func showFailure(_ failure: LocationFailure, target: Location) {
        placeholder = placeholder(for: failure, target: target)
        isCloudOnlyPlaceholder = failure.error.kind == .notDownloaded
    }

    private func placeholder(for failure: LocationFailure, target: Location) -> TabPlaceholder {
        switch failure.kind {
        case .privacyDenied:
            return .privacyDenied(message: NavigationTexts.privacyPlaceholder, buttonTitle: NavigationTexts.openPrivacySettingsTitle)
        case .accessDenied:
            // A search whose scope was refused says so (GATE-R7); folders offer the access
            // placeholder with its buttons.
            if case .search = target {
                return .failed(message: NavigationTexts.searchRefused(name: failure.error.displayItemName ?? app.titles.info(for: target, cachedTitle: nil).baseTitle))
            }
            return .accessDenied(message: NavigationTexts.accessDeniedPlaceholder)
        case .unavailable(let remount):
            return .unavailable(title: NavigationTexts.unavailableTitle, message: NavigationTexts.unavailableMessage(path: app.editText(for: target)),
                                offersReconnect: remount != nil)
        case .serverNotResponding(let host, _):
            // [Try Again] reloads; [Disconnect] ejects ``unresponsiveServerVolume`` (DEV-052).
            return .unavailable(title: ServerResponsiveness.message(host: host), message: app.editText(for: target), offersReconnect: false)
        case .ancestorDenied(let blocking):
            return .failed(message: NavigationTexts.accessDenied(name: FileNameCodec.displayName(of: blocking)))
        case .unsupported, .other:
            return .failed(message: failure.error.message)
        }
    }

    /// The network volume whose server stopped responding while the tab listed it (DEV-052):
    /// the placeholder offers [Disconnect] for it next to [Try Again]; `nil` otherwise.
    public var unresponsiveServerVolume: VolumeRecord? {
        guard case .failed(let failure)? = directory?.loadState, case .serverNotResponding = failure.kind, placeholder != nil,
              let url = folderURL else { return nil }
        return app.volumes.volume(containing: url)
    }

    /// [Open Privacy Settings] of the privacy placeholder (NAV-151).
    public func openPrivacySettings() async {
        let insideUserFolders = folderURL.map { $0.modelPath.hasPrefix(app.homeDirectory.modelPath + "/") } ?? false
        let error = ExplorerError(.privacyDenied, url: folderURL)
        let category = PermissionsService.privacyCategory(for: error, isInsideUserFolders: insideUserFolders) ?? .fullDiskAccess
        await app.services.privacy.openPrivacySettings(for: category)
    }

    private func attach(lease: DirectoryModelLease?) {
        attach(directory: lease?.model)
    }

    private func attach(directory model: DirectoryModel?) {
        directoryToken?.cancel()
        directoryToken = nil
        directory = model
        capabilities = model?.capabilities ?? (app.locationProviders.capabilities(for: location))
        contents.attach(model)
        if let model {
            directoryToken = model.addObserver { [weak self] event in self?.directoryEvent(event) }
            model.setActivity(app.activity.locationActivity(forModel: model))
        }
        folderSizes.directoryChanged()
        git.directoryChanged()
    }

    private func directoryEvent(_ event: DirectoryModelEvent) {
        switch event {
        case .loaded(_, let isFirst, _):
            // The folder's access class arrives with its first batch (DEV-061: a read-only
            // folder offers no New or Paste).
            if let model = directory, model.capabilities != capabilities { capabilities = model.capabilities }
            // A listed protected folder: background work may touch its root now (NAV-151).
            if isFirst, let url = directory?.location.folderURL { app.folderWasListed(url) }
            if isFirst, let state = pendingRestore { restoreWhenReady(state) }
            if isFirst, let model = directory, resolvedView.settings.folderTypeSource == .undetermined || resolvedView.resolution == nil {
                resolveView(for: location, directory: model)
            }
        case .identity(let change):
            Task { await self.handleIdentity(change) }
        case .changed(let added, let updated, let removed, _, _):
            folderSizes.itemsChanged(added: added, updated: updated, removed: removed)
            git.itemsChanged(added + updated + removed)
            metadata.invalidate(updated + removed)
            if !added.isEmpty || !updated.isEmpty { metadata.refresh() }
            if !removed.isEmpty {
                app.clipboard.itemsDisappeared(removed)
                // A renamed or removed file's foreign progress belongs to its old name (MAC-G051).
                app.foreignProgress.itemsDisappeared(removed)
            }
            scheduleSyncStateRefresh()
            if !added.isEmpty || !removed.isEmpty { refreshTagUsage() }
        case .willDiscard:
            // The projection still shows the items (VIEWS-G283): after the discard the
            // contents are empty and the selection pruned.
            directoryWillBeDiscarded()
        case .discarded:
            metadata.cancelAll()
            directoryWasDiscarded()
            if case .search = location {
                // Search results go only under memory pressure; the tab offers [Search Again]
                // instead of re-running a possibly long search by itself (VIEWS-G281).
                placeholder = .searchResultsCleared(message: NavigationTexts.searchClearedMessage, buttonTitle: NavigationTexts.searchAgainTitle)
            }
        case .stateChanged(let state):
            // An administrator listing (DEV-162) is read-only until the folder is listed again.
            if let model = directory, model.capabilities != capabilities { capabilities = model.capabilities }
            if case .failed(let failure) = state, !isNavigating { showFailure(failure, target: location) }
            if state.isLoading, isCloudOnlyPlaceholder, !isNavigating {
                isCloudOnlyPlaceholder = false
                if placeholder?.isFailure == true { placeholder = nil }
            }
            // The last batch was shown before the load state changed (VIEWS-G281).
            if !state.isLoading { applyPendingScrollAnchor() }
            if case .loaded = state {
                // A shared model that failed before loaded now (another tab refreshed it, or the
                // folder was listed with administrator rights, DEV-162).
                if let placeholder, placeholder.isFailure, !isNavigating { self.placeholder = nil }
                if let pending = pendingRestore { restoreWhenReady(pending) }
                refreshTagUsage()
            }
        case .slow, .sections, .valuesLoaded:
            break
        }
    }

    private func restoreWhenReady(_ state: NavigationHistory.ViewState) {
        guard let directory, !contents.isArranging, directory.table.count > 0 || !directory.loadState.isLoading else {
            pendingRestore = state
            return
        }
        pendingRestore = nil
        let snapshot = contents.snapshot
        var ids = state.selection.filter { snapshot.contains($0) }
        if ids.isEmpty, let first = state.selection.first, snapshot.row(of: first) == nil, directory.loadState.isLoading {
            pendingRestore = state
            return
        }
        if ids.isEmpty, !state.selection.isEmpty {
            // A selected item vanished: its neighbour in sort order is selected (NAV-081).
            ids = neighbourOfVanished(state.selection, in: snapshot).map { [$0] } ?? []
        }
        if !ids.isEmpty {
            selection.setSelection(ids, focus: state.focusedItem.flatMap { snapshot.contains($0) ? $0 : nil } ?? ids.first, cause: .restored)
        }
        // The entry's expansion (Back, Forward), else the folder's remembered one (VIEWS-G237).
        applyExpansion(state.expandedFolders.isEmpty ? storedExpansion() : state.expandedFolders)
        if let browserView {
            var restored = state
            restored.selection = ids
            browserView.restore(restored)
            if let center = pendingCentering, snapshot.contains(center) {
                browserView.reveal([center], selects: true, position: .centered)
                pendingCentering = nil
            }
            pendingScrollAnchor = directory.loadState.isLoading || !contents.showsLatestItems ? state.scrollAnchor : nil
            pendingScrollSelectionRevision = selection.revision
        } else {
            scrollAnchor = state.scrollAnchor
        }
    }

    /// The item that takes the place of a vanished selected item in the current sort order
    /// (NAV-081: its nearest neighbour).
    private func neighbourOfVanished(_ previous: [ItemID], in snapshot: ContentsSnapshot) -> ItemID? {
        guard !snapshot.isEmpty, let first = previous.first else { return nil }
        let url = URL(filePath: first.rawValue)
        let probe = FileItem(id: first, url: url, kind: .file)
        let settings = contents.settings
        let sorter = ItemSorter(options: ItemSorter.Options(
            sort: settings.sort, keepsFoldersOnTop: settings.keepsFoldersOnTop, usesNaturalOrder: settings.usesNaturalOrder,
            breaksTiesByPath: settings.breaksTiesByPath, nameFormatter: DisplayNameFormatter(showsExtensions: settings.showsFileNameExtensions)
        ))
        // A binary search over the rows: only the compared rows are built (a large folder's
        // rows are not materialized).
        var low = 0, high = snapshot.count
        while low < high {
            let middle = (low + high) / 2
            if sorter.areInIncreasingOrder(snapshot[middle], probe) { low = middle + 1 } else { high = middle }
        }
        return snapshot.id(atRow: min(low, snapshot.count - 1))
    }

    private func resolveView(for target: Location, directory model: DirectoryModel) {
        viewTask?.cancel()
        let capabilities = model.capabilities
        let children = model.table.isEmpty ? nil : Array(model.table.rows.prefix(FolderTypeDetector.sampleSize))
        let volumeClass = app.volumeClass(for: target)
        let isCloud = target.folderURL.map { app.isCloudFolder($0) } ?? false
        viewTask = Task { [weak self] in
            guard let self else { return }
            let resolved = await self.app.viewSettingsService.resolve(target, capabilities: capabilities, children: children, volumeClass: volumeClass,
                                                                     isCloudFolder: isCloud)
            guard !Task.isCancelled, self.location.isSameLocation(as: target) else { return }
            self.apply(self.applyingRequestedView(to: resolved, at: target))
            self.restoreStoredExpansionIfNeeded()
        }
    }

    // MARK: Expansion memory (VIEWS-G237)

    /// The folder's remembered expansion (`view.details.rememberExpandedFolders`): the stored
    /// entries of the resolved view as item identities, level 1 only on network volumes.
    private func storedExpansion() -> [ItemID] {
        guard app.settings[AppSettings.Keys.viewDetailsRememberExpandedFolders], let folder = folderURL, resolvedView.context != nil,
              resolvedView.settings.layout == .details else { return [] }
        let levelOneOnly = app.volumes.volume(containing: folder)?.volumeClass.usesNetworkPolicy ?? false
        return ViewSettingsService.expandedIDs(resolvedView.settings.expandedFolders, in: folder, levelOneOnly: levelOneOnly)
    }

    /// Applies the remembered expansion once the folder's view is resolved, when the history
    /// entry has none and nothing is expanded yet (a new navigation to the folder).
    private func restoreStoredExpansionIfNeeded() {
        guard expandedFolders.isEmpty, history.current.viewState.expandedFolders.isEmpty, pendingRestore == nil else { return }
        let stored = storedExpansion()
        if !stored.isEmpty { applyExpansion(stored) }
    }

    /// Sets ``expandedFolders`` without recording it again.
    private func applyExpansion(_ ids: [ItemID]) {
        isApplyingExpansion = true
        expandedFolders = ids
        isApplyingExpansion = false
    }

    /// Stores the expansion per folder shortly after it changes (only in folders, only while
    /// the setting is on; the store also checks `view.rememberFolderViews`).
    private func scheduleExpansionRecording() {
        expansionRecording?.cancel()
        guard folderURL != nil, app.settings[AppSettings.Keys.viewDetailsRememberExpandedFolders] else { return }
        let target = location
        expansionRecording = app.scheduler.schedule(after: Self.expansionRecordingDelay) { [weak self] in
            guard let self, self.location.isSameLocation(as: target), let folder = self.folderURL else { return }
            self.app.viewSettingsService.recordExpandedFolders(self.expandedFolders, in: folder, for: self.resolvedView)
        }
    }

    private func apply(_ resolved: ResolvedViewSettings) {
        resolvedView = resolved
        var arrangement = contents.settings
        arrangement.sort = resolved.settings.sort
        arrangement.groupBy = resolved.settings.groupBy
        arrangement.groupAscending = resolved.settings.groupBy == nil ? nil : resolved.settings.groupAscending
        arrangement.groupBucketKind = resolved.settings.groupBy == nil ? nil : resolved.settings.groupBucketKind
        contents.settings = arrangement
        contents.collapsedGroups = resolved.settings.collapsedGroups
        app.metadataConfigurationChanged(for: self)
        if case .library(let id) = location { app.libraryArrangementChanged(id, settings: resolved.settings) }
        folderSizes.reconsider()
    }

    /// Changes the view of the location (layout, sort, grouping, columns, icon size) and
    /// records it in the per-folder store; every tab on the folder follows (VIEW-076).
    public func updateView(_ change: (inout ViewSettings) -> Void) {
        var settings = resolvedView.settings
        let before = settings
        change(&settings)
        guard settings != before else { return }
        resolvedView.settings = settings
        apply(resolvedView)
        app.viewSettingsService.record(settings, for: resolvedView)
        app.navigationAnnouncements.viewChanged(from: before, to: settings, tab: self)
        app.viewSettingsDidChange(resolvedView, from: self)
    }

    /// Re-resolves the view (another tab changed the same folder's view).
    public func reloadView() {
        guard let directory else { return }
        resolveView(for: location, directory: directory)
    }

    /// Collapses or expands a group (VIEW-052, recorded per folder).
    public func setGroup(_ groupID: String, collapsed: Bool) {
        updateView { settings in
            if collapsed { settings.collapsedGroups.insert(groupID) } else { settings.collapsedGroups.remove(groupID) }
        }
    }

    /// View ▸ Filter ▸ Clear All Filters (VIEW-065).
    public func clearFilters() {
        columnFilters = []
        contents.settings.kindFilter = []
    }

    // MARK: Identity and deletion (NAV-152, NAV-153, TAB-022)

    private func handleIdentity(_ change: LocationIdentityChange) async {
        switch change {
        case .moved(let newLocation):
            guard let oldPath = folderURL?.modelPath, let newPath = newLocation.folderURL?.modelPath else {
                _ = await replaceLocation(with: newLocation, viewState: captureViewState())
                return
            }
            var state = captureViewState()
            let map: (ItemID) -> ItemID = { id in
                guard id.rawValue.hasPrefix(oldPath + "/") else { return id }
                return ItemID(rawValue: newPath + id.rawValue.dropFirst(oldPath.count))
            }
            state.selection = state.selection.map(map)
            state.focusedItem = state.focusedItem.map(map)
            state.expandedFolders = state.expandedFolders.map(map)
            if let anchor = state.scrollAnchor { state.scrollAnchor = NavigationHistory.ScrollAnchor(itemID: map(anchor.itemID), offset: anchor.offset) }
            _ = await replaceLocation(with: newLocation, viewState: state)
        case .deleted:
            let name = titleInfo.baseTitle
            showBanner(NavigationTexts.wasDeleted(name: name))
            let fallback = await app.nearestExistingAncestor(of: location)
            _ = await replaceLocation(with: fallback)
        case .volumeUnmounted:
            _ = await replaceLocation(with: .thisMac)
        }
    }

    /// Shows a banner for 5 s (NAV-084, NAV-152).
    public func showBanner(_ text: String) {
        show(NavigationBanner(text: text), handler: nil)
    }

    /// Shows a banner with buttons (TAB-072); it stays until ``performBannerAction(_:)`` or
    /// ``dismissBanner()``. `handler` runs with the chosen action's identity, after the banner
    /// closed.
    public func showBanner(_ banner: NavigationBanner, handler: @escaping (String) async -> Void) {
        show(banner, handler: handler)
    }

    private func show(_ banner: NavigationBanner, handler: ((String) async -> Void)?) {
        bannerWork?.cancel()
        bannerWork = nil
        self.banner = banner
        bannerHandler = handler
        guard !banner.isPersistent else { return }
        bannerWork = app.scheduler.schedule(after: Self.bannerDuration) { [weak self] in
            guard let self, self.banner?.id == banner.id else { return }
            self.banner = nil
        }
    }

    /// A button of the shown banner was chosen: the banner closes and its handler runs. Returns
    /// `false` when no banner with that action is shown.
    @discardableResult
    public func performBannerAction(_ actionID: String) async -> Bool {
        guard let banner, banner.actions.contains(where: { $0.id == actionID }) else { return false }
        let handler = bannerHandler
        dismissBanner()
        await handler?(actionID)
        return true
    }

    /// Dismisses the banner (its close button, ⎋ in the banner).
    public func dismissBanner() {
        bannerWork?.cancel()
        bannerWork = nil
        banner = nil
        bannerHandler = nil
    }

    // MARK: Activity (TABS-G10 … TABS-G13)

    /// Sets the tier (the activity controller calls it).
    func setActivity(_ tier: TabActivityTier) {
        guard tier != activityTier else { return }
        let promoted = tier > activityTier
        activityTier = tier
        defer { updateBackgroundWork() }
        if promoted, !hasStarted {
            // A restored background tab loads when it first becomes visible (VIEWS-G283); one
            // that was not validated yet is validated first (TABS-G14).
            if app.restoreValidator.validateNow(self) { return }
            ModelSignposts.measure(.tabOpen, "rebuilt") { start() }
            return
        }
        if let directory {
            // A discarded model re-enumerates when its tab is shown again (VIEWS-G281), never when
            // it only becomes warm: tabs returning to warm after memory pressure do not reload
            // all at once (VIEWS-G284). Discarded search results wait for [Search Again].
            if promoted, tier == .foreground, directory.isDiscarded, !isShowingClearedSearch { directory.load() }
            directory.setActivity(app.activity.locationActivity(forModel: directory))
            if promoted, directory.table.isEmpty, directory.isDiscarded == false, let state = pendingRestore { restoreWhenReady(state) }
        }
        search.setActivity(tier)
        if promoted, tier == .foreground, folderSyncState != nil || needsSyncStateRefresh { refreshFolderSyncState() }
    }

    /// Folder sizes and extended values load only for a foreground tab (TABS-G12), and folder
    /// sizes pause under thermal or memory pressure (TABS-G15); the activity controller calls
    /// this whenever tiers or resource conditions change.
    func updateBackgroundWork() {
        folderSizes.updateRunState()
        git.updateRunState()
        metadata.updateRunState()
        // Details' expanded network folders are polled only while the tab is shown.
        storageInlineExpansion?.setPollingAllowed(activityTier == .foreground)
    }

    /// The facts that decide which optional columns apply in the tab's location (C.0.5): a
    /// cloud folder offers the cloud columns, a folder inside a shown Git repository the Git
    /// columns (header menu, Choose Details, DEV-125).
    public var propertyLocationContext: PropertyCatalog.LocationContext {
        PropertyCatalog.LocationContext(isCloudFolder: folderSyncState != nil, isInsideGitRepository: git.isInsideRepository)
    }

    func setFolderSyncState(_ state: FolderSyncState?) {
        if folderSyncState != state { folderSyncState = state }
    }

    /// Re-reads the sync state of a cloud folder shortly after its items changed.
    private func scheduleSyncStateRefresh() {
        guard folderSyncState != nil, syncStateWork == nil else { return }
        syncStateWork = app.scheduler.schedule(after: Self.syncStateRefreshDelay) { [weak self] in
            self?.syncStateWork = nil
            self?.refreshFolderSyncState()
        }
    }

    /// The directory model is about to be discarded to free memory: the view state (selection,
    /// focus, scroll position, expanded folders, filters) is recorded while the items are still
    /// shown, and restored when the model reloads on activation (VIEWS-G281, VIEWS-G283).
    func directoryWillBeDiscarded() {
        pendingRestore = captureViewState()
    }

    /// The directory model was discarded; it reloads on activation.
    func directoryWasDiscarded() {
        // A discard without the announcement (none today) still keeps what is left.
        if pendingRestore == nil { pendingRestore = captureViewState() }
        ModelSignposts.emit(.tabModelDiscarded, location.identityKey)
    }

    /// Another app's progress for an item of the tab (MAC-G051): the views draw the icon bar,
    /// the Status column and the dimmed name from it; `nil` when no other app reports one.
    public func foreignProgress(of id: ItemID) -> ForeignItemProgress? {
        guard let item = contents.item(withID: id) ?? contents.anyItem(withID: id) else { return nil }
        return app.foreignProgress.itemProgress(of: item)
    }

    /// The Status column text of a partial download (MAC-G052): "Incomplete download" /
    /// „Download unvollständig“ for a Safari `.download` bundle, a `.crdownload`, `.part` or
    /// `.partial` file while no app publishes a progress for it (the bar of MAC-G051 is shown
    /// then); `nil` for every other item. A Safari bundle whose `Info.plist` records the bytes so
    /// far and the total says so: "Incomplete download (12 MB of 80 MB)" in `view.sizeUnits`
    /// (the Status column loads that detail, ``MetadataScheduler``).
    public func incompleteDownloadText(of id: ItemID) -> String? {
        guard let item = contents.item(withID: id) ?? contents.anyItem(withID: id) ?? storageInlineExpansion?.item(withID: id),
              Self.isPartialDownload(item) else { return nil }
        let sizes = SizeFormatter(units: app.settings[AppSettings.Keys.viewSizeUnits], locale: LocalizationOverride.formattingLocale)
        return Self.incompleteDownloadText(for: item, hasForeignProgress: app.foreignProgress.itemProgress(of: item) != nil, sizeFormatter: sizes)
    }

    /// The partial-download text of an item (``incompleteDownloadText(of:)``), with the progress
    /// its details recorded.
    nonisolated static func incompleteDownloadText(for item: FileItem, hasForeignProgress: Bool, sizeFormatter: SizeFormatter = SizeFormatter()) -> String? {
        guard !hasForeignProgress, isPartialDownload(item) else { return nil }
        return PartialDownloadDetector.statusText(for: item, sizeFormatter: sizeFormatter)
    }

    /// Whether the listing flagged the item as a partial download or its name and kind make it one.
    private nonisolated static func isPartialDownload(_ item: FileItem) -> Bool {
        item.flags.contains(.partialDownload) || PartialDownloadDetector.kind(of: item) != nil
    }

    /// Whether the tab shows the "Search results were cleared" placeholder.
    private var isShowingClearedSearch: Bool {
        if case .searchResultsCleared? = placeholder { return true }
        return false
    }

    // MARK: Titles

    /// Recomputes the title facts (navigation, rename, language or setting change; TAB-022).
    public func updateTitle() {
        titleInfo = app.titles.info(for: location, cachedTitle: history.current.cachedTitle)
        history.updateCurrentTitle(titleInfo.cacheTitle)
        window?.tabTitlesChanged()
    }

    // MARK: Contents

    private func contentsDidChange(_ change: ContentsChange) {
        if change.isExternal, !change.isCatchUp, change.cause == .itemsChanged {
            app.folderChangeAnnouncer.record(change, tab: self)
        }
    }

    /// A recorded view state is restored once every observer, the tab's view included, shows the
    /// change: restoring earlier would scroll a view that does not have the anchor's row yet,
    /// and the view would then start at the top (VIEWS-G281).
    private func contentsDidSettle(_ change: ContentsChange) {
        guard change.cause == .loading || change.cause == .arrangement else { return }
        if let state = pendingRestore {
            restoreWhenReady(state)
        } else {
            applyPendingScrollAnchor()
        }
    }

    /// Applies the scroll position restored while the folder was loading again, once the final
    /// order is shown (the load ended and the snapshot shows the model's latest items).
    private func applyPendingScrollAnchor() {
        guard let anchor = pendingScrollAnchor, let directory, !directory.loadState.isLoading, contents.showsLatestItems else { return }
        pendingScrollAnchor = nil
        guard selection.revision == pendingScrollSelectionRevision else { return }
        if let browserView { browserView.restore(NavigationHistory.ViewState(scrollAnchor: anchor)) } else { scrollAnchor = anchor }
    }

    /// A spare window showing this tab was adopted at its prepared location: the visit counts
    /// now (Recent Folders, frequent folders), as if the user had navigated (VIEWS-G221).
    func spareWasAdopted(origin: NavigationOrigin) {
        scheduleVisit(location, origin: origin)
    }

    private func scheduleVisit(_ target: Location, origin: NavigationOrigin) {
        visitWork?.cancel()
        guard origin == .user || origin == .external, let url = target.folderURL else { return }
        let recent = app.stores.recentItems
        Task { _ = await recent.recordNavigation(to: url, origin: origin.visitOrigin) }
        visitWork = app.scheduler.schedule(after: Self.visitDwell) { [weak self] in
            guard let self, self.location.isSameLocation(as: target) else { return }
            let nameIndex = self.app.nameIndex
            Task {
                // A counted visit may add the folder to the name index (SRCH-104).
                if await recent.recordFolderVisit(url, origin: origin.visitOrigin) { nameIndex?.folderVisited(url) }
            }
        }
    }

    // MARK: Navigation signposts (VIEWS-G285, VIEWS-G222)

    /// The Navigate intervals of a load: first rows (the first batch is shown) and complete
    /// (the final order), with the item count and the volume class; local folders are checked
    /// against the budgets of VIEWS-G222 (first rows ≤ 150 ms; final order ≤ 300 ms for 10,000
    /// items, ≤ 1,000 ms for 100,000).
    private func trackNavigation(to target: Location, model: DirectoryModel, generation: Int) {
        endNavigationSignposts("superseded")
        let volumeClass = app.volumeClass(for: target).map { "\($0)" } ?? "virtual"
        let firstRows = ModelSignposts.begin(.navigate, "first rows \(volumeClass)")
        let complete = ModelSignposts.begin(.navigate, "complete \(volumeClass)")
        pendingNavigationSignposts = [firstRows, complete]
        let isLocal = app.volumeClass(for: target).map { !$0.usesNetworkPolicy } ?? false
        let clock = ContinuousClock()
        let start = clock.now
        var shownFirstRows = false
        func milliseconds() -> Double {
            let elapsed = clock.now - start
            return Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
        }
        navigationSignpostToken = model.addObserver { [weak self, weak model] event in
            guard let self, let model else { return }
            let finished: Bool
            switch event {
            case .loaded(_, _, let isFinal): finished = isFinal
            case .stateChanged(let state): finished = !state.isLoading && state != .idle
            default: return
            }
            if !shownFirstRows {
                shownFirstRows = true
                if !self.pendingNavigationSignposts.isEmpty { self.pendingNavigationSignposts.removeFirst() }
                ModelSignposts.end(firstRows, "\(model.table.count) items")
                if isLocal { ModelSignposts.checkBudget("navigate.firstRows", milliseconds: milliseconds(), limit: 150) }
            }
            guard finished, self.navigationGeneration == generation else { return }
            let count = model.table.count
            self.pendingNavigationSignposts.removeAll()
            ModelSignposts.end(complete, "\(count) items")
            if isLocal, count <= 100_000 {
                ModelSignposts.checkBudget("navigate.complete", milliseconds: milliseconds(), limit: count <= 10_000 ? 300 : 1_000)
            }
            self.navigationSignpostToken?.cancel()
            self.navigationSignpostToken = nil
        }
        if model.loadState == .loaded {
            endNavigationSignposts("\(model.table.count) items")
        }
    }

    /// Ends the open Navigate intervals (a shared model that is loaded already, or a navigation
    /// that another one replaced).
    private func endNavigationSignposts(_ message: String) {
        navigationSignpostToken?.cancel()
        navigationSignpostToken = nil
        for token in pendingNavigationSignposts { ModelSignposts.end(token, message) }
        pendingNavigationSignposts = []
    }

    // MARK: Tags that are no longer used (SEARCH-G014)

    /// Checks whether an empty tag view's tag is still used anywhere.
    private func refreshTagUsage() {
        tagUsageTask?.cancel()
        tagUsageTask = nil
        guard case .tag(let tag) = location, let model = directory, model.table.isEmpty, model.loadState == .loaded,
              let provider = app.virtualProviders.tag else {
            if tagNoLongerUsedMessage != nil { tagNoLongerUsedMessage = nil }
            return
        }
        let name = app.stores.tags.entry(named: tag.name)?.name ?? tag.name
        tagUsageTask = Task { [weak self] in
            let inUse = await provider.isTagInUse(tag)
            guard let self, !Task.isCancelled, case .tag(let shown) = self.location, shown == tag else { return }
            let message = inUse ? nil : TagLocationProvider.noLongerUsedMessage(tagName: name)
            if self.tagNoLongerUsedMessage != message { self.tagNoLongerUsedMessage = message }
        }
    }

    /// Show All Tags (the button of a tag view whose tag is no longer used, SEARCH-G014).
    public func showAllTags() async {
        _ = await navigate(to: .allTags)
    }

    // MARK: Identity of tabs that have not loaded (TAB-022, TABS-G10)

    /// A restored background tab loads only when it is first shown (VIEWS-G283), but while its
    /// window is visible it still follows its folder: a rename retitles it (no history entry), a
    /// deletion moves it to the nearest existing ancestor with the NAV-152 banner, an unmounted
    /// volume moves it to This Mac. Folders on network volumes are not watched before activation
    /// (no network I/O for background tabs, TABS-G14). The activity controller calls this
    /// whenever tiers or window visibility change.
    func updateDormantIdentityWatch(windowIsVisible: Bool) {
        // Every tier change visits every tab: a tab that already follows its unchanged entry is
        // done at once (a warm switch among 1 000 tabs, TABS-G16). Starting, closing and a
        // replaced entry change the entry or end the watch.
        if windowIsVisible, dormantIdentityTask != nil, dormantIdentityEntryID == history.current.id, !hasStarted { return }
        let folder = hasStarted || notConnectedRemountURL != nil || closeReason != nil ? nil : folderURL
        guard windowIsVisible, let folder else {
            if dormantIdentityTask != nil { stopDormantIdentityWatch() }
            return
        }
        let path = folder.modelPath
        if dormantIdentityFolder == path {
            dormantIdentityEntryID = history.current.id
            return
        }
        // No file-system call before the volume list is known, on network volumes and on
        // unmounted ones (TABS-G14); the activity controller asks again when the list changes.
        guard !app.defersBackgroundAccess(to: folder) else {
            if dormantIdentityTask != nil { stopDormantIdentityWatch() }
            return
        }
        stopDormantIdentityWatch()
        dormantIdentityFolder = path
        dormantIdentityEntryID = history.current.id
        let watcher = app.services.watcher
        dormantIdentityTask = Task { [weak self] in
            let subscription = await watcher.watchIdentity(of: folder)
            for await event in subscription.events {
                guard let self, !Task.isCancelled, !self.hasStarted else { break }
                await self.dormantIdentityChanged(event)
            }
            await watcher.release(subscription)
        }
    }

    /// Whether the tab follows its folder's identity without having loaded it (tests).
    var isWatchingDormantIdentity: Bool { dormantIdentityTask != nil }

    private func stopDormantIdentityWatch() {
        dormantIdentityTask?.cancel()
        dormantIdentityTask = nil
        dormantIdentityFolder = nil
        dormantIdentityEntryID = nil
    }

    private func dormantIdentityChanged(_ event: FolderIdentityEvent) async {
        let target: Location
        var state = history.current.viewState
        switch event {
        case .renamed(let url):
            target = .folderLocation(url)
            if let oldPath = folderURL?.modelPath {
                let newPath = url.modelPath
                let map: (ItemID) -> ItemID = { id in
                    guard id.rawValue.hasPrefix(oldPath + "/") else { return id }
                    return ItemID(rawValue: newPath + id.rawValue.dropFirst(oldPath.count))
                }
                state.selection = state.selection.map(map)
                state.focusedItem = state.focusedItem.map(map)
                state.expandedFolders = state.expandedFolders.map(map)
                if let anchor = state.scrollAnchor { state.scrollAnchor = NavigationHistory.ScrollAnchor(itemID: map(anchor.itemID), offset: anchor.offset) }
            }
        case .deleted:
            showBanner(NavigationTexts.wasDeleted(name: titleInfo.baseTitle))
            target = await app.nearestExistingAncestor(of: location)
            state = .empty
        case .volumeUnmounted:
            target = .thisMac
            state = .empty
        }
        guard !hasStarted else { return }
        let bookmark = await app.bookmarkData(for: target)
        guard !hasStarted else { return }
        history.replaceCurrent(target, bookmark: bookmark, viewState: state, cachedTitle: nil)
        dormantIdentityEntryID = nil
        updateTitle()
        updateDormantIdentityWatch(windowIsVisible: window.map { app.activity.isEffectivelyVisible($0) } ?? false)
    }

    /// Closes the tab's resources (the tab was closed). A running inline rename commits the
    /// typed name like any focus loss (TAB-004, OPS-085); the commit keeps the tab alive until
    /// its job is submitted.
    func close() {
        split?.companion.close()
        navigationGeneration += 1
        search.teardown()
        if rename.isEditing, let typed = browserView?.pendingRenameText {
            let coordinator = rename
            Task { [self] in
                _ = await coordinator.commit(typed)
                _ = self
            }
        } else {
            rename.cancel()
        }
        directoryToken?.cancel()
        pendingLease?.release()
        committedLease?.release()
        pendingLease = nil
        committedLease = nil
        contents.attach(nil)
        bannerWork?.cancel()
        visitWork?.cancel()
        viewTask?.cancel()
        syncStateWork?.cancel()
        syncStateWork = nil
        storageInlineExpansion?.tearDown()
        folderSizes.tearDown()
        git.tearDown()
        inFlightToken?.cancel()
        stopDormantIdentityWatch()
        tagUsageTask?.cancel()
        endNavigationSignposts("closed")
    }
}

extension TabModel {
    // MARK: Spring sessions (NAV-G010 … NAV-G013)

    /// Starts the provisional history of a spring session; the current view state (with the
    /// dragged items selected) is the origin.
    func beginSpringSession() {
        history.beginProvisional(leavingState: captureViewState())
    }

    /// A provisional hop (a spring-loaded folder item, segment or navigation-pane node).
    func springNavigate(to target: Location) async {
        guard !target.isSameLocation(as: location) else { return }
        if !history.isProvisional { beginSpringSession() }
        history.updateCurrentViewState(captureViewState())
        let bookmark = await app.bookmarkData(for: target)
        history.provisionalNavigate(to: target, bookmark: bookmark)
        _ = await springLoad(restoring: .empty)
    }

    /// A provisional Back, Forward or Up (the navigation-bar buttons during a drag).
    func springStep(_ button: SpringDestination.HistoryButton) async {
        if !history.isProvisional { beginSpringSession() }
        switch button {
        case .back:
            history.updateCurrentViewState(captureViewState())
            guard let entry = history.provisionalGoBack() else { return }
            _ = await springLoad(restoring: entry.viewState)
        case .forward:
            history.updateCurrentViewState(captureViewState())
            guard let entry = history.provisionalGoForward() else { return }
            _ = await springLoad(restoring: entry.viewState)
        case .up:
            guard let up = NavigationHistory.upTarget(from: location, in: app.volumeSnapshot, serversUnderNetwork: app.serversUnderNetwork) else { return }
            await springNavigate(to: up.location)
        }
    }

    /// The drop landed in this tab: the sprung location stays and becomes one history entry
    /// (NAV-G011); the folder is recorded once as a recent folder.
    func commitSpringSession() {
        guard let result = history.commitProvisional() else { return }
        if result.addedEntry { recordSprungVisit(result.location) }
        updateTitle()
    }

    /// No drop in this tab: the origin location and its view state come back (NAV-G010).
    func revertSpringSession() {
        let sprung = location
        guard let origin = history.rollbackProvisional() else { return }
        updateTitle()
        guard !origin.location.isSameLocation(as: sprung) else { return }
        Task { _ = await self.springLoad(restoring: origin.viewState) }
    }

    private func springLoad(restoring state: NavigationHistory.ViewState) async -> NavigationOutcome {
        await load(kind: .spring, historyBefore: nil, restoring: state, origin: .springHop)
    }

    private func recordSprungVisit(_ target: Location) {
        scheduleVisit(target, origin: .user)
    }
}

extension DirectoryModel {
    /// Waits until the model delivered its first batch or stopped loading.
    public func firstResponse() async -> DirectoryLoadState {
        if !loadState.isLoading || !table.isEmpty || hasDeliveredBatch { return loadState }
        return await withCheckedContinuation { continuation in
            var token: ObserverToken?
            var resumed = false
            token = addObserver { [weak self] event in
                guard !resumed else { return }
                let done: Bool
                switch event {
                case .loaded, .discarded: done = true
                case .stateChanged(let state): done = !state.isLoading
                default: done = false
                }
                guard done else { return }
                resumed = true
                token?.cancel()
                continuation.resume(returning: self?.loadState ?? .idle)
            }
        }
    }
}
