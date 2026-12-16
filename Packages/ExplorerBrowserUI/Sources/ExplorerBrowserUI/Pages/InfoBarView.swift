import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// One button of an ``InfoBarView``.
struct InfoBarAction {
    /// The title ("Open Privacy Settings…").
    var title: String
    /// A link-styled button (underlined accent text) instead of a push button.
    var isLink = false
    /// The accessibility label when it must name more than the title ("Share screen of “Mini”").
    var accessibilityLabel: String?
    /// The tooltip (disabled buttons explain why).
    var toolTip: String?
    /// Whether the button can be pressed.
    var isEnabled = true
    /// The action.
    var handler: @MainActor () -> Void
}

/// What an ``InfoBarView`` shows.
struct InfoBarContent {
    /// The look of the bar.
    enum Style: Equatable {
        /// A notice (accent tint): the non-indexed search notice, the library header.
        case notice
        /// A warning (yellow tint): Local Network access is off (DEV-042).
        case warning
        /// A plain strip in the content background (page headers, footers).
        case plain
    }

    /// The identity (the bar is reused while it stays).
    var id: String
    /// The look.
    var style: Style
    /// The leading SF Symbol.
    var symbolName: String?
    /// The text (wraps to at most two lines beside the buttons, four when it has the bar's
    /// width; the rest is in the tooltip).
    var text: String
    /// A secondary line under the text.
    var detail: String?
    /// The trailing buttons in order.
    var actions: [InfoBarAction] = []
    /// A click anywhere on the text performs this (the DEV-042 banner opens System Settings).
    var textAction: (@MainActor () -> Void)?
    /// The bar can be dismissed with its close button.
    var isDismissible = false
    /// Called when the close button is pressed.
    var onDismiss: (@MainActor () -> Void)?
}

/// A slim bar above (or below) the items of a location (DEV-042 InfoBar, SRCH-022 SearchInfoBar,
/// DEVICES-G8 footer, the library and device headers): a symbol, one or two lines of text and
/// push or link buttons, in native macOS style with semantic colours (Dark Mode, Increase
/// Contrast draws a border). The bar is one accessibility group labelled by its text; the
/// buttons are its children, reachable with Tab when Keyboard navigation is on.
///
/// The buttons sit beside the text while the text fits there in two lines; otherwise (a narrow
/// window, a long text, a large text size) they move below the text and wrap into as many rows
/// as they need, like the WinUI InfoBar, so neither the text nor a button is ever squeezed or
/// cut (A11Y-G083). Push buttons take the control size that holds their scaled titles
/// (``ButtonTextFitting``) and the symbol grows with the text.
@MainActor
final class InfoBarView: NSView {
    /// The content shown.
    private(set) var content: InfoBarContent
    private let iconView = NSImageView()
    /// The text label.
    let textLabel = NSTextField(wrappingLabelWithString: "")
    /// The detail label.
    let detailLabel = NSTextField(wrappingLabelWithString: "")
    private(set) var buttons: [NSButton] = []
    private(set) var closeButton: AccessibleButton?
    private var handlers: [@MainActor () -> Void] = []
    private var palette = Theme.Palette()
    /// The typography of the text scale.
    var typography = Typography() {
        didSet { if typography != oldValue { applyFonts() } }
    }

    /// The horizontal padding of the contents.
    static let horizontalPadding: CGFloat = 12
    /// The vertical padding.
    static let verticalPadding: CGFloat = 7
    /// The most lines of the text beside the buttons.
    static let maximumInlineTextLines = 2
    /// The most lines of the text when it has the bar's width (buttons below it, or none).
    static let maximumFullWidthTextLines = 4
    /// The most lines of the detail text (the rest is in the tooltip).
    static let maximumDetailLines = 8
    /// The narrowest the text may get beside the buttons at 100 % (it grows with the text size).
    static let minimumInlineTextWidth: CGFloat = 120
    /// The space between buttons, between the text and the buttons and between button rows.
    static let buttonSpacing: CGFloat = 8
    /// The space between button rows and between the text and the first row.
    static let rowSpacing: CGFloat = 6
    /// The design control size of the push buttons (at 100 %).
    static let buttonDesignSize: NSControl.ControlSize = .small

    init(content: InfoBarContent) {
        self.content = content
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: 36))
        iconView.imageScaling = .scaleProportionallyDown
        iconView.setAccessibilityElement(false)
        // Word wrapping with a truncated last line (a truncating break mode would keep it on one line).
        textLabel.maximumNumberOfLines = Self.maximumInlineTextLines
        textLabel.lineBreakMode = .byWordWrapping
        textLabel.cell?.truncatesLastVisibleLine = true
        textLabel.isSelectable = false
        textLabel.setAccessibilityElement(false)
        detailLabel.maximumNumberOfLines = Self.maximumDetailLines
        detailLabel.lineBreakMode = .byWordWrapping
        detailLabel.cell?.truncatesLastVisibleLine = true
        detailLabel.isSelectable = false
        detailLabel.setAccessibilityElement(false)
        addSubview(iconView)
        addSubview(textLabel)
        addSubview(detailLabel)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        apply(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    /// Shows new content. The view stays; so do its buttons while the actions keep their kinds,
    /// so a focused button keeps the keyboard focus when the bar is refreshed.
    func apply(_ content: InfoBarContent) {
        self.content = content
        iconView.isHidden = content.symbolName == nil
        iconView.contentTintColor = content.style == .warning ? NSColor.systemOrange : NSColor.secondaryLabelColor
        textLabel.stringValue = content.text
        textLabel.toolTip = content.text
        detailLabel.stringValue = content.detail ?? ""
        detailLabel.toolTip = content.detail
        detailLabel.isHidden = content.detail == nil
        let reusable = buttons.count == content.actions.count && zip(buttons, content.actions).allSatisfy { $0.isBordered != $1.isLink }
        if !reusable {
            for button in buttons { button.removeFromSuperview() }
            buttons = content.actions.enumerated().map { index, action in
                let button = NSButton(title: action.title, target: self, action: #selector(buttonPressed(_:)))
                button.tag = index
                if action.isLink {
                    button.isBordered = false
                } else {
                    button.bezelStyle = .push
                    button.controlSize = Self.buttonDesignSize
                }
                // A button wider than the bar ends with "…" instead of being cut.
                button.cell?.lineBreakMode = .byTruncatingTail
                addSubview(button)
                return button
            }
        }
        for (button, action) in zip(buttons, content.actions) {
            if !action.isLink, button.title != action.title { button.title = action.title }
            button.isEnabled = action.isEnabled
            button.toolTip = action.toolTip
            button.setAccessibilityLabel(action.accessibilityLabel ?? action.title)
        }
        handlers = content.actions.map(\.handler)
        if content.isDismissible {
            if closeButton == nil {
                let button = AccessibleButton(symbolName: SymbolCatalog.Glyph.close.name, label: AccessibleControlLabel(label: loc("infoBar.close")),
                                              target: self, action: #selector(closePressed(_:)))
                button.isBordered = false
                addSubview(button)
                closeButton = button
            }
        } else {
            closeButton?.removeFromSuperview()
            closeButton = nil
        }
        setAccessibilityLabel(([content.text] + (content.detail.map { [$0] } ?? [])).joined(separator: ". "))
        applyFonts()
        applyColors()
        needsDisplay = true
    }

    /// Applies the Increase Contrast and text-contrast rules.
    func apply(palette: Theme.Palette) {
        guard palette != self.palette else { return }
        self.palette = palette
        applyColors()
        needsDisplay = true
    }

    /// The point size of the leading symbol: it grows with the text (14 pt at 100 %).
    var symbolPointSize: CGFloat { (typography.pointSize(.body) * 14 / Typography.bodySize).rounded() }

    /// The edge of the symbol's frame.
    private var iconSide: CGFloat { max(18, symbolPointSize + 4) }

    private func applyFonts() {
        iconView.image = content.symbolName.map { SymbolCatalog.image($0, pointSize: symbolPointSize, weight: .regular) }
        textLabel.font = typography.font(.body)
        detailLabel.font = typography.font(.secondary)
        let buttonFont = typography.font(.secondary)
        for (index, button) in buttons.enumerated() where content.actions.indices.contains(index) {
            let action = content.actions[index]
            if action.isLink {
                button.attributedTitle = NSAttributedString(string: action.title, attributes: [
                    .foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue, .font: buttonFont,
                ])
                button.font = buttonFont
            } else {
                ButtonTextFitting.fit(button, font: buttonFont, designSize: Self.buttonDesignSize)
            }
            button.invalidateIntrinsicContentSize()
        }
        needsLayout = true
        invalidateIntrinsicContentSize()
    }

    private func applyColors() {
        textLabel.textColor = Theme.primaryText
        detailLabel.textColor = palette.secondaryText
    }

    // MARK: Actions

    @objc private func buttonPressed(_ sender: NSButton) {
        guard handlers.indices.contains(sender.tag) else { return }
        handlers[sender.tag]()
    }

    @objc private func closePressed(_ sender: Any?) {
        content.onDismiss?()
    }

    override func mouseDown(with event: NSEvent) {
        guard let action = content.textAction else { return super.mouseDown(with: event) }
        let point = convert(event.locationInWindow, from: nil)
        if textLabel.frame.insetBy(dx: -4, dy: -4).contains(point) || iconView.frame.contains(point) { action() }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if content.textAction != nil { addCursorRect(textLabel.frame, cursor: .pointingHand) }
    }

    override func accessibilityPerformPress() -> Bool {
        guard let action = content.textAction else { return false }
        action()
        return true
    }

    // MARK: Layout

    /// Where the parts of the bar go at a width; ``preferredHeight(forWidth:)`` and ``layout()``
    /// share it.
    struct Arrangement: Equatable {
        /// The buttons are below the text instead of beside it.
        var isStacked: Bool
        /// The frames, in the bar's flipped coordinates.
        var icon: NSRect
        var text: NSRect
        var detail: NSRect
        var buttons: [NSRect]
        var close: NSRect?
        /// The height the bar needs.
        var height: CGFloat
    }

    /// The height the bar needs at a width.
    func preferredHeight(forWidth width: CGFloat) -> CGFloat {
        arrangement(forWidth: width).height
    }

    /// Whether the buttons are below the text at the bar's current width.
    var isStacked: Bool { arrangement(forWidth: bounds.width).isStacked }

    /// The sizes of the buttons (rounded up).
    private var buttonSizes: [NSSize] {
        buttons.map { NSSize(width: ceil($0.intrinsicContentSize.width), height: ceil($0.intrinsicContentSize.height)) }
    }

    private var lineHeight: CGFloat { ceil(Typography.lineHeight(of: textLabel.font ?? typography.font(.body))) }

    /// The height of the text at a width (at most `lines` lines) and whether it fits in them.
    private func textHeight(forWidth width: CGFloat, lines: Int) -> (height: CGFloat, fits: Bool) {
        let full = Self.wrappedHeight(of: content.text, font: textLabel.font ?? typography.font(.body), width: width)
        let limit = lineHeight * CGFloat(lines)
        return (min(full, limit), full <= limit + 0.5)
    }

    /// The height of the detail text at a width (at most ``maximumDetailLines`` lines).
    private func detailHeight(forWidth width: CGFloat) -> CGFloat {
        guard let detail = content.detail else { return 0 }
        let font = detailLabel.font ?? typography.font(.secondary)
        let full = Self.wrappedHeight(of: detail, font: font, width: width)
        return min(full, ceil(Typography.lineHeight(of: font)) * CGFloat(Self.maximumDetailLines))
    }

    /// The height of `text` wrapped into a width, with every line (the labels' own cells stop at
    /// their maximum number of lines, so they cannot say whether the text fits).
    static func wrappedHeight(of text: String, font: NSFont, width: CGFloat) -> CGFloat {
        let cell = NSTextFieldCell(textCell: text)
        cell.font = font
        cell.wraps = true
        cell.lineBreakMode = .byWordWrapping
        return ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: max(1, width), height: 100_000)).height)
    }

    private var textX: CGFloat {
        content.symbolName == nil ? Self.horizontalPadding : Self.horizontalPadding + iconSide + 8
    }

    private var closeWidth: CGFloat { closeButton == nil ? 0 : Metrics.minimumHitTarget + 4 }

    /// The arrangement at a width and (for ``layout()``) the bar's actual height, which centres
    /// the contents of a one-row bar vertically.
    func arrangement(forWidth width: CGFloat, height actualHeight: CGFloat? = nil) -> Arrangement {
        let padding = Self.horizontalPadding
        let sizes = buttonSizes
        let buttonsWidth = sizes.reduce(CGFloat(0)) { $0 + $1.width + Self.buttonSpacing }
        let inlineTextWidth = width - textX - padding - closeWidth - buttonsWidth - 4
        let minimumTextWidth = Self.minimumInlineTextWidth * max(1, CGFloat(typography.scale))
        let inlineText = textHeight(forWidth: max(40, inlineTextWidth), lines: Self.maximumInlineTextLines)
        let isStacked = !buttons.isEmpty && (inlineTextWidth < minimumTextWidth || !inlineText.fits)
        let side = iconSide
        let hitTarget = Metrics.minimumHitTarget
        if !isStacked {
            let textWidth = max(40, inlineTextWidth)
            let lines = buttons.isEmpty ? Self.maximumFullWidthTextLines : Self.maximumInlineTextLines
            let text = buttons.isEmpty ? textHeight(forWidth: textWidth, lines: lines).height : inlineText.height
            let detail = detailHeight(forWidth: textWidth)
            let buttonHeight = sizes.map(\.height).max() ?? 0
            let needed = max(32, max(text + detail, buttonHeight, side) + 2 * Self.verticalPadding).rounded(.up)
            let height = max(needed, actualHeight ?? 0)
            var trailing = width - padding
            var close: NSRect?
            if closeButton != nil {
                close = NSRect(x: trailing - hitTarget, y: ((height - hitTarget) / 2).rounded(), width: hitTarget, height: hitTarget)
                trailing -= closeWidth
            }
            var frames: [NSRect] = []
            for size in sizes.reversed() {
                let frame = NSRect(x: trailing - size.width, y: ((height - size.height) / 2).rounded(), width: size.width, height: size.height)
                frames.insert(frame, at: 0)
                trailing = frame.minX - Self.buttonSpacing
            }
            let top = ((height - text - detail) / 2).rounded()
            let textFrame = NSRect(x: textX, y: top, width: textWidth, height: text)
            return Arrangement(isStacked: false, icon: NSRect(x: padding, y: ((height - side) / 2).rounded(), width: side, height: side),
                               text: textFrame, detail: NSRect(x: textX, y: textFrame.maxY, width: textWidth, height: detail),
                               buttons: frames, close: close, height: height)
        }
        // Stacked: the text has the bar's width, the buttons follow in rows below it.
        let textWidth = max(40, width - textX - padding - closeWidth)
        let text = textHeight(forWidth: textWidth, lines: Self.maximumFullWidthTextLines).height
        let detail = detailHeight(forWidth: textWidth)
        let top = Self.verticalPadding
        let textFrame = NSRect(x: textX, y: top, width: textWidth, height: text)
        let detailFrame = NSRect(x: textX, y: textFrame.maxY, width: textWidth, height: detail)
        let rowStart = textX
        let rowEnd = width - padding
        var frames: [NSRect] = []
        var x = rowStart
        var y = detailFrame.maxY + Self.rowSpacing
        var rowHeight: CGFloat = 0
        var row: [Int] = []
        func finishRow() {
            // Buttons of one row share its centre line.
            for index in row { frames[index].origin.y = (y + (rowHeight - frames[index].height) / 2).rounded() }
            y += rowHeight + Self.rowSpacing
            x = rowStart
            rowHeight = 0
            row = []
        }
        for size in sizes {
            let buttonWidth = min(size.width, rowEnd - rowStart)
            if !row.isEmpty, x + buttonWidth > rowEnd { finishRow() }
            frames.append(NSRect(x: x, y: y, width: buttonWidth, height: size.height))
            row.append(frames.count - 1)
            rowHeight = max(rowHeight, size.height)
            x += buttonWidth + Self.buttonSpacing
        }
        if !row.isEmpty { finishRow() }
        let height = max(32, (y - Self.rowSpacing + Self.verticalPadding).rounded(.up), actualHeight ?? 0)
        let firstLine = min(lineHeight, text)
        let icon = NSRect(x: padding, y: max(2, (top + (firstLine - side) / 2).rounded()), width: side, height: side)
        let close = closeButton == nil ? nil : NSRect(x: width - padding - hitTarget, y: max(2, (top + (firstLine - hitTarget) / 2).rounded()),
                                                      width: hitTarget, height: hitTarget)
        return Arrangement(isStacked: true, icon: icon, text: textFrame, detail: detailFrame, buttons: frames, close: close, height: height)
    }

    override func layout() {
        super.layout()
        let arrangement = arrangement(forWidth: bounds.width, height: bounds.height)
        iconView.frame = arrangement.icon
        textLabel.maximumNumberOfLines = arrangement.isStacked || buttons.isEmpty ? Self.maximumFullWidthTextLines : Self.maximumInlineTextLines
        textLabel.frame = arrangement.text
        detailLabel.frame = arrangement.detail
        for (button, frame) in zip(buttons, arrangement.buttons) { button.frame = frame }
        if let closeButton, let frame = arrangement.close { closeButton.frame = frame }
        window?.invalidateCursorRects(for: self)
    }

    override func draw(_ dirtyRect: NSRect) {
        let fill: NSColor = switch content.style {
        case .notice: NSColor.controlAccentColor.withAlphaComponent(0.10)
        case .warning: NSColor.systemYellow.withAlphaComponent(0.18)
        case .plain: Theme.contentBackground
        }
        Theme.contentBackground.setFill()
        bounds.fill()
        fill.setFill()
        bounds.fill()
        palette.separator.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
        if palette.increasesContrast {
            Theme.buttonBorder.setStroke()
            let border = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
            border.lineWidth = 1
            border.stroke()
        }
    }

    override func accessibilityChildren() -> [Any]? {
        var children: [Any] = buttons
        if let closeButton { children.append(closeButton) }
        return children
    }
}
