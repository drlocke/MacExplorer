import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The non-blocking banner of the active tab under the address bar (NAV-084, NAV-152): "“A” no
/// longer exists.", "“X” was deleted." It floats at the top of the content area, centred, on a
/// popover surface with an info symbol, the text, the banner's buttons (a choice such as TAB-072's
/// [Reopen Windows] [Ignore]) and a close button, and never takes the keyboard focus from the
/// item list. The tab closes informational banners after `TabModel.bannerDuration`; banners with
/// buttons stay until one is chosen (`TabModel.performBannerAction`); the close button (and ⎋
/// while a button of the banner has focus) closes it at once. VoiceOver announces the text when
/// a banner appears (A11Y-G023).
@MainActor
final class NavigationBannerView: NSView {
    /// What the banner shows.
    struct Content: Hashable {
        /// A button of the banner.
        struct Action: Hashable {
            /// The identity reported to ``NavigationBannerView/onAction``.
            var id: String
            /// The title ("Reopen Windows").
            var title: String
            /// Whether it is the emphasized choice.
            var isDefault: Bool

            /// An action.
            init(id: String, title: String, isDefault: Bool = false) {
                self.id = id
                self.title = title
                self.isDefault = isDefault
            }
        }

        /// The identity of the tab's banner (a new identity is a new banner).
        var id: UUID
        /// The text.
        var text: String
        /// The buttons in reading order (none for informational banners).
        var actions: [Action]

        /// The content of a tab's banner.
        init(id: UUID, text: String, actions: [Action] = []) {
            self.id = id
            self.text = text
            self.actions = actions
        }

        /// The content of a tab's informational banner.
        init(_ banner: NavigationBanner, actions: [Action] = []) {
            self.init(id: banner.id, text: banner.text, actions: actions)
        }
    }

    /// The surface behind the content (opaque with Reduce Transparency).
    let surface: GlassSurfaceView
    /// The info symbol.
    let symbolView = NSImageView()
    /// The text.
    let textField = NSTextField(wrappingLabelWithString: "")
    /// The banner's buttons, in reading order.
    private(set) var actionButtons: [NSButton] = []
    /// Closes the banner.
    let closeButton: ChromeIconButton
    /// The content shown, `nil` while hidden.
    private(set) var content: Content?
    /// Called when the close button is pressed.
    var onClose: (() -> Void)?
    /// Called with the identity of a pressed banner button.
    var onAction: ((String) -> Void)?
    /// The accessibility environment (Increase Contrast, Reduce Motion).
    var environment: AccessibilityEnvironment? {
        didSet { surface.environment = environment }
    }

    /// The corner radius of the surface.
    static let cornerRadius: CGFloat = 10
    /// The padding around the content.
    static let padding: CGFloat = 10
    /// The distance from the top edge of the content area.
    static let topMargin: CGFloat = 8
    /// The widest banner without buttons.
    static let maximumWidth: CGFloat = 560
    /// The widest banner with buttons.
    static let maximumWidthWithActions: CGFloat = 680
    /// The margin to the content area's side edges.
    static let sideMargin: CGFloat = 16
    /// The most text lines.
    static let maximumLines = 3
    private static let spacing: CGFloat = 8

    /// The app's text scale the banner is drawn at (A11Y-G081): its text, its buttons, the info
    /// symbol and the close button grow with it.
    private(set) var textScale: Double = 1
    /// The info symbol's edge at the text scale (16 pt at 100 %).
    private var symbolSize: CGFloat { (16 * CGFloat(textScale)).rounded() }
    /// The close button's edge at the text scale (20 pt at 100 %, the minimum target).
    private var closeSize: CGFloat { max(Metrics.minimumHitTarget, (20 * CGFloat(textScale)).rounded()) }
    /// The title size of the banner's buttons (the secondary size, 11 pt at 100 %).
    private var buttonFontSize: CGFloat { ScaledButtonMetrics.fontSize(base: Typography(scale: 1).pointSize(.secondary), textScale: textScale) }

    init(environment: AccessibilityEnvironment?) {
        surface = GlassSurfaceView(material: .popover, environment: environment)
        closeButton = ChromeIconButton(symbolName: "xmark", label: AccessibleControlLabel(label: loc("navigation.banner.close")))
        self.environment = environment
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        surface.cornerRadius = Self.cornerRadius
        addSubview(surface)
        symbolView.contentTintColor = .secondaryLabelColor
        symbolView.setAccessibilityElement(false)
        addSubview(symbolView)
        textField.textColor = .labelColor
        textField.maximumNumberOfLines = Self.maximumLines
        // Word wrapping (a truncating line break mode would keep the text on one line); the
        // last visible line ends with "…".
        textField.lineBreakMode = .byWordWrapping
        textField.cell?.truncatesLastVisibleLine = true
        textField.setAccessibilityElement(false)
        addSubview(textField)
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(closeClicked(_:))
        closeButton.onOtherKey = { [weak self] event in self?.handleEscape(event) ?? false }
        addSubview(closeButton)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityIdentifier("navigationBanner")
        applyScaledContent()
    }

    /// Applies the app's text size live (A11Y-G081): the text, the buttons and the symbols take
    /// the scaled sizes; the window places the banner again with its new ``preferredSize(forAreaWidth:)``.
    func applyTextScale(_ scale: Double) {
        let scale = TextScale.clamped(scale)
        guard scale != textScale else { return }
        textScale = scale
        applyScaledContent()
        needsLayout = true
    }

    private func applyScaledContent() {
        textField.font = Typography(scale: textScale).font(.body)
        symbolView.image = SymbolCatalog.image("info.circle", pointSize: (14 * CGFloat(textScale)).rounded())
        closeButton.image = SymbolCatalog.image("xmark", accessibilityDescription: closeButton.controlLabel.label, pointSize: (10 * CGFloat(textScale)).rounded(),
                                                weight: .semibold)
        closeButton.minimumHitTarget = closeSize
        for button in actionButtons { applyButtonScale(button) }
    }

    /// A push button keeps the height of its control size: the size grows with the scaled title.
    private func applyButtonScale(_ button: NSButton) {
        let size = buttonFontSize
        button.font = NSFont.systemFont(ofSize: size)
        button.controlSize = ScaledButtonMetrics.appKitControlSize(fontSize: size)
        button.invalidateIntrinsicContentSize()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// Shows a banner, or hides the view for `nil`.
    func show(_ content: Content?) {
        guard content != self.content else { return }
        let previous = self.content
        self.content = content
        guard let content else {
            setVisible(false)
            return
        }
        textField.stringValue = content.text
        setAccessibilityLabel(content.text)
        if previous?.actions != content.actions { rebuildActionButtons(content.actions) }
        applyFrameStyle()
        needsLayout = true
        if previous?.id != content.id { setVisible(true) }
    }

    private func rebuildActionButtons(_ actions: [Content.Action]) {
        for button in actionButtons { button.removeFromSuperview() }
        actionButtons = actions.enumerated().map { index, action in
            let button = BannerActionButton(title: action.title, target: self, action: #selector(actionClicked(_:)))
            button.bezelStyle = .push
            applyButtonScale(button)
            button.tag = index
            // The preferred choice is tinted, the alternatives stay neutral (macOS 26).
            button.tintProminence = action.isDefault ? .primary : .secondary
            button.onEscape = { [weak self] in self?.closeClicked(nil) }
            button.setAccessibilityIdentifier("navigationBanner.action.\(action.id)")
            addSubview(button)
            return button
        }
    }

    /// The width of the buttons and their gaps.
    private var actionsWidth: CGFloat {
        guard !actionButtons.isEmpty else { return 0 }
        return actionButtons.map { ceil($0.intrinsicContentSize.width) }.reduce(0, +) + CGFloat(actionButtons.count) * Self.spacing
    }

    /// The size for a content area width: the text on one line when it fits, at most
    /// ``maximumWidth`` (``maximumWidthWithActions``) wide and ``maximumLines`` lines high.
    func preferredSize(forAreaWidth areaWidth: CGFloat) -> NSSize {
        let limit = actionButtons.isEmpty ? Self.maximumWidth : Self.maximumWidthWithActions
        let available = max(min(limit, areaWidth - 2 * Self.sideMargin), 120)
        let chrome = 2 * Self.padding + symbolSize + closeSize + 2 * Self.spacing + actionsWidth
        let textWidth = max(available - chrome, 60)
        let font = textField.font ?? Typography().font(.body)
        let single = ceil((textField.stringValue as NSString).size(withAttributes: [.font: font]).width) + 4
        let width = min(single, textWidth)
        let textHeight = min(textHeight(forWidth: width), ceil(font.boundingRectForFont.height * CGFloat(Self.maximumLines)) + 2)
        let buttonHeight = actionButtons.map { ceil($0.intrinsicContentSize.height) }.max() ?? 0
        return NSSize(width: ceil(width + chrome), height: ceil(max(textHeight, closeSize, buttonHeight) + 2 * Self.padding))
    }

    private func textHeight(forWidth width: CGFloat) -> CGFloat {
        ceil(textField.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height ?? 17)
    }

    /// The card edge: a hairline (1 pt with Increase Contrast) and a soft shadow, so the banner
    /// stands out from the content in both appearances.
    private func applyFrameStyle() {
        guard let layer else { return }
        let increasesContrast = environment?.increasesContrast == true
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.borderColor = (increasesContrast ? NSColor.labelColor.withAlphaComponent(0.5) : NSColor.separatorColor).cgColor
            layer.shadowColor = NSColor.shadowColor.cgColor
        }
        layer.borderWidth = increasesContrast ? 1 : 0.5
        layer.cornerRadius = Self.cornerRadius
        layer.masksToBounds = false
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 8
        layer.shadowOffset = .zero
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyFrameStyle()
    }

    override func layout() {
        super.layout()
        surface.frame = bounds
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: Self.cornerRadius, cornerHeight: Self.cornerRadius, transform: nil)
        let isRTL = userInterfaceLayoutDirection == .rightToLeft
        func mirrored(_ rect: NSRect) -> NSRect {
            isRTL ? NSRect(x: bounds.width - rect.maxX, y: rect.minY, width: rect.width, height: rect.height) : rect
        }
        let symbolSize = self.symbolSize
        let closeSize = self.closeSize
        symbolView.frame = mirrored(NSRect(x: Self.padding, y: (bounds.height - symbolSize) / 2, width: symbolSize, height: symbolSize))
        var trailing = bounds.width - Self.padding - closeSize
        closeButton.frame = mirrored(NSRect(x: trailing, y: (bounds.height - closeSize) / 2, width: closeSize, height: closeSize))
        for button in actionButtons.reversed() {
            let size = button.intrinsicContentSize
            trailing -= Self.spacing + ceil(size.width)
            button.frame = mirrored(NSRect(x: trailing, y: ((bounds.height - size.height) / 2).rounded(), width: ceil(size.width), height: size.height))
        }
        let textX = Self.padding + symbolSize + Self.spacing
        let textWidth = max(trailing - Self.spacing - textX, 0)
        let textHeight = min(textHeight(forWidth: textWidth), bounds.height - 2 * Self.padding)
        textField.frame = mirrored(NSRect(x: textX, y: (bounds.height - textHeight) / 2, width: textWidth, height: textHeight))
    }

    private func setVisible(_ visible: Bool) {
        let animates = window != nil && environment?.reducesMotion != true
        guard animates else {
            alphaValue = 1
            isHidden = !visible
            return
        }
        if visible {
            alphaValue = 0
            isHidden = false
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            animator().alphaValue = visible ? 1 : 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.content == nil || visible else { return }
                self.isHidden = !visible
                self.alphaValue = 1
            }
        }
    }

    private func handleEscape(_ event: NSEvent) -> Bool {
        guard event.keyCode == ChromeKeyCode.escape else { return false }
        closeClicked(nil)
        return true
    }

    @objc private func closeClicked(_ sender: Any?) {
        onClose?()
    }

    @objc private func actionClicked(_ sender: NSButton) {
        guard let actions = content?.actions, actions.indices.contains(sender.tag) else { return }
        onAction?(actions[sender.tag].id)
    }

    /// Presses a banner button (tests and VoiceOver).
    func performAction(_ id: String) {
        guard let index = content?.actions.firstIndex(where: { $0.id == id }), actionButtons.indices.contains(index) else { return }
        actionClicked(actionButtons[index])
    }

    override func accessibilityChildren() -> [Any]? {
        isHidden ? [] : actionButtons + [closeButton]
    }
}

/// A button of the banner: ⎋ while it has focus closes the banner.
@MainActor
final class BannerActionButton: NSButton {
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
