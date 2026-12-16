import AppKit
import CoreText
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The Home page (PANE-040 … PANE-054, MAC-G025, A11Y-G010, D-28): a scrolling page of stacked,
/// collapsible sections in the order of `navigation.home.sections` — Recommended cards, Quick
/// access tiles (pins with the pin glyph, then frequent folders with a clock), Tags chips,
/// Favorites and Recent lists with Name, Date accessed and Location — each with its empty hint.
///
/// Everything is interactive through the shared controllers of ``BrowserContext``: the Windows
/// click model, keyboard moves (arrows inside a section, ⇥ between sections, ←/→ on a header
/// collapse and expand, ↩/Space toggle), type-ahead, rename, context menus of Appendix A §5.17,
/// Quick Look, drags out (files and folders only), drops into folder tiles, dropping folders on
/// the Quick access section to pin them, reordering pins by dragging and dropping files on a tag
/// chip to tag them. Header clicks sort a list until the page is reopened (Mac extra); the
/// Filter ▾ kinds apply to every list (the tab's snapshot decides what is visible, PANE-054).
@MainActor
final class HomeViewController: NSViewController, BrowserLayout, ItemSurface, SurfaceSections {
    /// The page view.
    let documentView = HomeDocumentView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    private let browserScrollView = BrowserScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    /// The context while attached.
    private(set) weak var context: BrowserContext?
    /// The sections shown.
    private(set) var sections: [HomePageSection] = []
    /// The geometry.
    private(set) var pageLayout = HomePageLayout(specs: [], width: 800, metrics: HomePageMetrics())
    /// The section views by section.
    private(set) var sectionViews: [String: HomeSectionView] = [:]
    private var tileViews: [ItemID: HomeTileView] = [:]
    private var chipViews: [ItemID: HomeChipView] = [:]
    private var rowViews: [ItemID: HomeListRowView] = [:]
    private var positions: [ItemID: HomePageLayout.Position] = [:]
    /// The focused section header.
    var focusedGroupID: String? {
        didSet { if focusedGroupID != oldValue { focusedHeaderDidChange(old: oldValue) } }
    }
    /// Whether the keyboard focus ring is shown.
    var showsKeyboardFocus = false {
        didSet { if showsKeyboardFocus != oldValue { refreshStates() } }
    }
    /// The entry under the pointer.
    private(set) var hoveredItem: ItemID?
    /// The header under the pointer.
    private(set) var hoveredHeader: String?
    /// The entry highlighted as a drop target.
    private(set) var dropItem: ItemID?
    /// The pending pin insertion of a drag (reordering or pinning).
    private(set) var pinInsertion: Int?
    /// The list sorts chosen by header clicks (reset when the page is reopened, PANE-054).
    private(set) var listSorts: [AppSettings.HomeSectionID: ExplorerCore.SortDescriptor] = [:]
    /// The columns the list header menu added.
    private(set) var extraColumns: [PropertyKey] = []
    /// The number of full renders (tests).
    private(set) var renderCount = 0
    /// The last list header menu (tests).
    private(set) var lastColumnMenu: NSMenu?
    private var tracker: ObservationTracker?
    private var notificationTokens: [any NSObjectProtocol] = []
    private var tilePresentation: GridPresentation?
    private var folderPreviews: (base: ObjectIdentifier, provider: FolderPreviewImageProvider)?
    private var pendingRender = false
    private var didApplyRequestedSection = false

    // MARK: BrowserLayout

    var family: BrowserLayoutFamily { .home }
    var viewController: NSViewController { self }
    var surface: any ItemSurface { self }
    var initialFirstResponder: NSView { documentView }
    var scrollView: NSScrollView { browserScrollView }
    var itemView: NSView { documentView }
    var contentInsetsForOverlays: NSEdgeInsets { NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) }
    var optionArrowsMoveFocusHorizontally: Bool { true }
    var ownSections: (any SurfaceSections)? { self }

    isolated deinit {
        for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
        tracker?.invalidate()
    }

    override func loadView() {
        documentView.controller = self
        // The item container's identifier (A11Y-G001), the same in every language.
        documentView.setAccessibilityIdentifier(AccessibilityIdentifier.fileList)
        documentView.registerForDraggedTypes(DragPasteboard.registeredTypes)
        browserScrollView.documentView = documentView
        browserScrollView.hasVerticalScroller = true
        browserScrollView.hasHorizontalScroller = false
        browserScrollView.autohidesScrollers = true
        browserScrollView.borderType = .noBorder
        browserScrollView.drawsBackground = true
        browserScrollView.backgroundColor = Theme.contentBackground
        browserScrollView.automaticallyAdjustsContentInsets = false
        view = browserScrollView
        browserScrollView.contentView.postsFrameChangedNotifications = true
        notificationTokens.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: browserScrollView.contentView,
                                                                         queue: .main, using: Self.deliver { [weak self] in self?.layoutPage() }))
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            notificationTokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main,
                                                                             using: Self.deliver { [weak self] in self?.refreshStates() }))
        }
    }

    private nonisolated static func deliver(_ action: @escaping @MainActor @Sendable () -> Void) -> @Sendable (Notification) -> Void {
        { _ in MainActor.assumeIsolated { action() } }
    }

    func attach(to context: BrowserContext) {
        loadViewIfNeeded()
        self.context = context
        context.tab.metadata.setColumns([.name, .linkTarget, .cloudStatus, .tags])
        // The collapse state and the page's texts follow the settings in every window.
        tracker = ObservationTracker.track { [weak self] in
            guard let self, let context = self.context else { return }
            _ = context.app.settings[AppSettings.Keys.uiHomeExpandedSections]
            _ = context.app.home.revision
            self.render()
        }
        render()
    }

    func detach() {
        tracker?.invalidate()
        tracker = nil
        for view in tileViews.values { view.itemView.iconView.clear() }
        for view in rowViews.values { view.nameCell.iconView.clear() }
        context = nil
    }

    func contentsDidChange(_ change: ContentsChange) {
        render()
    }

    func viewSettingsDidChange() {
        tilePresentation = nil
        render()
    }

    func invalidateAppearance(of ids: Set<ItemID>) {
        render()
    }

    /// Loads the icons of the tiles `matches` selects again (PANE-139: a folder picture of a
    /// Quick access folder changed).
    func reloadIcons(where matches: (FileItem) -> Bool) {
        for view in tileViews.values {
            guard let content = view.itemView.iconView.content, matches(content.item) else { continue }
            view.itemView.iconView.configure(content)
        }
    }

    func renameDidEnd() {
        if pendingRender { render() }
    }

    func setLiveScrolling(_ scrolling: Bool) {
        documentView.setLiveScrolling(scrolling)
    }

    // MARK: Model

    /// Recomputes the sections from the Home model and lays the page out.
    func render() {
        guard let context else { return }
        if context.rename.isEditing {
            pendingRender = true
            return
        }
        pendingRender = false
        let snapshot = context.tab.contents.snapshot
        let sorts = listSorts
        sections = HomePageContent.sections(home: context.app.home, isVisible: { snapshot.contains($0) }, isFiltered: snapshot.counts.isFiltered,
                                            sorts: sorts, extraColumns: extraColumns) { [weak self] entries, sort in
            self?.sorted(entries, by: sort) ?? entries
        }
        renderCount += 1
        layoutPage()
        applyRequestedSection()
    }

    /// Sorts list entries by a descriptor (header click).
    func sorted(_ entries: [HomeEntry], by sort: ExplorerCore.SortDescriptor) -> [HomeEntry] {
        guard let context else { return entries }
        let sorter = ItemSorter(options: ItemSorter.Options(
            sort: [sort], keepsFoldersOnTop: false, usesNaturalOrder: context.setting(AppSettings.Keys.viewNaturalSort),
            locale: LocalizationOverride.formattingLocale, breaksTiesByPath: true, nameFormatter: context.nameFormatter,
            valueContext: context.valueContext, valueProvider: nil
        ))
        return sorter.sortedIndices(of: entries.map(\.item)).map { entries[$0] }
    }

    /// `go.recents` (D-33): the requested section is expanded (by the Model), scrolled into
    /// view and focused, its first row selected.
    private func applyRequestedSection() {
        guard let context, window != nil || !didApplyRequestedSection else { return }
        guard let requested = context.tab.requestedHomeSection, let index = sections.firstIndex(where: { $0.id == requested }) else { return }
        _ = context.tab.consumeRequestedHomeSection()
        didApplyRequestedSection = true
        let section = sections[index]
        if let first = section.entries.first {
            context.tab.selection.select(first.id, cause: .programmatic)
            focusedGroupID = nil
            reveal(frame: pageLayout.sections[index].frame, position: .top)
        } else {
            focusedGroupID = section.key
            reveal(frame: pageLayout.sections[index].headerFrame, position: .top)
        }
        showsKeyboardFocus = true
        documentView.window?.makeFirstResponder(documentView)
    }

    private var window: NSWindow? { documentView.window }

    // MARK: Metrics

    /// The metrics of the current text size.
    var pageMetrics: HomePageMetrics {
        guard let context else { return HomePageMetrics() }
        let typography = context.environment.typography
        var metrics = HomePageMetrics()
        let tiles = tilesPresentation
        metrics.tileSize = tiles.metrics.itemSize
        metrics.tileSpacing = max(6, tiles.metrics.interitemSpacing - 4)
        metrics.headerHeight = max(30, (typography.lineHeight(.headline) * 1.1 + 12).rounded(.up))
        let designMetrics = Metrics(typography: typography, isCompact: context.setting(AppSettings.Keys.viewCompactView))
        metrics.rowHeight = designMetrics.detailsRowHeight(forFontSize: listFontSize)
        metrics.listHeaderHeight = max(24, (NSFont.systemFont(ofSize: NSFont.smallSystemFontSize).boundingRectForFont.height + 10).rounded(.up))
        metrics.chipHeight = max(26, (typography.lineHeight(.body) + 10).rounded(.up))
        metrics.hintHeight = max(26, (typography.lineHeight(.body) + 10).rounded(.up))
        return metrics
    }

    /// The Tiles presentation of Quick access and Recommended tiles.
    var tilesPresentation: GridPresentation {
        if let tilePresentation { return tilePresentation }
        guard let context else {
            return GridPresentation.make(layout: .tiles, view: Self.fallbackView, settings: AppSettings(), typography: Typography(), showsThumbnails: false,
                                         showsFolderPreviews: false)
        }
        var view = context.tab.viewSettings
        view.setLayout(.tiles)
        let presentation = GridPresentation.make(layout: .tiles, view: view, settings: context.settings, typography: context.environment.typography,
                                                 showsThumbnails: false,
                                                 showsFolderPreviews: context.setting(AppSettings.Keys.viewIconsFolderContentPreviews))
        tilePresentation = presentation
        return presentation
    }

    private static let fallbackView = ViewSettings(template: .generalItems, folderTypeSource: .fixed,
                                                   preset: ViewSettings.Preset(layout: .tiles, sort: [ExplorerCore.SortDescriptor(key: .name)], columns: []))

    /// The item-name size of the lists (the Details size, VIEWS-G241).
    var listFontSize: CGFloat {
        guard let context else { return Typography.bodySize }
        return context.environment.typography.itemNameSize(for: .details, textSizePerLayout: context.setting(AppSettings.Keys.viewTextSizePerLayout))
    }

    // MARK: Layout

    /// Lays the page out for the current width and syncs the views.
    func layoutPage() {
        guard let context else { return }
        let width = max(200, browserScrollView.contentView.bounds.width)
        let metrics = pageMetrics
        let chipFont = context.environment.typography.font(.body)
        let countFont = context.environment.typography.font(.secondary)
        let specs = sections.map { section in
            HomeSectionSpec(id: section.key, style: section.style, itemCount: section.isCollapsed ? 0 : section.entries.count, isCollapsed: section.isCollapsed,
                            showsHint: section.entries.isEmpty,
                            chipWidths: section.style == .chips ? section.entries.map { HomeChipView.width(name: $0.item.displayName, count: $0.itemCount, font: chipFont,
                                                                                                          countFont: countFont) } : [])
        }
        pageLayout = HomePageLayout(specs: specs, width: width, metrics: metrics)
        positions = [:]
        for (sectionIndex, section) in sections.enumerated() where !section.isCollapsed {
            for (item, entry) in section.entries.enumerated() { positions[entry.id] = HomePageLayout.Position(section: sectionIndex, item: item) }
        }
        let height = max(pageLayout.contentHeight, browserScrollView.contentView.bounds.height)
        if documentView.frame.size != NSSize(width: width, height: height) { documentView.setFrameSize(NSSize(width: width, height: height)) }
        syncViews()
        refreshStates()
    }

    private func syncViews() {
        guard let context else { return }
        var keptSections = Set<String>()
        var keptTiles = Set<ItemID>(), keptChips = Set<ItemID>(), keptRows = Set<ItemID>()
        let typography = context.environment.typography
        let reducesMotion = context.environment.accessibility.reducesMotion
        let palette = Theme.Palette(increasesTextContrast: context.environment.accessibility.increasesTextContrast,
                                    increasesContrast: context.environment.accessibility.increasesContrast)
        for (index, section) in sections.enumerated() {
            let geometry = pageLayout.sections[index]
            keptSections.insert(section.key)
            let sectionView = sectionViews[section.key] ?? {
                let view = HomeSectionView(sectionID: section.key, style: section.style)
                view.setAccessibilityIdentifier("home.section." + section.key)
                documentView.addSubview(view)
                sectionViews[section.key] = view
                return view
            }()
            sectionView.frame = geometry.frame
            sectionView.setAccessibilityLabel(section.title)
            let origin = geometry.frame.origin
            sectionView.header.frame = geometry.headerFrame.offsetBy(dx: -origin.x, dy: -origin.y)
            let id = section.id
            sectionView.header.onToggle = { [weak self] in self?.toggle(id) }
            sectionView.header.configure(title: section.title, count: section.entries.count, isCollapsed: section.isCollapsed, typography: typography,
                                         reducesMotion: reducesMotion, actions: headerActions(section))
            sectionView.header.hasKeyboardFocus = focusedGroupID == section.key
            sectionView.header.increasesContrast = context.environment.accessibility.increasesContrast
            sectionView.header.isHovered = hoveredHeader == section.key
            sectionView.itemsView.frame = geometry.contentFrame.offsetBy(dx: -origin.x, dy: -origin.y)
            sectionView.itemsView.isHidden = section.isCollapsed || section.entries.isEmpty
            sectionView.itemsView.setAccessibilityLabel(section.title)
            sectionView.hintLabel.stringValue = section.hint ?? ""
            sectionView.hintLabel.font = typography.font(.body)
            sectionView.hintLabel.textColor = palette.secondaryText
            sectionView.hintLabel.isHidden = section.isCollapsed || section.hint == nil || !section.entries.isEmpty
            if let hint = geometry.hintFrame {
                let local = hint.offsetBy(dx: -origin.x, dy: -origin.y)
                let height = ceil(sectionView.hintLabel.intrinsicContentSize.height)
                sectionView.hintLabel.frame = NSRect(x: local.minX + 4, y: local.midY - height / 2, width: local.width - 8, height: height)
            }
            if let header = sectionView.listHeader {
                header.isHidden = section.isCollapsed || geometry.listHeaderFrame == nil
                if let frame = geometry.listHeaderFrame { header.frame = frame.offsetBy(dx: -origin.x, dy: -origin.y) }
                header.configure(columns: listColumns(for: section, width: geometry.contentFrame.width), sort: section.sort)
                header.onClick = { [weak self] key in self?.headerClicked(key, section: id) }
                header.onMenu = { [weak self, weak header] event in
                    guard let header else { return }
                    self?.presentColumnMenu(for: event, in: header)
                }
                sectionView.itemsView.columnHeader = header
            }
            var entryViews: [NSView] = []
            let contentOrigin = geometry.contentFrame.origin
            for (item, entry) in section.entries.enumerated() where !section.isCollapsed && item < geometry.itemFrames.count {
                let frame = geometry.itemFrames[item].offsetBy(dx: -contentOrigin.x, dy: -contentOrigin.y)
                switch section.style {
                case .tiles:
                    keptTiles.insert(entry.id)
                    let view = tileView(for: entry.id, in: sectionView)
                    view.frame = frame
                    configureTile(view, entry: entry, section: section)
                    entryViews.append(view)
                case .chips:
                    keptChips.insert(entry.id)
                    let view = chipView(for: entry.id, in: sectionView)
                    view.frame = frame
                    configureChip(view, entry: entry)
                    entryViews.append(view)
                case .list:
                    keptRows.insert(entry.id)
                    let view = rowView(for: entry.id, in: sectionView)
                    view.frame = frame
                    view.rowIndex = item
                    configureRow(view, entry: entry, section: section, width: geometry.contentFrame.width)
                    entryViews.append(view)
                }
            }
            sectionView.itemsView.entryViews = entryViews
            sectionView.itemsView.selectedEntryViews = { [weak self, weak sectionView] in
                guard let self, let sectionView, let tab = self.context?.tab else { return [] }
                return sectionView.itemsView.entryViews.filter { view in self.entryID(of: view).map(tab.selection.isSelected) ?? false }
            }
        }
        for (key, view) in sectionViews where !keptSections.contains(key) {
            view.removeFromSuperview()
            sectionViews[key] = nil
        }
        for (id, view) in tileViews where !keptTiles.contains(id) {
            view.itemView.iconView.clear()
            view.removeFromSuperview()
            tileViews[id] = nil
        }
        for (id, view) in chipViews where !keptChips.contains(id) {
            view.removeFromSuperview()
            chipViews[id] = nil
        }
        for (id, view) in rowViews where !keptRows.contains(id) {
            view.nameCell.iconView.clear()
            view.removeFromSuperview()
            rowViews[id] = nil
        }
    }

    private func tileView(for id: ItemID, in section: HomeSectionView) -> HomeTileView {
        if let view = tileViews[id] {
            if view.superview !== section.itemsView { section.itemsView.addSubview(view) }
            return view
        }
        let view = HomeTileView(frame: .zero)
        section.itemsView.addSubview(view)
        tileViews[id] = view
        return view
    }

    private func chipView(for id: ItemID, in section: HomeSectionView) -> HomeChipView {
        if let view = chipViews[id] {
            if view.superview !== section.itemsView { section.itemsView.addSubview(view) }
            return view
        }
        let view = HomeChipView(frame: .zero)
        section.itemsView.addSubview(view)
        chipViews[id] = view
        return view
    }

    private func rowView(for id: ItemID, in section: HomeSectionView) -> HomeListRowView {
        if let view = rowViews[id] {
            if view.superview !== section.itemsView { section.itemsView.addSubview(view) }
            return view
        }
        let view = HomeListRowView(frame: .zero)
        section.itemsView.addSubview(view)
        rowViews[id] = view
        return view
    }

    private func entryID(of view: NSView) -> ItemID? {
        switch view {
        case let tile as HomeTileView: tile.entry?.id
        case let chip as HomeChipView: chip.entry?.id
        case let row as HomeListRowView: row.entry?.id
        default: nil
        }
    }

    // MARK: Entry views

    private var styleEnvironment: ItemStyle.Environment {
        guard let context else { return ItemStyle.Environment() }
        return ItemStyle.Environment(context.environment.accessibility, settings: context.settings)
    }

    /// The image provider of the tiles: folder previews in Quick access (PANE-041) under the
    /// virtual-item symbols.
    private var tileImageProvider: (any ItemImageProviding)? {
        guard let context else { return nil }
        guard let base = context.environment.imageProvider else { return context.imageProvider(over: nil) }
        guard let previews = context.environment.folderPreviews else { return context.imageProvider(over: base) }
        // Without folder previews a folder's own picture still shows on its tile (PANE-139).
        let picturesOnly = !tilesPresentation.showsFolderPreviews
        let key = ObjectIdentifier(base)
        let provider: FolderPreviewImageProvider
        if let cached = folderPreviews, cached.base == key, cached.provider.picturesOnly == picturesOnly {
            provider = cached.provider
        } else {
            provider = FolderPreviewImageProvider(base: base, previews: previews, volume: nil, folderPicture: context.folderPictureLookup,
                                                  picturesOnly: picturesOnly)
            folderPreviews = (key, provider)
        }
        return context.imageProvider(over: provider)
    }

    /// The visual state of an entry.
    func visualState(for entry: HomeEntry) -> ItemVisualState {
        guard let context else { return ItemVisualState() }
        var state = ItemVisualState(item: entry.item, isCut: context.isCut(entry.item), showsHiddenItems: context.showsHiddenItems)
        state.isSelected = context.tab.selection.isSelected(entry.id)
        state.isEmphasized = isEmphasized
        state.isHovered = hoveredItem == entry.id
        state.isDropTarget = dropItem == entry.id
        return state
    }

    /// Whether the selection is drawn in the accent colour.
    var isEmphasized: Bool {
        guard let window = documentView.window else { return false }
        return window.isKeyWindow && window.firstResponder === documentView
    }

    /// Whether the focus ring is drawn on an entry.
    func showsFocusRing(on id: ItemID) -> Bool {
        guard let context, showsKeyboardFocus, focusedGroupID == nil, context.tab.selection.focusedID == id else { return false }
        return !context.tab.selection.isSelected(id) || documentView.window?.firstResponder === documentView
    }

    private func configureTile(_ view: HomeTileView, entry: HomeEntry, section: HomePageSection) {
        guard let context else { return }
        let presentation = tilesPresentation
        let state = visualState(for: entry)
        let iconContent = ItemIconContent(item: entry.item, iconSize: presentation.iconSize, isCut: state.isCut, showsHiddenItems: context.showsHiddenItems,
                                          requestsThumbnail: section.id == .recommended, volume: context.app.volumes.volume(containing: entry.item.url)?.info,
                                          showsCloudBadge: context.showsCloudBadge(for: entry.item, isHovered: state.isHovered),
                                          partialCopyLabel: context.partialCopyLabel(of: entry.item))
        var configuration = GridItemConfiguration(item: entry.item, displayName: context.nameFormatter.displayName(for: entry.item), presentation: presentation,
                                                  iconContent: iconContent, state: state)
        let line: String? = if !entry.isAvailable { loc("home.notAvailable") } else if let reason = entry.reason { reason.text } else { entry.subtitle }
        configuration.lines = line.map { [$0] } ?? []
        configuration.showsFocusRing = showsFocusRing(on: entry.id)
        configuration.styleEnvironment = styleEnvironment
        view.configure(entry: entry, configuration: configuration, imageProvider: tileImageProvider, accessibility: context.environment.accessibility)
        view.toolTip = entry.subtitle
        applyAccessibility(to: view, entry: entry)
        view.onPress = { [weak self] in self?.accessibilityOpen(entry.id) ?? false }
        view.onShowMenu = { [weak self] in self?.accessibilityShowMenu(for: entry.id) ?? false }
        view.onSelect = { [weak self] selected in self?.accessibilitySelect(entry.id, selected) }
        view.actionsProvider = { [weak self] in self?.customActions(for: entry) ?? [] }
    }

    private func configureChip(_ view: HomeChipView, entry: HomeEntry) {
        guard let context else { return }
        view.configure(entry: entry, state: visualState(for: entry), environment: styleEnvironment, showsFocusRing: showsFocusRing(on: entry.id),
                       typography: context.environment.typography, differentiatesWithoutColor: context.environment.accessibility.differentiatesWithoutColor)
        view.onPress = { [weak self] in self?.accessibilityOpen(entry.id) ?? false }
        view.onShowMenu = { [weak self] in self?.accessibilityShowMenu(for: entry.id) ?? false }
        view.setAccessibilityIdentifier(AccessibilityIdentifier.fileListItem(AccessibilityIdentifier.stableHash(entry.id.rawValue)))
    }

    private func configureRow(_ view: HomeListRowView, entry: HomeEntry, section: HomePageSection, width: CGFloat) {
        guard let context else { return }
        let state = visualState(for: entry)
        let columns = listColumns(for: section, width: width)
        let fontSize = listFontSize
        let presentation = DetailsRowPresentation(
            iconSize: 16, fontSize: fontSize, valueFontSize: fontSize, showsCheckBoxes: false, showsTagDots: context.setting(AppSettings.Keys.viewIconsTagDots),
            requestsThumbnail: false, showsHiddenItems: context.showsHiddenItems, underline: nil,
            truncatesInMiddle: context.setting(AppSettings.Keys.viewTruncateInMiddle)
        )
        let iconContent = ItemIconContent(item: entry.item, iconSize: 16, isCut: state.isCut, showsHiddenItems: context.showsHiddenItems,
                                          volume: context.app.volumes.volume(containing: entry.item.url)?.info,
                                          showsCloudBadge: context.showsCloudBadge(for: entry.item, isHovered: state.isHovered))
        view.nameCell.configure(item: entry.item, displayName: context.nameFormatter.displayName(for: entry.item), presentation: presentation,
                                iconContent: iconContent, state: state, environment: styleEnvironment, imageProvider: context.imageProvider,
                                accessibility: context.environment.accessibility)
        let values = columns.dropFirst().map { column in value(of: column.key, for: entry, alignment: column.alignment) }
        view.configure(entry: entry, values: Array(values), widths: columns.map(\.width), state: state, environment: styleEnvironment,
                       showsFocusRing: showsFocusRing(on: entry.id), fontSize: fontSize)
        applyAccessibility(to: view, entry: entry)
        let descriptor = accessibilityDescriptor(for: entry)
        descriptor?.apply(to: view.nameCell)
        view.onPress = { [weak self] in self?.accessibilityOpen(entry.id) ?? false }
        view.onShowMenu = { [weak self] in self?.accessibilityShowMenu(for: entry.id) ?? false }
        view.onSelect = { [weak self] selected in self?.accessibilitySelect(entry.id, selected) }
    }

    /// The text of a list column for an entry.
    func value(of key: PropertyKey, for entry: HomeEntry, alignment: NSTextAlignment) -> (text: String, spoken: String?, alignment: NSTextAlignment, toolTip: String?) {
        guard let context else { return ("", nil, alignment, nil) }
        let item = entry.item
        if key == .location {
            var full = item.url.deletingLastPathComponent().path(percentEncoded: false)
            if full.count > 1, full.hasSuffix("/") { full.removeLast() }
            let text = entry.isAvailable ? (entry.subtitle ?? full) : loc("home.notAvailable")
            return (text, nil, alignment, full)
        }
        let value = context.tab.directory?.extendedValue(of: item.id, key: key) ?? item.propertyValue(for: key, context: context.valueContext)
        let text = context.valueFormatter.string(for: value, key: key, surface: .column, context: context.valueContext)
        var spoken: String?
        if case .date(let date) = value {
            spoken = context.setting(AppSettings.Keys.viewDateFormat).spokenString(from: date, locale: LocalizationOverride.formattingLocale,
                                                                                  timeZone: .autoupdatingCurrent, now: Date())
        }
        return (text, spoken, alignment, nil)
    }

    /// The columns of a list with their widths: Name takes the room the others leave.
    func listColumns(for section: HomePageSection, width: CGFloat) -> [(key: PropertyKey, title: String, width: CGFloat, alignment: NSTextAlignment)] {
        guard let context else { return [] }
        let fontSize = listFontSize
        var result: [(key: PropertyKey, title: String, width: CGFloat, alignment: NSTextAlignment)] = []
        var fixed: CGFloat = 0
        for key in section.columns where key != .name {
            let descriptor = PropertyCatalog.descriptor(for: key)
            var columnWidth = CGFloat(Self.columnWidths[key] ?? descriptor?.defaultWidth ?? 120)
            if ColumnWidths.isDate(key) {
                columnWidth = max(columnWidth, ColumnWidths.readableDateWidth(formatter: context.valueFormatter, context: context.valueContext, key: key, fontSize: fontSize))
            }
            fixed += columnWidth
            result.append((key, descriptor?.title(in: .column) ?? key.rawValue, columnWidth, DetailsViewController.alignment(of: descriptor)))
        }
        let nameWidth = max(180, width - fixed)
        result.insert((.name, PropertyCatalog.descriptor(for: .name)?.title(in: .column) ?? "Name", nameWidth, .left), at: 0)
        // Very narrow pages shrink the other columns before Name gets below its minimum.
        let total = result.reduce(0) { $0 + $1.width }
        if total > width, result.count > 1 {
            let excess = total - width
            let others = result.dropFirst().reduce(0) { $0 + $1.width }
            for index in result.indices.dropFirst() { result[index].width = max(60, result[index].width - excess * result[index].width / max(1, others)) }
        }
        return result
    }

    /// The widths of the Home lists (Appendix C §C.2.2).
    static let columnWidths: [PropertyKey: Double] = [.name: 300, .dateAccessed: 130, .location: 250, .dateModified: 130, .type: 140, .size: 90, .tags: 120]

    /// Redraws the state of every entry view (selection, hover, focus, drop target).
    func refreshStates() {
        guard let context else { return }
        for section in sections where !section.isCollapsed {
            for entry in section.entries {
                let state = visualState(for: entry)
                let ring = showsFocusRing(on: entry.id)
                if entry.item.cloudStatus != nil {
                    // Available-state cloud badges appear on hover when they are not always shown (DEV-063).
                    let badge = context.showsCloudBadge(for: entry.item, isHovered: state.isHovered)
                    if let tile = tileViews[entry.id], tile.itemView.iconView.content?.showsCloudBadge != badge {
                        configureTile(tile, entry: entry, section: section)
                    }
                    if let row = rowViews[entry.id], row.nameCell.iconView.content?.showsCloudBadge != badge {
                        configureRow(row, entry: entry, section: section, width: row.bounds.width)
                    }
                }
                tileViews[entry.id]?.update(state: state, showsFocusRing: ring)
                chipViews[entry.id]?.update(state: state, showsFocusRing: ring)
                rowViews[entry.id]?.update(state: state, showsFocusRing: ring)
            }
        }
        for (key, view) in sectionViews {
            view.header.hasKeyboardFocus = focusedGroupID == key && showsKeyboardFocus
            view.header.isHovered = hoveredHeader == key
        }
        documentView.noteFocusRingMaskChanged()
        _ = context
    }

    /// The system focus ring's shape in the document view (A11Y-G048): the focused section
    /// header's pill, or the tile, chip or row with keyboard focus, each shaped like itself;
    /// `nil` without keyboard focus.
    var focusRingShape: NSBezierPath? {
        guard showsKeyboardFocus else { return nil }
        func shape(_ rect: NSRect, in view: NSView, radius: CGFloat) -> NSBezierPath? {
            guard !view.isHiddenOrHasHiddenAncestor, view.isDescendant(of: documentView) else { return nil }
            let converted = view.convert(rect, to: documentView)
            return NSBezierPath(roundedRect: converted, xRadius: radius, yRadius: radius)
        }
        if let focusedGroupID {
            guard let header = sectionViews[focusedGroupID]?.header, header.hasKeyboardFocus else { return nil }
            return shape(header.focusRingRect, in: header, radius: HomeSectionHeaderView.focusRingCornerRadius)
        }
        guard let id = context?.tab.selection.focusedID, showsFocusRing(on: id) else { return nil }
        if let tile = tileViews[id], let ring = tile.itemView.focusRingShape {
            let path = ring.copy() as? NSBezierPath ?? ring
            guard !tile.isHiddenOrHasHiddenAncestor, tile.itemView.isDescendant(of: documentView) else { return nil }
            let origin = tile.itemView.convert(NSPoint.zero, to: documentView)
            path.transform(using: AffineTransform(translationByX: origin.x, byY: origin.y))
            return path
        }
        if let chip = chipViews[id] { return shape(chip.focusRingRect, in: chip, radius: chip.focusRingCornerRadius) }
        if let row = rowViews[id] { return shape(row.focusRingRect, in: row, radius: HomeListRowView.focusRingCornerRadius) }
        return nil
    }

    // MARK: Sections (SurfaceSections)

    private func sectionID(_ key: String) -> AppSettings.HomeSectionID? { AppSettings.HomeSectionID(rawValue: key) }

    func isCollapsed(_ sectionID: String) -> Bool {
        guard let id = self.sectionID(sectionID) else { return false }
        return !(context?.app.home.isExpanded(id) ?? true)
    }

    func setCollapsed(_ collapsed: Bool, section sectionID: String) {
        guard let id = self.sectionID(sectionID), let context else { return }
        guard context.app.home.isExpanded(id) == collapsed else { return }
        context.app.home.setExpanded(!collapsed, section: id)
        if collapsed, let focused = context.tab.selection.focusedID, sections.first(where: { $0.id == id })?.entries.contains(where: { $0.id == focused }) == true {
            // The focus moves to the header of a section that collapses around it.
            focusedGroupID = sectionID
        }
        render()
        announceToggle(of: id, collapsed: collapsed)
    }

    func setAllCollapsed(_ collapsed: Bool) {
        guard let context else { return }
        // One write for every section (single writes would each start from the stored state).
        var state = context.app.settings[AppSettings.Keys.uiHomeExpandedSections]
        for section in sections { state[section.id.rawValue] = !collapsed }
        guard state != context.app.settings[AppSettings.Keys.uiHomeExpandedSections] else { return }
        _ = context.app.stores.settings.set(state, for: AppSettings.Keys.uiHomeExpandedSections)
        render()
    }

    func activate(_ sectionID: String) {
        setCollapsed(!isCollapsed(sectionID), section: sectionID)
    }

    func menuKind(of sectionID: String) -> ContextMenuLayout.TargetKind {
        self.sectionID(sectionID).map(HomePageContent.menuKind(of:)) ?? .homeSectionHeader
    }

    private func toggle(_ id: AppSettings.HomeSectionID) {
        activate(id.rawValue)
    }

    private func announceToggle(of id: AppSettings.HomeSectionID, collapsed: Bool) {
        guard let context else { return }
        let title = HomeModel.title(of: id)
        context.announce(collapsed ? loc("home.section.announce.collapsed \(title)") : loc("home.section.announce.expanded \(title)"), priority: .low)
        if let header = sectionViews[id.rawValue]?.header {
            NSAccessibility.post(element: header, notification: collapsed ? .rowCollapsed : .rowExpanded)
        }
    }

    /// The header's custom actions (A11Y-G010): Collapse or Expand, and Customize Home….
    private func headerActions(_ section: HomePageSection) -> [NSAccessibilityCustomAction] {
        let key = section.key
        let title = section.isCollapsed ? AccessibleControlLabel.expandSection(section.title).label : AccessibleControlLabel.collapseSection(section.title).label
        var actions = [NSAccessibilityCustomAction(name: title) { [weak self] in
            MainActor.assumeIsolated {
                self?.activate(key)
                return true
            }
        }]
        if let context {
            let customize = AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .viewCustomizeHome))
            actions.append(NSAccessibilityCustomAction(name: customize) {
                MainActor.assumeIsolated {
                    context.sendPaneCommand(.viewCustomizeHome)
                    return true
                }
            })
        }
        return actions
    }

    /// ⇥ / ⇧⇥: the first entry (or the header) of the next or previous section; `false` when
    /// there is none (the focus leaves the page).
    func moveToSection(forward: Bool) -> Bool {
        guard let context else { return false }
        let current: Int? = focusedGroupID.flatMap { key in sections.firstIndex { $0.key == key } }
            ?? context.tab.selection.focusedID.flatMap { positions[$0]?.section }
        let target = forward ? (current.map { $0 + 1 } ?? 0) : (current.map { $0 - 1 } ?? sections.count - 1)
        guard sections.indices.contains(target) else { return false }
        showsKeyboardFocus = true
        let section = sections[target]
        if let first = section.entries.first, !section.isCollapsed {
            focusedGroupID = nil
            context.tab.selection.moveFocus(to: first.id, selects: true)
            scroll(toVisible: .item(first.id), position: .minimal)
        } else {
            focusedGroupID = section.key
            scroll(toVisible: .groupHeader(section.key), position: .minimal)
        }
        selectionDidChange()
        return true
    }

    // MARK: List headers (PANE-054)

    /// A click on a list column: sorts by it, a second click reverses (Mac extra).
    func headerClicked(_ key: PropertyKey, section id: AppSettings.HomeSectionID) {
        guard PropertyCatalog.descriptor(for: key)?.isSortable ?? true else { return }
        let ascending: Bool
        if let current = listSorts[id], current.key == key {
            ascending = !current.ascending
        } else {
            ascending = PropertyCatalog.descriptor(for: key)?.defaultSortAscending ?? true
        }
        listSorts[id] = ExplorerCore.SortDescriptor(key: key, ascending: ascending)
        render()
    }

    /// The list header's menu: the optional columns (PANE-046) and Default Order.
    func presentColumnMenu(for event: NSEvent, in view: NSView) {
        let menu = NSMenu()
        for key in HomePageContent.optionalListColumns {
            let title = PropertyCatalog.descriptor(for: key)?.title(in: .column) ?? key.rawValue
            let item = NSMenuItem(title: title, action: #selector(toggleColumn(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key.rawValue
            item.state = extraColumns.contains(key) ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let reset = NSMenuItem(title: loc("home.list.defaultOrder"), action: #selector(resetSorts(_:)), keyEquivalent: "")
        reset.target = self
        reset.isEnabled = !listSorts.isEmpty
        menu.addItem(reset)
        lastColumnMenu = menu
        if let popper = context?.environment.menuPopper {
            popper.popUpContextMenu(menu, with: event, for: view)
        } else {
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
    }

    @objc private func toggleColumn(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        toggleExtraColumn(PropertyKey(rawValue: raw))
    }

    /// Adds or removes an optional list column.
    func toggleExtraColumn(_ key: PropertyKey) {
        if let index = extraColumns.firstIndex(of: key) {
            extraColumns.remove(at: index)
        } else {
            extraColumns = HomePageContent.optionalListColumns.filter { extraColumns.contains($0) || $0 == key }
        }
        context?.tab.metadata.setColumns(Set([.name, .linkTarget, .cloudStatus, .tags] + extraColumns))
        render()
    }

    @objc private func resetSorts(_ sender: Any?) {
        listSorts = [:]
        render()
    }

    // MARK: Pointer

    /// The pointer moved over the page (hover, info tips, single-click hover selection).
    func pointerMoved(to point: NSPoint?, modifiers: NSEvent.ModifierFlags) {
        guard let context else { return }
        let target: ItemHit = point.map { self.hit(at: $0) } ?? .background
        let id = target.itemID
        let highlights = context.setting(AppSettings.Keys.viewHighlightOnHover) || context.setting(AppSettings.Keys.generalClickItems) == .singleClick
        let header: String? = if case .groupHeader(let key, _) = target { key } else { nil }
        if hoveredItem != (highlights ? id : nil) || hoveredHeader != header {
            hoveredItem = highlights ? id : nil
            hoveredHeader = header
            refreshStates()
        }
        context.selection.pointerEntered(id, modifiers: modifiers)
        if let id, let frame = frame(of: .item(id)), let window = documentView.window {
            context.infoTips.pointerMoved(over: id, frame: window.convertToScreen(documentView.convert(frame, to: nil)), nameIsTruncated: isNameTruncated(id))
        } else {
            context.infoTips.pointerMoved(over: nil, frame: nil, nameIsTruncated: false)
        }
    }

    /// The first responder changed.
    func firstResponderDidChange() {
        refreshStates()
    }

    // MARK: ItemSurface

    func hit(at point: NSPoint) -> ItemHit {
        if let index = pageLayout.header(at: point), sections.indices.contains(index) {
            let key = sections[index].key
            guard let header = sectionViews[key]?.header else { return .groupHeader(key, .label) }
            let local = header.convert(point, from: documentView)
            if header.chevronFrame.contains(local) { return .groupHeader(key, .chevron) }
            if header.titleFrame.insetBy(dx: -4, dy: -4).contains(local) { return .groupHeader(key, .label) }
            return .groupHeader(key, .background)
        }
        guard let position = pageLayout.position(at: point), sections.indices.contains(position.section),
              sections[position.section].entries.indices.contains(position.item) else { return .background }
        let section = sections[position.section]
        let entry = section.entries[position.item]
        switch section.style {
        case .tiles:
            guard let view = tileViews[entry.id] else { return .item(entry.id, .icon) }
            let local = view.itemView.convert(point, from: documentView)
            if view.itemView.iconFrame.insetBy(dx: -2, dy: -2).contains(local) { return .item(entry.id, .icon) }
            if view.itemView.nameTextFrame.insetBy(dx: -1, dy: -1).contains(local) { return .item(entry.id, .name) }
            return .item(entry.id, .icon)
        case .chips:
            return .item(entry.id, .icon)
        case .list:
            guard let row = rowViews[entry.id] else { return .item(entry.id, .background) }
            let local = row.nameCell.convert(point, from: documentView)
            if row.nameCell.iconFrame.insetBy(dx: -2, dy: -2).contains(local) { return .item(entry.id, .icon) }
            if row.nameCell.nameTextFrame.contains(local) { return .item(entry.id, .name) }
            return .item(entry.id, .background)
        }
    }

    func commandClickOpensInNewTab(_ id: ItemID) -> Bool {
        guard let position = positions[id], sections.indices.contains(position.section) else { return false }
        let section = sections[position.section]
        guard section.style == .tiles || section.style == .chips, section.entries.indices.contains(position.item) else { return false }
        let item = section.entries[position.item].item
        return item.isFolderLike || VirtualItems.isVirtual(item)
    }

    func frame(of stop: ItemStop) -> NSRect? {
        switch stop {
        case .item(let id):
            guard let position = positions[id] else { return nil }
            return pageLayout.frame(of: position)
        case .groupHeader(let key):
            return sections.firstIndex { $0.key == key }.map { pageLayout.sections[$0].headerFrame }
        }
    }

    func iconFrame(of id: ItemID) -> NSRect? {
        if let tile = tileViews[id], tile.superview != nil { return documentView.convert(tile.itemView.iconFrame, from: tile.itemView) }
        if let row = rowViews[id], row.superview != nil { return documentView.convert(row.nameCell.iconFrame, from: row.nameCell) }
        if let chip = chipViews[id], chip.superview != nil {
            let frame = documentView.convert(chip.bounds, from: chip)
            return NSRect(x: frame.minX + 6, y: frame.midY - 8, width: 16, height: 16)
        }
        return nil
    }

    func items(intersecting rect: NSRect) -> [ItemID] {
        pageLayout.positions(intersecting: rect).compactMap { position in
            guard sections.indices.contains(position.section), sections[position.section].entries.indices.contains(position.item) else { return nil }
            return sections[position.section].entries[position.item].id
        }
    }

    func stop(from current: ItemStop?, move: ItemMove) -> ItemStop? {
        let start: HomePageLayout.Stop? = switch current {
        case .item(let id)?: positions[id].map(HomePageLayout.Stop.item)
        case .groupHeader(let key)?: sections.firstIndex { $0.key == key }.map(HomePageLayout.Stop.header)
        case nil: nil
        }
        let pageRows = max(1, Int(browserScrollView.contentView.bounds.height / max(1, pageMetrics.rowHeight)) - 1)
        switch pageLayout.stop(from: start, move: move, pageRows: pageRows) {
        case .item(let position)?:
            guard sections.indices.contains(position.section), sections[position.section].entries.indices.contains(position.item) else { return nil }
            return .item(sections[position.section].entries[position.item].id)
        case .header(let index)?:
            return sections.indices.contains(index) ? .groupHeader(sections[index].key) : nil
        case nil:
            return nil
        }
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

    /// The page reports every change of the Model's selection (A11Y-G024).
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

    /// The items in page order (⇧-ranges follow the sections).
    var displayOrder: [ItemID]? {
        sections.filter { !$0.isCollapsed }.flatMap { $0.entries.map(\.id) }
    }

    private var lastPostedFocus: ItemID?

    private func postFocusIfNeeded() {
        guard let context, let focused = context.tab.selection.focusedID, focused != lastPostedFocus,
              documentView.window?.firstResponder === documentView, let element = accessibilityElement(for: focused) else { return }
        lastPostedFocus = focused
        context.postAccessibilityNotification(.focusedUIElementChanged, for: element as AnyObject)
    }

    private func focusedHeaderDidChange(old: String?) {
        refreshStates()
        if let focusedGroupID, let header = sectionViews[focusedGroupID]?.header {
            context?.postAccessibilityNotification(.focusedUIElementChanged, for: header)
        }
    }

    // MARK: Scrolling

    var visibleItemIDs: [ItemID] {
        items(intersecting: documentView.visibleRect)
    }

    var prefetchItemIDs: [ItemID] {
        let visible = documentView.visibleRect
        return items(intersecting: visible.insetBy(dx: 0, dy: -visible.height))
    }

    var scrollAnchor: NavigationHistory.ScrollAnchor? {
        let visible = documentView.visibleRect
        guard let id = visibleItemIDs.first, let frame = frame(of: .item(id)) else { return nil }
        return NavigationHistory.ScrollAnchor(itemID: id, offset: Double(frame.minY - visible.minY))
    }

    func restoreScroll(_ anchor: NavigationHistory.ScrollAnchor) {
        guard let frame = frame(of: .item(anchor.itemID)) else { return }
        scroll(to: NSPoint(x: 0, y: frame.minY - CGFloat(anchor.offset)))
    }

    func reveal(_ ids: [ItemID], position: ScrollPosition) {
        guard let frame = ids.compactMap({ self.frame(of: .item($0)) }).min(by: { $0.minY < $1.minY }) else { return }
        reveal(frame: frame, position: position)
    }

    /// Scrolls a frame into view.
    func reveal(frame: NSRect, position: ScrollPosition) {
        let visible = browserScrollView.contentView.documentVisibleRect
        switch position {
        case .minimal:
            if frame.minY < visible.minY {
                scroll(to: NSPoint(x: 0, y: frame.minY - 8))
            } else if frame.maxY > visible.maxY {
                scroll(to: NSPoint(x: 0, y: frame.maxY + 8 - visible.height))
            }
        case .centered:
            scroll(to: NSPoint(x: 0, y: frame.midY - visible.height / 2))
        case .top:
            scroll(to: NSPoint(x: 0, y: frame.minY - pageMetrics.topMargin))
        }
    }

    private func scroll(to origin: NSPoint) {
        let clip = browserScrollView.contentView
        let y = min(max(0, origin.y), max(0, documentView.frame.height - clip.bounds.height))
        clip.scroll(to: NSPoint(x: 0, y: y))
        browserScrollView.reflectScrolledClipView(clip)
    }

    // MARK: Rename, images

    func renameHost(for id: ItemID) -> (any RenameEditorHost)? {
        reveal([id], position: .minimal)
        if let tile = tileViews[id] { return tile.itemView }
        if let row = rowViews[id] { return row.nameCell }
        return nil
    }

    func sizeColumnsToFit() {}

    func iconImage(of id: ItemID) -> NSImage? {
        if let tile = tileViews[id], let image = tile.itemView.iconView.displayedImage { return NSImage(cgImage: image, size: tile.itemView.iconFrame.size) }
        if let row = rowViews[id], let image = row.nameCell.iconView.displayedImage { return NSImage(cgImage: image, size: row.nameCell.iconFrame.size) }
        return nil
    }

    func isNameTruncated(_ id: ItemID) -> Bool {
        if let tile = tileViews[id] { return tile.itemView.isNameTruncated }
        if let row = rowViews[id] { return row.nameCell.isNameTruncated }
        return false
    }

    func setEmptyStateAccessibility(label: String?, value: String?) {}

    // MARK: Drops (PANE-041, MAC-G025)

    private var dropProposal: DropProposal?
    private var dropKind: DropKind?

    private enum DropKind {
        case reorder(pinIDs: [UUID], index: Int)
        case pin(urls: [URL], index: Int)
        case proposal
    }

    /// The operation of a drag over the page.
    func dragUpdated(_ info: any NSDraggingInfo) -> NSDragOperation {
        guard let context else { return [] }
        let point = documentView.convert(info.draggingLocation, from: nil)
        let quickIndex = sections.firstIndex { $0.id == .quickAccess }
        let pinCount = quickIndex.map { sections[$0].entries.prefix { $0.role == .pinned }.count } ?? 0
        let own = OwnDragRegistry.drag(sequenceNumber: info.draggingSequenceNumber)
        let home = context.app.home
        // Reordering pins: an own drag of pinned tiles over Quick access.
        if let own, let quickIndex, !sections[quickIndex].isCollapsed, pageLayout.sections[quickIndex].frame.contains(point) {
            let pinIDs = own.items.compactMap { home.entry(for: $0.id)?.pinID }
            if !pinIDs.isEmpty, pinIDs.count == own.items.count, let index = pageLayout.pinInsertionIndex(at: point, section: quickIndex, pinCount: pinCount) {
                return setDrop(kind: .reorder(pinIDs: pinIDs, index: index), item: nil, insertion: index, operation: .move)
            }
        }
        if let position = pageLayout.position(at: point), sections.indices.contains(position.section),
           sections[position.section].entries.indices.contains(position.item) {
            let entry = sections[position.section].entries[position.item]
            if entry.role == .tag, let tag = entry.item.tags.first {
                let proposal = context.dropTarget.tagProposal(for: info, tag: TagRef(name: tag.name, color: tag.color), highlight: .item(entry.id))
                context.dropTarget.update(proposal)
                dropProposal = proposal
                return setDrop(kind: .proposal, item: proposal.operation.isEmpty ? nil : entry.id, insertion: nil, operation: proposal.operation)
            }
            if !VirtualItems.isVirtual(entry.item), entry.isAvailable, ItemFacts.isDropFolder(entry.item) || ItemFacts.isApplication(entry.item) {
                let proposal = context.dropTarget.proposal(for: info, over: entry.item)
                context.dropTarget.update(proposal)
                dropProposal = proposal
                let highlighted: ItemID? = if case .item = proposal.highlight { entry.id } else { nil }
                return setDrop(kind: .proposal, item: highlighted, insertion: nil, operation: proposal.operation)
            }
        }
        // Pinning: folders dropped on the Quick access section (not on a tile).
        if let quickIndex, pageLayout.sections[quickIndex].frame.contains(point) {
            let folders = DropTargetController.fileURLs(of: info.draggingPasteboard).filter(\.hasDirectoryPath)
            let ownFolders = own?.items.filter { $0.isFolderLike && !VirtualItems.isVirtual($0) }.map(\.url) ?? []
            let urls = own == nil ? folders : ownFolders
            if !urls.isEmpty {
                let index = pageLayout.pinInsertionIndex(at: point, section: quickIndex, pinCount: pinCount) ?? pinCount
                return setDrop(kind: .pin(urls: urls, index: index), item: nil, insertion: index, operation: .link)
            }
        }
        context.dropTarget.update(.refused)
        return setDrop(kind: nil, item: nil, insertion: nil, operation: [])
    }

    private func setDrop(kind: DropKind?, item: ItemID?, insertion: Int?, operation: NSDragOperation) -> NSDragOperation {
        dropKind = operation.isEmpty ? nil : kind
        if dropItem != item {
            dropItem = item
            refreshStates()
        }
        pinInsertion = insertion
        updateInsertionMark()
        if case .pin? = dropKind, let quickIndex = sections.firstIndex(where: { $0.id == .quickAccess }) {
            documentView.setDropHighlight(pageLayout.sections[quickIndex].contentFrame.union(pageLayout.sections[quickIndex].headerFrame))
        } else {
            documentView.setDropHighlight(nil)
        }
        if case .proposal? = dropKind {} else { context?.environment.dropDescription.hide() }
        return operation
    }

    private func updateInsertionMark() {
        guard let index = pinInsertion, let quickIndex = sections.firstIndex(where: { $0.id == .quickAccess }) else {
            documentView.setInsertionMark(nil)
            return
        }
        let frames = pageLayout.sections[quickIndex].itemFrames
        let spacing = pageMetrics.tileSpacing
        let mark: NSRect
        if frames.isEmpty {
            let content = pageLayout.sections[quickIndex].contentFrame
            mark = NSRect(x: content.minX, y: content.minY, width: 3, height: pageMetrics.tileSize.height)
        } else if index < frames.count {
            let frame = frames[index]
            mark = NSRect(x: frame.minX - spacing / 2 - 1.5, y: frame.minY, width: 3, height: frame.height)
        } else {
            let frame = frames[min(index, frames.count) - 1]
            mark = NSRect(x: frame.maxX + spacing / 2 - 1.5, y: frame.minY, width: 3, height: frame.height)
        }
        documentView.setInsertionMark(mark)
    }

    /// Performs a drop.
    func performDrop(_ info: any NSDraggingInfo) -> Bool {
        guard let context else { return false }
        let kind = dropKind
        let proposal = dropProposal
        dragEnded()
        switch kind {
        case .reorder(let pinIDs, let index)?:
            let store = context.app.stores.quickAccess
            var target = index
            for id in pinIDs {
                // Moving a pin forward removes it before the insertion point first.
                if let current = store.index(of: id), current < target { target -= 1 }
                store.move(id: id, to: target)
                target += 1
            }
            return true
        case .pin(let urls, let index)?:
            let store = context.app.stores.quickAccess
            Task { _ = await store.pin(urls, at: index) }
            return true
        case .proposal?:
            guard let proposal else { return false }
            return context.dropTarget.perform(proposal, info: info, at: documentView.convert(info.draggingLocation, from: nil), in: documentView)
        case nil:
            return false
        }
    }

    /// The drag left the page or ended.
    func dragEnded() {
        dropKind = nil
        dropProposal = nil
        pinInsertion = nil
        documentView.setInsertionMark(nil)
        documentView.setDropHighlight(nil)
        context?.dropTarget.dragExited()
        if dropItem != nil {
            dropItem = nil
            refreshStates()
        }
    }

    // MARK: Accessibility (A11Y-G010)

    /// "Home".
    var accessibilityPageLabel: String {
        context?.tab.titleInfo.baseTitle ?? ""
    }

    /// The section groups in order.
    var accessibilitySections: [Any] {
        sections.compactMap { sectionViews[$0.key] }
    }

    var accessibilityHeadings: [BrowserAccessibilityHeading] {
        sections.map { section in
            let key = section.key
            return BrowserAccessibilityHeading(id: "home." + key, label: section.title) { [weak self] in
                guard let self, let header = self.sectionViews[key]?.header else { return nil }
                self.scroll(toVisible: .groupHeader(key), position: .minimal)
                return header
            }
        }
    }

    func accessibilityElement(for id: ItemID) -> (any NSAccessibilityElementProtocol)? {
        tileViews[id] ?? chipViews[id] ?? rowViews[id]
    }

    /// The element with the keyboard focus.
    var accessibilityFocusedElement: Any? {
        if let focusedGroupID, let header = sectionViews[focusedGroupID]?.header { return header }
        return context?.tab.selection.focusedID.flatMap { accessibilityElement(for: $0) }
    }

    /// The element under a screen point.
    func accessibilityElement(atScreenPoint screenPoint: NSPoint) -> Any? {
        guard let window = documentView.window else { return nil }
        let point = documentView.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        switch hit(at: point) {
        case .item(let id, _): return accessibilityElement(for: id)
        case .groupHeader(let key, _): return sectionViews[key]?.header
        case .background:
            guard let index = pageLayout.section(at: point), sections.indices.contains(index), let view = sectionViews[sections[index].key] else { return nil }
            let local = view.convert(point, from: documentView)
            if let header = view.listHeader, !header.isHidden, header.frame.contains(local) { return header }
            if !view.hintLabel.isHidden, view.hintLabel.frame.contains(local) { return view.hintLabel }
            return view
        }
    }

    /// The A11Y-G002 description of an entry, with the same badge words as in the folder
    /// views (quarantine, sync state, compressed …), so a file reads the same on Home (A11Y-G001).
    func accessibilityDescriptor(for entry: HomeEntry) -> AXItemDescriptor? {
        guard let context else { return nil }
        let state = visualState(for: entry)
        let iconSize: CGFloat = 32
        let iconContent = ItemIconContent(item: entry.item, iconSize: iconSize, isCut: state.isCut, showsHiddenItems: context.showsHiddenItems,
                                          marksQuarantine: context.setting(AppSettings.Keys.viewIconsQuarantineBadge),
                                          partialCopyLabel: context.partialCopyLabel(of: entry.item))
        let style = ItemStyle(state: state, environment: styleEnvironment, shape: .icon)
        let plan = ItemBadgePlanner.plan(for: iconContent, showsThumbnail: false, style: style, iconRect: CGRect(x: 0, y: 0, width: iconSize, height: iconSize))
        let verbosity = ItemSpeechFormatter.Verbosity(rawValue: context.setting(AppSettings.Keys.accessibilityItemDescriptions).rawValue) ?? .standard
        return AXItemDescriptor(item: entry.item, speech: context.speechContext(for: entry.item), verbosity: verbosity, surface: .standalone,
                                returnKeyRenames: context.setting(AppSettings.Keys.keyboardReturnKeyRenames),
                                badgeStates: plan.additionalAccessibilityStates + style.accessibilityStates)
    }

    private func applyAccessibility(to view: NSView, entry: HomeEntry) {
        guard let descriptor = accessibilityDescriptor(for: entry) else { return }
        descriptor.apply(to: view)
        var help: [String] = []
        if let subtitle = entry.subtitle { help.append(subtitle) }
        if let reason = entry.reason { help.append(reason.text) }
        if !entry.isAvailable { help.append(loc("home.notAvailable")) }
        if entry.role == .pinned { help.append(loc("home.accessibility.pinned")) }
        if entry.role == .frequent { help.append(loc("home.accessibility.frequent")) }
        if !help.isEmpty { view.setAccessibilityHelp(help.joined(separator: ", ")) }
    }

    /// The hover actions of a card as custom actions (A11Y-G010): Pin/Unpin, Open File Location,
    /// Remove from Recent, Remove from Quick Access, Show Context Menu.
    func customActions(for entry: HomeEntry) -> [NSAccessibilityCustomAction] {
        guard let context else { return [] }
        let commandContext = context.app.dispatcher.contextMenuContext(tab: context.tab, targetKind: context.menus.targetKind(for: [entry.item]),
                                                                       clickedItem: entry.item)
        let source = DispatcherCommandSource(app: context.app, context: commandContext)
        let commands: [CommandID] = switch entry.role {
        case .pinned: [.filePinToQuickAccess, .fileOpenFileLocation]
        case .frequent: [.filePinToQuickAccess, .fileRemoveFromQuickAccess, .fileOpenFileLocation]
        case .favorite: [.fileOpenFileLocation, .fileAddToFavorites]
        case .recent, .recommended: [.fileOpenFileLocation, .fileRemoveFromRecent]
        case .tag: []
        }
        var actions: [NSAccessibilityCustomAction] = []
        for command in commands {
            let state = source.state(for: command)
            guard state.isEnabled, !state.isHidden else { continue }
            let title = state.titleText ?? CommandCatalog.descriptor(for: command).map { descriptor in
                state.titleOverride.map { descriptor.title(for: $0) } ?? descriptor.title
            } ?? CommandCatalog.title(of: command)
            actions.append(NSAccessibilityCustomAction(name: AccessibleControlLabel.removingEllipsis(title)) {
                MainActor.assumeIsolated { source.perform(command, payload: nil) }
            })
        }
        actions.append(NSAccessibilityCustomAction(name: loc("home.accessibility.showMenu")) { [weak self] in
            MainActor.assumeIsolated { self?.accessibilityShowMenu(for: entry.id) ?? false }
        })
        return actions
    }

    private func accessibilityOpen(_ id: ItemID) -> Bool {
        guard let context, context.tab.contents.item(withID: id) != nil else { return false }
        context.selection.open(id, modifiers: [])
        return true
    }

    private func accessibilityShowMenu(for id: ItemID) -> Bool {
        guard let context, context.tab.contents.item(withID: id) != nil else { return false }
        if !context.tab.selection.isSelected(id) { context.tab.selection.select(id) }
        context.tab.selection.moveFocus(to: id, selects: false)
        context.menus.presentForFocusedItem(modifiers: [])
        return true
    }

    private func accessibilitySelect(_ id: ItemID, _ selected: Bool) {
        guard let selection = context?.tab.selection, selection.isSelected(id) != selected else { return }
        selection.toggle(id, cause: .toggle)
    }
}
