import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The splitter between the address bar and the search field (NAV-010, SRCH-001): dragging it
/// changes the search field's width within 140–600 pt; the address bar never gets narrower than
/// 200 pt. The width is stored per window and as the default for new windows.
@MainActor
final class SearchSplitterView: NSView {
    var onDrag: ((CGFloat) -> Void)?
    var onDragEnded: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.splitter)
        setAccessibilityLabel(loc("navigationBar.splitter.label"))
        setAccessibilityIdentifier("navigationBar.splitter")
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        var last = event.locationInWindow.x
        while let next = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            if next.type == .leftMouseUp { break }
            let x = next.locationInWindow.x
            onDrag?(x - last)
            last = x
        }
        onDragEnded?()
    }

    override func accessibilityPerformIncrement() -> Bool {
        onDrag?(isRightToLeft ? 10 : -10)
        onDragEnded?()
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        onDrag?(isRightToLeft ? -10 : 10)
        onDragEnded?()
        return true
    }
}

/// The navigation bar (row 2, §5.2): Back, Forward, Up, Refresh, the address bar, the splitter
/// and the search field. In the hidden-tab-bar state it sits in the title-bar row, and the gaps
/// between its controls drag the window (D-67).
@MainActor
public final class NavigationBarView: NSView {
    /// The window's model.
    public let windowModel: WindowModel
    let app: AppModel
    let dependencies: ChromeDependencies
    let buttons: NavigationButtonsController
    /// The address bar.
    public let addressBar: AddressBarView
    /// The search field.
    public let search: SearchFieldController
    let splitter = SearchSplitterView()

    /// The leading inset (traffic lights while the bar is in the title-bar row).
    public var leadingInset: CGFloat = 8 {
        didSet { if leadingInset != oldValue { needsLayout = true } }
    }

    /// The search field width.
    private(set) var searchWidth: CGFloat

    /// Button metrics.
    static let buttonSize: CGFloat = 28
    static let gap: CGFloat = 8
    static let trailingInset: CGFloat = 8
    static let controlHeight: CGFloat = 28

    public init(windowModel: WindowModel, dependencies: ChromeDependencies) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        buttons = NavigationButtonsController(window: windowModel, dependencies: dependencies)
        addressBar = AddressBarView(windowModel: windowModel, dependencies: dependencies)
        search = SearchFieldController(windowModel: windowModel, dependencies: dependencies)
        let stored = windowModel.searchFieldWidth ?? windowModel.app.settings[AppSettings.Keys.uiSearchFieldWidth]
        searchWidth = min(max(CGFloat(stored), ChromeTheme.searchFieldWidthRange.lowerBound), ChromeTheme.searchFieldWidthRange.upperBound)
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: 36))
        for button in buttons.buttons { addSubview(button) }
        addSubview(addressBar)
        addSubview(splitter)
        addSubview(search.field)
        addSubview(search.collapsedButton)
        addSubview(search.naturalLanguageButton)
        splitter.onDrag = { [weak self] delta in self?.dragSplitter(by: delta) }
        splitter.onDragEnded = { [weak self] in self?.storeSearchWidth() }
        search.onCollapseChange = { [weak self] in self?.needsLayout = true }
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel(loc("navigationBar.accessibility.label"))
        setAccessibilityIdentifier("navigationBar")
    }

    required init?(coder: NSCoder) {
        return nil
    }

    nonisolated public override var isFlipped: Bool { true }
    public override var mouseDownCanMoveWindow: Bool { false }

    // MARK: Layout

    public override func layout() {
        super.layout()
        let height = bounds.height
        let controlHeight = min(scaledControlHeight, max(height - 2, Self.controlHeight))
        let controlY = (height - controlHeight) / 2
        let buttonY = (height - Self.buttonSize) / 2
        var x = leadingInset
        for button in buttons.buttons {
            button.frame = mirroredIfNeeded(NSRect(x: x, y: buttonY, width: Self.buttonSize, height: Self.buttonSize))
            x += Self.buttonSize + NavigationButtonsController.spacing
        }
        x += Self.gap - NavigationButtonsController.spacing
        let available = bounds.width - x - Self.trailingInset
        let minimumAddress = ChromeTheme.minimumAddressBarWidth
        let splitterWidth = ChromeTheme.splitterWidth
        let searchSpace = available - minimumAddress - splitterWidth
        let collapsed = searchSpace < ChromeTheme.searchFieldWidthRange.lowerBound
        search.setCollapsed(collapsed)
        if collapsed, !search.showsExpandedField {
            let addressWidth = max(available - Self.buttonSize - Self.gap, 0)
            addressBar.frame = mirroredIfNeeded(NSRect(x: x, y: controlY, width: addressWidth, height: controlHeight))
            splitter.isHidden = true
            search.field.isHidden = true
            search.naturalLanguageButton.frame = .zero
            search.collapsedButton.isHidden = false
            search.collapsedButton.frame = mirroredIfNeeded(NSRect(x: x + addressWidth + Self.gap, y: buttonY, width: Self.buttonSize, height: Self.buttonSize))
            return
        }
        search.collapsedButton.isHidden = true
        search.field.isHidden = false
        let width = collapsed ? max(min(available / 2, ChromeTheme.searchFieldWidthRange.lowerBound), 0)
            : min(searchWidth, max(searchSpace, ChromeTheme.searchFieldWidthRange.lowerBound))
        let addressWidth = max(available - width - splitterWidth, 0)
        addressBar.frame = mirroredIfNeeded(NSRect(x: x, y: controlY, width: addressWidth, height: controlHeight))
        splitter.isHidden = collapsed
        splitter.frame = mirroredIfNeeded(NSRect(x: x + addressWidth, y: controlY, width: splitterWidth, height: controlHeight))
        let fieldHeight = controlHeight - 2
        var fieldX = x + addressWidth + splitterWidth
        var fieldWidth = width
        // The sparkle toggle of natural-language search sits before the field (SRCH-065).
        if search.showsNaturalLanguageButton, width > Self.naturalLanguageButtonWidth * 2 {
            search.naturalLanguageButton.frame = mirroredIfNeeded(NSRect(x: fieldX, y: controlY, width: Self.naturalLanguageButtonWidth, height: controlHeight))
            fieldX += Self.naturalLanguageButtonWidth
            fieldWidth -= Self.naturalLanguageButtonWidth
        }
        search.field.frame = mirroredIfNeeded(NSRect(x: fieldX, y: (height - fieldHeight) / 2, width: fieldWidth, height: fieldHeight))
    }

    // MARK: Text size (A11Y-G081)

    /// The app's text scale the bar is drawn at.
    private(set) var textScale: Double = 1

    /// The height of the address bar and the search field at the current text scale: 28 pt,
    /// taller when the body font needs it.
    var scaledControlHeight: CGFloat { Self.controlHeight(forTextScale: textScale) }

    /// The control height at a text scale (the bar's height less its 4-pt margins).
    static func controlHeight(forTextScale scale: Double) -> CGFloat {
        max(controlHeight, Metrics(scale: TextScale.clamped(scale)).navigationBarHeight - 4)
    }

    /// The bar's height at a text scale (36 pt at 100 %, A11Y-G081).
    public static func height(forTextScale scale: Double) -> CGFloat {
        Metrics(scale: TextScale.clamped(scale)).navigationBarHeight + 4
    }

    /// Applies the app's text size live: the breadcrumb, the address field and the search field
    /// take the scaled body font, and the controls the scaled height.
    public func applyTextScale(_ scale: Double) {
        let scale = TextScale.clamped(scale)
        guard scale != textScale else { return }
        textScale = scale
        addressBar.applyTextScale(scale)
        search.applyTextScale(scale)
        needsLayout = true
    }

    /// The width of the sparkle toggle before the search field.
    static let naturalLanguageButtonWidth: CGFloat = 24

    /// The search field's current width (tests).
    var displayedSearchWidth: CGFloat { search.field.isHidden ? 0 : search.field.frame.width }

    private func dragSplitter(by delta: CGFloat) {
        // Dragging towards the leading edge widens the search field.
        let change = isRightToLeft ? delta : -delta
        setSearchWidth(searchWidth + change)
    }

    /// Sets the search field width within 140–600 pt, keeping the address bar at 200 pt or more.
    func setSearchWidth(_ width: CGFloat) {
        let buttonsWidth = leadingInset + CGFloat(buttons.buttons.count) * (Self.buttonSize + NavigationButtonsController.spacing) + Self.gap
        let maximumForWindow = bounds.width - buttonsWidth - Self.trailingInset - ChromeTheme.minimumAddressBarWidth - ChromeTheme.splitterWidth
        let range = ChromeTheme.searchFieldWidthRange
        searchWidth = min(max(width, range.lowerBound), max(min(range.upperBound, maximumForWindow), range.lowerBound))
        needsLayout = true
    }

    private func storeSearchWidth() {
        windowModel.searchFieldWidth = Double(searchWidth)
        _ = app.stores.settings.set(Double(searchWidth), for: AppSettings.Keys.uiSearchFieldWidth)
        app.sessionDidChange()
    }

    // MARK: Window dragging in the title-bar row (D-67)

    /// Whether the bar sits in the title-bar row (hidden tab bar): its gaps drag the window.
    public var isInTitleBarRow = false

    public override func mouseDown(with event: NSEvent) {
        guard isInTitleBarRow else { return super.mouseDown(with: event) }
        if event.clickCount == 2 {
            switch dependencies.titleBarActions.doubleClickAction() {
            case .zoom: window?.zoom(nil)
            case .minimize: window?.miniaturize(nil)
            case .none: break
            }
            return
        }
        window?.performDrag(with: event)
    }

    // MARK: Keyboard (A11Y-G047)

    /// The key-view order of the bar's controls: the buttons (with Full Keyboard Access), the
    /// address bar, the search field.
    func keyViews() -> [NSView] {
        let sparkle: [NSView] = search.showsNaturalLanguageButton ? [search.naturalLanguageButton] : []
        return buttons.buttons.map { $0 as NSView } + [addressBar.field] + sparkle + [search.field]
    }
}
