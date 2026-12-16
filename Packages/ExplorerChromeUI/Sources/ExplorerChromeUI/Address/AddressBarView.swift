import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The address field of edit mode (NAV-030 … NAV-034): a single-line text field that edits with
/// the window's ``AddressFieldEditor``.
@MainActor
final class AddressField: NSTextField {
    override class var cellClass: AnyClass? {
        get { AddressFieldCell.self }
        set {}
    }

    override var mouseDownCanMoveWindow: Bool { false }

    init() {
        super.init(frame: .zero)
        let cell = AddressFieldCell(textCell: "")
        cell.isEditable = true
        cell.isSelectable = true
        cell.isScrollable = true
        cell.wraps = false
        cell.usesSingleLineMode = true
        cell.lineBreakMode = .byTruncatingHead
        self.cell = cell
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        font = NSFont.monospacedDigitSystemFont(ofSize: Typography.bodySize, weight: .regular)
        setAccessibilityLabel(loc("address.accessibility.label"))
        setAccessibilityIdentifier("addressBar.field")
    }

    required init?(coder: NSCoder) {
        return nil
    }
}

/// The location icon at the leading edge of the address bar (NAV-011, NAV-113): a click enters
/// edit mode, ⌘-click opens the path menu, dragging it drags the current folder as a copy or an
/// alias (never a move).
@MainActor
final class LocationIconView: NSView, NSDraggingSource {
    var image: NSImage? { didSet { needsDisplay = true } }
    /// The folder the icon stands for (`nil` for virtual locations: no drag).
    var fileURL: URL?
    var onClick: (() -> Void)?
    var onCommandClick: (() -> Void)?

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(loc("address.locationIcon.label"))
        setAccessibilityIdentifier("addressBar.locationIcon")
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        let size = ChromeTheme.locationIconSize
        let rect = NSRect(x: (bounds.width - size) / 2, y: (bounds.height - size) / 2, width: size, height: size)
        if image.isTemplate {
            image.tinted(with: .secondaryLabelColor).draw(in: rect)
        } else {
            image.draw(in: rect)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            onCommandClick?()
            return
        }
        let start = event.locationInWindow
        while let next = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            if next.type == .leftMouseUp {
                onClick?()
                return
            }
            let distance = hypot(next.locationInWindow.x - start.x, next.locationInWindow.y - start.y)
            if distance > CGFloat(TabStripMetrics.dragThreshold), let item = draggingItem() {
                beginDraggingSession(with: [item], event: next, source: self)
                return
            }
        }
    }

    /// The dragging item of the icon (NAV-011): the folder as a Model folder reference (alias on
    /// a plain drop, a copy with ⌥, never a move); `nil` for virtual locations.
    func draggingItem() -> NSDraggingItem? {
        guard let fileURL else { return nil }
        let item = NSDraggingItem(pasteboardWriter: BreadcrumbSegmentView.pasteboardItem(for: fileURL))
        item.setDraggingFrame(bounds, contents: image ?? snapshotImage())
        return item
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        TabProxyDragSource.operationMask
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        onCommandClick?()
        return true
    }
}

/// The thin progress line under the address capsule (NAV-022, §5.5 search progress).
@MainActor
final class AddressProgressLine: NSView {
    private let bar = CALayer()
    var reducesMotion = false
    private(set) var isAnimating = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        bar.backgroundColor = NSColor.controlAccentColor.cgColor
        layer?.addSublayer(bar)
        isHidden = true
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
        setAccessibilityLabel(loc("address.progress.label"))
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// Starts or stops the indeterminate animation.
    func setAnimating(_ animating: Bool) {
        guard animating != isAnimating else { return }
        isAnimating = animating
        isHidden = !animating
        bar.removeAllAnimations()
        guard animating else { return }
        bar.backgroundColor = NSColor.controlAccentColor.cgColor
        let width = max(bounds.width * 0.3, 40)
        if reducesMotion {
            bar.frame = bounds
            bar.opacity = 0.6
            return
        }
        bar.opacity = 1
        bar.frame = NSRect(x: -width, y: 0, width: width, height: bounds.height)
        let animation = CABasicAnimation(keyPath: "position.x")
        animation.fromValue = -width / 2
        animation.toValue = bounds.width + width / 2
        animation.duration = 1.2
        animation.repeatCount = .infinity
        bar.add(animation, forKey: "sweep")
    }

    override func layout() {
        super.layout()
        if isAnimating {
            isAnimating = false
            setAnimating(true)
        }
    }
}

/// The address bar of the navigation bar (NAV-010 … NAV-066, NAV-160): a capsule with the
/// location icon, the breadcrumb (or the edit field), the Go button while editing and the history
/// ▾ button; AutoSuggest below it; a progress line while a location loads or a search runs.
@MainActor
public final class AddressBarView: NSView, NSTextFieldDelegate, BreadcrumbBarDelegate {
    /// The window's model.
    public let windowModel: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    let commands: ChromeCommands
    let menus: ChromeContextMenus
    let locationIcon = LocationIconView()
    let breadcrumb: BreadcrumbBarView
    let field = AddressField()
    let goButton: ChromeIconButton
    let historyButton: ChromeIconButton
    /// The sync state of a cloud folder (NAV-021), hidden elsewhere.
    let syncButton: ChromeIconButton
    let progressLine = AddressProgressLine()
    let suggestions: SuggestionListPanel
    let engine: AddressSuggestionEngine

    /// Whether the bar is in edit mode.
    public private(set) var isEditing = false
    /// The inline error state after a failed resolution (NAV-052).
    private(set) var showsError = false { didSet { needsDisplay = true } }
    /// The rows of the suggestion list.
    private(set) var rows: [AddressSuggestion] = []
    /// Whether the list shows the history dropdown (F4, ⌥↓, ▾).
    private(set) var showsHistoryDropdown = false
    /// The text the user typed (restored when ↑ leaves the list).
    private var typedText = ""
    private var isCommitting = false
    private var suggestionWork: ScheduledWork?
    private var suggestionTask: Task<Void, Never>?
    private var tracker: ObservationTracker?
    private var iconTask: Task<Void, Never>?
    private var iconKey: String?
    private var progressWork: ScheduledWork?
    private var lastTypedLength = 0
    private var completionCycle: (candidates: [String], index: Int)?
    private var shownLocation: Location?

    /// The debounce of suggestions (NAV-060).
    static let suggestionDelay: TimeInterval = 0.08
    /// The delay after which the progress line appears (NAV-022).
    static let progressDelay: TimeInterval = 0.3
    /// The width of the location icon area.
    static let iconWidth: CGFloat = 26
    /// The width of the trailing buttons.
    static let trailingButtonWidth: CGFloat = 24

    public init(windowModel: WindowModel, dependencies: ChromeDependencies) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        commands = ChromeCommands(app: windowModel.app, window: windowModel)
        menus = ChromeContextMenus(app: windowModel.app, dependencies: dependencies)
        breadcrumb = BreadcrumbBarView(app: windowModel.app, window: windowModel, dependencies: dependencies)
        goButton = ChromeIconButton(symbolName: "arrow.right", label: AccessibleControlLabel(label: loc("address.go")))
        historyButton = ChromeIconButton(symbolName: "chevron.down", label: AccessibleControlLabel(command: .addressShowHistory))
        syncButton = ChromeIconButton(symbolName: "icloud", label: AccessibleControlLabel(label: ""))
        let suggestions = SuggestionListPanel(environment: dependencies.environment)
        suggestions.textScale = { [weak dependencies] in dependencies?.textScale?.factor ?? 1 }
        self.suggestions = suggestions
        engine = AddressSuggestionEngine(app: windowModel.app, tab: windowModel.activeTab)
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 28))
        configure()
        tracker = ObservationTracker.track { [weak self] in self?.update() }
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        tracker?.invalidate()
        suggestionWork?.cancel()
        suggestionTask?.cancel()
        iconTask?.cancel()
        progressWork?.cancel()
        subfolderTask?.cancel()
        engine.endSession()
    }

    nonisolated public override var isFlipped: Bool { true }
    public override var mouseDownCanMoveWindow: Bool { false }

    private func configure() {
        wantsLayer = true
        engine.onHostsChanged = { [weak self] in
            // Computers found while `\\…` is typed join the open list (NAV-060).
            guard let self, self.isEditing, AddressSuggestionEngine.typedServer(in: self.field.stringValue) != nil, !self.showsHistoryDropdown else { return }
            self.scheduleSuggestions(for: self.field.stringValue, inlineCompletes: false, immediately: true)
        }
        breadcrumb.delegate = self
        field.delegate = self
        field.isHidden = true
        goButton.isHidden = true
        goButton.image = SymbolCatalog.image("arrow.right", accessibilityDescription: goButton.controlLabel.label, pointSize: 11, weight: .semibold)
        historyButton.image = SymbolCatalog.image("chevron.down", accessibilityDescription: historyButton.controlLabel.label, pointSize: 9, weight: .semibold)
        goButton.target = self
        goButton.action = #selector(goClicked(_:))
        historyButton.target = self
        historyButton.action = #selector(historyClicked(_:))
        goButton.setAccessibilityIdentifier("addressBar.go")
        historyButton.setAccessibilityIdentifier("addressBar.history")
        syncButton.isHidden = true
        syncButton.target = self
        syncButton.action = #selector(syncClicked(_:))
        syncButton.setAccessibilityIdentifier("addressBar.syncStatus")
        locationIcon.onClick = { [weak self] in self?.beginEditing() }
        locationIcon.onCommandClick = { [weak self] in self?.showPathMenu() }
        for view in [locationIcon, breadcrumb, field, goButton, syncButton, historyButton, progressLine] as [NSView] { addSubview(view) }
        suggestions.onChoose = { [weak self] index, modifiers in self?.chooseSuggestion(at: index, modifiers: modifiers) }
        suggestions.onRemove = { [weak self] index in self?.removeSuggestion(at: index) }
        suggestions.onSelectionChange = { [weak self] index in self?.suggestionHighlighted(index) }
        setAccessibilityElement(false)
        setAccessibilityIdentifier("addressBar")
    }

    // MARK: Model

    /// The active tab.
    var tab: TabModel? { windowModel.activeTab }

    /// Follows the active tab's location, loading state and search (observed).
    func update() {
        let tab = windowModel.activeTab
        engine.tab = tab
        let location = tab?.location ?? .home
        _ = tab?.titleInfo
        _ = app.folderDisplayNames
        _ = app.volumes
        let textMode = app.settings[AppSettings.Keys.navigationAddressBarStyle] == .text
        let loading = (tab?.isNavigating ?? false) || (tab?.search.isRunning ?? false)
        breadcrumb.textModeRefusesDrops = textMode
        if shownLocation != location || textMode != isTextMode {
            shownLocation = location
            breadcrumb.show(location)
            if !isEditing || textMode { field.stringValue = app.editText(for: location) }
        } else {
            breadcrumb.show(location)
        }
        isTextMode = textMode
        applyMode()
        updateIcon(for: location)
        updateProgress(loading)
        updateSubfolderChevron(tab)
        updateSyncIndicator(tab?.folderSyncState)
        historyButton.toolTip = commands.toolTip(title: historyButton.controlLabel.label, command: .addressShowHistory, formatter: dependencies.functionKeys)
        goButton.toolTip = loc("address.go")
    }

    // MARK: Cloud status (NAV-021)

    /// The sync state the indicator shows.
    private(set) var shownSyncState: FolderSyncState?
    /// The popover of the indicator (tests read it).
    private(set) var syncPopover: NSPopover?

    /// Shows the cloud symbol of the folder's sync state at the trailing end of the bar
    /// (up to date, uploading, downloading, error); no indicator outside cloud folders.
    private func updateSyncIndicator(_ state: FolderSyncState?) {
        guard state != shownSyncState else { return }
        shownSyncState = state
        syncButton.isHidden = state == nil
        if let state {
            syncButton.image = SymbolCatalog.image(state.symbolName, accessibilityDescription: state.accessibilityLabel, pointSize: 13)
            syncButton.contentTintColor = state.kind == .error ? .systemRed : .secondaryLabelColor
            syncButton.controlLabel = AccessibleControlLabel(label: state.accessibilityLabel)
            syncButton.toolTip = state.text
        } else {
            syncPopover?.close()
        }
        needsLayout = true
    }

    @objc private func syncClicked(_ sender: Any?) {
        showSyncPopover()
    }

    /// The popover of the indicator: the state text (and the provider's error) and, for iCloud
    /// Drive, "Manage iCloud Storage…", which opens the Apple Account storage settings.
    func showSyncPopover() {
        guard let state = shownSyncState else { return }
        syncPopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = SyncStatusViewController(state: state, textScale: dependencies.textScale?.factor ?? 1) { [weak self] in
            self?.syncPopover?.close()
            self?.openICloudStorageSettings()
        }
        syncPopover = popover
        guard window?.isVisible == true else { return }
        popover.show(relativeTo: syncButton.bounds, of: syncButton, preferredEdge: .maxY)
    }

    /// Manage iCloud Storage… (NAV-021).
    func openICloudStorageSettings() {
        guard let url = FolderSyncState.iCloudStorageSettingsURL else { return }
        let applications = app.services.applications
        Task { _ = await applications.openWithDefaultHandler(url) }
    }

    /// The text address style (NAV-036).
    private(set) var isTextMode = false

    private func applyMode() {
        let showsField = isEditing || isTextMode
        field.isHidden = !showsField
        breadcrumb.isHidden = showsField
        goButton.isHidden = !isEditing
        needsLayout = true
    }

    private func updateIcon(for location: Location) {
        let appearance = effectiveAppearance
        let symbolOverride = LocationSymbols.symbolOverride(for: location, trashIsEmpty: location == .trash ? dependencies.trashIsEmpty(app) : true)
        let key = location.identityKey + "|" + (symbolOverride ?? "") + "|" + appearance.name.rawValue
        guard key != iconKey else { return }
        iconKey = key
        iconTask?.cancel()
        locationIcon.fileURL = location.fileReferenceURL
        locationIcon.image = symbolOverride.map { LocationSymbols.symbol($0, pointSize: ChromeTheme.locationIconSize) }
            ?? dependencies.icons.immediateIcon(for: location, pointSize: ChromeTheme.locationIconSize)
        guard LocationSymbols.usesFolderIcon(location), let url = LocationSymbols.iconURL(for: location) else { return }
        let icons = dependencies.icons
        iconTask = Task { [weak self] in
            let image = await icons.folderIcon(for: url, pointSize: ChromeTheme.locationIconSize, appearance: appearance, badges: [])
            guard !Task.isCancelled, let self, self.iconKey == key, let image else { return }
            self.locationIcon.image = image
        }
    }

    /// Whether the current folder has subfolders, from the tab's loaded items (off the main actor).
    private func updateSubfolderChevron(_ tab: TabModel?) {
        // This Mac always has children (its folders and volumes), like This PC in Windows 11.
        if tab?.location == .thisMac {
            subfolderKey = nil
            breadcrumb.setCurrentHasSubfolders(true)
            return
        }
        guard let tab, !tab.isNavigating, tab.directory != nil, tab.location.folderURL != nil else { return }
        let counts = tab.contents.counts
        let key = tab.location.identityKey + "|\(counts.unfiltered)|\(counts.visible)"
        guard key != subfolderKey else { return }
        subfolderKey = key
        // The folder's contents changed: chevron menus list it again.
        breadcrumb.invalidateListings()
        let snapshot = tab.contents.snapshot
        subfolderTask?.cancel()
        subfolderTask = Task { [weak self] in
            let has = await Task.detached(priority: .utility) {
                snapshot.items.contains { $0.isFolderLike || $0.flags.contains(.linkTargetIsDirectory) }
            }.value
            guard !Task.isCancelled, let self, self.subfolderKey == key else { return }
            self.breadcrumb.setCurrentHasSubfolders(has)
        }
    }

    private var subfolderKey: String?
    private var subfolderTask: Task<Void, Never>?

    private func updateProgress(_ loading: Bool) {
        progressLine.reducesMotion = dependencies.environment.reducesMotion
        guard loading else {
            progressWork?.cancel()
            progressWork = nil
            progressLine.setAnimating(false)
            return
        }
        guard progressWork == nil, !progressLine.isAnimating else { return }
        progressWork = app.scheduler.schedule(after: Self.progressDelay) { [weak self] in
            guard let self else { return }
            self.progressWork = nil
            let tab = self.windowModel.activeTab
            if (tab?.isNavigating ?? false) || (tab?.search.isRunning ?? false) { self.progressLine.setAnimating(true) }
        }
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        iconKey = nil
        update()
    }

    // MARK: Text size (A11Y-G081)

    /// Applies the app's text size: the breadcrumb segments and the edit field take the scaled
    /// body font (the navigation bar gives the capsule its scaled height).
    func applyTextScale(_ scale: Double) {
        breadcrumb.textScale = scale
        field.font = NSFont.monospacedDigitSystemFont(ofSize: Typography(scale: scale).pointSize(.body), weight: .regular)
        needsLayout = true
    }

    // MARK: Layout and drawing

    public override func layout() {
        super.layout()
        let height = bounds.height
        let capsule = capsuleRect
        locationIcon.frame = mirroredIfNeeded(NSRect(x: capsule.minX + 2, y: capsule.minY, width: Self.iconWidth, height: capsule.height))
        var trailing = capsule.maxX - 2
        historyButton.frame = mirroredIfNeeded(NSRect(x: trailing - Self.trailingButtonWidth, y: capsule.minY + (capsule.height - 22) / 2,
                                                      width: Self.trailingButtonWidth, height: 22))
        trailing -= Self.trailingButtonWidth
        if !syncButton.isHidden {
            syncButton.frame = mirroredIfNeeded(NSRect(x: trailing - Self.trailingButtonWidth, y: capsule.minY + (capsule.height - 22) / 2,
                                                       width: Self.trailingButtonWidth, height: 22))
            trailing -= Self.trailingButtonWidth
        }
        if !goButton.isHidden {
            goButton.frame = mirroredIfNeeded(NSRect(x: trailing - Self.trailingButtonWidth, y: capsule.minY + (capsule.height - 22) / 2,
                                                     width: Self.trailingButtonWidth, height: 22))
            trailing -= Self.trailingButtonWidth
        }
        let contentX = capsule.minX + 2 + Self.iconWidth
        let contentWidth = max(trailing - contentX, 0)
        breadcrumb.frame = mirroredIfNeeded(NSRect(x: contentX, y: capsule.minY + 2, width: contentWidth, height: capsule.height - 4))
        let fieldHeight = ceil(field.intrinsicContentSize.height)
        field.frame = mirroredIfNeeded(NSRect(x: contentX + 2, y: capsule.minY + (capsule.height - fieldHeight) / 2, width: max(contentWidth - 4, 0),
                                              height: fieldHeight))
        progressLine.frame = mirroredIfNeeded(NSRect(x: capsule.minX + 8, y: height - 2, width: max(capsule.width - 16, 0), height: 2))
    }

    /// The capsule.
    var capsuleRect: NSRect { bounds.insetBy(dx: 0, dy: 2) }

    public override func draw(_ dirtyRect: NSRect) {
        let capsule = capsuleRect.insetBy(dx: 0.5, dy: 0.5)
        let radius = min(capsule.height / 2, 9)
        let path = NSBezierPath(roundedRect: capsule, xRadius: radius, yRadius: radius)
        ChromeTheme.addressCapsuleFill.setFill()
        path.fill()
        (showsError ? ChromeTheme.addressErrorBorder : ChromeTheme.addressCapsuleBorder).setStroke()
        path.lineWidth = showsError ? 1.5 : (dependencies.environment.increasesContrast ? 1 : 0.5)
        path.stroke()
        if isEditing, window?.firstResponder === field.currentEditor() {
            NSGraphicsContext.saveGraphicsState()
            NSFocusRingPlacement.only.set()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    // MARK: Edit mode (NAV-030, NAV-015)

    /// Enters edit mode with `text` (default: the location's edit text) selected; `showsHistory`
    /// opens the history dropdown (F4, NAV-063).
    public func beginEditing(text: String? = nil, showsHistory: Bool = false) {
        let location = tab?.location ?? .home
        if !isEditing {
            isEditing = true
            engine.beginSession()
            showsError = false
        }
        field.stringValue = text ?? app.editText(for: location)
        typedText = field.stringValue
        lastTypedLength = (field.stringValue as NSString).length
        applyMode()
        layoutSubtreeIfNeeded()
        // Making the field first responder again would end its editing session (and revert).
        if let editor = field.currentEditor(), window?.firstResponder === editor {
            editor.string = field.stringValue
        } else {
            window?.makeFirstResponder(field)
        }
        field.currentEditor()?.selectAll(nil)
        needsDisplay = true
        if showsHistory { showHistoryDropdown() }
    }

    /// Leaves edit mode and restores the breadcrumb and the location's text (⎋, focus loss).
    public func endEditing() {
        guard isEditing else { return }
        isEditing = false
        showsError = false
        hideSuggestions()
        engine.endSession()
        completionCycle = nil
        field.stringValue = app.editText(for: tab?.location ?? .home)
        if window?.firstResponder === field.currentEditor() || window?.firstResponder === field {
            window?.makeFirstResponder(nil)
        }
        applyMode()
        needsDisplay = true
    }

    /// Focuses the bar: edit mode, or with Full Keyboard Access the current segment (NAV-095).
    @discardableResult
    public func focus(preferEditing: Bool) -> Bool {
        if isTextMode || preferEditing || !breadcrumb.usesSegmentFocus {
            beginEditing()
            return true
        }
        return breadcrumb.focusCurrentSegment()
    }

    /// Whether the address field (or its editor) has keyboard focus.
    var hasKeyboardFocus: Bool {
        guard let responder = window?.firstResponder else { return false }
        if responder === field || responder === field.currentEditor() { return true }
        if let view = responder as? NSView, view.isDescendant(of: self) { return true }
        return false
    }

    @objc private func goClicked(_ sender: Any?) {
        commit(modifiers: CommandModifiers.ofCurrentEvent, reveal: false)
    }

    @objc private func historyClicked(_ sender: Any?) {
        if isEditing, showsHistoryDropdown, suggestions.isVisible {
            hideSuggestions()
            return
        }
        beginEditing(showsHistory: true)
    }

    /// F4 (`address.showHistory`): opens the history list, or closes it when it is open.
    public func toggleHistory() {
        if isEditing, showsHistoryDropdown, suggestions.isVisible {
            hideSuggestions()
        } else {
            beginEditing(text: isEditing ? field.stringValue : nil, showsHistory: true)
        }
    }

    // MARK: Committing (NAV-032)

    /// Commits the field text: ↩ goes, ⌘↩ opens a new tab, ⌥⌘↩ a new window, ⌥↩ reveals a file.
    func commit(modifiers: CommandModifiers, reveal: Bool) {
        var text = field.stringValue
        if let index = suggestions.selectedIndex, rows.indices.contains(index), suggestions.isVisible {
            text = rows[index].insertionText
        }
        hideSuggestions()
        isCommitting = true
        Task { await self.commit(text: text, modifiers: modifiers, reveal: reveal) }
    }

    /// Resolves and performs a committed text (NAV-051).
    func commit(text: String, modifiers: CommandModifiers, reveal: Bool) async {
        defer { isCommitting = false }
        guard let tab else { return }
        let resolution = await tab.resolveAddress(text)
        let history = app.stores.addressHistory
        switch resolution {
        case .notFound(let notFound):
            await showNotFound(notFound)
            return
        case .navigate(let location, let selecting, _) where modifiers.contains(.command):
            if modifiers.contains(.option) {
                await app.openWindow(at: location, selecting: selecting)
            } else {
                windowModel.openTab(at: location, activate: true, selecting: selecting)
            }
            _ = history.record(text, resolvedTarget: app.editText(for: location))
        case .openFile(let url) where reveal:
            let parent = Location.chromeFolder(url.deletingLastPathComponent())
            await tab.navigate(to: parent, selecting: [ItemID(url: url)], origin: .user)
            _ = history.record(text, resolvedTarget: url.path(percentEncoded: false))
        default:
            switch await tab.perform(resolution, recordsHistoryText: text) {
            case .navigated:
                break
            case .opened:
                _ = history.record(text, resolvedTarget: Self.target(of: resolution))
            case .notFound(let notFound):
                await showNotFound(notFound)
                return
            case .needsHandler(let pending):
                guard let handler = dependencies.addressResolutionHandler, await handler(pending, tab, modifiers) else {
                    app.feedback.report(loc("address.unsupported \(text)"), category: .feedback, kind: .error, windowID: windowModel.id, beep: true)
                    beginEditing(text: text)
                    return
                }
                _ = history.record(text, resolvedTarget: Self.target(of: pending))
            }
        }
        endEditing()
        windowModel.activeTab?.browserView?.focusItemList()
    }

    /// The history target of a resolution (deduplication key of the typed-path history).
    static func target(of resolution: AddressResolution) -> String {
        switch resolution {
        case .openFile(let url), .launchApp(let url, _), .openURL(let url), .openSystemSettings(let url), .mount(let url, _):
            return url.isFileURL ? url.path(percentEncoded: false) : url.absoluteString
        case .openTerminal(let folder): return folder.path(percentEncoded: false)
        case .runInTerminal(let command, _): return command
        case .navigate(let location, _, _), .newWindow(let location): return location.identityKey
        case .reload, .openAirDrop, .notFound: return ""
        }
    }

    /// The can't-find error (NAV-052): the inline error state and the dialogs' can't-find sheet
    /// (with [Go to “…”] for a close match); the field stays in edit mode with the input selected
    /// afterwards.
    func showNotFound(_ notFound: AddressResolution.NotFound) async {
        Log.nav.info("Address not found: \(notFound.input, privacy: .private)")
        let goesToSuggestion = await app.dialogs?.showCantFind(notFound, anchor: .window(windowModel.id)) ?? false
        if goesToSuggestion, let target = notFound.suggestion?.target, let tab {
            endEditing()
            await tab.navigate(to: target, origin: .user)
            return
        }
        beginEditing(text: notFound.input)
        showsError = true
    }

    // MARK: Field delegate

    public func controlTextDidChange(_ obj: Notification) {
        showsError = false
        completionCycle = nil
        let text = field.stringValue
        let length = (text as NSString).length
        let inserted = length > lastTypedLength
        lastTypedLength = length
        typedText = text
        showsHistoryDropdown = false
        scheduleSuggestions(for: text, inlineCompletes: inserted)
    }

    public func controlTextDidEndEditing(_ obj: Notification) {
        guard !isCommitting, !isTextMode else {
            if isTextMode, !isCommitting { field.stringValue = app.editText(for: tab?.location ?? .home) }
            return
        }
        let movement = (obj.userInfo?["NSTextMovement"] as? Int).flatMap(NSTextMovement.init(rawValue:))
        if movement == .return { return }
        endEditing()
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            commit(modifiers: CommandModifiers(flags), reveal: false)
            return true
        case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            commit(modifiers: [], reveal: true)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            if suggestions.isVisible {
                hideSuggestions()
            } else {
                // The text style keeps the field: ⎋ restores the current location's text (NAV-036).
                if isTextMode { field.stringValue = app.editText(for: tab?.location ?? .home) }
                endEditing()
                windowModel.activeTab?.browserView?.focusItemList()
            }
            return true
        case #selector(NSResponder.moveDown(_:)):
            if suggestions.isVisible {
                suggestions.moveSelection(down: true)
            } else if flags.contains(.option) {
                showHistoryDropdown()
            } else {
                scheduleSuggestions(for: field.stringValue, inlineCompletes: false, immediately: true)
            }
            return true
        case #selector(NSResponder.moveUp(_:)):
            guard suggestions.isVisible else { return false }
            suggestions.moveSelection(down: false)
            return true
        case #selector(NSResponder.deleteForward(_:)):
            guard suggestions.isVisible, suggestions.selectedIndex != nil else { return false }
            return suggestions.removeSelected()
        case #selector(NSResponder.insertTab(_:)):
            return tabComplete(backwards: false)
        case #selector(NSResponder.insertBacktab(_:)):
            return completionCycle != nil ? tabComplete(backwards: true) : false
        default:
            return false
        }
    }

    public func control(_ control: NSControl, textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange,
                        indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String] {
        []
    }

    /// Keys the menu bar would take while the field edits (F4, ⌘↩, ⌥⌘↩; Appendix A §3.4).
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isEditing, hasKeyboardFocus else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.chromeRelevant
        if event.keyCode == ChromeKeyCode.f4, flags.isEmpty {
            toggleHistory()
            return true
        }
        if event.keyCode == ChromeKeyCode.returnKey || event.keyCode == ChromeKeyCode.enter, flags.contains(.command) {
            commit(modifiers: CommandModifiers(flags), reveal: false)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // MARK: Suggestions (NAV-060, NAV-061, NAV-063, NAV-065)

    private func scheduleSuggestions(for text: String, inlineCompletes: Bool, immediately: Bool = false) {
        suggestionWork?.cancel()
        suggestionTask?.cancel()
        let showsList = app.settings[AppSettings.Keys.navigationAddressBarSuggestions]
        let inline = app.settings[AppSettings.Keys.navigationAddressBarInlineCompletion] && inlineCompletes
        guard showsList || inline else {
            hideSuggestions()
            return
        }
        guard !text.isEmpty else {
            hideSuggestions()
            return
        }
        let run: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            self.suggestionWork = nil
            self.suggestionTask = Task { [weak self] in
                guard let self else { return }
                let rows = await self.engine.suggestions(for: text)
                guard !Task.isCancelled, self.isEditing, self.field.stringValue == text else { return }
                if showsList { self.present(rows, history: false) }
                if inline { self.applyInlineCompletion(rows: rows, typed: text) }
            }
        }
        if immediately {
            run()
        } else {
            suggestionWork = app.scheduler.schedule(after: Self.suggestionDelay, run)
        }
    }

    /// Opens the history dropdown (F4, ⌥↓, ▾; shown even with AutoSuggest off, NAV-065).
    func showHistoryDropdown() {
        suggestionTask?.cancel()
        suggestionTask = Task { [weak self] in
            guard let self else { return }
            let rows = await self.engine.historyDropdownRows()
            guard !Task.isCancelled, self.isEditing else { return }
            self.present(rows, history: true)
        }
    }

    private func present(_ newRows: [AddressSuggestion], history: Bool) {
        rows = newRows
        showsHistoryDropdown = history
        guard !newRows.isEmpty else {
            hideSuggestions()
            return
        }
        suggestions.setRows(newRows.map(suggestionRow(for:)))
        suggestions.show(below: self, minimumWidth: 320)
        loadRowIcons()
        let count = newRows.filter(\.isSelectable).count
        app.announcements.announce(loc("address.suggestions.count \(count)"), category: .navigation, key: "addressSuggestions",
                                   priority: .low, scope: .window(windowModel.id))
    }

    private func suggestionRow(for suggestion: AddressSuggestion) -> SuggestionRow {
        let image: NSImage? = suggestion.kind == .header ? nil
            : suggestion.location.map { dependencies.icons.immediateIcon(for: $0, pointSize: 16) }
                ?? SymbolCatalog.image(suggestion.kind == .history ? "clock.arrow.circlepath" : "doc", pointSize: 12)
        return SuggestionRow(id: suggestion.id, style: suggestion.kind == .header ? .header : .entry, title: suggestion.title, highlight: nil,
                             detail: suggestion.detail, badge: suggestion.badge, image: image, isRemovable: suggestion.isRemovable)
    }

    private func loadRowIcons() {
        let icons = dependencies.icons
        let appearance = effectiveAppearance
        let snapshot = rows
        Task { [weak self] in
            var updated: [SuggestionRow] = []
            var changed = false
            for suggestion in snapshot {
                guard let self else { return }
                var row = self.suggestionRow(for: suggestion)
                if let url = suggestion.url, suggestion.kind == .folder || suggestion.kind == .file || suggestion.kind == .recentFolder {
                    if let image = await icons.itemIcon(for: url, isFolder: suggestion.kind != .file, pointSize: 16, appearance: appearance) {
                        row.image = image
                        changed = true
                    }
                }
                updated.append(row)
            }
            guard let self, changed, self.rows == snapshot, self.suggestions.isVisible else { return }
            let selected = self.suggestions.selectedIndex
            self.suggestions.setRows(updated)
            if let selected { self.suggestions.select(selected) }
        }
    }

    func hideSuggestions() {
        suggestionWork?.cancel()
        suggestionTask?.cancel()
        suggestions.hide()
        showsHistoryDropdown = false
    }

    private func suggestionHighlighted(_ index: Int?) {
        guard let index, rows.indices.contains(index) else {
            field.stringValue = typedText
            return
        }
        // ↓/↑ put the row's text into the field (NAV-060).
        field.stringValue = rows[index].insertionText
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
    }

    private func chooseSuggestion(at index: Int, modifiers: CommandModifiers) {
        guard rows.indices.contains(index), rows[index].isSelectable else { return }
        let text = rows[index].insertionText
        field.stringValue = text
        hideSuggestions()
        isCommitting = true
        Task { await self.commit(text: text, modifiers: modifiers, reveal: false) }
    }

    private func removeSuggestion(at index: Int) {
        guard rows.indices.contains(index), let text = rows[index].historyText else { return }
        let store = app.stores.addressHistory
        if let entry = store.entries.first(where: { $0.text == text }) { store.remove(entry) }
        rows.remove(at: index)
        suggestions.removeRow(at: index)
    }

    // MARK: Inline completion (NAV-061) and ⇥ completion (NAV-066)

    private func applyInlineCompletion(rows: [AddressSuggestion], typed: String) {
        guard let first = rows.first(where: { $0.kind == .folder || $0.kind == .file || $0.kind == .history }),
              first.insertionText.lowercased().hasPrefix(typed.lowercased()), first.insertionText.count > typed.count,
              let editor = field.currentEditor() else { return }
        let completion = typed + String(first.insertionText.dropFirst(typed.count))
        field.stringValue = completion
        let typedLength = (typed as NSString).length
        editor.selectedRange = NSRange(location: typedLength, length: (completion as NSString).length - typedLength)
        lastTypedLength = typedLength
    }

    private func tabComplete(backwards: Bool) -> Bool {
        guard app.settings[AppSettings.Keys.navigationAddressBarTabCompletion] else { return false }
        if var cycle = completionCycle, !cycle.candidates.isEmpty {
            cycle.index = (cycle.index + (backwards ? -1 : 1) + cycle.candidates.count) % cycle.candidates.count
            completionCycle = cycle
            setFieldText(cycle.candidates[cycle.index])
            return true
        }
        let typed = field.stringValue
        Task { [weak self] in
            guard let self else { return }
            let candidates = await self.engine.completionCandidates(for: typed).map(\.insertionText)
            guard self.field.stringValue == typed else { return }
            guard !candidates.isEmpty else {
                // A refused completion beeps only with a visible message and an announcement
                // (A11Y-G121).
                self.app.feedback.report(loc("address.completion.none"), category: .feedback, kind: .error, windowID: self.windowModel.id, beep: true)
                return
            }
            let common = AddressSuggestionEngine.commonPrefix(of: candidates)
            if common.count > typed.count {
                self.setFieldText(common)
                self.completionCycle = candidates.count > 1 ? (candidates, -1) : nil
            } else if candidates.count == 1 {
                self.setFieldText(candidates[0])
            } else {
                self.completionCycle = (candidates, 0)
                self.setFieldText(candidates[0])
            }
        }
        return true
    }

    private func setFieldText(_ text: String) {
        field.stringValue = text
        typedText = text
        lastTypedLength = (text as NSString).length
        field.currentEditor()?.selectedRange = NSRange(location: lastTypedLength, length: 0)
    }

    // MARK: Breadcrumb delegate

    func breadcrumbBar(_ bar: BreadcrumbBarView, open location: Location, modifiers: CommandModifiers, gesture: OpenGesture) {
        guard let tab else { return }
        let intent = app.openIntents.intent(for: location, gesture: gesture, surface: .breadcrumb, modifiers: modifiers)
        let openIntents = app.openIntents
        Task { await openIntents.perform(intent, in: tab) }
    }

    func breadcrumbBarRequestsEditMode(_ bar: BreadcrumbBarView) {
        beginEditing()
    }

    func breadcrumbBar(_ bar: BreadcrumbBarView, showMenuFor segment: BreadcrumbSegment?, invocation: ContextMenuPresenter.Invocation, in view: NSView) {
        showContextMenu(for: segment, invocation: invocation, in: view)
    }

    /// The address bar and segment context menu (NAV-017, Appendix A §5.20).
    @discardableResult
    func showContextMenu(for segment: BreadcrumbSegment?, invocation: ContextMenuPresenter.Invocation, in view: NSView) -> NSMenu {
        let current = tab?.location ?? .home
        let location = segment?.location ?? current
        let isCurrent = segment?.isCurrent ?? true
        let context = app.dispatcher.contextMenuContext(tab: tab, window: windowModel, targetKind: .breadcrumbSegment, clickedLocation: location)
        return menus.present(kind: .breadcrumbSegment, context: context, extraFacts: isCurrent ? [.currentSegment] : [], invocation: invocation, in: view)
    }

    public override func rightMouseDown(with event: NSEvent) {
        showContextMenu(for: nil, invocation: .mouse(event), in: self)
    }

    public override func mouseDown(with event: NSEvent) {
        if isTextMode {
            window?.makeFirstResponder(field)
            return
        }
        beginEditing()
    }

    // MARK: Path menu (NAV-011, NAV-113)

    /// The ⌘-click path menu of the location icon: the current location and every ancestor.
    @discardableResult
    func showPathMenu() -> NSMenu? {
        guard let model = breadcrumb.model else { return nil }
        let entries = model.pathMenuLocations.map { ($0.location, $0.title, false, false) }
        let menu = breadcrumb.locationMenu(entries)
        dependencies.menuPopper.popUp(menu, at: NSPoint(x: 0, y: locationIcon.bounds.maxY + 4), in: locationIcon, highlightsFirstItem: false)
        pathMenu = menu
        return menu
    }

    /// The last path menu (tests).
    private(set) var pathMenu: NSMenu?
}

/// The content of the sync-status popover (NAV-021): the provider, the state text and, for
/// iCloud Drive, [Manage iCloud Storage…].
@MainActor
final class SyncStatusViewController: NSViewController {
    let state: FolderSyncState
    let manageStorage: () -> Void
    /// The app's text scale (A11Y-G081): the texts and the button grow with it.
    let textScale: Double
    /// The state text (tests).
    let textField = NSTextField(wrappingLabelWithString: "")
    /// Manage iCloud Storage…, `nil` outside iCloud Drive.
    private(set) var storageButton: NSButton?

    init(state: FolderSyncState, textScale: Double = 1, manageStorage: @escaping () -> Void) {
        self.state = state
        self.textScale = TextScale.clamped(textScale)
        self.manageStorage = manageStorage
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func loadView() {
        var views: [NSView] = []
        let typography = Typography(scale: textScale)
        if let provider = state.providerName {
            let title = NSTextField(labelWithString: provider)
            title.font = typography.font(.headline)
            views.append(title)
        }
        textField.stringValue = state.detailText
        textField.font = typography.font(.body)
        textField.textColor = state.kind == .error ? .systemRed : .labelColor
        textField.preferredMaxLayoutWidth = (260 * CGFloat(textScale)).rounded()
        views.append(textField)
        if state.offersICloudStorage {
            let button = NSButton(title: FolderSyncState.manageICloudStorageTitle, target: self, action: #selector(manageClicked(_:)))
            button.bezelStyle = .push
            // A push button keeps its control size's height: the size grows with the title.
            let fontSize = ScaledButtonMetrics.fontSize(base: NSFont.systemFontSize, textScale: textScale)
            button.font = NSFont.systemFont(ofSize: fontSize)
            button.controlSize = ScaledButtonMetrics.appKitControlSize(fontSize: fontSize, atLeast: .regular)
            storageButton = button
            views.append(button)
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        stack.setAccessibilityElement(true)
        stack.setAccessibilityRole(.group)
        stack.setAccessibilityLabel(state.accessibilityLabel)
        view = stack
    }

    @objc private func manageClicked(_ sender: Any?) {
        manageStorage()
    }
}
