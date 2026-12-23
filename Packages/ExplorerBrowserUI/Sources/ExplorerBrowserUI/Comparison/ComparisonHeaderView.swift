import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The head of a comparison: the name and place of both sides, for files their facts (date, size,
/// encoding, line ending, pixels) and the result in words, for folders the column titles.
@MainActor
final class ComparisonHeaderView: NSView {
    /// What one side shows.
    struct Side: Equatable {
        var title = ""
        var detail = ""
        var toolTip = ""
    }

    /// The result of a file comparison in one line.
    struct Result: Equatable {
        var text: String
        var isEqual: Bool
    }

    struct Content {
        var left = Side()
        var right = Side()
        var result: Result?
        var columns: ComparisonColumns?
        /// The right edge the rows end at (a legacy scroller takes room).
        var contentWidth: CGFloat = 0
        var style: ComparisonStyle
    }

    var content: Content? {
        didSet {
            needsDisplay = true
            guard let content else { return }
            for (element, side, key) in [(leftElement, content.left, true), (rightElement, content.right, false)] {
                let text = [side.title, side.detail].filter { !$0.isEmpty }.joined(separator: ", ")
                element.setAccessibilityLabel(key ? loc("comparison.header.left \(text)") : loc("comparison.header.right \(text)"))
            }
            resultElement.setAccessibilityLabel(content.result?.text ?? "")
            setAccessibilityChildren([leftElement, rightElement] + (content.result == nil ? [] : [resultElement]))
        }
    }

    private let leftElement = ComparisonHeaderView.makeElement()
    private let rightElement = ComparisonHeaderView.makeElement()
    private let resultElement = ComparisonHeaderView.makeElement()

    private static func makeElement() -> NSAccessibilityElement {
        let element = NSAccessibilityElement()
        element.setAccessibilityRole(.staticText)
        return element
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(loc("comparison.header"))
        for element in [leftElement, rightElement, resultElement] { element.setAccessibilityParent(self) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    nonisolated override var isFlipped: Bool { true }

    /// The height of the head for a content.
    static func height(of content: Content) -> CGFloat {
        var height = titleHeight(content.style)
        if content.result != nil { height += resultHeight(content.style) }
        if content.columns != nil { height += columnTitleHeight(content.style) }
        return height
    }

    private static func titleHeight(_ style: ComparisonStyle) -> CGFloat {
        style.typography.lineHeight(.headline) + style.typography.lineHeight(.secondary) + 14
    }

    private static func resultHeight(_ style: ComparisonStyle) -> CGFloat { style.typography.lineHeight(.body) + 12 }
    private static func columnTitleHeight(_ style: ComparisonStyle) -> CGFloat { style.typography.lineHeight(.secondary) + 8 }

    override func draw(_ dirtyRect: NSRect) {
        guard let content else { return }
        let style = content.style
        let width = content.contentWidth > 0 ? content.contentWidth : bounds.width
        let centerWidth = content.columns?.center.width ?? 0
        let half = (width - centerWidth) / 2
        let headline = style.typography.font(.headline)
        let secondary = style.typography.font(.secondary)
        for (index, side) in [content.left, content.right].enumerated() {
            let x = (index == 0 ? 0 : half + centerWidth) + ComparisonColumns.padding
            let room = half - 2 * ComparisonColumns.padding
            let titleHeight = style.typography.lineHeight(.headline)
            ComparisonStyle.draw(side.title, in: NSRect(x: x, y: 6, width: room, height: titleHeight), font: headline, color: Theme.primaryText)
            ComparisonStyle.draw(side.detail, in: NSRect(x: x, y: 8 + titleHeight, width: room, height: style.typography.lineHeight(.secondary)),
                                 font: secondary, color: style.palette.secondaryText)
        }
        var y = Self.titleHeight(style)
        if let result = content.result {
            let height = Self.resultHeight(style)
            let color = result.isEqual ? Theme.encryptedName : Theme.comparisonDifferent
            let symbol = NSRect(x: ComparisonColumns.padding, y: y, width: 18 * style.scale, height: height - 4)
            ComparisonStyle.drawSymbol(result.isEqual ? "checkmark.circle" : "notequal.circle", in: symbol,
                                       pointSize: style.typography.pointSize(.body), color: color)
            ComparisonStyle.draw(result.text, in: NSRect(x: symbol.maxX + 6, y: y, width: width - symbol.maxX - 16, height: height - 4), font: style.bodyFont,
                                 color: Theme.primaryText, truncation: .byTruncatingTail)
            y += height
        }
        if let columns = content.columns {
            let height = Self.columnTitleHeight(style)
            for side in [columns.left, columns.right] {
                func title(_ text: String, _ rect: NSRect?, _ alignment: NSTextAlignment = .left) {
                    guard let rect else { return }
                    ComparisonStyle.draw(text, in: NSRect(x: rect.minX, y: y, width: rect.width, height: height), font: secondary,
                                         color: style.palette.secondaryText, alignment: alignment, truncation: .byTruncatingTail)
                }
                title(PropertyCatalog.descriptor(for: .name)?.title ?? "", side.name)
                title(PropertyCatalog.descriptor(for: .size)?.title ?? "", side.size, .right)
                title(PropertyCatalog.descriptor(for: .dateModified)?.title ?? "", side.date)
            }
        }
        style.palette.separator.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
        if content.columns == nil { NSRect(x: half, y: 0, width: 1, height: Self.titleHeight(style)).fill() }
    }

    override func layout() {
        super.layout()
        let half = bounds.width / 2
        leftElement.setAccessibilityFrameInParentSpace(NSRect(x: 0, y: 0, width: half, height: bounds.height))
        rightElement.setAccessibilityFrameInParentSpace(NSRect(x: half, y: 0, width: half, height: bounds.height))
        resultElement.setAccessibilityFrameInParentSpace(bounds)
        removeAllToolTips()
        if let content {
            addToolTip(NSRect(x: 0, y: 0, width: half, height: bounds.height), owner: content.left.toolTip as NSString, userData: nil)
            addToolTip(NSRect(x: half, y: 0, width: half, height: bounds.height), owner: content.right.toolTip as NSString, userData: nil)
        }
    }
}

/// The filter chips above the pairs (CMP-004): All, then one per state with its count. Chips of
/// empty states are dimmed; several can be on together.
@MainActor
final class ComparisonFilterBar: NSView {
    /// A chip was pressed; `nil` is All.
    var onToggle: ((ComparisonFilter?) -> Void)?
    private(set) var chips: [ComparisonChip] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(loc("comparison.filter"))
        for filter in [nil] + ComparisonFilter.allCases.map(Optional.some) {
            let chip = ComparisonChip(filter: filter)
            chip.target = self
            chip.action = #selector(pressed(_:))
            chips.append(chip)
            addSubview(chip)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    nonisolated override var isFlipped: Bool { true }

    @objc private func pressed(_ sender: ComparisonChip) { onToggle?(sender.filter) }

    func update(total: Int, counts: [ComparisonFilter: Int], active: Set<ComparisonFilter>, style: ComparisonStyle) {
        for chip in chips {
            let count = chip.filter.map { counts[$0] ?? 0 } ?? total
            let isOn = chip.filter.map(active.contains) ?? active.isEmpty
            chip.update(count: count, isOn: isOn, style: style)
            // Unreadable items are an exception: their chip shows only when there are some.
            chip.isHidden = chip.filter == .unreadable && count == 0 && !isOn
        }
        needsLayout = true
        needsDisplay = true
    }

    /// The chips with keyboard focus in Tab order.
    var keyViews: [NSView] { chips.filter { !$0.isHidden } }

    private func arrange(width: CGFloat, apply: Bool) -> CGFloat {
        var x = ComparisonColumns.padding, y: CGFloat = 6, rowHeight: CGFloat = 0
        for chip in chips where !chip.isHidden {
            let size = chip.fittingChipSize
            if x > ComparisonColumns.padding, x + size.width > width - ComparisonColumns.padding {
                x = ComparisonColumns.padding
                y += rowHeight + 5
            }
            if apply { chip.frame = NSRect(origin: NSPoint(x: x, y: y), size: size) }
            x += size.width + 6
            rowHeight = max(rowHeight, size.height)
        }
        return y + rowHeight + 6
    }

    func height(width: CGFloat) -> CGFloat { arrange(width: width, apply: false) }

    override func layout() {
        super.layout()
        _ = arrange(width: bounds.width, apply: true)
    }
}

/// One filter chip.
@MainActor
final class ComparisonChip: NSButton {
    let filter: ComparisonFilter?
    private var style: ComparisonStyle?
    private var isOn = false
    private var chipTitle = ""

    init(filter: ComparisonFilter?) {
        self.filter = filter
        super.init(frame: .zero)
        isBordered = false
        title = ""
        setAccessibilityRole(.checkBox)
        focusRingType = .exterior
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    static func title(of filter: ComparisonFilter?) -> String {
        switch filter {
        case nil: loc("comparison.filter.all")
        case .different?: loc("comparison.filter.different")
        case .leftNewer?: loc("comparison.filter.leftNewer")
        case .rightNewer?: loc("comparison.filter.rightNewer")
        case .onlyLeft?: loc("comparison.filter.onlyLeft")
        case .onlyRight?: loc("comparison.filter.onlyRight")
        case .same?: loc("comparison.filter.same")
        case .unreadable?: loc("comparison.filter.unreadable")
        }
    }

    private static func symbolName(of filter: ComparisonFilter?) -> String? {
        switch filter {
        case nil: nil
        case .different?: ComparisonStyle.symbolName(of: .different, isUnverified: false)
        case .leftNewer?: ComparisonStyle.symbolName(of: .leftNewer, isUnverified: false)
        case .rightNewer?: ComparisonStyle.symbolName(of: .rightNewer, isUnverified: false)
        case .onlyLeft?: ComparisonStyle.symbolName(of: .onlyLeft, isUnverified: false)
        case .onlyRight?: ComparisonStyle.symbolName(of: .onlyRight, isUnverified: false)
        case .same?: ComparisonStyle.symbolName(of: .same, isUnverified: false)
        case .unreadable?: ComparisonStyle.symbolName(of: .unreadable, isUnverified: false)
        }
    }

    func update(count: Int, isOn: Bool, style: ComparisonStyle) {
        self.style = style
        self.isOn = isOn
        let name = Self.title(of: filter)
        chipTitle = "\(name)  \(count.formatted(.number.locale(LocalizationOverride.formattingLocale)))"
        isEnabled = count > 0 || isOn || filter == nil
        setAccessibilityLabel(name)
        setAccessibilityHelp(loc("comparison.filter.count \(Int64(count))"))
        setAccessibilityValue(isOn ? 1 : 0)
        needsDisplay = true
    }

    private var symbolWidth: CGFloat { Self.symbolName(of: filter) == nil ? 0 : 18 * (style?.scale ?? 1) }

    var fittingChipSize: NSSize {
        guard let style else { return .zero }
        let text = (chipTitle as NSString).size(withAttributes: [.font: style.typography.font(.secondary)])
        return NSSize(width: ceil(text.width) + symbolWidth + 20, height: style.typography.lineHeight(.secondary) + 9)
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill() }

    override func draw(_ dirtyRect: NSRect) {
        guard let style else { return }
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        if isOn { Theme.selectionFill.setFill() } else { (isHighlighted ? Theme.buttonPressedFill : Theme.buttonHoverFill).setFill() }
        shape.fill()
        if style.palette.increasesContrast {
            style.palette.separator.setStroke()
            shape.stroke()
        }
        let color = isOn ? Theme.selectedText : isEnabled ? Theme.primaryText : NSColor.tertiaryLabelColor
        var x: CGFloat = 10
        if let symbol = Self.symbolName(of: filter) {
            ComparisonStyle.drawSymbol(symbol, in: NSRect(x: x - 2, y: 0, width: symbolWidth - 4, height: bounds.height),
                                       pointSize: style.typography.pointSize(.secondary), color: color)
            x += symbolWidth
        }
        ComparisonStyle.draw(chipTitle, in: NSRect(x: x, y: 0, width: bounds.width - x - 4, height: bounds.height), font: style.typography.font(.secondary),
                             color: color, truncation: .byTruncatingTail)
    }
}
