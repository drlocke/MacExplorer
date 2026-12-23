import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation

/// The Gallery (PANE-057 … PANE-068, A11Y-G005, D-49): every picture and video of the collection
/// as a justified grid of thumbnails without names, newest first, grouped by month with sticky
/// headers, the timeline scrubber at the trailing edge, and the bar with the Collection
/// pull-down and the always-visible thumbnail size slider.
///
/// The grid shows the tab's snapshot (so Filter ▾, column filters and the search refine it) in
/// the timeline order of ``GalleryModel`` (the sort of `ui.gallery.sort`, the tab's Collection
/// filter). Views exist only for the visible thumbnails (100 000 items stay cheap); the
/// geometry is ``GalleryLayout``. Clicks, keys, rubber band, type-ahead, context menus (§5.27),
/// Quick Look in timeline order and drags out go through the shared controllers of
/// ``BrowserContext`` like every other layout. ⌘+ / ⌘−, ⌘-scroll, pinch and the slider change
/// the row height (`ui.gallery.thumbnailSize`, 80–400 pt, PANE-061).
@MainActor
final class GalleryViewController: NSViewController, BrowserLayout, ItemSurface {
    /// The grid.
    let documentView = GalleryDocumentView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    /// The bar above the grid.
    let bar = GalleryBarView(frame: NSRect(x: 0, y: 0, width: 800, height: 32))
    /// The timeline scrubber.
    let scrubber = GalleryScrubberView(frame: NSRect(x: 0, y: 0, width: GalleryScrubberView.width, height: 400))
    private let browserScrollView = BrowserScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 568))
    private let container = GalleryContainerView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    /// The context while attached.
    private(set) weak var context: BrowserContext?
    /// The timeline shown (only the items the snapshot shows).
    private(set) var timeline = GalleryTimeline.empty
    /// The items in timeline order.
    private(set) var items: [FileItem] = []
    private var indexByID: [ItemID: Int] = [:]
    /// The descriptions of pictures (A11Y-G122) and the items whose description was requested.
    private var imageDescriptions: [ItemID: String] = [:]
    private var describedItems: Set<ItemID> = []
    /// The geometry.
    private(set) var pageLayout = GalleryLayout.empty
    /// The realized thumbnails by item.
    private(set) var itemViews: [ItemID: GalleryItemView] = [:]
    private var reusableViews: [GalleryItemView] = []
    /// The month headers by section.
    private(set) var headerViews: [String: GalleryHeaderView] = [:]
    /// The aspect ratios of loaded thumbnails (they correct the metadata's).
    private(set) var measuredAspectRatios: [ItemID: CGFloat] = [:]
    /// The aspect ratio of every item in timeline order: ``aspectRatio(of:)`` is read once per
    /// timeline, then loaded thumbnails and values correct single entries, so a layout never
    /// reads the items again (PANE-066).
    private var aspectRatios: [CGFloat] = []
    /// The items of every timeline section (positions in ``items``).
    private var sectionItemRanges: [Range<Int>] = []
    /// The sections whose aspect ratios were corrected since the last layout.
    private var correctedSections: Set<Int> = []
    /// The row height shown (follows `ui.gallery.thumbnailSize`; gestures change it at once).
    private(set) var rowHeight: CGFloat = 180
    /// How the grid shares its width with the scrubber and the vertical scroller.
    private(set) var gridChrome = GridChrome.none
    /// Whether the scrubber shows (the grid is taller than the viewport and has months).
    var showsScrubber: Bool { gridChrome == .scrubber }
    /// The accessibility of the grid.
    private(set) lazy var accessibility = GalleryAccessibility(controller: self)
    /// ⌘-scroll and pinch.
    private(set) lazy var zoomGestures = ZoomController { [weak self] direction, anchor in
        self?.context?.host?.zoom(direction, anchor: anchor)
    }
    /// The focused group header (the Gallery's headers are not keyboard stops).
    var focusedGroupID: String?
    /// Whether the keyboard focus ring is shown.
    var showsKeyboardFocus = false {
        didSet { if showsKeyboardFocus != oldValue { refreshStates() } }
    }
    /// The item under the pointer.
    private(set) var hoveredItem: ItemID?
    /// The video playing its hover preview (PANE-063).
    private(set) var previewItem: ItemID?
    /// The number of timeline computations (tests).
    private(set) var timelineBuildCount = 0
    private var timelineTask: Task<Void, Never>?
    private var timelineGeneration = 0
    private var relayoutScheduled = false
    private var notificationTokens: [any NSObjectProtocol] = []
    private var tracker: ObservationTracker?
    /// Follows *Show scroll bars* for the scrubber (A11Y-G102).
    private var scrollerStyleTracker: ObservationTracker?
    /// The grid scrolled a moment ago (the scrubber shows like an overlay scroller).
    private var isScrollingRecently = false
    private var scrollFadeTask: Task<Void, Never>?
    /// How long the scrubber stays after scrolling stopped (overlay scrollers fade alike).
    static let scrubberLingerDuration: Duration = .seconds(1)
    private var lastPostedFocus: ItemID?
    private var pendingZoomAnchor: (id: ItemID, fraction: CGPoint, offset: CGPoint)?
    /// The inputs of ``pageLayout`` apart from the viewport height.
    private var lastLayoutKey: LayoutKey?
    /// The content heights of the chromes measured for ``lastLayoutKey`` (they do not depend
    /// on the viewport height, so a height change decides the chrome again without a layout).
    private var chromeContentHeights: [GridChrome: CGFloat] = [:]
    /// A layout is running; a nested request (the clip view's frame notification while the
    /// scroll view tiles) only asks for one more pass.
    private var isLayingOutPage = false
    private var needsAnotherLayoutPass = false
    /// The number of layouts that stopped at ``maximumLayoutPasses`` (tests).
    private(set) var layoutPassLimitHits = 0
    /// The passes one layout may take until the scroll view stops changing the viewport.
    static let maximumLayoutPasses = 3

    /// Timelines up to this size are computed synchronously; larger ones off the main actor.
    static let synchronousTimelineLimit = 5_000
    /// The zoom factor of ⌘+ / ⌘− and of one gesture step.
    static let keyZoomFactor: CGFloat = 1.25
    static let gestureZoomFactor: CGFloat = 1.08
    /// The row height of Actual Size (⌘0): the default of `ui.gallery.thumbnailSize`.
    static let defaultRowHeight: CGFloat = 180

    // MARK: BrowserLayout

    var family: BrowserLayoutFamily { .gallery }
    var viewController: NSViewController { self }
    var surface: any ItemSurface { self }
    var initialFirstResponder: NSView { documentView }

    /// The bar's collection pull-down and size slider, then the pictures.
    var keyViews: [NSView] { [bar.collectionButton, bar.slider, documentView] }
    var scrollView: NSScrollView { browserScrollView }
    var itemView: NSView { documentView }
    var contentInsetsForOverlays: NSEdgeInsets { NSEdgeInsets(top: bar.preferredHeight, left: 0, bottom: 0, right: 0) }
    var optionArrowsMoveFocusHorizontally: Bool { true }

    isolated deinit {
        for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
        timelineTask?.cancel()
        tracker?.invalidate()
    }

    override func loadView() {
        documentView.controller = self
        // The item container's identifier (A11Y-G001), the same in every language.
        documentView.setAccessibilityIdentifier(AccessibilityIdentifier.fileList)
        browserScrollView.documentView = documentView
        browserScrollView.hasVerticalScroller = true
        browserScrollView.hasHorizontalScroller = false
        browserScrollView.autohidesScrollers = true
        browserScrollView.borderType = .noBorder
        browserScrollView.drawsBackground = true
        browserScrollView.backgroundColor = Theme.contentBackground
        browserScrollView.automaticallyAdjustsContentInsets = false
        container.bar = bar
        container.scrollView = browserScrollView
        container.scrubber = scrubber
        container.addSubview(browserScrollView)
        container.addSubview(bar)
        container.addSubview(scrubber)
        container.onLayout = { [weak self] in self?.layoutPage() }
        view = container
        scrubber.isHidden = true
        scrubber.onScroll = { [weak self] section in self?.scroll(toSection: section) }
        scrubber.onHoverChange = { [weak self] in self?.updateScrubberVisibility() }
        scrubber.sectionAtFraction = { [weak self] fraction in
            guard let self, let index = self.pageLayout.section(atFraction: fraction), self.timeline.sections.indices.contains(index) else { return nil }
            return self.timeline.sections[index].id
        }
        scrubber.adjacentSection = { [weak self] current, forward in
            guard let self else { return nil }
            guard let current else { return self.timeline.sections.first?.id }
            return self.timeline.adjacentSection(to: current, forward: forward)?.id
        }
        bar.onSize = { [weak self] size in self?.setRowHeight(CGFloat(size), persist: true) }
        bar.onChooseCollection = { [weak self] folder in
            guard let self, let context = self.context else { return }
            context.app.gallery.setCollectionFilter(folder, in: context.tab)
            self.rebuildTimeline()
            self.configureBar()
        }
        bar.onManageCollection = { [weak self] in self?.context?.sendPaneCommand(.viewManageCollection) }
        let clip = browserScrollView.contentView
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main,
                                                     using: Self.deliver { [weak self] in self?.visibleRectDidChange() }))
        notificationTokens.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: clip, queue: .main,
                                                     using: Self.deliver { [weak self] in self?.layoutPage() }))
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            notificationTokens.append(center.addObserver(forName: name, object: nil, queue: .main, using: Self.deliver { [weak self] in self?.refreshStates() }))
        }
    }

    private nonisolated static func deliver(_ action: @escaping @MainActor @Sendable () -> Void) -> @Sendable (Notification) -> Void {
        { _ in MainActor.assumeIsolated { action() } }
    }

    func attach(to context: BrowserContext) {
        loadViewIfNeeded()
        self.context = context
        rowHeight = CGFloat(context.app.gallery.thumbnailSize)
        context.tab.metadata.setColumns([.dimensions, .duration, .dateTaken, .cloudStatus, .tags])
        // The collection folders and the Collection filter change the menu and the timeline.
        tracker = ObservationTracker.track { [weak self] in
            guard let self, let context = self.context else { return }
            _ = context.app.gallery.collection
            let filter = context.tab.galleryCollectionFilter
            self.configureBar()
            if filter != self.lastFilter { self.rebuildTimeline() }
        }
        configureBar()
        rebuildTimeline()
        let style = context.environment.scrollerStyle
        let accessibility = context.environment.accessibility
        scrollerStyleTracker = ObservationTracker.track { [weak self] in
            _ = style.style
            _ = accessibility.snapshot
            self?.updateScrubberVisibility()
        }
    }

    func detach() {
        tracker?.invalidate()
        tracker = nil
        scrollerStyleTracker?.invalidate()
        scrollerStyleTracker = nil
        scrollFadeTask?.cancel()
        scrollFadeTask = nil
        timelineTask?.cancel()
        timelineTask = nil
        for view in itemViews.values { view.clear() }
        context = nil
    }

    func contentsDidChange(_ change: ContentsChange) {
        if change.cause == .values, change.current.count == items.count {
            // Loaded metadata (dimensions, durations): only the aspect ratios may change, and only
            // the sections of the items whose ratio changed are laid out again.
            refreshVisibleItems(reconfigure: true)
            syncViews()
            var corrected = false
            for id in change.updatedIDs {
                guard let index = indexByID[id], measuredAspectRatios[id] == nil, aspectRatios.indices.contains(index) else { continue }
                let ratio = aspectRatio(of: items[index])
                guard abs(ratio - aspectRatios[index]) > 0.0001 else { continue }
                aspectRatios[index] = ratio
                if let section = sectionIndex(ofItem: index) { correctedSections.insert(section) }
                corrected = true
            }
            if corrected { scheduleRelayout() }
            return
        }
        rebuildTimeline()
    }

    func viewSettingsDidChange() {
        guard let context else { return }
        let size = CGFloat(context.app.gallery.thumbnailSize)
        if context.app.gallery.sort != lastSort {
            rebuildTimeline()
        } else if abs(size - rowHeight) > 0.5 {
            setRowHeight(size, persist: false)
        } else {
            // Text size, contrast and badge settings.
            layoutPage(force: true)
        }
        configureBar()
    }

    private var lastSort: AppSettings.GallerySort?
    private var lastFilter: String?

    func invalidateAppearance(of ids: Set<ItemID>) {
        refreshStates()
    }

    func setLiveScrolling(_ scrolling: Bool) {
        documentView.setLiveScrolling(scrolling)
        // The scrubber shows while the grid scrolls and lingers a moment after it ends.
        noteScrolled()
    }

    // MARK: Timeline

    /// Recomputes the timeline from the snapshot (synchronously for small collections). Large
    /// collections are read, ordered and measured off the main actor: the main actor only adopts
    /// the result (PANE-066, VIEWS-G222).
    func rebuildTimeline() {
        guard let context else { return }
        let snapshot = context.tab.contents.snapshot
        let gallery = context.app.gallery
        let input = PreparedTimeline.Input(
            snapshot: snapshot, sort: gallery.sort, filter: gallery.collectionFilter(of: context.tab)?.url, locale: LocalizationOverride.formattingLocale,
            loadedValues: context.tab.directory?.extendedValues, measured: measuredAspectRatios
        )
        lastSort = input.sort
        lastFilter = context.tab.galleryCollectionFilter
        timelineGeneration += 1
        let generation = timelineGeneration
        timelineTask?.cancel()
        if snapshot.count <= Self.synchronousTimelineLimit {
            apply(PreparedTimeline(input))
            return
        }
        timelineTask = Task { [weak self] in
            let prepared = await Task.detached(priority: .userInitiated) { PreparedTimeline(input) }.value
            guard !Task.isCancelled, let self, self.timelineGeneration == generation else { return }
            self.apply(prepared)
        }
    }

    /// The calendar of the month sections.
    nonisolated static var calendar: Calendar { Calendar(identifier: .gregorian) }

    private func apply(_ prepared: PreparedTimeline) {
        let anchor = items.isEmpty ? nil : scrollAnchor
        timeline = prepared.timeline
        items = prepared.items
        indexByID = prepared.indexByID
        sectionItemRanges = prepared.sectionItemRanges
        aspectRatios = prepared.aspectRatios
        // Thumbnails measured while the timeline was prepared keep their ratios.
        var measured: [ItemID: CGFloat] = [:]
        for (id, ratio) in measuredAspectRatios {
            guard let index = indexByID[id] else { continue }
            measured[id] = ratio
            aspectRatios[index] = ratio
        }
        measuredAspectRatios = measured
        correctedSections = []
        timelineBuildCount += 1
        for (id, view) in itemViews where indexByID[id] == nil {
            recycle(view)
            itemViews[id] = nil
        }
        accessibility.contentsDidChange()
        layoutPage(force: true)
        if let anchor, indexByID[anchor.itemID] != nil { restoreScroll(anchor) }
        selectionDidChange()
    }

    /// The aspect ratio of an item: the loaded thumbnail's, else the metadata's dimensions,
    /// else 16:9 for videos and 4:3 for pictures.
    func aspectRatio(of item: FileItem) -> CGFloat {
        if let measured = measuredAspectRatios[item.id] { return measured }
        return PreparedTimeline.aspectRatio(of: item, dimensions: value(.dimensions, of: item))
    }

    /// A property of an item: the loaded metadata value, else the item's own (search results
    /// carry Spotlight's values); `nil` when neither knows it.
    func value(_ key: PropertyKey, of item: FileItem) -> PropertyValue? {
        if let loaded = context?.tab.directory?.extendedValue(of: item.id, key: key), !loaded.isNone { return loaded }
        if let own = item.extra[key], !own.isNone { return own }
        return nil
    }

    /// Whether an item is a video.
    nonisolated static func isVideo(_ item: FileItem) -> Bool {
        item.contentType.map { $0.conforms(to: .movie) || $0.conforms(to: .video) } ?? false
    }

    /// A thumbnail arrived with its real (upright) aspect ratio; a notable difference lays out
    /// again (once per run-loop turn).
    func thumbnailDidLoad(_ id: ItemID, aspectRatio measured: CGFloat) {
        guard measured.isFinite, measured > 0, let index = indexByID[id] else { return }
        requestImageDescription(of: items[index])
        let current = aspectRatios.indices.contains(index) ? aspectRatios[index] : aspectRatio(of: items[index])
        measuredAspectRatios[id] = measured
        if aspectRatios.indices.contains(index) { aspectRatios[index] = measured }
        guard abs(current - measured) / max(current, 0.01) > 0.03 else { return }
        if let section = sectionIndex(ofItem: index) { correctedSections.insert(section) }
        scheduleRelayout()
    }

    /// The timeline section of an item position.
    private func sectionIndex(ofItem index: Int) -> Int? {
        if pageLayout.count == items.count, pageLayout.sectionOfItem.indices.contains(index) { return pageLayout.sectionOfItem[index] }
        var low = 0
        var high = sectionItemRanges.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let range = sectionItemRanges[middle]
            if index < range.lowerBound { high = middle - 1 } else if index >= range.upperBound { low = middle + 1 } else { return middle }
        }
        return nil
    }

    /// Lays out the sections with corrected aspect ratios again (once per run-loop turn): only
    /// those sections, the later ones move (PANE-066).
    private func scheduleRelayout() {
        guard !relayoutScheduled else { return }
        relayoutScheduled = true
        Task { [weak self] in
            await Task.yield()
            guard let self else { return }
            self.relayoutScheduled = false
            self.aspectRelayoutCount += 1
            let anchor = self.scrollAnchor
            self.relayoutCorrectedSections()
            if let anchor { self.restoreScroll(anchor) }
        }
    }

    /// The layout input of a timeline section.
    private func spec(ofSection index: Int) -> GallerySectionSpec {
        let section = timeline.sections[index]
        let ratios = sectionItemRanges.indices.contains(index) ? Array(aspectRatios[sectionItemRanges[index]]) : []
        return GallerySectionSpec(id: section.id, hasHeader: !section.title.isEmpty, aspectRatios: ratios)
    }

    /// Applies the corrected aspect ratios: the changed sections are laid out again and the later
    /// ones moved; anything else (another width, row height or item count) lays out everything.
    private func relayoutCorrectedSections() {
        guard context != nil else { return }
        let corrected = correctedSections
        correctedSections = []
        let viewport = self.viewport
        guard !corrected.isEmpty, layoutKey(for: viewport) == lastLayoutKey, pageLayout.count == items.count, pageLayout.sections.count == timeline.sections.count,
              sectionItemRanges.count == timeline.sections.count, pageLayout.metrics == metrics else {
            layoutPage(force: true)
            return
        }
        var specs: [Int: GallerySectionSpec] = [:]
        for index in corrected where timeline.sections.indices.contains(index) { specs[index] = spec(ofSection: index) }
        guard pageLayout.relayOut(specs) else {
            layoutPage(force: true)
            return
        }
        // Only the shown chrome's height is known again; a decision that needs another one
        // lays everything out.
        chromeContentHeights = [canonical(gridChrome, in: viewport): pageLayout.contentHeight]
        let known = chromeContentHeights
        guard decideChrome(viewportHeight: viewport.height, contentHeight: { known[self.canonical($0, in: viewport)] }) == gridChrome else {
            layoutPage(force: true)
            return
        }
        runLayoutPasses { finishLayout(viewportHeight: viewport.height) }
    }

    /// The number of layouts that corrected aspect ratios (tests).
    private(set) var aspectRelayoutCount = 0

    // MARK: Layout

    /// How the grid shares the viewport's width with the timeline scrubber and the vertical
    /// scroller (PANE-060).
    enum GridChrome: Hashable {
        /// The scrubber replaces the vertical scroller: the whole width, the scrubber's margin.
        case scrubber
        /// The vertical scroller shows; a legacy scroller takes its width from the grid.
        case scroller
        /// The grid fits: neither shows.
        case none
    }

    /// The viewport of the grid: its height and its width without and with a vertical scroller
    /// (a legacy scroller takes its width, an overlay scroller none).
    private struct Viewport {
        var fullWidth: CGFloat
        var scrollerWidth: CGFloat
        var height: CGFloat
    }

    /// The inputs of a layout apart from the viewport height.
    private struct LayoutKey: Equatable {
        var fullWidth: CGFloat
        var scrollerWidth: CGFloat
        var metrics: GalleryMetrics
        var itemCount: Int
        var sectionCount: Int
        var isRightToLeft: Bool
    }

    /// The viewport measured from the scroll view's frame, not from the clip view: the clip
    /// view's width depends on the scroller shown now, and a chrome decided from it flips as
    /// soon as it is applied (with legacy scrollers the scroll view then tiled, the clip view's
    /// frame notification laid out again, and the recursion overflowed the stack).
    private var viewport: Viewport {
        let frame = browserScrollView.frame.size
        func size(verticalScroller: AnyClass?) -> NSSize {
            NSScrollView.contentSize(forFrameSize: frame, horizontalScrollerClass: nil, verticalScrollerClass: verticalScroller,
                                     borderType: browserScrollView.borderType, controlSize: .regular, scrollerStyle: browserScrollView.scrollerStyle)
        }
        let full = size(verticalScroller: nil)
        return Viewport(fullWidth: max(200, full.width), scrollerWidth: max(200, size(verticalScroller: NSScroller.self).width), height: full.height)
    }

    private func layoutKey(for viewport: Viewport) -> LayoutKey {
        LayoutKey(fullWidth: viewport.fullWidth, scrollerWidth: viewport.scrollerWidth, metrics: metrics(for: .none), itemCount: items.count,
                  sectionCount: timeline.sections.count, isRightToLeft: view.userInterfaceLayoutDirection == .rightToLeft)
    }

    /// The width a chrome leaves the grid.
    private func width(of chrome: GridChrome, in viewport: Viewport) -> CGFloat {
        chrome == .scroller ? viewport.scrollerWidth : viewport.fullWidth
    }

    /// `.none` has the geometry of `.scroller` when the scroller takes no width.
    private func canonical(_ chrome: GridChrome, in viewport: Viewport) -> GridChrome {
        chrome == .none && abs(viewport.scrollerWidth - viewport.fullWidth) < 0.5 ? .scroller : chrome
    }

    /// Decides the chrome from the content height of each candidate (`nil` when one that is
    /// needed is unknown): the scrubber when a timeline with months overflows at the whole
    /// width; else the scroller when the grid overflows beside it or at the whole width (the
    /// scroller then stays although the narrower grid fits, so it cannot flip back and forth);
    /// else none.
    private func decideChrome(viewportHeight: CGFloat, contentHeight: (GridChrome) -> CGFloat?) -> GridChrome? {
        func overflows(_ chrome: GridChrome) -> Bool? { contentHeight(chrome).map { $0 > viewportHeight + 1 } }
        if timeline.sections.contains(where: { !$0.title.isEmpty }) {
            guard let scrubber = overflows(.scrubber) else { return nil }
            if scrubber { return .scrubber }
        }
        guard let beside = overflows(.scroller) else { return nil }
        if beside { return .scroller }
        guard let wide = overflows(.none) else { return nil }
        return wide ? .scroller : .none
    }

    /// The metrics of the current row height, text size and chrome.
    var metrics: GalleryMetrics { metrics(for: gridChrome) }

    /// The metrics of the current row height and text size beside a chrome.
    func metrics(for chrome: GridChrome) -> GalleryMetrics {
        var metrics = GalleryMetrics()
        metrics.rowHeight = rowHeight
        metrics.spacing = rowHeight < 120 ? 3 : 4
        if let typography = context?.environment.typography {
            metrics.headerHeight = max(36, (typography.lineHeight(.headline) * 1.15 + 18).rounded(.up))
        }
        metrics.trailingMargin = chrome == .scrubber ? GalleryScrubberView.width + 10 : 16
        return metrics
    }

    /// Lays the grid out for the current viewport and syncs the views.
    func layoutPage(force: Bool = false) {
        guard context != nil else { return }
        runLayoutPasses { layOutPage(force: force) }
    }

    /// Runs a layout that may tile the scroll view. Changing the scroller or the grid's size
    /// posts the clip view's frame notification synchronously, which calls
    /// ``layoutPage(force:)`` again: that nested request only asks for another pass, and the
    /// passes are bounded.
    private func runLayoutPasses(_ firstPass: () -> Void) {
        guard !isLayingOutPage else {
            needsAnotherLayoutPass = true
            return
        }
        isLayingOutPage = true
        defer { isLayingOutPage = false }
        needsAnotherLayoutPass = false
        firstPass()
        var passes = 1
        while needsAnotherLayoutPass {
            guard passes < Self.maximumLayoutPasses else {
                layoutPassLimitHits += 1
                Log.ui.error("Gallery layout did not settle after \(passes, privacy: .public) passes")
                return
            }
            needsAnotherLayoutPass = false
            layOutPage(force: false)
            passes += 1
        }
    }

    /// One layout pass: decides the chrome, applies it before the geometry (so the clip view
    /// already has the width laid out for) and lays out again only when an input changed.
    private func layOutPage(force: Bool) {
        let viewport = self.viewport
        let key = layoutKey(for: viewport)
        if force || key != lastLayoutKey || pageLayout.count != items.count { chromeContentHeights = [:] }
        var specs: [GallerySectionSpec]?
        var layouts: [GridChrome: GalleryLayout] = [:]
        func layout(_ requested: GridChrome) -> GalleryLayout {
            let chrome = canonical(requested, in: viewport)
            if let layout = layouts[chrome] { return layout }
            let sectionSpecs = specs ?? timeline.sections.indices.map { spec(ofSection: $0) }
            specs = sectionSpecs
            let layout = GalleryLayout(sections: sectionSpecs, width: width(of: chrome, in: viewport), metrics: metrics(for: chrome),
                                       isRightToLeft: key.isRightToLeft)
            layouts[chrome] = layout
            chromeContentHeights[chrome] = layout.contentHeight
            return layout
        }
        let chrome = decideChrome(viewportHeight: viewport.height) { chromeContentHeights[canonical($0, in: viewport)] ?? layout($0).contentHeight } ?? .scroller
        if !force, key == lastLayoutKey, chrome == gridChrome, pageLayout.count == items.count {
            // Only the height changed, or nothing: the geometry stays.
            applyChrome(chrome)
            sizeDocument(viewportHeight: viewport.height)
            syncViews()
            return
        }
        lastLayoutKey = key
        correctedSections = []
        gridChrome = chrome
        applyChrome(chrome)
        pageLayout = layout(chrome)
        finishLayout(viewportHeight: viewport.height)
    }

    /// Shows the vertical scroller only beside `.scroller`; a legacy one does not hide while the
    /// grid fits, since its width is already taken from the layout (hiding it would widen the
    /// clip view under the grid).
    private func applyChrome(_ chrome: GridChrome) {
        let scroller = chrome == .scroller
        let autohides = !(scroller && browserScrollView.scrollerStyle == .legacy)
        if browserScrollView.autohidesScrollers != autohides { browserScrollView.autohidesScrollers = autohides }
        if browserScrollView.hasVerticalScroller != scroller { browserScrollView.hasVerticalScroller = scroller }
    }

    /// Sizes the grid to the layout, at least as tall as the viewport.
    private func sizeDocument(viewportHeight: CGFloat) {
        let size = NSSize(width: pageLayout.width, height: max(pageLayout.contentHeight, viewportHeight))
        if documentView.frame.size != size { documentView.setFrameSize(size) }
    }

    /// Sizes the grid to the layout and syncs the headers, thumbnails and scrubber.
    private func finishLayout(viewportHeight: CGFloat) {
        sizeDocument(viewportHeight: viewportHeight)
        container.needsLayout = true
        syncHeaders()
        syncViews()
        updateScrubber()
        applyPendingZoomAnchor()
    }

    private func visibleRectDidChange() {
        syncViews()
        updateScrubber()
    }

    /// The rectangle whose thumbnails exist: the visible part and half a screen around it.
    private var realizedRect: NSRect {
        let visible = documentView.visibleRect
        return visible.insetBy(dx: 0, dy: -visible.height / 2)
    }

    /// Realizes the thumbnails of the visible area, recycles the others and pins the sticky header.
    func syncViews() {
        guard let context else { return }
        let wanted = pageLayout.items(intersecting: realizedRect).filter { items.indices.contains($0) }
        let wantedIDs = Set(wanted.map { items[$0].id })
        for (id, view) in itemViews where !wantedIDs.contains(id) {
            recycle(view)
            itemViews[id] = nil
        }
        let provider = context.imageProvider
        let showsDuration = context.setting(AppSettings.Keys.viewIconsVideoDurationBadge)
        let volumes = context.app.volumes
        for index in wanted {
            let frame = pageLayout.frames[index]
            let item = items[index]
            let view = itemViews[item.id] ?? dequeue()
            itemViews[item.id] = view
            if view.frame != frame { view.frame = frame }
            view.configure(item: item, index: index, provider: provider, volume: volumes.volume(containing: item.url)?.info, showsDuration: showsDuration,
                           typography: context.environment.typography)
            update(view, item: item)
        }
        updateStickyHeader()
        documentView.updateToolTips()
        documentView.noteFocusRingMaskChanged()
    }

    private func dequeue() -> GalleryItemView {
        let view = reusableViews.popLast() ?? GalleryItemView(frame: .zero)
        view.accessibility = context?.environment.accessibility
        view.onAspectRatio = { [weak self] id, ratio in self?.thumbnailDidLoad(id, aspectRatio: ratio) }
        view.isHidden = false
        if view.superview !== documentView { documentView.addSubview(view, positioned: .below, relativeTo: nil) }
        return view
    }

    private func recycle(_ view: GalleryItemView) {
        if let previewItem, itemViews[previewItem] === view { self.previewItem = nil }
        view.clear()
        view.isHidden = true
        if reusableViews.count < 64 {
            reusableViews.append(view)
        } else {
            view.removeFromSuperview()
        }
    }

    private func syncHeaders() {
        guard let context else { return }
        var kept = Set<String>()
        let typography = context.environment.typography
        for (index, section) in timeline.sections.enumerated() where !section.title.isEmpty && pageLayout.sections.indices.contains(index) {
            kept.insert(section.id)
            let header = headerViews[section.id] ?? {
                let header = GalleryHeaderView(frame: .zero)
                documentView.addSubview(header)
                headerViews[section.id] = header
                return header
            }()
            header.configure(sectionID: section.id, title: section.title, count: section.itemIDs.count, typography: typography)
            header.frame = pageLayout.sections[index].headerFrame
            header.isPinned = false
        }
        for (id, header) in headerViews where !kept.contains(id) {
            header.removeFromSuperview()
            headerViews[id] = nil
        }
    }

    /// Keeps the header of the month at the viewport's top edge visible until the next month's
    /// header pushes it out (sticky headers).
    private func updateStickyHeader() {
        let top = documentView.visibleRect.minY
        let sticky = pageLayout.stickyHeaderFrame(forVisibleTop: top)
        for (index, section) in timeline.sections.enumerated() where pageLayout.sections.indices.contains(index) {
            guard let header = headerViews[section.id] else { continue }
            if let sticky, sticky.section == index {
                if header.frame != sticky.frame { header.frame = sticky.frame }
                header.isPinned = true
            } else {
                let frame = pageLayout.sections[index].headerFrame
                if header.frame != frame { header.frame = frame }
                header.isPinned = false
            }
        }
    }

    /// The section whose header is pinned at the top now (tests).
    var pinnedSectionID: String? { headerViews.first { $0.value.isPinned }?.key }

    // MARK: Scrubber (PANE-060)

    private func updateScrubber() {
        guard let context else { return }
        scrubber.isHidden = !showsScrubber
        guard showsScrubber else { return }
        let marks = timeline.sections.enumerated().compactMap { index, section -> GalleryScrubberView.Mark? in
            guard !section.title.isEmpty else { return nil }
            let isYear = index == 0 || timeline.sections[index - 1].year != section.year
            return GalleryScrubberView.Mark(sectionID: section.id, fraction: pageLayout.fraction(ofSection: index), isYear: isYear, label: String(section.year),
                                            title: section.title)
        }
        let top = documentView.visibleRect.minY
        let position = pageLayout.contentHeight > 0 ? top / pageLayout.contentHeight : 0
        if position != scrubber.position, scrubber.position != 0 || position != 0 { noteScrolled() }
        scrubber.position = position
        let current = pageLayout.section(atY: top + 1).flatMap { timeline.sections.indices.contains($0) ? timeline.sections[$0].id : nil }
        scrubber.configure(marks: marks, currentSectionID: current, typography: context.environment.typography)
    }

    /// The grid scrolled: the scrubber shows and fades again a moment after the scrolling ends,
    /// like an overlay scroller (A11Y-G102).
    private func noteScrolled() {
        isScrollingRecently = true
        updateScrubberVisibility()
        scrollFadeTask?.cancel()
        scrollFadeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.scrubberLingerDuration)
            guard !Task.isCancelled, let self else { return }
            if self.documentView.isLiveScrolling { return }
            self.isScrollingRecently = false
            self.updateScrubberVisibility()
        }
    }

    /// Shows the scrubber permanently with *Show scroll bars: Always*, otherwise while the grid
    /// scrolls or the pointer is over it (A11Y-G102).
    func updateScrubberVisibility() {
        guard let context else { return }
        let scrolling = isScrollingRecently || documentView.isLiveScrolling
        let shows = context.environment.scrollerStyle.showsGalleryScrubber(isScrolling: scrolling, isHovered: scrubber.isPointerInside)
        scrubber.setRevealed(shows, reducesMotion: context.environment.accessibility.reducesMotion)
        scrubber.usesOpaqueBackground = context.environment.accessibility.usesOpaqueSurfaces
    }

    /// Scrolls a month's header to the top.
    func scroll(toSection sectionID: String) {
        guard let index = timeline.sections.firstIndex(where: { $0.id == sectionID }), pageLayout.sections.indices.contains(index) else { return }
        scroll(to: NSPoint(x: 0, y: pageLayout.sections[index].frame.minY))
    }

    // MARK: Size (PANE-061)

    /// Sets the row height (clamped to 80–400 pt); `persist` stores it in
    /// `ui.gallery.thumbnailSize` (every Gallery follows).
    func setRowHeight(_ height: CGFloat, persist: Bool) {
        guard let context else { return }
        let range = GalleryModel.thumbnailSizes
        let clamped = min(max(height.isFinite ? height : Self.defaultRowHeight, CGFloat(range.lowerBound)), CGFloat(range.upperBound))
        if pendingZoomAnchor == nil { prepareGalleryZoom(anchor: .focusedItem) }
        let changed = abs(clamped - rowHeight) > 0.25
        rowHeight = clamped
        if changed { layoutPage(force: true) } else { pendingZoomAnchor = nil }
        if persist, abs(CGFloat(context.app.gallery.thumbnailSize) - clamped) > 0.25 { context.app.gallery.setThumbnailSize(Double(clamped)) }
        configureBar()
    }

    func zoomPage(_ direction: ZoomDirection, anchor: ZoomAnchor) -> Bool {
        let factor: CGFloat = if case .point = anchor { Self.gestureZoomFactor } else { Self.keyZoomFactor }
        prepareGalleryZoom(anchor: anchor)
        switch direction {
        case .zoomIn: setRowHeight(rowHeight * factor, persist: true)
        case .zoomOut: setRowHeight(rowHeight / factor, persist: true)
        case .actualSize: setRowHeight(Self.defaultRowHeight, persist: true)
        }
        return true
    }

    func canZoomPage(_ direction: ZoomDirection) -> Bool? {
        let range = GalleryModel.thumbnailSizes
        switch direction {
        case .zoomIn: return rowHeight < CGFloat(range.upperBound) - 0.25
        case .zoomOut: return rowHeight > CGFloat(range.lowerBound) + 0.25
        case .actualSize: return abs(rowHeight - Self.defaultRowHeight) > 0.25
        }
    }

    var pageSize: Double? { Double(rowHeight) }

    func setPageSize(_ size: Double) -> Bool {
        setRowHeight(CGFloat(size), persist: true)
        return true
    }

    private func prepareGalleryZoom(anchor: ZoomAnchor) {
        guard let context else { return }
        let visible = documentView.visibleRect
        switch anchor {
        case .point(let point):
            guard let index = pageLayout.item(at: point) ?? nearestIndex(to: point) else { return }
            let frame = pageLayout.frames[index]
            pendingZoomAnchor = (items[index].id, CGPoint(x: (point.x - frame.minX) / max(1, frame.width), y: (point.y - frame.minY) / max(1, frame.height)),
                                 CGPoint(x: point.x - visible.minX, y: point.y - visible.minY))
        case .focusedItem:
            let visibleIDs = Set(visibleItemIDs)
            let focused = context.tab.selection.focusedID.flatMap { visibleIDs.contains($0) ? $0 : nil } ?? visibleItemIDs.first
            guard let id = focused, let index = indexByID[id] else { return }
            let frame = pageLayout.frames[index]
            pendingZoomAnchor = (id, CGPoint(x: 0.5, y: 0.5), CGPoint(x: frame.midX - visible.minX, y: frame.midY - visible.minY))
        }
    }

    private func nearestIndex(to point: NSPoint) -> Int? {
        pageLayout.items(intersecting: NSRect(x: point.x - 80, y: point.y - 80, width: 160, height: 160)).min { lhs, rhs in
            let a = pageLayout.frames[lhs], b = pageLayout.frames[rhs]
            return hypot(a.midX - point.x, a.midY - point.y) < hypot(b.midX - point.x, b.midY - point.y)
        }
    }

    private func applyPendingZoomAnchor() {
        guard let anchor = pendingZoomAnchor else { return }
        pendingZoomAnchor = nil
        guard let index = indexByID[anchor.id], pageLayout.frames.indices.contains(index) else { return }
        let frame = pageLayout.frames[index]
        let target = CGPoint(x: frame.minX + anchor.fraction.x * frame.width, y: frame.minY + anchor.fraction.y * frame.height)
        scroll(to: NSPoint(x: 0, y: target.y - anchor.offset.y))
    }

    // MARK: Bar (D-49)

    private func configureBar() {
        guard let context else { return }
        let gallery = context.app.gallery
        let palette = Theme.Palette(increasesTextContrast: context.environment.accessibility.increasesTextContrast,
                                    increasesContrast: context.environment.accessibility.increasesContrast)
        bar.configure(folders: gallery.collection, selected: gallery.collectionFilter(of: context.tab), size: Double(rowHeight),
                      typography: context.environment.typography, palette: palette)
        container.needsLayout = true
    }

    // MARK: Visual state

    /// Whether the selection is drawn in the accent colour.
    var isEmphasized: Bool {
        guard let window = documentView.window else { return false }
        return window.isKeyWindow && window.firstResponder === documentView
    }

    private var styleEnvironment: ItemStyle.Environment {
        guard let context else { return ItemStyle.Environment() }
        return ItemStyle.Environment(context.environment.accessibility, settings: context.settings)
    }

    /// The visual state of an item.
    func visualState(for item: FileItem) -> ItemVisualState {
        guard let context else { return ItemVisualState() }
        var state = ItemVisualState(item: item, isCut: context.isCut(item), showsHiddenItems: context.showsHiddenItems)
        state.isSelected = context.tab.selection.isSelected(item.id)
        state.isEmphasized = isEmphasized
        state.isHovered = hoveredItem == item.id
        return state
    }

    /// Whether the focus ring is drawn on an item (after keyboard interaction, VIEW-144).
    func showsFocusRing(on id: ItemID) -> Bool {
        guard let context, showsKeyboardFocus, context.tab.selection.focusedID == id else { return false }
        return !context.tab.selection.isSelected(id) || documentView.window?.firstResponder === documentView
    }

    private func checkBoxVisible(for id: ItemID, isSelected: Bool) -> Bool {
        guard let context, context.setting(AppSettings.Keys.viewItemCheckBoxes) else { return false }
        return CheckboxOverlay.isVisible(isHovered: hoveredItem == id, isSelected: isSelected, selectionIsEmpty: context.tab.selection.isEmpty)
    }

    private func update(_ view: GalleryItemView, item: FileItem) {
        let state = visualState(for: item)
        view.update(state: state, showsFocusRing: showsFocusRing(on: item.id), checkBoxVisible: checkBoxVisible(for: item.id, isSelected: state.isSelected),
                    environment: styleEnvironment)
    }

    /// Redraws selection, hover and focus of the realized thumbnails.
    func refreshStates() {
        for (id, view) in itemViews {
            guard let index = indexByID[id] else { continue }
            update(view, item: items[index])
        }
        documentView.noteFocusRingMaskChanged()
    }

    /// The system focus ring's shape in the document view (A11Y-G048): the rounded rectangle of
    /// the thumbnail with keyboard focus, `nil` without one.
    var focusRingShape: NSBezierPath? {
        guard let id = context?.tab.selection.focusedID, showsFocusRing(on: id), let view = itemViews[id], !view.isHidden else { return nil }
        let shape = view.focusRingShape
        shape.transform(using: AffineTransform(translationByX: view.frame.minX, byY: view.frame.minY))
        return shape
    }

    private func refreshVisibleItems(reconfigure: Bool) {
        guard let context else { return }
        let snapshot = context.tab.contents.snapshot
        for (id, view) in itemViews {
            guard let index = indexByID[id] else { continue }
            if reconfigure, let current = snapshot.row(of: id).map({ snapshot[$0] }) {
                items[index] = current
            }
            update(view, item: items[index])
        }
    }

    /// The pointer moved over the grid (hover, single-click hover selection).
    func pointerMoved(to point: NSPoint?, modifiers: NSEvent.ModifierFlags) {
        guard let context else { return }
        let id: ItemID? = point.flatMap { pageLayout.item(at: $0) }.flatMap { items.indices.contains($0) ? items[$0].id : nil }
        let highlights = context.setting(AppSettings.Keys.viewHighlightOnHover) || context.setting(AppSettings.Keys.generalClickItems) == .singleClick
        let hovered = highlights ? id : nil
        if hovered != hoveredItem {
            let old = hoveredItem
            hoveredItem = hovered
            for changed in [old, hovered].compactMap({ $0 }) {
                if let index = indexByID[changed], let view = itemViews[changed] { update(view, item: items[index]) }
            }
        }
        context.selection.pointerEntered(id, modifiers: modifiers)
        updateHoverPreview(id)
    }

    /// Plays the video under the pointer muted (`navigation.gallery.playVideosOnHover`, off with
    /// Reduce Motion; cloud-only files are never downloaded for it).
    func updateHoverPreview(_ id: ItemID?) {
        guard let context else { return }
        let wanted: ItemID? = id.flatMap { id in
            guard context.setting(AppSettings.Keys.navigationGalleryPlayVideosOnHover), !context.environment.accessibility.reducesMotion,
                  let index = indexByID[id], Self.isVideo(items[index]), items[index].url.isFileURL, items[index].cloudStatus != .cloudOnly,
                  !items[index].flags.contains(.dataless) else { return nil }
            return id
        }
        guard wanted != previewItem else { return }
        if let previewItem { itemViews[previewItem]?.stopPreview() }
        previewItem = wanted
        if let wanted, let index = indexByID[wanted] { itemViews[wanted]?.startPreview(of: items[index].url) }
    }

    /// The first responder changed.
    func firstResponderDidChange() {
        refreshStates()
        postFocusIfNeeded()
    }

    // MARK: Tooltips (PANE-057: name · date · dimensions)

    /// The tooltip of an item: "IMG_4211.HEIC · 3/3/2026 10:14 AM · 4032 × 3024".
    func toolTip(forItemAt index: Int) -> String? {
        guard let context, items.indices.contains(index) else { return nil }
        let item = items[index]
        var parts = [context.nameFormatter.displayName(for: item)]
        if let date = GalleryModel.timelineDate(of: item) {
            parts.append(context.valueFormatter.string(for: .date(date), key: .dateTaken, surface: .column, context: context.valueContext))
        }
        if let dimensions = dimensionsText(of: item) { parts.append(dimensions) }
        return parts.joined(separator: " · ")
    }

    /// "4032 × 3024", `nil` when unknown.
    func dimensionsText(of item: FileItem) -> String? {
        guard case .dimensions(let width, let height)? = value(.dimensions, of: item), width > 0, height > 0 else { return nil }
        return loc("gallery.dimensions \(String(width)) \(String(height))")
    }

    /// The frames and indices of the realized thumbnails (tooltip rects).
    var realizedItems: [(index: Int, frame: NSRect)] {
        itemViews.keys.compactMap { indexByID[$0] }.sorted().map { ($0, pageLayout.frames[$0]) }
    }

    // MARK: ItemSurface

    func hit(at point: NSPoint) -> ItemHit {
        guard let index = pageLayout.item(at: point), items.indices.contains(index) else { return .background }
        let id = items[index].id
        if let view = itemViews[id], let box = view.checkBoxFrame, box.contains(view.convert(point, from: documentView)) { return .item(id, .checkBox) }
        return .item(id, .icon)
    }

    func frame(of stop: ItemStop) -> NSRect? {
        switch stop {
        case .item(let id):
            guard let index = indexByID[id], pageLayout.frames.indices.contains(index) else { return nil }
            return pageLayout.frames[index]
        case .groupHeader(let sectionID):
            guard let index = timeline.sections.firstIndex(where: { $0.id == sectionID }), pageLayout.sections.indices.contains(index) else { return nil }
            return pageLayout.sections[index].headerFrame
        }
    }

    func iconFrame(of id: ItemID) -> NSRect? {
        frame(of: .item(id))
    }

    func items(intersecting rect: NSRect) -> [ItemID] {
        pageLayout.items(intersecting: rect).compactMap { items.indices.contains($0) ? items[$0].id : nil }
    }

    func stop(from current: ItemStop?, move: ItemMove) -> ItemStop? {
        let start = current?.itemID.flatMap { indexByID[$0] }
        let page = max(1, browserScrollView.contentView.bounds.height - rowHeight)
        guard let index = pageLayout.item(from: start, move: move, pageHeight: page), items.indices.contains(index) else { return nil }
        return .item(items[index].id)
    }

    func scroll(toVisible stop: ItemStop, position: ScrollPosition) {
        guard let frame = frame(of: stop) else { return }
        reveal(frame: frame, position: position)
    }

    func selectionDidChange() {
        refreshStates()
        postFocusIfNeeded()
        postSelectionChangeIfNeeded()
    }

    /// The selection the last selected-children notification reported.
    private var lastPostedSelection: Set<ItemID>?

    /// The container reports every change of the Model's selection (A11Y-G024).
    private func postSelectionChangeIfNeeded() {
        guard let context else { return }
        let selected = context.tab.selection.selectedIDs
        guard let previous = lastPostedSelection else {
            lastPostedSelection = selected
            return
        }
        guard previous != selected else { return }
        lastPostedSelection = selected
        context.postAccessibilityNotification(.selectedChildrenChanged, for: documentView)
    }

    /// The items in timeline order (⇧-ranges follow the timeline, not the snapshot).
    var displayOrder: [ItemID]? { items.map(\.id) }

    private func postFocusIfNeeded() {
        guard let context, let focused = context.tab.selection.focusedID, focused != lastPostedFocus,
              documentView.window?.firstResponder === documentView else { return }
        lastPostedFocus = focused
        if let element = accessibility.postFocusChanged(to: focused) {
            context.postAccessibilityNotification(.focusedUIElementChanged, for: element, posts: false)
        }
    }

    // MARK: Scrolling

    var visibleItemIDs: [ItemID] { items(intersecting: documentView.visibleRect) }

    var prefetchItemIDs: [ItemID] {
        let visible = documentView.visibleRect
        return items(intersecting: visible.insetBy(dx: 0, dy: -visible.height))
    }

    var scrollAnchor: NavigationHistory.ScrollAnchor? {
        let visible = documentView.visibleRect
        guard let index = pageLayout.items(intersecting: visible).first, items.indices.contains(index) else { return nil }
        return NavigationHistory.ScrollAnchor(itemID: items[index].id, offset: Double(pageLayout.frames[index].minY - visible.minY))
    }

    func restoreScroll(_ anchor: NavigationHistory.ScrollAnchor) {
        guard let index = indexByID[anchor.itemID], pageLayout.frames.indices.contains(index) else { return }
        scroll(to: NSPoint(x: 0, y: pageLayout.frames[index].minY - CGFloat(anchor.offset)))
    }

    func reveal(_ ids: [ItemID], position: ScrollPosition) {
        guard let frame = ids.compactMap({ indexByID[$0] }).min().map({ pageLayout.frames[$0] }) else { return }
        reveal(frame: frame, position: position)
    }

    /// Scrolls a frame into view below the sticky header.
    func reveal(frame: NSRect, position: ScrollPosition) {
        let visible = browserScrollView.contentView.documentVisibleRect
        let header = pageLayout.metrics.headerHeight
        switch position {
        case .minimal:
            if frame.minY < visible.minY + header {
                scroll(to: NSPoint(x: 0, y: frame.minY - header - pageLayout.metrics.spacing))
            } else if frame.maxY > visible.maxY {
                scroll(to: NSPoint(x: 0, y: frame.maxY + pageLayout.metrics.spacing - visible.height))
            }
        case .centered:
            scroll(to: NSPoint(x: 0, y: frame.midY - visible.height / 2))
        case .top:
            scroll(to: NSPoint(x: 0, y: frame.minY - header))
        }
    }

    /// Scrolls the clip view to an origin, clamped to the content.
    func scroll(to origin: NSPoint) {
        let clip = browserScrollView.contentView
        let y = min(max(0, origin.y), max(0, documentView.frame.height - clip.bounds.height))
        guard abs(clip.bounds.minY - y) > 0.25 else { return }
        clip.scroll(to: NSPoint(x: 0, y: y))
        browserScrollView.reflectScrolledClipView(clip)
    }

    // MARK: Rename, images

    func renameHost(for id: ItemID) -> (any RenameEditorHost)? {
        reveal([id], position: .minimal)
        syncViews()
        return itemViews[id]
    }

    func sizeColumnsToFit() {}

    func iconImage(of id: ItemID) -> NSImage? {
        guard let view = itemViews[id], let image = view.displayedImage else { return nil }
        return NSImage(cgImage: image, size: view.bounds.size)
    }

    func isNameTruncated(_ id: ItemID) -> Bool { false }

    func setEmptyStateAccessibility(label: String?, value: String?) {
        accessibility.emptyStateLabel = label
        accessibility.emptyStateValue = value
    }

    func setEmptyStateAccessibility(label: String?, value: String?, isBusy: Bool) {
        accessibility.emptyStateIsBusy = isBusy
        setEmptyStateAccessibility(label: label, value: value)
    }

    // MARK: Accessibility (A11Y-G005)

    var accessibilityHeadings: [BrowserAccessibilityHeading] {
        timeline.sections.filter { !$0.title.isEmpty }.map { section in
            let id = section.id
            return BrowserAccessibilityHeading(id: "gallery." + id, label: section.title) { [weak self] in
                guard let self, let header = self.headerViews[id] else { return nil }
                self.scroll(toSection: id)
                return header
            }
        }
    }

    func accessibilityElement(for id: ItemID) -> (any NSAccessibilityElementProtocol)? {
        AccessibilityElementConformance.element(accessibility.element(for: id))
    }

    /// The position of an item in timeline order.
    func index(of id: ItemID) -> Int? { indexByID[id] }

    /// The section index of an item position.
    func sectionIndex(ofItemAt index: Int) -> Int? {
        pageLayout.sectionOfItem.indices.contains(index) ? pageLayout.sectionOfItem[index] : nil
    }

    /// "Photo, IMG_4211.HEIC, taken 3 March 2026 at 10:14, 4032 × 3024" (A11Y-G005).
    func accessibilityLabel(of item: FileItem) -> String {
        guard let context else { return item.displayName }
        let name = context.nameFormatter.displayName(for: item)
        var parts = [Self.isVideo(item) ? loc("gallery.item.video") : loc("gallery.item.photo"), name]
        // The picture's own description (A11Y-G122): "Photo, IMG_4211.HEIC, “Two people on a beach”".
        if let description = imageDescriptions[item.id] { parts.append(loc("gallery.item.description \(description)")) }
        if let date = GalleryModel.timelineDate(of: item) {
            let locale = LocalizationOverride.formattingLocale
            let day = date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale))
            let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
            parts.append(loc("gallery.item.taken \(day) \(time)"))
        }
        if let dimensions = dimensionsText(of: item) { parts.append(dimensions) }
        var states: [String] = []
        if context.isCut(item) { states.append(loc("gallery.item.cut")) }
        if item.flags.contains(.hidden) { states.append(loc("gallery.item.hidden")) }
        return (parts + states).joined(separator: ", ")
    }

    // MARK: Image descriptions (A11Y-G122)

    /// Reads the description of a picture whose thumbnail is shown: the embedded accessibility
    /// caption, then the IPTC/XMP description or title, then the Finder comment. Metadata only,
    /// once per item, on a private queue. A picture that is only in the cloud is not downloaded for
    /// it (DEV-067).
    func requestImageDescription(of item: FileItem) {
        guard !Self.isVideo(item), item.cloudStatus != .cloudOnly, !item.flags.contains(.dataless),
              describedItems.insert(item.id).inserted else { return }
        let url = item.url
        let id = item.id
        Task { [weak self] in
            let text = await Self.readImageDescription(url)
            guard let self, let text else { return }
            self.imageDescriptions[id] = text
            self.accessibility.labelDidChange(of: id)
        }
    }

    /// The description text of an image file, read off the main actor.
    nonisolated static func readImageDescription(_ url: URL) async -> String? {
        await withCheckedContinuation { continuation in
            descriptionQueue.async {
                let description = withIOPolicy(.doNotMaterialize) { ImageDescription.read(url: url) }
                let text = description?.text.trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: text?.isEmpty == false ? text : nil)
            }
        }
    }

    /// The queue that reads image metadata (blocking file I/O never runs on the cooperative pool).
    nonisolated static let descriptionQueue = DispatchQueue(label: "de.macexplorer.browser.imageDescriptions", qos: .utility)

    /// The description read for a picture (tests).
    func imageDescription(of id: ItemID) -> String? { imageDescriptions[id] }

    /// The A11Y-G002 descriptor (help, identifiers, Voice Control names, custom content).
    func accessibilityDescriptor(for item: FileItem) -> AXItemDescriptor? {
        guard let context else { return nil }
        let verbosity = ItemSpeechFormatter.Verbosity(rawValue: context.setting(AppSettings.Keys.accessibilityItemDescriptions).rawValue) ?? .standard
        return AXItemDescriptor(item: item, speech: context.speechContext(for: item), verbosity: verbosity, surface: .standalone,
                                returnKeyRenames: context.setting(AppSettings.Keys.keyboardReturnKeyRenames))
    }

    /// The item commands as custom actions (A11Y-G008).
    func accessibilityActions(for item: FileItem) -> (actions: [NSAccessibilityCustomAction], source: AnyObject)? {
        guard let context else { return nil }
        let source = DispatcherCommandSource(app: context.app, context: context.app.dispatcher.contextMenuContext(
            tab: context.tab, targetKind: context.menus.targetKind(for: [item]), clickedItem: item))
        let actionContext = AXItemActions.Context(
            isFolder: false, targetCount: context.tab.selection.isSelected(item.id) ? context.tab.selection.count : 1,
            clipboardHasFiles: context.app.clipboard.canPaste, showsEnclosingFolder: true, offersPinning: false
        )
        return (AXItemActions.makeCustomActions(for: actionContext, commands: source), source)
    }

    /// AXPress: opens the item (PANE-067).
    func accessibilityOpen(_ id: ItemID) -> Bool {
        guard let context, context.tab.contents.item(withID: id) != nil else { return false }
        context.selection.open(id, modifiers: [])
        return true
    }

    /// AXShowMenu: the item's context menu (§5.27).
    func accessibilityShowMenu(for id: ItemID) -> Bool {
        guard let context, context.tab.contents.item(withID: id) != nil else { return false }
        if !context.tab.selection.isSelected(id) { context.tab.selection.select(id) }
        context.tab.selection.moveFocus(to: id, selects: false)
        context.menus.presentForFocusedItem(modifiers: [])
        return true
    }
}

/// The Gallery's container: the bar at the top, the grid below and the scrubber over the grid's
/// trailing edge (leading in right-to-left layouts).
@MainActor
final class GalleryContainerView: NSView {
    weak var bar: GalleryBarView?
    weak var scrollView: NSScrollView?
    weak var scrubber: GalleryScrubberView?
    /// Called after every layout pass (the grid follows the width).
    var onLayout: (@MainActor () -> Void)?

    nonisolated override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let barHeight = bar?.preferredHeight ?? 0
        bar?.frame = NSRect(x: 0, y: 0, width: bounds.width, height: barHeight)
        let area = NSRect(x: 0, y: barHeight, width: bounds.width, height: max(0, bounds.height - barHeight))
        if scrollView?.frame != area { scrollView?.frame = area }
        let width = GalleryScrubberView.width
        let isRTL = userInterfaceLayoutDirection == .rightToLeft
        scrubber?.frame = NSRect(x: isRTL ? 2 : bounds.width - width - 2, y: area.minY + 4, width: width, height: max(0, area.height - 8))
        onLayout?()
    }
}

/// The Gallery's timeline with everything the grid derives from it: the items in timeline order,
/// their positions, the sections' item ranges and every item's aspect ratio. Pure: large
/// collections prepare it off the main actor (PANE-066, VIEWS-G222).
nonisolated struct PreparedTimeline: Sendable {
    /// What a timeline is prepared from (captured on the main actor).
    struct Input: Sendable {
        var snapshot: ContentsSnapshot
        var sort: AppSettings.GallerySort
        var filter: URL?
        var locale: Locale
        /// The values the metadata scheduler loaded (dimensions).
        var loadedValues: ExtendedValueCache?
        /// The aspect ratios of thumbnails loaded so far.
        var measured: [ItemID: CGFloat]
    }

    let timeline: GalleryTimeline
    let items: [FileItem]
    let indexByID: [ItemID: Int]
    let sectionItemRanges: [Range<Int>]
    let aspectRatios: [CGFloat]

    init(_ input: Input) {
        let snapshot = input.snapshot
        var snapshotItems: [FileItem] = []
        snapshotItems.reserveCapacity(snapshot.count)
        for row in 0..<snapshot.count { snapshotItems.append(snapshot[row]) }
        let timeline = GalleryModel.timeline(for: snapshotItems, sort: input.sort, filter: input.filter, calendar: GalleryViewController.calendar,
                                             locale: input.locale)
        var byID: [ItemID: FileItem] = [:]
        byID.reserveCapacity(snapshotItems.count)
        for item in snapshotItems { byID[item.id] = item }
        let items = timeline.itemIDs.compactMap { byID[$0] }
        var indexByID: [ItemID: Int] = [:]
        indexByID.reserveCapacity(items.count)
        for (index, item) in items.enumerated() where indexByID[item.id] == nil { indexByID[item.id] = index }
        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(timeline.sections.count)
        var position = 0
        let allPresent = items.count == timeline.itemIDs.count
        for section in timeline.sections {
            let count = allPresent ? section.itemIDs.count : section.itemIDs.reduce(0) { $0 + (byID[$1] == nil ? 0 : 1) }
            ranges.append(position..<(position + count))
            position += count
        }
        self.timeline = timeline
        self.items = items
        self.indexByID = indexByID
        sectionItemRanges = ranges
        aspectRatios = items.map { item in
            if let measured = input.measured[item.id] { return measured }
            return Self.aspectRatio(of: item, dimensions: Self.dimensions(of: item, loaded: input.loadedValues))
        }
    }

    /// The loaded dimensions of an item, else its own (search results carry Spotlight's).
    static func dimensions(of item: FileItem, loaded: ExtendedValueCache?) -> PropertyValue? {
        if let value = loaded?.value(of: item.id, key: .dimensions), !value.isNone { return value }
        if let own = item.extra[.dimensions], !own.isNone { return own }
        return nil
    }

    /// The aspect ratio of an item from its dimensions, else 16:9 for videos and 4:3 for pictures.
    static func aspectRatio(of item: FileItem, dimensions: PropertyValue?) -> CGFloat {
        if case .dimensions(let width, let height)? = dimensions, width > 0, height > 0 { return CGFloat(width) / CGFloat(height) }
        return GalleryViewController.isVideo(item) ? 16.0 / 9.0 : 4.0 / 3.0
    }
}
