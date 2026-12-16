import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// What the tab strip tells a tab view to show.
nonisolated struct TabPresentation: Hashable, Sendable {
    /// The displayed title with its disambiguation suffix (TABS-G17).
    var title: DisplayedTabTitle
    /// The tooltip: name and POSIX path (TAB-021).
    var toolTip: String
    /// The accessibility help: the full path (TAB-076).
    var accessibilityHelp: String
    /// Head truncation in full-path mode (TAB-019).
    var truncatesHead: Bool
    /// The active tab (raised, primary label colour, close button).
    var isActive: Bool
    /// A slow location has loaded for more than 300 ms (spinner instead of the icon, TAB-020).
    var isLoading: Bool
    /// A restored tab that is not connected (badge, TAB-070).
    var isNotConnected: Bool
    /// A tag view: its accessibility label reads "Red, tag" (SEARCH-G012).
    var tagName: String?
}

/// The delegate of tab views (the strip).
@MainActor
protocol TabViewDelegate: AnyObject {
    func tabViewMouseDown(_ tab: TabView, event: NSEvent)
    func tabViewCloseClicked(_ tab: TabView, event: NSEvent?)
    func tabViewMiddleClicked(_ tab: TabView)
    /// The middle button went down on a tab (TAB-004: the release must be on the same tab).
    func tabViewMiddlePressed(_ tab: TabView)
    /// The middle button went up after a press on a tab; the strip closes the pressed tab only
    /// when the pointer is still over it.
    func tabViewMiddleReleased(_ tab: TabView, event: NSEvent)
    func tabViewShowMenu(_ tab: TabView, event: NSEvent?)
    func tabViewHoverChanged(_ tab: TabView)
    func tabViewKeyDown(_ tab: TabView, event: NSEvent) -> Bool
    func tabViewActivate(_ tab: TabView)
    func tabViewPerform(_ command: CommandID, tab: TabView) -> Bool
    func tabViewAccessibilityActions(_ tab: TabView) -> [CommandID]
    // Drops (TAB-029)
    func tabViewDraggingEntered(_ tab: TabView, info: any NSDraggingInfo) -> NSDragOperation
    func tabViewDraggingUpdated(_ tab: TabView, info: any NSDraggingInfo) -> NSDragOperation
    func tabViewDraggingExited(_ tab: TabView, info: (any NSDraggingInfo)?)
    func tabViewPerformDrop(_ tab: TabView, info: any NSDraggingInfo) -> Bool
    func tabViewSpringLoadingOptions(_ tab: TabView, info: any NSDraggingInfo) -> NSSpringLoadingOptions
    func tabViewSpringLoadingActivated(_ tab: TabView)
}

/// One tab of the strip (TAB-001, TAB-012, TAB-020, TAB-021, TAB-076): the location icon (or a
/// spinner while a slow location loads), the title with its suffix in the secondary colour, and
/// the close button on the active, hovered and focused tab.
@MainActor
final class TabView: FocusRingView, NSSpringLoadingDestination {
    let tabID: UUID
    weak var delegate: (any TabViewDelegate)?

    private(set) var presentation: TabPresentation
    private let iconView = NSImageView()
    private let spinner = NSProgressIndicator()
    private let titleField = NSTextField(labelWithString: "")
    let closeButton: AccessibleButton
    private var hoverTracker: HoverTracker?

    /// The pointer is over the tab.
    private(set) var isHovered = false
    /// A drag hovers the tab and it accepts the drop (highlight).
    var isDropTarget = false { didSet { if isDropTarget != oldValue { needsDisplay = true } } }
    /// The spring-loading flash (A11Y-G064).
    var isSpringHighlighted = false { didSet { if isSpringHighlighted != oldValue { needsDisplay = true } } }
    /// The tab is being dragged (drawn raised above the others).
    var isBeingDragged = false { didSet { if isBeingDragged != oldValue { needsDisplay = true } } }
    /// Keep hover affordances visible (Full Keyboard Access, Switch Control; A11Y-G063).
    var showsAffordancesPermanently = false { didSet { updateCloseButton() } }
    /// Draw a separator at the trailing edge (between two inactive, unhovered tabs).
    var drawsTrailingSeparator = false { didSet { if drawsTrailingSeparator != oldValue { needsDisplay = true } } }
    /// Draw borders (Increase Contrast, TAB-076).
    var drawsBorder = false { didSet { if drawsBorder != oldValue { needsDisplay = true } } }
    /// The accessibility environment: the close button draws its 1-pt border with Show Borders
    /// (A11Y-G091) like the strip's other icon buttons.
    var environment: AccessibilityEnvironment? {
        get { closeButton.environment }
        set { if closeButton.environment !== newValue { closeButton.environment = newValue } }
    }
    /// Whether the tab may take keyboard focus now (the strip decides: keyboard-driven only).
    var allowsKeyboardFocus: () -> Bool = { true }
    /// The formatter of the close button tooltip.
    var closeToolTip = "" { didSet { if closeToolTip != oldValue { closeButton.toolTip = closeToolTip } } }
    /// Whether the tab is wide enough that its close button shows on inactive tabs (CHECK TAB-004).
    var showsCloseButtonByWidth = false { didSet { if showsCloseButtonByWidth != oldValue { updateCloseButton() } } }

    /// The icon frame (a 0.5 s press on it starts a folder-reference drag, TAB-082).
    var iconFrame: NSRect { iconView.frame }

    /// The tab's tooltip (name and path, TAB-021) is the title's too: a title that truncates
    /// ("notes – Search Results in Documents" in a narrow tab) shows its full text where it is
    /// cut off; drags suppress both.
    override var toolTip: String? {
        didSet { if titleField.toolTip != toolTip { titleField.toolTip = toolTip } }
    }

    /// The narrowest text width that still shows the disambiguation suffix (TABS-G17).
    static let minimumWidthForSuffix: CGFloat = 90
    /// Close buttons appear on inactive tabs wider than this (CHECK TAB-004).
    static let closeButtonWidthThreshold: CGFloat = 120
    static let horizontalPadding: CGFloat = 10
    static let iconSpacing: CGFloat = 6
    static let closeSize: CGFloat = 20

    init(tabID: UUID, presentation: TabPresentation) {
        self.tabID = tabID
        self.presentation = presentation
        closeButton = AccessibleButton(symbolName: "xmark", label: .closeTab(tabName: presentation.title.name))
        super.init(frame: NSRect(x: 0, y: 0, width: TabStripMetrics.maximumTabWidth, height: TabStripMetrics.tabHeight))
        wantsLayer = true
        iconView.imageScaling = .scaleProportionallyDown
        iconView.setAccessibilityElement(false)
        iconView.contentTintColor = .secondaryLabelColor
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityElement(false)
        titleField.font = Typography().font(.body)
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1
        titleField.cell?.truncatesLastVisibleLine = true
        titleField.setAccessibilityElement(false)
        closeButton.image = SymbolCatalog.image("xmark", accessibilityDescription: closeButton.controlLabel.label, pointSize: 9, weight: .semibold)
        closeButton.target = self
        closeButton.action = #selector(closeClicked(_:))
        closeButton.minimumHitTarget = Metrics.minimumHitTarget
        closeButton.setAccessibilityIdentifier(AccessibilityIdentifier.tab(tabID.uuidString) + ".close")
        addSubview(iconView)
        addSubview(spinner)
        addSubview(titleField)
        addSubview(closeButton)
        registerForDraggedTypes(ChromeDropSupport.registeredTypes)
        hoverTracker = HoverTracker(view: self, activeInKeyWindowOnly: false)
        hoverTracker?.onChange = { [weak self] hovered in
            guard let self else { return }
            self.isHovered = hovered
            self.updateCloseButton()
            self.needsDisplay = true
            self.delegate?.tabViewHoverChanged(self)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilitySubrole(.tabButtonSubrole)
        setAccessibilityIdentifier(AccessibilityIdentifier.tab(tabID.uuidString))
        apply(presentation, force: true)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // MARK: Presentation

    func apply(_ newPresentation: TabPresentation, force: Bool = false) {
        guard force || newPresentation != presentation else { return }
        presentation = newPresentation
        toolTip = newPresentation.toolTip
        closeButton.controlLabel = .closeTab(tabName: newPresentation.title.name)
        closeButton.toolTip = closeToolTip
        titleField.lineBreakMode = newPresentation.truncatesHead ? .byTruncatingHead : .byTruncatingTail
        if newPresentation.isLoading {
            spinner.startAnimation(nil)
            iconView.isHidden = true
        } else {
            spinner.stopAnimation(nil)
            iconView.isHidden = false
        }
        updateTitle()
        updateCloseButton()
        updateAccessibility()
        needsLayout = true
        needsDisplay = true
    }

    /// The SF Symbol of the icon (`nil` for folder icons and tag dots).
    var iconSymbolName: String?

    /// The icon (a template symbol or a folder icon).
    var icon: NSImage? {
        get { iconView.image }
        set {
            iconView.image = newValue
            iconView.contentTintColor = newValue?.isTemplate == true ? (presentation.isActive ? .labelColor : .secondaryLabelColor) : nil
        }
    }

    /// The font of the title (the app's text size, A11Y-G081).
    var titleFont: NSFont {
        get { titleField.font ?? Typography().font(.body) }
        set {
            guard titleField.font != newValue else { return }
            titleField.font = newValue
            updateTitle()
            needsLayout = true
        }
    }

    private func updateTitle() {
        let color: NSColor = presentation.isActive ? .labelColor : .secondaryLabelColor
        let font = titleField.font ?? Typography().font(.body)
        let paragraph = NSMutableParagraphStyle()
        // Full-path titles keep their end visible (TAB-019); tag names truncate in the middle (SEARCH-G012).
        paragraph.lineBreakMode = presentation.truncatesHead ? .byTruncatingHead : (presentation.tagName != nil ? .byTruncatingMiddle : .byTruncatingTail)
        let text = NSMutableAttributedString(string: presentation.title.name, attributes: [.foregroundColor: color, .font: font, .paragraphStyle: paragraph])
        if let suffix = presentation.title.suffix, showsSuffix {
            let separator = TabTitleDisambiguator.title("", suffix: suffix)
            text.append(NSAttributedString(string: separator, attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: font, .paragraphStyle: paragraph]))
        }
        titleField.attributedStringValue = text
        if iconView.image?.isTemplate == true { iconView.contentTintColor = color }
    }

    private var showsSuffix: Bool { titleTextWidth >= Self.minimumWidthForSuffix }

    /// The width available for the title text.
    var titleTextWidth: CGFloat {
        let leading = Self.horizontalPadding + ChromeTheme.locationIconSize + Self.iconSpacing
        let trailing = Self.horizontalPadding + Self.closeSize + 2
        return max(0, bounds.width - leading - trailing)
    }

    /// The text the title field shows (tests).
    var displayedTitle: String { titleField.attributedStringValue.string }

    /// Whether the title uses the primary label colour.
    var titleUsesPrimaryColor: Bool {
        guard titleField.attributedStringValue.length > 0 else { return false }
        let color = titleField.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        return color == .labelColor
    }

    /// Whether the close button is shown.
    var showsCloseButton: Bool { !closeButton.isHidden }

    private func updateCloseButton() {
        let focused = window?.firstResponder === self
        let visible = HoverOrFocusState.showsTabCloseButton(isActive: presentation.isActive, isHovered: isHovered, isFocused: focused,
                                                            showsPermanently: showsAffordancesPermanently)
            || showsCloseButtonByWidth
        closeButton.isHidden = !visible
    }

    // MARK: Layout and drawing

    override func layout() {
        super.layout()
        let height = bounds.height
        let iconSize = ChromeTheme.locationIconSize
        let iconRect = mirroredIfNeeded(NSRect(x: Self.horizontalPadding, y: (height - iconSize) / 2, width: iconSize, height: iconSize))
        iconView.frame = iconRect
        spinner.frame = iconRect
        let closeRect = mirroredIfNeeded(NSRect(x: bounds.width - Self.horizontalPadding - Self.closeSize + 4, y: (height - Self.closeSize) / 2,
                                                width: Self.closeSize, height: Self.closeSize))
        closeButton.frame = closeRect
        let titleX = Self.horizontalPadding + iconSize + Self.iconSpacing
        let titleHeight = ceil(titleField.intrinsicContentSize.height)
        titleField.frame = mirroredIfNeeded(NSRect(x: titleX, y: (height - titleHeight) / 2, width: titleTextWidth, height: titleHeight))
        titleField.alignment = isRightToLeft ? .right : .natural
        updateTitle()
        showsCloseButtonByWidth = bounds.width > Self.closeButtonWidthThreshold
        focusShapeDidChange()
    }

    /// The pill of the tab (fill, border and focus ring).
    var pillRect: NSRect { bounds.insetBy(dx: 1, dy: 2) }

    override var focusRingShape: NSBezierPath { FocusRingSupport.pillMask(pillRect, cornerRadius: ChromeTheme.tabCornerRadius) }

    /// The fill the tab draws in its current state (TAB-012 tokens).
    var backgroundFill: NSColor? {
        if isDropTarget || isSpringHighlighted { return Theme.dropTargetFill }
        if presentation.isActive || isBeingDragged { return ChromeTheme.tabSelectedFill }
        if isHovered { return ChromeTheme.tabHoverFill }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: pillRect, xRadius: ChromeTheme.tabCornerRadius, yRadius: ChromeTheme.tabCornerRadius)
        if let fill = backgroundFill {
            if presentation.isActive, !isDropTarget {
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow()
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.12)
                shadow.shadowBlurRadius = 2
                shadow.shadowOffset = NSSize(width: 0, height: -0.5)
                shadow.set()
                fill.setFill()
                path.fill()
                NSGraphicsContext.restoreGraphicsState()
            } else {
                fill.setFill()
                path.fill()
            }
        }
        if drawsTrailingSeparator, backgroundFill == nil {
            let x = isRightToLeft ? bounds.minX + 0.5 : bounds.maxX - 0.5
            let line = NSBezierPath()
            line.move(to: NSPoint(x: x, y: bounds.minY + 9))
            line.line(to: NSPoint(x: x, y: bounds.maxY - 9))
            line.lineWidth = 1
            (drawsBorder ? Theme.separatorHighContrast : Theme.separator).setStroke()
            line.stroke()
        }
        if isDropTarget {
            Theme.dropTargetBorder.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        } else if drawsBorder {
            ChromeTheme.tabBorder.setStroke()
            path.lineWidth = Metrics.contrastBorderWidth
            path.stroke()
        }
        drawContrastOutlineIfNeeded()
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        // ⌃-click opens the context menu (A11Y-G113): AppKit asks `menu(for:)` first and then
        // sends the ⌃-click as a plain mouse-down, never as `rightMouseDown`.
        if event.modifierFlags.contains(.control) {
            delegate?.tabViewShowMenu(self, event: event)
            return
        }
        delegate?.tabViewMouseDown(self, event: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        delegate?.tabViewShowMenu(self, event: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else {
            super.otherMouseDown(with: event)
            return
        }
        delegate?.tabViewMiddlePressed(self)
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else {
            super.otherMouseUp(with: event)
            return
        }
        // A middle-button press closes the tab only when it is released on the same tab
        // (TAB-004); the strip remembers the pressed tab, so it does not matter which tab view
        // AppKit sends the release to.
        delegate?.tabViewMiddleReleased(self, event: event)
    }

    /// No AppKit menu: the strip shows the tab's own context menu (mouse-down with ⌃, secondary
    /// click), so ⌃-click arrives as a mouse-down.
    override func menu(for event: NSEvent) -> NSMenu? { nil }

    @objc private func closeClicked(_ sender: Any?) {
        delegate?.tabViewCloseClicked(self, event: NSApp.currentEvent)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverTracker?.install()
    }

    /// Forces the hover state (drags suppress hover, tests).
    func setHovered(_ hovered: Bool) {
        hoverTracker?.setHovered(hovered)
    }

    // MARK: Keyboard (TAB-015)

    override var acceptsFirstResponder: Bool { allowsKeyboardFocus() }
    override var canBecomeKeyView: Bool { presentation.isActive && allowsKeyboardFocus() }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { updateCloseButton() }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { updateCloseButton() }
        return resigned
    }

    /// ⇧⌘M on the focused tab opens its menu (the menu bar's `window.showContextMenu` would act
    /// on the focused item of the item list, D-20).
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.modifierFlags.chromeRelevant == [.shift, .command],
           event.charactersIgnoringModifiers?.lowercased() == "m" {
            delegate?.tabViewShowMenu(self, event: nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        noteKeyboardInteraction()
        if delegate?.tabViewKeyDown(self, event: event) == true { return }
        super.keyDown(with: event)
    }

    // MARK: Accessibility (TAB-076)

    private func updateAccessibility() {
        var label = presentation.title.accessibilityTitle
        if let tagName = presentation.tagName { label = loc("tag.tab.axLabel \(tagName)") }
        setAccessibilityLabel(label)
        setAccessibilityValue(presentation.isActive ? 1 : 0)
        setAccessibilityHelp(presentation.accessibilityHelp)
        setAccessibilitySelected(presentation.isActive)
    }

    override func accessibilityPerformPress() -> Bool {
        delegate?.tabViewActivate(self)
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        delegate?.tabViewShowMenu(self, event: nil)
        return true
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let delegate else { return nil }
        return delegate.tabViewAccessibilityActions(self).map { command in
            NSAccessibilityCustomAction(name: CommandCatalog.title(of: command)) { [weak self] in
                guard let self else { return false }
                return self.delegate?.tabViewPerform(command, tab: self) ?? false
            }
        }
    }

    override func accessibilityChildren() -> [Any]? {
        closeButton.isHidden ? [] : [closeButton]
    }

    // MARK: Drops (TAB-029)

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        delegate?.tabViewDraggingEntered(self, info: sender) ?? []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        delegate?.tabViewDraggingUpdated(self, info: sender) ?? []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        delegate?.tabViewDraggingExited(self, info: sender)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        delegate?.tabViewDraggingExited(self, info: sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        delegate?.tabViewPerformDrop(self, info: sender) ?? false
    }

    override func wantsPeriodicDraggingUpdates() -> Bool { false }

    // NSSpringLoadingDestination

    func springLoadingActivated(_ activated: Bool, draggingInfo: any NSDraggingInfo) {
        guard activated else { return }
        delegate?.tabViewSpringLoadingActivated(self)
    }

    func springLoadingHighlightChanged(_ draggingInfo: any NSDraggingInfo) {
        isSpringHighlighted = draggingInfo.springLoadingHighlight != .none
    }

    func springLoadingEntered(_ draggingInfo: any NSDraggingInfo) -> NSSpringLoadingOptions {
        delegate?.tabViewSpringLoadingOptions(self, info: draggingInfo) ?? []
    }

    func springLoadingUpdated(_ draggingInfo: any NSDraggingInfo) -> NSSpringLoadingOptions {
        delegate?.tabViewSpringLoadingOptions(self, info: draggingInfo) ?? []
    }

    func springLoadingExited(_ draggingInfo: any NSDraggingInfo) {
        isSpringHighlighted = false
    }
}
