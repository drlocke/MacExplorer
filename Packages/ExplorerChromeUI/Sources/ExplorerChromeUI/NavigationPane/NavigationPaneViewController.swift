import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation
import Quartz

/// The root view of the navigation pane: a labelled group (F6 stop, A11Y-G007).
@MainActor
final class NavigationPaneRootView: NSView {
    nonisolated override var isFlipped: Bool { true }
}

/// The navigation pane (PANE-001 … PANE-039, DEV-009, DEV-103, OPS-033, OPS-099, MAC-G020,
/// MAC-G021, MENUS-G13, A11Y-G007, A11Y-G082): a source-list `NSOutlineView` on the window's
/// `NavigationTreeModel` in a sidebar split item.
///
/// - Data: the model's root rows and lazily loaded children; "Loading…" and access-denied rows;
///   expansion follows the model (per tab, restored on tab switch) and the tab's scroll position
///   is kept; the row of the tab's location is highlighted after every navigation (PANE-020).
/// - Clicks navigate the current tab; ⌘-click and middle-click open a new tab, ⌥⌘-click a new
///   window; keyboard arrows navigate after a 150 ms pause (PANE-022).
/// - Keys resolve through the key bindings in the tree scope (Appendix A §3.1): →/← expand and
///   collapse, keypad `*` `+` `−` and ⌥→/⌥← recursive expansion, ↩ open, F2 rename, ⌦/⌘⌫ Trash,
///   Space Quick Look, ⌥↩ Properties, ⇧F10/⇧⌘M/Menu the node's context menu (§5.19).
/// - Drops move, copy or alias into folders, move to the Trash, tag, or pin between pins; pins
///   reorder by drag; drags spring rows open and collapse them again afterwards (D-34).
@MainActor
public final class NavigationPaneViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, QuickLookPanelHost {
    /// The window.
    public let windowModel: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    /// The tree.
    public let tree: NavigationTreeModel
    /// The chrome's background work (recursive expansion).
    let activities: ChromeActivityCenter
    let menus: ChromeContextMenus
    let dropSupport: ChromeDropSupport
    /// The outline view.
    let outlineView = NavigationOutlineView()
    /// The outline view (the pane's key view and F6 target).
    public var outline: NSOutlineView { outlineView }
    let scrollView = NSScrollView()
    /// The space between the pane's top edge and the tree (the root view is flipped).
    static let topPadding: CGFloat = 6

    private var rows: [String: NavigationRow] = [:]
    private var childCache: [String: [NavigationRow]] = [:]
    private var treeToken: ObserverToken?
    private var tracker: ObservationTracker?
    private var settingsTracker: ObservationTracker?
    private var clipboardTracker: ObservationTracker?
    /// The SMB share names of the folders this Mac shares, by folder key (PANE-016).
    private(set) var sharedFolderNames: [String: String] = [:]
    private var sharingTask: Task<Void, Never>?
    /// Programmatic changes of expansion and selection (no model feedback, no navigation).
    private var isSyncing = 0
    private var selectionIsFromPointer = false
    private var keyboardNavigation: Debouncer
    private var followTask: Task<Void, Never>?
    private var followedTabID: UUID?
    private var followedLocationKey: String?
    private var expansionTask: Task<Void, Never>?
    private var expansionActivity: UUID?
    private var ejecting: Set<String> = []
    private var renameField: FileNameTextField?
    private var renamingNode: NavigationNode?
    private var probeWork: ScheduledWork?
    private var isActive = false
    /// The row of the tab's location (bold, "current folder").
    public private(set) var currentNodeID: String?
    /// Whether a drag is over the pane or was dropped on it (spring-loading, D-34).
    private(set) var isDragging = false
    private var springExpanding = false
    private var isSecondaryButtonDrag = false
    /// Model changes that arrive while the outline expands a row wait until it finished
    /// (reloading inside `expandItem` breaks the outline's bookkeeping).
    private var expansionDepth = 0
    private var deferredChanges: [NavigationTreeChange] = []

    /// The delay before the keyboard selection navigates the tab (PANE-022).
    public static let keyboardNavigationDelay: TimeInterval = 0.15
    /// The pasteboard type of dragged pins (PANE-028).
    public static let pinPasteboardType = NSPasteboard.PasteboardType("de.macexplorer.pin")
    /// A dragged server or group (SRV-002): `server:<id>` or `group:<id>`.
    static let serverPasteboardType = NSPasteboard.PasteboardType("de.macexplorer.server")
    /// The heading of a dragged section (PANE-169): the section's name.
    static let sectionPasteboardType = NSPasteboard.PasteboardType("de.macexplorer.navigationSection")
    /// The height of separator rows.
    static let separatorHeight: CGFloat = 10

    /// A pane for a window.
    public init(windowModel: WindowModel, dependencies: ChromeDependencies, activities: ChromeActivityCenter = ChromeActivityCenter()) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        self.activities = activities
        tree = windowModel.navigationTree
        menus = ChromeContextMenus(app: windowModel.app, dependencies: dependencies)
        dropSupport = ChromeDropSupport(app: windowModel.app, dependencies: dependencies, window: windowModel)
        keyboardNavigation = Debouncer(scheduler: windowModel.app.scheduler, delay: Self.keyboardNavigationDelay)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        treeToken?.cancel()
        tracker?.invalidate()
        settingsTracker?.invalidate()
        clipboardTracker?.invalidate()
        sharingTask?.cancel()
        followTask?.cancel()
        expansionTask?.cancel()
        keyboardNavigation.cancel()
        probeWork?.cancel()
    }

    // MARK: View

    public override func loadView() {
        let root = NavigationPaneRootView(frame: NSRect(x: 0, y: 0, width: 220, height: 400))
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        root.setAccessibilityLabel(loc("navigationPane.accessibility.label"))
        root.setAccessibilityIdentifier("navigationPane")
        outlineView.controller = self
        outlineView.style = .sourceList
        outlineView.rowSizeStyle = .default
        outlineView.headerView = nil
        outlineView.floatsGroupRows = false
        outlineView.allowsMultipleSelection = false
        outlineView.allowsEmptySelection = true
        outlineView.allowsExpansionToolTips = true
        outlineView.autosaveExpandedItems = false
        outlineView.indentationPerLevel = 14
        outlineView.autoresizesOutlineColumn = false
        outlineView.focusRingType = .default
        outlineView.setAccessibilityLabel(loc("navigationPane.accessibility.label"))
        outlineView.setAccessibilityIdentifier("navigationPane.outline")
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("navigationPane.column"))
        column.resizingMask = .autoresizingMask
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.doubleAction = #selector(doubleClicked(_:))
        outlineView.registerForDraggedTypes(ChromeDropSupport.registeredTypes + [Self.pinPasteboardType, Self.serverPasteboardType, Self.sectionPasteboardType])
        outlineView.setDraggingSourceOperationMask([.copy, .move, .link, .generic], forLocal: false)
        outlineView.setDraggingSourceOperationMask(.every, forLocal: true)
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        // A small gap above the first row (Home), so it does not sit against the pane's top edge.
        scrollView.frame = NSRect(x: 0, y: Self.topPadding, width: root.bounds.width, height: root.bounds.height - Self.topPadding)
        scrollView.autoresizingMask = [.width, .height]
        scrollView.contentView.postsBoundsChangedNotifications = true
        root.addSubview(scrollView)
        view = root
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled(_:)), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        treeToken = tree.addObserver { [weak self] change in self?.treeChanged(change) }
        reloadAll()
        tracker = ObservationTracker.track { [weak self] in self?.activeTabChanged() }
        settingsTracker = ObservationTracker.track { [weak self] in self?.settingsChanged() }
        clipboardTracker = ObservationTracker.track { [weak self] in self?.clipboardChanged() }
    }

    private var lastRowSizeStyle: NSTableView.RowSizeStyle?

    public override func viewDidLayout() {
        super.viewDidLayout()
        // The system "Sidebar icon size" changes the effective row size (A11Y-G082).
        let style = outlineView.effectiveRowSizeStyle
        guard style != lastRowSizeStyle else { return }
        let hadStyle = lastRowSizeStyle != nil
        lastRowSizeStyle = style
        if hadStyle { rowSizeStyleChanged() }
    }

    /// Re-measures and re-renders the rows for a new row size style.
    func rowSizeStyleChanged() {
        guard outlineView.numberOfRows > 0 else { return }
        outlineView.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<outlineView.numberOfRows))
        for index in 0..<outlineView.numberOfRows { configureCell(atRow: index) }
    }

    /// Starts or stops the model's live updates with the pane's visibility (PANE-001).
    public func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active {
            tree.activate()
            reloadAll()
            scheduleProbe()
            refreshNetworkSharing()
        } else {
            tree.deactivate()
        }
    }

    /// Whether the pane runs live updates.
    public var isPaneActive: Bool { isActive }

    // MARK: Rows

    func row(for node: NavigationNode) -> NavigationRow {
        if let existing = rows[node.id] {
            existing.node = node
            existing.content = .node
            return existing
        }
        let row = NavigationRow(id: node.id, content: .node, node: node)
        rows[node.id] = row
        return row
    }

    private func placeholder(for parentID: String, content: NavigationRow.Content) -> NavigationRow {
        let id = parentID + "#placeholder"
        if let existing = rows[id] {
            existing.content = content
            return existing
        }
        let row = NavigationRow(id: id, content: content, node: nil)
        rows[id] = row
        return row
    }

    /// The rows under a parent (`nil`: the roots), with the loading and access-denied rows.
    func computeChildren(of parent: NavigationRow?) -> [NavigationRow] {
        guard let parent else { return tree.rootNodes.map { row(for: $0) } }
        guard let node = parent.node, tree.isExpanded(node.id) || outlineView.isItemExpanded(parent) else { return [] }
        let children = tree.children(of: node.id)
        if !children.isEmpty { return children.map { row(for: $0) } }
        switch tree.childState(of: node.id) {
        case .loading(let showsPlaceholder): return showsPlaceholder ? [placeholder(for: node.id, content: .loading)] : []
        case .accessDenied: return [placeholder(for: node.id, content: .accessDenied)]
        case .failed(let message): return [placeholder(for: node.id, content: .failed(message))]
        case .loaded, .notLoaded, .cloudOnly: return []
        }
    }

    private func key(of row: NavigationRow?) -> String { row?.id ?? "" }

    /// The row object of a node identity, if the pane knows it.
    func rowObject(_ id: String) -> NavigationRow? { rows[id] }

    /// The outline row index of a node identity (-1 when not visible).
    public func rowIndex(of nodeID: String) -> Int {
        guard let row = rows[nodeID] else { return -1 }
        return outlineView.row(forItem: row)
    }

    /// The node of an outline row.
    public func node(atRow index: Int) -> NavigationNode? {
        guard index >= 0, index < outlineView.numberOfRows, let row = outlineView.item(atRow: index) as? NavigationRow else { return nil }
        return row.node
    }

    /// The visible node identities, top to bottom (tests and probing).
    public var visibleNodeIDs: [String] {
        (0..<outlineView.numberOfRows).compactMap { (outlineView.item(atRow: $0) as? NavigationRow)?.node?.id }
    }

    /// The selected node.
    public var selectedNode: NavigationNode? { node(atRow: outlineView.selectedRow) }

    // MARK: Model changes

    private func reloadAll() {
        guard isViewLoaded else { return }
        let selectedID = selectedNode?.id
        isSyncing += 1
        defer { isSyncing -= 1 }
        childCache.removeAll()
        outlineView.reloadData()
        syncExpansion(of: nil)
        restoreSelection(selectedID)
    }

    private func treeChanged(_ change: NavigationTreeChange) {
        guard isViewLoaded else { return }
        if expansionDepth > 0 {
            deferredChanges.append(change)
            return
        }
        // Live changes keep the scroll position (PANE-037): reloading rows can shorten the
        // document for a while (a renamed folder lists its children again), which would clamp
        // the clip view. The origin is kept until the rows are back or the user scrolls.
        let scrollOrigin = keptScrollOrigin ?? scrollView.contentView.bounds.origin
        keptScrollOrigin = scrollOrigin
        isApplyingTreeChange += 1
        defer {
            restoreScrollOrigin(scrollOrigin)
            isApplyingTreeChange -= 1
            if scrollView.contentView.bounds.origin == scrollOrigin { keptScrollOrigin = nil }
        }
        switch change {
        case .roots:
            if !moveSectionsInPlace() { reloadAll() }
        case .children(let parentID, let renamed):
            guard let parent = rows[parentID], outlineView.row(forItem: parent) >= 0 || tree.parentID(of: parentID) == nil else {
                reloadAll()
                return
            }
            let selectedID = selectedNode?.id
            isSyncing += 1
            childCache[parentID] = nil
            outlineView.reloadItem(parent, reloadChildren: true)
            // The model may have expanded the parent itself (reveal, tests, other windows' tabs).
            if tree.isExpanded(parentID), !outlineView.isItemExpanded(parent), outlineView.row(forItem: parent) >= 0 { outlineView.expandItem(parent) }
            syncExpansion(of: parent)
            isSyncing -= 1
            if let selectedID, let rename = renamed.first(where: { $0.from == selectedID }) {
                select(nodeID: rename.to)
            } else {
                restoreSelection(selectedID)
            }
            NSAccessibility.post(element: outlineView, notification: .rowCountChanged)
            refreshNetworkSharing()
        case .nodes(let ids):
            for id in ids {
                guard let row = rows[id], let node = tree.node(id) else { continue }
                row.node = node
                let index = outlineView.row(forItem: row)
                if index >= 0 { configureCell(atRow: index) }
                isSyncing += 1
                outlineView.reloadItem(row, reloadChildren: false)
                isSyncing -= 1
            }
        case .expansion:
            let selectedID = selectedNode?.id
            isSyncing += 1
            syncExpansion(of: nil)
            isSyncing -= 1
            restoreSelection(selectedID)
        }
        scheduleProbe()
    }

    /// The sections glide to their new places (PANE-169).
    static let sectionMove = Motion.Site(id: "navigationPane.sectionMove", featureID: "PANE-169", normal: .animate(duration: 0.25), reduced: .instant)

    /// Moves the root rows when nothing but the order of the sections changed, which keeps the
    /// scroll position and VoiceOver's place. Returns `false` when the rows need a reload.
    private func moveSectionsInPlace() -> Bool {
        let level = Motion.level(in: dependencies.environment)
        guard Motion.animates(Self.sectionMove, level: level) else { return false }
        func isPlace(_ id: String) -> Bool { rows[id]?.isSeparator == false }
        let target = tree.rootNodes.map(\.id)
        let shown = (0..<outlineView.numberOfRows).compactMap { index -> String? in
            guard outlineView.level(forRow: index) == 0 else { return nil }
            return (outlineView.item(atRow: index) as? NavigationRow)?.id
        }
        guard shown.filter(isPlace) != target.filter(isPlace), Set(shown.filter(isPlace)) == Set(target.filter(isPlace)) else { return false }
        isSyncing += 1
        childCache[key(of: nil)] = tree.rootNodes.map { row(for: $0) }
        Motion.animate(Self.sectionMove, level: level) { _ in
            outlineView.beginUpdates()
            moveRoots(from: shown, to: target)
            outlineView.endUpdates()
        }
        isSyncing -= 1
        // Rows inside the sections may have changed as well.
        func rowIDs(of parent: NavigationRow?) -> [String] {
            computeChildren(of: parent).flatMap { row -> [String] in
                guard let node = row.node, tree.isExpanded(node.id) else { return [row.id] }
                return [row.id] + rowIDs(of: row)
            }
        }
        let displayed = (0..<outlineView.numberOfRows).compactMap { (outlineView.item(atRow: $0) as? NavigationRow)?.id }
        guard displayed == rowIDs(of: nil) else { return false }
        for index in 0..<outlineView.numberOfRows { configureCell(atRow: index) }
        return true
    }

    /// Each update counts from the rows that the one before it left.
    private func moveRoots(from shown: [String], to target: [String]) {
        var current = shown
        for index in current.indices.reversed() where !target.contains(current[index]) {
            outlineView.removeItems(at: IndexSet(integer: index), inParent: nil, withAnimation: .effectFade)
            current.remove(at: index)
        }
        for (index, id) in target.enumerated() where index >= current.count || current[index] != id {
            if let source = current.firstIndex(of: id) {
                outlineView.moveItem(at: source, inParent: nil, to: index, inParent: nil)
                current.insert(current.remove(at: source), at: index)
            } else {
                outlineView.insertItems(at: IndexSet(integer: index), inParent: nil, withAnimation: .effectFade)
                current.insert(id, at: index)
            }
        }
    }

    // MARK: Network sharing (PANE-016)

    /// Re-reads the folders this Mac shares over SMB (off the main actor; the provider caches
    /// `sharing -l`) and badges their rows. Runs when the pane becomes active and after tree
    /// changes; a read in flight is not repeated.
    func refreshNetworkSharing() {
        guard let provider = dependencies.networkSharing, sharingTask == nil else { return }
        sharingTask = Task { [weak self] in
            let folders = await provider.sharedFolders()
            guard let self, !Task.isCancelled else { return }
            self.sharingTask = nil
            var names: [String: String] = [:]
            for folder in folders { names[NetworkSharedFolder.key(folder.path)] = folder.name }
            guard names != self.sharedFolderNames else { return }
            self.sharedFolderNames = names
            guard self.isViewLoaded else { return }
            for index in 0..<self.outlineView.numberOfRows { self.configureCell(atRow: index) }
        }
    }

    /// Waits for the running read of the shared folders (tests).
    func waitForNetworkSharing() async {
        await sharingTask?.value
    }

    /// The share name of a node's folder when this Mac shares it over SMB.
    func networkShareName(of node: NavigationNode) -> String? {
        guard !sharedFolderNames.isEmpty, node.item.url.isFileURL, node.item.kind == .folder || node.item.kind == .volume || node.item.kind == .package else {
            return nil
        }
        return sharedFolderNames[NetworkSharedFolder.key(node.item.url.path(percentEncoded: false))]
    }

    /// The scroll origin that live tree changes restore (PANE-037).
    private var keptScrollOrigin: NSPoint?
    /// Tree changes being applied (their scrolling is not the user's).
    private var isApplyingTreeChange = 0

    /// Scrolls back to an origin after a reload (clamped to the document).
    private func restoreScrollOrigin(_ origin: NSPoint) {
        let clip = scrollView.contentView
        guard clip.bounds.origin != origin else { return }
        outlineView.layoutSubtreeIfNeeded()
        let maximum = max(0, outlineView.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: origin.x, y: min(max(origin.y, 0), maximum)))
        scrollView.reflectScrolledClipView(clip)
    }

    private func flushDeferredChanges() {
        guard expansionDepth == 0 else { return }
        let changes = deferredChanges
        deferredChanges.removeAll()
        for change in changes { treeChanged(change) }
    }

    /// Makes the outline's expansion match the model's (parents first).
    private func syncExpansion(of parent: NavigationRow?) {
        isSyncing += 1
        defer { isSyncing -= 1 }
        let children: [NavigationRow]
        if let parent {
            children = (0..<outlineView.numberOfChildren(ofItem: parent)).compactMap { outlineView.child($0, ofItem: parent) as? NavigationRow }
        } else {
            children = (0..<outlineView.numberOfChildren(ofItem: nil)).compactMap { outlineView.child($0, ofItem: nil) as? NavigationRow }
        }
        for row in children {
            guard let node = row.node else { continue }
            let wanted = tree.isExpanded(node.id)
            let shown = outlineView.isItemExpanded(row)
            if wanted, !shown {
                outlineView.expandItem(row)
            } else if !wanted, shown {
                outlineView.collapseItem(row)
            }
            if wanted { syncExpansion(of: row) }
        }
    }

    /// Selects the row that was selected before a reload (the keyboard focus row), else the
    /// row of the tab's location.
    private func restoreSelection(_ previous: String?) {
        if let previous, rowIndex(of: previous) >= 0 {
            if selectedNode?.id != previous { select(nodeID: previous) }
        } else if let currentNodeID, rowIndex(of: currentNodeID) >= 0 {
            select(nodeID: currentNodeID)
        } else if outlineView.selectedRow >= 0, currentNodeID == nil {
            isSyncing += 1
            outlineView.deselectAll(nil)
            isSyncing -= 1
        }
    }

    /// Selects a node's row without navigating.
    func select(nodeID: String, scrolls: Bool = false) {
        let index = rowIndex(of: nodeID)
        guard index >= 0 else { return }
        isSyncing += 1
        outlineView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        isSyncing -= 1
        if scrolls { outlineView.scrollRowToVisible(index) }
    }

    // MARK: Active tab (PANE-001, PANE-020)

    private func activeTabChanged() {
        let tab = windowModel.activeTab
        let location = tab?.location
        _ = tab?.isNavigating
        guard let tab, let location else { return }
        if followedTabID != tab.id {
            // Keep the scroll position of the tab that was shown; the model adopts the new tab's
            // expansion itself.
            if let previous = followedTabID.flatMap(windowModel.tab(withID:)) {
                previous.navigationPaneScroll = Double(scrollView.contentView.bounds.origin.y)
            }
            followedTabID = tab.id
            followedLocationKey = nil
            if let offset = tab.navigationPaneScroll {
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated { self?.scroll(toOffset: CGFloat(offset)) }
                }
            }
        }
        guard !tab.isNavigating else { return }
        let key = location.identityKey
        guard key != followedLocationKey else { return }
        followedLocationKey = key
        follow(location)
    }

    private func scroll(toOffset offset: CGFloat) {
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: max(0, offset)))
        scrollView.reflectScrolledClipView(clip)
    }

    /// Highlights the row of a location (expanding the tree with `navigation.pane.expandToOpenFolder`).
    func follow(_ location: Location) {
        followTask?.cancel()
        followTask = Task { [weak self] in
            guard let self else { return }
            let id = await self.tree.follow(location)
            guard !Task.isCancelled else { return }
            self.setCurrentNode(id)
        }
    }

    /// Waits for the last follow (tests).
    func waitForFollow() async {
        await followTask?.value
    }

    private func setCurrentNode(_ id: String?) {
        let previous = currentNodeID
        currentNodeID = id
        for changed in [previous, id].compactMap({ $0 }) {
            let index = rowIndex(of: changed)
            if index >= 0 { configureCell(atRow: index) }
        }
        if let id {
            isSyncing += 1
            syncExpansion(of: nil)
            isSyncing -= 1
            select(nodeID: id, scrolls: app.settings[AppSettings.Keys.navigationPaneExpandToOpenFolder])
        } else {
            isSyncing += 1
            outlineView.deselectAll(nil)
            isSyncing -= 1
        }
    }

    // MARK: Settings

    private func settingsChanged() {
        let settings = app.settings
        _ = settings[AppSettings.Keys.navigationPaneIconStyle]
        _ = settings[AppSettings.Keys.navigationPaneAlwaysShowAvailabilityStatus]
        _ = settings[AppSettings.Keys.navigationPaneDisclosureTriangles]
        // The open workspace is marked, each row shows its effective shortcut (TAB-085).
        _ = windowModel.workspaceID
        _ = app.keyBindings.revision
        _ = dependencies.environment.differentiatesWithoutColor
        let textScale = dependencies.textScale?.factor ?? 1
        guard isViewLoaded else { return }
        if textScale != appliedTextScale {
            // The app's text size changed: rows grow with it (A11Y-G082, A11Y-G081).
            appliedTextScale = textScale
            rowSizeStyleChanged()
        }
        for index in 0..<outlineView.numberOfRows { configureCell(atRow: index) }
        hoverOrFocusChanged()
    }

    private var appliedTextScale: Double?

    // MARK: Data source

    public func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        let parent = item as? NavigationRow
        let children = computeChildren(of: parent)
        childCache[key(of: parent)] = children
        return children.count
    }

    public func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        let parent = item as? NavigationRow
        let children = childCache[key(of: parent)] ?? computeChildren(of: parent)
        if index < children.count { return children[index] }
        return placeholder(for: key(of: parent), content: .loading)
    }

    public func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let row = item as? NavigationRow, let node = row.node else { return false }
        return node.isExpandable || tree.isExpanded(node.id)
    }

    public func outlineView(_ outlineView: NSOutlineView, typeSelectStringFor tableColumn: NSTableColumn?, item: Any) -> String? {
        guard let row = item as? NavigationRow, let node = row.node, node.isSelectable, !row.isHeading else { return nil }
        return node.title
    }

    // MARK: Delegate

    public func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        (item as? NavigationRow)?.isHeading ?? false
    }

    public func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        guard let row = item as? NavigationRow, let node = row.node else { return false }
        return node.isSelectable && !row.isHeading
    }

    public func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        if (item as? NavigationRow)?.isSeparator == true { return Self.separatorHeight }
        return max(outlineView.rowHeight, ceil(rowMetrics.fontSize * 1.8))
    }

    public func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool {
        guard let row = item as? NavigationRow else { return false }
        return !row.isSeparator && !row.isPlaceholder
    }

    public func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let row = item as? NavigationRow else { return nil }
        if row.isSeparator {
            return outlineView.makeView(withIdentifier: NavigationSeparatorView.identifier, owner: self) ?? NavigationSeparatorView()
        }
        if row.isHeading, let node = row.node {
            let view = (outlineView.makeView(withIdentifier: NavigationHeadingView.identifier, owner: self) as? NavigationHeadingView) ?? NavigationHeadingView()
            configure(view, heading: node)
            return view
        }
        switch row.content {
        case .loading, .accessDenied, .failed:
            let view = (outlineView.makeView(withIdentifier: NavigationPlaceholderView.identifier, owner: self) as? NavigationPlaceholderView) ?? NavigationPlaceholderView()
            view.configure(text: placeholderText(row.content), fontSize: rowMetrics.fontSize)
            return view
        case .node:
            let view = (outlineView.makeView(withIdentifier: NavigationCellView.identifier, owner: self) as? NavigationCellView) ?? NavigationCellView()
            if let node = row.node { configure(view, node: node, row: outlineView.row(forItem: row)) }
            return view
        }
    }

    public func outlineView(_ outlineView: NSOutlineView, didAdd rowView: NSTableRowView, forRow row: Int) {
        applyDisclosureVisibility(to: rowView, animated: false)
    }

    public func outlineView(_ outlineView: NSOutlineView, toolTipFor cell: NSCell, rect: NSRectPointer, tableColumn: NSTableColumn?, item: Any,
                            mouseLocation: NSPoint) -> String {
        guard let row = item as? NavigationRow, let node = row.node else { return "" }
        return node.toolTip ?? node.title
    }

    private func placeholderText(_ content: NavigationRow.Content) -> String {
        switch content {
        case .loading: DirectoryTree.loadingText
        case .accessDenied: DirectoryTree.accessDeniedText
        case .failed(let message): message
        case .node: ""
        }
    }

    /// The row metrics for the system sidebar icon size (A11Y-G082).
    var rowMetrics: NavigationRowMetrics {
        NavigationRowMetrics.metrics(for: outlineView.effectiveRowSizeStyle, textScale: dependencies.textScale?.factor ?? 1)
    }

    private func configureCell(atRow index: Int) {
        guard index >= 0, index < outlineView.numberOfRows, let row = outlineView.item(atRow: index) as? NavigationRow, let node = row.node else { return }
        switch outlineView.view(atColumn: 0, row: index, makeIfNecessary: false) {
        case let cell as NavigationCellView: configure(cell, node: node, row: index)
        case let view as NavigationHeadingView: configure(view, heading: node)
        default: break
        }
    }

    private func configure(_ cell: NavigationCellView, node: NavigationNode, row index: Int) {
        cell.accessibilityActions = accessibilityActions(for: node)
        cell.onEject = { [weak self] node in self?.eject(node) }
        cell.configure(node, context: cellContext(for: node, row: index), icons: dependencies.icons)
    }

    private func configure(_ view: NavigationHeadingView, heading node: NavigationNode) {
        view.configure(title: node.title, isExpanded: tree.isExpanded(node.id))
        view.onAdd = node.kind == .heading(.servers) ? { [weak self] in self?.perform(.serverNew, on: node, surface: .pane) } : nil
        view.onToggle = { [weak self] in self?.toggle(node.id) }
        view.disclosureButton.alphaValue = showsDisclosureTriangles ? 1 : 0
        view.accessibilityActions = headingAccessibilityActions(for: node)
    }

    /// How a row presents its node now (settings, hover, selection, eject state).
    func cellContext(for node: NavigationNode, row index: Int) -> NavigationCellContext {
        let settings = app.settings
        let isCurrent = node.kind == .workspace ? node.workspaceID == windowModel.workspaceID : node.id == currentNodeID
        var capacityText: String?
        if node.kind == .volume, let capacity = app.volumes.volume(containing: node.item.url)?.capacity, capacity.total > 0 {
            capacityText = NavigationNodeFacts.spokenCapacity(free: capacity.free, total: capacity.total, units: settings[AppSettings.Keys.viewSizeUnits],
                                                              locale: LocalizationOverride.formattingLocale)
        }
        let ejectState = node.isEjectable ? app.dispatcher.state(of: .driveEject, in: nodeContext(node, surface: .pane)) : .disabled
        let isCut = Self.isCut(node, clipboard: app.clipboard)
        let isShared = networkShareName(of: node) != nil
        var context = NavigationCellContext(
            iconStyle: settings[AppSettings.Keys.navigationPaneIconStyle],
            alwaysShowsAvailability: settings[AppSettings.Keys.navigationPaneAlwaysShowAvailabilityStatus],
            isHovered: index == outlineView.hoveredRow, isSelected: outlineView.selectedRow == index && index >= 0, isCurrent: isCurrent,
            isEjecting: ejecting.contains(node.id), isEncrypted: node.kind == .volume && (app.volumes.volume(containing: node.item.url)?.isEncrypted ?? false),
            ejectLabel: node.isEjectable ? tree.ejectAccessibilityLabel(for: node) : nil, canEject: ejectState.isEnabled,
            accessibilityValue: NavigationNodeFacts.accessibilityValue(of: node, isCurrent: isCurrent, capacity: capacityText, isCut: isCut, isShared: isShared),
            differentiatesWithoutColor: dependencies.environment.differentiatesWithoutColor, metrics: rowMetrics
        )
        context.isCut = isCut
        context.isSharedOnNetwork = isShared
        context.shortcut = workspaceShortcut(of: node)
        return context
    }

    /// The shortcut that opens a workspace row (⌥⇧⌘1 … 9), `nil` for other rows.
    private func workspaceShortcut(of node: NavigationNode) -> String? {
        guard let id = node.workspaceID, let index = app.stores.workspaces.workspaces.firstIndex(where: { $0.id == id }), index < 9 else { return nil }
        return ChromeCommands(app: app, window: windowModel).shortcutText(for: CommandID("workspace.select\(index + 1)"), formatter: dependencies.functionKeys)
    }

    /// Whether a node's folder is cut (pending move, OPS-002): file-system nodes whose item the
    /// clipboard holds as a cut.
    static func isCut(_ node: NavigationNode, clipboard: FileClipboard) -> Bool {
        guard clipboard.hasPendingCut, node.item.url.isFileURL else { return false }
        return clipboard.isCut(node.item) || clipboard.isCut(ItemID(url: node.item.url))
    }

    /// Ghosts the rows of cut folders and restores them when the cut ends (observed).
    private func clipboardChanged() {
        _ = app.clipboard.cutItemIDs
        _ = app.clipboard.isCutCancelled
        guard isViewLoaded else { return }
        for index in 0..<outlineView.numberOfRows { configureCell(atRow: index) }
    }

    public func outlineViewItemWillExpand(_ notification: Notification) {
        expansionDepth += 1
        guard isSyncing == 0, let row = notification.userInfo?["NSObject"] as? NavigationRow, let node = row.node else { return }
        if isDragging {
            tree.expandForDrag(node.id)
        } else if ChromeFocus.isPointerEvent(NSApp?.currentEvent), NSApp?.currentEvent?.modifierFlags.contains(.option) == true {
            expandAll(node)
        } else {
            tree.expand(node.id)
        }
    }

    public func outlineViewItemDidExpand(_ notification: Notification) {
        expansionDepth = max(0, expansionDepth - 1)
        if expansionDepth == 0, !deferredChanges.isEmpty {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.flushDeferredChanges() }
            }
        }
        guard let row = notification.userInfo?["NSObject"] as? NavigationRow else { return }
        if let node = row.node, row.isHeading, let view = outlineView.view(atColumn: 0, row: outlineView.row(forItem: row), makeIfNecessary: false) as? NavigationHeadingView {
            view.configure(title: node.title, isExpanded: true)
        }
        scheduleProbe()
    }

    public func outlineViewItemDidCollapse(_ notification: Notification) {
        guard let row = notification.userInfo?["NSObject"] as? NavigationRow, let node = row.node else { return }
        if isSyncing == 0 { tree.collapse(node.id) }
        if row.isHeading, let view = outlineView.view(atColumn: 0, row: outlineView.row(forItem: row), makeIfNecessary: false) as? NavigationHeadingView {
            view.configure(title: node.title, isExpanded: false)
        }
    }

    public func outlineView(_ outlineView: NSOutlineView, shouldExpandItem item: Any) -> Bool {
        // During a drag only spring-loading expands (PANE-027); AppKit's own hover expansion is off.
        if isDragging, isSyncing == 0, !springExpanding { return false }
        return true
    }

    public func outlineViewSelectionDidChange(_ notification: Notification) {
        let fromPointer = selectionIsFromPointer
        selectionIsFromPointer = false
        for index in 0..<outlineView.numberOfRows { configureCell(atRow: index) }
        quickLookSelectionChanged()
        guard isSyncing == 0, let node = selectedNode else { return }
        if fromPointer {
            keyboardNavigation.cancel()
            navigate(to: node)
            // A workspace or server row is a button: the selection stays on the open folder.
            if Self.isActionRow(node) { restoreSelection(nil) }
        } else {
            // The arrows never replace the tabs or connect: ↩ opens the row.
            guard !Self.isActionRow(node) else {
                keyboardNavigation.cancel()
                return
            }
            // Fast arrowing loads only the last node (PANE-022).
            keyboardNavigation.call { [weak self] in
                guard let self, self.selectedNode?.id == node.id else { return }
                self.navigate(to: node)
            }
        }
    }

    /// The rows of the workspaces section: they act on the window instead of showing a folder.
    private static func isWorkspaceRow(_ node: NavigationNode) -> Bool { node.kind == .workspace || node.kind == .saveWorkspace }

    /// A server, a way in and New Server…: a click connects or opens the sheet.
    private static func isServerRow(_ node: NavigationNode) -> Bool { node.kind == .server || node.kind == .serverWay || node.kind == .newServer }

    /// The rows that act when clicked and never stay selected.
    private static func isActionRow(_ node: NavigationNode) -> Bool { isWorkspaceRow(node) || isServerRow(node) }

    /// The next selection change comes from a click (navigates at once).
    func notePointerSelection() {
        selectionIsFromPointer = true
    }

    @objc private func doubleClicked(_ sender: Any?) {
        let index = outlineView.clickedRow
        guard let node = node(atRow: index), node.isExpandable else { return }
        toggle(node.id)
    }

    /// Expands or collapses a row like a click on its disclosure triangle.
    private func toggle(_ id: String) {
        guard let row = rows[id] else { return }
        if outlineView.isItemExpanded(row) { outlineView.collapseItem(row) } else { outlineView.expandItem(row) }
    }

    // MARK: Probing (PANE-018)

    @objc private func scrolled(_ notification: Notification) {
        // A scroll of the user (or a reveal) replaces the origin that tree changes keep.
        if isApplyingTreeChange == 0 { keptScrollOrigin = nil }
        scheduleProbe()
    }

    private func scheduleProbe() {
        guard isActive else { return }
        probeWork?.cancel()
        probeWork = app.scheduler.schedule(after: 0.1) { [weak self] in
            guard let self else { return }
            self.probeWork = nil
            let visible = self.outlineView.rows(in: self.outlineView.visibleRect)
            let ids = (visible.lowerBound..<visible.upperBound).compactMap { self.node(atRow: $0)?.id }
            if !ids.isEmpty { self.tree.probe(ids) }
        }
    }

    // MARK: Hover and disclosure triangles (PANE-019)

    func hoveredRowChanged(from old: Int, to new: Int) {
        configureCell(atRow: old)
        configureCell(atRow: new)
    }

    /// Whether the disclosure triangles show (`navigation.pane.disclosureTriangles`): always, or
    /// while the pointer is over the tree or the tree has keyboard focus.
    var showsDisclosureTriangles: Bool {
        guard app.settings[AppSettings.Keys.navigationPaneDisclosureTriangles] == .onHover else { return true }
        return outlineView.isPointerInside || outlineView.hasKeyboardFocus
    }

    func hoverOrFocusChanged() {
        guard isViewLoaded else { return }
        outlineView.enumerateAvailableRowViews { rowView, _ in
            MainActor.assumeIsolated { self.applyDisclosureVisibility(to: rowView, animated: true) }
        }
    }

    private func applyDisclosureVisibility(to rowView: NSTableRowView, animated: Bool) {
        let alpha: CGFloat = showsDisclosureTriangles ? 1 : 0
        let headings: [NSView] = rowView.subviews.compactMap { ($0 as? NavigationHeadingView)?.disclosureButton }
        for subview in rowView.subviews.filter({ $0.identifier == NSOutlineView.disclosureButtonIdentifier }) + headings {
            guard subview.alphaValue != alpha else { continue }
            if animated, !dependencies.environment.reducesMotion {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    subview.animator().alphaValue = alpha
                }
            } else {
                subview.alphaValue = alpha
            }
        }
    }

    /// The alpha of the disclosure triangles now (tests).
    var disclosureAlpha: CGFloat? {
        var alpha: CGFloat?
        outlineView.enumerateAvailableRowViews { rowView, _ in
            for subview in rowView.subviews where subview.identifier == NSOutlineView.disclosureButtonIdentifier { alpha = subview.alphaValue }
        }
        return alpha
    }

    // MARK: Opening (PANE-024)

    /// Navigates the current tab to a node (a click, the keyboard selection, ↩).
    func navigate(to node: NavigationNode) {
        guard node.isSelectable, !(node.kind == .heading(.cloud)) else { return }
        open(node, gesture: .primary, modifiers: [])
    }

    /// Opens a node with a gesture: navigate (click), new tab (⌘-click, middle-click, Open in
    /// New Tab), new window (⌥⌘-click, Open in New Window).
    func open(_ node: NavigationNode, gesture: OpenGesture, modifiers: CommandModifiers) {
        guard node.isSelectable else { return }
        if Self.isWorkspaceRow(node) {
            let opens: CommandID = gesture == .primary ? .workspaceOpen : .workspaceOpenInNewWindow
            perform(node.kind == .saveWorkspace ? .workspaceSaveTabs : opens, on: node, surface: .pane)
            return
        }
        if Self.isServerRow(node) {
            let opens: CommandID = gesture == .primary || gesture == .openInNewWindow ? .serverOpen : .serverOpenInNewTab
            perform(node.kind == .newServer ? .serverNew : opens, on: node, surface: .pane)
            return
        }
        let app = app
        let tab = windowModel.activeTab
        if let location = node.location {
            if gesture == .primary, let tab, tab.location.identityKey == location.identityKey { return }
            let intent = app.openIntents.intent(for: location, gesture: gesture, surface: .navigationPane, modifiers: modifiers)
            Task { await app.openIntents.perform(intent, in: tab) }
        } else {
            let item = node.item
            Task { await app.openIntents.open([item], gesture: gesture, surface: .navigationPane, modifiers: modifiers, in: tab) }
        }
    }

    /// Whether ⌥-click on a row opens a new window: tag rows and All Tags (MAC-G020); on folder
    /// rows ⌥ stays AppKit's (⌥-click on a triangle expands everything below).
    func opensNewWindowOnOptionClick(row index: Int) -> Bool {
        guard let node = node(atRow: index) else { return false }
        return node.kind == .tag || node.kind == .allTags
    }

    /// Opens the node of a row (⌘-click, middle-click).
    func openRow(_ index: Int, gesture: OpenGesture, modifiers: CommandModifiers) {
        guard let node = node(atRow: index) else { return }
        open(node, gesture: gesture, modifiers: modifiers)
    }

    // MARK: Commands on nodes

    /// The context of a command on a node: the node's item as the clicked item, its location as
    /// the clicked location (PANE-025, §5.19).
    func nodeContext(_ node: NavigationNode, surface: CommandSurface, modifiers: CommandModifiers = [], payload: CommandPayload? = nil) -> CommandContext {
        let kind = NavigationNodeFacts.targetKind(of: node, volumes: volumeLookup) ?? .navigationFolder
        var context = app.dispatcher.contextMenuContext(tab: windowModel.activeTab, window: windowModel, targetKind: kind, clickedItem: node.item,
                                                        clickedLocation: node.location, modifiers: modifiers)
        context.surface = surface
        context.payload = payload
        return context
    }

    /// Volume facts from the app's volume list (no file access).
    var volumeLookup: NavigationNodeFacts.VolumeLookup {
        let volumes = app.volumes
        return NavigationNodeFacts.VolumeLookup(
            kind: { url in
                guard let volume = volumes.volume(containing: url) else { return .internal }
                if volume.isNetworkVolume { return .network }
                return volume.capabilities.isEjectable && !volume.isStartupVolume ? .removable : .internal
            },
            isEncrypted: { url in volumes.volume(containing: url)?.isEncrypted ?? false }
        )
    }

    /// The commands the pane performs itself for a node because they are part of the tree's UI
    /// (PANE-022 … PANE-025, OPS-099, MAC-G020): the open gestures, renaming the node or tag in
    /// place, New Folder inside the node and its context menu. Everything else (the `nav.*` tree
    /// and pin commands included) goes to ExplorerCommands with the node as payload
    /// (``nodePayloads(for:)``).
    func overlay(for node: NavigationNode) -> ChromeCommandOverlay {
        let own: Set<CommandID> = [.fileOpen, .fileOpenInNewTab, .fileOpenInNewWindow, .fileRename, .fileNewFolder, .windowShowContextMenu, .navRenameTag, .workspaceRename,
                                   .serverRename, .fileQuickLook, .fileQuickLookFullScreen]
        return ChromeCommandOverlay(state: { [weak self] command in
            guard let self, own.contains(command) else { return nil }
            return self.ownState(of: command, node: node)
        }, perform: { [weak self] command, _ in
            guard let self, own.contains(command) else { return nil }
            return self.performOwn(command, node: node)
        })
    }

    /// The commands that name the row they act on: the tree commands of ExplorerCommands resolve
    /// the node from `.string(<node id>)` (the clicked location alone is ambiguous for pins).
    static let nodePayloadCommands: [CommandID] = [.navExpand, .navCollapse, .navExpandAll, .navCollapseAll, .navMovePinUp, .navMovePinDown,
                                                    .navMoveSectionUp, .navMoveSectionDown]

    /// The default payloads of a node's commands.
    func nodePayloads(for node: NavigationNode) -> [CommandID: CommandPayload] {
        Dictionary(uniqueKeysWithValues: Self.nodePayloadCommands.map { ($0, CommandPayload.string(node.id)) })
    }

    private func ownState(of command: CommandID, node: NavigationNode) -> CommandState? {
        switch command {
        case .fileOpen, .fileOpenInNewTab, .fileOpenInNewWindow:
            if Self.isWorkspaceRow(node) { return CommandState.chromeEnabled(command != .fileOpenInNewTab) }
            if node.kind == .newServer { return CommandState.chromeEnabled(command == .fileOpen) }
            if Self.isServerRow(node) {
                guard command != .fileOpenInNewWindow else { return .disabled }
                return app.dispatcher.state(of: command == .fileOpen ? .serverOpen : .serverOpenInNewTab, in: nodeContext(node, surface: .pane))
            }
            return CommandState.chromeEnabled(node.isSelectable && (node.location != nil || !VirtualItems.isVirtual(node.item) || node.kind == .pin))
        case .fileRename:
            // Rename Volume… (DEV-016, PANE-031): the drive commands decide (local, writable,
            // renamable formats) and give the title; the row's editor is the pane's. F2 on a
            // tag row renames the tag.
            if node.kind == .volume { return volumeRenameState(node) }
            if node.kind == .tag { return CommandState.chromeEnabled(canRenameTag(node)) }
            if node.kind == .workspace || node.kind == .server || node.kind == .serverGroup { return .enabled }
            return CommandState.chromeEnabled(node.capabilities.canRename && node.folderURL != nil)
        case .workspaceRename:
            return node.kind == .workspace ? .enabled : nil
        case .serverRename:
            return node.kind == .server || node.kind == .serverGroup ? .enabled : nil
        case .navRenameTag:
            // Without a tag row (the tag view's own menus) ExplorerCommands handles it.
            guard node.kind == .tag else { return nil }
            return CommandState.chromeEnabled(canRenameTag(node))
        case .fileNewFolder:
            return CommandState.chromeEnabled(node.capabilities.canPaste && node.folderURL != nil)
        case .windowShowContextMenu:
            return .enabled
        case .fileQuickLook, .fileQuickLookFullScreen:
            // Space on a row previews the row's folder (MAC-G001), never the item list's selection.
            return CommandState.chromeEnabled(quickLookItem(for: node) != nil)
        default:
            return nil
        }
    }

    private func performOwn(_ command: CommandID, node: NavigationNode) -> Bool? {
        // A key (F2, ⌘⇧N) reaches here without a menu's validation: a disabled command does
        // nothing (This Mac, Network and the Libraries root cannot be renamed, PANE-025).
        if let state = ownState(of: command, node: node), !state.isEnabled { return false }
        switch command {
        case .fileOpen: open(node, gesture: .primary, modifiers: [])
        case .fileOpenInNewTab: open(node, gesture: .openInNewTab, modifiers: CommandModifiers.ofCurrentEvent)
        case .fileOpenInNewWindow: open(node, gesture: .openInNewWindow, modifiers: [])
        case .fileRename:
            if node.kind == .tag, !canRenameTag(node) { return false }
            beginRename(node)
        case .workspaceRename:
            guard node.kind == .workspace else { return nil }
            beginRename(node)
        case .serverRename:
            guard node.kind == .server || node.kind == .serverGroup else { return nil }
            beginRename(node)
        case .navRenameTag:
            guard node.kind == .tag else { return nil }
            guard canRenameTag(node) else { return false }
            beginRename(node)
        case .fileNewFolder: newFolder(in: node)
        case .windowShowContextMenu: showContextMenu(for: node, invocation: nil)
        case .fileQuickLook: return toggleQuickLook(for: node)
        case .fileQuickLookFullScreen: return openQuickLook(for: node, fullScreen: true)
        default: return nil
        }
        return true
    }

    /// The state of Rename Volume… on a volume row: ExplorerCommands' rule in the node's
    /// context-menu context (disabled for network and read-only volumes and formats whose label
    /// cannot change, DEV-016).
    func volumeRenameState(_ node: NavigationNode) -> CommandState {
        app.dispatcher.state(of: .fileRename, in: nodeContext(node, surface: .contextMenu))
    }

    /// Whether a tag row can be renamed in place (MAC-G020): the tag is in the registry and
    /// ExplorerCommands accepts a new name for it (the commit sends `nav.renameTag`).
    private func canRenameTag(_ node: NavigationNode) -> Bool {
        guard node.kind == .tag, case .tag(let ref)? = node.location, app.stores.tags.entry(named: ref.name) != nil else { return false }
        return app.dispatcher.state(of: .navRenameTag, in: nodeContext(node, surface: .pane, payload: .string(ref.name))).isEnabled
    }

    /// The pin rows in order.
    var pinNodes: [NavigationNode] {
        func collect(_ nodes: [NavigationNode]) -> [NavigationNode] {
            nodes.flatMap { node -> [NavigationNode] in
                if node.kind == .pin { return [node] }
                if case .heading = node.kind { return collect(tree.children(of: node.id)) }
                if node.kind == .quickAccessGroup { return tree.children(of: node.id).filter { $0.kind == .pin } }
                return []
            }
        }
        return collect(tree.rootNodes)
    }

    /// Performs a command for a node through the overlay or the dispatcher (with the node's
    /// default payload).
    @discardableResult
    func perform(_ command: CommandID, on node: NavigationNode, surface: CommandSurface, modifiers: CommandModifiers = [],
                 payload: CommandPayload? = nil) -> Bool {
        let source = ChromeMenuCommandSource(app: app, context: nodeContext(node, surface: surface, modifiers: modifiers))
        source.overlay = overlay(for: node)
        source.defaultPayloads = nodePayloads(for: node)
        return source.perform(command, commandPayload: payload)
    }

    // MARK: Keyboard (PANE-022, PANE-023, MENUS-G13)

    /// The commands a key in the tree applies to the focused node rather than to the item list.
    static let nodeCommands: Set<CommandID> = [
        .fileOpen, .fileOpenInNewTab, .fileOpenInNewWindow, .fileRename, .fileMoveToTrash, .fileDeletePermanently, .fileProperties, .fileQuickLook,
        .fileQuickLookFullScreen, .windowShowContextMenu, .navExpand, .navCollapse, .navExpandAll, .navCollapseAll, .navMovePinUp, .navMovePinDown,
        .editCut, .editCopy, .editPaste, .editCopyAsPath, .fileNewFolder, .filePinToQuickAccess, .driveEject,
    ]

    /// Handles a key: the tree's own arrows, then the bindings of the tree scope. Returns whether
    /// the key was handled.
    func handleKeyDown(_ event: NSEvent) -> Bool {
        if renameField != nil { return false }
        let flags = event.modifierFlags.chromeRelevant
        if event.keyCode == ChromeKeyCode.escape, cancelRunningExpansion() { return true }
        if event.keyCode == ChromeKeyCode.tab, flags.subtracting(.shift).isEmpty {
            // ⇥ / ⇧⇥ follow the window's ⇥ order (A11Y-G047): the content view after the pane,
            // the command bar or the search field before it.
            if flags.contains(.shift) { view.window?.selectPreviousKeyView(outlineView) } else { view.window?.selectNextKeyView(outlineView) }
            return true
        }
        guard let chord = KeyChord(keyEvent: event) else { return false }
        let inTrash: Bool = if case .trash? = windowModel.activeTab?.location { true } else { false }
        guard let command = app.keyBindings.command(for: chord, focus: .navigationTree, inTrash: inTrash) else { return false }
        return perform(command, keyModifiers: CommandModifiers(flags))
    }

    /// Handles a key equivalent while the tree has focus (⌘⌫, ⌘C … act on the node, PANE-025).
    func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        guard renameField == nil, event.type == .keyDown, let chord = KeyChord(keyEvent: event) else { return false }
        let inTrash: Bool = if case .trash? = windowModel.activeTab?.location { true } else { false }
        guard let command = app.keyBindings.command(for: chord, focus: .navigationTree, inTrash: inTrash),
              Self.nodeCommands.contains(CommandCatalog.canonicalID(for: command)) else { return false }
        return perform(command, keyModifiers: CommandModifiers(event.modifierFlags))
    }

    /// Whether Select All (⌘A in the tree) can select more items of the active tab.
    var canSelectAllItems: Bool {
        guard renameField == nil else { return false }
        let context = app.dispatcher.context(for: windowModel, surface: .keyboard, modifiers: [], focus: .navigationTree)
        return app.dispatcher.state(of: .selectAll, in: context).isEnabled
    }

    /// Select All while the tree has focus: selects every item of the open folder and moves the
    /// focus to the item list, so ⌘C, ⌘⌫ … that follow act on those items, not on the tree's row.
    /// Returns whether it selected anything.
    func selectAllItems() -> Bool {
        guard canSelectAllItems, let tab = windowModel.activeTab else { return false }
        tab.selection.selectAll()
        tab.browserView?.focusItemList()
        return true
    }

    private func perform(_ command: CommandID, keyModifiers: CommandModifiers) -> Bool {
        let id = CommandCatalog.canonicalID(for: command)
        guard Self.nodeCommands.contains(id), let node = selectedNode ?? currentNodeID.flatMap(tree.node) else {
            // Window-level commands (go.back, F6 …) keep the tab's context.
            let dispatcher = app.dispatcher
            let context = dispatcher.context(for: windowModel, surface: .keyboard, modifiers: keyModifiers, focus: .navigationTree)
            Task { await dispatcher.perform(id, in: context) }
            return true
        }
        // The arrows and the recursive keys navigate the tree itself (PANE-022, PANE-023): → on an
        // expanded node moves to its first child, ← on a collapsed one to its parent, and the
        // recursive expansion runs with the pane's progress and ⎋.
        switch id {
        case .navExpand: expand(node, moveToChild: true)
        case .navCollapse: collapse(node, moveToParent: true)
        case .navExpandAll where node.isExpandable: expandAll(node)
        case .navCollapseAll: collapseAll(node)
        case .fileMoveToTrash where node.kind == .workspace, .fileDeletePermanently where node.kind == .workspace:
            perform(.workspaceDelete, on: node, surface: .keyboard)
        case .fileMoveToTrash where node.serverTarget != nil, .fileDeletePermanently where node.serverTarget != nil:
            // A way in has no entry of its own to remove; the sheet of the server does it.
            perform(node.kind == .serverWay ? .serverEdit : .serverRemove, on: node, surface: .keyboard)
        case .fileQuickLook, .fileQuickLookFullScreen:
            // Space on a row without a folder (This Mac, Home, Gallery, Network, Tags, the Trash
            // root) has nothing to preview: the user hears the alert sound and reads why
            // (MAC-G008, A11Y-G121), the key is not swallowed silently.
            if !perform(id, on: node, surface: .keyboard, modifiers: keyModifiers), quickLookItem(for: node) == nil {
                reportNothingToPreview()
            }
        default: perform(id, on: node, surface: .keyboard, modifiers: keyModifiers)
        }
        return true
    }

    /// "Nothing to preview" / „Keine Vorschau verfügbar“ in the window's status bar, announced,
    /// with the alert sound (the item list's Quick Look says the same, MAC-G008).
    func reportNothingToPreview() {
        app.feedback.report(QuickLookItemResolver.nothingToPreviewText, category: .feedback, kind: .error, windowID: windowModel.id, beep: true,
                            priority: .low)
    }

    /// → : expands a collapsed node, else moves to its first child (PANE-022).
    func expand(_ node: NavigationNode, moveToChild: Bool) {
        guard let row = rows[node.id] else { return }
        if node.isExpandable, !outlineView.isItemExpanded(row) {
            outlineView.expandItem(row)
        } else if moveToChild, outlineView.isItemExpanded(row) {
            let index = outlineView.row(forItem: row)
            if index + 1 < outlineView.numberOfRows, outlineView.parent(forItem: outlineView.item(atRow: index + 1)) as? NavigationRow === row,
               self.node(atRow: index + 1) != nil {
                outlineView.selectRowIndexes(IndexSet(integer: index + 1), byExtendingSelection: false)
                outlineView.scrollRowToVisible(index + 1)
            }
        }
    }

    /// ← : collapses an expanded node, else moves to its parent (PANE-022).
    func collapse(_ node: NavigationNode, moveToParent: Bool) {
        guard let row = rows[node.id] else { return }
        if outlineView.isItemExpanded(row) {
            outlineView.collapseItem(row)
        } else if moveToParent, let parent = outlineView.parent(forItem: row) as? NavigationRow, !parent.isHeading {
            let index = outlineView.row(forItem: parent)
            if index >= 0 {
                outlineView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                outlineView.scrollRowToVisible(index)
            }
        }
    }

    /// Keypad `*`, ⌥→, ⌥-click: expands everything below a node, breadth-first and asynchronous,
    /// stopping at 10,000 rows with "Continue expanding?" (PANE-023); ⎋ cancels.
    func expandAll(_ node: NavigationNode, rowLimit: Int = 10_000) {
        expansionTask?.cancel()
        activities.end(expansionActivity)
        expansionActivity = activities.begin(.treeExpansion)
        let tree = tree
        expansionTask = Task { [weak self] in
            let result = await tree.expandRecursively(node.id, rowLimit: rowLimit)
            guard let self else { return }
            self.activities.end(self.expansionActivity)
            self.expansionActivity = nil
            self.expansionTask = nil
            guard let result, !Task.isCancelled, !result.wasCancelled, result.reachedLimit else { return }
            await self.askToContinueExpanding(node, message: result.limitMessage, rowLimit: rowLimit)
        }
    }

    private func askToContinueExpanding(_ node: NavigationNode, message: String?, rowLimit: Int) async {
        guard let dialogs = app.dialogs else { return }
        let request = AlertRequest(message: loc("navigationPane.expand.continue"), informativeText: message,
                                   buttons: [AlertButton(id: "continue", title: loc("navigationPane.expand.continueButton"), role: .default), .cancel])
        let answer = await dialogs.showAlert(request, anchor: .window(windowModel.id))
        if answer.buttonID == "continue" { expandAll(node, rowLimit: rowLimit) }
    }

    /// Waits for a running recursive expansion (tests).
    func waitForExpansion() async {
        while let task = expansionTask { await task.value }
    }

    /// ⎋ during a recursive expansion cancels it. Returns whether one was running.
    @discardableResult
    func cancelRunningExpansion() -> Bool {
        guard let expansionTask else { return false }
        expansionTask.cancel()
        self.expansionTask = nil
        activities.end(expansionActivity)
        expansionActivity = nil
        return true
    }

    /// ⌥←, keypad-free recursive collapse.
    func collapseAll(_ node: NavigationNode) {
        tree.collapseAll(below: node.id)
    }

    // MARK: Context menus (§5.19)

    /// Shows the menu of a row (-1: the pane background, PANE-036).
    func showContextMenu(forRow index: Int, invocation: ContextMenuPresenter.Invocation) {
        if let node = node(atRow: index) {
            showContextMenu(for: node, invocation: invocation)
        } else {
            let context = app.dispatcher.contextMenuContext(tab: windowModel.activeTab, window: windowModel, targetKind: .navigationBackground)
            menus.present(kind: .navigationBackground, context: context, invocation: invocation, in: outlineView)
        }
    }

    /// Shows a node's menu; `nil` invocation opens it at the node's row (keyboard).
    func showContextMenu(for node: NavigationNode, invocation: ContextMenuPresenter.Invocation?) {
        guard let kind = NavigationNodeFacts.targetKind(of: node, volumes: volumeLookup) else { return }
        let index = rowIndex(of: node.id)
        let invocation = invocation ?? .keyboard(anchorRect: index >= 0 ? outlineView.rect(ofRow: index) : outlineView.visibleRect,
                                                 modifierFlags: NSApp?.currentEvent?.modifierFlags ?? [])
        var extraFacts: Set<MenuLayout.Fact> = []
        if tree.isExpanded(node.id) { extraFacts.insert(.nodeExpanded) }
        if case .heading = node.kind { extraFacts.insert(.sectionHeading) }
        var sections = ContextMenuDynamicSections()
        if node.kind == .tag, case .tag(let ref)? = node.location {
            if app.stores.tags.entries.contains(where: { $0.tagRef == ref && $0.favoriteSlot != nil }) { extraFacts.insert(.favoriteTag) }
            let current = node.tagColor ?? ref.color
            sections.providers[.tagColors] = { _ in Self.tagColorEntries(checked: current) }
        }
        let context = nodeContext(node, surface: .contextMenu)
        menus.present(kind: kind, context: context, extraFacts: extraFacts, overlay: overlay(for: node), defaultPayloads: nodePayloads(for: node),
                      sections: sections, invocation: invocation, in: outlineView)
    }

    /// Tag Color ▸ of a tag row: None, then the Finder colours in Finder's order, the tag's colour
    /// checked; the payload is the colour's raw value (`nav.tagColor`, MAC-G020).
    static func tagColorEntries(checked: TagColor) -> [DynamicMenuEntry] {
        let colors: [TagColor] = [.none, .red, .orange, .yellow, .green, .blue, .purple, .gray]
        return colors.map { color in
            let title = TagMatcher.colorName(for: color) ?? loc("navigationPane.tagColor.none")
            let image = color == .none ? nil : NSImage.chromeDot(color: color.systemColor ?? .secondaryLabelColor, diameter: 10, canvas: 14)
            return .item(DynamicMenuItem(title: title, payload: MenuPayload(identifier: String(color.rawValue)), image: image,
                                         check: color == checked ? .on : .off))
        }
    }

    /// ⇧F10 / accessibility Show Menu on the selected row.
    func showContextMenuForSelection() {
        if let node = selectedNode ?? currentNodeID.flatMap(tree.node) {
            showContextMenu(for: node, invocation: nil)
        } else {
            showContextMenu(forRow: -1, invocation: .keyboard(anchorRect: outlineView.visibleRect, modifierFlags: []))
        }
    }

    /// The last context menu shown (tests).
    var lastContextMenu: NSMenu? { menus.lastMenu }
    /// The command source of the last context menu (tests).
    var lastContextMenuSource: ChromeMenuCommandSource? { menus.lastSource }

    // MARK: Headings rotor (A11Y-G009)

    /// The section headers of the tree for the window's Headings rotor, top to bottom; choosing
    /// one scrolls its row into view.
    public var headingEntries: [RotorEntry] {
        guard isViewLoaded else { return [] }
        return (0..<outlineView.numberOfRows).compactMap { index -> RotorEntry? in
            guard let row = outlineView.item(atRow: index) as? NavigationRow, row.isHeading, let node = row.node else { return nil }
            let nodeID = node.id
            return RotorEntry(id: "heading:navigationPane:" + nodeID, label: node.title) { [weak self] in
                guard let self else { return nil }
                let current = self.rowIndex(of: nodeID)
                guard current >= 0 else { return nil }
                self.outlineView.scrollRowToVisible(current)
                return self.outlineView.view(atColumn: 0, row: current, makeIfNecessary: true)
            }
        }
    }

    // MARK: Accessibility actions (A11Y-G007)

    private static func accessibilityAction(_ name: String, _ body: @escaping @MainActor () -> Void) -> NSAccessibilityCustomAction {
        NSAccessibilityCustomAction(name: AccessibleControlLabel.removingEllipsis(name)) {
            MainActor.assumeIsolated { body() }
            return true
        }
    }

    /// Move Up and Move Down of a section, as far as it can move (PANE-169), and the menu.
    private func headingAccessibilityActions(for node: NavigationNode) -> [NSAccessibilityCustomAction] {
        guard case .heading(let section) = node.kind else { return [] }
        let moves = [(CommandID.navMoveSectionUp, -1), (.navMoveSectionDown, 1)].filter { tree.canMoveSection(section, by: $0.1) }
        return moves.map { command, _ in
            Self.accessibilityAction(CommandCatalog.title(of: command)) { [weak self] in _ = self?.perform(command, on: node, surface: .pane) }
        } + [Self.accessibilityAction(loc("navigationPane.accessibility.showMenu")) { [weak self] in self?.showContextMenu(for: node, invocation: nil) }]
    }

    private func accessibilityActions(for node: NavigationNode) -> [NSAccessibilityCustomAction] {
        guard node.isSelectable else { return [] }
        var actions: [NSAccessibilityCustomAction] = []
        func add(_ command: CommandID, _ body: @escaping @MainActor () -> Void) {
            actions.append(Self.accessibilityAction(CommandCatalog.title(of: command), body))
        }
        add(.fileOpen) { [weak self] in self?.open(node, gesture: .primary, modifiers: []) }
        add(.fileOpenInNewTab) { [weak self] in self?.open(node, gesture: .openInNewTab, modifiers: []) }
        add(.fileOpenInNewWindow) { [weak self] in self?.open(node, gesture: .openInNewWindow, modifiers: []) }
        if node.capabilities.canPin || node.capabilities.canUnpin {
            let title = node.capabilities.canUnpin ? CommandCatalog.descriptor(for: .filePinToQuickAccess)?.title(for: .variant(.alternate)) : nil
            let name = AccessibleControlLabel.removingEllipsis(title ?? CommandCatalog.title(of: .filePinToQuickAccess))
            actions.append(NSAccessibilityCustomAction(name: name) { [weak self] in
                MainActor.assumeIsolated { _ = self?.perform(.filePinToQuickAccess, on: node, surface: .pane) }
                return true
            })
        }
        if node.kind == .workspace {
            for command in [CommandID.workspaceUpdate, .workspaceRename, .workspaceMoveUp, .workspaceMoveDown, .workspaceDelete] {
                add(command) { [weak self] in _ = self?.perform(command, on: node, surface: .pane) }
            }
        }
        if node.serverTarget != nil {
            for command in [CommandID.serverCheckAgain, .serverEdit, .serverMakeDefault, .serverRename, .serverMoveUp, .serverMoveDown, .serverRemove]
            where app.dispatcher.state(of: command, in: nodeContext(node, surface: .contextMenu)).isEnabled {
                add(command) { [weak self] in _ = self?.perform(command, on: node, surface: .pane) }
            }
        }
        if node.kind == .pin {
            add(.navMovePinUp) { [weak self] in _ = self?.perform(.navMovePinUp, on: node, surface: .pane) }
            add(.navMovePinDown) { [weak self] in _ = self?.perform(.navMovePinDown, on: node, surface: .pane) }
        }
        if node.isEjectable {
            actions.append(NSAccessibilityCustomAction(name: tree.ejectAccessibilityLabel(for: node)) { [weak self] in
                MainActor.assumeIsolated { self?.eject(node) }
                return true
            })
        }
        actions.append(NSAccessibilityCustomAction(name: loc("navigationPane.accessibility.showMenu")) { [weak self] in
            MainActor.assumeIsolated { self?.showContextMenu(for: node, invocation: nil) }
            return true
        })
        return actions
    }

    // MARK: Eject (DEV-009)

    /// Ejects a volume node; the row shows a spinner until the command returns.
    func eject(_ node: NavigationNode) {
        guard node.isEjectable, !ejecting.contains(node.id) else { return }
        let context = nodeContext(node, surface: .pane)
        guard app.dispatcher.state(of: .driveEject, in: context).isEnabled else { return }
        ejecting.insert(node.id)
        let index = rowIndex(of: node.id)
        configureCell(atRow: index)
        let dispatcher = app.dispatcher
        Task { [weak self] in
            _ = await dispatcher.perform(.driveEject, in: context)
            guard let self else { return }
            self.ejecting.remove(node.id)
            self.configureCell(atRow: self.rowIndex(of: node.id))
        }
    }

    /// Whether a volume is being ejected (tests).
    func isEjecting(_ nodeID: String) -> Bool { ejecting.contains(nodeID) }

    // MARK: Rename (PANE-025)

    /// Starts renaming a node in place (F2, Rename): the folder or the pin's target folder.
    func beginRename(_ node: NavigationNode) {
        endRename(commit: false)
        let index = rowIndex(of: node.id)
        guard index >= 0, let cell = outlineView.view(atColumn: 0, row: index, makeIfNecessary: true) as? NavigationCellView else { return }
        outlineView.scrollRowToVisible(index)
        let field = FileNameTextField(frame: .zero)
        field.font = cell.titleField.font
        field.fileNameDelegate = self
        // The refusal balloon's announcement goes through the app's AnnouncementCenter (gate,
        // throttle, window scope, accessibility log; A11Y-G020), never posted directly.
        field.balloon.announce = ChromePreviewFeedback.balloonAnnouncement(app: app, windowID: windowModel.id, key: "rename.navigationPane.\(windowModel.id.uuidString)")
        let frame = cell.convert(cell.titleField.frame.insetBy(dx: -2, dy: -2), to: outlineView)
        field.frame = frame
        outlineView.addSubview(field)
        renameField = field
        renamingNode = node
        // A volume edits its label (the whole name is selected, DEV-016).
        let name = node.kind == .volume ? volumeName(of: node) : node.item.name
        let selection = node.kind == .volume ? name.startIndex..<name.endIndex : FileNameTextField.stemRange(of: name, isFolder: true)
        field.beginEditing(name: name, selecting: selection)
    }

    /// The label of a volume row's volume (the app's volume list, else the row's title).
    private func volumeName(of node: NavigationNode) -> String {
        guard let url = node.folderURL ?? node.location?.folderURL, let volume = app.volumes.volume(mountedAt: url) else { return node.title }
        return volume.name
    }

    /// The node being renamed (tests).
    var renamingNodeID: String? { renamingNode?.id }
    /// The rename field (tests).
    var activeRenameField: FileNameTextField? { renameField }

    fileprivate func endRename(commit: Bool, name: String? = nil) {
        guard let field = renameField, let node = renamingNode else { return }
        renameField = nil
        renamingNode = nil
        field.removeFromSuperview()
        view.window?.makeFirstResponder(outlineView)
        if node.kind == .volume {
            // Rename Volume… (DEV-016, PANE-031): ExplorerCommands validates the label (length,
            // FAT upper case, refused characters with the balloon's message) and renames the
            // volume as one undo step; ⎋ renames nothing.
            guard commit, let name, !name.isEmpty, name != volumeName(of: node) else { return }
            let context = nodeContext(node, surface: .contextMenu, payload: .string(name))
            let dispatcher = app.dispatcher
            Task { _ = await dispatcher.perform(.fileRename, in: context) }
            return
        }
        guard commit, let name, name != node.item.name, !name.isEmpty else { return }
        if node.kind == .tag {
            // Rename Tag… (MAC-G020): ExplorerCommands renames the registry entry and every item.
            let context = nodeContext(node, surface: .pane, payload: .string(name))
            let dispatcher = app.dispatcher
            Task { _ = await dispatcher.perform(.navRenameTag, in: context) }
            return
        }
        if node.kind == .workspace {
            let context = nodeContext(node, surface: .pane, payload: .string(name))
            let dispatcher = app.dispatcher
            Task { _ = await dispatcher.perform(.workspaceRename, in: context) }
            return
        }
        if node.serverTarget != nil {
            let context = nodeContext(node, surface: .pane, payload: .string(name))
            let dispatcher = app.dispatcher
            Task { _ = await dispatcher.perform(.serverRename, in: context) }
            return
        }
        guard let url = node.folderURL else { return }
        let origin = OperationOrigin(windowID: windowModel.id, tabID: windowModel.activeTab?.id, selectsResults: false, renamesResult: false)
        let app = app
        Task { _ = await app.operations.submit(.rename(item: url, newName: name), origin: origin) }
    }

    // MARK: Quick Look (MAC-G001)

    /// The pane's Quick Look controller: the panel shows the focused row's folder while the
    /// tree is first responder.
    private(set) lazy var quickLook: QuickLookPanelController = {
        let controller = QuickLookPanelController(panelProvider: dependencies.quickLookPanelProvider)
        controller.host = self
        // "<name>, 2 of 5" and the panel's failures reach the app's announcements and user
        // feedback (A11Y-G020, A11Y-G121).
        controller.feedback = ChromePreviewFeedback.make(app: app, windowID: windowModel.id, key: "quickLook.navigationPane")
        return controller
    }()

    /// The item of a row the panel can show: the row's folder (virtual rows have none).
    func quickLookItem(for node: NavigationNode) -> QuickLookItem? {
        guard let url = node.folderURL ?? node.location?.folderURL, url.isFileURL else { return nil }
        return QuickLookItem(itemID: node.item.id, url: url, title: node.kind == .volume ? volumeName(of: node) : node.title)
    }

    /// The snapshot of a row (one item, the selection model).
    func quickLookSnapshot(for node: NavigationNode?) -> QuickLookSnapshot? {
        guard let node, let item = quickLookItem(for: node) else { return nil }
        return QuickLookSnapshot(items: [item], startIndex: 0, model: .selection)
    }

    /// Space on a row: opens the panel on the row's folder, or closes it.
    @discardableResult
    func toggleQuickLook(for node: NavigationNode) -> Bool {
        quickLook.toggle(snapshot: quickLookSnapshot(for: node))
    }

    /// ⌥Space on a row: the panel in full screen.
    @discardableResult
    func openQuickLook(for node: NavigationNode, fullScreen: Bool) -> Bool {
        quickLook.open(snapshot: quickLookSnapshot(for: node), fullScreen: fullScreen)
    }

    /// The tree took control of the panel (`beginPreviewPanelControl`, also from tests with a
    /// fake panel): the panel shows the selected row's folder.
    func takeQuickLookControl(of panel: any QuickLookPanelProtocol) {
        quickLook.begin(panel)
        quickLookSelectionChanged()
    }

    /// The tree's selection changed while it controls the panel: the panel follows the row.
    func quickLookSelectionChanged() {
        guard quickLook.hasControl else { return }
        quickLook.selectionDidChange(quickLookSnapshot(for: selectedNode))
    }

    /// The tree became first responder: an open panel asks the responder chain for its
    /// controller again, so the tree takes it over (MAC-G001).
    func quickLookControlMayHaveMoved() {
        guard !quickLook.hasControl, dependencies.visibleQuickLookPanel() != nil else { return }
        quickLookControlRequests += 1
        RunLoop.main.perform { [weak self] in
            MainActor.assumeIsolated { self?.dependencies.visibleQuickLookPanel()?.updateController() }
        }
    }

    /// How often the tree asked an open panel to look for its controller (tests).
    private(set) var quickLookControlRequests = 0

    // MARK: New Folder (OPS-099)

    /// Creates "New folder" inside a node, expands it and starts renaming the new row; the
    /// content area does not navigate.
    func newFolder(in node: NavigationNode) {
        guard let folder = node.folderURL, node.capabilities.canPaste else { return }
        let origin = OperationOrigin(windowID: windowModel.id, tabID: nil, selectsResults: false, renamesResult: false)
        let app = app
        let tree = tree
        Task { [weak self] in
            guard let state = await app.operations.perform(.newFolder(in: folder, name: nil), origin: origin),
                  let created = state.outcome?.createdItems.first else { return }
            await tree.expandAndWait(node.id)
            tree.refresh()
            await tree.expandAndWait(node.id)
            guard let self else { return }
            let path = Location.normalizedPath(created.standardizedFileURL.path(percentEncoded: false))
            guard let child = tree.children(of: node.id).first(where: { $0.folderURL.map { Location.normalizedPath($0.path(percentEncoded: false)) } == path }) else { return }
            self.isSyncing += 1
            self.syncExpansion(of: nil)
            self.isSyncing -= 1
            self.select(nodeID: child.id, scrolls: true)
            self.beginRename(child)
        }
    }

    // MARK: Focus

    /// Focuses the tree (F6): the selected or current row, else the first row.
    @discardableResult
    public func focusTree() -> Bool {
        guard let window = view.window else { return false }
        if outlineView.selectedRow < 0, let first = (0..<outlineView.numberOfRows).first(where: { node(atRow: $0)?.isSelectable == true }) {
            isSyncing += 1
            outlineView.selectRowIndexes(IndexSet(integer: first), byExtendingSelection: false)
            isSyncing -= 1
        }
        return window.makeFirstResponder(outlineView)
    }

    // MARK: Drag sources (PANE-039)

    public func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard let row = item as? NavigationRow, let node = row.node else { return nil }
        let pasteboardItem = NSPasteboardItem()
        var hasContent = false
        if node.capabilities.canDrag, let url = node.folderURL {
            pasteboardItem.setString(url.absoluteString, forType: .fileURL)
            hasContent = true
        }
        if node.kind == .pin, let pinID = node.pinID {
            pasteboardItem.setString(pinID.uuidString, forType: Self.pinPasteboardType)
            hasContent = true
        }
        switch node.serverTarget {
        case .server(let id)?:
            pasteboardItem.setString("server:" + id.uuidString, forType: Self.serverPasteboardType)
            hasContent = true
        case .group(let id)?:
            pasteboardItem.setString("group:" + id.uuidString, forType: Self.serverPasteboardType)
            hasContent = true
        default:
            break
        }
        if case .heading(let section) = node.kind {
            pasteboardItem.setString(section.rawValue, forType: Self.sectionPasteboardType)
            hasContent = true
        }
        return hasContent ? pasteboardItem : nil
    }

    public func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forItems draggedItems: [Any]) {
        let nodes = draggedItems.compactMap { ($0 as? NavigationRow)?.node }
        self.outlineView.draggedVolume = nodes.contains { $0.kind == .volume }
    }

    public func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        self.outlineView.draggedVolume = false
    }

    // MARK: Drops (PANE-026, PANE-028, OPS-033, MAC-G021)

    /// What a validated drop does.
    enum DropPlan: Equatable {
        /// Onto a node.
        case onto(NavigationNode, DropDecision)
        /// Pins folders at a pin index.
        case pin(index: Int, urls: [URL])
        /// Reorders a pin.
        case movePin(UUID, index: Int)
        /// Moves a server to a position of a group, `nil`: without a group (SRV-002).
        case moveServer(UUID, group: UUID?, index: Int)
        /// Moves a group of servers.
        case moveServerGroup(UUID, index: Int)
        /// Moves a section to a gap between the listed ones (PANE-169).
        case moveSection(NavigationSection, gap: Int)
        /// Refused.
        case refused

        static func == (lhs: DropPlan, rhs: DropPlan) -> Bool {
            switch (lhs, rhs) {
            case (.onto(let a, let x), .onto(let b, let y)): a.id == b.id && x == y
            case (.pin(let a, let x), .pin(let b, let y)): a == b && x == y
            case (.movePin(let a, let x), .movePin(let b, let y)): a == b && x == y
            case (.moveServer(let a, let g, let x), .moveServer(let b, let h, let y)): a == b && g == h && x == y
            case (.moveServerGroup(let a, let x), .moveServerGroup(let b, let y)): a == b && x == y
            case (.moveSection(let a, let x), .moveSection(let b, let y)): a == b && x == y
            case (.refused, .refused): true
            default: false
            }
        }
    }

    /// The plan of a drop at an outline position.
    func dropPlan(for info: any NSDraggingInfo, item: Any?, childIndex: Int) -> DropPlan {
        let pasteboard = info.draggingPasteboard
        if ChromeDropSupport.isTabDrag(pasteboard) { return .refused }
        if let section = Self.draggedSection(on: pasteboard) {
            let gap = sectionGap(at: outlineView.convert(info.draggingLocation, from: nil))
            return tree.canMoveSection(section, toGap: gap) ? .moveSection(section, gap: gap) : .refused
        }
        let parentRow = item as? NavigationRow
        if let dragged = pasteboard.string(forType: Self.serverPasteboardType) { return serverDropPlan(dragged, onto: parentRow?.node, childIndex: childIndex) }
        if childIndex != NSOutlineViewDropOnItemIndex {
            let parentID = parentRow?.node?.id
            guard let pinIndex = tree.pinInsertionIndex(parentID: parentID, childIndex: childIndex) else { return .refused }
            if let raw = pasteboard.string(forType: Self.pinPasteboardType), let pinID = UUID(uuidString: raw) {
                // The insertion index counts the moved pin; the store takes its final index.
                let source = pinNodes.firstIndex { $0.pinID == pinID }
                let destination = source.map { pinIndex > $0 ? pinIndex - 1 : pinIndex } ?? pinIndex
                guard destination != source else { return .refused }
                return .movePin(pinID, index: destination)
            }
            let urls = ChromeDropSupport.fileURLs(in: pasteboard)
            // Only folders can be pinned (files go to Favorites, PANE-006).
            guard !urls.isEmpty, urls.allSatisfy({ $0.hasDirectoryPath || app.volumes.volume(mountedAt: $0) != nil }) else { return .refused }
            return .pin(index: pinIndex, urls: urls)
        }
        guard let row = parentRow, let node = row.node, !row.isPlaceholder else { return .refused }
        if pasteboard.string(forType: Self.pinPasteboardType) != nil, ChromeDropSupport.fileURLs(in: pasteboard).isEmpty { return .refused }
        let target = dropSupport.dropTarget(for: node.dropDestination)
        if dependencies.events.pressedMouseButtons & 0b10 != 0 { isSecondaryButtonDrag = true }
        let decision = dropSupport.decision(for: info, target: target, isSecondaryButton: isSecondaryButtonDrag)
        guard !decision.isRefused else { return .refused }
        return .onto(node, decision)
    }

    /// The section whose heading is dragged (PANE-169).
    static func draggedSection(on pasteboard: NSPasteboard) -> NavigationSection? {
        pasteboard.string(forType: sectionPasteboardType).flatMap(NavigationSection.init(rawValue:))
    }

    /// The gap between the sections that is nearest to a point: a dragged section never lands
    /// inside another one, wherever the pointer is.
    func sectionGap(at point: NSPoint) -> Int {
        let roots = tree.rootNodes
        for (gap, span) in tree.sectionSpans.enumerated() {
            let first = rowIndex(of: roots[span.rows.lowerBound].id)
            let below = span.rows.upperBound < roots.count ? rowIndex(of: roots[span.rows.upperBound].id) : outlineView.numberOfRows
            guard first >= 0, below > first else { continue }
            let frame = outlineView.rect(ofRow: first).union(outlineView.rect(ofRow: below - 1))
            if point.y < frame.midY { return gap }
        }
        return tree.sectionSpans.count
    }

    /// Where a dragged server or group lands: between the servers of a group, on a group, among
    /// the servers without one, or between the groups. Nothing else takes them.
    func serverDropPlan(_ dragged: String, onto node: NavigationNode?, childIndex: Int) -> DropPlan {
        let parts = dragged.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]), let node else { return .refused }
        let list = app.servers.list
        let isInside = childIndex != NSOutlineViewDropOnItemIndex
        if parts[0] == "group" {
            guard node.kind == .heading(.servers), isInside, childIndex <= list.groups.count, let source = list.groups.firstIndex(where: { $0.id == id }),
                  childIndex != source, childIndex != source + 1 else { return .refused }
            return .moveServerGroup(id, index: childIndex)
        }
        guard let server = list.server(id) else { return .refused }
        let group: UUID?
        let index: Int
        if case .group(let target)? = node.serverTarget {
            group = target
            index = isInside ? childIndex : list.servers(in: target).count
        } else if node.kind == .heading(.servers) {
            // The groups come first: a server cannot stand between them.
            guard !isInside || childIndex >= list.groups.count else { return .refused }
            group = nil
            index = isInside ? childIndex - list.groups.count : list.servers(in: nil).count
        } else {
            return .refused
        }
        if list.groupID(of: server) == group, let source = list.servers(in: group).firstIndex(where: { $0.id == id }), index == source || index == source + 1 {
            return .refused
        }
        return .moveServer(id, group: group, index: index)
    }

    public func outlineView(_ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        isDragging = true
        var plan = dropPlan(for: info, item: item, childIndex: index)
        if Self.draggedSection(on: info.draggingPasteboard) != nil {
            dropSupport.hideHUD()
            guard case .moveSection(_, let gap) = plan else { return [] }
            // The line stands between two sections, never inside one.
            let spans = tree.sectionSpans
            outlineView.setDropItem(nil, dropChildIndex: gap < spans.count ? spans[gap].insertionIndex : tree.rootNodes.count)
            return .move
        }
        if plan == .refused, index != NSOutlineViewDropOnItemIndex, let row = item as? NavigationRow, row.node != nil {
            // Between rows outside the pins: the drop lands on the row the insertion belongs to.
            outlineView.setDropItem(row, dropChildIndex: NSOutlineViewDropOnItemIndex)
            plan = dropPlan(for: info, item: row, childIndex: NSOutlineViewDropOnItemIndex)
        }
        switch plan {
        case .onto(let node, let decision):
            dropSupport.updateHUD(for: decision, destinationName: node.title)
            return decision.cursorOperation
        case .pin:
            dropSupport.hideHUD()
            return .link
        case .movePin, .moveServer, .moveServerGroup, .moveSection:
            dropSupport.hideHUD()
            return .move
        case .refused:
            dropSupport.hideHUD()
            return []
        }
    }

    public func outlineView(_ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        dropSupport.hideHUD()
        let plan = dropPlan(for: info, item: item, childIndex: index)
        switch plan {
        case .onto(let node, let decision):
            let target = dropSupport.dropTarget(for: node.dropDestination)
            let accepted = dropSupport.acceptDrop(info, onto: target, decision: decision, in: outlineView)
            let pending = dropSupport.pendingDrop
            dropTask = Task { _ = await pending?.value }
            finishDrag()
            return accepted
        case .pin(let pinIndex, let urls):
            let tree = tree
            dropTask = Task { await tree.pinFolders(urls, at: pinIndex) }
            finishDrag()
            return true
        case .movePin(let pinID, let pinIndex):
            tree.movePin(pinID, to: pinIndex)
            finishDrag()
            return true
        case .moveServer(let id, let group, let index):
            finishDrag()
            return app.servers.update(.move, windowID: windowModel.id, tabID: windowModel.activeTab?.id) { $0.moveServer(id, toGroup: group, at: index) }
        case .moveServerGroup(let id, let index):
            finishDrag()
            return app.servers.update(.move, windowID: windowModel.id, tabID: windowModel.activeTab?.id) { $0.moveGroup(id, to: index) }
        case .moveSection(let section, let gap):
            finishDrag()
            return tree.moveSection(section, toGap: gap)
        case .refused:
            finishDrag()
            return false
        }
    }

    /// The last drop's work (tests).
    private(set) var dropTask: Task<Void, Never>?

    public func outlineView(_ outlineView: NSOutlineView, shouldCollapseAutoExpandedItemsForDeposited deposited: Bool) -> Bool { true }

    /// The drag left the pane: nodes expanded by it collapse again (D-34).
    func dragLeftPane() {
        dropSupport.hideHUD()
        finishDrag()
    }

    /// The drag ended anywhere.
    func dragEnded() {
        dropSupport.hideHUD()
        finishDrag()
    }

    private func finishDrag() {
        isSecondaryButtonDrag = false
        guard isDragging else { return }
        isDragging = false
        tree.endDrag()
    }

    // MARK: Spring-loading (PANE-027)

    private let springLoading = SpringLoadingController()

    /// The spring-loading options while a drag hovers a row: tree nodes always spring
    /// (`accessibility.springLoading` decides hover or Space only).
    func springOptions(forRow index: Int, info: any NSDraggingInfo) -> NSSpringLoadingOptions {
        isDragging = true
        guard let node = node(atRow: index), node.isExpandable, !ChromeDropSupport.isTabDrag(info.draggingPasteboard),
              Self.draggedSection(on: info.draggingPasteboard) == nil else { return [] }
        if let row = rows[node.id], outlineView.isItemExpanded(row), !app.settings[AppSettings.Keys.filesDragSpringLoadedFolders] { return [] }
        springLoading.configuration = SpringLoadingController.Configuration(settings: app.settings, environment: dependencies.environment)
        return springLoading.options(for: .navigationNode)
    }

    /// The spring delay elapsed (or Space was pressed) over a row.
    func springActivate(row index: Int) {
        guard let node = node(atRow: index), let row = rows[node.id] else { return }
        let destination = SpringDestination.navigationNode(node.location ?? Location.chromeFolder(node.item.url), nodeID: node.id)
        let action = windowModel.spring.action(for: destination, isSpaceBar: true)
        switch action {
        case .expand:
            guard !outlineView.isItemExpanded(row) else { return }
            isDragging = true
            springExpanding = true
            outlineView.expandItem(row)
            springExpanding = false
        case .navigate:
            let spring = windowModel.spring
            Task { await spring.activate(action, in: nil) }
        default:
            break
        }
    }
}

extension NavigationPaneViewController: FileNameTextFieldDelegate {
    public func fileNameTextField(_ field: FileNameTextField, didEndEditing name: String, with end: FileNameEditEnd) {
        endRename(commit: end != .cancel, name: name)
    }
}
