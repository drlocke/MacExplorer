import AppKit
import ExplorerDesign
import Foundation

/// A large choice button with a symbol, a main text and a secondary line (the three choices of
/// "Replace or Skip Files", OPS-059; Windows command links with Mac presentation).
///
/// It is a real `NSButton` (VoiceOver role button, Space activates it with Keyboard navigation,
/// key equivalents such as ⌘R work), labelled with the main text and helped by the secondary
/// text (A11Y-G013).
public final class CommandLinkButton: NSButton {
    /// The main text (it wraps: at large text sizes a long choice takes two lines instead of
    /// being cut off, A11Y-G083).
    public let titleLabel = NSTextField(wrappingLabelWithString: "")
    /// The secondary line.
    public let detailLabel = NSTextField(wrappingLabelWithString: "")
    /// The symbol.
    public let symbolView = NSImageView()
    private var isHovered = false
    private var tracking: NSTrackingArea?
    private let environment: AccessibilityEnvironment?

    /// The horizontal space the symbol column and the margins take from the texts.
    static let textInset: CGFloat = 10 + 24 + 10 + 10

    /// A button with `title`, an optional secondary line and an SF Symbol; `width` is the
    /// button's width, the texts wrap inside it.
    public init(title: String, detail: String?, symbolName: String, help: String?, environment: AccessibilityEnvironment?, width: CGFloat? = nil) {
        self.environment = environment
        super.init(frame: .zero)
        self.title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        imagePosition = .noImage
        wantsLayer = true
        layer?.cornerRadius = 8
        focusRingType = .default
        translatesAutoresizingMaskIntoConstraints = false

        symbolView.image = SymbolCatalog.image(symbolName, accessibilityDescription: nil, pointSize: 20)
        symbolView.contentTintColor = .controlAccentColor
        symbolView.hideFromAccessibility()
        symbolView.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize + 1, weight: .medium)
        titleLabel.hideFromAccessibility()
        detailLabel.stringValue = detail ?? ""
        detailLabel.isHidden = detail?.isEmpty ?? true
        detailLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.hideFromAccessibility()
        if let width { wrapTexts(at: width - Self.textInset) }
        let text = NSStackView(views: [titleLabel, detailLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        text.translatesAutoresizingMaskIntoConstraints = false
        addSubview(symbolView)
        addSubview(text)
        NSLayoutConstraint.activate([
            symbolView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            symbolView.centerYAnchor.constraint(equalTo: centerYAnchor),
            symbolView.widthAnchor.constraint(equalToConstant: 24),
            symbolView.heightAnchor.constraint(equalToConstant: 24),
            text.leadingAnchor.constraint(equalTo: symbolView.trailingAnchor, constant: 10),
            text.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: DialogMetrics.commandLinkHeight),
            heightAnchor.constraint(greaterThanOrEqualTo: text.heightAnchor, constant: 12),
        ])
        setAccessibleName(title)
        setAccessibilityHelp(help ?? detail)
        toolTip = help ?? detail
        updateBackground()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// The texts wrap at the button's width minus the symbol column.
    private func wrapTexts(at width: CGFloat) {
        let width = max(0, width)
        guard abs(titleLabel.preferredMaxLayoutWidth - width) > 0.5 else { return }
        titleLabel.preferredMaxLayoutWidth = width
        detailLabel.preferredMaxLayoutWidth = width
    }

    public override func layout() {
        if bounds.width > Self.textInset { wrapTexts(at: bounds.width - Self.textInset) }
        super.layout()
    }

    /// The whole button is the click target (labels never take the click).
    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden else { return nil }
        return frame.contains(point) ? self : nil
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    public override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateBackground()
    }

    public override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateBackground()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBackground()
    }

    public override var isHighlighted: Bool {
        didSet { updateBackground() }
    }

    public override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }

    public override var focusRingMaskBounds: NSRect { bounds }

    private func updateBackground() {
        let showsBorder = environment?.increasesContrast == true || environment?.showsButtonBorders == true
        let alwaysFilled = environment?.showsHoverAffordancesPermanently == true
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let fill: NSColor = isHighlighted ? .quaternaryLabelColor : (isHovered || alwaysFilled ? Theme.hoverFill : .clear)
            layer?.backgroundColor = fill.cgColor
            layer?.borderWidth = showsBorder ? 1 : 0
            layer?.borderColor = Theme.buttonBorder.cgColor
        }
    }
}

/// A borderless button drawn as a link ("Sync Desktop and Documents with iCloud…"): link colour,
/// VoiceOver role link with the title as its label, the help as tooltip and hint. Unlike plain
/// borderless buttons it is always in the key view loop (Tab reaches it, Space activates it),
/// because it is often the only way to the setting it names.
public final class LinkButton: NSButton {
    /// A link titled `title` with `help`, sending `action` to `target`.
    public init(title: String, identifier: String, help: String?, target: AnyObject?, action: Selector?) {
        super.init(frame: .zero)
        self.target = target
        self.action = action
        bezelStyle = .inline
        isBordered = false
        setButtonType(.momentaryChange)
        alignment = .left
        focusRingType = .default
        contentTintColor = .linkColor
        setTitle(title)
        toolTip = help
        setAccessibilityRole(.link)
        setAccessibilityHelp(help)
        setAccessibilityIdentifier(identifier)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Changes the title (and the VoiceOver label with it).
    public func setTitle(_ text: String) {
        title = text
        attributedTitle = NSAttributedString(string: text, attributes: [.foregroundColor: NSColor.linkColor, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize)])
        setAccessibleName(text)
    }

    public override var acceptsFirstResponder: Bool { isEnabled }

    public override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }

    /// At least 20 × 20 pt, the minimum hit target (A11Y-G066); the title stays centred.
    public override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: max(size.width, Metrics.minimumHitTarget), height: max(size.height, Metrics.minimumHitTarget))
    }

    public override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

/// A multi-line label whose ranges can be links handled by the app (folder names that open a
/// new tab) instead of `NSWorkspace`.
///
/// Each link is one accessibility element (role link, named with its text, AXPress opens it)
/// whose frame and hit area are at least 20 × 20 pt around the text (A11Y-G066), so a small
/// headline font does not make the link a tiny target; a click inside that area opens the link.
public final class LinkLabel: NSTextView {
    /// Called with the link's URL.
    public var onLink: ((URL) -> Void)?
    private let preferredWidth: CGFloat
    /// The links for assistive apps, with their ranges and targets.
    private var linkElements: [(element: VirtualAccessibilityElement, range: NSRange, url: URL)] = []

    /// A label for `text` with links on `links` (ranges of `text` → URLs).
    public init(text: String, links: [(range: NSRange, url: URL)], font: NSFont, color: NSColor, width: CGFloat) {
        preferredWidth = width
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 16), textContainer: container)
        isEditable = false
        isSelectable = true
        drawsBackground = false
        isRichText = true
        textContainerInset = .zero
        let attributed = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        for link in links where NSMaxRange(link.range) <= attributed.length {
            attributed.addAttribute(.link, value: link.url, range: link.range)
        }
        storage.setAttributedString(attributed)
        linkTextAttributes = [.foregroundColor: NSColor.linkColor, .cursor: NSCursor.pointingHand]
        delegate = self
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityRole(.staticText)
        setAccessibilityValue(text)
        linkElements = links.filter { NSMaxRange($0.range) <= attributed.length }.map { link in
            let range = link.range, url = link.url
            let element = VirtualAccessibilityElement(host: self, role: .link) { [weak self] in self?.hitArea(of: range) ?? .zero }
            element.setAccessibilityLabel((text as NSString).substring(with: range))
            element.setAccessibilityURL(url)
            element.onPress = { [weak self] in
                self?.onLink?(url)
                return self != nil
            }
            return (element, range, url)
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Needed for NSTextView's designated initializer chain.
    public override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        preferredWidth = frameRect.width
        super.init(frame: frameRect, textContainer: container)
    }

    public override var intrinsicContentSize: NSSize {
        guard let layoutManager, let textContainer else { return super.intrinsicContentSize }
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        return NSSize(width: preferredWidth, height: ceil(used.height))
    }

    /// The links for assistive apps (every other text stays the label's value).
    public override func accessibilityChildren() -> [Any]? {
        linkElements.isEmpty ? super.accessibilityChildren() : linkElements.map(\.element)
    }

    /// The hit area of a link in view coordinates: the text of its range, grown to at least
    /// 20 × 20 pt around its centre.
    func hitArea(of range: NSRange) -> NSRect {
        guard let layoutManager, let textContainer else { return .zero }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        let minimum = Metrics.minimumHitTarget
        return rect.insetBy(dx: -max(0, (minimum - rect.width) / 2), dy: -max(0, (minimum - rect.height) / 2))
    }

    /// A click inside a link's hit area opens the link, even next to its text.
    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let link = linkElements.first(where: { hitArea(of: $0.range).contains(point) }) {
            onLink?(link.url)
            return
        }
        super.mouseDown(with: event)
    }

}

extension LinkLabel: NSTextViewDelegate {
    public func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = link as? URL else { return false }
        onLink?(url)
        return true
    }
}

extension NSView {
    /// Names a view for assistive apps (A11Y-G060). AppKit exposes a cell-based control
    /// (buttons, pop-ups, steppers, sliders, segmented controls) through its cell, and a label
    /// set only on the view does not reach the cell: a control that shows no title of its own
    /// (a disclosure triangle, a pop-up that shows its value, a stepper, an icon-only button)
    /// would be unnamed for VoiceOver and Voice Control, and a titled one would be read by its
    /// title instead of the spoken label. The name goes to the view and to its cell.
    func setAccessibleName(_ name: String?) {
        setAccessibilityLabel(name)
        (self as? NSControl)?.cell?.setAccessibilityLabel(name)
    }

    /// Hides a view from assistive apps, a control together with its cell (a label that names
    /// another control, a decorative image, the title next to a disclosure triangle).
    func hideFromAccessibility() {
        setAccessibilityElement(false)
        (self as? NSControl)?.cell?.setAccessibilityElement(false)
    }
}

/// A stepper for assistive apps as one incrementor (A11Y-G044, A11Y-G060, A11Y-G066): named
/// through its cell, at least 20 × 24 pt (the regular control size), and without the two
/// unnamed 12-pt arrow buttons AppKit adds as children — VoiceOver and Voice Control change the
/// value with the incrementor's own increment and decrement actions, ↑ and ↓ change it from the
/// keyboard.
public final class DialogStepper: NSStepper {
    public override class var cellClass: AnyClass? {
        get { DialogStepperCell.self }
        set {}
    }

    /// A regular-size stepper.
    public init() {
        super.init(frame: .zero)
        if !(cell is DialogStepperCell) { cell = DialogStepperCell() }
        controlSize = .regular
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    public override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: max(size.width, Metrics.minimumHitTarget), height: max(size.height, Metrics.minimumHitTarget))
    }
}

/// The cell of a ``DialogStepper``: an incrementor without arrow children.
final class DialogStepperCell: NSStepperCell {
    override func accessibilityChildren() -> [Any]? { [] }
}

/// A check box whose title is truncated with "…" when it is wider than the box and shown whole
/// as the tooltip then (A11Y-G083, MAC-G088: Choose Details' "Anzahl ausgeblendeter Folien" at
/// 225 %, the column headers of File Conflicts). Set `lineBreakMode` to the truncation wanted.
public final class TruncatingCheckbox: NSButton {
    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateTruncationToolTip()
    }

    public override var title: String {
        didSet { updateTruncationToolTip() }
    }

    public override var font: NSFont? {
        didSet { updateTruncationToolTip() }
    }

    /// Whether the title is cut off at the current width.
    public var isTruncated: Bool {
        guard let cell, bounds.width > 0 else { return false }
        return cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: .greatestFiniteMagnitude, height: bounds.height)).width > bounds.width + 1
    }

    private func updateTruncationToolTip() {
        let tip = isTruncated ? title : nil
        if toolTip != tip { toolTip = tip }
    }
}
