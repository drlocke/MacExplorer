import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// The content of the panel, laid out from the top.
@MainActor
final class CommandFinderContentView: NSView {
    var onLayout: (() -> Void)?

    nonisolated override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        onLayout?()
    }
}

/// A hairline between the field, the list and the line of keys.
@MainActor
final class CommandFinderSeparator: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        bounds.fill()
    }

    override func accessibilityRole() -> NSAccessibility.Role? { nil }
}

/// The edge of the panel, which a shadow alone does not show in dark mode.
@MainActor
final class CommandFinderBorderView: NSView {
    private let cornerRadius: CGFloat

    init(cornerRadius: CGFloat) {
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setStroke()
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: cornerRadius - 0.5, yRadius: cornerRadius - 0.5)
        path.lineWidth = 1
        path.stroke()
    }
}

/// The line above a group without a heading (the search for the typed text).
@MainActor
final class CommandFinderDividerView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: 18, y: (bounds.height / 2).rounded(), width: max(bounds.width - 36, 0), height: 1).fill()
    }

    override func accessibilityRole() -> NSAccessibility.Role? { nil }
}

/// The mark of a row: a rounded bar in the accent color, gray for a result that cannot be chosen.
/// It is always emphasized, although the keyboard is in the field.
@MainActor
final class CommandFinderRowView: NSTableRowView {
    var isDimmed = false

    override var isEmphasized: Bool {
        get { !isDimmed }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard isSelected else { return }
        (isDimmed ? NSColor.unemphasizedSelectedContentBackgroundColor : .selectedContentBackgroundColor).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 0), xRadius: 8, yRadius: 8).fill()
    }
}

/// The heading of a group.
@MainActor
final class CommandFinderHeaderView: NSTableCellView {
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        textField = label
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func configure(_ title: String, font: NSFont) {
        label.stringValue = title
        label.font = font
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(title)
        label.setAccessibilityElement(false)
    }

    override func layout() {
        super.layout()
        let height = ceil(label.intrinsicContentSize.height)
        label.frame = NSRect(x: 16, y: 3, width: max(bounds.width - 32, 0), height: height)
    }
}

/// A result: icon, name with the matched letters in bold, where it is, a check mark for what is
/// switched on, and the shortcut.
@MainActor
final class CommandFinderCellView: NSTableCellView {
    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let detailField = NSTextField(labelWithString: "")
    private let shortcutField = NSTextField(labelWithString: "")
    private let checkView = NSImageView()
    private var result: CommandFinderResult?
    private var typography = Typography(scale: 1)

    init() {
        super.init(frame: .zero)
        iconView.imageScaling = .scaleProportionallyDown
        titleField.lineBreakMode = .byTruncatingTail
        detailField.lineBreakMode = .byTruncatingMiddle
        shortcutField.alignment = .right
        for view in [iconView, titleField, detailField, shortcutField, checkView] {
            view.setAccessibilityElement(false)
            addSubview(view)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.row)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// The icon; the own icon of a folder arrives after the row.
    var image: NSImage? {
        get { iconView.image }
        set {
            iconView.image = newValue
            needsLayout = true
        }
    }

    /// The texts the row shows (tests).
    var shownTexts: (title: String, detail: String, shortcut: String) { (titleField.stringValue, detailField.stringValue, shortcutField.stringValue) }

    func configure(_ result: CommandFinderResult, image: NSImage?, shortcut: String?, typography: Typography) {
        self.result = result
        self.typography = typography
        iconView.image = image
        detailField.stringValue = result.entry.detail
        detailField.isHidden = result.entry.detail.isEmpty
        detailField.font = typography.font(.secondary)
        shortcutField.stringValue = shortcut ?? ""
        shortcutField.font = typography.font(.body)
        checkView.image = SymbolCatalog.image("checkmark", pointSize: 11 * CGFloat(typography.scale))
        checkView.isHidden = !result.availability.isOn
        applyColors()
        needsLayout = true
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColors() }
    }

    private func applyColors() {
        guard let result else { return }
        let isMarked = backgroundStyle == .emphasized
        let primary: NSColor = isMarked ? .alternateSelectedControlTextColor : result.isAvailable ? .labelColor : .tertiaryLabelColor
        let secondary: NSColor = isMarked ? .alternateSelectedControlTextColor.withAlphaComponent(0.8) : result.isAvailable ? .secondaryLabelColor : .tertiaryLabelColor
        let font = typography.font(.body)
        let title = NSMutableAttributedString(string: result.title, attributes: [.font: font, .foregroundColor: primary])
        for range in result.highlights where NSMaxRange(range) <= title.length {
            title.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: font.pointSize), range: range)
        }
        titleField.attributedStringValue = title
        detailField.textColor = secondary
        shortcutField.textColor = secondary
        checkView.contentTintColor = secondary
        iconView.contentTintColor = secondary
        iconView.alphaValue = result.isAvailable || isMarked ? 1 : 0.5
    }

    override func layout() {
        super.layout()
        let bounds = bounds
        let isRightToLeft = userInterfaceLayoutDirection == .rightToLeft
        func place(_ view: NSView, _ rect: NSRect) {
            view.frame = isRightToLeft ? NSRect(x: bounds.width - rect.maxX, y: rect.minY, width: rect.width, height: rect.height) : rect
        }
        let iconSize = (24 * CGFloat(typography.scale)).rounded()
        place(iconView, NSRect(x: 16, y: ((bounds.height - iconSize) / 2).rounded(), width: iconSize, height: iconSize))
        var trailing = bounds.width - 18
        if !shortcutField.stringValue.isEmpty {
            let size = shortcutField.intrinsicContentSize
            let width = ceil(size.width) + 2
            trailing -= width
            place(shortcutField, NSRect(x: trailing, y: ((bounds.height - size.height) / 2).rounded(), width: width, height: ceil(size.height)))
            trailing -= 10
        }
        shortcutField.isHidden = shortcutField.stringValue.isEmpty
        if !checkView.isHidden {
            trailing -= iconSize * 0.7
            place(checkView, NSRect(x: trailing, y: ((bounds.height - iconSize) / 2).rounded(), width: iconSize * 0.7, height: iconSize))
            trailing -= 8
        }
        let x = 16 + iconSize + 10
        let width = max(trailing - x, 0)
        let titleHeight = ceil(titleField.intrinsicContentSize.height)
        let detailHeight = detailField.isHidden ? 0 : ceil(detailField.intrinsicContentSize.height)
        let bottom = ((bounds.height - titleHeight - detailHeight) / 2).rounded()
        place(detailField, NSRect(x: x, y: bottom, width: width, height: detailHeight))
        place(titleField, NSRect(x: x, y: bottom + detailHeight, width: width, height: titleHeight))
    }
}
