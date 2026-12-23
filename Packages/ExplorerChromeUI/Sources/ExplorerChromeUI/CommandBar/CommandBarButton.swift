import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The cell of a command-bar button: leaves room for the ▾ glyph at the trailing edge.
@MainActor
final class CommandBarButtonCell: NSButtonCell {
    /// The width reserved for the ▾ glyph (0 without one).
    var trailingReserve: CGFloat = 0

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        var rect = super.drawingRect(forBounds: rect)
        guard trailingReserve > 0 else { return rect }
        let isRTL = controlView?.userInterfaceLayoutDirection == .rightToLeft
        rect.size.width -= trailingReserve
        if isRTL { rect.origin.x += trailingReserve }
        return rect
    }
}

/// One button of the command bar (CMD-001, CMD-019): borderless, SF Symbol with an optional
/// label, and one of four behaviours:
///
/// - `action`: a click performs the command (Cut, Copy, Paste, Rename, Share, Delete, contextual
///   buttons).
/// - `pullDown`: a click, Space, ↩ or ↓ opens the ▾ menu (Sort, View, Filter, See more,
///   Search Options, Collection).
/// - `split`: the main part performs the primary command, the ▾ part (and ↓, press-and-hold,
///   secondary click) opens the menu (New ▾: New Folder / New ▸).
/// - `toggle`: a pressed state while the command's check mark is on (Details).
///
/// Disabled buttons stay in place, dimmed (CMD-019). The accessibility label is the visible
/// label or, for icon-only buttons, the tooltip title (label in name, A11Y-G060); the help is the
/// effective shortcut.
@MainActor
final class CommandBarButton: AccessibleButton {
    /// The behaviour.
    enum Behavior: Equatable {
        case action, pullDown, split, toggle
    }

    /// The command.
    let command: CommandID
    /// The behaviour.
    let behavior: Behavior
    /// Whether the button belongs to a contextual group.
    var isContextual: Bool
    /// The primary action (plain click, Space, ↩).
    var primaryAction: ((CommandModifiers) -> Void)?
    /// Opens the ▾ menu.
    var menuAction: (() -> Void)?
    /// Moves keyboard focus to the previous or next button (←/→, Home/End).
    var focusNeighbour: ((CommandBarButton, CommandBarView.FocusMove) -> Void)?
    /// The secondary-click menu of the bar.
    var contextMenuAction: ((NSEvent) -> Void)?
    /// The bar's context menu from the keyboard at this button (⇧F10, the Menu key, ⌃↩,
    /// VoiceOver's Show Menu on a button without ▾; A11Y-G045).
    var keyboardMenuAction: ((CommandBarButton) -> Void)?
    /// Whether the button shows its pressed state (Details shown, a filter active).
    var isPressed = false {
        didSet {
            if isPressed != oldValue { needsDisplay = true }
            if behavior == .toggle { state = isPressed ? .on : .off }
        }
    }
    /// The label text.
    private(set) var labelText: String
    /// How the button is drawn now.
    private(set) var presentation: CommandBarLayout.Presentation = .iconAndLabel

    /// The ▾ glyph width.
    static let chevronWidth: CGFloat = 12
    /// The extra width of a split button's ▾ part: room for the divider and a gap on both sides,
    /// so the divider neither touches the label nor the ▾.
    static let splitMenuPartExtra: CGFloat = 8
    /// The symbol size at 100 %.
    static let symbolPointSize: CGFloat = 14
    /// The button height at 100 %.
    static let height: CGFloat = Metrics.commandBarButtonHeight
    /// The horizontal padding inside the button.
    static let padding: CGFloat = 8

    /// The text scale the button is drawn at (A11Y-G081): the label font, the symbol and the
    /// height grow with it.
    private(set) var textScale: Double = 1
    /// The height at the current text scale.
    var buttonHeight: CGFloat { Self.height(forTextScale: textScale) }
    /// The symbol size at the current text scale.
    var scaledSymbolPointSize: CGFloat { (Self.symbolPointSize * CGFloat(Typography(scale: textScale).scale)).rounded() }

    /// The button height at a text scale (`Metrics.commandBarHeight`, at least 28 pt).
    static func height(forTextScale scale: Double) -> CGFloat {
        max(height, Metrics(scale: scale).commandBarHeight)
    }

    private var symbolName: String

    init(command: CommandID, behavior: Behavior, isContextual: Bool, label: String, symbolName: String) {
        self.command = command
        self.behavior = behavior
        self.isContextual = isContextual
        labelText = label
        self.symbolName = symbolName
        super.init(symbolName: symbolName, title: label, label: AccessibleControlLabel(label: AccessibleControlLabel.removingEllipsis(label)))
        font = Typography().font(.body)
        (cell as? NSButtonCell)?.lineBreakMode = .byTruncatingTail
        imagePosition = .imageLeading
        isBordered = false
        bezelStyle = .toolbar
        imageScaling = .scaleNone
        title = label
        setButtonType(behavior == .toggle ? .pushOnPushOff : .momentaryChange)
        applySymbol()
        (self.cell as? CommandBarButtonCell)?.trailingReserve = menuPartWidth
        // The stable identifier `commandBar.<commandID>` (A11Y-G001) on the button and on its
        // cell: AppKit exposes a button through its cell, so assistive technology and audits that
        // walk the tree see the cell.
        let identifier = AccessibilityIdentifier.commandBarButton(command.rawValue)
        setAccessibilityIdentifier(identifier)
        cell?.setAccessibilityIdentifier(identifier)
        switch behavior {
        case .pullDown: setAccessibilityRole(.menuButton)
        case .toggle:
            setAccessibilityRole(.checkBox)
            setAccessibilitySubrole(.toggle)
        case .action, .split: setAccessibilityRole(.button)
        }
        focusRingType = .default
        target = self
        action = #selector(clicked(_:))
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override class var cellClass: AnyClass? {
        get { CommandBarButtonCell.self }
        set {}
    }

    /// Whether the button draws the ▾ glyph.
    var hasChevron: Bool { behavior == .pullDown && command != .viewSeeMore || behavior == .split }

    /// The width of the trailing ▾ part (0 without a ▾): the glyph, plus the divider and its gaps
    /// on a split button.
    var menuPartWidth: CGFloat {
        guard hasChevron else { return 0 }
        return behavior == .split ? Self.chevronWidth + Self.splitMenuPartExtra : Self.chevronWidth
    }

    override var mouseDownCanMoveWindow: Bool { false }
    /// Clicks never take keyboard focus from the item list (Windows); F6 and the arrow keys do in
    /// every keyboard mode.
    override var acceptsFirstResponder: Bool {
        guard isEnabled, !isHidden else { return false }
        return !ChromeFocus.isPointerEvent(NSApp?.currentEvent)
    }

    /// ⇥ stops on the buttons only with Keyboard navigation on (A11Y-G047); F6 reaches the bar
    /// in every mode.
    override var canBecomeKeyView: Bool {
        guard isEnabled, !isHidden else { return false }
        return ChromeFocus.tabReachesControls(environment)
    }

    /// Changes the label (handler title overrides such as "Restore Selected Items").
    func setLabel(_ label: String) {
        guard label != labelText else { return }
        labelText = label
        applyPresentation(presentation, force: true)
    }

    /// Changes the symbol.
    func setSymbol(_ name: String) {
        guard name != symbolName else { return }
        symbolName = name
        applySymbol()
    }

    /// Draws the symbol mirrored: Copy and Move to Other Side point at the other side (TAB-084).
    var mirrorsSymbol = false {
        didSet { if mirrorsSymbol != oldValue { applySymbol() } }
    }

    private func applySymbol() {
        let symbol = SymbolCatalog.image(symbolName, accessibilityDescription: nil, pointSize: scaledSymbolPointSize, weight: .regular)
        image = mirrorsSymbol ? Self.mirrored(symbol) : symbol
        image?.isTemplate = true
    }

    private static func mirrored(_ symbol: NSImage) -> NSImage {
        NSImage(size: symbol.size, flipped: false) { rect in
            let transform = NSAffineTransform()
            transform.translateX(by: rect.width, yBy: 0)
            transform.scaleX(by: -1, yBy: 1)
            transform.concat()
            symbol.draw(in: rect)
            return true
        }
    }

    /// Draws the button at a text scale.
    func applyTextScale(_ scale: Double) {
        let scale = TextScale.clamped(scale)
        guard scale != textScale else { return }
        textScale = scale
        font = Typography(scale: scale).font(.body)
        applySymbol()
        applyPresentation(presentation, force: true)
    }

    /// Shows the label or only the icon.
    func applyPresentation(_ presentation: CommandBarLayout.Presentation, force: Bool = false) {
        guard force || presentation != self.presentation else { return }
        self.presentation = presentation
        if presentation == .iconAndLabel {
            title = labelText
            imagePosition = .imageLeading
        } else {
            title = ""
            imagePosition = .imageOnly
        }
        needsDisplay = true
        invalidateIntrinsicContentSize()
    }

    /// The width of the button in a presentation.
    func width(for presentation: CommandBarLayout.Presentation) -> CGFloat {
        let chevron = menuPartWidth
        guard presentation == .iconAndLabel, !labelText.isEmpty else { return max(buttonHeight, scaledSymbolPointSize + 10 + chevron) + (hasChevron ? 2 : 0) }
        let font = self.font ?? Typography(scale: textScale).font(.body)
        let textWidth = ceil((labelText as NSString).size(withAttributes: [.font: font]).width)
        return Self.padding + scaledSymbolPointSize + 6 + textWidth + Self.padding + chevron
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        if isPressed {
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
            ChromeTheme.tabSelectedFill.setFill()
            shape.fill()
        }
        super.draw(dirtyRect)
        guard hasChevron else { return }
        drawChevron()
    }

    /// The ▾ glyph's rect.
    var chevronRect: NSRect {
        let size = Self.chevronImage.size
        let isRTL = userInterfaceLayoutDirection == .rightToLeft
        let x = isRTL ? 4 : bounds.maxX - Self.chevronWidth + (Self.chevronWidth - size.width) / 2 - 3
        return NSRect(x: x, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }

    /// The divider between a split button's main part and its ▾ part (nil for other buttons): at
    /// the leading edge of the ▾ part, with a gap to the label and to the ▾.
    var splitDividerRect: NSRect? {
        guard behavior == .split else { return nil }
        let isRTL = userInterfaceLayoutDirection == .rightToLeft
        let x = isRTL ? menuPartWidth - 2 : bounds.maxX - menuPartWidth + 1
        return NSRect(x: x, y: 7, width: 1, height: max(bounds.height - 14, 0))
    }

    private static var chevronImage: NSImage { SymbolCatalog.image("chevron.down", pointSize: 8, weight: .semibold) }

    private func drawChevron() {
        let image = Self.chevronImage
        let size = image.size
        let color = isEnabled ? NSColor.secondaryLabelColor : NSColor.tertiaryLabelColor
        let tinted = NSImage(size: size, flipped: false) { drawRect in
            image.draw(in: drawRect)
            color.set()
            drawRect.fill(using: .sourceIn)
            return true
        }
        tinted.draw(in: chevronRect)
        if let splitDividerRect {
            NSColor.separatorColor.setFill()
            splitDividerRect.fill()
        }
    }

    // MARK: Hit parts

    /// Whether a point (view coordinates) is on the ▾ part of a split button.
    func isOnMenuPart(_ point: NSPoint) -> Bool {
        guard behavior == .split else { return behavior == .pullDown }
        let isRTL = userInterfaceLayoutDirection == .rightToLeft
        return isRTL ? point.x <= menuPartWidth + 2 : point.x >= bounds.maxX - menuPartWidth - 2
    }

    // MARK: Events

    @objc private func clicked(_ sender: Any?) {
        switch behavior {
        case .pullDown: menuAction?()
        case .toggle:
            // AppKit flipped the state; the model decides it (the tracker restores it).
            state = isPressed ? .on : .off
            primaryAction?(CommandModifiers.ofCurrentEvent)
        case .action, .split: primaryAction?(CommandModifiers.ofCurrentEvent)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        let point = convert(event.locationInWindow, from: nil)
        if behavior == .pullDown || (behavior == .split && isOnMenuPart(point)) {
            highlight(true)
            menuAction?()
            highlight(false)
            return
        }
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        if behavior == .split, isEnabled {
            menuAction?()
            return
        }
        contextMenuAction?(event)
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.chromeRelevant
        if ChromeKeyCode.opensContextMenu(event) {
            keyboardMenuAction?(self)
            return
        }
        switch event.keyCode {
        case ChromeKeyCode.space, ChromeKeyCode.returnKey, ChromeKeyCode.enter:
            guard isEnabled else { return }
            if behavior == .pullDown { menuAction?() } else { primaryAction?(CommandModifiers(flags)) }
        case ChromeKeyCode.downArrow:
            if behavior == .pullDown || behavior == .split, isEnabled { menuAction?() } else { super.keyDown(with: event) }
        case ChromeKeyCode.leftArrow:
            focusNeighbour?(self, userInterfaceLayoutDirection == .rightToLeft ? .next : .previous)
        case ChromeKeyCode.rightArrow:
            focusNeighbour?(self, userInterfaceLayoutDirection == .rightToLeft ? .previous : .next)
        case ChromeKeyCode.home:
            focusNeighbour?(self, .first)
        case ChromeKeyCode.end:
            focusNeighbour?(self, .last)
        default:
            super.keyDown(with: event)
        }
    }

    // MARK: Accessibility

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        if behavior == .pullDown { menuAction?() } else { primaryAction?([]) }
        return true
    }

    /// VoiceOver's Show Menu: the ▾ menu of a pull-down or split button, else the bar's
    /// context menu at the button.
    override func accessibilityPerformShowMenu() -> Bool {
        if behavior == .pullDown || behavior == .split, isEnabled {
            menuAction?()
            return true
        }
        guard let keyboardMenuAction else { return false }
        keyboardMenuAction(self)
        return true
    }
}
