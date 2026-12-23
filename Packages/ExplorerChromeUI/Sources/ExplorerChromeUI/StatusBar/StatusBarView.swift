import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The cell of the activity item: the text starts after the progress ring.
@MainActor
final class StatusActivityCell: NSButtonCell {
    /// The room for the ring.
    static let leadingReserve: CGFloat = 22

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        var rect = super.drawingRect(forBounds: rect)
        let isRTL = controlView?.userInterfaceLayoutDirection == .rightToLeft
        rect.size.width -= Self.leadingReserve
        if !isRTL { rect.origin.x += Self.leadingReserve }
        return rect
    }
}

/// The background-activity item of the status bar: a progress ring and a short text; a click
/// opens the File Operations window (PANE-104, §5.4).
@MainActor
final class StatusActivityButton: AccessibleButton {
    let ring = ProgressRing(frame: NSRect(x: 0, y: 0, width: 14, height: 14))

    override class var cellClass: AnyClass? {
        get { StatusActivityCell.self }
        set {}
    }

    init() {
        super.init(symbolName: nil, title: "", label: AccessibleControlLabel(label: ""))
        imagePosition = .noImage
        alignment = .left
        font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        contentTintColor = .secondaryLabelColor
        ring.lineWidth = 1.5
        addSubview(ring)
        setAccessibilityIdentifier("statusBar.activity")
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override var acceptsFirstResponder: Bool { isEnabled && !ChromeFocus.isPointerEvent(NSApp?.currentEvent) }
    override var canBecomeKeyView: Bool { isEnabled && !isHidden && ChromeFocus.tabReachesControls(environment) }

    override func layout() {
        super.layout()
        ring.frame = mirroredIfNeeded(NSRect(x: 4, y: (bounds.height - 14) / 2, width: 14, height: 14))
    }

    override var intrinsicContentSize: NSSize {
        let text = (title as NSString).size(withAttributes: [.font: font ?? NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)])
        return NSSize(width: ceil(text.width) + 30, height: 20)
    }

    override func accessibilityValue() -> Any? { ring.accessibilityValueText }
}

/// An icon button of the status bar (the × that clears the filters, PANE-101): Space, Return
/// and Enter press it while it has keyboard focus, in every window state.
@MainActor
final class StatusBarButton: AccessibleButton {
    override func keyDown(with event: NSEvent) {
        let presses = [ChromeKeyCode.space, ChromeKeyCode.returnKey, ChromeKeyCode.enter].contains(event.keyCode)
        guard presses, event.modifierFlags.chromeRelevant.isEmpty else {
            super.keyDown(with: event)
            return
        }
        if isEnabled { performClick(nil) }
    }
}

/// The Details / Large icons buttons: a radio group "Layout" (A11Y-G011) that F6 can focus in
/// every keyboard mode (the status bar's F6 stop); ⇥ stops on it only with Keyboard navigation.
@MainActor
final class StatusLayoutControl: NSSegmentedControl {
    /// The accessibility environment (Keyboard navigation).
    var environment: AccessibilityEnvironment?

    override var acceptsFirstResponder: Bool { isEnabled && !isHidden && !ChromeFocus.isPointerEvent(NSApp?.currentEvent) }
    override var canBecomeKeyView: Bool { isEnabled && !isHidden && ChromeFocus.tabReachesControls(environment) }
}

/// The status bar at the bottom of the window (§5.2, PANE-100 … PANE-104, SRCH-029, DEV-126,
/// D-66, §5 resolved note 2): the item count ("N items", "N items (filtered)" with a clear
/// button), the selection count and size, the free space of the current volume, the Git summary,
/// the background activity, the optional icon size slider and the Details / Large icons buttons.
///
/// Every text comes from the Model (`ContentCounts`, `SelectionSummary`, the volume list) in the
/// formats of `view.sizeUnits`; the view updates through Observation, at most once per main-queue
/// turn. The bar is an accessibility group "Status bar" / „Statusleiste“.
@MainActor
public final class StatusBarView: NSView {
    /// The window.
    public let windowModel: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    let commands: ChromeCommands
    let menus: ChromeContextMenus
    /// The chrome's own background work (folder sizes, tree expansion).
    public let activities: ChromeActivityCenter

    let itemCountLabel = StatusBarView.label("statusBar.items")
    let clearFiltersButton: AccessibleButton
    let selectionLabel = StatusBarView.label("statusBar.selection")
    let freeSpaceLabel = StatusBarView.label("statusBar.freeSpace")
    /// A note about the location: "Read-only volume" (DEV-012), "Saving to: ~/Documents" in a
    /// library (DEV-112).
    let noteLabel = StatusBarView.label("statusBar.note")
    /// "1 sync issue" / „1 Synchronisierungsproblem“ in a cloud folder: a click selects the
    /// affected items (DEV-068).
    let syncIssuesButton: StatusBarButton
    let gitButton: AccessibleButton
    let activityButton = StatusActivityButton()
    /// ⨂ beside the progress of a comparison (CMP-005).
    let cancelComparisonButton: AccessibleButton
    let iconSizeSlider = NSSlider(value: 48, minValue: 16, maxValue: 256, target: nil, action: nil)
    let viewButtons = StatusLayoutControl()
    private let topSeparator = NSBox()
    private var tracker: ObservationTracker?
    private var packageSizes: [URL: Int64] = [:]
    private var packageTasks: [URL: Task<Void, Never>] = [:]
    private var packageActivity: UUID?
    private var gitTask: Task<Void, Never>?
    private var gitChangesTask: Task<Void, Never>?
    private var gitRefreshWork: ScheduledWork?
    private var gitFolder: URL?
    /// The Git summary shown now.
    public private(set) var gitSummary: GitSummary?

    /// The height of the bar at 100 % text size (24 pt, PANE-100).
    public static var height: CGFloat { height(forTextScale: 1) }
    /// The height at a text scale (taller with a larger status-bar font, A11Y-G081).
    public static func height(forTextScale scale: Double) -> CGFloat { max(24, Metrics(scale: scale).statusBarHeight) }
    /// The text scale the bar is drawn at.
    public private(set) var textScale: Double = 1
    /// The height of the bar at its text scale.
    public var preferredHeight: CGFloat { Self.height(forTextScale: textScale) }

    /// Draws the bar at a text scale (fonts, symbols; the window relayouts with ``preferredHeight``).
    public func applyTextScale(_ scale: Double) {
        let scale = TextScale.clamped(scale)
        guard scale != textScale else { return }
        textScale = scale
        let font = Typography(scale: scale).font(.statusBar)
        for field in [itemCountLabel, selectionLabel, freeSpaceLabel, noteLabel] { field.font = font }
        gitButton.font = font
        syncIssuesButton.font = font
        activityButton.font = font
        activityButton.invalidateIntrinsicContentSize()
        let symbolSize = (11 * CGFloat(scale)).rounded()
        gitButton.image = SymbolCatalog.image("arrow.triangle.branch", accessibilityDescription: nil, pointSize: symbolSize)
        syncIssuesButton.image = SymbolCatalog.image(Self.syncIssuesSymbol, accessibilityDescription: nil, pointSize: symbolSize)
        clearFiltersButton.image = SymbolCatalog.image(SymbolCatalog.symbolName(for: .viewClearFilters), accessibilityDescription: nil, pointSize: symbolSize)
        configureLayoutSegments(symbolSize: symbolSize)
        needsLayout = true
    }

    private func configureLayoutSegments(symbolSize: CGFloat) {
        viewButtons.setImage(SymbolCatalog.image("list.bullet", accessibilityDescription: CommandCatalog.title(of: .viewLayoutDetails), pointSize: symbolSize),
                             forSegment: Self.detailsSegment)
        viewButtons.setImage(SymbolCatalog.image("square.grid.2x2", accessibilityDescription: CommandCatalog.title(of: .viewLayoutLargeIcons), pointSize: symbolSize),
                             forSegment: Self.largeIconsSegment)
        let width = (24 * CGFloat(textScale)).rounded()
        viewButtons.setWidth(width, forSegment: Self.detailsSegment)
        viewButtons.setWidth(width, forSegment: Self.largeIconsSegment)
    }

    /// The segments of the layout buttons.
    static let detailsSegment = 0
    static let largeIconsSegment = 1

    /// A status bar for a window.
    public init(windowModel: WindowModel, dependencies: ChromeDependencies, activities: ChromeActivityCenter = ChromeActivityCenter()) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        self.activities = activities
        commands = ChromeCommands(app: windowModel.app, window: windowModel)
        menus = ChromeContextMenus(app: windowModel.app, dependencies: dependencies)
        clearFiltersButton = StatusBarButton(symbolName: SymbolCatalog.symbolName(for: .viewClearFilters), label: AccessibleControlLabel(command: .viewClearFilters))
        gitButton = StatusBarButton(symbolName: "arrow.triangle.branch", title: "", label: AccessibleControlLabel(label: ""))
        syncIssuesButton = StatusBarButton(symbolName: Self.syncIssuesSymbol, title: "", label: AccessibleControlLabel(label: ""))
        cancelComparisonButton = StatusBarButton(symbolName: "xmark.circle", label: AccessibleControlLabel(label: loc("statusBar.comparison.cancel")))
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: Self.height))
        topSeparator.boxType = .separator
        addSubview(topSeparator)
        for view in [itemCountLabel, selectionLabel, freeSpaceLabel, noteLabel] { addSubview(view) }
        configureButtons()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(loc("statusBar.accessibility.label"))
        setAccessibilityIdentifier("statusBar")
        tracker = ObservationTracker.track { [weak self] in self?.update() }
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        tracker?.invalidate()
        for task in packageTasks.values { task.cancel() }
        gitTask?.cancel()
        gitChangesTask?.cancel()
        gitRefreshWork?.cancel()
        syncIssueScan?.task.cancel()
        activities.end(packageActivity)
    }

    nonisolated public override var isFlipped: Bool { true }
    public override var mouseDownCanMoveWindow: Bool { false }

    private static func label(_ identifier: String) -> NSTextField {
        let field = NSTextField(labelWithString: "")
        field.font = Typography().font(.statusBar)
        field.textColor = .secondaryLabelColor
        field.lineBreakMode = .byTruncatingTail
        field.setAccessibilityIdentifier(identifier)
        return field
    }

    private func configureButtons() {
        clearFiltersButton.environment = dependencies.environment
        clearFiltersButton.target = self
        clearFiltersButton.action = #selector(clearFilters(_:))
        clearFiltersButton.setAccessibilityIdentifier("statusBar.clearFilters")
        (clearFiltersButton.cell as? NSButtonCell)?.imageScaling = .scaleProportionallyDown
        clearFiltersButton.image = SymbolCatalog.image(SymbolCatalog.symbolName(for: .viewClearFilters), accessibilityDescription: nil, pointSize: 11)
        addSubview(clearFiltersButton)

        cancelComparisonButton.environment = dependencies.environment
        cancelComparisonButton.target = self
        cancelComparisonButton.action = #selector(cancelComparison(_:))
        cancelComparisonButton.toolTip = loc("statusBar.comparison.cancel")
        cancelComparisonButton.setAccessibilityIdentifier("statusBar.cancelComparison")
        cancelComparisonButton.isHidden = true
        addSubview(cancelComparisonButton)

        gitButton.environment = dependencies.environment
        gitButton.font = Typography().font(.statusBar)
        gitButton.contentTintColor = .secondaryLabelColor
        gitButton.image = SymbolCatalog.image("arrow.triangle.branch", accessibilityDescription: nil, pointSize: 11)
        gitButton.imagePosition = .imageLeading
        gitButton.target = self
        gitButton.action = #selector(selectGitChanges(_:))
        gitButton.setAccessibilityIdentifier("statusBar.git")
        addSubview(gitButton)

        syncIssuesButton.environment = dependencies.environment
        syncIssuesButton.font = Typography().font(.statusBar)
        syncIssuesButton.contentTintColor = .secondaryLabelColor
        syncIssuesButton.image = SymbolCatalog.image(Self.syncIssuesSymbol, accessibilityDescription: nil, pointSize: 11)
        syncIssuesButton.imagePosition = .imageLeading
        syncIssuesButton.target = self
        syncIssuesButton.action = #selector(selectSyncIssues(_:))
        syncIssuesButton.setAccessibilityIdentifier("statusBar.syncIssues")
        syncIssuesButton.isHidden = true
        addSubview(syncIssuesButton)

        activityButton.environment = dependencies.environment
        activityButton.target = self
        activityButton.action = #selector(showFileOperations(_:))
        addSubview(activityButton)

        iconSizeSlider.controlSize = .mini
        iconSizeSlider.target = self
        iconSizeSlider.action = #selector(iconSizeChanged(_:))
        iconSizeSlider.isContinuous = true
        iconSizeSlider.setAccessibilityLabel(loc("statusBar.iconSize.label"))
        iconSizeSlider.setAccessibilityIdentifier("statusBar.iconSize")
        addSubview(iconSizeSlider)

        viewButtons.environment = dependencies.environment
        viewButtons.segmentCount = 2
        viewButtons.trackingMode = .selectOne
        viewButtons.segmentStyle = .separated
        viewButtons.controlSize = .small
        configureLayoutSegments(symbolSize: 11)
        viewButtons.target = self
        viewButtons.action = #selector(layoutButtonChanged(_:))
        viewButtons.setAccessibilityRole(.radioGroup)
        viewButtons.setAccessibilityLabel(loc("statusBar.layout.label"))
        viewButtons.setAccessibilityIdentifier("statusBar.layout")
        addSubview(viewButtons)
    }

    // MARK: Model

    /// The active tab.
    var tab: TabModel? { windowModel.activeTab }

    /// Re-reads counts, selection, free space, activity and the layout (observed).
    func update() {
        let settings = app.settings
        _ = app.keyBindings.revision
        let tab = self.tab
        let counts = tab?.contents.counts ?? ContentCounts()
        let access = tab.flatMap(Self.accessText(of:))
        // Two folders have their own status lines (TAB-083); the count stays here only next to
        // the button that clears the filters.
        let sidesShowCounts = windowModel.isSplit
        itemCountLabel.stringValue = tab == nil || (sidesShowCounts && (!counts.isFiltered || access != nil)) ? "" : access ?? counts.itemsText
        // A comparison counts its pairs or differences itself (CMP-005).
        if let comparison = tab?.comparison { itemCountLabel.stringValue = comparison.statusText }
        clearFiltersButton.isHidden = !counts.isFiltered || access != nil
        let clearTitle = AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .viewClearFilters))
        clearFiltersButton.controlLabel = AccessibleControlLabel(label: clearTitle, help: commands.shortcutText(for: .viewClearFilters, formatter: dependencies.functionKeys))
        clearFiltersButton.toolTip = clearTitle

        // While a drag hovers a target, the drop description replaces the selection (OPS-024);
        // a transient message ("Nothing to paste") does for 2 s (A11Y-G027, A11Y-G121).
        selectionLabel.stringValue = dropText ?? feedbackText ?? (sidesShowCounts ? "" : selectionText(tab: tab, settings: settings))
        let freeSpace = freeSpaceText(tab: tab, settings: settings)
        freeSpaceLabel.stringValue = freeSpace ?? ""
        freeSpaceLabel.isHidden = freeSpace == nil
        let note = noteText(tab: tab)
        noteLabel.stringValue = note ?? ""
        noteLabel.isHidden = note == nil
        updateSyncIssues(tab: tab)
        updateGit(tab: tab)
        updateActivity(tab: tab, settings: settings)
        updateSlider(tab: tab, settings: settings)
        updateLayoutButtons(tab: tab)
        needsLayout = true
    }

    /// The text of a folder whose contents the user cannot see (NAV-G023): "Drop box – contents
    /// hidden" for write-only folders, "No access" without read access; `nil` otherwise (the
    /// item count).
    static func accessText(of tab: TabModel) -> String? {
        guard tab.location.folderURL != nil, let access = tab.directory?.accessClass else { return nil }
        switch access {
        case .writeOnly: return loc("statusBar.access.dropBox")
        case .traverseOnly, .noAccess: return loc("statusBar.access.none")
        default: return nil
        }
    }

    /// The drop description of the drag that hovers one of the window's drop targets (OPS-024).
    var dropText: String? {
        dependencies.dropStatus.text(forWindow: windowModel.id)
    }

    /// The transient message of the window ("Nothing to paste", a refused key): every beep comes
    /// with this visible text and an announcement (`UserFeedback`, A11Y-G121).
    var feedbackText: String? {
        app.feedback.message(for: windowModel.id)?.text
    }

    /// The notes about the location, joined: "Limited access" in a list-only folder (NAV-G026),
    /// the search backends of settled search results ("Searched with Spotlight", SRCH-099),
    /// "Read-only volume" (DEV-012), "Saving to: ~/Documents" in a library with a save location
    /// (DEV-112). The sync issues of a cloud folder have their own button (DEV-068).
    func noteText(tab: TabModel?) -> String? {
        guard let tab else { return nil }
        var notes: [String] = []
        if Self.isLimitedAccess(tab) { notes.append(loc("statusBar.access.limited")) }
        if tab.search.isActive, let sources = tab.search.sourceStatusText, !sources.isEmpty { notes.append(sources) }
        switch tab.location {
        case .library(let id):
            if let saving = app.virtualProviders.library?.savingToText(for: id) { notes.append(saving) }
        case .folder(let url):
            if app.volumes.volume(containing: url)?.isReadOnly == true { notes.append(loc("statusBar.volume.readOnly")) }
        default:
            break
        }
        return notes.isEmpty ? nil : notes.joined(separator: Self.noteSeparator)
    }

    /// The separator between notes.
    static let noteSeparator = " · "

    /// Whether the tab shows a folder that lists names without attributes (r without x,
    /// NAV-G026).
    static func isLimitedAccess(_ tab: TabModel) -> Bool {
        guard tab.location.folderURL != nil, let directory = tab.directory else { return false }
        return directory.isLimitedAccess || directory.accessClass == .listOnly
    }

    // MARK: Sync issues (DEV-068, SRCH-020)

    /// What a sync-issue scan was computed for: the tab, the arrangement of its snapshot and the
    /// directory revision its rows come from (loaded details such as a provider's error replace
    /// rows in place and keep the arrangement's generation).
    struct SyncIssueKey: Hashable {
        /// The tab.
        var tabID: UUID
        /// The snapshot's arrangement generation.
        var generation: Int
        /// The tab's directory revision.
        var revision: Int
    }

    /// Finds the shown items with sync issues in a snapshot (runs off the main actor for large
    /// snapshots; tests inject a recording scanner).
    typealias SyncIssueScanner = @Sendable (ContentsSnapshot) -> [ItemID]

    /// Snapshots of up to this many rows are scanned on the main actor, so the button appears
    /// together with the items of an ordinary folder; larger ones are scanned off the main
    /// actor: every row is materialized for its cloud status, and a 100,000-hit search arranges
    /// a new snapshot for its streamed batches (SRCH-020: the main thread never walks them).
    static let synchronousSyncIssueLimit = FolderContents.defaultSynchronousLimit

    /// The scanner of sync issues (``syncIssueIDs(in:)``).
    var syncIssueScanner: SyncIssueScanner = StatusBarView.syncIssueIDs(in:)

    /// The newest scan result.
    private var syncIssueResult: (key: SyncIssueKey, ids: [ItemID])?
    /// The off-main scan that runs (one at a time: when it ends, the rows shown then are
    /// scanned if they changed meanwhile).
    private var syncIssueScan: (key: SyncIssueKey, task: Task<[ItemID], Never>)?

    /// Whether an off-main scan for sync issues runs (tests).
    var isScanningSyncIssues: Bool { syncIssueScan != nil }

    /// The SF Symbol of the sync-issue button.
    static let syncIssuesSymbol = "exclamationmark.icloud"

    /// The shown items whose cloud provider reports an error, in view order, each once (an item
    /// listed in several groups counts once; DEV-068). Checks for cancellation between rows.
    nonisolated static func syncIssueIDs(in snapshot: ContentsSnapshot) -> [ItemID] {
        var ids: [ItemID] = []
        var seen = Set<ItemID>()
        for row in 0..<snapshot.count {
            if row % 4_096 == 4_095, Task.isCancelled { return [] }
            guard case .error? = snapshot[row].cloudStatus else { continue }
            let id = snapshot.id(atRow: row)
            if seen.insert(id).inserted { ids.append(id) }
        }
        return ids
    }

    /// The key of a tab's shown rows.
    func syncIssueKey(of tab: TabModel) -> SyncIssueKey {
        SyncIssueKey(tabID: tab.id, generation: tab.contents.snapshot.generation, revision: tab.directory?.revision ?? 0)
    }

    /// The items with sync issues the button counts and selects: the result for the tab's
    /// current rows; for a large snapshot without one, a scan starts off the main actor and the
    /// tab's previous result stays until it ends (nothing for another tab).
    func syncIssueItemIDs(of tab: TabModel) -> [ItemID] {
        let key = syncIssueKey(of: tab)
        if let result = syncIssueResult, result.key == key { return result.ids }
        let snapshot = tab.contents.snapshot
        if snapshot.count <= Self.synchronousSyncIssueLimit {
            let ids = syncIssueScanner(snapshot)
            syncIssueResult = (key, ids)
            return ids
        }
        if syncIssueScan == nil { startSyncIssueScan(key: key, snapshot: snapshot) }
        guard let previous = syncIssueResult, previous.key.tabID == tab.id else { return [] }
        return previous.ids
    }

    /// Scans a snapshot off the main actor; the result applies when it ends.
    private func startSyncIssueScan(key: SyncIssueKey, snapshot: ContentsSnapshot) {
        let scanner = syncIssueScanner
        let task = Task.detached(priority: .utility) { scanner(snapshot) }
        syncIssueScan = (key, task)
        Task { [weak self] in
            let ids = await task.value
            self?.syncIssueScanEnded(key: key, ids: ids)
        }
    }

    /// Keeps the result of an ended scan while it belongs to the active tab (the tab's newest
    /// rows are scanned next when they changed meanwhile) and refreshes the button.
    private func syncIssueScanEnded(key: SyncIssueKey, ids: [ItemID]) {
        guard syncIssueScan?.key == key else { return }
        syncIssueScan = nil
        let tab = self.tab
        if tab?.id == key.tabID { syncIssueResult = (key, ids) }
        updateSyncIssues(tab: tab)
        needsLayout = true
    }

    /// Shows "1 sync issue" / „1 Synchronisierungsproblem“ (plural forms) while items of the
    /// shown folder report sync errors.
    private func updateSyncIssues(tab: TabModel?) {
        let count = tab.map { syncIssueItemIDs(of: $0).count } ?? 0
        guard count > 0 else {
            syncIssuesButton.isHidden = true
            return
        }
        let text = loc("statusBar.cloud.syncIssues \(count)")
        syncIssuesButton.isHidden = false
        syncIssuesButton.title = text
        syncIssuesButton.controlLabel = AccessibleControlLabel(label: text, help: loc("statusBar.cloud.syncIssues.help"))
        syncIssuesButton.toolTip = loc("statusBar.cloud.syncIssues.help")
    }

    /// The sync-issue button: selects the affected items in the item list (DEV-068).
    @objc private func selectSyncIssues(_ sender: Any?) {
        selectSyncIssueItems()
    }

    /// Selects the items the button counts that are still shown; the first one is focused
    /// (also tests).
    func selectSyncIssueItems() {
        guard let tab else { return }
        let snapshot = tab.contents.snapshot
        let ids = syncIssueItemIDs(of: tab).filter { snapshot.contains($0) }
        guard !ids.isEmpty else { return }
        tab.selection.setSelection(ids, focus: ids.first, anchor: ids.first, cause: .programmatic)
    }

    /// "2 items selected  4.21 MB"; packages count with their recursive size (PANE-102).
    func selectionText(tab: TabModel?, settings: AppSettings) -> String {
        guard let tab, !tab.selection.isEmpty else {
            cancelPackageSizes()
            return ""
        }
        let summary = tab.selection.summary
        let packages = tab.selection.selectedItems.filter { $0.kind == .package && ($0.size ?? 0) == 0 && !VirtualItems.isVirtual($0) }
        requestPackageSizes(for: packages.map(\.url))
        let units = settings[AppSettings.Keys.viewSizeUnits]
        let locale = LocalizationOverride.formattingLocale
        let pendingPackages = packages.contains { packageSizes[$0.url.standardizedFileURL] == nil }
        if summary.isPending || (pendingPackages && dependencies.folderSizes != nil) {
            return loc("statusBar.selection.calculating \(summary.countText)")
        }
        let packageBytes = packages.reduce(Int64(0)) { $0 + (packageSizes[$1.url.standardizedFileURL] ?? 0) }
        var total = summary
        total.fileBytes += packageBytes
        guard let size = total.fileBytes > 0 ? SizeFormatter(units: units, locale: locale).string(fromByteCount: total.fileBytes) : total.sizeText(units: units, locale: locale) else {
            return summary.countText
        }
        return loc("statusBar.selection.withSize \(summary.countText) \(size)")
    }

    /// Whether package-size walks must wait (TABS-G12): the window's tab is not foreground (an
    /// occluded or minimized window, a hidden app) or memory or thermal pressure pauses them.
    /// The selection keeps reading "Calculating…" and the walks restart when allowed (observed).
    var sizesArePaused: Bool {
        guard let tab else { return false }
        return tab.activityTier != .foreground || app.resources.pausesFolderSizes
    }

    /// Whether a package-size walk runs now (tests).
    var runningPackageWalks: Int { packageTasks.count }

    private func requestPackageSizes(for urls: [URL]) {
        guard let provider = dependencies.folderSizes else { return }
        let wanted = Set(urls.map(\.standardizedFileURL))
        let paused = sizesArePaused
        for (url, task) in packageTasks where paused || !wanted.contains(url) {
            task.cancel()
            packageTasks[url] = nil
        }
        guard !paused else {
            activities.end(packageActivity)
            packageActivity = nil
            return
        }
        for url in wanted where packageSizes[url] == nil && packageTasks[url] == nil {
            packageTasks[url] = Task { [weak self] in
                var last: FolderSizeProgress?
                for await progress in provider.sizes(of: url) {
                    last = progress
                    if Task.isCancelled { break }
                }
                guard let self, !Task.isCancelled else { return }
                self.packageTasks[url] = nil
                if let last { self.packageSizes[url] = last.logicalSize }
                if self.packageTasks.isEmpty {
                    self.activities.end(self.packageActivity)
                    self.packageActivity = nil
                }
                self.update()
            }
        }
        if !packageTasks.isEmpty, packageActivity == nil { packageActivity = activities.begin(.folderSize) }
    }

    private func cancelPackageSizes() {
        for task in packageTasks.values { task.cancel() }
        packageTasks.removeAll()
        activities.end(packageActivity)
        packageActivity = nil
    }

    /// "12.3 GB available" for folders of a mounted volume (`view.statusBar.freeSpace`); nothing
    /// in search results and virtual locations (SRCH-029, §5 resolved note 2).
    func freeSpaceText(tab: TabModel?, settings: AppSettings) -> String? {
        guard settings[AppSettings.Keys.viewStatusBarFreeSpace], let tab, case .folder(let url) = tab.location,
              let capacity = app.volumes.volume(containing: url)?.capacity, capacity.total > 0 else { return nil }
        let text = SizeFormatter(units: settings[AppSettings.Keys.viewSizeUnits], locale: LocalizationOverride.formattingLocale).string(fromByteCount: capacity.free)
        return loc("statusBar.freeSpace \(text)")
    }

    // MARK: Git (DEV-126)

    private func updateGit(tab: TabModel?) {
        let folder = tab?.folderURL
        guard let provider = dependencies.gitSummaries, let folder else {
            gitTask?.cancel()
            gitChangesTask?.cancel()
            gitRefreshWork?.cancel()
            gitFolder = nil
            gitSummary = nil
            gitButton.isHidden = true
            return
        }
        if folder != gitFolder {
            gitFolder = folder
            gitTask?.cancel()
            gitTask = Task { [weak self] in
                let summary = await provider.summary(for: folder)
                guard let self, !Task.isCancelled, self.gitFolder == folder else { return }
                self.gitSummary = summary
                self.applyGit()
            }
            followGitChanges(of: folder, provider: provider)
        }
        applyGit()
    }

    /// Re-queries the summary whenever the repository of the shown folder changes (DEV-127:
    /// the provider's FSEvents on the repository metadata), debounced.
    private func followGitChanges(of folder: URL, provider: any GitSummaryProviding) {
        gitChangesTask?.cancel()
        gitRefreshWork?.cancel()
        let changes = provider.changes(for: folder)
        gitChangesTask = Task { [weak self] in
            for await _ in changes {
                guard let self, !Task.isCancelled, self.gitFolder == folder else { return }
                self.scheduleGitRefresh(of: folder, provider: provider)
            }
        }
    }

    private func scheduleGitRefresh(of folder: URL, provider: any GitSummaryProviding) {
        gitRefreshWork?.cancel()
        gitRefreshWork = app.scheduler.schedule(after: Self.gitRefreshDelay) { [weak self] in
            guard let self, self.gitFolder == folder else { return }
            self.gitRefreshWork = nil
            self.gitTask?.cancel()
            self.gitTask = Task { [weak self] in
                let summary = await provider.summary(for: folder)
                guard let self, !Task.isCancelled, self.gitFolder == folder else { return }
                self.gitSummary = summary
                self.applyGit()
            }
        }
    }

    /// The debounce of Git re-queries after repository changes (DEV-127).
    static let gitRefreshDelay: TimeInterval = 0.3

    private func applyGit() {
        guard let summary = gitSummary else {
            gitButton.isHidden = true
            return
        }
        let text = Self.gitText(summary)
        gitButton.isHidden = false
        gitButton.title = text
        gitButton.controlLabel = AccessibleControlLabel(label: text, help: summary.isTimedOut ? nil : loc("statusBar.git.help"))
        gitButton.toolTip = summary.isTimedOut ? text : loc("statusBar.git.help")
        gitButton.isEnabled = !summary.isTimedOut && !summary.changedItems.isEmpty
        needsLayout = true
    }

    /// "main ↑2 | +1 ~3 −0 | +2 ~5 −1"; "Git status unavailable (timeout)" (DEV-126).
    public static func gitText(_ summary: GitSummary) -> String {
        if summary.isTimedOut { return loc("statusBar.git.timeout") }
        var branch = summary.branch ?? loc("statusBar.git.detached")
        if summary.ahead > 0 { branch += " ↑\(summary.ahead)" }
        if summary.behind > 0 { branch += " ↓\(summary.behind)" }
        func changes(_ value: GitSummary.Changes) -> String { "+\(value.added) ~\(value.modified) −\(value.deleted)" }
        return "\(branch) | \(changes(summary.index)) | \(changes(summary.workingTree))"
    }

    @objc private func selectGitChanges(_ sender: Any?) {
        guard let tab, let summary = gitSummary else { return }
        let wanted = Set(summary.changedItems.map { $0.standardizedFileURL.path(percentEncoded: false) })
        // View order (visibleIDs is an unordered set), so focus and anchor land on the first change in view.
        var seen = Set<ItemID>()
        let ids = tab.contents.snapshot.itemIDs.filter { id in
            guard seen.insert(id).inserted, let item = tab.contents.item(withID: id) else { return false }
            return wanted.contains(item.url.standardizedFileURL.path(percentEncoded: false))
        }
        tab.selection.setSelection(ids, focus: ids.first, anchor: ids.first, cause: .programmatic)
    }

    // MARK: Activity (PANE-104)

    /// The activity text shown now, `nil` without background work.
    public private(set) var activityText: String?

    private func updateActivity(tab: TabModel?, settings: AppSettings) {
        guard settings[AppSettings.Keys.viewStatusBarBackgroundActivity] else {
            activityText = nil
            activityButton.isHidden = true
            cancelComparisonButton.isHidden = true
            return
        }
        let operations = app.operations.activeJobs
        var text: String?
        var fraction: Double?
        var cancelsComparison = false
        if !operations.isEmpty {
            text = loc("statusBar.activity.operations \(operations.count)")
            fraction = app.operations.overallFraction
        } else if let comparison = tab?.comparison, let progress = comparison.progressText {
            // "Comparing contents: 84 of 119" with ⨂ (CMP-005).
            text = progress
            fraction = comparison.progressFraction
            cancelsComparison = true
        } else if let tab, tab.search.isRunning {
            // "Searching network location…" while a share is crawled (SRCH-016).
            text = tab.directory?.progress?.text ?? loc("statusBar.activity.searching")
        } else if let tab, Self.isStreaming(tab) {
            // A folder that is still streaming in (DEV-060).
            text = loc("statusBar.activity.loading")
        } else if let reading = tab?.metadata.readingProgress {
            text = reading.text
            fraction = reading.fraction
        } else if activities.isRunning(.treeExpansion) {
            text = loc("statusBar.activity.expanding")
            fraction = activities.activities.first { $0.kind == .treeExpansion }?.fraction
        } else if activities.isRunning(.folderSize) {
            text = loc("statusBar.activity.calculating")
        }
        activityText = text
        cancelComparisonButton.isHidden = !cancelsComparison
        guard let text else {
            activityButton.isHidden = true
            return
        }
        activityButton.isHidden = false
        activityButton.title = text
        activityButton.ring.fraction = fraction
        activityButton.ring.reducesMotion = dependencies.environment.reducesMotion
        activityButton.controlLabel = AccessibleControlLabel(label: text, help: operations.isEmpty ? nil : loc("statusBar.activity.help"))
        activityButton.toolTip = operations.isEmpty ? text : app.operations.windowSubtitle ?? text
        activityButton.isEnabled = true
        activityButton.invalidateIntrinsicContentSize()
    }

    /// Whether a folder listing is still arriving after its first batch (the network and
    /// slow-volume policy shows the first items before the rest, DEV-060).
    static func isStreaming(_ tab: TabModel) -> Bool {
        guard let directory = tab.directory, tab.location.folderURL != nil, !tab.search.isActive else { return false }
        return directory.loadState.isLoading && directory.hasDeliveredBatch
    }

    @objc private func showFileOperations(_ sender: Any?) {
        commands.start(.windowFileOperations, surface: .statusBar)
    }

    // MARK: Icon size slider (PANE-104, D-49)

    private func updateSlider(tab: TabModel?, settings: AppSettings) {
        guard settings[AppSettings.Keys.viewStatusBarIconSizeSlider], let tab else {
            iconSizeSlider.isHidden = true
            return
        }
        if case .gallery = tab.location {
            iconSizeSlider.isHidden = false
            iconSizeSlider.minValue = GalleryModel.thumbnailSizes.lowerBound
            iconSizeSlider.maxValue = GalleryModel.thumbnailSizes.upperBound
            iconSizeSlider.doubleValue = app.gallery.thumbnailSize
        } else if tab.viewSettings.layout.isIconLayout {
            iconSizeSlider.isHidden = false
            iconSizeSlider.minValue = ViewSettings.iconSizeRange.lowerBound
            iconSizeSlider.maxValue = ViewSettings.iconSizeRange.upperBound
            iconSizeSlider.doubleValue = tab.browserView?.iconSize ?? tab.viewSettings.iconSize
        } else {
            iconSizeSlider.isHidden = true
        }
        let points = Int(iconSizeSlider.doubleValue.rounded())
        iconSizeSlider.setAccessibilityValueDescription(loc("statusBar.iconSize.value \(points)"))
    }

    @objc private func iconSizeChanged(_ sender: NSSlider) {
        applyIconSize(sender.doubleValue)
    }

    /// Changes the icon size (or the Gallery thumbnail size) to a slider value: through the
    /// tab's browser view (it keeps the focused item in place, VIEW-011), else in the tab's view
    /// settings.
    func applyIconSize(_ value: Double) {
        guard let tab else { return }
        if case .gallery = tab.location {
            app.gallery.setThumbnailSize(value)
            return
        }
        let size = min(max(value.rounded(), ViewSettings.iconSizeRange.lowerBound), ViewSettings.iconSizeRange.upperBound)
        if let view = tab.browserView {
            view.setIconSize(size)
            return
        }
        tab.updateView { settings in
            settings.layout = ViewSettings.iconLayout(forIconSize: size)
            settings.iconSize = size
        }
    }

    // MARK: Layout buttons (PANE-103)

    private func updateLayoutButtons(tab: TabModel?) {
        let context = commands.context(surface: .statusBar)
        let details = app.dispatcher.state(of: .viewLayoutDetails, in: context)
        let large = app.dispatcher.state(of: .viewLayoutLargeIcons, in: context)
        viewButtons.setEnabled(details.isEnabled, forSegment: Self.detailsSegment)
        viewButtons.setEnabled(large.isEnabled, forSegment: Self.largeIconsSegment)
        viewButtons.isEnabled = details.isEnabled || large.isEnabled
        viewButtons.setSelected(details.isChecked, forSegment: Self.detailsSegment)
        viewButtons.setSelected(large.isChecked, forSegment: Self.largeIconsSegment)
        if !details.isChecked, !large.isChecked { viewButtons.selectedSegment = -1 }
        let formatter = dependencies.functionKeys
        let detailsShortcut = commands.shortcutText(for: .viewLayoutDetails, formatter: formatter)
        let largeShortcut = commands.shortcutText(for: .viewLayoutLargeIcons, formatter: formatter)
        viewButtons.setToolTip(Self.layoutToolTip(locKey("statusBar.layout.details.help"), shortcut: detailsShortcut), forSegment: Self.detailsSegment)
        viewButtons.setToolTip(Self.layoutToolTip(locKey("statusBar.layout.largeIcons.help"), shortcut: largeShortcut), forSegment: Self.largeIconsSegment)
    }

    /// "Displays information about each item in the window. (⌃⇧6)" (PANE-103).
    static func layoutToolTip(_ key: String, shortcut: String?) -> String {
        let text = locDynamic(key)
        guard let shortcut, !shortcut.isEmpty else { return text }
        return loc("statusBar.layout.toolTip \(text) \(shortcut)")
    }

    @objc private func layoutButtonChanged(_ sender: NSSegmentedControl) {
        let command: CommandID = sender.selectedSegment == Self.largeIconsSegment ? .viewLayoutLargeIcons : .viewLayoutDetails
        commands.start(command, surface: .statusBar)
    }

    /// Performs a layout button (tests, keyboard).
    func pressLayoutButton(_ segment: Int) {
        viewButtons.selectedSegment = segment
        layoutButtonChanged(viewButtons)
    }

    @objc private func cancelComparison(_ sender: Any?) {
        tab?.comparison?.cancel()
    }

    @objc private func clearFilters(_ sender: Any?) {
        commands.start(.viewClearFilters, surface: .statusBar)
    }

    // MARK: Layout

    public override func layout() {
        super.layout()
        topSeparator.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)
        let height = bounds.height
        let padding: CGFloat = 12
        func centered(_ size: NSSize, x: CGFloat) -> NSRect {
            NSRect(x: x, y: ((height - size.height) / 2).rounded(), width: size.width, height: size.height)
        }
        // Trailing items right to left.
        var trailing = bounds.width - 8
        let segmentsSize = viewButtons.fittingSize
        viewButtons.frame = mirroredIfNeeded(centered(segmentsSize, x: trailing - segmentsSize.width))
        trailing -= segmentsSize.width + 10
        if !iconSizeSlider.isHidden {
            let size = NSSize(width: 110, height: 16)
            iconSizeSlider.frame = mirroredIfNeeded(centered(size, x: trailing - size.width))
            trailing -= size.width + 10
        }
        if !cancelComparisonButton.isHidden {
            cancelComparisonButton.frame = mirroredIfNeeded(centered(NSSize(width: 20, height: 20), x: trailing - 20))
            trailing -= 22
        }
        if !activityButton.isHidden {
            let size = activityButton.intrinsicContentSize
            let width = min(size.width, max(80, trailing * 0.4))
            activityButton.frame = mirroredIfNeeded(centered(NSSize(width: width, height: size.height), x: trailing - width))
            trailing -= width + 10
        }
        if !gitButton.isHidden {
            let size = gitButton.intrinsicContentSize
            let width = min(size.width + 8, max(60, trailing * 0.35))
            gitButton.frame = mirroredIfNeeded(centered(NSSize(width: width, height: 20), x: trailing - width))
            trailing -= width + 10
        }
        if !syncIssuesButton.isHidden {
            let size = syncIssuesButton.intrinsicContentSize
            let width = min(size.width + 8, max(80, trailing * 0.35))
            syncIssuesButton.frame = mirroredIfNeeded(centered(NSSize(width: width, height: max(20, size.height)), x: trailing - width))
            trailing -= width + 10
        }
        // Leading segments left to right.
        var x = padding
        func place(_ field: NSTextField) {
            guard !field.isHidden, !field.stringValue.isEmpty else {
                field.frame = .zero
                return
            }
            let size = field.intrinsicContentSize
            let width = min(field.fittingTextWidth, max(0, trailing - x))
            field.frame = mirroredIfNeeded(centered(NSSize(width: width, height: size.height), x: x))
            x += width
        }
        place(itemCountLabel)
        if !clearFiltersButton.isHidden {
            x += 2
            clearFiltersButton.frame = mirroredIfNeeded(centered(NSSize(width: 20, height: 20), x: x))
            x += 20
        }
        x += 16
        place(selectionLabel)
        if !selectionLabel.stringValue.isEmpty { x += 16 }
        place(freeSpaceLabel)
        if !freeSpaceLabel.isHidden, !freeSpaceLabel.stringValue.isEmpty { x += 16 }
        place(noteLabel)
    }

    // MARK: Context menu (§5.28)

    public override func rightMouseDown(with event: NSEvent) {
        showContextMenu(invocation: .mouse(event))
    }

    public override func menu(for event: NSEvent) -> NSMenu? { nil }

    /// Details, Large Icons, Show Free Space, Show Zoom Slider, File Operations, Hide Status Bar.
    @discardableResult
    func showContextMenu(invocation: ContextMenuPresenter.Invocation) -> NSMenu {
        let context = app.dispatcher.contextMenuContext(tab: windowModel.activeTab, window: windowModel, targetKind: .statusBar)
        return menus.present(kind: .statusBar, context: context, invocation: invocation, in: self)
    }

    public override func accessibilityPerformShowMenu() -> Bool {
        showContextMenu(invocation: .keyboard(anchorRect: bounds, modifierFlags: []))
        return true
    }

    // MARK: Keyboard

    /// The focusable controls in order (the window's key-view loop).
    var keyViews: [NSView] {
        [clearFiltersButton, syncIssuesButton, gitButton, activityButton, cancelComparisonButton, iconSizeSlider, viewButtons].filter { !$0.isHidden }
    }

    /// ⇥ and ⇧⇥ that reach the bar from its controls (A11Y-G047, A11Y-G133): the window's ⇥
    /// order moves on — to the bar's next control with Keyboard navigation, past the bar
    /// otherwise (its controls are F6 stops only then) — so ⇥ never stays in the bar.
    public override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.chromeRelevant
        guard event.keyCode == ChromeKeyCode.tab, flags.subtracting(.shift).isEmpty else {
            super.keyDown(with: event)
            return
        }
        moveTabFocus(backwards: flags.contains(.shift))
    }

    /// Moves focus for ⇥ (`backwards`: ⇧⇥) from the bar's focused control through the window's
    /// ⇥ order.
    func moveTabFocus(backwards: Bool) {
        guard let window else { return }
        let responder = window.firstResponder as? NSView
        if backwards { window.selectPreviousKeyView(responder) } else { window.selectNextKeyView(responder) }
    }

    /// Focuses the first control of the bar (F6). Returns whether one took focus.
    @discardableResult
    public func focusFirstControl() -> Bool {
        guard let window else { return false }
        for view in keyViews where window.makeFirstResponder(view) { return true }
        return window.makeFirstResponder(viewButtons)
    }
}
