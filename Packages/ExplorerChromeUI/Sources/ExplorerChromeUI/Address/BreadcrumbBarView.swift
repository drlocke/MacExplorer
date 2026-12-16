import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import UniformTypeIdentifiers

/// What the breadcrumb bar asks its owner (the address bar) to do.
@MainActor
protocol BreadcrumbBarDelegate: AnyObject {
    /// A segment was chosen (click, Space/↩, a chevron or overflow menu item) with modifiers.
    func breadcrumbBar(_ bar: BreadcrumbBarView, open location: Location, modifiers: CommandModifiers, gesture: OpenGesture)
    /// Edit mode was requested (empty area, double-click on a segment, ↩ on the empty stop).
    func breadcrumbBarRequestsEditMode(_ bar: BreadcrumbBarView)
    /// A context menu was requested for a segment (`nil` = the empty area, the current folder).
    func breadcrumbBar(_ bar: BreadcrumbBarView, showMenuFor segment: BreadcrumbSegment?, invocation: ContextMenuPresenter.Invocation, in view: NSView)
}

/// The breadcrumb of the address bar (NAV-010, NAV-012 … NAV-016, NAV-019, NAV-020, NAV-095,
/// NAV-160): segments from Core's `BreadcrumbModel` for every location kind, separator chevrons
/// that open subfolder menus, the root chevron, the `…` overflow button for long paths, drop
/// targets and drag sources on segments, and keyboard access with Full Keyboard Access.
@MainActor
final class BreadcrumbBarView: FocusRingView {
    weak var delegate: (any BreadcrumbBarDelegate)?
    let app: AppModel
    let dependencies: ChromeDependencies
    let drops: ChromeDropSupport
    let loader: SubfolderMenuLoader
    weak var window_: WindowModel?

    /// The model shown.
    private(set) var model: BreadcrumbModel?
    private(set) var segmentViews: [BreadcrumbSegmentView] = []
    private(set) var chevronViews: [BreadcrumbChevronView] = []
    let rootChevron: BreadcrumbChevronView
    let overflowButton: BreadcrumbChevronView
    /// The overflow layout of the last pass.
    private(set) var overflow: BreadcrumbModel.OverflowLayout?
    /// Whether the current folder has subfolders (the trailing chevron).
    private(set) var currentHasSubfolders = false
    private let springLoading = SpringLoadingController()

    /// The width reserved at the trailing end so a click there enters edit mode (NAV-015).
    static let minimumEmptyWidth: CGFloat = 24
    static let segmentPadding: CGFloat = 6
    /// The width of a chevron: the minimum target size of an icon-only button (A11Y-G066).
    static let chevronWidth: CGFloat = Metrics.minimumHitTarget
    static let overflowWidth: CGFloat = 22

    init(app: AppModel, window: WindowModel?, dependencies: ChromeDependencies) {
        self.app = app
        window_ = window
        self.dependencies = dependencies
        drops = ChromeDropSupport(app: app, dependencies: dependencies, window: window)
        loader = SubfolderMenuLoader(app: app)
        rootChevron = BreadcrumbChevronView(role: .root)
        overflowButton = BreadcrumbChevronView(role: .overflow)
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 24))
        rootChevron.bar = self
        overflowButton.bar = self
        for chevron in [rootChevron, overflowButton] { chevron.increasesContrast = dependencies.environment.increasesContrast }
        addSubview(rootChevron)
        addSubview(overflowButton)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(loc("address.accessibility.label"))
        setAccessibilityIdentifier("addressBar.breadcrumb")
        environmentTracker = ObservationTracker.track { [weak self] in self?.applyEnvironment() }
    }

    private var environmentTracker: ObservationTracker?

    /// Show Borders (A11Y-G091) draws a border around the icon-only chevrons; Increase Contrast
    /// adds the 2-pt outline to a keyboard-focused segment or chevron (A11Y-G048). Both follow
    /// the setting live.
    private func applyEnvironment() {
        let borders = dependencies.environment.showsButtonBorders
        let contrast = dependencies.environment.increasesContrast
        for chevron in [rootChevron, overflowButton] + chevronViews {
            chevron.showsBorder = borders
            chevron.increasesContrast = contrast
        }
        for segment in segmentViews { segment.increasesContrast = contrast }
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        environmentTracker?.invalidate()
        for task in iconTasks { task.cancel() }
        dropPanelTask?.cancel()
        dropPanelWork?.cancel()
        dropPanelCloseWork?.cancel()
        dropPanel?.orderOut(nil)
    }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// The font of segment titles (the app's text size, A11Y-G081).
    var font: NSFont { Typography(scale: textScale).font(.body) }

    /// The app's text scale: a change rebuilds the segments with the new font and lays them out
    /// again (segments move into the overflow earlier at larger sizes, A11Y-G083).
    var textScale: Double = 1 {
        didSet {
            guard textScale != oldValue else { return }
            rebuildSegments()
            needsLayout = true
        }
    }

    // MARK: Model

    /// Shows a location.
    func show(_ location: Location) {
        let newModel = BreadcrumbModel(location: location, context: app.breadcrumbContext)
        guard newModel != model else { return }
        model = newModel
        rebuildSegments()
        refreshCurrentSubfolders()
        needsLayout = true
        updateAccessibilityValue()
    }

    /// Shows the model's segments. The views of the previous location are reused in place (a
    /// tab switch or a navigation only reconfigures them, TABS-G16): only the difference in
    /// depth adds or removes a segment and its chevron.
    private func rebuildSegments() {
        iconTasks.forEach { $0.cancel() }
        iconTasks.removeAll()
        let segments = model?.segments ?? []
        while segmentViews.count > segments.count {
            segmentViews.removeLast().removeFromSuperview()
            chevronViews.removeLast().removeFromSuperview()
        }
        let font = self.font
        for (index, segment) in segments.enumerated() {
            let showsIcon = Self.isPackage(segment)
            if index < segmentViews.count {
                let view = segmentViews[index]
                view.configure(segment: segment, index: index, count: segments.count, font: font, showsIcon: showsIcon)
                if view.showsIcon { loadIcon(of: view) }
                chevronViews[index].isOpen = false
                chevronViews[index].updateAccessibility()
                continue
            }
            let view = BreadcrumbSegmentView(segment: segment, index: index, count: segments.count, font: font, showsIcon: showsIcon)
            view.bar = self
            view.increasesContrast = dependencies.environment.increasesContrast
            if view.showsIcon { loadIcon(of: view) }
            segmentViews.append(view)
            addSubview(view)
            let chevron = BreadcrumbChevronView(role: .separator(index))
            chevron.bar = self
            chevron.showsBorder = dependencies.environment.showsButtonBorders
            chevron.increasesContrast = dependencies.environment.increasesContrast
            chevronViews.append(chevron)
            addSubview(chevron)
        }
    }

    // MARK: Package segments (NAV-006)

    private var iconTasks: [Task<Void, Never>] = []

    /// Whether a segment is a package (an app, a bundle, an RTFD) that the user looks inside:
    /// its segment shows the package's icon before its name (NAV-006). Decided from the name's
    /// type, without touching the file system.
    static func isPackage(_ segment: BreadcrumbSegment) -> Bool {
        guard segment.kind == .folder, let url = segment.location.folderURL else { return false }
        let pathExtension = url.pathExtension
        // Packages are directories: look the extension up among directory types (`.app`, `.rtfd`).
        guard !pathExtension.isEmpty, let type = UTType(filenameExtension: pathExtension, conformingTo: .directory), !type.isDynamic else { return false }
        return type.conforms(to: .package)
    }

    /// The package's own icon, loaded off the main actor (the folder placeholder until then).
    private func loadIcon(of view: BreadcrumbSegmentView) {
        let size = ChromeTheme.locationIconSize
        view.icon = dependencies.icons.immediateIcon(for: view.segment.location, pointSize: size)
        guard let url = view.segment.location.folderURL else { return }
        let icons = dependencies.icons
        let appearance = effectiveAppearance
        iconTasks.append(Task { [weak view] in
            let image = await icons.itemIcon(for: url, isFolder: false, pointSize: size, appearance: appearance)
            guard !Task.isCancelled, let image else { return }
            view?.icon = image
        })
    }

    /// Waits until the package icons of the segments are loaded (tests).
    func waitForSegmentIcons() async {
        for task in iconTasks { await task.value }
    }

    /// A new location: the trailing chevron waits for the address bar's answer, and the cached
    /// chevron listings are dropped, so menus list folders created since (NAV-012).
    private func refreshCurrentSubfolders() {
        loader.invalidate()
        currentHasSubfolders = false
        needsLayout = true
    }

    /// Sets whether the current folder has subfolders (the address bar derives it from the
    /// tab's loaded items, so the folder is not listed twice).
    func setCurrentHasSubfolders(_ has: Bool) {
        guard has != currentHasSubfolders else { return }
        currentHasSubfolders = has
        needsLayout = true
    }

    /// Forgets the cached chevron listings (the current folder's contents changed).
    func invalidateListings() {
        loader.invalidate()
    }

    /// The folder a segment's chevron lists (file-system segments).
    static func listableURL(of segment: BreadcrumbSegment) -> URL? {
        switch segment.kind {
        case .folder, .volume, .cloudRoot, .networkShare:
            return segment.location.folderURL
        case .specialFolder:
            return segment.location == .special(.applications) ? URL(filePath: "/Applications", directoryHint: .isDirectory) : nil
        default:
            return nil
        }
    }

    /// Whether the chevron after a segment opens a menu (file-system segments and This Mac).
    func chevronIsInteractive(after index: Int) -> Bool {
        guard let model, model.segments.indices.contains(index) else { return false }
        let segment = model.segments[index]
        if segment.location == .thisMac { return true }
        return Self.listableURL(of: segment) != nil
    }

    // MARK: Layout (NAV-014)

    /// The width of a segment's title plus padding (and the icon of a package segment).
    func segmentWidth(_ segment: BreadcrumbSegment) -> CGFloat {
        let size = (segment.title as NSString).size(withAttributes: [.font: font])
        let icon = Self.isPackage(segment) ? BreadcrumbSegmentView.iconSize + BreadcrumbSegmentView.iconSpacing : 0
        return ceil(size.width) + 2 * Self.segmentPadding + icon
    }

    override func layout() {
        super.layout()
        guard let model else {
            rootChevron.isHidden = true
            overflowButton.isHidden = true
            return
        }
        let height = bounds.height
        let widths = model.segments.enumerated().map { index, segment in
            segmentWidth(segment) + (showsChevron(after: index) ? Self.chevronWidth : 0)
        }
        let available = max(bounds.width - Self.chevronWidth - Self.minimumEmptyWidth, 0)
        let layout = model.overflowLayout(segmentWidths: widths.map(Double.init), availableWidth: Double(available),
                                          overflowButtonWidth: Double(Self.overflowWidth - Self.chevronWidth))
        overflow = layout
        var x: CGFloat = 0
        if layout.showsOverflowButton {
            overflowButton.isHidden = false
            rootChevron.isHidden = true
            overflowButton.setFrameIfChanged(mirroredIfNeeded(NSRect(x: x, y: 0, width: Self.overflowWidth, height: height)))
            x += Self.overflowWidth
        } else {
            overflowButton.isHidden = true
            rootChevron.isHidden = false
            rootChevron.setFrameIfChanged(mirroredIfNeeded(NSRect(x: x, y: 0, width: Self.chevronWidth, height: height)))
            x += Self.chevronWidth
        }
        let visibleIDs = Set(layout.visible.map(\.id))
        let remaining = max(bounds.width - Self.minimumEmptyWidth - x, 0)
        var used: CGFloat = 0
        for (index, view) in segmentViews.enumerated() {
            let chevron = chevronViews[index]
            guard visibleIDs.contains(view.segment.id) else {
                view.isHidden = true
                chevron.isHidden = true
                continue
            }
            view.isHidden = false
            var width = segmentWidth(view.segment)
            let chevronShown = showsChevron(after: index)
            if view.segment.isCurrent, layout.truncatesCurrent {
                width = max(remaining - used - (chevronShown ? Self.chevronWidth : 0), Self.minimumCurrentWidth(font: font))
            }
            view.truncates = view.segment.isCurrent && layout.truncatesCurrent
            view.setFrameIfChanged(mirroredIfNeeded(NSRect(x: x, y: 0, width: width, height: height)))
            x += width
            used += width
            chevron.isHidden = !chevronShown
            chevron.isInteractive = chevronIsInteractive(after: index)
            if chevronShown {
                chevron.setFrameIfChanged(mirroredIfNeeded(NSRect(x: x, y: 0, width: Self.chevronWidth, height: height)))
                x += Self.chevronWidth
                used += Self.chevronWidth
            }
        }
        contentEndX = x
        focusShapeDidChange()
        window?.invalidateCursorRects(for: self)
    }

    /// The end of the segments (the empty area starts there).
    private(set) var contentEndX: CGFloat = 0

    /// Whether a chevron follows segment `index` (after the last one only with subfolders).
    func showsChevron(after index: Int) -> Bool {
        guard let model else { return false }
        if index == model.segments.count - 1 { return currentHasSubfolders && chevronIsInteractive(after: index) }
        return true
    }

    /// The narrowest current segment: at least 8 characters before "…" (A11Y-G083).
    static func minimumCurrentWidth(font: NSFont) -> CGFloat {
        let sample = String(repeating: "M", count: Metrics.minimumCurrentSegmentCharacters) + "…"
        return ceil((sample as NSString).size(withAttributes: [.font: font]).width) + 2 * segmentPadding
    }

    /// The empty area right of the last element (click enters edit mode, I-beam cursor).
    var emptyArea: NSRect {
        mirroredIfNeeded(NSRect(x: contentEndX, y: 0, width: max(bounds.width - contentEndX, 0), height: bounds.height))
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(emptyArea, cursor: .iBeam)
    }

    override var focusRingShape: NSBezierPath { FocusRingSupport.pillMask(emptyArea.insetBy(dx: 1, dy: 2)) }

    // MARK: Mouse (NAV-015)

    override func mouseDown(with event: NSEvent) {
        delegate?.breadcrumbBarRequestsEditMode(self)
    }

    override func rightMouseDown(with event: NSEvent) {
        delegate?.breadcrumbBar(self, showMenuFor: nil, invocation: .mouse(event), in: self)
    }

    // MARK: Keyboard (NAV-095)

    /// Whether segments take keyboard focus (Full Keyboard Access).
    var usesSegmentFocus: Bool { dependencies.environment.snapshot.fullKeyboardAccessEnabled }

    override var acceptsKeyboardFocus: Bool {
        get { usesSegmentFocus }
        set {}
    }

    /// The keyboard stops: every visible segment, then the empty area (the bar itself).
    var keyboardStops: [NSView] {
        segmentViews.filter { !$0.isHidden } + [self]
    }

    /// Focuses the current segment (F6 with Full Keyboard Access).
    @discardableResult
    func focusCurrentSegment() -> Bool {
        guard let view = segmentViews.last(where: { !$0.isHidden }) else { return window?.makeFirstResponder(self) ?? false }
        return window?.makeFirstResponder(view) ?? false
    }

    func moveFocus(from view: NSView, forward: Bool) {
        let stops = keyboardStops
        guard let index = stops.firstIndex(where: { $0 === view }) else { return }
        let next = index + (forward ? 1 : -1)
        guard stops.indices.contains(next) else { return }
        window?.makeFirstResponder(stops[next])
    }

    override func keyDown(with event: NSEvent) {
        noteKeyboardInteraction()
        switch event.keyCode {
        case ChromeKeyCode.leftArrow, ChromeKeyCode.rightArrow:
            let visualRight = event.keyCode == ChromeKeyCode.rightArrow
            moveFocus(from: self, forward: isRightToLeft ? !visualRight : visualRight)
        case ChromeKeyCode.returnKey, ChromeKeyCode.enter, ChromeKeyCode.space:
            delegate?.breadcrumbBarRequestsEditMode(self)
        default:
            super.keyDown(with: event)
        }
    }

    func segmentKeyDown(_ view: BreadcrumbSegmentView, event: NSEvent) -> Bool {
        let flags = event.modifierFlags.chromeRelevant
        // ⇧F10, the Menu key and ⌃↩ open the segment's menu at the segment (CMD-336).
        if ChromeKeyCode.opensContextMenu(event) {
            delegate?.breadcrumbBar(self, showMenuFor: view.segment, invocation: .keyboard(anchorRect: view.bounds, modifierFlags: flags), in: view)
            return true
        }
        switch event.keyCode {
        case ChromeKeyCode.leftArrow, ChromeKeyCode.rightArrow:
            let visualRight = event.keyCode == ChromeKeyCode.rightArrow
            moveFocus(from: view, forward: isRightToLeft ? !visualRight : visualRight)
            return true
        case ChromeKeyCode.returnKey, ChromeKeyCode.enter, ChromeKeyCode.space:
            delegate?.breadcrumbBar(self, open: view.segment.location, modifiers: CommandModifiers(flags), gesture: flags.contains(.command) ? .commandClick : .primary)
            return true
        case ChromeKeyCode.downArrow:
            openChevronMenu(after: view.index)
            return true
        default:
            return false
        }
    }

    // MARK: Segment actions

    func segmentClicked(_ view: BreadcrumbSegmentView, event: NSEvent) {
        let flags = event.modifierFlags.chromeRelevant
        if event.clickCount >= 2 {
            delegate?.breadcrumbBarRequestsEditMode(self)
            return
        }
        let gesture: OpenGesture
        if flags.contains(.command), flags.contains(.option) {
            gesture = .openInNewWindow
        } else if flags.contains(.command) {
            gesture = .commandClick
        } else {
            gesture = .primary
        }
        delegate?.breadcrumbBar(self, open: view.segment.location, modifiers: CommandModifiers(flags), gesture: gesture)
    }

    func segmentMiddleClicked(_ view: BreadcrumbSegmentView, event: NSEvent) {
        delegate?.breadcrumbBar(self, open: view.segment.location, modifiers: CommandModifiers(event.modifierFlags), gesture: .middleClick)
    }

    func segmentShowMenu(_ view: BreadcrumbSegmentView, invocation: ContextMenuPresenter.Invocation) {
        delegate?.breadcrumbBar(self, showMenuFor: view.segment, invocation: invocation, in: view)
    }

    // MARK: Chevron and overflow menus (NAV-012 … NAV-014)

    /// The last menu shown (tests).
    private(set) var lastMenu: NSMenu?
    private var openChevron: BreadcrumbChevronView?

    func chevronClicked(_ chevron: BreadcrumbChevronView) {
        switch chevron.role {
        case .root: openRootMenu(from: chevron)
        case .overflow: openOverflowMenu(from: chevron)
        case .separator(let index): openChevronMenu(after: index)
        }
    }

    /// The root menu (NAV-013): the top-level locations in navigation-pane order.
    func rootMenu() -> NSMenu {
        let items = BreadcrumbModel.rootMenuItems(context: app.breadcrumbContext, settings: app.settings)
        return locationMenu(items.map { ($0.location, $0.title, $0.isFollowedBySeparator, false) })
    }

    /// The overflow menu (NAV-014): collapsed ancestors root first, a separator, the root items.
    func overflowMenu() -> NSMenu {
        let items = BreadcrumbModel.overflowMenuItems(collapsed: overflow?.collapsed ?? [], context: app.breadcrumbContext, settings: app.settings)
        return locationMenu(items.map { ($0.location, $0.title, $0.isFollowedBySeparator, false) })
    }

    private func openRootMenu(from chevron: BreadcrumbChevronView) {
        show(rootMenu(), from: chevron)
    }

    private func openOverflowMenu(from chevron: BreadcrumbChevronView) {
        show(overflowMenu(), from: chevron)
    }

    /// Opens the subfolder menu of segment `index` (a click on its chevron, ↓ on the segment).
    func openChevronMenu(after index: Int) {
        guard let model, model.segments.indices.contains(index) else { return }
        let segment = model.segments[index]
        let chevron = chevronViews[index]
        if segment.location == .thisMac {
            let inPath = index + 1 < model.segments.count ? model.segments[index + 1].location : nil
            show(locationMenu(thisMacMenuEntries(inPath: inPath)), from: chevron)
            return
        }
        guard let url = Self.listableURL(of: segment) else { return }
        let inPath = index + 1 < model.segments.count ? model.segments[index + 1].location : nil
        let showsHidden = app.settings[AppSettings.Keys.viewShowHiddenItems]
        if let cached = loader.cachedResult(for: url, showsHidden: showsHidden) {
            show(subfolderMenu(cached, folder: url, segment: segment, inPath: inPath), from: chevron)
            return
        }
        // Show the list when it arrives, or a "Loading…" row after 150 ms that is replaced in place (NAV-012).
        let menu = NSMenu()
        var shown = false
        let loader = loader
        let loadingWork = app.scheduler.schedule(after: 0.15) { [weak self] in
            guard let self, !shown else { return }
            shown = true
            let loading = NSMenuItem(title: loc("address.chevron.loading"), action: nil, keyEquivalent: "")
            loading.isEnabled = false
            menu.addItem(loading)
            self.show(menu, from: chevron)
        }
        Task { [weak self] in
            let result = await loader.load(url, showsHidden: showsHidden)
            guard let self else { return }
            loadingWork.cancel()
            let filled = self.subfolderMenu(result, folder: url, segment: segment, inPath: inPath)
            if shown {
                menu.removeAllItems()
                for item in filled.items {
                    filled.removeItem(item)
                    menu.addItem(item)
                }
            } else {
                shown = true
                self.show(filled, from: chevron)
            }
        }
    }

    /// The subfolder menu of a listing.
    func subfolderMenu(_ result: SubfolderMenuLoader.Result, folder: URL, segment: BreadcrumbSegment, inPath: Location?) -> NSMenu {
        switch result {
        case .contentsNotVisible:
            let menu = NSMenu()
            let item = NSMenuItem(title: loc("address.chevron.contentsNotVisible"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            return menu
        case .children(let children, let truncated):
            let entries = children.map { child in (child.location, child.title, false, inPath.map { child.location.isSameLocation(as: $0) } ?? false) }
            let menu = locationMenu(entries)
            if children.isEmpty {
                let item = NSMenuItem(title: loc("address.chevron.empty"), action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
            }
            if truncated {
                menu.addItem(.separator())
                let all = NSMenuItem(title: loc("address.chevron.showAll \(segment.title)"), action: #selector(BreadcrumbMenuTarget.choose(_:)), keyEquivalent: "")
                all.target = menuTarget
                all.representedObject = BreadcrumbMenuTarget.Choice(location: segment.location)
                menu.addItem(all)
            }
            return menu
        }
    }

    private lazy var menuTarget: BreadcrumbMenuTarget = {
        let target = BreadcrumbMenuTarget()
        target.onChoose = { [weak self] location, modifiers in
            guard let self else { return }
            let gesture: OpenGesture = modifiers.contains(.command) && modifiers.contains(.option) ? .openInNewWindow
                : modifiers.contains(.command) ? .commandClick : .primary
            self.delegate?.breadcrumbBar(self, open: location, modifiers: modifiers, gesture: gesture)
        }
        return target
    }()

    /// The chevron menu of This Mac (NAV-012, like This PC's in Windows 11): the Folders group
    /// (Desktop, Documents, Downloads, Music, Pictures, Movies), a separator, then the mounted
    /// volumes, local ones first; the child that is part of the path is bold.
    func thisMacMenuEntries(inPath: Location?) -> [(location: Location, title: String, separatorAfter: Bool, bold: Bool)] {
        let context = app.breadcrumbContext
        var entries: [(location: Location, title: String, separatorAfter: Bool, bold: Bool)] = SpecialFolders.thisMacFolders.compactMap { folder in
            guard let url = app.specialFolders.url(for: folder) else { return nil }
            let location = Location.chromeFolder(url)
            return (location, context.displayName(ofFolder: url.path(percentEncoded: false)), false, location == inPath)
        }
        let volumes = app.volumes.volumes.filter { !$0.isNetworkVolume } + app.volumes.volumes.filter(\.isNetworkVolume)
        if !entries.isEmpty, !volumes.isEmpty { entries[entries.count - 1].separatorAfter = true }
        for volume in volumes {
            let location = Location.chromeFolder(volume.mountPoint)
            entries.append((location, volume.name, false, location == inPath))
        }
        return entries
    }

    /// A menu of locations with icons; `bold` marks the in-path child (NAV-012).
    func locationMenu(_ entries: [(location: Location, title: String, separatorAfter: Bool, bold: Bool)]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in entries {
            let item = NSMenuItem(title: entry.title, action: #selector(BreadcrumbMenuTarget.choose(_:)), keyEquivalent: "")
            item.target = menuTarget
            item.representedObject = BreadcrumbMenuTarget.Choice(location: entry.location)
            if entry.bold {
                item.attributedTitle = NSAttributedString(string: entry.title, attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)])
            }
            item.setVisibleImage(dependencies.icons.immediateIcon(for: entry.location, pointSize: ChromeTheme.locationIconSize))
            if let url = LocationSymbols.iconURL(for: entry.location), LocationSymbols.usesFolderIcon(entry.location) {
                let icons = dependencies.icons
                let appearance = effectiveAppearance
                Task { [weak item] in
                    let image = await icons.folderIcon(for: url, pointSize: ChromeTheme.locationIconSize, appearance: appearance, badges: [])
                    if let image { item?.setVisibleImage(image) }
                }
            }
            menu.addItem(item)
            if entry.separatorAfter { menu.addItem(.separator()) }
        }
        return menu
    }

    private func show(_ menu: NSMenu, from chevron: BreadcrumbChevronView) {
        lastMenu = menu
        openChevron = chevron
        chevron.isOpen = true
        menu.delegate = chevron
        let location = NSPoint(x: 0, y: chevron.bounds.maxY + 4)
        dependencies.menuPopper.popUp(menu, at: location, in: chevron, highlightsFirstItem: false)
        if !dependencies.showsMenus { chevron.isOpen = false }
    }

    // MARK: Drops (NAV-019)

    private var isSecondaryButtonDrag = false

    func dragEntered(_ view: BreadcrumbSegmentView, info: any NSDraggingInfo) -> NSDragOperation {
        window_?.spring.dragEnteredWindow()
        isSecondaryButtonDrag = dependencies.events.pressedMouseButtons & 0b10 != 0
        let location = view.segment.location
        springLoading.configuration = SpringLoadingController.Configuration(settings: app.settings, environment: dependencies.environment)
        if window_?.spring.action(for: .breadcrumbSegment(location)).isEnabled == true {
            springLoading.dragEntered(.breadcrumbSegment) { [weak self, weak view] in
                guard let self, let view else { return }
                self.springActivated(view)
            }
        }
        return dragUpdated(view, info: info)
    }

    func dragUpdated(_ view: BreadcrumbSegmentView, info: any NSDraggingInfo) -> NSDragOperation {
        guard view.segment.acceptsDrops, !textModeRefusesDrops else {
            view.isDropTarget = false
            drops.hideHUD()
            return []
        }
        let decision = drops.decision(for: info, location: view.segment.location, isSecondaryButton: isSecondaryButtonDrag)
        view.isDropTarget = !decision.isRefused
        if decision.isRefused {
            drops.hideHUD()
            return []
        }
        drops.updateHUD(for: decision, destinationName: view.segment.title)
        return decision.cursorOperation
    }

    /// With the text address style there are no segment targets (NAV-036).
    var textModeRefusesDrops = false

    func dragExited(_ view: BreadcrumbSegmentView) {
        view.isDropTarget = false
        springLoading.dragExited()
        drops.hideHUD()
    }

    func performDrop(_ view: BreadcrumbSegmentView, info: any NSDraggingInfo) -> Bool {
        view.isDropTarget = false
        drops.hideHUD()
        guard view.segment.acceptsDrops, !textModeRefusesDrops else { return false }
        let decision = drops.decision(for: info, location: view.segment.location, isSecondaryButton: isSecondaryButtonDrag)
        isSecondaryButtonDrag = false
        guard !decision.isRefused else { return false }
        window_?.spring.dragEnded(acceptedIn: window_?.activeTab)
        return drops.acceptDrop(info, onto: view.segment.location, decision: decision, in: view)
    }

    func springOptions(_ view: BreadcrumbSegmentView) -> NSSpringLoadingOptions {
        guard let window_, window_.spring.action(for: .breadcrumbSegment(view.segment.location)).isEnabled else { return [] }
        springLoading.configuration = SpringLoadingController.Configuration(settings: app.settings, environment: dependencies.environment)
        return springLoading.options(for: .breadcrumbSegment)
    }

    func springActivated(_ view: BreadcrumbSegmentView) {
        guard let window_ else { return }
        let action = window_.spring.action(for: .breadcrumbSegment(view.segment.location), isSpaceBar: true)
        let spring = window_.spring
        Task { await spring.activate(action, in: nil) }
    }

    // MARK: Hover menus during drags (NAV-019, P2)

    /// The drop panel of the hovered chevron, while a drag shows it.
    private(set) var dropPanel: BreadcrumbDropPanel?
    private var dropPanelWork: ScheduledWork?
    private var dropPanelCloseWork: ScheduledWork?
    private var dropPanelTask: Task<Void, Never>?

    /// A drag entered a chevron or the overflow button: its menu opens as a drop panel after
    /// ``BreadcrumbDropPanel/hoverDelay`` (tab drags and the text address style excepted).
    func chevronDragEntered(_ chevron: BreadcrumbChevronView, info: any NSDraggingInfo) {
        guard chevron.isInteractive, !textModeRefusesDrops, !ChromeDropSupport.isTabDrag(info.draggingPasteboard) else { return }
        dropPanelCloseWork?.cancel()
        guard dropPanel?.chevron !== chevron else { return }
        isSecondaryButtonDrag = dependencies.events.pressedMouseButtons & 0b10 != 0
        dropPanelWork?.cancel()
        dropPanelWork = app.scheduler.schedule(after: BreadcrumbDropPanel.hoverDelay) { [weak self, weak chevron] in
            guard let self, let chevron else { return }
            self.dropPanelWork = nil
            self.openDropPanel(for: chevron)
        }
    }

    /// The drag left a chevron: the pending panel is cancelled, an open one closes unless the
    /// pointer moves into it.
    func chevronDragExited(_ chevron: BreadcrumbChevronView) {
        dropPanelWork?.cancel()
        dropPanelWork = nil
        scheduleDropPanelClose()
    }

    /// Opens the drop panel of a chevron with the entries of its menu.
    func openDropPanel(for chevron: BreadcrumbChevronView) {
        dropPanelTask?.cancel()
        dropPanelTask = Task { [weak self, weak chevron] in
            guard let self else { return }
            let entries = await self.dropEntries(for: chevron?.role)
            guard !Task.isCancelled, let chevron, !entries.isEmpty else { return }
            self.showDropPanel(entries, below: chevron)
        }
    }

    /// Waits until a requested drop panel is open (tests).
    func waitForDropPanel() async {
        await dropPanelTask?.value
    }

    /// The entries of a chevron's menu: the top-level locations (root chevron), the collapsed
    /// ancestors and the top-level locations (overflow), This Mac's folders and volumes, or a
    /// segment's subfolders.
    func dropEntries(for role: BreadcrumbChevronView.Role?) async -> [BreadcrumbDropPanel.Entry] {
        switch role {
        case .root?:
            return BreadcrumbModel.rootMenuItems(context: app.breadcrumbContext, settings: app.settings).map { .init(location: $0.location, title: $0.title) }
        case .overflow?:
            return BreadcrumbModel.overflowMenuItems(collapsed: overflow?.collapsed ?? [], context: app.breadcrumbContext, settings: app.settings)
                .map { .init(location: $0.location, title: $0.title) }
        case .separator(let index)?:
            guard let model, model.segments.indices.contains(index) else { return [] }
            let segment = model.segments[index]
            if segment.location == .thisMac {
                return thisMacMenuEntries(inPath: nil).map { .init(location: $0.location, title: $0.title) }
            }
            // Hovering during a drag never lists a privacy-protected folder (NAV-151).
            guard let url = Self.listableURL(of: segment), AddressSuggestionEngine.mayList(url.chromePath, app: app) else { return [] }
            let result = await loader.load(url, showsHidden: app.settings[AppSettings.Keys.viewShowHiddenItems])
            guard case .children(let children, _) = result else { return [] }
            return children.map { .init(location: $0.location, title: $0.title) }
        case nil:
            return []
        }
    }

    private func showDropPanel(_ entries: [BreadcrumbDropPanel.Entry], below chevron: BreadcrumbChevronView) {
        closeDropPanel()
        let icons = dependencies.icons
        let panel = BreadcrumbDropPanel(entries: entries, environment: dependencies.environment, textScale: textScale) { location in
            icons.immediateIcon(for: location, pointSize: ChromeTheme.locationIconSize)
        }
        panel.appearance = effectiveAppearance
        for row in panel.rows { row.bar = self }
        panel.chevron = chevron
        chevron.isOpen = true
        panel.place(below: chevron)
        if dependencies.showsMenus { panel.orderFront(nil) }
        dropPanel = panel
    }

    private func scheduleDropPanelClose() {
        guard dropPanel != nil else { return }
        dropPanelCloseWork?.cancel()
        dropPanelCloseWork = app.scheduler.schedule(after: BreadcrumbDropPanel.closeDelay) { [weak self] in
            self?.dropPanelCloseWork = nil
            self?.closeDropPanel()
        }
    }

    /// Closes the drop panel (drop, end of the drag, pointer gone).
    func closeDropPanel() {
        dropPanelWork?.cancel()
        dropPanelWork = nil
        dropPanelCloseWork?.cancel()
        dropPanelCloseWork = nil
        guard let panel = dropPanel else { return }
        dropPanel = nil
        panel.chevron?.isOpen = false
        panel.orderOut(nil)
        drops.hideHUD()
    }

    func dropRowDragEntered(_ row: BreadcrumbDropRow, info: any NSDraggingInfo) -> NSDragOperation {
        dropPanelCloseWork?.cancel()
        dropPanelCloseWork = nil
        return dropRowDragUpdated(row, info: info)
    }

    func dropRowDragUpdated(_ row: BreadcrumbDropRow, info: any NSDraggingInfo) -> NSDragOperation {
        let decision = drops.decision(for: info, location: row.entry.location, isSecondaryButton: isSecondaryButtonDrag)
        row.isDropTarget = !decision.isRefused
        guard !decision.isRefused else {
            drops.hideHUD()
            return []
        }
        drops.updateHUD(for: decision, destinationName: row.entry.title)
        return decision.cursorOperation
    }

    func dropRowDragExited(_ row: BreadcrumbDropRow) {
        row.isDropTarget = false
        drops.hideHUD()
        scheduleDropPanelClose()
    }

    func dropRowPerformDrop(_ row: BreadcrumbDropRow, info: any NSDraggingInfo) -> Bool {
        row.isDropTarget = false
        let decision = drops.decision(for: info, location: row.entry.location, isSecondaryButton: isSecondaryButtonDrag)
        isSecondaryButtonDrag = false
        closeDropPanel()
        guard !decision.isRefused else { return false }
        window_?.spring.dragEnded(acceptedIn: window_?.activeTab)
        return drops.acceptDrop(info, onto: row.entry.location, decision: decision, in: self)
    }

    /// The drag session ended somewhere (dropped or cancelled).
    func dropDragEnded() {
        closeDropPanel()
    }

    // MARK: Accessibility (NAV-160, A11Y-G011)

    /// The spoken path without "›": "Downloads, in alex, in Users, in Macintosh HD".
    func spokenPath() -> String {
        guard let model else { return "" }
        let titles = model.segments.map(\.title).reversed()
        guard let first = titles.first else { return "" }
        return titles.dropFirst().reduce(first) { text, ancestor in loc("address.accessibility.pathPart \(text) \(ancestor)") }
    }

    private func updateAccessibilityValue() {
        setAccessibilityValue(spokenPath())
    }

    override func accessibilityChildren() -> [Any]? {
        var children: [Any] = []
        if !overflowButton.isHidden { children.append(overflowButton) }
        if !rootChevron.isHidden { children.append(rootChevron) }
        for (index, view) in segmentViews.enumerated() where !view.isHidden {
            children.append(view)
            let chevron = chevronViews[index]
            if !chevron.isHidden, chevron.isInteractive { children.append(chevron) }
        }
        return children
    }
}

/// The target of breadcrumb menu items.
@MainActor
final class BreadcrumbMenuTarget: NSObject {
    final class Choice: NSObject {
        let location: Location
        init(location: Location) { self.location = location }
    }

    var onChoose: ((Location, CommandModifiers) -> Void)?

    @objc func choose(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? Choice else { return }
        onChoose?(choice.location, CommandModifiers.ofCurrentEvent)
    }
}

// MARK: - Segment

/// One segment of the breadcrumb (NAV-010, NAV-016, NAV-019, NAV-020, NAV-160).
@MainActor
final class BreadcrumbSegmentView: FocusRingView, NSDraggingSource, NSSpringLoadingDestination {
    private(set) var segment: BreadcrumbSegment
    private(set) var index: Int
    private(set) var count: Int
    private(set) var font: NSFont
    weak var bar: BreadcrumbBarView?
    private var hoverTracker: HoverTracker?
    private(set) var isHovered = false
    var isDropTarget = false { didSet { if isDropTarget != oldValue { needsDisplay = true } } }
    var truncates = false { didSet { if truncates != oldValue { needsDisplay = true } } }
    /// Whether the segment shows an icon before its name (a package, NAV-006).
    private(set) var showsIcon: Bool
    /// The icon of a package segment.
    var icon: NSImage? { didSet { needsDisplay = true } }

    /// The icon edge and the space after it.
    static let iconSize: CGFloat = 16
    static let iconSpacing: CGFloat = 4

    init(segment: BreadcrumbSegment, index: Int, count: Int, font: NSFont, showsIcon: Bool = false) {
        self.segment = segment
        self.index = index
        self.count = count
        self.font = font
        self.showsIcon = showsIcon
        super.init(frame: .zero)
        hoverTracker = HoverTracker(view: self)
        hoverTracker?.onChange = { [weak self] hovered in
            self?.isHovered = hovered
            self?.needsDisplay = true
        }
        registerForDraggedTypes(ChromeDropSupport.registeredTypes)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        applySegment()
    }

    /// Shows another segment in place: the bar reuses its views when the location changes (a
    /// tab switch, a navigation; TABS-G16) instead of building new ones.
    func configure(segment: BreadcrumbSegment, index: Int, count: Int, font: NSFont, showsIcon: Bool) {
        guard segment != self.segment || index != self.index || count != self.count || font != self.font || showsIcon != self.showsIcon else { return }
        self.segment = segment
        self.index = index
        self.count = count
        self.font = font
        self.showsIcon = showsIcon
        isDropTarget = false
        icon = nil
        applySegment()
        needsDisplay = true
    }

    /// The tooltip and the accessibility label, help and identifier of the segment.
    private func applySegment() {
        var tip = segment.title
        if let path = segment.posixPath { tip = path + "\n" + loc("address.segment.commandClickHint") } // lint:allow tooltip lines: the path, then the complete hint
        if toolTip != tip { toolTip = tip }
        setAccessibilityLabel(segment.title)
        setAccessibilityHelp(loc("address.segment.help \(index + 1) \(count)"))
        setAccessibilityIdentifier(AccessibilityIdentifier.breadcrumbSegment(index))
    }

    required init?(coder: NSCoder) {
        return nil
    }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override var acceptsKeyboardFocus: Bool {
        get { bar?.usesSegmentFocus ?? false }
        set {}
    }

    override var focusRingShape: NSBezierPath { FocusRingSupport.pillMask(bounds.insetBy(dx: 1, dy: 2), cornerRadius: 5) }

    override func draw(_ dirtyRect: NSRect) {
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 2), xRadius: 5, yRadius: 5)
        if isDropTarget {
            Theme.dropTargetFill.setFill()
            pill.fill()
            Theme.dropTargetBorder.setStroke()
            pill.lineWidth = 1.5
            pill.stroke()
        } else if isHovered {
            ChromeTheme.segmentHoverFill.setFill()
            pill.fill()
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = truncates ? .byTruncatingMiddle : .byClipping
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
        let height = ceil(font.ascender - font.descender + font.leading)
        var textX = BreadcrumbBarView.segmentPadding
        if showsIcon {
            let iconRect = mirroredIfNeeded(NSRect(x: textX, y: ((bounds.height - Self.iconSize) / 2).rounded(), width: Self.iconSize, height: Self.iconSize))
            if let icon {
                (icon.isTemplate ? icon.tinted(with: .secondaryLabelColor) : icon).draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1,
                                                                                        respectFlipped: true, hints: nil)
            }
            textX += Self.iconSize + Self.iconSpacing
        }
        let textWidth = max(bounds.width - textX - BreadcrumbBarView.segmentPadding, 0)
        let rect = mirroredIfNeeded(NSRect(x: textX, y: (bounds.height - height) / 2, width: textWidth, height: height))
        var drawn = attributes
        if let titleLanguage { drawn[.accessibilityLanguage] = titleLanguage }
        NSAttributedString(string: segment.title, attributes: drawn).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        drawContrastOutlineIfNeeded()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverTracker?.install()
    }

    // MARK: Accessibility language (A11Y-G019)

    /// The language VoiceOver speaks the segment's name in: the UI language for a localized
    /// system name ("Programme" for /Applications), `nil` for file names.
    var titleLanguage: String? {
        // A volume's name (the root "/" included) is no localized folder name.
        guard segment.kind == .folder || segment.kind == .specialFolder, let url = segment.location.fileReferenceURL else { return nil }
        let item = FileItem(url: url, name: url.lastPathComponent, displayName: segment.title, kind: .folder)
        return ItemSpeechFormatter.nameLanguage(of: item)
    }

    /// The segment's name with its accessibility language (the attributed form of the label).
    var attributedTitle: NSAttributedString {
        NSAttributedString(string: segment.title, attributes: titleLanguage.map { [.accessibilityLanguage: $0] } ?? [:])
    }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        let title = attributedTitle
        guard range.location >= 0, NSMaxRange(range) <= title.length else { return nil }
        return title.attributedSubstring(from: range)
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        // ⌃-click opens the segment's context menu (A11Y-G113): AppKit sends it as a mouse-down
        // after asking `menu(for:)`, never as `rightMouseDown`.
        if event.modifierFlags.contains(.control) {
            bar?.segmentShowMenu(self, invocation: .mouse(event))
            return
        }
        let start = event.locationInWindow
        // A drag starts only after 3 pt of movement, so clicks still navigate (NAV-020).
        while let next = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            if next.type == .leftMouseUp {
                if bounds.contains(convert(next.locationInWindow, from: nil)) { bar?.segmentClicked(self, event: event) }
                return
            }
            let distance = hypot(next.locationInWindow.x - start.x, next.locationInWindow.y - start.y)
            if distance > CGFloat(TabStripMetrics.dragThreshold), let item = draggingItem() {
                beginDraggingSession(with: [item], event: next, source: self)
                return
            }
        }
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2, bounds.contains(convert(event.locationInWindow, from: nil)) else {
            super.otherMouseUp(with: event)
            return
        }
        bar?.segmentMiddleClicked(self, event: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        bar?.segmentShowMenu(self, invocation: .mouse(event))
    }

    /// No AppKit menu: the bar shows the segment's own menu, so ⌃-click arrives as a mouse-down.
    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func keyDown(with event: NSEvent) {
        noteKeyboardInteraction()
        if bar?.segmentKeyDown(self, event: event) == true { return }
        super.keyDown(with: event)
    }

    /// ⇧⌘M on the focused segment opens its menu (D-20).
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.modifierFlags.chromeRelevant == [.shift, .command],
           event.charactersIgnoringModifiers?.lowercased() == "m" {
            bar?.segmentShowMenu(self, invocation: .keyboard(anchorRect: bounds, modifierFlags: []))
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func accessibilityPerformPress() -> Bool {
        guard let bar else { return false }
        bar.delegate?.breadcrumbBar(bar, open: segment.location, modifiers: [], gesture: .primary)
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        bar?.segmentShowMenu(self, invocation: .keyboard(anchorRect: bounds, modifierFlags: []))
        return bar != nil
    }

    // MARK: Drag source (NAV-020)

    /// The pasteboard item of a segment or the location icon (NAV-011, NAV-020): the Model's
    /// folder reference — the file URL, the POSIX path as text and the folder-reference marker,
    /// so a drop on a folder in MacExplorer creates an alias (⌥: a copy) and never moves.
    static func pasteboardItem(for url: URL) -> NSPasteboardItem {
        DragPasteboard.folderReferenceItem(for: url)
    }

    /// The dragging item of the segment's folder (a folder reference, NAV-020); `nil` for
    /// segments that are no drag source (virtual locations).
    func draggingItem() -> NSDraggingItem? {
        guard segment.isDragSource, let url = segment.location.fileReferenceURL else { return nil }
        let item = NSDraggingItem(pasteboardWriter: Self.pasteboardItem(for: url))
        item.setDraggingFrame(bounds, contents: snapshotImage())
        return item
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        TabProxyDragSource.operationMask
    }

    // MARK: Drop target (NAV-019)

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        bar?.dragEntered(self, info: sender) ?? []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        bar?.dragUpdated(self, info: sender) ?? []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        bar?.dragExited(self)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        bar?.dragExited(self)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        bar?.performDrop(self, info: sender) ?? false
    }

    func springLoadingActivated(_ activated: Bool, draggingInfo: any NSDraggingInfo) {
        if activated { bar?.springActivated(self) }
    }

    func springLoadingHighlightChanged(_ draggingInfo: any NSDraggingInfo) {
        needsDisplay = true
    }

    func springLoadingEntered(_ draggingInfo: any NSDraggingInfo) -> NSSpringLoadingOptions {
        bar?.springOptions(self) ?? []
    }

    func springLoadingUpdated(_ draggingInfo: any NSDraggingInfo) -> NSSpringLoadingOptions {
        bar?.springOptions(self) ?? []
    }
}

// MARK: - Chevrons

/// A separator chevron (a menu button after file-system segments), the root chevron or the `…`
/// overflow button (NAV-012 … NAV-014).
@MainActor
final class BreadcrumbChevronView: FocusRingView, NSMenuDelegate {
    enum Role: Equatable {
        case root
        case overflow
        case separator(Int)
    }

    let role: Role
    weak var bar: BreadcrumbBarView?
    private var hoverTracker: HoverTracker?
    private(set) var isHovered = false
    /// The chevron points down while its menu is open.
    var isOpen = false { didSet { if isOpen != oldValue { needsDisplay = true } } }
    /// Whether the chevron opens a menu (decorative after virtual segments).
    var isInteractive = true {
        didSet {
            guard isInteractive != oldValue else { return }
            updateAccessibility()
            needsDisplay = true
        }
    }
    /// Show Borders (A11Y-G091): interactive chevrons draw a 1-pt border like icon-only buttons.
    var showsBorder = false { didSet { if showsBorder != oldValue { needsDisplay = true } } }

    /// The hit and accessibility area: the bounds grown to the 20-pt minimum target (A11Y-G066).
    var hitRect: NSRect { Metrics.hitRect(for: bounds, minimum: Metrics.minimumHitTarget) }

    init(role: Role) {
        self.role = role
        super.init(frame: .zero)
        hoverTracker = HoverTracker(view: self)
        hoverTracker?.onChange = { [weak self] hovered in
            self?.isHovered = hovered
            self?.needsDisplay = true
        }
        // Hovering during a drag opens the menu as a drop panel (NAV-019, P2).
        registerForDraggedTypes(ChromeDropSupport.registeredTypes)
        setAccessibilityElement(true)
        updateAccessibility()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override var acceptsKeyboardFocus: Bool {
        get { isInteractive && (bar?.usesSegmentFocus ?? false) }
        set {}
    }

    /// The name of the segment the chevron belongs to.
    var segmentTitle: String? {
        guard case .separator(let index) = role, let model = bar?.model, model.segments.indices.contains(index) else { return nil }
        return model.segments[index].title
    }

    func updateAccessibility() {
        setAccessibilityRole(isInteractive ? .menuButton : .unknown)
        switch role {
        case .root:
            setAccessibilityLabel(loc("address.rootChevron.label"))
            setAccessibilityIdentifier("addressBar.rootChevron")
        case .overflow:
            setAccessibilityLabel(AccessibleControlLabel.hiddenPathComponents.label)
            setAccessibilityIdentifier("addressBar.overflow")
            toolTip = AccessibleControlLabel.hiddenPathComponents.label
        case .separator(let index):
            setAccessibilityLabel(segmentTitle.map { AccessibleControlLabel.subfolders(of: $0).label })
            setAccessibilityIdentifier("addressBar.chevron.\(index)")
        }
        setAccessibilityElement(isInteractive)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        updateAccessibility()
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered, isInteractive {
            ChromeTheme.segmentHoverFill.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 3), xRadius: 4, yRadius: 4).fill()
        }
        let symbol: String
        switch role {
        case .overflow: symbol = "ellipsis"
        default: symbol = isOpen ? "chevron.down" : (isRightToLeft ? "chevron.left" : "chevron.right")
        }
        let image = SymbolCatalog.image(symbol, pointSize: 9, weight: .semibold)
        let tinted = image.tinted(with: role == .overflow ? .secondaryLabelColor : ChromeTheme.segmentSeparator)
        let size = tinted.size
        tinted.draw(in: NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
        if showsBorder, isInteractive {
            let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 2.5), xRadius: 4, yRadius: 4)
            Theme.buttonBorder.setStroke()
            border.lineWidth = Metrics.buttonBorderWidth
            border.stroke()
        }
        drawContrastOutlineIfNeeded()
    }

    /// The hit area on screen, rounded outwards to whole points: fractional layout positions
    /// must never make the reported target narrower than 20 pt (A11Y-G066, A11Y-G130).
    override func accessibilityFrame() -> NSRect {
        guard let window else { return super.accessibilityFrame() }
        return window.convertToScreen(convert(hitRect, to: nil)).integral
    }

    override func mouseDown(with event: NSEvent) {
        guard isInteractive else {
            bar?.mouseDown(with: event)
            return
        }
        bar?.chevronClicked(self)
    }

    override func keyDown(with event: NSEvent) {
        noteKeyboardInteraction()
        switch event.keyCode {
        case ChromeKeyCode.space, ChromeKeyCode.returnKey, ChromeKeyCode.downArrow:
            bar?.chevronClicked(self)
        default:
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard isInteractive else { return false }
        bar?.chevronClicked(self)
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool { accessibilityPerformPress() }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
    }

    // MARK: Drags (NAV-019, P2)

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        bar?.chevronDragEntered(self, info: sender)
        return []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { [] }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        bar?.chevronDragExited(self)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        bar?.dropDragEnded()
    }
}

extension NSImage {
    /// A copy of a template image drawn in one colour. `.sourceIn` keeps the colour's own
    /// alpha (label colours are translucent); `.sourceAtop` would blend it with the template's
    /// opaque black and render the glyph far too dark in light mode and too faint in dark mode.
    func tinted(with color: NSColor) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            self.draw(in: rect)
            color.set()
            rect.fill(using: .sourceIn)
            return true
        }
        image.isTemplate = false
        return image
    }
}
