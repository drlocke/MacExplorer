import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation
import QuickLookUI

/// The content area of one tab (VIEW-001, plan §4.2): hosts the layout of the folder's view,
/// implements the Model's ``BrowserViewControlling`` contract (rename editor, reveal, restore,
/// focus, zoom, context menu, appearance), shows the empty, loading, access and placeholder
/// states over the layout, feeds the metadata scheduler with the visible rows, hosts the tab's
/// Quick Look panel control (MAC-G003, MAC-G004) and navigates on trackpad swipes (NAV-101).
///
/// Layouts are chosen per view layout family (``BrowserLayoutFamily``); switching swaps only the
/// view and keeps selection, focus, sort, grouping and filters (VIEW-001). Families without a
/// registered layout use Details.
///
/// Create controllers through the app's ``BrowserViewCache`` (VIEWS-G283). The window
/// controller adds ``view`` to the content area and forwards Quick Look requests of its
/// ``PreviewControlling`` implementation to the active tab's controller.
@MainActor
public final class BrowserViewController: NSViewController, BrowserViewControlling, QuickLookPanelHost {
    /// The tab.
    public let tab: TabModel
    /// The shared UI services.
    public let environment: BrowserEnvironment
    /// The shared controllers of the tab's view.
    let context: BrowserContext
    /// The active layout.
    private(set) var activeLayout: (any BrowserLayout)?
    /// Spring-loading rules and Space during drags (VIEW-145, A11Y-G064).
    let springLoading = SpringLoadingController()
    /// The Quick Look panel control of the tab (MAC-G001 … MAC-G004).
    public let quickLook: QuickLookPanelController
    /// The overlay of empty, loading and placeholder states.
    let stateView = BrowserStateView()
    /// The state shown.
    public private(set) var contentState: BrowserContentStateSummary = .items

    private var trackers: [ObservationTracker] = []
    private var contentsToken: ObserverToken?
    private var notificationTokens: [any NSObjectProtocol] = []
    /// Follows the view-settings store (folder pictures, PANE-139).
    private var viewSettingsChangesTask: Task<Void, Never>?
    /// Reads the partial-copy markers of the shown folders (OPS-G012).
    private var partialCopyWork: Task<Void, Never>?
    private var metadataWork: Task<Void, Never>?
    private var loadingAnnouncementWork: Task<Void, Never>?
    private var accessRecheck: Task<Void, Never>?
    private var lastCutIDs: Set<ItemID> = []
    /// Another app's progress as last drawn per visible item (MAC-G051): a change redraws only
    /// the items whose progress changed.
    private var drawnForeignProgress: [ItemID: ItemProgressPresentation] = [:]
    private var isReleased = false
    /// A rename the Model started for an item the layout does not show yet (a just-created
    /// folder or template item, OPS-095): the editor opens as soon as its row is realized.
    private(set) var pendingRenameID: ItemID?
    private var pendingRenameWork: Task<Void, Never>?
    /// What the view found out about a denied folder: its access class (the raw value, when the
    /// Model's directory does not know it, NAV-G023) and whether it belongs to another user
    /// (DEV-162). `isComplete` is false while the answers are being read.
    private struct AccessExamination {
        var folder: URL
        var className: String?
        var isAnotherUsers: Bool?
        var isComplete: Bool
    }
    private var classifiedAccess: AccessExamination?
    private var classifyTask: Task<Void, Never>?
    /// A problem state waits for the examination of its folder before it is announced, so
    /// VoiceOver hears the final page once (A11Y-G018).
    private var problemAnnouncementPending = false
    /// The app model's events (a volume about to unmount closes Quick Look, MAC-G007).
    private var appToken: ObserverToken?
    /// The location the panel's items came from (navigating closes the panel, MAC-G007).
    private var quickLookLocationKey: String?
    private var quickLookRefresh: Task<Void, Never>?
    private var quickLookHandover = false

    /// The bars around the items of special locations (DEV-042, DEVICES-G1, SRCH-022 …).
    private(set) lazy var pageBars = PageBarsController(context: context)

    /// The layouts available per family: Details, the collection-view layouts of the icon
    /// sizes, List, Tiles and Content (VIEW-001 … VIEW-009), and the Home and Gallery pages
    /// (PANE-040, PANE-057).
    static var layoutFactories: [BrowserLayoutFamily: @MainActor () -> any BrowserLayout] = [
        .details: { DetailsViewController() },
        .icons: { IconGridViewController(family: .icons) },
        .list: { IconGridViewController(family: .list) },
        .tiles: { IconGridViewController(family: .tiles) },
        .content: { IconGridViewController(family: .content) },
        .home: { HomeViewController() },
        .gallery: { GalleryViewController() },
        .comparison: { ComparisonViewController() },
        .servers: { ServersPageController() },
    ]

    /// A controller for a tab (use ``BrowserViewCache/controller(for:environment:)``).
    public init(tab: TabModel, environment: BrowserEnvironment) {
        self.tab = tab
        self.environment = environment
        context = BrowserContext(tab: tab, environment: environment)
        quickLook = QuickLookPanelController(conditions: environment.previewConditions, panelProvider: environment.quickLookPanelProvider)
        super.init(nibName: nil, bundle: nil)
        context.host = self
        quickLook.host = self
        quickLook.feedback = Self.quickLookFeedback(app: tab.app, windowID: { [weak tab] in tab?.window?.id })
    }

    /// The Quick Look panel's announcements and failure reports through the app's
    /// announcement service and user feedback (A11Y-G020, A11Y-G121): "<name>, 2 of 3" when the
    /// panel moves to another item, and its failures in the window's status bar with the alert
    /// sound. The panel is the key window while it shows, so its announcements are global.
    static func quickLookFeedback(app: AppModel, windowID: @escaping () -> UUID?) -> PreviewFeedback {
        PreviewFeedback(
            announce: { [weak app] text, level in
                app?.announcements.announce(text, category: .navigation, key: "quickLook",
                                            priority: AnnouncementPriority(rawValue: level.rawValue) ?? .medium, scope: .global)
            },
            reportFailure: { [weak app] message in
                app?.feedback.report(message, category: .feedback, kind: .error, windowID: windowID(), beep: true, priority: .high)
            }
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        stopObserving()
    }

    // MARK: View

    public override func loadView() {
        let container = BrowserContainerView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        container.setAccessibilityElement(false)
        view = container
        stateView.frame = container.bounds
        stateView.isHidden = true
        stateView.onAction = { [weak self] action in self?.perform(action) }
        // Buttons of commands that cannot run now stay visible, dimmed (A11Y-G121).
        stateView.isActionEnabled = { [weak self] action in
            guard case .command(let command) = action else { return true }
            return self?.context.isPaneCommandEnabled(command) ?? false
        }
        container.addSubview(stateView)
        container.stateView = stateView
        pageBars.onChange = { [weak self] in self?.pageBarsDidChange() }
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        installLayout(family: Self.family(for: tab))
        startObserving()
        tab.browserView = self
        restoreInitialState()
    }

    /// The item surface of the active layout.
    var activeSurface: (any ItemSurface)? { activeLayout?.surface }

    /// The active layout family.
    public var layoutFamily: BrowserLayoutFamily? { activeLayout?.family }

    /// The family used for a view layout (registered families, else Details).
    static func family(for layout: ViewLayout) -> BrowserLayoutFamily {
        let family = BrowserLayoutFamily(layout)
        return layoutFactories[family] == nil ? .details : family
    }

    /// The family a tab shows: the Home and Gallery pages for their locations (they have no
    /// view layouts, PANE-054), else the family of the tab's layout.
    static func family(for tab: TabModel) -> BrowserLayoutFamily {
        switch tab.location {
        case .home where layoutFactories[.home] != nil: .home
        case .gallery where layoutFactories[.gallery] != nil: .gallery
        case .comparison: .comparison
        case .servers: .servers
        default: family(for: tab.viewSettings.layout)
        }
    }

    private func installLayout(family: BrowserLayoutFamily) {
        guard activeLayout?.family != family, let factory = Self.layoutFactories[family] else { return }
        let hadFocus = activeLayout.map { view.window?.firstResponder === $0.initialFirstResponder } ?? false
        let anchor = activeLayout?.scrollAnchor
        if let old = activeLayout {
            old.detach()
            old.viewController.view.removeFromSuperview()
            old.viewController.removeFromParent()
        }
        let newLayout = factory()
        addChild(newLayout.viewController)
        let layoutView = newLayout.viewController.view
        layoutView.frame = view.bounds
        layoutView.autoresizingMask = []
        view.addSubview(layoutView, positioned: .below, relativeTo: stateView)
        if let container = view as? BrowserContainerView {
            container.layoutKeyViews = { [weak newLayout] in newLayout?.keyViews ?? [] }
            container.layoutView = layoutView
        }
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        activeLayout = newLayout
        newLayout.attach(to: context)
        configureScrollView(newLayout.scrollView)
        stateView.topInset = newLayout.contentInsetsForOverlays.top
        // Switching keeps the selection; the first selected item (else the anchor) is shown (VIEW-001).
        if let first = tab.selection.selectedItems.first {
            newLayout.reveal([first.id], position: .minimal)
        } else if let anchor {
            newLayout.restoreScroll(anchor)
        }
        if hadFocus { view.window?.makeFirstResponder(newLayout.initialFirstResponder) }
        updateContentState()
        scheduleMetadataUpdate()
    }

    /// The active layout's overlay insets changed (the Details header grew with the text size,
    /// A11Y-G081): the empty-state and placeholder overlays start below it again.
    func contentInsetsDidChange() {
        guard let activeLayout else { return }
        let top = activeLayout.contentInsetsForOverlays.top
        guard stateView.topInset != top else { return }
        stateView.topInset = top
        view.needsLayout = true
    }

    private func configureScrollView(_ scrollView: NSScrollView) {
        guard let browserScroll = scrollView as? BrowserScrollView else { return }
        let tab = self.tab
        browserScroll.historyState = { (tab.canGoBack, tab.canGoForward) }
        browserScroll.swipeTrackingEnabled = environment.swipeTrackingEnabled
        let accessibility = environment.accessibility
        browserScroll.reducesMotion = { accessibility.reducesMotion }
        browserScroll.onSwipeNavigation = { [weak self] step in self?.swipeNavigate(step) }
        browserScroll.contentView.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: browserScroll.contentView, queue: .main,
                                                     using: Self.deliver { [weak self] in self?.scrollPositionDidChange() }))
        notificationTokens.append(center.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: browserScroll, queue: .main,
                                                     using: Self.deliver { [weak self] in self?.setLiveScrolling(true) }))
        notificationTokens.append(center.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: browserScroll, queue: .main,
                                                     using: Self.deliver { [weak self] in self?.setLiveScrolling(false) }))
    }

    /// Builds notification blocks in a nonisolated context (they run on the main queue).
    private nonisolated static func deliver(_ action: @escaping @MainActor @Sendable () -> Void) -> @Sendable (Notification) -> Void {
        { _ in MainActor.assumeIsolated { action() } }
    }

    // MARK: Observation

    private func startObserving() {
        contentsToken = tab.contents.addObserver { [weak self] change in self?.contentsDidChange(change) }
        appToken = tab.app.addObserver { [weak self] event in
            // Sent before the Model releases the volume: the panel lets go of its files first.
            guard case .volume(.willUnmount(let record)) = event else { return }
            self?.quickLook.volumeWillUnmount(record.mountPoint)
        }
        quickLookLocationKey = tab.location.identityKey
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            let key = self.tab.location.identityKey
            guard key != self.quickLookLocationKey else { return }
            self.quickLookLocationKey = key
            // The controlling tab went elsewhere: its panel closes (MAC-G007 rule 7).
            self.quickLook.controllingSurfaceDidNavigate()
        })
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            _ = self.tab.location
            _ = self.tab.app.volumes
            // A tag view reads its Spotlight coverage again (SEARCH-G015).
            self.refreshTagCoverage()
        })
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            // The window's other tab became active: the panel finds its new controller (MAC-G001).
            if self.tab.isActiveInWindow { self.quickLookControlMayHaveMoved() }
        })
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            _ = self.tab.selection.revision
            self.selectionDidChange()
        })
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            _ = self.tab.location
            _ = self.tab.resolvedView
            _ = self.tab.contents.collapsedGroups
            _ = self.tab.contents.settings
            _ = self.tab.capabilities
            _ = self.tab.app.settings
            _ = self.environment.textScale.factor
            _ = self.environment.accessibility.snapshot
            self.viewSettingsDidChange()
        })
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            _ = self.tab.placeholder
            _ = self.tab.contents.loadingState
            _ = self.tab.contents.isStreaming
            _ = self.tab.contents.isArranging
            _ = self.tab.isNavigating
            _ = self.tab.search.isRunning
            _ = self.tab.directory?.accessClass
            _ = self.tab.directory?.progress
            _ = self.tab.app.trash.needsFullDiskAccess
            _ = self.tab.tagNoLongerUsedMessage
            _ = self.tab.deviceEmptyStateMessage
            _ = self.tab.unresponsiveServerVolume
            self.context.storagePage.observeState()
            // The state follows the text size and the contrast settings live (A11Y-G081).
            _ = self.environment.textScale.factor
            _ = self.environment.accessibility.snapshot
            self.updateContentState()
        })
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            self.observePageBarInputs()
            self.pageBars.update()
        })
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            _ = self.environment.textScale.factor
            _ = self.environment.accessibility.snapshot
            self.updateStorageChart()
        })
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            // Thumbnails load only while the tab is in the foreground: a warm tab (the active
            // tab of a minimized or occluded window, a cached background tab) requests none and
            // stops the ones in flight; they continue when it is shown again (TABS-G12).
            self.context.thumbnailGate.setOpen(self.tab.activityTier == .foreground)
            // One thumbnail at a time under thermal or critical memory pressure (TABS-G15).
            self.context.thumbnailGate.setLimit(self.tab.app.resources.thumbnailConcurrency)
        })
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            let clipboard = self.tab.app.clipboard
            let cut = clipboard.hasPendingCut ? clipboard.cutItemIDs : []
            let changed = cut.symmetricDifference(self.lastCutIDs)
            self.lastCutIDs = cut
            if !changed.isEmpty { self.activeLayout?.invalidateAppearance(of: changed) }
        })
        trackers.append(ObservationTracker.track { [weak self] in
            guard let self else { return }
            // Other apps' downloads and copies into the shown folders (MAC-G051).
            _ = self.tab.app.foreignProgress.snapshots
            self.foreignProgressDidChange()
        })
        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main,
                                                     using: Self.deliver { [weak self] in self?.windowDidBecomeKey() }))
        observeFolderPictures()
    }

    /// Folder pictures chosen or removed in Properties ▸ Customize show at once on the folders'
    /// icons and Home tiles (PANE-139): a changed view-settings entry reloads the icons of the
    /// shown folders it names, a reset of every folder those of every shown folder.
    private func observeFolderPictures() {
        let changes = tab.app.viewSettingsService.changes()
        viewSettingsChangesTask = Task { [weak self] in
            for await change in changes {
                guard let self, !Task.isCancelled else { return }
                switch change {
                case .entry(let context):
                    if let path = context.key?.path { self.folderViewSettingsChanged(atPath: path) }
                case .all:
                    self.folderViewSettingsChanged(atPath: nil)
                case .template:
                    break
                }
            }
        }
    }

    /// The view settings of the folder at `path` changed (`nil`: of every folder).
    private func folderViewSettingsChanged(atPath path: String?) {
        guard let layout = activeLayout else { return }
        guard let path else {
            layout.reloadIcons { item in item.isFolderLike }
            return
        }
        let changed = Location.canonicalPath(path)
        layout.reloadIcons { item in item.isFolderLike && Location.canonicalPath(item.url.browserPath) == changed }
    }

    private func stopObserving() {
        trackers.forEach { $0.invalidate() }
        trackers.removeAll()
        viewSettingsChangesTask?.cancel()
        viewSettingsChangesTask = nil
        partialCopyWork?.cancel()
        partialCopyWork = nil
        contentsToken?.cancel()
        contentsToken = nil
        appToken?.cancel()
        appToken = nil
        quickLookRefresh?.cancel()
        tagCoverageWork?.cancel()
        for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
        notificationTokens.removeAll()
        metadataWork?.cancel()
        pendingRenameWork?.cancel()
        loadingAnnouncementWork?.cancel()
        accessRecheck?.cancel()
        classifyTask?.cancel()
    }

    private func contentsDidChange(_ change: ContentsChange) {
        activeLayout?.contentsDidChange(change)
        showPendingRenameEditor()
        updateContentState()
        scheduleMetadataUpdate()
        if quickLook.isPanelVisible, change.cause == .itemsChanged { quickLookContentsDidChange(change) }
    }

    private func selectionDidChange() {
        activeSurface?.selectionDidChange()
        if quickLook.isPanelVisible { refreshQuickLookSnapshot() }
        if let surface = activeSurface, surface.showsKeyboardFocus, let focused = tab.selection.focusedID, let layout = activeLayout,
           let frame = surface.frame(of: .item(focused)), let window = view.window {
            let screen = window.convertToScreen(surface.itemView.convert(frame, to: nil))
            context.infoTips.focusRested(on: focused, frame: screen, nameIsTruncated: layout.isNameTruncated(focused))
        }
    }

    private func viewSettingsDidChange() {
        guard !isReleased else { return }
        if Self.family(for: tab) != activeLayout?.family {
            installLayout(family: Self.family(for: tab))
        } else {
            activeLayout?.viewSettingsDidChange()
        }
        tab.selection.typeAheadDelay = context.typeSelect.timeout
        environment.dropDescription.isEnabled = tab.app.settings[AppSettings.Keys.filesDragShowDropDescription]
    }

    // MARK: Page bars

    /// Reads everything the bars depend on (the observation tracker re-runs on changes).
    private func observePageBarInputs() {
        _ = tab.location
        _ = tab.search.run?.summary
        _ = tab.search.isRunning
        _ = tab.contents.counts
        let app = tab.app
        _ = app.settings
        _ = app.volumes
        switch tab.location {
        case .network, .networkHost:
            _ = app.network.access
            _ = app.network.hosts
        case .trash:
            _ = app.trash.disconnectedVolumes
            _ = app.trash.unreadableVolumeNames
            _ = app.trash.needsFullDiskAccess
        case .device:
            _ = app.devices.devices
        case .folder:
            _ = tab.isShowingAdministratorListing
        case .storage:
            context.storagePage.observeBars()
        default:
            break
        }
        _ = environment.textScale.factor
        _ = environment.accessibility.snapshot
    }

    /// Shows the chart of a disk space analysis beside its list, and nothing for other pages (DEV-206).
    private func updateStorageChart() {
        guard let container = view as? BrowserContainerView else { return }
        let chart = context.storagePage.updateChart()
        guard container.accessoryView !== chart else { return }
        container.accessoryView = chart
        container.layoutSubtreeIfNeeded()
    }

    /// The bars changed: the container shows them around the layout.
    private func pageBarsDidChange() {
        guard let container = view as? BrowserContainerView else { return }
        let top = pageBars.topViews
        let bottom = pageBars.bottomViews
        for bar in top + bottom where bar.superview !== container { container.addSubview(bar, positioned: .above, relativeTo: nil) }
        container.topBars = top
        container.bottomBars = bottom
        container.needsLayout = true
        container.layoutSubtreeIfNeeded()
    }

    // MARK: Accessibility (A11Y-G009 rotor hooks)

    /// The headings of the content area for the window's VoiceOver rotor (A11Y-G009): Home
    /// section titles, Gallery months, group headers, in reading order. The App returns them
    /// from the chrome's `rotorProvider.setHeadings(for: .content)` source.
    public var accessibilityHeadings: [BrowserAccessibilityHeading] { activeLayout?.accessibilityHeadings ?? [] }

    /// The accessibility element of an item, scrolled into view (the rotor's Selected Items
    /// and Cut Items; the App's `rotorProvider.itemElement`).
    public func accessibilityElement(for id: ItemID) -> (any NSAccessibilityElementProtocol)? {
        activeLayout?.reveal([id], position: .minimal)
        return activeLayout?.accessibilityElement(for: id)
    }

    private func windowDidBecomeKey() {
        guard view.window?.isKeyWindow == true, case .access = contentState.state else { return }
        recheckAccess()
    }

    // MARK: Content states

    private func updateContentState() {
        guard !isReleased else { return }
        let examination = classifiedAccess.flatMap { $0.folder == tab.folderURL ? $0 : nil }
        let state = BrowserContentState.resolve(for: tab, accessClassName: examination?.className,
                                                deniedFolderIsAnotherUsers: examination?.isAnotherUsers == true, tagCoverage: context.tagCoverage)
        let previous = contentState.state
        if case .access = state, examination == nil { classifyAccess() }
        let isExamining = classifiedAccess.map { $0.folder == tab.folderURL && !$0.isComplete } ?? false
        contentState = BrowserContentStateSummary(state: state)
        let palette = Theme.Palette(increasesTextContrast: environment.accessibility.increasesTextContrast,
                                    increasesContrast: environment.accessibility.increasesContrast)
        stateView.show(state, typography: environment.typography, palette: palette)
        let content = state.content
        let isBusy: Bool = switch state {
        case .loading, .searching: true
        default: false
        }
        activeLayout?.setEmptyStateAccessibility(label: state == .items ? nil : [content.title, content.message].compactMap { $0 }.joined(separator: ". "),
                                                 value: state.accessibilityValue, isBusy: isBusy)
        guard state != previous || problemAnnouncementPending && !isExamining else { return }
        if state != previous {
            // The state's buttons join the Tab order while it shows.
            (view as? BrowserContainerView)?.rebuildKeyViewChain()
            scheduleLoadingAnnouncement(for: state)
            if case .access = state { startAccessRecheck() } else { accessRecheck?.cancel() }
        }
        problemAnnouncementPending = false
        guard state.isProblem else { return }
        if isExamining {
            // A denied folder whose class or owner is still being read (DEV-162, NAV-G023): the
            // page may change once more, so it is announced when the answers are in.
            problemAnnouncementPending = true
            return
        }
        context.announce([content.title, content.message].compactMap { $0 }.joined(separator: " "), priority: .high)
        if let window = view.window, let layout = activeLayout, window.firstResponder === layout.initialFirstResponder, let button = stateView.firstButton {
            window.makeFirstResponder(button)
        }
    }

    /// "Loading Downloads" once after 1 s of loading (A11Y-G018).
    private func scheduleLoadingAnnouncement(for state: BrowserContentState) {
        loadingAnnouncementWork?.cancel()
        guard case .loading = state else { return }
        let name = tab.titleInfo.baseTitle
        loadingAnnouncementWork = Task { [weak self] in
            try? await Task.sleep(for: .seconds(InteractionTiming.loadingAnnouncementDelay))
            guard !Task.isCancelled, let self, case .loading = self.contentState.state else { return }
            self.context.announce(loc("state.loading.announcement \(name)"), priority: .low, key: "loading.\(self.tab.id.uuidString)")
        }
    }

    /// Re-checks the access of a restricted folder every 5 s (NAV-G023); a change reloads it.
    private func startAccessRecheck() {
        accessRecheck?.cancel()
        accessRecheck = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(InteractionTiming.accessRecheckInterval))
                guard !Task.isCancelled, let self else { return }
                self.recheckAccess()
            }
        }
    }

    /// Examines a denied folder: its class (write-only, traverse-only, no access) through the
    /// Model's access service when the directory does not know it, so the placeholder can say
    /// what the user can still do (NAV-G023), and whether it belongs to another user, whose
    /// folder gets the DEV-162 page.
    private func classifyAccess() {
        guard let folder = tab.folderURL else { return }
        let needsClass = tab.directory?.accessClass == nil
        let ownership = environment.folderOwnership
        classifyTask?.cancel()
        guard needsClass || ownership != nil else {
            classifiedAccess = AccessExamination(folder: folder, className: nil, isAnotherUsers: nil, isComplete: true)
            return
        }
        classifiedAccess = AccessExamination(folder: folder, className: nil, isAnotherUsers: nil, isComplete: false)
        let service = tab.app.services.folderAccess
        classifyTask = Task { [weak self] in
            let access = needsClass ? await service.accessClass(of: folder) : nil
            let isAnotherUsers = await ownership?.isOwnedByAnotherUser(folder)
            guard !Task.isCancelled, let self, self.classifiedAccess?.folder == folder else { return }
            self.classifiedAccess = AccessExamination(folder: folder, className: access?.rawValue, isAnotherUsers: isAnotherUsers, isComplete: true)
            self.updateContentState()
        }
    }

    /// Re-checks a restricted folder's access; a change reloads it (NAV-G023).
    func recheckAccess() {
        guard let folder = tab.folderURL else { return }
        let known = tab.directory?.accessClass?.rawValue ?? classifiedAccess.flatMap { $0.folder == folder ? $0.className : nil }
        let service = tab.app.services.folderAccess
        let tab = self.tab
        Task { [weak self] in
            let current = await service.accessClass(of: folder)?.rawValue
            guard current != known else { return }
            self?.classifiedAccess = nil
            // TabModel.refresh() re-lists but keeps an access placeholder; loading the same entry
            // again clears it once the new listing succeeds (see the report's Model request).
            tab.refresh()
            _ = await tab.replaceLocation(with: tab.location, viewState: tab.captureViewState(), origin: .programmatic)
        }
    }

    /// Performs an empty-state button.
    func perform(_ action: ContentStateAction) {
        let tab = self.tab
        switch action {
        case .clearFilters:
            tab.clearFilters()
        case .searchThisMac:
            Task { await tab.search.changeScope(.thisMac, remember: .thisMac) }
        case .searchFileContents:
            Task { await tab.search.changeOptions { $0.includesFileContents = true } }
        case .includeSystemFiles:
            Task { await tab.search.changeOptions { $0.includesSystemFiles = true } }
        case .searchWeb:
            guard case .search(let request) = tab.location, let url = Self.webSearchURL(template: tab.app.settings[AppSettings.Keys.searchWebSearchURL], query: request.query) else { return }
            let applications = tab.app.services.applications
            Task { _ = await applications.openWithDefaultHandler(url) }
        case .properties:
            guard let folder = tab.folderURL else { return }
            tab.app.dialogs?.showProperties(PropertiesRequest(items: [folder], tab: .security))
        case .goBack:
            Task { await tab.goBack() }
        case .openPrivacySettings:
            Task { await tab.openPrivacySettings() }
        case .tryAgain:
            tab.refresh()
        case .connect:
            Task { await tab.connect() }
        case .searchAgain:
            tab.search.rerun()
        case .command(let command):
            context.sendPaneCommand(command)
        case .startStorageWork:
            if let view = tab.storageView { tab.app.storage.restart(view) }
        case .openFullDiskAccessSettings:
            let privacy = tab.app.services.privacy
            Task { _ = await privacy.openPrivacySettings(for: .fullDiskAccess) }
        case .emptyTrashWithFinder:
            // Without Full Disk Access Empty Trash asks Finder (DEV-106).
            context.sendPaneCommand(.trashEmpty)
        case .showAllTags:
            Task { await tab.showAllTags() }
        case .searchTagInThisMac(let tag):
            Task { await tab.search.search(Self.tagQuery(tag), scope: .thisMac, rememberScope: .thisMac, commit: true) }
        case .openSpotlightSettings:
            guard let url = URL(string: PageBarsController.spotlightSettingsURL) else { return }
            let applications = tab.app.services.applications
            Task { _ = await applications.openWithDefaultHandler(url) }
        case .scanHomeForTag:
            tab.scanHomeFolderForTag()
            refreshTagCoverage()
        case .disconnect(let mountPoint):
            // Ejects the volume of the server that stopped responding (DEV-052).
            context.sendPaneCommand(.driveEject, clickedLocation: .folder(mountPoint), items: [])
        }
    }

    // MARK: Drop tray (DEV-140)

    /// The drop tray while it is shown.
    private(set) var dropTray: DropTrayView?

    /// A drag moved over the content: within 40 pt of the command bar (the top of the content
    /// area) the drop tray appears while `files.drag.dropTray` is on; further down it goes.
    func dropTrayDragMoved(_ info: any NSDraggingInfo) {
        guard tab.app.settings[AppSettings.Keys.filesDragDropTray], !DropTargetController.fileURLs(of: info.draggingPasteboard).isEmpty else {
            hideDropTray()
            return
        }
        let point = view.convert(info.draggingLocation, from: nil)
        if point.y >= 0, point.y <= DropTrayView.zoneHeight {
            showDropTray()
        } else if let dropTray, !dropTray.frame.contains(point) {
            hideDropTray()
        }
    }

    /// The drag left an item view: the tray stays while the pointer is over it or in the zone.
    func dropTrayDragLeft(_ info: (any NSDraggingInfo)?) {
        guard let dropTray else { return }
        guard let info else {
            hideDropTray()
            return
        }
        let point = view.convert(info.draggingLocation, from: nil)
        if dropTray.frame.contains(point) || (point.y >= 0 && point.y <= DropTrayView.zoneHeight && view.bounds.contains(point)) { return }
        hideDropTray()
    }

    /// The drag ended (dropped elsewhere or cancelled): the tray goes.
    func dropTrayDragEnded() {
        hideDropTray()
    }

    private func showDropTray() {
        guard dropTray == nil else { return }
        let palette = Theme.Palette(increasesTextContrast: environment.accessibility.increasesTextContrast,
                                    increasesContrast: environment.accessibility.increasesContrast)
        let tray = DropTrayView(typography: environment.typography, palette: palette)
        let size = DropTrayView.preferredSize
        tray.frame = NSRect(x: ((view.bounds.width - size.width) / 2).rounded(), y: 4, width: size.width, height: size.height)
        tray.autoresizingMask = [.minXMargin, .maxXMargin]
        let environment = self.environment
        tray.onShare = { [weak self] target, urls in
            self?.hideDropTray()
            return environment.shareFromDropTray(target, urls)
        }
        tray.onDragExited = { [weak self] info in self?.dropTrayDragLeft(info) }
        view.addSubview(tray, positioned: .above, relativeTo: nil)
        dropTray = tray
        NSAccessibility.post(element: view, notification: .layoutChanged)
    }

    private func hideDropTray() {
        guard let dropTray else { return }
        dropTray.removeFromSuperview()
        self.dropTray = nil
    }

    // MARK: Tag view coverage (SEARCH-G015)

    private var tagCoverageWork: Task<Void, Never>?

    /// Reads the Spotlight coverage of a tag view (which drives are not indexed, whether the
    /// startup volume is) for its banner and full-view message; nothing for other locations.
    func refreshTagCoverage() {
        tagCoverageWork?.cancel()
        guard case .tag = tab.location else {
            if context.tagCoverage != nil {
                context.tagCoverage = nil
                pageBars.update()
                updateContentState()
            }
            return
        }
        let tab = self.tab
        tagCoverageWork = Task { [weak self] in
            let coverage = await tab.tagViewCoverage()
            guard !Task.isCancelled, let self else { return }
            self.context.tagCoverage = coverage
            self.pageBars.update()
            self.updateContentState()
        }
    }

    /// The query of a tag search ("tags:Red", quoted when the name has spaces).
    static func tagQuery(_ tag: TagRef) -> String {
        let name = tag.name.contains(" ") ? "\"" + tag.name + "\"" : tag.name
        return "tags:" + name
    }

    /// The web search URL of a query (`search.webSearchURL`, `%@` = the percent-encoded terms).
    static func webSearchURL(template: String, query: String) -> URL? {
        let terms = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?"))) ?? query
        return URL(string: template.replacingOccurrences(of: "%@", with: terms))
    }

    // MARK: Scrolling and metadata

    private func scrollPositionDidChange() {
        context.infoTips.hide()
        scheduleMetadataUpdate()
    }

    private func setLiveScrolling(_ scrolling: Bool) {
        tab.metadata.setLiveScrolling(scrolling)
        activeLayout?.setLiveScrolling(scrolling)
        context.selection.cancelHoverSelection()
    }

    /// Hands the visible rows and the prefetch window to the metadata scheduler (VIEWS-G272).
    private func scheduleMetadataUpdate() {
        metadataWork?.cancel()
        metadataWork = Task { [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self, let layout = self.activeLayout else { return }
            let visible = layout.visibleItemIDs
            self.tab.metadata.update(visible: visible, prefetch: layout.prefetchItemIDs)
            self.refreshPartialCopies(visible: visible)
        }
    }

    // MARK: Partial copies (OPS-G012)

    /// Reads the partial-copy state of the shown folders (the Model reads the markers off the
    /// main actor and caches them for a few seconds) and redraws the folders whose "Partial
    /// copy" badge appeared, changed or went away.
    private func refreshPartialCopies(visible ids: [ItemID]) {
        let folders = ids.compactMap { context.item(withID: $0) }.filter(BrowserContext.mayBePartialCopy)
        guard !folders.isEmpty else { return }
        partialCopyWork?.cancel()
        partialCopyWork = Task { [weak self] in await self?.readPartialCopies(of: folders) }
    }

    /// Re-reads the partial-copy state of items whose appearance was invalidated from outside
    /// (a Resume Copy that ended drops the Model's cache first, OPS-G012). It runs as its own
    /// task, so a running refresh of the visible rows is not cancelled.
    private func rereadPartialCopies(of ids: Set<ItemID>) {
        let folders = ids.compactMap { context.item(withID: $0) }.filter(BrowserContext.mayBePartialCopy)
        guard !folders.isEmpty else { return }
        Task { [weak self] in await self?.readPartialCopies(of: folders) }
    }

    /// Asks the Model for the folders' partial-copy state and redraws those whose label changed.
    private func readPartialCopies(of folders: [FileItem]) async {
        let facts = tab.app.itemFacts
        // The Model answers up to 32 items per call (menus of large selections stay fast).
        for start in stride(from: 0, to: folders.count, by: 32) {
            await facts.prepare(Array(folders[start..<min(start + 32, folders.count)]))
            if Task.isCancelled { return }
        }
        var labels = context.partialCopyLabels
        if labels.count > Self.partialCopyLabelLimit { labels = [:] }
        var changed = Set<ItemID>()
        for folder in folders {
            let label = facts.partialCopyBadge(of: folder)
            if labels[folder.id] != label {
                labels[folder.id] = label
                changed.insert(folder.id)
            }
        }
        context.partialCopyLabels = labels
        if !changed.isEmpty { activeLayout?.invalidateAppearance(of: changed) }
    }

    /// The most remembered partial-copy answers before they start over.
    static let partialCopyLabelLimit = 2_048

    // MARK: Swipe navigation (NAV-101)

    private func swipeNavigate(_ step: SwipeNavigationDecision.HistoryStep) {
        let tab = self.tab
        switch step {
        case .back: Task { await tab.goBack() }
        case .forward: Task { await tab.goForward() }
        }
    }

    // MARK: Releasing (VIEWS-G283)

    /// Releases the view hierarchy: the scroll anchor stays in the tab for the rebuild.
    func releaseViews() {
        guard !isReleased else { return }
        if let anchor = activeLayout?.scrollAnchor { tab.scrollAnchor = anchor }
        isReleased = true
        stopObserving()
        context.rename.end()
        context.infoTips.hide()
        quickLook.surfaceWillClose()
        activeLayout?.detach()
        if tab.browserView === self { tab.browserView = nil }
        view.removeFromSuperview()
        removeFromParent()
    }

    /// Restores selection and scroll position after the view was (re)built.
    private func restoreInitialState() {
        guard let layout = activeLayout else { return }
        layout.surface.selectionDidChange()
        if let anchor = tab.scrollAnchor {
            layout.restoreScroll(anchor)
        } else if let first = tab.selection.selectedItems.first {
            layout.reveal([first.id], position: .minimal)
        }
    }

    // MARK: BrowserViewControlling

    /// The text typed into the open inline rename editor (TAB-004: closing the tab commits it),
    /// `nil` while none is open.
    public var pendingRenameText: String? {
        guard let field = context.rename.field else { return nil }
        return field.currentEditor()?.string ?? field.stringValue
    }

    public func beginRename(of item: ItemID) {
        guard let layout = activeLayout else { return }
        pendingRenameID = nil
        if tab.contents.inFlightProgress(of: item) != nil {
            // A row MacExplorer's transfer is still writing has no file under its name yet: it
            // cannot be renamed until the copy is published (OPS-G005).
            let name = tab.contents.item(withID: item).map { context.nameFormatter.displayName(for: $0) } ?? ""
            tab.rename.cancel()
            tab.app.feedback.report(loc("rename.inFlight \(name)"), category: .feedback, kind: .error, windowID: tab.window?.id, beep: true, priority: .high)
            return
        }
        if !context.rename.begin(itemID: item, host: layout.renameHost(for: item)), tab.rename.session?.itemID == item {
            // The item is not shown yet (its creation has not reached the contents): the editor
            // opens with its row (OPS-095, OPS-096, OPS-100).
            pendingRenameID = item
            schedulePendingRenameRetries()
        }
    }

    /// Retries a pending rename a few times while the layout realizes the new row (collection
    /// views insert items after their batch update; the contents may arrive before the view
    /// shows them).
    private func schedulePendingRenameRetries() {
        pendingRenameWork?.cancel()
        pendingRenameWork = Task { [weak self] in
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self, self.pendingRenameID != nil else { return }
                self.showPendingRenameEditor()
            }
            self?.pendingRenameID = nil
        }
    }

    /// Opens the editor of a pending rename once the layout shows the item.
    private func showPendingRenameEditor() {
        guard let id = pendingRenameID, let layout = activeLayout else { return }
        guard tab.rename.session?.itemID == id else {
            pendingRenameID = nil
            return
        }
        guard let host = layout.renameHost(for: id), context.rename.begin(itemID: id, host: host) else { return }
        pendingRenameID = nil
        pendingRenameWork?.cancel()
    }

    public func endRename() {
        pendingRenameID = nil
        pendingRenameWork?.cancel()
        context.rename.end()
        activeLayout?.renameDidEnd()
    }

    public func reveal(_ items: [ItemID], selects: Bool, position: ScrollPosition) {
        if selects, !items.isEmpty { tab.selection.setSelection(items, focus: items.first, cause: .operationResult) }
        activeLayout?.reveal(items, position: position)
    }

    public func focusItemList() {
        guard let layout = activeLayout else { return }
        view.window?.makeFirstResponder(layout.initialFirstResponder)
        layout.surface.showsKeyboardFocus = true
    }

    public func sizeColumnsToFit() {
        activeLayout?.sizeColumnsToFit()
    }

    public var visibleItemIDs: [ItemID] { activeLayout?.visibleItemIDs ?? [] }

    public var scrollAnchor: NavigationHistory.ScrollAnchor? { activeLayout?.scrollAnchor }

    public func restore(_ state: NavigationHistory.ViewState) {
        guard let layout = activeLayout else { return }
        layout.surface.selectionDidChange()
        if let anchor = state.scrollAnchor, tab.contents.snapshot.contains(anchor.itemID) {
            layout.restoreScroll(anchor)
        } else if let first = state.selection.first {
            layout.reveal([first], position: .minimal)
        }
    }

    public func zoom(_ direction: ZoomDirection) {
        zoom(direction, anchor: .focusedItem)
    }

    /// One zoom step (VIEW-011) that keeps `anchor` in place: ⌘+ / ⌘− and ⌘0 keep the focused
    /// item, ⌘-scroll and pinch the item under the pointer. Beyond 16 pt the layouts continue
    /// with List, Details, Tiles and Content; ⌘0 sets the checked icon layout's preset size.
    func zoom(_ direction: ZoomDirection, anchor: ZoomAnchor) {
        if activeLayout?.zoomPage(direction, anchor: anchor) == true { return }
        let settings = tab.viewSettings
        switch direction {
        case .zoomIn, .zoomOut:
            guard let result = ViewSettings.zoom(from: settings.layout, iconSize: settings.iconSize, zoomIn: direction == .zoomIn) else { return }
            activeLayout?.prepareForZoom(anchor: anchor)
            tab.updateView { settings in
                settings.layout = result.layout
                settings.iconSize = result.iconSize
            }
        case .actualSize:
            guard let size = ViewSettings.actualSize(for: settings.layout, iconSize: settings.iconSize), size != settings.iconSize else { return }
            activeLayout?.prepareForZoom(anchor: anchor)
            tab.updateView { settings in
                settings.iconSize = size
                settings.layout = ViewSettings.iconLayout(forIconSize: size)
            }
        }
    }

    /// Whether a zoom step is possible (the View menu disables Zoom In at 256 pt, Zoom Out in
    /// Content and Actual Size outside the icon layouts, VIEW-011, D-65).
    public func canZoom(_ direction: ZoomDirection) -> Bool {
        if let page = activeLayout?.canZoomPage(direction) { return page }
        let settings = tab.viewSettings
        switch direction {
        case .zoomIn, .zoomOut: return ViewSettings.zoom(from: settings.layout, iconSize: settings.iconSize, zoomIn: direction == .zoomIn) != nil
        case .actualSize: return ViewSettings.actualSize(for: settings.layout, iconSize: settings.iconSize).map { $0 != settings.iconSize } ?? false
        }
    }

    /// The status-bar size slider (`view.statusBar.iconSizeSlider`, VIEW-011): sets the icon
    /// size (clamped to 16–256 pt, drawn at the actual size, D-65), checks the icon layout of its
    /// band and keeps the focused item in place. Outside the icon layouts the slider switches to
    /// the icon layout of the size.
    public func setIconSize(_ size: Double) {
        if activeLayout?.setPageSize(size) == true { return }
        let clamped = min(max(size.isFinite ? size : 48, ViewSettings.iconSizeRange.lowerBound), ViewSettings.iconSizeRange.upperBound)
        let settings = tab.viewSettings
        let layout = ViewSettings.iconLayout(forIconSize: clamped)
        guard clamped != settings.iconSize || settings.layout != layout else { return }
        activeLayout?.prepareForZoom(anchor: .focusedItem)
        tab.updateView { settings in
            settings.iconSize = clamped
            settings.layout = layout
        }
    }

    /// The icon size of the slider (the folder's size; List, Details, Tiles and Content keep the
    /// size they return to).
    public var iconSize: Double { activeLayout?.pageSize ?? tab.viewSettings.iconSize }

    public func showContextMenuForFocusedItem() {
        context.menus.presentForFocusedItem(modifiers: NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask))
    }

    /// Redraws the visible items whose foreign progress started, moved or ended (MAC-G051).
    func foreignProgressDidChange() {
        let ids = Set(activeLayout?.visibleItemIDs ?? []).union(drawnForeignProgress.keys)
        var drawn: [ItemID: ItemProgressPresentation] = [:]
        var changed = Set<ItemID>()
        for id in ids {
            let progress = context.item(withID: id).flatMap { context.progress(of: $0) }.flatMap { $0.isForeign ? $0 : nil }
            if let progress { drawn[id] = progress }
            if progress != drawnForeignProgress[id] { changed.insert(id) }
        }
        drawnForeignProgress = drawn
        if !changed.isEmpty { activeLayout?.invalidateAppearance(of: changed) }
    }

    /// Redraws the items, and re-reads the badges that the views cache (the partial-copy label,
    /// OPS-G012), as the Model contract asks.
    public func invalidateAppearance(of items: Set<ItemID>) {
        activeLayout?.invalidateAppearance(of: items)
        rereadPartialCopies(of: items)
    }

    // MARK: View commands (the targets of the menu-bar versions of the view-local commands)

    /// Size Column to Fit (VIEW-026): `key`, else the sort column.
    public func sizeColumnToFit(_ key: PropertyKey? = nil) {
        guard let details = activeLayout as? DetailsViewController else { return }
        let column = key ?? tab.viewSettings.sort.first?.key ?? .name
        details.sizer.sizeColumnToFit(column)
    }

    /// Checks or unchecks a column (View ▸ Columns ▸, VIEW-021).
    public func toggleColumn(_ key: PropertyKey) {
        ColumnHeaderMenu.toggleColumn(key, in: tab)
    }

    /// Move Column Left/Right (VIEW-024, A11Y-G043).
    @discardableResult
    public func moveColumn(_ key: PropertyKey, by offset: Int) -> Bool {
        ColumnHeaderMenu.moveColumn(key, by: offset, in: tab, context: context)
    }

    /// Reset Columns to Default.
    public func resetColumnsToDefault() {
        ColumnHeaderMenu.resetColumns(in: tab)
    }

    /// Opens the filter drop-down of a column (VIEW-060, keyboard alternative).
    public func showFilter(for key: PropertyKey) {
        guard let details = activeLayout as? DetailsViewController, let index = details.outlineView.tableColumns.firstIndex(where: { $0.identifier.rawValue == key.rawValue }) else { return }
        details.headerFilterClicked(key, relativeTo: details.headerView.headerRect(ofColumn: index), in: details.headerView)
    }

    /// Collapse All Groups / Expand All Groups (⌃⌘← / ⌃⌘→, VIEW-052).
    public func setAllGroupsCollapsed(_ collapsed: Bool) {
        context.selection.setAllGroups(collapsed: collapsed)
    }

    /// Collapse Group / Expand Group of the focused header, else of the focused item's group.
    public func toggleFocusedGroup() {
        let snapshot = tab.contents.snapshot
        let groupID = activeSurface?.focusedGroupID ?? tab.selection.focusedID.flatMap { snapshot.row(of: $0) }.flatMap { snapshot.group(containingRow: $0)?.id }
        guard let groupID else { return }
        context.selection.toggleGroup(groupID, allGroups: false)
    }

    // MARK: Quick Look (MAC-G001 … MAC-G004)

    /// Toggles the panel with a snapshot (the window's ``PreviewControlling`` forwards here).
    @discardableResult
    public func toggleQuickLook(_ snapshot: QuickLookSnapshot) -> Bool {
        quickLook.toggle(snapshot: snapshot)
    }

    /// Opens the panel (full screen with ⌥Space).
    @discardableResult
    public func openQuickLook(_ snapshot: QuickLookSnapshot, fullScreen: Bool) -> Bool {
        quickLook.open(snapshot: snapshot, fullScreen: fullScreen)
    }

    /// Closes the panel.
    public func closeQuickLook() {
        quickLook.close()
    }

    /// Whether the panel is visible for this tab.
    public var isQuickLookVisible: Bool { quickLook.isPanelVisible }

    /// The selection changed while the panel is open.
    public func quickLookSelectionDidChange(_ snapshot: QuickLookSnapshot) {
        quickLook.selectionDidChange(snapshot)
    }

    public func quickLookPanel(_ controller: QuickLookPanelController, didShow item: QuickLookItem, at index: Int) {
        // Several items: the panel moved among them; the view moves only its focus (MAC-G003).
        guard tab.contents.snapshot.contains(item.itemID) else { return }
        tab.selection.moveFocus(to: item.itemID, selects: false)
        activeLayout?.reveal([item.itemID], position: .minimal)
    }

    public func quickLookPanel(_ controller: QuickLookPanelController, handle event: NSEvent) -> Bool {
        guard event.type == .keyDown, let itemView = activeSurface?.itemView else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            // ⌘⌫, ⌘O, ⌘↓, ⌘C, ⌘X go through the menu so validation applies.
            if environment.performMenuKeyEquivalent(event) { return true }
            if let chord = KeyChordTranslation.chord(for: event), context.keys.responderCommand(for: chord) != nil {
                itemView.keyDown(with: event)
                return true
            }
            return false
        }
        itemView.keyDown(with: event)
        return true
    }

    public func quickLookPanel(_ controller: QuickLookPanelController, sourceFrameOnScreenFor item: QuickLookItem) -> NSRect {
        sourceFrame(for: item.itemID)
    }

    /// The icon rectangle of an item in screen coordinates; `.zero` (fade) when it is not
    /// visible, inside a collapsed group, in a background tab or with Reduce Motion (MAC-G004).
    func sourceFrame(for id: ItemID) -> NSRect {
        guard !environment.accessibility.reducesMotion, tab.isActiveInWindow, let surface = activeSurface, let window = view.window,
              let icon = surface.iconFrame(of: id) else { return .zero }
        let visible = surface.itemView.visibleRect
        let clipped = icon.intersection(visible)
        guard !clipped.isEmpty, clipped.height >= icon.height * 0.5 else { return .zero }
        return window.convertToScreen(surface.itemView.convert(icon, to: nil))
    }

    /// The cached thumbnail or icon the zoom starts from, with the rectangle its content covers:
    /// the alpha bounding box of an icon, the drawn image of a thumbnail (MAC-G004).
    public func quickLookPanel(_ controller: QuickLookPanelController, transitionImageFor item: QuickLookItem, contentRect: inout NSRect) -> NSImage? {
        guard let image = activeLayout?.iconImage(of: item.itemID) else { return nil }
        contentRect = QuickLookTransition.contentRect(of: image)
        return image
    }

    // MARK: Quick Look wiring (MAC-G001, MAC-G007)

    /// The surface took control of the panel (`beginPreviewPanelControl`): the panel shows this
    /// tab's selection, or closes when the selection is empty in the selection model.
    func takeQuickLookControl(of panel: QLPreviewPanel) {
        quickLook.takeControl(of: panel)
        quickLookControlDidBegin()
    }

    /// After this tab's controller took the panel over (also from tests with a fake panel).
    func quickLookControlDidBegin() {
        guard quickLookHandover || quickLook.dataSource.snapshot == nil else { return }
        quickLookHandover = false
        refreshQuickLookSnapshot()
    }

    /// The responder chain changed (an item view became first responder, the tab became
    /// active): an open panel asks the chain for its controller again on the next turn, so
    /// the focused surface takes it over (MAC-G001).
    func quickLookControlMayHaveMoved() {
        guard !isReleased, environment.visibleQuickLookPanel() != nil, !quickLook.hasControl else { return }
        quickLookHandover = true
        RunLoop.main.perform { [weak self] in
            MainActor.assumeIsolated { self?.environment.visibleQuickLookPanel()?.updateController() }
        }
    }

    /// Rebuilds the panel's items from the selection (the Model's snapshot); in the selection
    /// model an empty selection closes the panel, the folder and collection models stay open
    /// (MAC-G007 rule 1). Reloads are coalesced by the panel controller.
    func refreshQuickLookSnapshot() {
        let tab = self.tab
        quickLookRefresh?.cancel()
        quickLookRefresh = Task { [weak self] in
            let snapshot = await tab.app.quickLook.snapshot(for: tab)
            guard !Task.isCancelled, let self else { return }
            if snapshot == nil, let current = self.quickLook.dataSource.snapshot, current.model != .selection { return }
            self.quickLook.selectionDidChange(snapshot)
        }
    }

    /// Items changed while the panel shows some of them (MAC-G007 rule 6): a single rename
    /// keeps the panel on the item with its new name, deletions leave the snapshot (the panel
    /// closes when nothing remains), and a changed current file refreshes its preview.
    private func quickLookContentsDidChange(_ change: ContentsChange) {
        var removed = change.removedIDs
        if removed.count == 1, change.addedIDs.count == 1, let oldID = removed.first, let newID = change.addedIDs.first,
           quickLook.dataSource.snapshot?.index(of: oldID) != nil, let old = change.previous.item(withID: oldID),
           let new = change.current.item(withID: newID), old.url.deletingLastPathComponent() == new.url.deletingLastPathComponent(),
           old.kind == new.kind {
            quickLook.itemRenamed(oldID, to: QuickLookItem(itemID: new.id, url: new.url, title: context.nameFormatter.displayName(for: new)))
            removed.removeAll()
        }
        if !removed.isEmpty { quickLook.itemsDeleted(removed) }
        if let current = quickLook.currentItem, change.updatedIDs.contains(current.itemID), let url = current.url {
            quickLook.itemContentChanged(url)
        }
    }

    public func quickLookPanelDidClose(_ controller: QuickLookPanelController, lastItem: QuickLookItem?) {
        removeQuickLookFilesWhenThePanelIsGone()
        guard let layout = activeLayout else { return }
        if let lastItem, tab.contents.snapshot.contains(lastItem.itemID) {
            tab.selection.moveFocus(to: lastItem.itemID, selects: tab.selection.count <= 1)
        }
        view.window?.makeFirstResponder(layout.initialFirstResponder)
    }

    /// The panel ended this surface's control: once it is closed (not handed to another surface
    /// of the app), the files extracted or cloned for it (archive entries, Trash clones, cloud
    /// thumbnails) are removed (MAC-G008). The check runs on the next turn, when a handover has
    /// already given the panel its next controller.
    private func removeQuickLookFilesWhenThePanelIsGone() {
        let app = tab.app
        let visiblePanel = environment.visibleQuickLookPanel
        RunLoop.main.perform {
            MainActor.assumeIsolated {
                guard visiblePanel() == nil else { return }
                Task { await app.quickLook.panelDidClose() }
            }
        }
    }
}

/// The public summary of the content state (tests of other packages, diagnostics).
public struct BrowserContentStateSummary: Equatable {
    let state: BrowserContentState

    /// The items are shown.
    public static let items = BrowserContentStateSummary(state: .items)

    /// Whether items are shown (no overlay).
    public var showsItems: Bool { state == .items }
    /// The title of the overlay ("This folder is empty.").
    public var title: String? { state == .items ? nil : state.content.title }
}

/// The container of the content area: the bars of the location at the top and bottom, the
/// layout view between them and the state overlay over the layout.
@MainActor
final class BrowserContainerView: NSView {
    /// The active layout's view.
    weak var layoutView: NSView? {
        didSet { rebuildKeyViewChain() }
    }
    /// The key views of the layout in Tab order (``BrowserLayout/keyViews``).
    var layoutKeyViews: () -> [NSView] = { [] } {
        didSet { rebuildKeyViewChain() }
    }
    /// The view the window's key view chain continues with after the content area.
    private weak var exitKeyView: NSView?

    /// The window chains its areas explicitly (the chrome turns `autorecalculatesKeyViewLoop`
    /// off and links the content area to the next pane): the chain enters the content area at
    /// its first key view and continues after its last one, so Tab and ⇧Tab reach the bars'
    /// buttons, the empty state's button, the Details column headers and the items in order
    /// (A11Y-G133, K13, K15).
    override var nextKeyView: NSView? {
        get { super.nextKeyView }
        set {
            exitKeyView = newValue
            rebuildKeyViewChain()
        }
    }

    /// The content area's key views in Tab order: the top bars' buttons, the state view's
    /// buttons while it shows, the layout's key views, the bottom bars' buttons.
    var innerKeyViews: [NSView] {
        var views = topBars.flatMap(Self.keyViews(of:))
        if let stateView = stateView as? BrowserStateView, !stateView.isHidden { views += stateView.emptyStateView?.buttons ?? [] }
        views += layoutKeyViews()
        views += bottomBars.flatMap(Self.keyViews(of:))
        return views.filter { $0 !== self && $0.isDescendant(of: self) }
    }

    private static func keyViews(of bar: NSView) -> [NSView] {
        switch bar {
        case let info as InfoBarView: info.buttons
        case let header as PageHeaderView: header.controls
        default: []
        }
    }

    /// Links the content area's key views: the container leads to the first, each to the next,
    /// the last to the view after the content area.
    func rebuildKeyViewChain() {
        let inner = innerKeyViews
        guard let first = inner.first else {
            super.nextKeyView = exitKeyView
            return
        }
        super.nextKeyView = first
        for (view, next) in zip(inner, inner.dropFirst()) where view.nextKeyView !== next { view.nextKeyView = next }
        if let last = inner.last, last.nextKeyView !== exitKeyView { last.nextKeyView = exitKeyView }
    }
    /// The state overlay.
    weak var stateView: NSView?
    /// A view beside or above the items (the chart of a disk space analysis).
    var accessoryView: NSView? {
        didSet {
            guard accessoryView !== oldValue else { return }
            oldValue?.removeFromSuperview()
            if let accessoryView { addSubview(accessoryView, positioned: .above, relativeTo: nil) }
            needsLayout = true
        }
    }
    /// The bars above the items.
    var topBars: [NSView] = [] {
        didSet {
            needsLayout = true
            rebuildKeyViewChain()
        }
    }
    /// The bars below the items.
    var bottomBars: [NSView] = [] {
        didSet {
            needsLayout = true
            rebuildKeyViewChain()
        }
    }

    nonisolated override var isFlipped: Bool { true }

    /// The area of the items (below the top bars, above the bottom bars).
    var itemArea: NSRect {
        let width = bounds.width
        let top = topBars.reduce(CGFloat(0)) { $0 + PageBarsController.height(of: $1, width: width) }
        let bottom = bottomBars.reduce(CGFloat(0)) { $0 + PageBarsController.height(of: $1, width: width) }
        let area = NSRect(x: 0, y: top, width: width, height: max(0, bounds.height - top - bottom))
        return accessoryView == nil ? area : Self.accessoryFrames(in: area).items
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        var y: CGFloat = 0
        for bar in topBars {
            let height = PageBarsController.height(of: bar, width: width)
            bar.frame = NSRect(x: 0, y: y, width: width, height: height)
            y += height
        }
        var bottom = bounds.height
        for bar in bottomBars.reversed() {
            let height = PageBarsController.height(of: bar, width: width)
            bottom -= height
            bar.frame = NSRect(x: 0, y: bottom, width: width, height: height)
        }
        let area = NSRect(x: 0, y: y, width: width, height: max(0, bottom - y))
        var items = area
        if let accessoryView {
            let frames = Self.accessoryFrames(in: area)
            accessoryView.isHidden = frames.accessory.isEmpty
            if accessoryView.frame != frames.accessory { accessoryView.frame = frames.accessory }
            items = frames.items
        }
        if layoutView?.frame != items { layoutView?.frame = items }
        if stateView?.frame != items { stateView?.frame = items }
    }

    /// Below this width the accessory view sits above the items instead of beside them.
    static let sideBySideWidth: CGFloat = 720
    /// The least height of a useful accessory view above the items, and what the items keep.
    static let minimumAccessoryHeight: CGFloat = 140
    static let minimumItemHeight: CGFloat = 160

    /// Where the accessory view and the items go: side by side in a wide area, one above the other
    /// in a narrow one (one half of a split tab), the items alone where both do not fit.
    static func accessoryFrames(in area: NSRect) -> (accessory: NSRect, items: NSRect) {
        if area.width >= sideBySideWidth {
            let width = min(560, max(280, (area.width * 0.42).rounded()))
            return (NSRect(x: area.minX, y: area.minY, width: width, height: area.height),
                    NSRect(x: area.minX + width, y: area.minY, width: area.width - width, height: area.height))
        }
        let height = min(area.width, 320, (area.height * 0.45).rounded(), area.height - minimumItemHeight)
        guard height >= minimumAccessoryHeight else { return (.zero, area) }
        return (NSRect(x: area.minX, y: area.minY, width: area.width, height: height),
                NSRect(x: area.minX, y: area.minY + height, width: area.width, height: area.height - height))
    }
}
