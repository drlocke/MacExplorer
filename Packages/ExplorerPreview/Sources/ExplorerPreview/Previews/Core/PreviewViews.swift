import AppKit
import ExplorerCore
import Foundation

/// Small AppKit building blocks shared by the renderers.
@MainActor
enum PreviewUI {
    /// A non-editable, selectable label.
    static func label(_ text: String, font: NSFont = .systemFont(ofSize: NSFont.smallSystemFontSize), color: NSColor = .secondaryLabelColor,
                      lines: Int = 1, selectable: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        field.textColor = color
        field.maximumNumberOfLines = lines
        field.lineBreakMode = lines == 1 ? .byTruncatingMiddle : .byWordWrapping
        field.isSelectable = selectable
        field.cell?.truncatesLastVisibleLine = true
        if lines != 1 { field.preferredMaxLayoutWidth = 0 }
        return field
    }

    /// A push button that calls `action`.
    static func button(_ title: String, action: @escaping @MainActor () -> Void) -> ClosureButton {
        let button = ClosureButton(title: title, action: action)
        button.bezelStyle = .push
        button.controlSize = .regular
        return button
    }

    /// A symbol image view.
    static func symbol(_ name: String, pointSize: CGFloat, color: NSColor = .tertiaryLabelColor) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular))
        view.contentTintColor = color
        view.setAccessibilityElement(false)
        return view
    }

    /// A horizontal bar on the window background with a bottom separator.
    static func bar(_ views: [NSView], spacing: CGFloat = 8) -> NSView {
        let container = NSVisualEffectView()
        container.material = .headerView
        container.blendingMode = .withinWindow
        container.state = .followsWindowActiveState
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = spacing
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        container.addSubview(stack)
        stack.pin(to: container)
        let separator = NSBox()
        separator.boxType = .separator
        container.addSubview(separator)
        separator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            separator.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    /// A flexible spacer for stack views.
    static func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        view.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return view
    }

    /// Stacks a bar above a content view.
    static func column(_ top: [NSView], content: NSView) -> NSView {
        let container = PreviewContainerView()
        let stack = NSStackView(views: top + [content])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        stack.distribution = .fill
        container.addSubview(stack)
        stack.pin(to: container)
        for view in top + [content] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        content.setContentHuggingPriority(.init(1), for: .vertical)
        return container
    }
}

/// A button whose action is a closure (no target/selector plumbing in the renderers).
@MainActor
final class ClosureButton: NSButton {
    private var handler: @MainActor () -> Void = {}

    convenience init(title: String, action: @escaping @MainActor () -> Void) {
        self.init(frame: .zero)
        self.title = title
        handler = action
        target = self
        self.action = #selector(invoke)
    }

    /// A borderless symbol button with an accessibility label and tooltip.
    convenience init(symbol: String, label: String, action: @escaping @MainActor () -> Void) {
        self.init(frame: .zero)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        imagePosition = .imageOnly
        bezelStyle = .accessoryBarAction
        isBordered = true
        toolTip = label
        setAccessibilityLabel(label)
        handler = action
        target = self
        self.action = #selector(invoke)
    }

    @objc private func invoke() { handler() }
}

/// A segmented control whose selection change is a closure.
@MainActor
final class ClosureSegmentedControl: NSSegmentedControl {
    private var handler: @MainActor (Int) -> Void = { _ in }

    convenience init(labels: [String], selected: Int, action: @escaping @MainActor (Int) -> Void) {
        self.init(labels: labels, trackingMode: .selectOne, target: nil, action: nil)
        selectedSegment = selected
        controlSize = .small
        handler = action
        target = self
        self.action = #selector(changed)
    }

    @objc private func changed() { handler(selectedSegment) }
}

/// A banner above a preview: a symbol, a message and buttons (link banners, the remote
/// content banner of PANE-086).
@MainActor
final class PreviewBannerView: NSView {
    let messageField: NSTextField

    init(symbol: String, message: String, buttons: [NSButton]) {
        messageField = PreviewUI.label(message, font: .systemFont(ofSize: NSFont.smallSystemFontSize), color: .labelColor, lines: 2)
        super.init(frame: .zero)
        let effect = NSVisualEffectView()
        effect.material = .titlebar
        effect.blendingMode = .withinWindow
        addSubview(effect)
        effect.pin(to: self)
        let icon = PreviewUI.symbol(symbol, pointSize: 14, color: .secondaryLabelColor)
        let stack = NSStackView(views: [icon, messageField, PreviewUI.spacer()] + buttons)
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        addSubview(stack)
        stack.pin(to: self)
        for button in buttons { button.controlSize = .small }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(message)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// A notice over the bottom of a preview: why an action failed (A11Y-G121: the message is
/// visible while the host announces it and plays the alert sound). A labelled group with the
/// message as static text and a close button.
@MainActor
public final class PreviewNoticeView: NSView {
    /// The message field.
    public let messageField: NSTextField
    /// The close button.
    public private(set) var closeButton: NSButton!
    /// Called by the close button.
    var onClose: (() -> Void)?

    /// The message.
    public var message: String {
        get { messageField.stringValue }
        set {
            messageField.stringValue = newValue
            messageField.setAccessibilityLabel(newValue)
            setAccessibilityLabel(newValue)
        }
    }

    init(symbol: String) {
        messageField = PreviewUI.label("", font: .systemFont(ofSize: NSFont.smallSystemFontSize), color: .labelColor, lines: 3, selectable: true)
        super.init(frame: .zero)
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .withinWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 8
        effect.layer?.masksToBounds = true
        addSubview(effect)
        effect.pin(to: self)
        let icon = PreviewUI.symbol(symbol, pointSize: 14, color: .systemOrange)
        let close = ClosureButton(symbol: "xmark", label: loc("preview.notice.close")) { [weak self] in self?.onClose?() }
        close.isBordered = false
        closeButton = close
        messageField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [icon, messageField, close])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 8)
        addSubview(stack)
        stack.pin(to: self)
        wantsLayer = true
        layer?.cornerRadius = 8
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// The centred state message of the pane (PANE-094): a large symbol (or spinner), the message
/// as static text, a hint and buttons. VoiceOver never finds an empty pane (A11Y-G016).
@MainActor
final class PreviewStateView: NSView {
    private(set) var messageField = NSTextField(labelWithString: "")
    private(set) var detailField = NSTextField(labelWithString: "")
    private(set) var buttons: [ClosureButton] = []
    private let symbolView = NSImageView()
    private let spinner = NSProgressIndicator()
    private let stack = NSStackView()
    private let buttonStack = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.isDisplayedWhenStopped = false
        symbolView.contentTintColor = .tertiaryLabelColor
        symbolView.setAccessibilityElement(false)
        for field in [messageField, detailField] {
            field.alignment = .center
            field.textColor = .secondaryLabelColor
            field.maximumNumberOfLines = 0
            field.lineBreakMode = .byWordWrapping
            field.preferredMaxLayoutWidth = 280
        }
        messageField.font = .systemFont(ofSize: NSFont.systemFontSize)
        detailField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 8
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        for view in [symbolView, spinner, messageField, detailField, buttonStack] { stack.addArrangedSubview(view) }
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Shows a presentation; `handler` receives the button actions.
    func apply(_ presentation: PreviewStatePresentation, handler: @escaping @MainActor (PreviewStateAction) -> Void) {
        symbolView.image = NSImage(systemSymbolName: presentation.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 44, weight: .light))
        symbolView.isHidden = presentation.showsSpinner
        if presentation.showsSpinner { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        messageField.stringValue = presentation.message
        detailField.stringValue = presentation.detail ?? ""
        detailField.isHidden = presentation.detail == nil
        for button in buttons { button.removeFromSuperview() }
        buttons = presentation.actions.map { action in
            let button = PreviewUI.button(action.title) { handler(action) }
            button.identifier = NSUserInterfaceItemIdentifier("preview.action.\(action.rawValue)")
            return button
        }
        for button in buttons { buttonStack.addArrangedSubview(button) }
        buttonStack.isHidden = buttons.isEmpty
        setAccessibilityLabel([presentation.message, presentation.detail].compactMap { $0 }.joined(separator: " "))
    }

    /// The button of an action, if shown.
    func button(for action: PreviewStateAction) -> ClosureButton? {
        buttons.first { $0.identifier?.rawValue == "preview.action.\(action.rawValue)" }
    }
}
