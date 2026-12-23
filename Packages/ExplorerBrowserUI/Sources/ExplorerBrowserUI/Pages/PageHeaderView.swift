import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// The segmented control of a ``PageHeaderView``.
struct PageHeaderPicker {
    /// The segments in order.
    var titles: [String]
    /// The chosen segment.
    var selectedIndex: Int
    /// What the control chooses, for VoiceOver.
    var accessibilityLabel: String
    /// Another segment was chosen.
    var handler: @MainActor (Int) -> Void
}

/// What a ``PageHeaderView`` shows.
struct PageHeaderContent {
    /// The identity (the header is reused while it stays).
    var id: String
    /// The SF Symbol of the location (a computer, a camera, a library).
    var symbolName: String
    /// The title (headline): the host, device or library name.
    var title: String
    /// The status or description line ("Connected as: Guest", "Read-only").
    var subtitle: String?
    /// A link after the subtitle ("Includes: 2 locations", DEV-110).
    var link: InfoBarAction?
    /// A segmented control before the trailing buttons (the lists of a disk space analysis).
    var picker: PageHeaderPicker?
    /// The trailing buttons in order.
    var actions: [InfoBarAction] = []
    /// The status line changes its length all the time (progress): it is cut instead of moving the
    /// buttons below the text.
    var isSubtitleFlexible = false
    /// The accessibility label of the group (defaults to title and subtitle).
    var accessibilityLabel: String?
}

/// The header strip of a location that has an identity of its own (DEVICES-G1 computer
/// header, the library header, the device header of cameras and phones): a 32-pt symbol,
/// the name as headline, a status line with an optional link and trailing push buttons.
/// It is one accessibility group labelled with the name and status; the buttons carry
/// labels that name the target ("Share screen of “Mini”").
///
/// The buttons sit beside the name while the name and the status line fit there; otherwise (a
/// narrow window, a large text size) they move below the text and wrap into rows, so the name
/// is never squeezed and no button runs over the symbol (A11Y-G083). The push buttons take the
/// control size that holds their scaled titles (``ButtonTextFitting``).
@MainActor
final class PageHeaderView: NSView {
    /// The content shown.
    private(set) var content: PageHeaderContent
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private(set) var linkButton: NSButton?
    private(set) var buttons: [NSButton] = []
    /// The segmented control, when the header has one.
    private(set) var picker: NSSegmentedControl?
    /// The segmented control and the buttons, in layout and Tab order.
    var controls: [NSControl] { (picker.map { [$0] } ?? []) + buttons }
    private var handlers: [@MainActor () -> Void] = []
    private var linkHandler: (@MainActor () -> Void)?
    private var palette = Theme.Palette()
    /// The typography of the text scale.
    var typography = Typography() {
        didSet { if typography != oldValue { apply(content) } }
    }

    /// The height of the header at the default text size.
    static let baseHeight: CGFloat = 56
    /// The design control size of the push buttons (at 100 %).
    static let buttonDesignSize: NSControl.ControlSize = .regular
    /// The space between buttons and between button rows.
    static let buttonSpacing: CGFloat = 8
    /// The vertical padding of a header whose buttons are below the text.
    static let stackedVerticalPadding: CGFloat = 10
    /// The room a flexible status line needs beside the buttons.
    static let flexibleSubtitleWidth: CGFloat = 260
    /// The edge of the symbol.
    static let iconSide: CGFloat = 32

    init(content: PageHeaderContent) {
        self.content = content
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: Self.baseHeight))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.setAccessibilityElement(false)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setAccessibilityElement(false)
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.setAccessibilityElement(false)
        addSubview(iconView)
        addSubview(titleLabel)
        addSubview(subtitleLabel)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        apply(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    /// Shows new content.
    func apply(_ content: PageHeaderContent) {
        self.content = content
        iconView.image = SymbolCatalog.image(content.symbolName, pointSize: 26, weight: .regular)
        iconView.contentTintColor = NSColor.secondaryLabelColor
        titleLabel.stringValue = content.title
        titleLabel.font = NSFont.systemFont(ofSize: (typography.pointSize(.body) * 1.15).rounded(), weight: .semibold)
        titleLabel.textColor = Theme.primaryText
        subtitleLabel.stringValue = content.subtitle ?? ""
        subtitleLabel.font = typography.font(.secondary)
        subtitleLabel.textColor = palette.secondaryText
        subtitleLabel.isHidden = content.subtitle == nil
        if let link = content.link {
            let button: NSButton
            if let existing = linkButton {
                button = existing
            } else {
                button = NSButton(title: link.title, target: self, action: #selector(linkPressed(_:)))
                button.isBordered = false
                addSubview(button)
                linkButton = button
            }
            button.attributedTitle = NSAttributedString(string: link.title, attributes: [
                .foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue, .font: typography.font(.secondary),
            ])
            button.setAccessibilityLabel(link.accessibilityLabel ?? link.title)
            button.toolTip = link.toolTip
            button.isEnabled = link.isEnabled
            linkHandler = link.handler
        } else {
            linkButton?.removeFromSuperview()
            linkButton = nil
            linkHandler = nil
        }
        // The buttons stay while their number does, so a focused button keeps the keyboard
        // focus when the header is refreshed.
        if buttons.count != content.actions.count {
            for button in buttons { button.removeFromSuperview() }
            buttons = content.actions.indices.map { index in
                let button = NSButton(title: "", target: self, action: #selector(buttonPressed(_:)))
                button.tag = index
                button.bezelStyle = .push
                // A button wider than the header ends with "…" instead of being cut.
                button.cell?.lineBreakMode = .byTruncatingTail
                addSubview(button)
                return button
            }
        }
        for (button, action) in zip(buttons, content.actions) {
            if button.title != action.title { button.title = action.title }
            ButtonTextFitting.fit(button, font: typography.font(.body), designSize: Self.buttonDesignSize)
            button.isEnabled = action.isEnabled
            button.toolTip = action.toolTip
            button.setAccessibilityLabel(action.accessibilityLabel ?? action.title)
        }
        applyPicker(content.picker)
        handlers = content.actions.map(\.handler)
        setAccessibilityLabel(content.accessibilityLabel ?? ([content.title] + (content.subtitle.map { [$0] } ?? [])).joined(separator: ", "))
        needsLayout = true
        needsDisplay = true
    }

    /// Applies the Increase Contrast and text-contrast rules.
    func apply(palette: Theme.Palette) {
        guard palette != self.palette else { return }
        self.palette = palette
        subtitleLabel.textColor = palette.secondaryText
        needsDisplay = true
    }

    private func applyPicker(_ content: PageHeaderPicker?) {
        guard let content else {
            picker?.removeFromSuperview()
            picker = nil
            return
        }
        let control = picker ?? {
            let control = NSSegmentedControl(labels: content.titles, trackingMode: .selectOne, target: self, action: #selector(segmentChosen(_:)))
            addSubview(control)
            picker = control
            return control
        }()
        for (index, title) in content.titles.enumerated() where control.label(forSegment: index) != title { control.setLabel(title, forSegment: index) }
        control.font = typography.font(.body)
        control.selectedSegment = content.selectedIndex
        control.setAccessibilityLabel(content.accessibilityLabel)
    }

    @objc private func segmentChosen(_ sender: NSSegmentedControl) {
        content.picker?.handler(sender.selectedSegment)
    }

    @objc private func buttonPressed(_ sender: NSButton) {
        guard handlers.indices.contains(sender.tag) else { return }
        handlers[sender.tag]()
    }

    @objc private func linkPressed(_ sender: NSButton) {
        linkHandler?()
    }

    /// Where the parts of the header go at a width; ``preferredHeight(forWidth:)`` and
    /// ``layout()`` share it.
    struct Arrangement: Equatable {
        /// The buttons are below the text instead of beside it.
        var isStacked: Bool
        /// The frames, in the header's flipped coordinates.
        var icon: NSRect
        var title: NSRect
        var subtitle: NSRect
        var link: NSRect
        var buttons: [NSRect]
        /// The height the header needs.
        var height: CGFloat
    }

    /// The height the header needs at a width.
    func preferredHeight(forWidth width: CGFloat) -> CGFloat {
        arrangement(forWidth: width).height
    }

    /// Whether the buttons are below the text at the header's current width.
    var isStacked: Bool { arrangement(forWidth: bounds.width).isStacked }

    private var padding: CGFloat { InfoBarView.horizontalPadding + 4 }

    /// The arrangement at a width and (for ``layout()``) the header's actual height, which
    /// centres the contents of a one-row header vertically.
    func arrangement(forWidth width: CGFloat, height actualHeight: CGFloat? = nil) -> Arrangement {
        let padding = self.padding
        let iconSide = Self.iconSide
        let textX = padding + iconSide + 12
        let controls = self.controls
        let sizes = controls.map { NSSize(width: ceil($0.intrinsicContentSize.width), height: ceil($0.intrinsicContentSize.height)) }
        let buttonsWidth = sizes.reduce(CGFloat(0)) { $0 + $1.width + Self.buttonSpacing }
        let titleSize = NSSize(width: ceil(titleLabel.intrinsicContentSize.width), height: ceil(titleLabel.intrinsicContentSize.height))
        let subtitleSize = content.subtitle == nil ? NSSize.zero
            : NSSize(width: ceil(subtitleLabel.intrinsicContentSize.width) + 4, height: ceil(subtitleLabel.intrinsicContentSize.height))
        let linkSize = linkButton.map { NSSize(width: ceil($0.intrinsicContentSize.width), height: ceil($0.intrinsicContentSize.height)) } ?? .zero
        let secondLineWidth = subtitleSize.width + (linkButton == nil ? 0 : (content.subtitle == nil ? 0 : 6) + linkSize.width)
        let textNeeded = max(titleSize.width, content.isSubtitleFlexible ? min(secondLineWidth, Self.flexibleSubtitleWidth) : secondLineWidth)
        let inlineTextWidth = width - textX - 8 - buttonsWidth - padding
        let isStacked = !controls.isEmpty && inlineTextWidth < textNeeded
        let secondLineHeight = content.subtitle == nil && linkButton == nil ? 0 : max(subtitleSize.height, linkSize.height)
        let textHeight = titleSize.height + secondLineHeight
        let textWidth = max(60, isStacked ? width - textX - padding : inlineTextWidth)

        var buttonFrames: [NSRect] = []
        let height: CGFloat
        let top: CGFloat
        if !isStacked {
            let buttonHeight = sizes.map(\.height).max() ?? 0
            let needed = max(Self.baseHeight, textHeight + 20, buttonHeight + 20).rounded(.up)
            height = max(needed, actualHeight ?? 0)
            top = ((height - textHeight) / 2).rounded()
            var trailing = width - padding
            for size in sizes.reversed() {
                let frame = NSRect(x: trailing - size.width, y: ((height - size.height) / 2).rounded(), width: size.width, height: size.height)
                buttonFrames.insert(frame, at: 0)
                trailing = frame.minX - Self.buttonSpacing
            }
        } else {
            // Stacked: the text block first, the buttons in rows below it from the text's edge.
            top = Self.stackedVerticalPadding
            let rowStart = textX
            let rowEnd = width - padding
            var x = rowStart
            var y = top + max(textHeight, iconSide) + Self.buttonSpacing
            var rowHeight: CGFloat = 0
            var row: [Int] = []
            func finishRow() {
                for index in row { buttonFrames[index].origin.y = (y + (rowHeight - buttonFrames[index].height) / 2).rounded() }
                y += rowHeight + Self.buttonSpacing
                x = rowStart
                rowHeight = 0
                row = []
            }
            for size in sizes {
                let buttonWidth = min(size.width, rowEnd - rowStart)
                if !row.isEmpty, x + buttonWidth > rowEnd { finishRow() }
                buttonFrames.append(NSRect(x: x, y: y, width: buttonWidth, height: size.height))
                row.append(buttonFrames.count - 1)
                rowHeight = max(rowHeight, size.height)
                x += buttonWidth + Self.buttonSpacing
            }
            if !row.isEmpty { finishRow() }
            height = max(Self.baseHeight, (y - Self.buttonSpacing + Self.stackedVerticalPadding).rounded(.up), actualHeight ?? 0)
        }
        let title = NSRect(x: textX, y: top, width: textWidth, height: titleSize.height)
        var x = textX
        var subtitle = NSRect.zero
        if content.subtitle != nil {
            subtitle = NSRect(x: x, y: title.maxY, width: min(textWidth, subtitleSize.width), height: secondLineHeight)
            x = subtitle.maxX + 6
        }
        var link = NSRect.zero
        if linkButton != nil {
            link = NSRect(x: x, y: title.maxY + ((secondLineHeight - linkSize.height) / 2).rounded(), width: min(linkSize.width, max(0, textX + textWidth - x)),
                          height: linkSize.height)
        }
        let iconY = isStacked ? top + ((max(textHeight, iconSide) - iconSide) / 2).rounded() : ((height - iconSide) / 2).rounded()
        return Arrangement(isStacked: isStacked, icon: NSRect(x: padding, y: iconY, width: iconSide, height: iconSide), title: title,
                           subtitle: subtitle, link: link, buttons: buttonFrames, height: height)
    }

    override func layout() {
        super.layout()
        let arrangement = arrangement(forWidth: bounds.width, height: bounds.height)
        iconView.frame = arrangement.icon
        titleLabel.frame = arrangement.title
        if content.subtitle != nil { subtitleLabel.frame = arrangement.subtitle }
        linkButton?.frame = arrangement.link
        for (control, frame) in zip(controls, arrangement.buttons) { control.frame = frame }
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.contentBackground.setFill()
        bounds.fill()
        palette.separator.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }

    override func accessibilityChildren() -> [Any]? {
        var children: [Any] = []
        if let linkButton { children.append(linkButton) }
        children += controls
        return children
    }
}
