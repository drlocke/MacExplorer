import AppKit
import Foundation

/// The empty, loading and error states of an item area (VIEW-200, VIEW-201, VIEW-202, VIEW-206):
/// a short text in secondary colour near the top centre, an optional symbol, a spinner while
/// loading, and optional buttons ("Clear All Filters", "Try Again", "Properties").
///
/// The owner (BrowserUI) supplies the texts; the view only lays them out. It is a static-text
/// accessibility element whose label is the title (VoiceOver reads it as the list's content),
/// and every button is a standard, keyboard-reachable push button; stacked buttons share the
/// widest button's width. Text follows ``Typography`` and wraps instead of clipping at large
/// text sizes, the text column widens with the text size, and the buttons take the control size
/// that holds their scaled titles (``ButtonTextFitting``, A11Y-G083). A text-size or contrast
/// change restyles the view in place, so a focused button keeps the keyboard focus (A11Y-G081).
@MainActor
public final class EmptyStateView: NSView {
    /// One button of the state.
    public struct Action {
        /// The button title.
        public var title: String
        /// Whether the button can be pressed now; an unavailable command keeps its button,
        /// dimmed, so the state reads the same (A11Y-G121).
        public var isEnabled: Bool
        /// The action.
        public var handler: @MainActor () -> Void

        /// An action.
        public init(title: String, isEnabled: Bool = true, handler: @escaping @MainActor () -> Void) {
            self.title = title
            self.isEnabled = isEnabled
            self.handler = handler
        }
    }

    /// What the view shows.
    public struct Content {
        /// The main text ("This folder is empty.").
        public var title: String
        /// An optional second line.
        public var message: String?
        /// An optional SF Symbol above the text.
        public var symbolName: String?
        /// Shows a small spinner before the title ("Working on it…").
        public var showsProgress: Bool
        /// Buttons under the text.
        public var actions: [Action]

        /// Content.
        public init(title: String, message: String? = nil, symbolName: String? = nil, showsProgress: Bool = false, actions: [Action] = []) {
            self.title = title
            self.message = message
            self.symbolName = symbolName
            self.showsProgress = showsProgress
            self.actions = actions
        }
    }

    /// The content.
    public var content: Content {
        didSet { rebuild() }
    }

    /// The text scale (fonts and spacing).
    public var typography = Typography() {
        didSet { if typography != oldValue { applyStyle() } }
    }

    /// The secondary text colour (the high-contrast token with increased text contrast).
    public var palette = Theme.Palette() {
        didSet { if palette != oldValue { applyStyle() } }
    }

    /// The widest the text wraps to at 100 %; it grows with the text size.
    public static let textWidth: CGFloat = 480

    /// The horizontal margin between the view's edges and its contents.
    public static let horizontalMargin: CGFloat = 16

    /// The width the view is laid out in (the text never wraps wider than it fits).
    private var availableWidth: CGFloat = .greatestFiniteMagnitude

    /// The design control size of the buttons (at 100 %).
    public static let buttonDesignSize: NSControl.ControlSize = .regular

    private let stack = NSStackView()
    private var handlers: [ObjectIdentifier: @MainActor () -> Void] = [:]

    /// The title label.
    public private(set) var titleLabel = NSTextField(wrappingLabelWithString: "")
    /// The message label, when shown.
    public private(set) var messageLabel: NSTextField?
    private var symbolView: NSImageView?
    /// The buttons, in order.
    public private(set) var buttons: [NSButton] = []
    /// The spinner, when shown.
    public private(set) var progressIndicator: NSProgressIndicator?

    /// An empty state view.
    public init(content: Content) {
        self.content = content
        super.init(frame: .zero)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 24),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Self.horizontalMargin),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.horizontalMargin),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -16),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        rebuild()
    }

    public required init?(coder: NSCoder) {
        content = Content(title: "")
        super.init(coder: coder)
    }

    nonisolated public override var isFlipped: Bool { true }

    /// The size the view needs at a width: its text wraps within that width (and never wider
    /// than ``textWidth`` at the text size), so the height holds every line.
    public func fittingSize(forWidth width: CGFloat) -> NSSize {
        availableWidth = width
        applyWrapWidth()
        return fittingSize
    }

    public override func layout() {
        if bounds.width > 0, bounds.width != availableWidth {
            availableWidth = bounds.width
            applyWrapWidth()
        }
        super.layout()
    }

    /// The width the title and message wrap to.
    var wrapWidth: CGFloat {
        let scaled = (Self.textWidth * max(1, CGFloat(typography.scale))).rounded()
        return max(40, min(scaled, availableWidth - 2 * Self.horizontalMargin))
    }

    private func applyWrapWidth() {
        let width = wrapWidth
        for label in [titleLabel] + (messageLabel.map { [$0] } ?? []) where label.preferredMaxLayoutWidth != width {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
        }
    }

    private func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        handlers.removeAll()
        buttons.removeAll()
        progressIndicator = nil
        symbolView = nil
        messageLabel = nil
        if content.symbolName != nil {
            let image = NSImageView()
            image.setAccessibilityElement(false)
            stack.addArrangedSubview(image)
            symbolView = image
        }
        let titleRow = NSStackView()
        titleRow.orientation = .horizontal
        titleRow.spacing = 6
        if content.showsProgress {
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.isIndeterminate = true
            spinner.startAnimation(nil)
            spinner.setAccessibilityElement(false)
            titleRow.addArrangedSubview(spinner)
            progressIndicator = spinner
        }
        titleLabel = Self.label(content.title)
        titleRow.addArrangedSubview(titleLabel)
        stack.addArrangedSubview(titleRow)
        if let message = content.message {
            let label = Self.label(message)
            stack.addArrangedSubview(label)
            messageLabel = label
        }
        for action in content.actions {
            let button = NSButton(title: action.title, target: self, action: #selector(performAction(_:)))
            button.bezelStyle = .push
            // A title wider than a narrow area ends with "…" instead of being cut.
            button.cell?.lineBreakMode = .byTruncatingTail
            button.isEnabled = action.isEnabled
            handlers[ObjectIdentifier(button)] = action.handler
            buttons.append(button)
            stack.addArrangedSubview(button)
        }
        // Stacked buttons share one width (the widest title's), like the button stacks of
        // system alerts, instead of a ragged column.
        if let first = buttons.first {
            for button in buttons.dropFirst() {
                button.widthAnchor.constraint(equalTo: first.widthAnchor).isActive = true
            }
        }
        setAccessibilityLabel([content.title, content.message].compactMap { $0 }.joined(separator: ". "))
        setAccessibilityChildren(buttons)
        applyStyle()
    }

    /// Applies the text size and the palette to the views shown (in place: the buttons and the
    /// keyboard focus stay).
    private func applyStyle() {
        if let symbolName = content.symbolName, let symbolView {
            symbolView.image = SymbolCatalog.image(symbolName, pointSize: typography.pointSize(.body) * 2)
            symbolView.contentTintColor = palette.secondaryText
        }
        titleLabel.font = typography.font(.body)
        messageLabel?.font = typography.font(.secondary)
        for label in [titleLabel] + (messageLabel.map { [$0] } ?? []) {
            label.textColor = palette.secondaryText
        }
        applyWrapWidth()
        for button in buttons {
            ButtonTextFitting.fit(button, font: typography.font(.body), designSize: Self.buttonDesignSize)
            button.invalidateIntrinsicContentSize()
        }
        needsLayout = true
    }

    private static func label(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.alignment = .center
        label.lineBreakMode = .byWordWrapping
        label.setAccessibilityElement(false)
        return label
    }

    @objc private func performAction(_ sender: NSButton) {
        handlers[ObjectIdentifier(sender)]?()
    }
}
