import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The content of a tab that shows two folders (TAB-083): two sides with a divider between them.
/// Each side has a header with its folder, the browser view of its folder and its own status
/// line; the header of the active side is tinted. The browser views stay the ones of the view
/// cache: this controller only hosts them.
@MainActor
final class SplitContentViewController: NSViewController {
    let windowModel: WindowModel
    let dependencies: ChromeDependencies
    /// The sides, leading first.
    private(set) var sides: [SplitSideView] = []
    let divider = SplitDividerView()
    private var tracker: ObservationTracker?

    init(windowModel: WindowModel, dependencies: ChromeDependencies) {
        self.windowModel = windowModel
        self.dependencies = dependencies
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        tracker?.invalidate()
    }

    override func loadView() {
        let root = SplitContentView()
        root.controller = self
        root.setAccessibilityIdentifier("splitContent")
        divider.onDrag = { [weak self] fraction in self?.windowModel.setSplitFraction(fraction) }
        root.addSubview(divider)
        view = root
    }

    /// Shows the two folders of a tab, leading side first.
    func show(_ contents: [(tab: TabModel, controller: NSViewController)]) {
        loadViewIfNeeded()
        let wanted = contents.map(\.tab.id)
        for side in sides where !wanted.contains(side.tab.id) { remove(side) }
        sides = contents.map { tab, controller in
            let side = sides.first { $0.tab.id == tab.id } ?? SplitSideView(tab: tab, dependencies: dependencies)
            if side.superview !== view { view.addSubview(side, positioned: .below, relativeTo: divider) }
            // AppKit takes the controller from the single content or another window first.
            if controller.parent !== self { addChild(controller) }
            side.host(controller)
            return side
        }
        // The update has to run inside the tracker: it then observes the folders of the new sides.
        if let tracker { tracker.updateNow() } else { tracker = ObservationTracker.track { [weak self] in self?.update() } }
        view.needsLayout = true
    }

    /// Lets go of every folder (the tab shows one folder again, or another tab).
    func clear() {
        for side in sides { remove(side) }
        sides = []
        tracker?.invalidate()
        tracker = nil
    }

    /// Whether a browser view controller is one of the two sides.
    func shows(_ controller: NSViewController) -> Bool { sides.contains { $0.controller === controller } }

    private func remove(_ side: SplitSideView) {
        // A controller that moved on to another host is no longer ours to remove.
        if let controller = side.controller, controller.parent === self {
            if controller.isViewLoaded, controller.view.superview === side.contentView { controller.view.removeFromSuperview() }
            controller.removeFromParent()
        }
        side.removeFromSuperview()
    }

    /// The side that contains a view.
    func side(containing view: NSView) -> SplitSideView? { sides.first { view.isDescendant(of: $0) } }

    /// Re-reads the folders, the counts, the active side and the divider (observed).
    func update() {
        let active = windowModel.activeTab
        for (index, side) in sides.enumerated() { side.update(isActive: side.tab === active, isLeading: index == 0) }
        divider.fraction = sides.first?.tab.stripTab.split?.fraction ?? 0.5
        view.needsLayout = true
    }

    /// Places both sides and the divider.
    func layoutSides() {
        let bounds = view.bounds
        guard sides.count == 2 else { return }
        let leadingWidth = Self.leadingWidth(total: bounds.width, fraction: divider.fraction)
        let frames = [NSRect(x: 0, y: 0, width: leadingWidth, height: bounds.height),
                      NSRect(x: leadingWidth + 1, y: 0, width: max(0, bounds.width - leadingWidth - 1), height: bounds.height)]
        for (side, frame) in zip(sides, frames) { side.setFrameIfChanged(view.mirroredIfNeeded(frame)) }
        let hit = SplitDividerView.hitWidth
        divider.setFrameIfChanged(view.mirroredIfNeeded(NSRect(x: leadingWidth + 0.5 - hit / 2, y: 0, width: hit, height: bounds.height)))
    }

    /// The narrowest a side gets while the content area has the room for two of them.
    static let minimumSideWidth: CGFloat = 140

    /// The width of the leading side: its share, but neither side gets narrower than
    /// ``minimumSideWidth`` where both fit.
    static func leadingWidth(total: CGFloat, fraction: Double) -> CGFloat {
        let available = max(0, total - 1)
        let minimum = min(minimumSideWidth, available / 2)
        return min(max((available * CGFloat(fraction)).rounded(), minimum), available - minimum).rounded()
    }
}

/// The view of ``SplitContentViewController``.
@MainActor
final class SplitContentView: NSView {
    weak var controller: SplitContentViewController?

    nonisolated override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        controller?.layoutSides()
    }
}

/// One side: the header, the folder's browser view and the status line.
@MainActor
final class SplitSideView: NSView {
    let tab: TabModel
    let header: SplitSideHeaderView
    let contentView = ContentHostView()
    let statusLabel = NSTextField(labelWithString: "")
    /// The hosted browser view controller.
    private(set) weak var controller: NSViewController?
    private let dependencies: ChromeDependencies
    private let separator = NSBox()
    private(set) var isActive = false

    init(tab: TabModel, dependencies: ChromeDependencies) {
        self.tab = tab
        self.dependencies = dependencies
        header = SplitSideHeaderView(dependencies: dependencies)
        super.init(frame: .zero)
        clipsToBounds = true
        separator.boxType = .separator
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setAccessibilityIdentifier("splitSide.status")
        for view in [header, contentView, separator, statusLabel] { addSubview(view) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    nonisolated override var isFlipped: Bool { true }

    func host(_ controller: NSViewController) {
        self.controller = controller
        let shown = controller.view
        for old in contentView.subviews where old !== shown { old.removeFromSuperview() }
        shown.translatesAutoresizingMaskIntoConstraints = true
        shown.autoresizingMask = [.width, .height]
        shown.frame = contentView.bounds
        if shown.superview !== contentView { contentView.addSubview(shown) }
    }

    func update(isActive: Bool, isLeading: Bool) {
        self.isActive = isActive
        let scale = TextScale.clamped(dependencies.textScale?.factor ?? 1)
        header.update(tab: tab, isActive: isActive, textScale: scale)
        let font = Typography(scale: scale).font(.statusBar)
        if statusLabel.font != font { statusLabel.font = font }
        statusLabel.stringValue = Self.statusText(of: tab)
        let isLeft = isLeading != (userInterfaceLayoutDirection == .rightToLeft)
        let name = tab.titleInfo.baseTitle
        setAccessibilityLabel(isLeft ? loc("tabs.split.side.left \(name)") : loc("tabs.split.side.right \(name)"))
        setAccessibilityIdentifier(isLeading ? "splitSide.leading" : "splitSide.trailing")
        needsLayout = true
    }

    /// "5 items · 1 item selected  1.2 MB": the window's status bar leaves these two to the
    /// sides while a tab shows two folders.
    static func statusText(of tab: TabModel) -> String {
        let count = StatusBarView.accessText(of: tab) ?? tab.contents.counts.itemsText
        guard !tab.selection.isEmpty else { return count }
        let summary = tab.selection.summary
        var selection = summary.countText
        if !summary.isPending, let size = summary.sizeText(units: tab.app.settings[AppSettings.Keys.viewSizeUnits], locale: LocalizationOverride.formattingLocale) {
            selection = loc("statusBar.selection.withSize \(summary.countText) \(size)")
        }
        return count + StatusBarView.noteSeparator + selection
    }

    override func layout() {
        super.layout()
        let headerHeight = header.preferredHeight
        let statusHeight = ceil(statusLabel.intrinsicContentSize.height) + 6
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        contentView.frame = NSRect(x: 0, y: headerHeight, width: bounds.width, height: max(0, bounds.height - headerHeight - statusHeight))
        separator.frame = NSRect(x: 0, y: bounds.height - statusHeight, width: bounds.width, height: 1)
        statusLabel.frame = NSRect(x: 10, y: bounds.height - statusHeight + 3, width: max(0, bounds.width - 20), height: statusHeight - 6)
    }
}

/// The header of a side: the folder's icon and the end of its path ("alex › Downloads"). The
/// active side is tinted with the accent colour and its text is in the primary colour.
@MainActor
final class SplitSideHeaderView: NSView {
    let icon = NSImageView()
    let label = NSTextField(labelWithString: "")
    private let dependencies: ChromeDependencies
    private var isActive = false
    private var textScale: Double = 1
    private var iconKey: IconKey?
    private var iconTask: Task<Void, Never>?

    private struct IconKey: Equatable {
        var location: Location
        var appearance: NSAppearance.Name
    }

    /// The number of path components shown.
    static let shownComponents = 2

    init(dependencies: ChromeDependencies) {
        self.dependencies = dependencies
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        icon.imageScaling = .scaleProportionallyDown
        icon.setAccessibilityElement(false)
        label.lineBreakMode = .byTruncatingHead
        label.setAccessibilityIdentifier("splitSide.header")
        addSubview(icon)
        addSubview(label)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    isolated deinit {
        iconTask?.cancel()
    }

    nonisolated override var isFlipped: Bool { true }

    /// The height at the text scale.
    var preferredHeight: CGFloat { max(26, (Typography(scale: textScale).lineHeight(.body) + 10).rounded(.up)) }

    func update(tab: TabModel, isActive: Bool, textScale: Double) {
        self.isActive = isActive
        self.textScale = textScale
        label.stringValue = Self.title(of: tab)
        label.textColor = isActive ? .labelColor : .secondaryLabelColor
        let font = Typography(scale: textScale).font(.body)
        label.font = isActive ? NSFont.systemFont(ofSize: font.pointSize, weight: .medium) : font
        toolTip = tab.titleInfo.toolTip.isEmpty ? tab.titleInfo.baseTitle : tab.titleInfo.toolTip
        updateIcon(of: tab.location)
        needsLayout = true
        needsDisplay = true
    }

    /// "alex › Downloads".
    static func title(of tab: TabModel) -> String {
        if case .search = tab.location { return tab.titleInfo.baseTitle }
        let titles = BreadcrumbModel(location: tab.location, context: tab.app.breadcrumbContext).segments.map(\.title)
        return titles.isEmpty ? tab.titleInfo.baseTitle : titles.suffix(shownComponents).joined(separator: " › ")
    }

    private func updateIcon(of location: Location) {
        let key = IconKey(location: location, appearance: effectiveAppearance.name)
        guard key != iconKey else { return }
        iconKey = key
        iconTask?.cancel()
        iconTask = nil
        let size = ChromeTheme.locationIconSize
        icon.image = dependencies.icons.immediateIcon(for: location, pointSize: size)
        guard LocationSymbols.usesFolderIcon(location), let url = LocationSymbols.iconURL(for: location) else { return }
        let icons = dependencies.icons
        let appearance = effectiveAppearance
        iconTask = Task { [weak self] in
            let image = await icons.folderIcon(for: url, pointSize: size, appearance: appearance, badges: [])
            guard !Task.isCancelled, let self, self.iconKey == key, let image else { return }
            self.icon.image = image
        }
    }

    override var wantsUpdateLayer: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let highContrast = dependencies.environment.increasesContrast
        let fill = isActive ? NSColor.controlAccentColor.withAlphaComponent(highContrast ? 0.3 : 0.16) : NSColor.labelColor.withAlphaComponent(0.04)
        fill.setFill()
        bounds.fill()
        // The line under the active header says which side is active without the colour of the fill.
        (isActive ? NSColor.controlAccentColor : NSColor.separatorColor).setFill()
        let lineHeight: CGFloat = isActive ? 2 : 1
        NSRect(x: 0, y: bounds.height - lineHeight, width: bounds.width, height: lineHeight).fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if let location = iconKey?.location { updateIcon(of: location) }
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let size = ChromeTheme.locationIconSize
        icon.frame = mirroredIfNeeded(NSRect(x: 10, y: ((bounds.height - size) / 2).rounded(), width: size, height: size))
        let height = ceil(label.intrinsicContentSize.height)
        let left = 10 + size + 6
        label.frame = mirroredIfNeeded(NSRect(x: left, y: ((bounds.height - height) / 2).rounded(), width: max(0, bounds.width - left - 10), height: height))
    }
}

/// The divider between the two sides: a hairline with a wider grab area. A drag resizes the
/// sides, a double-click makes them equal; VoiceOver adjusts it like a splitter.
@MainActor
final class SplitDividerView: NSView {
    static let hitWidth: CGFloat = 9
    /// The share one VoiceOver step moves the divider.
    static let accessibilityStep = 0.05
    /// The share of the leading side.
    var fraction = 0.5
    var onDrag: ((Double) -> Void)?

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.splitter)
        setAccessibilityLabel(loc("tabs.split.divider"))
        setAccessibilityIdentifier("splitDivider")
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: (bounds.width / 2 - 0.5).rounded(.down), y: 0, width: 1, height: bounds.height).fill()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .columnResize)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDrag?(0.5) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let superview, superview.bounds.width > 1 else { return }
        let x = superview.convert(event.locationInWindow, from: nil).x / superview.bounds.width
        onDrag?(userInterfaceLayoutDirection == .rightToLeft ? 1 - x : x)
    }

    override func accessibilityValue() -> Any? { NSNumber(value: Int((fraction * 100).rounded())) }

    override func accessibilityPerformIncrement() -> Bool {
        onDrag?(fraction + Self.accessibilityStep)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        onDrag?(fraction - Self.accessibilityStep)
        return true
    }
}
