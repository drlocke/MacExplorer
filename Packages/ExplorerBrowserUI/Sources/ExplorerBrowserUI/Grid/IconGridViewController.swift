import AppKit
import CoreText
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// One section of a collection layout: a group of the snapshot (VIEW-051) or all items.
struct GridSectionModel: Hashable {
    /// The group, `nil` when not grouped.
    var group: ContentsGroup?
    /// The snapshot rows of the section.
    var rows: Range<Int>
    /// The group is collapsed: its items are not shown (VIEW-052).
    var isCollapsed: Bool

    /// The items shown.
    var displayedCount: Int { isCollapsed ? 0 : rows.count }
    /// The group's identity.
    var groupID: String? { group?.id }

    /// The sections of a snapshot.
    static func sections(for snapshot: ContentsSnapshot, collapsedGroups: Set<String>) -> [GridSectionModel] {
        guard !snapshot.groups.isEmpty else { return [GridSectionModel(group: nil, rows: 0..<snapshot.count, isCollapsed: false)] }
        return snapshot.groups.map { GridSectionModel(group: $0, rows: $0.rows, isCollapsed: collapsedGroups.contains($0.id)) }
    }
}

/// The drop-target highlight of a collection layout (VIEW-145).
enum GridDropHighlight: Equatable {
    /// A folder or application item.
    case item(ItemID)
    /// The whole view (the tab's folder receives the drop).
    case background
}

/// The collection-view layouts of the content area (VIEW-001 … VIEW-009, VIEW-011, VIEW-014,
/// VIEW-057, VIEWS-G242, VIEWS-G244 … VIEWS-G246, A11Y-G005): Extra large, Large, Medium and Small
/// icons with continuous zoom between 16 and 256 pt, List (column-major, horizontal scrolling),
/// Tiles and Content, on one `NSCollectionView` with ``ItemGridLayout`` and reused item views.
///
/// Every layout renders the tab's ``ContentsSnapshot`` (the same snapshot as Details, VIEW-001):
/// groups become sections with collapsible headers (List starts a column per group); collapsed
/// groups contribute no items. Selection, hover, focus ring, drop highlight and check boxes are
/// drawn from the Model's ``SelectionModel`` (AppKit's collection selection is off), so a
/// 100 000-item Select All touches only the visible items. The shared controllers of
/// ``BrowserContext`` — selection clicks and keys, type-ahead, rename, context menus, drag and
/// drop, info tips — work through the ``ItemSurface`` geometry of ``GridGeometry``.
@MainActor
final class IconGridViewController: NSViewController, BrowserLayout, ItemSurface {
    /// The layout family (icons, List, Tiles or Content).
    let family: BrowserLayoutFamily
    /// The collection view.
    let collectionView = ItemCollectionView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    /// The collection layout.
    let gridLayout = ItemGridLayout()
    private let browserScrollView = BrowserScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    /// The context while attached.
    private(set) weak var context: BrowserContext?
    /// The presentation of the current settings.
    private(set) var presentation: GridPresentation
    /// The sections shown.
    private(set) var sections: [GridSectionModel] = []
    /// The snapshot shown (kept while a rename waits for a reload).
    private(set) var snapshot = ContentsSnapshot.empty
    /// The accessibility of the items (A11Y-G005).
    private(set) lazy var accessibility = GridAccessibility(controller: self)
    /// ⌘-scroll and pinch zoom (VIEW-011).
    private(set) lazy var zoomGestures = ZoomController { [weak self] direction, anchor in
        self?.context?.host?.zoom(direction, anchor: anchor)
    }
    /// The focused group header.
    var focusedGroupID: String? {
        didSet { if focusedGroupID != oldValue { updateGroupFocus(old: oldValue) } }
    }
    /// Whether the keyboard focus ring is shown (the last interaction was the keyboard).
    var showsKeyboardFocus = false {
        didSet { if showsKeyboardFocus != oldValue { refreshVisibleItems() } }
    }
    /// The item under the pointer (VIEW-143).
    private(set) var hoveredItem: ItemID?
    /// The drop-target highlight (VIEW-145).
    private(set) var dropTarget: GridDropHighlight?
    /// The number of full reloads (tests: incremental updates avoid them).
    private(set) var reloadCount = 0
    /// The number of incremental updates.
    private(set) var incrementalUpdateCount = 0
    /// The items the last incremental update inserted with the animation (tests).
    private(set) var lastInsertedIDs: Set<ItemID> = []
    /// The plate behind labels on custom backgrounds (VIEWS-G246).
    private(set) var labelPlate: NSColor?
    /// The background view of a picture background.
    private(set) var backgroundView: GridBackgroundView?

    private var pendingReload = false
    private var pendingZoomAnchor: (id: ItemID, fraction: CGPoint, offset: CGPoint)?
    private var lastPostedFocus: ItemID?
    private var notificationTokens: [any NSObjectProtocol] = []
    private var listTextWidths: [CGFloat] = []
    /// Whether the List widths are measured (large folders show estimates until the background
    /// measurement arrives).
    private(set) var listWidthsAreExact = true
    private var listWidthsKey: ListWidthsKey?
    private var listWidthTask: Task<Void, Never>?
    private var pictureTask: Task<Void, Never>?
    private var pictureBookmark: StoredBookmark?
    private var pictureAverage: NSColor?
    private var toolTipWork: Task<Void, Never>?
    /// The snippet extractions of visible Content rows (SRCH-024).
    var snippetTasks: [ItemID: Task<Void, Never>] = [:]
    /// The snippets the visible rows received, by item, for the query they were made for.
    var resolvedSnippets: [ItemID: ResolvedSnippet] = [:]
    /// The query ``resolvedSnippets`` belong to.
    var snippetQuery: String?
    private var imageProviderCache: (base: ObjectIdentifier?, previews: ObjectIdentifier?, volume: VolumeInfo?, provider: (any ItemImageProviding)?)?

    private struct ListWidthsKey: Equatable {
        var generation: Int
        var count: Int
        var fontSize: CGFloat
        var showsExtensions: Bool
    }

    /// The folders up to this size measure List widths synchronously; larger ones in the background.
    static let synchronousMeasureLimit = 3_000

    /// A controller for a layout family.
    init(family: BrowserLayoutFamily) {
        self.family = family
        let preset = ViewSettings.Preset(layout: family.defaultLayout, sort: [ExplorerCore.SortDescriptor(key: .name)], columns: [ColumnSetting(.name, width: 280)])
        presentation = GridPresentation.make(layout: family.defaultLayout, view: ViewSettings(template: .generalItems, folderTypeSource: .fixed, preset: preset),
                                             settings: AppSettings(), typography: Typography(), showsThumbnails: nil, showsFolderPreviews: nil)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
        listWidthTask?.cancel()
        pictureTask?.cancel()
        toolTipWork?.cancel()
        for task in snippetTasks.values { task.cancel() }
    }

    // MARK: BrowserLayout

    var viewController: NSViewController { self }
    var surface: any ItemSurface { self }
    var initialFirstResponder: NSView { collectionView }
    var scrollView: NSScrollView { browserScrollView }
    var itemView: NSView { collectionView }
    var contentInsetsForOverlays: NSEdgeInsets { NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) }

    /// List scrolls horizontally (VIEW-006).
    var scrollsHorizontally: Bool { presentation.style == .list }

    /// Grids and List move the focus with ⌥← / ⌥→; Content rows only move up and down.
    var optionArrowsMoveFocusHorizontally: Bool { presentation.style != .content }

    /// This Mac in the provider's order: ⇧-ranges follow the displayed order (DEV-001).
    var displayOrder: [ItemID]? {
        guard let context, ProviderOrder.applies(to: context.tab) else { return nil }
        return snapshot.itemIDs
    }

    override func loadView() {
        collectionView.controller = self
        // The item container's identifier (A11Y-G001), the same in every language.
        collectionView.setAccessibilityIdentifier(AccessibilityIdentifier.fileList)
        collectionView.collectionViewLayout = gridLayout
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.isSelectable = false
        collectionView.allowsMultipleSelection = false
        collectionView.allowsEmptySelection = true
        collectionView.focusRingType = .none
        collectionView.backgroundColors = [Theme.contentBackground]
        collectionView.registerForDraggedTypes(DragPasteboard.registeredTypes)
        collectionView.setDraggingSourceOperationMask(.every, forLocal: true)
        for style in [GridStyle.icons(labelOnRight: false), .icons(labelOnRight: true), .smallIcons, .list, .tiles, .content] {
            collectionView.register(GridItem.self, forItemWithIdentifier: style.reuseIdentifier)
        }
        collectionView.register(GridHeaderView.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, withIdentifier: Self.headerIdentifier)
        browserScrollView.documentView = collectionView
        browserScrollView.hasVerticalScroller = true
        browserScrollView.hasHorizontalScroller = false
        browserScrollView.autohidesScrollers = true
        browserScrollView.borderType = .noBorder
        browserScrollView.drawsBackground = true
        browserScrollView.backgroundColor = Theme.contentBackground
        browserScrollView.automaticallyAdjustsContentInsets = false
        browserScrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        view = browserScrollView
        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main,
                                                     using: Self.deliver { [weak self] in self?.windowKeyStateDidChange() }))
        notificationTokens.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main,
                                                     using: Self.deliver { [weak self] in self?.windowKeyStateDidChange() }))
        browserScrollView.contentView.postsBoundsChangedNotifications = true
        notificationTokens.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: browserScrollView.contentView, queue: .main,
                                                     using: Self.deliver { [weak self] in self?.scheduleToolTipUpdate() }))
        notificationTokens.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: browserScrollView.contentView, queue: .main,
                                                     using: Self.deliver { [weak self] in self?.viewportDidResize() }))
        browserScrollView.contentView.postsFrameChangedNotifications = true
    }

    /// The reuse identifier of group headers.
    static let headerIdentifier = NSUserInterfaceItemIdentifier("grid.header")

    /// Builds notification blocks in a nonisolated context (they run on the main queue).
    private nonisolated static func deliver(_ action: @escaping @MainActor @Sendable () -> Void) -> @Sendable (Notification) -> Void {
        { _ in MainActor.assumeIsolated { action() } }
    }

    func attach(to context: BrowserContext) {
        loadViewIfNeeded()
        self.context = context
        applyPresentation()
        reloadAll()
    }

    func detach() {
        listWidthTask?.cancel()
        pictureTask?.cancel()
        toolTipWork?.cancel()
        cancelSnippets()
        // The items' icon and thumbnail loads stop with the layout (their tasks keep the views alive).
        for case let item as GridItem in collectionView.visibleItems() {
            item.itemView.iconView.clear()
        }
        context = nil
    }

    // MARK: Settings

    func viewSettingsDidChange() {
        guard let context else { return }
        let previousPresentation = presentation
        let previousCollapsed = Set(sections.filter(\.isCollapsed).compactMap(\.groupID))
        applyPresentation()
        let collapsedChanged = context.tab.contents.collapsedGroups.intersection(Set(sections.compactMap(\.groupID))) != previousCollapsed
        if presentation.style != previousPresentation.style {
            reloadAll()
        } else if collapsedChanged {
            let toggled = previousCollapsed.symmetricDifference(context.tab.contents.collapsedGroups)
            reloadAll()
            for groupID in toggled { accessibility.postGroupToggled(groupID) }
        } else if presentation != previousPresentation {
            gridLayout.invalidateGeometry()
            refreshVisibleItems(reconfigure: true)
            accessibility.appearanceDidChange()
        } else {
            refreshVisibleItems(reconfigure: true)
            accessibility.appearanceDidChange()
        }
        applyPendingZoomAnchor()
    }

    private func applyPresentation() {
        guard let context else { return }
        let tab = context.tab
        let view = tab.viewSettings
        let layout = BrowserLayoutFamily(view.layout) == family ? view.layout : family.defaultLayout
        var effective = view
        if effective.layout != layout { effective.setLayout(layout) }
        // The resolver's thumbnail flags describe the layout the folder was resolved with; a later
        // layout change keeps them, so the parts are combined here: the per-folder "Show icon
        // preview", the global veto (VIEW-100) and the volume policy (VIEWS-G243, VIEWS-G273).
        let policy = context.app.volumePolicy.policy(for: tab.location)
        let alwaysIcons = context.setting(AppSettings.Keys.viewAlwaysShowIcons)
        let thumbnails = effective.showIconPreview && !alwaysIcons && policy.showsThumbnails
        let folderPreviews = context.setting(AppSettings.Keys.viewIconsFolderContentPreviews) && !alwaysIcons && policy.showsFolderPreviews
        presentation = GridPresentation.make(layout: layout, view: effective, settings: context.settings, typography: context.environment.typography,
                                             showsThumbnails: thumbnails, showsFolderPreviews: folderPreviews, showsSnippets: searchShowsSnippets)
        // Tag dots cost a read per item: off on network and slow volumes by default (VIEWS-G273).
        presentation.showsTagDots = presentation.showsTagDots && policy.showsTagDots
        browserScrollView.hasHorizontalScroller = presentation.style == .list
        browserScrollView.hasVerticalScroller = presentation.style != .list
        gridLayout.metricsForWidth = { [presentation] width in presentation.metrics(forWidth: width) }
        gridLayout.fadesInsertions = !context.environment.accessibility.reducesMotion
        collectionView.setAccessibilityLabel(loc("grid.accessibility.label"))
        applyBackground()
        tab.metadata.setColumns(metadataKeys)
        if presentation.style == .list { updateListWidths() } else { gridLayout.itemWidths = nil }
    }

    /// The properties the visible items need (Tiles and Content lines, item info, VIEWS-G272).
    var metadataKeys: Set<PropertyKey> {
        var keys = Set<PropertyKey>()
        switch presentation.style {
        case .tiles:
            for family in PropertyCatalog.ItemFamily.allCases { keys.formUnion(PropertyCatalog.properties(for: family).tiles) }
            if !presentation.showsItemInfo { keys.remove(.itemCount) }
        case .content:
            for family in PropertyCatalog.ItemFamily.allCases {
                let properties = PropertyCatalog.properties(for: family)
                keys.formUnion(properties.contentLeft)
                keys.formUnion(properties.contentRight)
            }
        case .icons:
            if presentation.showsItemInfo {
                keys = [.dimensions, .duration]
                if countsFolderItems { keys.insert(.itemCount) }
            }
        case .smallIcons, .list:
            break
        }
        // Localized names, link targets (alias badges) and cloud status (badges) of the visible
        // items, as the Details name cell reads them.
        keys.formUnion([.name, .linkTarget, .cloudStatus])
        if presentation.showsTagDots { keys.insert(.tags) }
        return keys
    }

    // MARK: Background (VIEWS-G246)

    private func applyBackground() {
        guard let context else { return }
        let background: ViewSettings.Background = family == .icons ? context.tab.viewSettings.background : .default
        let increasesContrast = context.environment.accessibility.increasesContrast
        switch background {
        case .default:
            collectionView.backgroundColors = [Theme.contentBackground]
            browserScrollView.backgroundColor = Theme.contentBackground
            removeBackgroundView()
            labelPlate = nil
        case .color(let value):
            let color = GridBackground.color(value)
            collectionView.backgroundColors = [color]
            browserScrollView.backgroundColor = color
            removeBackgroundView()
            labelPlate = GridBackground.needsPlates(background: background, pictureAverage: nil, increasesContrast: increasesContrast,
                                                    appearance: collectionView.effectiveAppearance) ? GridBackground.plateColor : nil
        case .picture(let bookmark):
            collectionView.backgroundColors = [Theme.contentBackground]
            browserScrollView.backgroundColor = Theme.contentBackground
            let backgroundView = self.backgroundView ?? GridBackgroundView(frame: collectionView.bounds)
            if self.backgroundView == nil {
                self.backgroundView = backgroundView
                collectionView.backgroundView = backgroundView
                collectionView.backgroundViewScrollsWithContent = true
            }
            labelPlate = GridBackground.needsPlates(background: background, pictureAverage: pictureAverage, increasesContrast: increasesContrast,
                                                    appearance: collectionView.effectiveAppearance) ? GridBackground.plateColor : nil
            if pictureBookmark != bookmark { loadPicture(bookmark) }
        }
    }

    private func removeBackgroundView() {
        pictureTask?.cancel()
        pictureBookmark = nil
        pictureAverage = nil
        guard backgroundView != nil else { return }
        collectionView.backgroundView = nil
        backgroundView = nil
    }

    private func loadPicture(_ bookmark: StoredBookmark) {
        guard let context else { return }
        pictureBookmark = bookmark
        pictureTask?.cancel()
        let fileSystem = context.app.services.fileSystem
        let home = context.app.homeDirectory
        pictureTask = Task { [weak self] in
            let loaded = await GridBackground.loadPicture(bookmark, homeDirectory: home, fileSystem: fileSystem)
            guard !Task.isCancelled, let self, self.pictureBookmark == bookmark else { return }
            self.backgroundView?.picture = loaded.map { ($0.image, $0.size) }
            self.pictureAverage = loaded?.average.flatMap { NSColor(cgColor: $0) }
            self.applyBackground()
            self.refreshVisibleItems(reconfigure: true)
        }
    }

    /// The appearance changed (contrast of labels on custom backgrounds, VIEWS-G246).
    func appearanceDidChange() {
        applyBackground()
        refreshVisibleItems(reconfigure: true)
    }

    // MARK: Contents

    /// Rebuilds everything from the model (attach, layout switch, large changes).
    func reloadAll() {
        guard let context else { return }
        if context.rename.isEditing {
            pendingReload = true
            return
        }
        pendingReload = false
        syncSnippetPresentation()
        adopt(snapshot: ProviderOrder.snapshot(context.tab.contents.snapshot, for: context.tab), collapsedGroups: context.tab.contents.collapsedGroups)
        reloadCount += 1
        collectionView.reloadData()
        accessibility.contentsDidChange()
        updateExpandedItem()
        selectionDidChange()
        scheduleToolTipUpdate()
    }

    private func adopt(snapshot: ContentsSnapshot, collapsedGroups: Set<String>) {
        self.snapshot = snapshot
        sections = GridSectionModel.sections(for: snapshot, collapsedGroups: collapsedGroups)
        occurrences = nil
        if presentation.style == .list { updateListWidths() }
        gridLayout.sections = sectionSpecs
        gridLayout.invalidateGeometry()
    }

    /// The geometry's sections.
    private var sectionSpecs: [GridSectionSpec] {
        sections.map { section in
            GridSectionSpec(hasHeader: section.group != nil, itemCount: section.displayedCount, headerWidth: section.group.map(headerWidth(for:)) ?? 0)
        }
    }

    private func headerWidth(for group: ContentsGroup) -> CGFloat {
        guard let context else { return 120 }
        let font = context.environment.typography.font(.headline)
        return NameLabelLayout.measure(group.title, font: font as CTFont) + Metrics.minimumHitTarget + 24
    }

    /// Content rows of a search grow by the snippet line when the query searches contents
    /// (a new query or the highlighting setting can change it without a view-settings change).
    private func syncSnippetPresentation() {
        guard presentation.style == .content, searchShowsSnippets != presentation.showsSnippetLine else { return }
        applyPresentation()
        gridLayout.invalidateGeometry()
    }

    func contentsDidChange(_ change: ContentsChange) {
        guard let context else { return }
        syncSnippetPresentation()
        let current = ProviderOrder.snapshot(change.current, for: context.tab)
        if change.cause == .values, current.count == snapshot.count, current.order == snapshot.order, current.groups == snapshot.groups {
            // Loaded values of visible items: only their views change (VIEWS-G272).
            snapshot = current
            refreshItems(change.updatedIDs.isEmpty ? nil : change.updatedIDs)
            accessibility.appearanceDidChange()
            return
        }
        if context.rename.isEditing {
            pendingReload = true
            return
        }
        if current.count == snapshot.count, current.count <= Self.maximumComparedItems, current.groups == snapshot.groups, current.itemIDs == snapshot.itemIDs {
            // The same items in the same places (a re-arrangement that changed nothing visible):
            // the views refresh their values instead of a full reload.
            snapshot = current
            refreshItems(change.updatedIDs.isEmpty ? nil : change.updatedIDs)
            accessibility.contentsDidChange()
            return
        }
        let anchor = change.cause == .itemsChanged ? scrollAnchor : nil
        let previous = snapshot
        let animated = !change.isCatchUp && Motion.level(in: context.environment.accessibility) == .full && change.cause == .itemsChanged
        if !applyIncrementalUpdate(from: previous, to: current, change: change, animated: animated) {
            adopt(snapshot: current, collapsedGroups: context.tab.contents.collapsedGroups)
            reloadCount += 1
            collectionView.reloadData()
        }
        accessibility.contentsDidChange()
        if !change.updatedIDs.isEmpty { refreshItems(change.updatedIDs) }
        if let anchor, snapshot.contains(anchor.itemID) { restoreScroll(anchor) }
        updateExpandedItem()
        selectionDidChange()
        scheduleToolTipUpdate()
    }

    /// Inserts and removes items with the insert/remove animation when a change keeps the
    /// sections (groups) and the relative order inside each of them and touches at most 100
    /// items (VIEW-204; new drive tiles of This Mac fade in inside their group, DEV-007);
    /// returns `false` when a full reload is needed.
    private func applyIncrementalUpdate(from previous: ContentsSnapshot, to current: ContentsSnapshot, change: ContentsChange, animated: Bool) -> Bool {
        guard animated, previous.count > 0, let context else { return false }
        let collapsed = context.tab.contents.collapsedGroups
        var removed = Set<IndexPath>()
        var inserted = Set<IndexPath>()
        if previous.groups.isEmpty, current.groups.isEmpty, sections.count == 1 {
            guard previous.generation == change.previous.generation, previous.count == change.previous.count else { return false }
            // Ungrouped: the rows the change names (O(changes), however large the folder).
            guard let plan = RowChangePlan.flat(from: previous, to: current, change: change, limit: Motion.maximumAnimatedRowChanges),
                  plan.removed.count + plan.inserted.count <= Motion.maximumAnimatedRowChanges else { return false }
            removed = Set(plan.removed.map { IndexPath(item: $0, section: 0) })
            inserted = Set(plan.inserted.map { IndexPath(item: $0, section: 0) })
            return animateItemChanges(to: current, collapsed: collapsed, removed: removed, inserted: inserted)
        }
        // Groups: every row's identity is compared, so only small folders change in place.
        guard previous.count <= Self.maximumComparedItems, current.count <= Self.maximumComparedItems else { return false }
        let oldSections = GridSectionModel.sections(for: previous, collapsedGroups: collapsed)
        let newSections = GridSectionModel.sections(for: current, collapsedGroups: collapsed)
        // The same sections in the same order: only items inside them come and go.
        guard oldSections.count == sections.count, oldSections.count == newSections.count,
              zip(oldSections, newSections).allSatisfy({ $0.groupID == $1.groupID && $0.isCollapsed == $1.isCollapsed }) else { return false }
        for (section, (old, new)) in zip(oldSections, newSections).enumerated() where !old.isCollapsed {
            let oldIDs = old.rows.map { previous.id(atRow: $0) }
            let newIDs = new.rows.map { current.id(atRow: $0) }
            guard oldIDs != newIDs else { continue }
            let oldSet = Set(oldIDs), newSet = Set(newIDs)
            guard oldSet.count == oldIDs.count, newSet.count == newIDs.count,
                  oldIDs.filter(newSet.contains) == newIDs.filter(oldSet.contains) else { return false }
            for (index, id) in oldIDs.enumerated() where !newSet.contains(id) { removed.insert(IndexPath(item: index, section: section)) }
            for (index, id) in newIDs.enumerated() where !oldSet.contains(id) { inserted.insert(IndexPath(item: index, section: section)) }
            guard removed.count + inserted.count <= Motion.maximumAnimatedRowChanges else { return false }
        }
        return animateItemChanges(to: current, collapsed: collapsed, removed: removed, inserted: inserted)
    }

    /// The most items whose identities are compared one by one (the unchanged check and the
    /// grouped in-place update); larger folders reload the visible items (GATE-R1).
    static let maximumComparedItems = 2_000

    /// Removes and inserts items with the insert/remove animation and adopts the new snapshot.
    private func animateItemChanges(to current: ContentsSnapshot, collapsed: Set<String>, removed: Set<IndexPath>, inserted: Set<IndexPath>) -> Bool {
        guard !removed.isEmpty || !inserted.isEmpty else { return false }
        NSAnimationContext.runAnimationGroup { animation in
            animation.duration = Motion.duration(for: Motion.rowInsertRemove, level: .full)
            collectionView.animator().performBatchUpdates({
                self.adopt(snapshot: current, collapsedGroups: collapsed)
                if !removed.isEmpty { self.collectionView.deleteItems(at: removed) }
                if !inserted.isEmpty { self.collectionView.insertItems(at: inserted) }
            }, completionHandler: nil)
        }
        // The group headers show their new counts.
        for section in sections.indices {
            if let header = headerView(ofSection: section) { configureHeader(header, section: section) }
        }
        incrementalUpdateCount += 1
        lastInsertedIDs = Set(inserted.compactMap { itemID(at: GridPosition(section: $0.section, item: $0.item)) })
        return true
    }

    /// Continues a reload that waited for the rename editor to close.
    func renameDidEnd() {
        if pendingReload {
            reloadAll()
        } else {
            updateExpandedItem()
        }
    }

    func invalidateAppearance(of ids: Set<ItemID>) {
        refreshItems(ids)
        accessibility.appearanceDidChange()
    }

    // MARK: Positions

    private var occurrences: [ItemID: [Int]]?

    /// Whether the items are grouped.
    var isGrouped: Bool { sections.first?.group != nil }

    /// The section indices.
    var sectionIndices: Range<Int> { sections.indices }

    /// The group identities in order.
    var groupIDs: [String] { sections.compactMap(\.groupID) }

    /// The group of a section.
    func groupID(ofSection section: Int) -> String? {
        sections.indices.contains(section) ? sections[section].groupID : nil
    }

    /// The section of a group.
    func section(ofGroup groupID: String) -> Int? {
        sections.firstIndex { $0.groupID == groupID }
    }

    /// The group with an identity.
    func group(withID groupID: String) -> ContentsGroup? {
        sections.first { $0.groupID == groupID }?.group
    }

    /// The items shown in a section.
    func displayedCount(ofSection section: Int) -> Int {
        sections.indices.contains(section) ? sections[section].displayedCount : 0
    }

    /// The snapshot row of a position.
    func snapshotRow(at position: GridPosition) -> Int? {
        guard sections.indices.contains(position.section), position.item >= 0, position.item < sections[position.section].displayedCount else { return nil }
        let row = sections[position.section].rows.lowerBound + position.item
        return row < snapshot.count ? row : nil
    }

    /// The item at a position.
    func item(at position: GridPosition) -> FileItem? {
        snapshotRow(at: position).map { snapshot[$0] }
    }

    /// The identity at a position (read from the table without building the item: the first
    /// accessibility children of 100 000 items ask for every identity, GATE-R1).
    func itemID(at position: GridPosition) -> ItemID? {
        snapshotRow(at: position).map { snapshot.id(atRow: $0) }
    }

    /// Calls `body` with the index and identity of every item a section shows, in order. The
    /// first accessibility children of a 100 000-item folder read every identity; reading the
    /// section and the snapshot once instead of per position keeps that call short (A11Y-G005).
    func forEachShownItemID(inSection section: Int, _ body: (_ index: Int, _ id: ItemID) -> Void) {
        guard sections.indices.contains(section) else { return }
        let model = sections[section]
        guard model.displayedCount > 0 else { return }
        let snapshot = self.snapshot
        let rows = model.rows.clamped(to: 0..<snapshot.count)
        var index = 0
        for row in rows {
            body(index, snapshot.id(atRow: row))
            index += 1
        }
    }

    /// The first shown position of an item (`nil` when filtered out or in a collapsed group).
    func position(of id: ItemID) -> GridPosition? {
        guard let row = snapshot.row(of: id) else { return nil }
        guard isGrouped else { return sections.isEmpty ? nil : GridPosition(section: 0, item: row) }
        if let section = section(containingRow: row), !sections[section].isCollapsed {
            return GridPosition(section: section, item: row - sections[section].rows.lowerBound)
        }
        // A multi-valued group key shows the item in several groups; find a shown occurrence.
        if occurrences == nil {
            var map: [ItemID: [Int]] = [:]
            for row in 0..<snapshot.count { map[snapshot[row].id, default: []].append(row) }
            occurrences = map.filter { $0.value.count > 1 }
        }
        for row in occurrences?[id] ?? [] {
            if let section = section(containingRow: row), !sections[section].isCollapsed {
                return GridPosition(section: section, item: row - sections[section].rows.lowerBound)
            }
        }
        return nil
    }

    private func section(containingRow row: Int) -> Int? {
        var low = 0, high = sections.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let rows = sections[middle].rows
            if row < rows.lowerBound { high = middle - 1 } else if row >= rows.upperBound { low = middle + 1 } else { return middle }
        }
        return nil
    }

    /// The element keys of every shown item (accessibility cache pruning).
    func allElementKeys() -> [GridElementKey] {
        var keys: [GridElementKey] = []
        keys.reserveCapacity(snapshot.count)
        for section in sections where section.displayedCount > 0 {
            for row in section.rows { keys.append(GridElementKey(groupID: section.groupID, itemID: snapshot[row].id)) }
        }
        return keys
    }

    /// The positions visible now.
    var visiblePositions: [GridPosition] {
        gridLayout.updateGeometryIfNeeded()
        return gridLayout.geometry.positions(intersecting: collectionView.visibleRect)
    }

    /// The sections whose headers are visible.
    var visibleHeaderSections: Set<Int> {
        Set(gridLayout.geometry.headers(intersecting: collectionView.visibleRect))
    }

    // MARK: Selection and visual state

    /// Whether the selection is drawn in the accent colour (first responder in the key window).
    var isEmphasized: Bool {
        guard let window = collectionView.window else { return false }
        return window.isKeyWindow && window.firstResponder === collectionView
    }

    func selectionDidChange() {
        updateExpandedItem()
        refreshVisibleItems()
        postFocusIfNeeded()
        postSelectionChangeIfNeeded()
    }

    /// The selection the last selected-children notification reported.
    private var lastPostedSelection: Set<ItemID>?

    /// AppKit's selection is off in the collection layouts, so the container reports every
    /// change of the Model's selection itself (A11Y-G024): `.selectedChildrenChanged`.
    private func postSelectionChangeIfNeeded() {
        guard let context else { return }
        let selected = context.tab.selection.selectedIDs
        guard let previous = lastPostedSelection else {
            lastPostedSelection = selected
            return
        }
        guard previous != selected else { return }
        lastPostedSelection = selected
        context.postAccessibilityNotification(.selectedChildrenChanged, for: collectionView)
    }

    /// The first responder changed: emphasis and the focus ring follow.
    func firstResponderDidChange() {
        refreshVisibleItems()
        postFocusIfNeeded()
    }

    /// The collection view moved to a window.
    func windowDidChange() {
        refreshVisibleItems()
    }

    private func windowKeyStateDidChange() {
        refreshVisibleItems()
    }

    private func postFocusIfNeeded() {
        guard let context, let focused = context.tab.selection.focusedID, focused != lastPostedFocus, collectionView.window?.firstResponder === collectionView else { return }
        lastPostedFocus = focused
        if let element = accessibility.postFocusChanged(to: focused) {
            context.postAccessibilityNotification(.focusedUIElementChanged, for: element, posts: false)
        }
    }

    private func updateGroupFocus(old: String?) {
        for groupID in [old, focusedGroupID].compactMap({ $0 }) {
            guard let section = section(ofGroup: groupID), let view = headerView(ofSection: section) else { continue }
            view.header.hasKeyboardFocus = groupID == focusedGroupID
        }
        if let focusedGroupID { accessibility.postHeaderFocusChanged(focusedGroupID) }
        refreshVisibleItems()
    }

    private func headerView(ofSection section: Int) -> GridHeaderView? {
        collectionView.supplementaryView(forElementKind: NSCollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section)) as? GridHeaderView
    }

    /// The visual state of an item view.
    func visualState(for item: FileItem) -> ItemVisualState {
        guard let context else { return ItemVisualState() }
        var state = ItemVisualState(item: item, isCut: context.isCut(item), showsHiddenItems: presentation.showsHiddenItems)
        state.isSelected = context.tab.selection.isSelected(item.id)
        state.isEmphasized = isEmphasized
        state.isHovered = hoveredItem == item.id
        state.isDropTarget = dropTarget == .item(item.id)
        // An item still being written is dimmed in List (another app's progress, MAC-G051) and
        // everywhere while MacExplorer's own transfer writes it (OPS-G005).
        if let progress = context.progress(of: item), !progress.isForeign || presentation.style == .list { state.isDimmed = true }
        return state
    }

    /// Whether the focus ring is drawn on an item (only after keyboard interaction, VIEW-144).
    func showsFocusRing(on id: ItemID) -> Bool {
        guard let context, showsKeyboardFocus, focusedGroupID == nil, context.tab.selection.focusedID == id else { return false }
        let differsFromSelection = !context.tab.selection.isSelected(id)
        return differsFromSelection || collectionView.window?.firstResponder === collectionView
    }

    /// Whether an item's check box is visible (VIEW-191).
    func checkBoxVisible(for id: ItemID, isSelected: Bool) -> Bool {
        guard presentation.showsCheckBoxes, let context else { return false }
        return CheckboxOverlay.isVisible(isHovered: hoveredItem == id, isSelected: isSelected, selectionIsEmpty: context.tab.selection.isEmpty)
    }

    /// Redraws the visible items; `reconfigure` rebuilds their content (settings changed).
    func refreshVisibleItems(reconfigure: Bool = false) {
        for item in collectionView.visibleItems() {
            guard let gridItem = item as? GridItem, let indexPath = collectionView.indexPath(for: item) else { continue }
            let position = GridPosition(section: indexPath.section, item: indexPath.item)
            refresh(gridItem.itemView, at: position, reconfigure: reconfigure)
        }
    }

    /// Reconfigures the visible views of some items (values loaded, cut state, badges).
    func refreshItems(_ ids: Set<ItemID>?) {
        for item in collectionView.visibleItems() {
            guard let gridItem = item as? GridItem, let indexPath = collectionView.indexPath(for: item) else { continue }
            let position = GridPosition(section: indexPath.section, item: indexPath.item)
            guard let id = itemID(at: position), ids?.contains(id) ?? true else { continue }
            refresh(gridItem.itemView, at: position, reconfigure: true)
        }
        scheduleToolTipUpdate()
    }

    /// Loads the icons of the visible items `matches` selects again (PANE-139: a folder
    /// picture changed; the folder preview provider asks for it with every load).
    func reloadIcons(where matches: (FileItem) -> Bool) {
        for item in collectionView.visibleItems() {
            guard let gridItem = item as? GridItem, let content = gridItem.itemView.iconView.content, matches(content.item) else { continue }
            gridItem.itemView.iconView.configure(content)
        }
    }

    /// Redraws the state (hover, drop target, selection) of some items' visible views.
    func refreshStates(of ids: Set<ItemID>) {
        guard !ids.isEmpty else { return }
        for item in collectionView.visibleItems() {
            guard let gridItem = item as? GridItem, let indexPath = collectionView.indexPath(for: item) else { continue }
            let position = GridPosition(section: indexPath.section, item: indexPath.item)
            guard let id = itemID(at: position), ids.contains(id) else { continue }
            refresh(gridItem.itemView, at: position, reconfigure: false)
        }
    }

    private func refresh(_ view: GridItemView, at position: GridPosition, reconfigure: Bool) {
        guard let item = item(at: position) else { return }
        let state = visualState(for: item)
        let needsIconCheckBox = presentation.showsCheckBoxes && !(presentation.style.isSingleLineRow || presentation.style == .content)
        let expectedCheck: MenuItemState.Check? = needsIconCheckBox ? (state.isSelected ? .on : .off) : nil
        let expectedCloudBadge = context?.showsCloudBadge(for: item, isHovered: state.isHovered) ?? true
        if reconfigure || view.configuration?.item != item || view.iconView.content?.checkbox != expectedCheck
            || view.configuration?.showsFullName != showsFullName(at: position) || view.iconView.content?.showsCloudBadge != expectedCloudBadge {
            configure(view, at: position)
        } else {
            view.update(state: state, showsFocusRing: showsFocusRing(on: item.id), checkBoxVisible: checkBoxVisible(for: item.id, isSelected: state.isSelected))
        }
    }

    /// Sets the item under the pointer (VIEW-143).
    func setHoveredItem(_ id: ItemID?) {
        guard id != hoveredItem else { return }
        let old = hoveredItem
        hoveredItem = id
        // Check boxes appear on hover only while nothing is selected (VIEW-191).
        refreshStates(of: Set([old, id].compactMap { $0 }))
    }

    /// Sets the drop-target highlight (VIEW-145).
    func setDropTarget(_ target: GridDropHighlight?) {
        collectionView.setBackgroundDropHighlight(target == .background)
        guard target != dropTarget else { return }
        var changed: Set<ItemID> = []
        if case .item(let id) = dropTarget { changed.insert(id) }
        if case .item(let id) = target { changed.insert(id) }
        dropTarget = target
        refreshStates(of: changed)
    }

    /// The item a drop at `point` goes onto (`nil` = empty space or between items).
    func dropItem(at point: NSPoint) -> FileItem? {
        guard case .item(let id, _) = hit(at: point) else { return nil }
        return context?.tab.contents.item(withID: id)
    }

    // MARK: Expanded label (VIEW-014)

    /// Whether the item at a position shows its full name.
    func showsFullName(at position: GridPosition) -> Bool {
        gridLayout.expandedItem?.indexPath == IndexPath(item: position.item, section: position.section)
    }

    /// Gives the only selected item (or the renamed one) of the icon layouts with the label below
    /// a frame tall enough for its full name, drawn above its neighbours.
    func updateExpandedItem() {
        guard let context, presentation.style.hasLabelBelow else {
            gridLayout.expandedItem = nil
            return
        }
        let selection = context.tab.selection
        let candidate = context.rename.itemID ?? (selection.count == 1 ? selection.selectedIDs.first : nil)
        guard let id = candidate, let position = position(of: id), let item = item(at: position) else {
            gridLayout.expandedItem = nil
            return
        }
        let height = fullNameHeight(of: item)
        let cellHeight = presentation.metrics.itemSize.height
        let renaming = context.rename.itemID == id
        let target = renaming ? height + presentation.nameLineHeight : height
        gridLayout.expandedItem = target > cellHeight + 0.5 ? (IndexPath(item: position.item, section: position.section), target) : nil
    }

    private func fullNameHeight(of item: FileItem) -> CGFloat {
        guard let context else { return 0 }
        let name = context.nameFormatter.displayName(for: item)
        let dots = presentation.showsTagDots && !item.tags.isEmpty ? Metrics.tagDotDiameter(forFontSize: presentation.nameFontSize) * 2 + 4 : 0
        let layout = NameLabelLayout.make(name, font: presentation.nameFont as CTFont, width: presentation.labelWidth, maximumLines: 0,
                                          truncation: presentation.truncation, firstLineIndent: dots, lineHeight: presentation.nameLineHeight)
        let info = presentation.showsItemInfo ? Typography.lineHeight(of: presentation.infoFont) : 0
        return (presentation.labelPadding + presentation.iconSize + 4 + layout.height + info + presentation.labelPadding).rounded(.up)
    }

    // MARK: List widths (VIEW-006)

    private func updateListWidths() {
        guard let context else { return }
        let key = ListWidthsKey(generation: snapshot.generation, count: snapshot.count, fontSize: presentation.nameFontSize,
                                showsExtensions: context.setting(AppSettings.Keys.viewShowFileNameExtensions))
        if key != listWidthsKey {
            listWidthsKey = key
            listWidthTask?.cancel()
            let formatter = context.nameFormatter
            let names = (0..<snapshot.count).map { formatter.displayName(for: snapshot[$0]) }
            let size = presentation.nameFontSize
            if names.count <= Self.synchronousMeasureLimit {
                let font = presentation.nameFont as CTFont
                listTextWidths = names.map { NameLabelLayout.measure($0, font: font) }
                listWidthsAreExact = true
            } else {
                listWidthsAreExact = false
                // Estimates first, exact widths from a background measurement (no main-thread stall).
                listTextWidths = names.map { CGFloat($0.count) * size * 0.56 }
                listWidthTask = Task { [weak self] in
                    let measured = await Self.measure(names, fontSize: size)
                    guard !Task.isCancelled, let self, let measured, self.listWidthsKey == key else { return }
                    let anchor = self.scrollAnchor
                    self.listTextWidths = measured
                    self.listWidthsAreExact = true
                    self.applyListWidths()
                    self.gridLayout.invalidateGeometry()
                    self.collectionView.layoutSubtreeIfNeeded()
                    if let anchor { self.restoreScroll(anchor) }
                }
            }
        }
        applyListWidths()
    }

    private nonisolated static func measure(_ names: [String], fontSize: CGFloat) async -> [CGFloat]? {
        let task = Task.detached(priority: .userInitiated) { () -> [CGFloat]? in
            let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil) ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
            var widths: [CGFloat] = []
            widths.reserveCapacity(names.count)
            for (index, name) in names.enumerated() {
                if index % 2_000 == 0, Task.isCancelled { return nil }
                widths.append(NameLabelLayout.measure(name, font: font))
            }
            return widths
        }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    private func applyListWidths() {
        let widths = listTextWidths
        let sections = self.sections
        let presentation = self.presentation
        let snapshot = self.snapshot
        gridLayout.itemWidths = { section in
            guard sections.indices.contains(section) else { return nil }
            let model = sections[section]
            guard model.displayedCount > 0 else { return [] }
            return model.rows.map { row in
                let text = row < widths.count ? widths[row] : 0
                return presentation.listItemWidth(textWidth: text, hasTags: row < snapshot.count && !snapshot[row].tags.isEmpty)
            }
        }
    }

    // MARK: Scroll state

    var visibleItemIDs: [ItemID] {
        ids(of: visiblePositions)
    }

    var prefetchItemIDs: [ItemID] {
        gridLayout.updateGeometryIfNeeded()
        let visible = collectionView.visibleRect
        let extended = scrollsHorizontally ? visible.insetBy(dx: -visible.width, dy: 0) : visible.insetBy(dx: 0, dy: -visible.height)
        return ids(of: gridLayout.geometry.positions(intersecting: extended))
    }

    private func ids(of positions: [GridPosition]) -> [ItemID] {
        var seen = Set<ItemID>()
        var result: [ItemID] = []
        for position in positions {
            if let id = itemID(at: position), seen.insert(id).inserted { result.append(id) }
        }
        return result
    }

    var scrollAnchor: NavigationHistory.ScrollAnchor? {
        let visible = collectionView.visibleRect
        guard let position = visiblePositions.first, let id = itemID(at: position), let frame = frame(atPosition: position) else { return nil }
        let offset = scrollsHorizontally ? frame.minX - visible.minX : frame.minY - visible.minY
        return NavigationHistory.ScrollAnchor(itemID: id, offset: Double(offset))
    }

    func restoreScroll(_ anchor: NavigationHistory.ScrollAnchor) {
        guard let position = position(of: anchor.itemID) else { return }
        collectionView.layoutSubtreeIfNeeded()
        guard let frame = frame(atPosition: position) else { return }
        // A position inside the leading inset shows the start: an anchor taken in another layout
        // (Details at its top has offset 0) does not carry this layout's inset, which must not
        // be scrolled away.
        let insets = gridLayout.geometry.metrics.insets
        if scrollsHorizontally {
            let x = frame.minX - CGFloat(anchor.offset)
            scroll(to: NSPoint(x: x <= insets.left ? 0 : x, y: 0))
        } else {
            let y = frame.minY - CGFloat(anchor.offset)
            scroll(to: NSPoint(x: 0, y: y <= insets.top ? 0 : y))
        }
    }

    func reveal(_ ids: [ItemID], position: ScrollPosition) {
        guard let first = ids.compactMap({ self.position(of: $0) }).min() else { return }
        reveal(first, position: position)
    }

    private func reveal(_ position: GridPosition, position scrollPosition: ScrollPosition) {
        collectionView.layoutSubtreeIfNeeded()
        guard let frame = frame(atPosition: position) else { return }
        reveal(frame: frame, position: scrollPosition)
    }

    /// Scrolls so that `frame` is visible (minimal, centred or at the top).
    func reveal(frame: NSRect, position: ScrollPosition) {
        let clip = browserScrollView.contentView
        let visible = clip.documentVisibleRect
        switch position {
        case .minimal:
            // The item's padding comes into view too, so the first and last items show the
            // content insets (and the last one clears the overlay scroller, A11Y-G103).
            let insets = gridLayout.geometry.metrics.insets
            var origin = visible.origin
            if scrollsHorizontally {
                if frame.minX < visible.minX {
                    origin.x = frame.minX - insets.left
                } else if frame.maxX > visible.maxX {
                    origin.x = frame.maxX + insets.right - visible.width
                }
            } else {
                if frame.minY < visible.minY {
                    origin.y = frame.minY - insets.top
                } else if frame.maxY > visible.maxY {
                    origin.y = frame.maxY + insets.bottom - visible.height
                }
            }
            guard origin != visible.origin else { return }
            scroll(to: origin)
        case .centered:
            if scrollsHorizontally { scroll(to: NSPoint(x: frame.midX - visible.width / 2, y: 0)) } else { scroll(to: NSPoint(x: 0, y: frame.midY - visible.height / 2)) }
        case .top:
            let insets = gridLayout.geometry.metrics.insets
            if scrollsHorizontally { scroll(to: NSPoint(x: frame.minX - insets.left, y: 0)) } else { scroll(to: NSPoint(x: 0, y: frame.minY - insets.top)) }
        }
    }

    /// Scrolls the clip view to an origin, clamped to the content.
    func scroll(to origin: NSPoint) {
        ensureDocumentSize()
        let clip = browserScrollView.contentView
        let content = collectionView.frame.size
        let x = min(max(0, origin.x), max(0, content.width - clip.bounds.width))
        let y = min(max(0, origin.y), max(0, content.height - clip.bounds.height))
        clip.scroll(to: NSPoint(x: x, y: y))
        browserScrollView.reflectScrolledClipView(clip)
    }

    /// Sizes the collection view to its content before a programmatic scroll (the collection
    /// view resizes itself only in its next layout pass).
    private func ensureDocumentSize() {
        gridLayout.updateGeometryIfNeeded()
        let content = gridLayout.collectionViewContentSize
        let clip = browserScrollView.contentView.bounds.size
        let target = NSSize(width: max(content.width, clip.width), height: max(content.height, clip.height))
        if collectionView.frame.size != target { collectionView.setFrameSize(target) }
    }

    private func viewportDidResize() {
        gridLayout.invalidateLayout()
        scheduleToolTipUpdate()
    }

    // MARK: Zoom (VIEW-011)

    func prepareForZoom(anchor: ZoomAnchor) {
        guard let context else { return }
        let visible = collectionView.visibleRect
        switch anchor {
        case .point(let point):
            let candidate = hit(at: point).itemID ?? nearestItem(to: point)
            guard let id = candidate, let position = position(of: id), let frame = frame(atPosition: position) else { return }
            pendingZoomAnchor = (id, CGPoint(x: (point.x - frame.minX) / max(1, frame.width), y: (point.y - frame.minY) / max(1, frame.height)),
                                 CGPoint(x: point.x - visible.minX, y: point.y - visible.minY))
        case .focusedItem:
            let focused = context.tab.selection.focusedID ?? context.tab.selection.selectedItems.first?.id
            let visibleIDs = Set(visibleItemIDs)
            let id = focused.flatMap { visibleIDs.contains($0) ? $0 : nil } ?? visibleItemIDs.first
            guard let id, let position = position(of: id), let frame = frame(atPosition: position) else { return }
            pendingZoomAnchor = (id, CGPoint(x: 0.5, y: 0.5), CGPoint(x: frame.midX - visible.minX, y: frame.midY - visible.minY))
        }
    }

    private func nearestItem(to point: NSPoint) -> ItemID? {
        let probe = NSRect(x: point.x - 60, y: point.y - 60, width: 120, height: 120)
        let candidates = gridLayout.geometry.positions(intersecting: probe)
        let nearest = candidates.min { lhs, rhs in
            guard let a = frame(atPosition: lhs), let b = frame(atPosition: rhs) else { return false }
            return hypot(a.midX - point.x, a.midY - point.y) < hypot(b.midX - point.x, b.midY - point.y)
        }
        return nearest.flatMap { itemID(at: $0) } ?? visibleItemIDs.first
    }

    /// Keeps the zoom anchor at its place after the new icon size is laid out.
    private func applyPendingZoomAnchor() {
        guard let anchor = pendingZoomAnchor else { return }
        pendingZoomAnchor = nil
        gridLayout.updateGeometryIfNeeded()
        collectionView.layoutSubtreeIfNeeded()
        guard let position = position(of: anchor.id), let frame = frame(atPosition: position) else { return }
        let target = CGPoint(x: frame.minX + anchor.fraction.x * frame.width, y: frame.minY + anchor.fraction.y * frame.height)
        scroll(to: NSPoint(x: scrollsHorizontally ? target.x - anchor.offset.x : 0, y: scrollsHorizontally ? 0 : target.y - anchor.offset.y))
    }

    // MARK: Live scrolling and tooltips

    func setLiveScrolling(_ scrolling: Bool) {
        collectionView.setLiveScrolling(scrolling)
    }

    private func scheduleToolTipUpdate() {
        guard toolTipWork == nil else { return }
        toolTipWork = Task { [weak self] in
            await Task.yield()
            guard let self else { return }
            self.toolTipWork = nil
            self.updateToolTips()
            self.updateVisibleSnippets()
        }
    }

    /// Registers the truncated-name tooltips of the visible items while info tips are off (VIEW-173).
    func updateToolTips() {
        guard let context else { return }
        guard !InfoTipPolicy(settings: context.settings).showsInfoTips else {
            collectionView.updateNameToolTips([])
            return
        }
        var frames: [NSRect] = []
        for item in collectionView.visibleItems() {
            guard let gridItem = item as? GridItem, gridItem.itemView.isNameTruncated else { continue }
            frames.append(gridItem.itemView.frame)
        }
        collectionView.updateNameToolTips(frames)
    }

    /// The tooltip text at a point: the full name of a truncated item (VIEW-173).
    func fullNameToolTip(at point: NSPoint) -> String? {
        guard let context, case .item(let id, _) = hit(at: point), let position = position(of: id), let item = item(at: position) else { return nil }
        return context.nameFormatter.displayName(for: item)
    }

    /// The folder-preview image provider over `base` (one per base, previews and volume, so
    /// the item views keep their badge layers).
    func folderPreviewProvider(base: any ItemImageProviding, previews: any FolderPreviewProviding, volume: VolumeInfo?,
                               picturesOnly: Bool = false) -> any ItemImageProviding {
        let baseID = ObjectIdentifier(base), previewsID = ObjectIdentifier(previews)
        if let cache = imageProviderCache, cache.base == baseID, cache.previews == previewsID, cache.volume == volume,
           let provider = cache.provider as? FolderPreviewImageProvider, provider.picturesOnly == picturesOnly {
            return provider
        }
        let provider = FolderPreviewImageProvider(base: base, previews: previews, volume: volume, folderPicture: context?.folderPictureLookup,
                                                  picturesOnly: picturesOnly)
        imageProviderCache = (baseID, previewsID, volume, provider)
        return provider
    }

    // MARK: Rename, images, accessibility

    func renameHost(for id: ItemID) -> (any RenameEditorHost)? {
        guard let position = position(of: id) else { return nil }
        updateExpandedItemForRename(id)
        reveal(position, position: .minimal)
        collectionView.layoutSubtreeIfNeeded()
        return view(at: position)
    }

    private func updateExpandedItemForRename(_ id: ItemID) {
        guard presentation.style.hasLabelBelow, let position = position(of: id), let item = item(at: position) else { return }
        let height = fullNameHeight(of: item) + presentation.nameLineHeight
        if height > presentation.metrics.itemSize.height {
            gridLayout.expandedItem = (IndexPath(item: position.item, section: position.section), height)
        }
    }

    /// The realized view of a position.
    func view(at position: GridPosition) -> GridItemView? {
        (collectionView.item(at: IndexPath(item: position.item, section: position.section)) as? GridItem)?.itemView
    }

    func sizeColumnsToFit() {}

    func iconImage(of id: ItemID) -> NSImage? {
        guard let position = position(of: id), let view = view(at: position), let image = view.iconView.displayedImage else { return nil }
        return NSImage(cgImage: image, size: view.iconFrame.size)
    }

    func isNameTruncated(_ id: ItemID) -> Bool {
        guard let position = position(of: id), let view = view(at: position) else { return false }
        return view.isNameTruncated
    }

    func setEmptyStateAccessibility(label: String?, value: String?) {
        accessibility.emptyStateLabel = label
        accessibility.emptyStateValue = value
    }

    func setEmptyStateAccessibility(label: String?, value: String?, isBusy: Bool) {
        accessibility.emptyStateIsBusy = isBusy
        setEmptyStateAccessibility(label: label, value: value)
    }

    // MARK: Rotor (A11Y-G009)

    var accessibilityHeadings: [BrowserAccessibilityHeading] {
        sections.compactMap { section in
            guard let group = section.group else { return nil }
            let groupID = group.id
            return BrowserAccessibilityHeading(id: "group." + groupID, label: group.label) { [weak self] in
                guard let self, let element = self.accessibility.headingElement(forGroup: groupID) else { return nil }
                self.scroll(toVisible: .groupHeader(groupID), position: .minimal)
                return AccessibilityElementConformance.element(element)
            }
        }
    }

    func accessibilityElement(for id: ItemID) -> (any NSAccessibilityElementProtocol)? {
        AccessibilityElementConformance.element(accessibility.element(forItem: id))
    }
}

extension BrowserLayoutFamily {
    /// The layout a family shows when the view settings name another family.
    var defaultLayout: ViewLayout {
        switch self {
        case .details: .details
        case .icons: .largeIcons
        case .list: .list
        case .tiles, .home, .comparison, .servers: .tiles
        case .content: .content
        case .gallery: .largeIcons
        }
    }
}
