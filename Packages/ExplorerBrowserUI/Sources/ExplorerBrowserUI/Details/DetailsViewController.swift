import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import OSLog

/// The Details layout (VIEW-007, D-64): a view-based `NSOutlineView` whose columns come from the
/// folder's view settings and the property catalog (VIEW-020 … VIEW-028), with header sorting
/// (VIEW-040, VIEW-042), the header menu (VIEW-021), header filters (VIEW-060, VIEW-062),
/// resizable and reorderable columns (VIEW-024 … VIEW-026), group rows with collapse (VIEW-051,
/// VIEW-052), Compact view and the Details icon size (VIEW-012, VIEWS-G251), and the
/// Windows interaction model of the shared controllers (selection, type-ahead, rename, drag and
/// drop, context menus, info tips).
///
/// Group headers are root items (`outlineView(_:isGroupItem:)`) with the group's members as
/// children; collapsing a group is an outline collapse. Without groups every item is a root leaf
/// and the outline behaves as a plain table. Inline folder expansion (VIEWS-G230 … VIEWS-G236):
/// folder rows show a chevron, the rows of expanded folders follow their folder (indented 16 pt
/// per level by the name cell, the level and expanded state reported by the row view), with
/// the Model's ``InlineExpansion`` as the source of the rows and of the expansion state.
@MainActor
final class DetailsViewController: NSViewController, BrowserLayout, ItemSurface, NSOutlineViewDataSource, NSOutlineViewDelegate, DetailsHeaderActions {
    static let nameCellIdentifier = NSUserInterfaceItemIdentifier("details.nameCell")
    static let valueCellIdentifier = NSUserInterfaceItemIdentifier("details.valueCell")
    static let groupCellIdentifier = NSUserInterfaceItemIdentifier("details.groupCell")
    static let rowViewIdentifier = NSUserInterfaceItemIdentifier("details.row")
    static let groupRowViewIdentifier = NSUserInterfaceItemIdentifier("details.groupRow")

    /// The outline view.
    let outlineView = DetailsOutlineView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    /// The header view.
    let headerView = DetailsHeaderView(frame: NSRect(x: 0, y: 0, width: 600, height: 28))
    private let browserScrollView = BrowserScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    /// The node tree of the current snapshot.
    let tree = DetailsTree()
    /// The context while attached.
    private(set) weak var context: BrowserContext?
    /// The column keys in display order.
    private(set) var columnKeys: [PropertyKey] = []
    /// The focused group header.
    var focusedGroupID: String? {
        didSet { if focusedGroupID != oldValue { updateGroupFocus(old: oldValue) } }
    }
    /// Whether the keyboard focus ring is shown (the last interaction was the keyboard).
    var showsKeyboardFocus = false {
        didSet { if showsKeyboardFocus != oldValue { updateFocusRing() } }
    }
    /// The row under the pointer.
    private(set) var hoveredRow: Int?
    /// The drop-target row (VIEW-145), `-1` for the whole view.
    private(set) var dropTargetRow: Int?
    /// The rows highlighted with the drop target: a folder row and the rows of its expanded
    /// children (VIEWS-G236).
    private(set) var dropTargetBlock: ClosedRange<Int>?
    /// Folder rows a drag expanded in place; they collapse when the drag leaves them (VIEWS-G236).
    private(set) var dragExpandedFolders: [ItemID] = []
    private var expansionTracker: ObservationTracker?
    private var lastExpansionRevision: Int?
    /// Follows the folder-size states (VIEW-029): "Calculating…" and "—" in the Size cells.
    private var folderSizeTracker: ObservationTracker?
    private var lastFolderSizeStates: [ItemID: FolderSizeState] = [:]
    private var lastDescriptionSettings: [String] = []

    /// The settings the rows' accessibility descriptions depend on (verbosity, ↩ renames, the
    /// badge words, the extension of spoken names).
    private var descriptionSettings: [String] {
        guard let context else { return [] }
        return [context.setting(AppSettings.Keys.accessibilityItemDescriptions).rawValue,
                String(context.setting(AppSettings.Keys.keyboardReturnKeyRenames)),
                String(context.setting(AppSettings.Keys.viewIconsQuarantineBadge)),
                String(context.setting(AppSettings.Keys.viewShowFileNameExtensions)),
                context.setting(AppSettings.Keys.viewSizeUnits).rawValue,
                context.setting(AppSettings.Keys.viewDateFormat).rawValue]
    }
    /// The number of full reloads (tests: incremental updates avoid them).
    private(set) var reloadCount = 0
    /// The number of incremental updates.
    private(set) var incrementalUpdateCount = 0

    private var isSyncingSelection = false
    /// The model's selection revision the outline's selection mirrors (VIEW-193).
    private var syncedSelectionRevision: Int?
    private var isApplyingColumns = false
    private var pendingReload = false
    private var columnWidthWork: Task<Void, Never>?
    /// The columns' own widths: the stored ones, date columns widened to their values (D-22).
    private var ownColumnWidths: [PropertyKey: CGFloat] = [:]
    /// The widths last given to the columns: their own widths plus their share of the empty space.
    private var displayedColumnWidths: [PropertyKey: CGFloat] = [:]
    private(set) var presentation = DetailsRowPresentation(iconSize: 16, fontSize: 13, valueFontSize: 13, showsCheckBoxes: false, showsTagDots: true,
                                                      requestsThumbnail: false, showsHiddenItems: false, underline: nil, truncatesInMiddle: false)
    private(set) lazy var sizer = ColumnSizer(controller: self)
    private(set) var filterPopover: HeaderFilterPopover?
    /// The last header menu (tests) and its command source (kept alive with the menu).
    var lastHeaderMenu: NSMenu?
    var lastHeaderMenuSource: DispatcherCommandSource?

    // MARK: BrowserLayout

    var family: BrowserLayoutFamily { .details }
    var viewController: NSViewController { self }
    var surface: any ItemSurface { self }

    /// This Mac in the provider's order: ⇧-ranges follow the displayed order (DEV-001).
    var displayOrder: [ItemID]? {
        guard let context, ProviderOrder.applies(to: context.tab) else { return nil }
        return tree.snapshot.itemIDs
    }

    // MARK: Rotor (A11Y-G009)

    var accessibilityHeadings: [BrowserAccessibilityHeading] {
        tree.snapshot.groups.map { group in
            let groupID = group.id
            return BrowserAccessibilityHeading(id: "group." + groupID, label: group.label) { [weak self] in
                guard let self, let row = self.tree.row(of: .groupHeader(groupID)) else { return nil }
                self.outlineView.scrollRowToVisible(row)
                return self.outlineView.view(atColumn: 0, row: row, makeIfNecessary: true)
            }
        }
    }

    func accessibilityElement(for id: ItemID) -> (any NSAccessibilityElementProtocol)? {
        guard let row = tree.firstRow(of: id) else { return nil }
        outlineView.scrollRowToVisible(row)
        return outlineView.view(atColumn: 0, row: row, makeIfNecessary: true)
    }
    var initialFirstResponder: NSView { outlineView }

    /// The column headers, then the rows: ⇧Tab from the list reaches the headers with Keyboard
    /// navigation on (K13, K15; the header is a key view only then).
    var keyViews: [NSView] { outlineView.headerView == nil ? [outlineView] : [headerView, outlineView] }
    var scrollView: NSScrollView { browserScrollView }
    var itemView: NSView { outlineView }

    var contentInsetsForOverlays: NSEdgeInsets {
        NSEdgeInsets(top: headerView.frame.height, left: 0, bottom: 0, right: 0)
    }

    override func loadView() {
        outlineView.headerView = headerView
        // The item container's identifier (A11Y-G001), the same in every language.
        outlineView.setAccessibilityIdentifier(AccessibilityIdentifier.fileList)
        outlineView.controller = self
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.style = .fullWidth
        outlineView.selectionHighlightStyle = .regular
        outlineView.allowsMultipleSelection = true
        outlineView.allowsEmptySelection = true
        outlineView.allowsColumnReordering = true
        outlineView.allowsColumnResizing = true
        outlineView.allowsColumnSelection = false
        outlineView.allowsTypeSelect = false
        outlineView.floatsGroupRows = false
        outlineView.indentationPerLevel = 0
        outlineView.indentationMarkerFollowsCell = true
        outlineView.autoresizesOutlineColumn = false
        outlineView.autosaveExpandedItems = false
        outlineView.intercellSpacing = NSSize(width: 0, height: 0)
        outlineView.columnAutoresizingStyle = .noColumnAutoresizing
        outlineView.gridStyleMask = []
        // The drop highlight is Design's (ItemStyle on rows, a ring around the view for the
        // folder itself, VIEW-145), not AppKit's.
        outlineView.draggingDestinationFeedbackStyle = .none
        outlineView.registerForDraggedTypes(DragPasteboard.registeredTypes)
        // The rows show the keyboard focus themselves (VIEW-144), not a ring around the list.
        outlineView.focusRingType = .none
        outlineView.setAccessibilityLabel(loc("details.accessibility.label"))
        headerView.actions = self
        browserScrollView.documentView = outlineView
        browserScrollView.hasVerticalScroller = true
        browserScrollView.hasHorizontalScroller = true
        browserScrollView.autohidesScrollers = true
        browserScrollView.borderType = .noBorder
        browserScrollView.drawsBackground = true
        browserScrollView.backgroundColor = .controlBackgroundColor
        browserScrollView.automaticallyAdjustsContentInsets = false
        // The filling columns follow the width of the list: the window, the panes, a legacy
        // scroller that appears (VIEW-025).
        browserScrollView.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(clipViewFrameDidChange(_:)), name: NSView.frameDidChangeNotification,
                                               object: browserScrollView.contentView)
        browserScrollView.onScrollerStyleChange = { [weak self] in self?.fillEmptySpace() }
        view = browserScrollView
    }

    func attach(to context: BrowserContext) {
        loadViewIfNeeded()
        self.context = context
        headerView.accessibilityEnvironment = context.environment.accessibility
        applyViewSettings()
        reloadAll()
        startObservingExpansion()
        startObservingFolderSizes()
    }

    /// Reconfigures the rows whose folder-size state changed (VIEW-029): a package or folder
    /// being measured shows "Calculating…", a dataless cloud folder "—", a measured one its size.
    private func startObservingFolderSizes() {
        guard let context else { return }
        folderSizeTracker?.invalidate()
        let sizes = context.tab.folderSizes
        lastFolderSizeStates = sizes.states
        folderSizeTracker = ObservationTracker.track { [weak self] in
            let states = sizes.states
            guard let self, self.context != nil else { return }
            let previous = self.lastFolderSizeStates
            self.lastFolderSizeStates = states
            let changed = Set(states.keys).union(previous.keys).filter { states[$0] != previous[$0] }
            guard !changed.isEmpty, self.columnKeys.contains(.size) else { return }
            self.refreshRows(of: changed)
        }
    }

    /// Follows the tab's inline expansion (VIEWS-G230): children loaded, folders expanded or
    /// collapsed, the arrangement of a level changed.
    private func startObservingExpansion() {
        guard let context else { return }
        expansionTracker?.invalidate()
        let tab = context.tab
        expansionTracker = ObservationTracker.track { [weak self] in
            let revision = tab.inlineExpansion.revision
            _ = tab.expandedFolders
            guard let self, self.context != nil else { return }
            defer { self.lastExpansionRevision = revision }
            guard self.lastExpansionRevision != nil else { return }
            self.inlineRowsDidChange()
        }
    }

    /// The source of the rows below the root level.
    private var inlineSource: InlineExpansionSource? {
        guard let context else { return nil }
        return InlineExpansionSource(tab: context.tab)
    }

    func detach() {
        filterPopover?.close()
        filterPopover = nil
        columnWidthWork?.cancel()
        // The rows' icon and thumbnail loads stop with the layout (their tasks keep the views alive).
        outlineView.enumerateAvailableRowViews { rowView, _ in
            for column in 0..<rowView.numberOfColumns {
                (rowView.view(atColumn: column) as? NameCellView)?.iconView.clear()
            }
        }
        expansionTracker?.invalidate()
        expansionTracker = nil
        lastExpansionRevision = nil
        folderSizeTracker?.invalidate()
        folderSizeTracker = nil
        lastFolderSizeStates = [:]
        context = nil
    }

    // MARK: Settings

    func viewSettingsDidChange() {
        guard context != nil else { return }
        let previousCollapsed = tree.collapsedGroups
        let previousPresentation = presentation
        applyViewSettings()
        if let tab = context?.tab, tab.contents.collapsedGroups != previousCollapsed {
            applyCollapsedGroups(tab.contents.collapsedGroups)
        }
        // The spoken descriptions follow their settings without reopening the folder (A11Y-G003).
        let descriptions = descriptionSettings
        if presentation != previousPresentation || descriptions != lastDescriptionSettings { refreshVisibleRows() }
        lastDescriptionSettings = descriptions
        // The disclosure triangles follow `view.details.disclosureTriangles` at once (VIEWS-G230).
        if inlineSource?.showsTriangles != tree.showsTriangles { reloadAll() }
    }

    private func applyViewSettings() {
        guard let context else { return }
        let settings = context.tab.viewSettings
        let typography = context.environment.typography
        let textSizes = context.setting(AppSettings.Keys.viewTextSizePerLayout)
        let metrics = Metrics(typography: typography, isCompact: context.setting(AppSettings.Keys.viewCompactView))
        let fontSize = typography.itemNameSize(for: .details, textSizePerLayout: textSizes)
        let iconSize = max(CGFloat(settings.detailsIconSize), metrics.detailsRowIconSize)
        let rowHeight = max(metrics.detailsRowHeight(forFontSize: fontSize), iconSize + 4)
        if outlineView.rowHeight != rowHeight { outlineView.rowHeight = rowHeight }
        // The list of duplicates always has check boxes: they mark the files for the Trash (DEV-209).
        let marksFiles = context.storagePage.duplicates != nil
        let checkBoxes = marksFiles || context.setting(AppSettings.Keys.viewItemCheckBoxes)
        let underline: AppSettings.SingleClickUnderline? = context.setting(AppSettings.Keys.generalClickItems) == .singleClick
            ? context.setting(AppSettings.Keys.generalSingleClickUnderline) : nil
        presentation = DetailsRowPresentation(
            iconSize: iconSize, fontSize: fontSize, valueFontSize: fontSize, showsCheckBoxes: checkBoxes,
            showsTagDots: context.app.volumePolicy.policy(for: context.tab.location).showsTagDots, requestsThumbnail: iconSize >= 32 && settings.showIconPreview
                && !context.setting(AppSettings.Keys.viewAlwaysShowIcons),
            showsHiddenItems: context.showsHiddenItems, underline: underline, truncatesInMiddle: context.setting(AppSettings.Keys.viewTruncateInMiddle)
        )
        outlineView.usesAlternatingRowBackgroundColors = context.setting(AppSettings.Keys.viewDetailsAlternatingRows)
        outlineView.columnAutoresizingStyle = context.setting(AppSettings.Keys.viewDetailsFitColumnsToWindow) ? .uniformColumnAutoresizingStyle : .noColumnAutoresizing
        applyColumns(settings)
        applyHeaderHeight(Self.headerHeight(for: Self.headerFont(typography)))
        (view as? BrowserScrollView)?.applyScrollerInsets()
    }

    /// The column header titles take the app's text size (A11Y-G081): the secondary size
    /// (11 pt at 100 %, the header's own size), scaled like every other text.
    static func headerFont(_ typography: Typography) -> NSFont { typography.font(.secondary) }

    /// The header height for a title font: the 28-pt header at 100 %, growing with the title's
    /// line height so no scaled title is clipped (A11Y-G081, A11Y-G083).
    static func headerHeight(for font: NSFont) -> CGFloat {
        max(defaultHeaderHeight, (Typography.lineHeight(of: font) + 12).rounded(.up))
    }

    /// The header height at 100 %.
    static let defaultHeaderHeight: CGFloat = 28

    /// Gives the header its height and lets the scroll view tile again (the header floats over
    /// the rows, its height is the clip view's top inset).
    private func applyHeaderHeight(_ height: CGFloat) {
        guard abs(headerView.frame.height - height) > 0.5 else { return }
        headerView.setFrameSize(NSSize(width: headerView.frame.width, height: height))
        browserScrollView.tile()
        headerView.needsDisplay = true
        context?.host?.contentInsetsDidChange()
    }

    /// Builds or updates the table columns from the view settings (VIEW-020 … VIEW-025).
    private func applyColumns(_ settings: ViewSettings) {
        guard let context else { return }
        isApplyingColumns = true
        defer { isApplyingColumns = false }
        let columns = settings.columns
        let keys = columns.map(\.key)
        let titleContext: PropertyTitleContext = context.isInTrash ? .trash : .column
        let filters = Dictionary(context.tab.columnFilters.map { ($0.key, $0.isActive) }, uniquingKeysWith: { $0 || $1 })
        let supportsFilters = context.tab.capabilities.supportsFilters
        let sortLevels = Dictionary(settings.sort.enumerated().map { ($0.element.key, ($0.offset + 1, $0.element.ascending)) }, uniquingKeysWith: { first, _ in first })
        let headerFont = Self.headerFont(context.environment.typography)
        var existing = Dictionary(outlineView.tableColumns.map { ($0.identifier.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
        var ownWidths: [PropertyKey: CGFloat] = [:]
        for (index, setting) in columns.enumerated() {
            let identifier = setting.key.rawValue
            let column: NSTableColumn
            if let found = existing.removeValue(forKey: identifier) {
                column = found
            } else {
                column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
                column.headerCell = DetailsHeaderCell(textCell: "")
                column.isEditable = false
                outlineView.addTableColumn(column)
            }
            let descriptor = PropertyCatalog.descriptor(for: setting.key)
            column.minWidth = ColumnSetting.widthRange.lowerBound
            column.resizingMask = [.userResizingMask, .autoresizingMask]
            // A date column at its default width fits its widest value (D-22).
            ownWidths[setting.key] = ColumnWidths.effectiveWidth(
                of: setting.key, storedWidth: CGFloat(setting.width), defaultWidths: ColumnWidths.defaultWidths(of: setting.key, template: settings.template),
                readableDateWidth: ColumnWidths.readableDateWidth(formatter: context.valueFormatter, context: context.valueContext, key: setting.key,
                                                                  fontSize: presentation.valueFontSize)
            )
            let title = descriptor?.title(in: titleContext) ?? setting.key.rawValue
            column.title = title
            column.headerToolTip = setting.key == .attributes ? PropertyCatalog.attributesLegend : title
            if let cell = column.headerCell as? DetailsHeaderCell {
                cell.titleFontSize = headerFont.pointSize
                cell.stringValue = title
                cell.key = setting.key
                cell.alignment = Self.alignment(of: descriptor)
                cell.sort = sortLevels[setting.key].map { (level: $0.0, ascending: $0.1) }
                cell.showsSortIndicator = settings.preset.showsSortIndicator
                cell.isFilterable = supportsFilters && (descriptor?.isFilterable ?? false)
                cell.isFilterActive = filters[setting.key] ?? false
                cell.actions = self
                cell.headerView = headerView
                cell.selectAllState = setting.key == .name && presentation.showsCheckBoxes && context.storagePage.duplicates == nil ? selectAllState : nil
            }
            if let current = outlineView.tableColumns.firstIndex(of: column), current != index {
                outlineView.moveColumn(current, toColumn: index)
            }
        }
        for column in existing.values { outlineView.removeTableColumn(column) }
        if let name = outlineView.tableColumns.first(where: { $0.identifier.rawValue == PropertyKey.name.rawValue }) {
            outlineView.outlineTableColumn = name
        }
        let changedKeys = keys != columnKeys
        columnKeys = keys
        ownColumnWidths = ownWidths
        applyColumnWidths()
        headerView.needsDisplay = true
        // The name cell also shows alias and cloud badges and the tag dots, whatever columns are shown.
        var needed = Set(keys).union([.linkTarget, .cloudStatus])
        if presentation.showsTagDots { needed.insert(.tags) }
        context.tab.metadata.setColumns(needed)
        if changedKeys { refreshVisibleRows() }
    }

    // MARK: Filling the empty space (VIEW-025)

    /// How the columns fill the list, `nil` while they keep their own widths: the feature is off,
    /// or the columns share the window's width changes (`view.details.fitColumnsToWindow`).
    private var columnFill: ColumnFill? {
        guard let context, context.setting(AppSettings.Keys.viewDetailsFillEmptySpace),
              !context.setting(AppSettings.Keys.viewDetailsFitColumnsToWindow) else { return nil }
        let weights = context.setting(AppSettings.Keys.viewDetailsFillWeights)
        return ColumnFill(availableWidth: browserScrollView.fillableWidth - columnMargins,
                          weights: Dictionary(uniqueKeysWithValues: weights.map { (PropertyKey(rawValue: $0.key), $0.value) }))
    }

    /// The room the table's style adds before the first and after the last column; no column's
    /// width contains it.
    private var columnMargins: CGFloat {
        guard outlineView.numberOfColumns > 0 else { return 0 }
        let widths = outlineView.tableColumns.reduce(0) { $0 + $1.width + outlineView.intercellSpacing.width }
        return max(0, outlineView.rect(ofColumn: outlineView.numberOfColumns - 1).maxX - widths)
    }

    /// The widths the columns get: their own widths plus their share of the empty space.
    private func targetColumnWidths() -> [PropertyKey: CGFloat] {
        columnFill?.widths(of: columnKeys.map { ($0, ownColumnWidths[$0] ?? 0) }) ?? ownColumnWidths
    }

    /// Gives the columns their widths, except while the user drags a divider.
    private func applyColumnWidths() {
        guard headerView.resizedColumn < 0 else { return }
        let wasApplying = isApplyingColumns
        isApplyingColumns = true
        defer { isApplyingColumns = wasApplying }
        let widths = targetColumnWidths()
        let changes = outlineView.tableColumns.compactMap { column in
            widths[PropertyKey(rawValue: column.identifier.rawValue)].map { (column: column, width: $0) }
        }
        // Narrower columns first: the columns never exceed the list in between.
        for (column, width) in changes.sorted(by: { $0.width - $0.column.width < $1.width - $1.column.width }) {
            // The limit is for the widths the user chooses; a filled column may exceed it.
            column.maxWidth = max(ColumnSetting.widthRange.upperBound, width)
            if abs(column.width - width) > 0.5 { column.width = width }
        }
        displayedColumnWidths = widths
    }

    /// Fills the list again after its width changed.
    private func fillEmptySpace() {
        guard columnFill != nil else { return }
        applyColumnWidths()
    }

    @objc private func clipViewFrameDidChange(_ notification: Notification) { fillEmptySpace() }

    /// Sets columns' own widths (Size Column to Fit, dragged dividers) and stores them per folder.
    func setOwnColumnWidths(_ widths: [PropertyKey: CGFloat]) {
        ownColumnWidths.merge(widths) { _, new in new }
        applyColumnWidths()
        guard !widths.isEmpty else { return }
        context?.tab.updateView { settings in
            for (key, width) in widths { settings.setWidth(Double(width), forColumn: key) }
        }
    }

    /// The text alignment of a property.
    static func alignment(of descriptor: PropertyDescriptor?) -> NSTextAlignment {
        switch descriptor?.alignment {
        case .trailing?: .right
        case .center?: .center
        default: .left
        }
    }

    /// The Name header's select-all state (VIEW-191).
    private var selectAllState: MenuItemState.Check {
        guard let context else { return .off }
        return CheckboxOverlay.selectAllState(selected: context.tab.selection.count, total: context.tab.contents.counts.visible)
    }

    // MARK: Contents

    /// The most rows whose changes are found by comparing every row's key (re-sorts move rows,
    /// inline rows and groups change in place); larger lists apply changes from the identities
    /// a change names, or reload the visible rows.
    static let maximumKeyedRows = 2_000
    /// The most inserted plus removed rows a change of a large list applies in place; a larger
    /// change (a streamed batch of thousands of hits) reloads the visible rows instead.
    static let maximumIncrementalChanges = 2_048
    /// The number of updates that animated their rows (tests: bursts never animate, VIEW-204).
    private(set) var animatedUpdateCount = 0
    /// The rows the last in-place update inserted and removed, and whether it animated (tests).
    private(set) var lastRowUpdate: (inserted: Int, removed: Int, animated: Bool)?

    /// Rebuilds everything from the model (attach, layout switch, large changes).
    func reloadAll() {
        guard let context else { return }
        if context.rename.isEditing {
            pendingReload = true
            return
        }
        pendingReload = false
        tree.rebuild(snapshot: ProviderOrder.snapshot(context.tab.contents.snapshot, for: context.tab), collapsedGroups: context.tab.contents.collapsedGroups,
                     inline: inlineSource)
        withoutSelectionFeedback { reloadOutline() }
        syncSelection()
    }

    /// Reloads every row: AppKit drops the items it holds and asks for the rows it shows again,
    /// which the tree makes then (O(visible rows) for any list size).
    private func reloadOutline() {
        reloadCount += 1
        tree.outlineDidReload()
        outlineView.reloadData()
    }

    /// Runs structural outline changes without reporting AppKit's selection adjustments back to
    /// the model (the model's selection is the truth; it is mirrored afterwards).
    private func withoutSelectionFeedback(_ changes: () -> Void) {
        let previous = isSyncingSelection
        isSyncingSelection = true
        changes()
        isSyncingSelection = previous
    }

    /// What the rows were before a rebuild: a change is applied against it.
    private struct RowsShape {
        let snapshot: ContentsSnapshot
        let isMaterialized: Bool
        let isDerivedFlat: Bool
        let rowCount: Int
        let collapsedGroups: Set<String>
        /// The rows' keys of a small list.
        let keys: [String]?

        /// Whether a tree shows the same rows: derived from the same arrangement with the same
        /// collapsed groups (only the disclosure states of rows can differ).
        func hasSameDerivedRows(as tree: DetailsTree) -> Bool {
            !isMaterialized && !tree.isMaterialized && snapshot.generation == tree.snapshot.generation && snapshot.count == tree.snapshot.count
                && snapshot.groups == tree.snapshot.groups && rowCount == tree.rowCount && collapsedGroups == tree.collapsedGroups
        }
    }

    /// The rows now, with every row's key when the list has at most ``maximumKeyedRows`` rows.
    private func rowsShape() -> RowsShape {
        RowsShape(snapshot: tree.snapshot, isMaterialized: tree.isMaterialized, isDerivedFlat: tree.isDerivedFlat, rowCount: tree.rowCount,
                  collapsedGroups: tree.collapsedGroups, keys: tree.rowCount <= Self.maximumKeyedRows ? tree.rowKeys() : nil)
    }

    func contentsDidChange(_ change: ContentsChange) {
        guard let context else { return }
        let current = ProviderOrder.snapshot(change.current, for: context.tab)
        if change.cause == .values, tree.replaceSnapshotKeepingStructure(current) {
            // Loaded values of visible rows: only their cells change (VIEWS-G272).
            refreshRows(of: change.updatedIDs.isEmpty ? nil : change.updatedIDs)
            return
        }
        if context.rename.isEditing {
            pendingReload = true
            return
        }
        // Items loaded or changed with the same arrangement: a list whose rows are the
        // snapshot's applies the change from the identities it names (O(changes), VIEW-204).
        let isDataChange = change.cause == .loading || change.cause == .itemsChanged
        let previous = rowsShape()
        settleOutlineBeforeRebuild()
        tree.rebuild(snapshot: current, collapsedGroups: context.tab.contents.collapsedGroups, inline: inlineSource)
        var incremental = false
        withoutSelectionFeedback {
            incremental = applyRowChange(from: previous, change: isDataChange ? change : nil, animated: !change.isCatchUp)
            if !incremental { reloadOutline() }
        }
        if incremental { refreshRows(of: change.updatedIDs.isEmpty ? nil : change.updatedIDs) }
        syncSelection()
        updateSelectAllHeader()
    }

    /// Lets the outline finish its pending work while it and the tree still agree.
    ///
    /// The first `beginUpdates()` of an outline view switches its header to view-based
    /// (`NSTableHeaderView`), which tiles the table and asks the data source for the items of the
    /// rows it knows. Started after the tree was rebuilt, that asks for rows the tree no longer
    /// has (a row removed before the window was ever drawn, for example by a rename onto an
    /// existing name). An empty update block with the old tree does the switch safely; later it
    /// is cheap.
    private func settleOutlineBeforeRebuild() {
        withoutSelectionFeedback {
            outlineView.beginUpdates()
            outlineView.endUpdates()
        }
    }

    /// Applies the rows' change to the outline in place (external changes, VIEW-204; streamed
    /// results, SRCH-020; inline rows, VIEWS-G230); returns `false` when a reload is needed.
    /// `change` is set for data changes with an unchanged arrangement.
    private func applyRowChange(from previous: RowsShape, change: ContentsChange?, animated: Bool) -> Bool {
        // The change applies to the rows shown only when they were built from its previous
        // snapshot (a change deferred while a name was edited is not in between).
        if let change, previous.isDerivedFlat, tree.isDerivedFlat, previous.snapshot.generation == change.previous.generation,
           previous.snapshot.count == change.previous.count {
            if let plan = RowChangePlan.flat(from: previous.snapshot, to: tree.snapshot, change: change, limit: Self.maximumIncrementalChanges) {
                applyRowChanges(removed: plan.removed, inserted: plan.inserted, animated: animated, site: Motion.rowInsertRemove)
                tree.forgetNodes(keys: plan.removedKeys)
                trimNodesIfNeeded()
                return true
            }
        }
        guard let previousKeys = previous.keys, tree.rowCount <= Self.maximumKeyedRows else { return false }
        return applyKeyedChange(from: previousKeys, to: tree.rowKeys(), animated: animated)
    }

    /// Removes and inserts rows; up to ``Motion/maximumAnimatedRowChanges`` changed rows animate
    /// (unless motion is reduced), larger bursts appear at once (VIEW-204).
    private func applyRowChanges(removed: IndexSet, inserted: IndexSet, animated: Bool, site: Motion.Site) {
        guard !removed.isEmpty || !inserted.isEmpty else { return }
        let animates = animated && removed.count + inserted.count <= Motion.maximumAnimatedRowChanges
        let level = context.map { Motion.level(in: $0.environment.accessibility) } ?? .full
        let removeAnimation = animates ? Motion.tableAnimation(for: site, level: level, inserting: false) : []
        let insertAnimation = animates ? Motion.tableAnimation(for: site, level: level, inserting: true) : []
        outlineView.beginUpdates()
        if !removed.isEmpty { outlineView.removeItems(at: removed, inParent: nil, withAnimation: removeAnimation) }
        if !inserted.isEmpty { outlineView.insertItems(at: inserted, inParent: nil, withAnimation: insertAnimation) }
        outlineView.endUpdates()
        incrementalUpdateCount += 1
        // A safety net: rows that do not add up are reloaded rather than shown out of step.
        if outlineView.numberOfRows != tree.rowCount {
            Log.ui.error("Details rows out of step (\(self.outlineView.numberOfRows, privacy: .public) shown, \(self.tree.rowCount, privacy: .public) built): reloading")
            reloadOutline()
        }
        let didAnimate = !removeAnimation.isEmpty || !insertAnimation.isEmpty
        if didAnimate { animatedUpdateCount += 1 }
        lastRowUpdate = (inserted.count, removed.count, didAnimate)
    }

    /// Keeps the tree's nodes bounded while a large list changes in place for a long time (a
    /// stream of search results): the nodes of rows far from the visible ones are made again
    /// when asked for.
    private func trimNodesIfNeeded() {
        guard tree.nodeCount > Self.maximumKeptNodes else { return }
        let visible = outlineView.rows(in: outlineView.visibleRect)
        let margin = max(visible.length, 50)
        let lower = max(0, visible.location - margin)
        let upper = min(tree.rowCount, visible.location + visible.length + margin)
        tree.trimNodes(keepingRows: lower..<max(lower, upper))
    }

    /// The most nodes kept between reloads before the ones far from the visible rows are dropped.
    static let maximumKeptNodes = 4_096

    /// Applies a change of a small list by comparing the rows' keys: a re-sort moves the rows,
    /// a change that keeps the relative order inserts and removes them; `false` otherwise.
    private func applyKeyedChange(from previous: [String], to current: [String], animated: Bool) -> Bool {
        guard previous != current else { return true }
        let previousSet = Set(previous), currentSet = Set(current)
        guard previousSet.count == previous.count, currentSet.count == current.count else { return false }
        if previousSet == currentSet {
            // A re-sort: the rows move with their views, so VoiceOver's element of every item
            // stays the same object (A11Y-G001).
            return applyMoves(from: previous, to: current)
        }
        guard previous.filter(currentSet.contains) == current.filter(previousSet.contains) else { return false }
        let removed = IndexSet(previous.indices.filter { !currentSet.contains(previous[$0]) })
        let inserted = IndexSet(current.indices.filter { !previousSet.contains(current[$0]) })
        applyRowChanges(removed: removed, inserted: inserted, animated: animated, site: Motion.rowInsertRemove)
        tree.forgetNodes(keys: removed.map { previous[$0] })
        return true
    }

    /// The most rows a re-sort moves in place; larger folders reload.
    static let maximumMovedRows = maximumKeyedRows

    /// Moves rows into a new order (the same rows).
    private func applyMoves(from previous: [String], to current: [String]) -> Bool {
        guard current.count <= Self.maximumMovedRows else { return false }
        var order = previous
        var positions = Dictionary(uniqueKeysWithValues: previous.enumerated().map { ($1, $0) })
        outlineView.beginUpdates()
        for (target, key) in current.enumerated() where order[target] != key {
            guard let source = positions[key] else { continue }
            outlineView.moveItem(at: source, inParent: nil, to: target, inParent: nil)
            order.remove(at: source)
            order.insert(key, at: target)
            for index in target...source { positions[order[index]] = index }
        }
        outlineView.endUpdates()
        incrementalUpdateCount += 1
        return true
    }

    /// The rows below the root level changed (VIEWS-G230): a folder expanded or collapsed, its
    /// children loaded or changed. Rows are inserted and removed in place (animated unless
    /// motion is reduced) and the visible cells show the new disclosure states. The Model
    /// reports this after every contents change as well; while no folder row is expanded the
    /// rows stay the same, and only the visible cells are refreshed (SRCH-020).
    func inlineRowsDidChange() {
        guard let context else { return }
        if context.rename.isEditing {
            pendingReload = true
            return
        }
        let current = ProviderOrder.snapshot(context.tab.contents.snapshot, for: context.tab)
        let previous = rowsShape()
        settleOutlineBeforeRebuild()
        tree.rebuild(snapshot: current, collapsedGroups: context.tab.contents.collapsedGroups, inline: inlineSource)
        var incremental = false
        withoutSelectionFeedback {
            incremental = previous.hasSameDerivedRows(as: tree) || applyRowChange(from: previous, change: nil, animated: true)
            if !incremental { reloadOutline() }
        }
        refreshVisibleRows()
        syncSelection()
        if let row = dropTargetRow, row >= 0 { setDropTarget(row: row, block: tree.blockRows(ofRow: row)) }
    }

    /// Continues a reload that waited for the rename editor to close.
    func renameDidEnd() {
        if pendingReload { reloadAll() }
    }

    /// Live scrolling suppresses hover and info tips (VIEW-143).
    func setLiveScrolling(_ scrolling: Bool) {
        outlineView.setLiveScrolling(scrolling)
    }

    /// Collapses or expands groups after the model's collapsed set changed (VIEW-052): the
    /// members' rows of a collapsing group are removed and those of an expanding group inserted
    /// (group headers are rows of their own; the outline has no parent items).
    private func applyCollapsedGroups(_ collapsed: Set<String>) {
        guard tree.isGrouped else {
            tree.flatten(collapsedGroups: collapsed)
            return
        }
        let previous = tree.collapsedGroups
        let toggled = tree.snapshot.groups.map(\.id).filter { previous.contains($0) != collapsed.contains($0) }
        guard !toggled.isEmpty else {
            tree.flatten(collapsedGroups: collapsed)
            return
        }
        var removed = IndexSet()
        for groupID in toggled where collapsed.contains(groupID) {
            if let rows = tree.memberRows(ofGroup: groupID) { removed.insert(integersIn: rows) }
        }
        tree.flatten(collapsedGroups: collapsed)
        var inserted = IndexSet()
        for groupID in toggled where !collapsed.contains(groupID) {
            if let rows = tree.memberRows(ofGroup: groupID) { inserted.insert(integersIn: rows) }
        }
        withoutSelectionFeedback {
            applyRowChanges(removed: removed, inserted: inserted, animated: true, site: Motion.groupCollapse)
        }
        for groupID in toggled {
            if let node = tree.groupNode(groupID), let cell = groupCell(for: node) { configureGroupCell(cell, node: node) }
            NSAccessibility.post(element: outlineView, notification: collapsed.contains(groupID) ? .rowCollapsed : .rowExpanded)
        }
        syncSelection()
    }

    // MARK: Selection

    /// Mirrors the model's selection into the outline (rows of every occurrence of a selected
    /// item) and redraws focus ring and check boxes.
    func syncSelection() {
        guard let context else { return }
        let rows = tree.rows(of: context.tab.selection.selectedIDs)
        isSyncingSelection = true
        if outlineView.selectedRowIndexes != rows { outlineView.selectRowIndexes(rows, byExtendingSelection: false) }
        isSyncingSelection = false
        syncedSelectionRevision = context.tab.selection.revision
        updateFocusRing()
        refreshSelectionState()
        updateSelectAllHeader()
    }

    func selectionDidChange() {
        syncSelection()
        postFocusIfNeeded()
    }

    private var lastPostedFocus: ItemID?

    /// Moves the VoiceOver cursor with the focused item (VIEW-144, A11Y-G029).
    private func postFocusIfNeeded() {
        guard let context, let focused = context.tab.selection.focusedID, focused != lastPostedFocus,
              let row = tree.firstRow(of: focused), let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) else { return }
        lastPostedFocus = focused
        NSAccessibility.post(element: cell, notification: .focusedUIElementChanged)
    }

    private func updateFocusRing() {
        guard let context else { return }
        let focused = context.tab.selection.focusedID
        let focusedRow = focused.flatMap { tree.firstRow(of: $0) }
        let isFirstResponder = outlineView.window?.firstResponder === outlineView
        let differsFromSelection = focused.map { !context.tab.selection.isSelected($0) } ?? false
        // Only after keyboard interaction (never after a click, VIEW-144): on an unselected focused
        // item (⌥-arrows), or on the focused item while the list has keyboard focus.
        let shows = focusedGroupID == nil && showsKeyboardFocus && (differsFromSelection || isFirstResponder)
        outlineView.enumerateAvailableRowViews { rowView, row in
            (rowView as? DetailsRowView)?.showsFocusRing = shows && row == focusedRow
        }
    }

    private func updateGroupFocus(old: String?) {
        for groupID in [old, focusedGroupID].compactMap({ $0 }) {
            guard let node = tree.groupNode(groupID), let cell = groupCell(for: node) else { continue }
            cell.hasKeyboardFocus = groupID == focusedGroupID
            if groupID == focusedGroupID { NSAccessibility.post(element: cell, notification: .focusedUIElementChanged) }
        }
        updateFocusRing()
    }

    private func refreshSelectionState() {
        guard let context else { return }
        let selection = context.tab.selection
        let showsAllBoxes = presentation.showsCheckBoxes && (!selection.isEmpty || context.storagePage.duplicates != nil)
        outlineView.enumerateAvailableRowViews { rowView, row in
            guard let node = self.tree.node(at: row), let id = node.itemID else { return }
            let state = self.visualState(for: id, row: row)
            for column in 0..<rowView.numberOfColumns {
                switch rowView.view(atColumn: column) {
                case let cell as NameCellView:
                    cell.update(state: state)
                    cell.checkBoxVisible = self.presentation.showsCheckBoxes && (showsAllBoxes || row == self.hoveredRow || state.isSelected)
                case let cell as ValueCellView:
                    cell.update(state: state)
                default:
                    break
                }
            }
        }
    }

    private func updateSelectAllHeader() {
        guard presentation.showsCheckBoxes, context?.storagePage.duplicates == nil, let cell = outlineView.tableColumns.first?.headerCell as? DetailsHeaderCell else { return }
        let state = selectAllState
        if cell.selectAllState != state {
            cell.selectAllState = state
            headerView.needsDisplay = true
        }
    }

    private func visualState(for id: ItemID, row: Int) -> ItemVisualState {
        guard let context, let item = tree.node(at: row).flatMap({ tree.item(of: $0) }) else { return ItemVisualState() }
        var state = ItemVisualState(item: item, isCut: context.isCut(item), showsHiddenItems: presentation.showsHiddenItems)
        state.isSelected = context.tab.selection.isSelected(id)
        state.isHovered = row == hoveredRow
        state.isDropTarget = dropTargetBlock?.contains(row) ?? (row == dropTargetRow)
        state.isDimmed = tree.node(at: row)?.isDimmed ?? false
        // An item still being written (another app's progress, MAC-G051; MacExplorer's own
        // transfer, OPS-G005) has a dimmed name.
        if context.progress(of: item) != nil { state.isDimmed = true }
        // Cut ghosting covers the item and its visible descendants (VIEWS-G235).
        if !state.isCut, isInsideCutFolder(row: row) { state.isCut = true }
        return state
    }

    // MARK: Cells

    /// Reconfigures the visible rows (values loaded, settings, appearance) without replacing
    /// their views, so an open rename editor stays.
    func refreshVisibleRows() {
        refreshRows(of: nil)
    }

    private func refreshRows(of ids: Set<ItemID>?) {
        outlineView.enumerateAvailableRowViews { rowView, row in
            guard let node = self.tree.node(at: row) else { return }
            if let groupID = node.groupID {
                _ = groupID
                if let cell = rowView.view(atColumn: 0) as? GroupHeaderView { self.configureGroupCell(cell, node: node) }
                return
            }
            if node.placeholder != nil {
                if let cell = rowView.view(atColumn: 0) as? PlaceholderCellView { self.configurePlaceholderCell(cell, node: node) }
                return
            }
            guard let id = node.itemID, ids?.contains(id) ?? true, let item = self.tree.item(of: node) else { return }
            if let detailsRow = rowView as? DetailsRowView {
                detailsRow.styleEnvironment = self.styleEnvironment
                self.configureDisclosure(of: detailsRow, node: node)
            }
            for column in 0..<rowView.numberOfColumns {
                guard column < self.outlineView.tableColumns.count else { continue }
                let tableColumn = self.outlineView.tableColumns[column]
                switch rowView.view(atColumn: column) {
                case let cell as NameCellView:
                    if cell.renameField == nil { self.configureNameCell(cell, item: item, row: row) }
                case let cell as ValueCellView:
                    self.configureValueCell(cell, item: item, key: PropertyKey(rawValue: tableColumn.identifier.rawValue), row: row)
                default:
                    break
                }
            }
        }
    }

    func invalidateAppearance(of ids: Set<ItemID>) {
        refreshRows(of: ids)
    }

    private var styleEnvironment: ItemStyle.Environment {
        guard let context else { return ItemStyle.Environment() }
        return ItemStyle.Environment(context.environment.accessibility, settings: context.settings)
    }

    private func configureNameCell(_ cell: NameCellView, item: FileItem, row: Int) {
        guard let context else { return }
        let state = visualState(for: item.id, row: row)
        let volume = context.app.volumes.volume(containing: item.url)?.info
        let progress = context.progress(of: item)
        // The ring of a row MacExplorer's transfer is still writing (OPS-G005); another app's
        // progress is shown in the Status column (MAC-G051).
        let iconContent = ItemIconContent(
            item: item, iconSize: presentation.iconSize, isCut: state.isCut, showsHiddenItems: presentation.showsHiddenItems,
            requestsThumbnail: presentation.requestsThumbnail, volume: volume,
            marksQuarantine: context.setting(AppSettings.Keys.viewIconsQuarantineBadge),
            showsFileIconOnThumbnails: context.setting(AppSettings.Keys.viewFileIconOnThumbnails),
            showsCloudBadge: !columnKeys.contains(.cloudStatus) && context.showsCloudBadge(for: item, isHovered: row == hoveredRow),
            progress: progress?.isForeign == false ? progress?.overlay : nil,
            partialCopyLabel: context.partialCopyLabel(of: item)
        )
        cell.onCheckBoxToggle = { [weak self] id in self?.context?.toggleCheckBox(id) }
        let node = tree.node(at: row)
        cell.configure(item: item, displayName: context.nameFormatter.displayName(for: item), presentation: presentation, iconContent: iconContent,
                       state: state, environment: styleEnvironment, imageProvider: context.imageProvider,
                       accessibility: context.environment.accessibility,
                       highlights: context.hitHighlighter?.ranges(in: context.nameFormatter.displayName(for: item)) ?? [],
                       disclosure: node?.disclosure ?? .none, depth: node?.depth ?? 0,
                       mark: context.storagePage.mark(of: item.id), dotColor: context.storagePage.color(of: item))
        cell.checkBoxVisible = presentation.showsCheckBoxes && (cell.mark != nil || state.isSelected || row == hoveredRow || !context.tab.selection.isEmpty)
        // "Report.pdf, downloading, 45 percent" (MAC-G051): the progress comes right after the name.
        let badges = (progress.map { [$0.spokenState] } ?? []) + cell.iconView.accessibilityBadgeStates
            + ItemStyle(state: state, environment: styleEnvironment, shape: .row).accessibilityStates
        let descriptor = AXItemDescriptor(item: item, speech: context.speechContext(for: item),
                                          verbosity: ItemSpeechFormatter.Verbosity(rawValue: context.setting(AppSettings.Keys.accessibilityItemDescriptions).rawValue) ?? .standard,
                                          surface: .detailsNameCell(typeColumnVisible: columnKeys.contains(.type)),
                                          returnKeyRenames: context.setting(AppSettings.Keys.keyboardReturnKeyRenames), badgeStates: badges)
        descriptor.apply(to: cell)
        cell.accessibilityCustomContent = descriptor.makeCustomContent()
        // The custom actions are built when VoiceOver asks (A11Y-G008): the handler states and
        // the selection count are read then, never while rows scroll in.
        cell.accessibilityActionsProvider = { [weak self] in
            guard let self, let context = self.context else { return nil }
            let source = DispatcherCommandSource(app: context.app, context: context.app.dispatcher.contextMenuContext(
                tab: context.tab, targetKind: context.menus.targetKind(for: [item]), clickedItem: item))
            let actionContext = AXItemActions.Context(
                isFolder: item.isFolderLike, targetCount: context.tab.selection.isSelected(item.id) ? context.tab.selection.count : 1,
                clipboardHasFiles: context.app.clipboard.canPaste, showsEnclosingFolder: context.tab.search.isActive,
                offersPinning: item.isFolderLike
            )
            var actions = AXItemActions.makeCustomActions(for: actionContext, commands: source)
            if let disclosure = self.disclosureAction(for: item.id) { actions.insert(disclosure, at: 0) }
            return (actions, source)
        }
    }

    /// Expand Folder / Collapse Folder as a VoiceOver action of a folder row (VIEWS-G230).
    private func disclosureAction(for id: ItemID) -> NSAccessibilityCustomAction? {
        guard let row = tree.firstRow(of: id), let node = tree.node(at: row), node.disclosure.showsChevron else { return nil }
        let command: CommandID = node.disclosure == .expanded ? .viewCollapseFolder : .viewExpandFolder
        return NSAccessibilityCustomAction(name: AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: command))) { [weak self] in
            MainActor.assumeIsolated {
                self?.context?.toggleDisclosure(of: id, recursive: false)
                return true
            }
        }
    }

    /// The row view's level, disclosure state and VoiceOver toggle (VIEWS-G230).
    private func configureDisclosure(of rowView: DetailsRowView, node: DetailsNode) {
        rowView.disclosureLevel = node.depth
        rowView.disclosure = node.disclosure
        guard let id = node.itemID else {
            rowView.onSetDisclosed = nil
            rowView.disclosedByRowProvider = nil
            rowView.disclosedRowsProvider = nil
            return
        }
        rowView.onSetDisclosed = { [weak self] disclosed in
            guard let self, let expansion = self.context?.inlineExpansion else { return }
            if disclosed { expansion.expand([id]) } else { expansion.collapse([id]) }
        }
        rowView.disclosedByRowProvider = { [weak self, weak rowView] in
            guard let self, let rowView else { return nil }
            let row = self.outlineView.row(for: rowView)
            guard row >= 0, let parent = self.tree.parentRow(ofRow: row) else { return nil }
            return self.outlineView.rowView(atRow: parent, makeIfNecessary: false)
        }
        rowView.disclosedRowsProvider = { [weak self, weak rowView] in
            guard let self, let rowView else { return [] }
            let row = self.outlineView.row(for: rowView)
            guard row >= 0, let block = self.tree.blockRows(ofRow: row) else { return [] }
            let depth = self.tree.node(at: row)?.depth ?? 0
            return block.dropFirst().filter { self.tree.node(at: $0)?.depth == depth + 1 }
                .compactMap { self.outlineView.rowView(atRow: $0, makeIfNecessary: false) }
        }
    }

    /// Whether a row lies inside the block of a cut folder (ghosting of descendants, VIEWS-G235).
    private func isInsideCutFolder(row: Int) -> Bool {
        guard let context, context.app.clipboard.hasPendingCut, var parent = tree.parentRow(ofRow: row) else { return false }
        var guardCount = 0
        while guardCount < DetailsTree.maximumDepth {
            guardCount += 1
            if let item = tree.node(at: parent).flatMap({ tree.item(of: $0) }), context.isCut(item) { return true }
            guard let next = tree.parentRow(ofRow: parent) else { return false }
            parent = next
        }
        return false
    }

    /// Shows a placeholder row of an expanded folder (VIEWS-G233).
    private func configurePlaceholderCell(_ cell: PlaceholderCellView, node: DetailsNode) {
        guard let context, let placeholder = node.placeholder else { return }
        let palette = Theme.Palette(increasesTextContrast: context.environment.accessibility.increasesTextContrast,
                                    increasesContrast: context.environment.accessibility.increasesContrast)
        cell.configure(placeholder, depth: node.depth, fontSize: presentation.fontSize, color: palette.secondaryText)
    }

    private func configureValueCell(_ cell: ValueCellView, item: FileItem, key: PropertyKey, row: Int) {
        guard let context else { return }
        let formatter = context.valueFormatter
        let valueContext = context.valueContext
        let extended = context.tab.directory?.extendedValue(of: item.id, key: key)
        let value = extended ?? item.propertyValue(for: key, context: valueContext)
        var text = formatter.string(for: value, key: key, surface: .column, context: valueContext)
        let isPathKey = [PropertyKey.folder, .folderPath, .path, .location].contains(key)
        // Virtual items (tags of All Tags, hosts, drives) have no folder: an empty cell, never "()".
        if isPathKey, VirtualItems.isVirtual(item) { text = "" }
        var spoken: String?
        // A package or folder being measured shows "Calculating…", a dataless cloud folder "—"
        // (VIEW-029); measured sizes arrive as the directory's extended value.
        var sizePlaceholder: String?
        if key == .size, text.isEmpty, let placeholder = context.tab.folderSizes.placeholderText(for: item.id) {
            sizePlaceholder = placeholder
            text = placeholder
        }
        // A value the scheduler still reads reads "Calculating" to VoiceOver, not an empty cell
        // (GATE-R3).
        let isPending = extended == nil && text.isEmpty && context.tab.metadata.valueKeys.contains(key)
        switch value {
        case .size(let bytes):
            spoken = SizeFormatter(units: context.setting(AppSettings.Keys.viewSizeUnits), locale: LocalizationOverride.formattingLocale).spokenString(fromByteCount: bytes)
        case .date(let date):
            spoken = context.setting(AppSettings.Keys.viewDateFormat).spokenString(from: date, locale: LocalizationOverride.formattingLocale,
                                                                                  timeZone: .autoupdatingCurrent, now: Date())
        default:
            spoken = nil
        }
        if isPending { spoken = AccessibleControlLabel.removingEllipsis(SizeFormatter.calculatingText) }
        if let sizePlaceholder {
            spoken = sizePlaceholder == ValueFormatter.unavailableText ? loc("details.accessibility.sizeUnavailable")
                : AccessibleControlLabel.removingEllipsis(sizePlaceholder)
        }
        var toolTip: String? = isPathKey && !VirtualItems.isVirtual(item) ? item.url.deletingLastPathComponent().path(percentEncoded: false) : nil
        // Another app's progress: the Status column shows a bar, the percentage and the
        // publisher's description, or an indeterminate bar (MAC-G051).
        var bar: ValueCellView.Bar?
        if key == .cloudStatus {
            let progress = context.progress(of: item)
            if let progress, progress.isForeign {
                text = progress.statusText
                spoken = progress.spokenStatus
                toolTip = progress.statusText
                bar = ValueCellView.Bar(fraction: progress.fraction, reducesMotion: context.environment.accessibility.reducesMotion)
            } else if progress == nil, let incomplete = context.tab.incompleteDownloadText(of: item.id) {
                // A partial download nobody publishes a progress for (MAC-G052): "Incomplete
                // download", with the bytes of a Safari bundle when its Info.plist names them.
                text = incomplete
                spoken = incomplete
                toolTip = incomplete
            }
        }
        if key == .storageShare { bar = context.storagePage.shareBar(of: item) }
        // A folder an analysis has not measured yet (DEV-206).
        if key == .storageSize, text.isEmpty, item.isFolderLike, let view = context.tab.storageView, context.app.storage.analysis(of: view.root).isRunning {
            text = SizeFormatter.calculatingText
            spoken = AccessibleControlLabel.removingEllipsis(text)
        }
        cell.configure(text: text, spoken: spoken, alignment: Self.alignment(of: PropertyCatalog.descriptor(for: key)), fontSize: presentation.valueFontSize,
                       toolTip: toolTip, state: visualState(for: item.id, row: row), environment: styleEnvironment, bar: bar)
    }

    private func configureGroupCell(_ cell: GroupHeaderView, node: DetailsNode) {
        guard let context, let group = node.group else { return }
        let palette = Theme.Palette(increasesTextContrast: context.environment.accessibility.increasesTextContrast,
                                    increasesContrast: context.environment.accessibility.increasesContrast)
        cell.onToggle = { [weak self] groupID, all in self?.context?.selection.toggleGroup(groupID, allGroups: all) }
        cell.onSelectAll = { [weak self] groupID in self?.context?.selection.selectGroup(groupID) }
        cell.accessibilityActionsProvider = { [weak self] groupID in self?.groupAccessibilityActions(groupID) ?? [] }
        cell.hasKeyboardFocus = focusedGroupID == group.id
        cell.configure(group: group, isCollapsed: tree.collapsedGroups.contains(group.id), typography: context.environment.typography,
                       secondaryColor: palette.secondaryText, reducesMotion: context.environment.accessibility.reducesMotion)
    }

    /// The group header's custom actions (A11Y-G006): Collapse Group / Expand Group, Collapse
    /// All Groups, Expand All Groups.
    private func groupAccessibilityActions(_ groupID: String) -> [NSAccessibilityCustomAction] {
        guard let context else { return [] }
        let collapsed = context.tab.contents.collapsedGroups.contains(groupID)
        let toggleTitle = CommandCatalog.descriptor(for: .groupCollapse)?.title(for: collapsed ? .variant(.alternate) : .standard) ?? CommandCatalog.title(of: .groupCollapse)
        return [
            NSAccessibilityCustomAction(name: AccessibleControlLabel.removingEllipsis(toggleTitle)) { [weak self] in
                MainActor.assumeIsolated {
                    self?.context?.selection.toggleGroup(groupID, allGroups: false)
                    return true
                }
            },
            NSAccessibilityCustomAction(name: AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .groupCollapseAll))) { [weak self] in
                MainActor.assumeIsolated {
                    self?.context?.selection.setAllGroups(collapsed: true)
                    return true
                }
            },
            NSAccessibilityCustomAction(name: AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .groupExpandAll))) { [weak self] in
                MainActor.assumeIsolated {
                    self?.context?.selection.setAllGroups(collapsed: false)
                    return true
                }
            },
        ]
    }

    private func groupCell(for node: DetailsNode) -> GroupHeaderView? {
        guard let row = tree.row(of: node), row < outlineView.numberOfRows else { return nil }
        return outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? GroupHeaderView
    }

    // MARK: NSOutlineViewDataSource

    /// Every row is a root item: group headers are rows of their own, and the rows of expanded
    /// folders follow their folder (the levels are drawn by the cells), so AppKit asks only for
    /// the rows it shows.
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        item == nil ? tree.rowCount : 0
    }

    /// Bounds-safe: AppKit can still ask for a row of the previous structure while it updates
    /// (it gets an empty stand-in, which draws nothing, instead of a trap).
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard item == nil, let node = tree.node(at: index) else {
            Log.ui.error("Details asked for row \(index, privacy: .public) of \(self.tree.rowCount, privacy: .public)")
            return DetailsNode.vacant
        }
        return node
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { false }

    // MARK: NSOutlineViewDelegate

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        (item as? DetailsNode)?.groupID != nil
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        (item as? DetailsNode)?.itemID != nil
    }

    func outlineView(_ outlineView: NSOutlineView, shouldExpandItem item: Any) -> Bool { true }

    func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool { true }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        guard (item as? DetailsNode)?.groupID != nil, let context else { return outlineView.rowHeight }
        return max(outlineView.rowHeight, (context.environment.typography.lineHeight(.headline) + 10).rounded(.up))
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        if (item as? DetailsNode)?.groupID != nil {
            return outlineView.makeView(withIdentifier: Self.groupRowViewIdentifier, owner: self) as? GroupRowView ?? GroupRowView(frame: .zero)
        }
        let rowView = outlineView.makeView(withIdentifier: Self.rowViewIdentifier, owner: self) as? DetailsRowView ?? DetailsRowView(frame: .zero)
        rowView.styleEnvironment = styleEnvironment
        if let given = item as? DetailsNode { configureDisclosure(of: rowView, node: tree.row(of: given).flatMap { tree.node(at: $0) } ?? given) }
        return rowView
    }

    func outlineView(_ outlineView: NSOutlineView, didAdd rowView: NSTableRowView, forRow row: Int) {
        guard let detailsRow = rowView as? DetailsRowView else { return }
        detailsRow.isDropTarget = dropTargetBlock?.contains(row) ?? (row == dropTargetRow)
        detailsRow.dropBlockPosition = dropBlockPosition(of: row)
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        // The row from the tree (AppKit's own lookup scans every row before it).
        guard let given = item as? DetailsNode, let row = tree.row(of: given), let node = tree.node(at: row) else { return nil }
        if node.groupID != nil {
            let cell = outlineView.makeView(withIdentifier: Self.groupCellIdentifier, owner: self) as? GroupHeaderView ?? GroupHeaderView(frame: .zero)
            configureGroupCell(cell, node: node)
            return cell
        }
        if node.placeholder != nil {
            guard tableColumn?.identifier.rawValue == PropertyKey.name.rawValue else { return nil }
            let cell = outlineView.makeView(withIdentifier: PlaceholderCellView.identifier, owner: self) as? PlaceholderCellView ?? PlaceholderCellView(frame: .zero)
            configurePlaceholderCell(cell, node: node)
            return cell
        }
        guard let tableColumn, let fileItem = tree.item(of: node) else { return nil }
        let key = PropertyKey(rawValue: tableColumn.identifier.rawValue)
        if key == .name {
            let cell = outlineView.makeView(withIdentifier: Self.nameCellIdentifier, owner: self) as? NameCellView ?? NameCellView(frame: .zero)
            configureNameCell(cell, item: fileItem, row: row)
            return cell
        }
        let cell = outlineView.makeView(withIdentifier: Self.valueCellIdentifier, owner: self) as? ValueCellView ?? ValueCellView(frame: .zero)
        cell.identifier = Self.valueCellIdentifier
        configureValueCell(cell, item: fileItem, key: key, row: row)
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isSyncingSelection, let context else { return }
        // The model's selection is the truth (VIEW-193): while the outline still shows an older
        // selection of the model (the model moved it, for example to the next item after Move
        // to Trash, and the mirror runs on a later turn), AppKit's own adjustment of removed rows
        // is not written back; the outline takes the model's selection instead.
        guard syncedSelectionRevision == context.tab.selection.revision else {
            syncSelection()
            return
        }
        // A selection change that did not come from the model: accessibility (A11Y-G041).
        let ids = outlineView.selectedRowIndexes.compactMap { tree.itemID(atRow: $0) }
        guard Set(ids) != context.tab.selection.selectedIDs else { return }
        context.tab.selection.setSelection(ids, cause: .programmatic)
    }

    func outlineView(_ outlineView: NSOutlineView, didClick tableColumn: NSTableColumn) {
        let key = PropertyKey(rawValue: tableColumn.identifier.rawValue)
        headerClicked(key, addingSortKey: headerView.clickAddsSortKey)
    }

    func outlineView(_ outlineView: NSOutlineView, shouldReorderColumn columnIndex: Int, toColumn newColumnIndex: Int) -> Bool {
        // Name stays first: it cannot be dragged and nothing can be dropped before it (VIEW-024).
        columnIndex != 0 && newColumnIndex != 0
    }

    func outlineViewColumnDidMove(_ notification: Notification) {
        guard !isApplyingColumns, let context else { return }
        let order = outlineView.tableColumns.map { PropertyKey(rawValue: $0.identifier.rawValue) }
        context.tab.updateView { settings in
            let byKey = Dictionary(settings.columns.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            settings.columns = order.compactMap { byKey[$0] }
        }
    }

    func outlineViewColumnDidResize(_ notification: Notification) {
        guard !isApplyingColumns, let context, headerView.resizedColumn >= 0 else { return }
        // Persist the user's widths per folder (VIEW-025), coalesced while the divider moves.
        columnWidthWork?.cancel()
        columnWidthWork = Task { [weak self] in
            repeat {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                // The pointer rests with the button held down: the drag goes on.
            } while self?.headerView.resizedColumn ?? -1 >= 0
            self?.persistColumnWidths(context)
        }
    }

    /// The divider was released: the widths are stored and the empty space is filled at once.
    func headerDidEndTracking() {
        guard columnWidthWork != nil, headerView.resizedColumn < 0, let context else { return }
        persistColumnWidths(context)
    }

    /// Stores the widths the user gave the columns in the view settings; the room a column fills
    /// is not part of its own width (``ColumnFill``).
    func persistColumnWidths(_ context: BrowserContext) {
        columnWidthWork?.cancel()
        columnWidthWork = nil
        var changed: [PropertyKey: CGFloat] = [:]
        for column in outlineView.tableColumns {
            let key = PropertyKey(rawValue: column.identifier.rawValue)
            guard let own = ownColumnWidths[key], let displayed = displayedColumnWidths[key] else { continue }
            let width = ColumnFill.ownWidth(own, displayedWidth: displayed, draggedWidth: column.width)
            if width != own { changed[key] = width }
        }
        setOwnColumnWidths(changed)
    }

    func outlineView(_ outlineView: NSOutlineView, sizeToFitWidthOfColumn column: Int) -> CGFloat {
        guard outlineView.tableColumns.indices.contains(column) else { return 100 }
        let tableColumn = outlineView.tableColumns[column]
        let key = PropertyKey(rawValue: tableColumn.identifier.rawValue)
        let width = sizer.fittingWidth(of: tableColumn)
        guard context != nil else { return width }
        // AppKit gives the column the returned width: the fitting one plus its share of the
        // empty space. The other filling columns follow.
        ownColumnWidths[key] = width
        let shown = targetColumnWidths()[key] ?? width
        displayedColumnWidths[key] = shown
        tableColumn.maxWidth = max(ColumnSetting.widthRange.upperBound, shown)
        Task { @MainActor [weak self] in self?.setOwnColumnWidths([key: width]) }
        return shown
    }

    func outlineView(_ outlineView: NSOutlineView, shouldShowCellExpansionFor tableColumn: NSTableColumn?, item: Any) -> Bool { true }

    func outlineView(_ outlineView: NSOutlineView, shouldTypeSelectFor event: NSEvent, withCurrentSearch searchString: String?) -> Bool { false }

    // MARK: Drag and drop (OPS-026, VIEW-145, VIEWS-G236)

    /// What a drag at a point of the outline targets: the proposal, the row the drop goes into
    /// (`nil` for the tab's folder) and the rows highlighted with it. A drop on a file row
    /// below the root level (or on a placeholder row) goes into the file's folder, which is
    /// highlighted with its block of children (VIEWS-G236).
    func dropTarget(for info: any NSDraggingInfo, at point: NSPoint) -> (proposal: DropProposal, row: Int?, block: ClosedRange<Int>?, node: DetailsNode?) {
        guard let context else { return (.refused, nil, nil, nil) }
        let row = outlineView.row(at: point)
        let node = tree.node(at: row)
        let fileItem = node.flatMap { tree.item(of: $0) }
        let proposal = context.dropTarget.proposal(for: info, over: fileItem)
        if let node, node.groupID == nil, node.depth > 0, proposal.highlight != .none, proposal.highlight == .background || node.placeholder != nil,
           let parentRow = tree.parentRow(ofRow: row), let parentNode = tree.node(at: parentRow), let parent = tree.item(of: parentNode) {
            let retargeted = context.dropTarget.proposal(for: info, over: parent)
            if case .item = retargeted.highlight { return (retargeted, parentRow, tree.blockRows(ofRow: parentRow), parentNode) }
            return (retargeted, nil, nil, nil)
        }
        switch proposal.highlight {
        case .item: return (proposal, row, tree.blockRows(ofRow: row), node)
        case .background, .none: return (proposal, nil, nil, nil)
        }
    }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        guard let context else { return [] }
        let point = outlineView.convert(info.draggingLocation, from: nil)
        let target = dropTarget(for: info, at: point)
        context.dropTarget.update(target.proposal)
        context.host?.dropTrayDragMoved(info)
        collapseDragExpandedFolders(outside: outlineView.row(at: point))
        switch target.proposal.highlight {
        case .item:
            outlineView.setDropItem(target.node, dropChildIndex: NSOutlineViewDropOnItemIndex)
            setDropTarget(row: target.row, block: target.block)
            // Spring-loading: a collapsed folder row expands in place, others may open (VIEWS-G236).
            let hovered = tree.node(at: outlineView.row(at: point))
            self.outlineView.hoveredDropNode = hovered.flatMap { tree.item(of: $0) }.map(ItemFacts.isDropFolder) == true ? hovered : target.node
        case .background:
            outlineView.setDropItem(nil, dropChildIndex: NSOutlineViewDropOnItemIndex)
            setDropTarget(row: -1, block: nil)
            self.outlineView.hoveredDropNode = nil
        case .none:
            setDropTarget(row: nil, block: nil)
            self.outlineView.hoveredDropNode = nil
        }
        info.draggingFormation = .list
        return target.proposal.operation
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        guard let context else { return false }
        let point = outlineView.convert(info.draggingLocation, from: nil)
        let target = dropTarget(for: info, at: point)
        // Folders the drag expanded stay open when the drop lands inside them (VIEWS-G236).
        collapseDragExpandedFolders(outside: outlineView.row(at: point))
        dragExpandedFolders.removeAll()
        setDropTarget(row: nil, block: nil)
        return context.dropTarget.perform(target.proposal, info: info, at: point, in: outlineView)
    }

    /// The drop-target highlight of a row (`-1`: the whole view) and its block of children.
    func setDropTargetRow(_ row: Int?) {
        setDropTarget(row: row, block: row.flatMap { $0 >= 0 ? tree.blockRows(ofRow: $0) : nil })
    }

    private func setDropTarget(row: Int?, block: ClosedRange<Int>?) {
        outlineView.setBackgroundDropHighlight(row == -1)
        let effectiveBlock = (row ?? -1) >= 0 ? block : nil
        guard row != dropTargetRow || effectiveBlock != dropTargetBlock else { return }
        dropTargetRow = row
        dropTargetBlock = effectiveBlock
        outlineView.enumerateAvailableRowViews { rowView, index in
            guard let detailsRow = rowView as? DetailsRowView else { return }
            detailsRow.isDropTarget = effectiveBlock?.contains(index) ?? (row == index)
            detailsRow.dropBlockPosition = self.dropBlockPosition(of: index)
        }
    }

    /// Where a row lies in the highlighted block (one outline around the folder and its children).
    private func dropBlockPosition(of row: Int) -> DetailsRowView.DropBlockPosition {
        guard let block = dropTargetBlock, block.contains(row) else { return .single }
        if block.count == 1 { return .single }
        if row == block.lowerBound { return .first }
        if row == block.upperBound { return .last }
        return .middle
    }

    /// Expands a collapsed folder row in place because a drag rested on it (VIEWS-G236).
    func expandForDrag(_ node: DetailsNode) {
        guard let context, let id = node.itemID, node.disclosure == .collapsed, let expansion = context.inlineExpansion else { return }
        expansion.expand([id])
        if !dragExpandedFolders.contains(id) { dragExpandedFolders.append(id) }
    }

    /// Collapses the folders a drag expanded whose block no longer contains the pointer's row
    /// (all of them for `nil`: the drag left the view or ended elsewhere).
    func collapseDragExpandedFolders(outside row: Int?) {
        guard !dragExpandedFolders.isEmpty, let expansion = context?.inlineExpansion else { return }
        var collapsing: [ItemID] = []
        for id in dragExpandedFolders {
            if let row, row >= 0, let folderRow = tree.firstRow(of: id), let block = tree.blockRows(ofRow: folderRow), block.contains(row) { continue }
            collapsing.append(id)
        }
        guard !collapsing.isEmpty else { return }
        dragExpandedFolders.removeAll { collapsing.contains($0) }
        expansion.collapse(collapsing)
    }

    // MARK: Hover (VIEW-143)

    /// Sets the row under the pointer.
    func setHoveredRow(_ row: Int?) {
        guard row != hoveredRow else { return }
        let old = hoveredRow
        hoveredRow = row
        context?.storagePage.rowHovered(row.flatMap { tree.node(at: $0) }.flatMap { tree.item(of: $0) })
        for index in [old, row].compactMap({ $0 }) {
            guard let rowView = outlineView.rowView(atRow: index, makeIfNecessary: false) as? DetailsRowView else { continue }
            rowView.isHovered = index == row
            if let cell = rowView.view(atColumn: 0) as? NameCellView {
                cell.isHovered = index == row
                cell.checkBoxVisible = presentation.showsCheckBoxes && (index == row || cell.mark != nil || cell.checkBox?.check == .on || !(context?.tab.selection.isEmpty ?? true))
                // Available-state cloud badges appear on hover when they are not always shown (DEV-063).
                if let item = cell.item, item.cloudStatus != nil, cell.renameField == nil,
                   cell.iconView.content?.showsCloudBadge != (!columnKeys.contains(.cloudStatus) && (context?.showsCloudBadge(for: item, isHovered: index == row) ?? true)) {
                    configureNameCell(cell, item: item, row: index)
                }
            }
        }
    }

    // MARK: ItemSurface

    /// → / ← expand and collapse folder rows while the triangles are shown (VIEWS-G231).
    var handlesDisclosureKeys: Bool { tree.showsTriangles }

    /// A secondary click on the empty part of a row beyond the name opens the background menu
    /// (CMD-273 after the VIEW-183 rule).
    var secondaryClickOnRowBackgroundIsEmptySpace: Bool { true }

    func shownItem(withID id: ItemID) -> FileItem? { tree.item(withID: id) }

    func hit(at point: NSPoint) -> ItemHit {
        let row = outlineView.row(at: point)
        guard let node = tree.node(at: row) else { return .background }
        if let groupID = node.groupID {
            guard let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? GroupHeaderView else { return .groupHeader(groupID, .background) }
            let local = cell.convert(point, from: outlineView)
            if cell.chevronFrame.contains(local) { return .groupHeader(groupID, .chevron) }
            if cell.labelFrame.insetBy(dx: -2, dy: -2).contains(local) { return .groupHeader(groupID, .label) }
            return .groupHeader(groupID, .background)
        }
        guard let id = node.itemID else { return .background }
        let column = outlineView.column(at: point)
        guard column >= 0, outlineView.tableColumns[column].identifier.rawValue == PropertyKey.name.rawValue,
              let cell = outlineView.view(atColumn: column, row: row, makeIfNecessary: false) as? NameCellView else { return .item(id, .background) }
        let local = cell.convert(point, from: outlineView)
        if let disclosure = cell.disclosureFrame, disclosure.contains(local) { return .item(id, .disclosure) }
        if let box = cell.checkBox, !box.isHidden, box.frame.contains(local) { return .item(id, .checkBox) }
        if cell.iconFrame.insetBy(dx: -2, dy: -2).contains(local) { return .item(id, .icon) }
        if cell.nameTextFrame.contains(local) { return .item(id, .name) }
        return .item(id, .background)
    }

    func frame(of stop: ItemStop) -> NSRect? {
        guard let row = tree.row(of: stop) else { return nil }
        let rowRect = outlineView.rect(ofRow: row)
        guard case .item = stop, let nameColumn = outlineView.tableColumns.firstIndex(where: { $0.identifier.rawValue == PropertyKey.name.rawValue }) else {
            return rowRect
        }
        return outlineView.frameOfCell(atColumn: nameColumn, row: row).intersection(rowRect)
    }

    func iconFrame(of id: ItemID) -> NSRect? {
        guard let row = tree.firstRow(of: id), let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NameCellView else { return nil }
        return outlineView.convert(cell.iconFrame, from: cell)
    }

    func items(intersecting rect: NSRect) -> [ItemID] {
        let range = outlineView.rows(in: rect)
        guard range.length > 0 else { return [] }
        var ids: [ItemID] = []
        for row in range.location..<(range.location + range.length) {
            if let id = tree.itemID(atRow: row) { ids.append(id) }
        }
        return ids
    }

    func stop(from current: ItemStop?, move: ItemMove) -> ItemStop? {
        if move == .left || move == .right {
            scrollHorizontally(move == .left ? -40 : 40)
            return nil
        }
        let visibleRows = max(1, Int(outlineView.visibleRect.height / max(1, outlineView.rowHeight)) - 1)
        return tree.stop(from: current, move: move, pageRows: visibleRows)
    }

    private func scrollHorizontally(_ delta: CGFloat) {
        let clip = browserScrollView.contentView
        let maxX = max(0, outlineView.frame.width - clip.bounds.width)
        let x = min(max(0, clip.bounds.minX + delta), maxX)
        guard x != clip.bounds.minX else { return }
        clip.scroll(to: NSPoint(x: x, y: clip.bounds.minY))
        browserScrollView.reflectScrolledClipView(clip)
    }

    func scroll(toVisible stop: ItemStop, position: ScrollPosition) {
        guard let row = tree.row(of: stop) else { return }
        scrollRow(row, position: position)
    }

    private func scrollRow(_ row: Int, position: ScrollPosition) {
        let rect = outlineView.rect(ofRow: row)
        let clip = browserScrollView.contentView
        let visible = clip.documentVisibleRect
        let insets = browserScrollView.contentInsets
        let headerHeight = headerView.frame.height
        switch position {
        case .minimal:
            guard let offset = FocusRingSupport.revealOffset(for: rect, visibleRect: visible, obscuringInsets: NSEdgeInsets(top: 0, left: 0, bottom: insets.bottom, right: 0)) else { return }
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: offset.y - (clip.bounds.minY - visible.minY)))
        case .centered:
            let y = rect.midY - visible.height / 2
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: max(-headerHeight, y - headerHeight)))
        case .top:
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: rect.minY - headerHeight))
        }
        browserScrollView.reflectScrolledClipView(clip)
    }

    // MARK: Scroll state

    var visibleItemIDs: [ItemID] {
        ids(inRows: outlineView.rows(in: outlineView.visibleRect))
    }

    /// The items one screen above and below the visible rows (metadata prefetch).
    var prefetchItemIDs: [ItemID] {
        let visible = outlineView.visibleRect
        let extended = visible.insetBy(dx: 0, dy: -visible.height)
        return ids(inRows: outlineView.rows(in: extended))
    }

    private func ids(inRows range: NSRange) -> [ItemID] {
        guard range.length > 0 else { return [] }
        var seen = Set<ItemID>()
        var ids: [ItemID] = []
        for row in range.location..<(range.location + range.length) {
            if let id = tree.itemID(atRow: row), seen.insert(id).inserted { ids.append(id) }
        }
        return ids
    }

    /// The top of the rows' unobscured area in outline coordinates: the clip's top edge moved
    /// down by the header, which floats over the rows (the clip view's top inset).
    private var unobscuredTop: CGFloat {
        let clip = browserScrollView.contentView
        return clip.bounds.minY + clip.contentInsets.top
    }

    /// The first row at least partly below the header, and its offset from the unobscured top
    /// (the same convention as the other layouts: item top minus the top of the visible area).
    var scrollAnchor: NavigationHistory.ScrollAnchor? {
        let top = unobscuredTop
        var visible = outlineView.visibleRect
        visible.size.height = max(0, visible.maxY - top)
        visible.origin.y = top
        let range = outlineView.rows(in: visible)
        guard range.length > 0 else { return nil }
        for row in range.location..<(range.location + range.length) {
            guard let id = tree.itemID(atRow: row) else { continue }
            let rect = outlineView.rect(ofRow: row)
            return NavigationHistory.ScrollAnchor(itemID: id, offset: Double(rect.minY - top))
        }
        return nil
    }

    /// Scrolls so that the anchor's row is `offset` below the header again. The position is
    /// clamped to the scrollable range, so an anchor taken in another layout (whose items start
    /// below a margin) never pushes the first row under the header.
    func restoreScroll(_ anchor: NavigationHistory.ScrollAnchor) {
        guard let row = tree.firstRow(of: anchor.itemID) else { return }
        let rect = outlineView.rect(ofRow: row)
        let clip = browserScrollView.contentView
        let insets = clip.contentInsets
        let lowest = -insets.top
        let highest = max(lowest, outlineView.frame.maxY + insets.bottom - clip.bounds.height)
        let target = rect.minY - CGFloat(anchor.offset) - insets.top
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(target, lowest), highest)))
        browserScrollView.reflectScrolledClipView(clip)
    }

    func reveal(_ ids: [ItemID], position: ScrollPosition) {
        guard let first = ids.compactMap({ tree.firstRow(of: $0) }).min() else { return }
        scrollRow(first, position: position)
    }

    // MARK: Rename, images, accessibility

    func renameHost(for id: ItemID) -> (any RenameEditorHost)? {
        guard let row = tree.firstRow(of: id) else { return nil }
        scrollRow(row, position: .minimal)
        outlineView.layoutSubtreeIfNeeded()
        guard let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView else { return nil }
        // A row that is still sliding in sits in a temporary clip view of the table's insert
        // animation. AppKit moves it back when the animation stops, and that move ends an editor
        // opened inside it (a new folder's name closed at once, OPS-095). No host until the row
        // is back in the table: the browser retries.
        guard cell.superview?.superview === outlineView else { return nil }
        return cell
    }

    func iconImage(of id: ItemID) -> NSImage? {
        guard let row = tree.firstRow(of: id), let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NameCellView,
              let image = cell.iconView.displayedImage else { return nil }
        return NSImage(cgImage: image, size: cell.iconFrame.size)
    }

    func isNameTruncated(_ id: ItemID) -> Bool {
        guard let row = tree.firstRow(of: id), let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NameCellView else { return false }
        return cell.isNameTruncated
    }

    func setEmptyStateAccessibility(label: String?, value: String?) {
        outlineView.emptyStateLabel = label
        outlineView.setAccessibilityValue(value)
    }

    func setEmptyStateAccessibility(label: String?, value: String?, isBusy: Bool) {
        outlineView.emptyStateIsBusy = isBusy
        setEmptyStateAccessibility(label: label, value: value)
    }

    // MARK: Columns (VIEW-021 … VIEW-026)

    func sizeColumnsToFit() {
        sizer.sizeAllColumnsToFit()
    }

    /// The key of a column index.
    func key(ofColumn index: Int) -> PropertyKey? {
        guard outlineView.tableColumns.indices.contains(index) else { return nil }
        return PropertyKey(rawValue: outlineView.tableColumns[index].identifier.rawValue)
    }

    /// The table column of a key.
    func tableColumn(for key: PropertyKey) -> NSTableColumn? {
        outlineView.tableColumns.first { $0.identifier.rawValue == key.rawValue }
    }

    // MARK: DetailsHeaderActions

    func headerClicked(_ key: PropertyKey, addingSortKey: Bool) {
        guard let context, PropertyCatalog.descriptor(for: key)?.isSortable ?? true else { return }
        let settings = context.tab.viewSettings
        let sort = Self.sort(after: key, addingSortKey: addingSortKey, current: settings.sort, showsIndicator: settings.preset.showsSortIndicator)
        let tab = context.tab
        Task {
            // A sort by an extended property reads it for every item first (VIEWS-G272).
            guard await tab.metadata.prepareArrangement(by: key) else { return }
            tab.updateView { settings in
                settings.sort = sort
                settings.preset.showsSortIndicator = true
            }
        }
    }

    /// The sort keys after a header click (VIEW-040, VIEW-042): a plain click on the primary key
    /// reverses it, on another header sorts by it alone in its default direction; ⇧-click
    /// appends a new key (a fourth replaces the third) or reverses an existing one.
    static func sort(after key: PropertyKey, addingSortKey: Bool, current: [ExplorerCore.SortDescriptor], showsIndicator: Bool = true) -> [ExplorerCore.SortDescriptor] {
        let defaultAscending = PropertyCatalog.descriptor(for: key)?.defaultSortAscending ?? true
        guard addingSortKey else {
            if showsIndicator, let primary = current.first, primary.key == key {
                return [ExplorerCore.SortDescriptor(key: key, ascending: !primary.ascending)]
            }
            return [ExplorerCore.SortDescriptor(key: key, ascending: defaultAscending)]
        }
        var sort = current
        if let index = sort.firstIndex(where: { $0.key == key }) {
            sort[index].ascending.toggle()
            return sort
        }
        let descriptor = ExplorerCore.SortDescriptor(key: key, ascending: defaultAscending)
        if sort.count >= 3 { sort[2] = descriptor } else { sort.append(descriptor) }
        return sort
    }

    func headerFilterClicked(_ key: PropertyKey, relativeTo rect: NSRect, in view: NSView) {
        guard let context else { return }
        filterPopover?.close()
        let popover = HeaderFilterPopover(context: context, key: key)
        filterPopover = popover
        popover.show(relativeTo: rect, of: view)
    }

    func headerSelectAllClicked() {
        guard let context else { return }
        let selection = context.tab.selection
        if selection.count == context.tab.contents.counts.visible, selection.count > 0 {
            selection.selectNone()
        } else {
            selection.selectAll()
        }
    }

    func headerMenuRequested(_ key: PropertyKey?, invocation: ContextMenuPresenter.Invocation, in view: NSView) {
        guard let context else { return }
        ColumnHeaderMenu(controller: self, context: context, key: key ?? columnKeys.last ?? .name).present(invocation: invocation, in: view)
    }

    func headerDidEndKeyboardFocus() {
        outlineView.window?.makeFirstResponder(outlineView)
    }

    func headerCanMoveColumn(_ key: PropertyKey, by offset: Int) -> Bool {
        guard let context, key != .name, let index = context.tab.viewSettings.columns.firstIndex(where: { $0.key == key }) else { return false }
        let target = index + offset
        return target >= 1 && target < context.tab.viewSettings.columns.count
    }

    func headerMoveColumn(_ key: PropertyKey, by offset: Int) -> Bool {
        guard let context, headerCanMoveColumn(key, by: offset) else { return false }
        return ColumnHeaderMenu.moveColumn(key, by: offset, in: context.tab, context: context)
    }
}
