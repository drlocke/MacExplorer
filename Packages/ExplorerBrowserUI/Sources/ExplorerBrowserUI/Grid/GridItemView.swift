import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// What one item view of a collection layout shows (built by ``IconGridViewController``).
@MainActor
struct GridItemConfiguration {
    /// The item.
    var item: FileItem
    /// The display name (extension hiding, VIEW-108).
    var displayName: String
    /// The layout's presentation.
    var presentation: GridPresentation
    /// The icon (badges, thumbnail request, check box of icon layouts and Tiles).
    var iconContent: ItemIconContent
    /// Selection, hover, drop target, cut and hidden state.
    var state: ItemVisualState
    /// The dashed keyboard focus ring (VIEW-144).
    var showsFocusRing = false
    /// The full name is shown (only selected item of the icon layouts, VIEW-014).
    var showsFullName = false
    /// The item info line (VIEWS-G242).
    var infoText: String?
    /// Tiles: the property lines; Content: the lines under the name (VIEW-008, VIEW-009).
    var lines: [String] = []
    /// Content: the labelled lines of the right block.
    var rightLines: [String] = []
    /// Tiles and Content: the capacity bar of a volume.
    var capacity: CapacityBarModel?
    /// The plate behind names on custom backgrounds or with Increase Contrast (VIEWS-G246).
    var labelPlate: NSColor?
    /// The check box of rows is visible (VIEW-191 visibility rule).
    var checkBoxVisible = false
    /// The style environment (Increase Contrast, hover setting).
    var styleEnvironment = ItemStyle.Environment()
    /// Content rows put the right block under the name.
    var isNarrow = false
    /// Content: the separator colour.
    var separatorColor = Theme.separator
    /// The search hit highlighter of the name (SRCH-024).
    var highlighter: HitHighlighter?
    /// Content in search results: the match snippet line (SRCH-024), `nil` while it is not
    /// extracted or for items without a content hit (the line stays empty).
    var snippet: ContentSnippet?
    /// Tiles and Content: the eject button of an ejectable volume (its accessibility label
    /// "Eject “USB”" and the action).
    var eject: (label: String, action: @MainActor () -> Void)?
}

/// The view of one item in the icon layouts, Small icons, List, Tiles and Content (VIEW-002 …
/// VIEW-009, VIEW-014, VIEW-142 … VIEW-145, VIEW-191, VIEWS-G242, VIEWS-G244): Design's
/// ``ItemIconView`` (thumbnails, badges, ghosting), the name laid out by ``NameLabelLayout``,
/// the item info or property lines, tag dots, the capacity bar of volumes and the check box.
/// Selection, hover and drop-target highlights come from Design's ``ItemStyle`` in the shape of
/// the layout; the dashed focus ring shows the keyboard focus. Inline rename happens here
/// (``RenameEditorHost``). The view is not an accessibility element: the collection view
/// exposes a virtual element per item (A11Y-G005).
@MainActor
final class GridItemView: NSView, RenameEditorHost {
    /// The icon.
    let iconView = ItemIconView(frame: .zero)
    /// The name.
    let nameLabel = ItemLabelView(frame: .zero)
    /// The item info line (icons) or property lines (Tiles, Content left block).
    private(set) var lineLabels: [ItemLabelView] = []
    /// Content: the right block.
    private(set) var rightLabels: [ItemLabelView] = []
    /// Content in search results: the snippet line under the left lines (SRCH-024).
    private(set) var snippetLabel: ItemLabelView?
    /// The tag dots.
    let tagDots = TagDotsView(frame: .zero)
    /// The capacity bar of volumes.
    private(set) var capacityBar: CapacityBarView?
    /// The check box of row layouts (icon layouts and Tiles use the icon's own box, VIEW-165).
    private(set) var checkBox: CheckboxOverlay?
    /// The eject button of an ejectable volume (Tiles, Content).
    private(set) var ejectButton: AccessibleButton?
    private var ejectAction: (@MainActor () -> Void)?
    /// The configuration shown.
    private(set) var configuration: GridItemConfiguration?
    /// Toggles the item's check box (VIEW-191).
    var onCheckBoxToggle: (@MainActor (ItemID) -> Void)?
    /// The rename editor while renaming.
    private(set) weak var renameField: FileNameTextField?
    private var renameObserver: (any NSObjectProtocol)?
    /// The inputs of the current name layout (it is recomputed only when they change).
    private var nameLayoutKey: NameLayoutKey?

    private struct NameLayoutKey: Equatable {
        var name: String
        var width: CGFloat
        var lines: Int
        var fontSize: CGFloat
        var indent: CGFloat
        var truncation: NameTruncation
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        setAccessibilityElement(false)
        tagDots.setAccessibilityElement(false)
        addSubview(iconView)
        addSubview(nameLabel)
        addSubview(tagDots)
    }

    isolated deinit {
        if let renameObserver { NotificationCenter.default.removeObserver(renameObserver) }
    }

    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Clicks go to the collection view (the Windows click model, SelectionController);
        // only check boxes, the eject and progress-cancel buttons and the rename editor take
        // their own clicks.
        guard let hit = super.hitTest(point) else { return nil }
        var view: NSView? = hit
        while let current = view, current !== self {
            if current is CheckboxOverlay || current === renameField || current === ejectButton || current === iconView.progressCancelButtonView { return hit }
            view = current.superview
        }
        return nil
    }

    // MARK: Configuration

    /// Shows an item.
    func configure(_ configuration: GridItemConfiguration, imageProvider: (any ItemImageProviding)?, accessibility: AccessibilityEnvironment) {
        let previous = self.configuration
        self.configuration = configuration
        iconView.imageProvider = imageProvider
        if iconView.environment !== accessibility { iconView.environment = accessibility }
        iconView.colorsCompressedAndEncrypted = configuration.styleEnvironment.colorsCompressedAndEncrypted
        iconView.onCheckboxToggle = { [weak self] in
            guard let self, let id = self.configuration?.item.id else { return }
            self.onCheckBoxToggle?(id)
        }
        if previous?.item != configuration.item || iconView.content != configuration.iconContent || iconView.imageProvider !== imageProvider {
            iconView.configure(configuration.iconContent)
        }
        let presentation = configuration.presentation
        tagDots.tags = presentation.showsTagDots ? configuration.item.tags : []
        tagDots.isHidden = !presentation.showsTagDots || configuration.item.tags.isEmpty || renameField != nil
        tagDots.diameter = Metrics.tagDotDiameter(forFontSize: presentation.nameFontSize)
        tagDots.differentiatesWithoutColor = accessibility.differentiatesWithoutColor
        configureLines(configuration)
        configureCheckBox(configuration)
        configureCapacity(configuration)
        configureEject(configuration)
        applyColors()
        needsLayout = true
        needsDisplay = true
    }

    private func configureEject(_ configuration: GridItemConfiguration) {
        guard let eject = configuration.eject, configuration.presentation.style == .tiles || configuration.presentation.style == .content else {
            ejectButton?.removeFromSuperview()
            ejectButton = nil
            ejectAction = nil
            return
        }
        let button = ejectButton ?? {
            let button = AccessibleButton(symbolName: "eject", label: AccessibleControlLabel(label: eject.label), target: self, action: #selector(ejectPressed(_:)))
            button.isBordered = false
            button.contentTintColor = NSColor.secondaryLabelColor
            addSubview(button)
            ejectButton = button
            return button
        }()
        button.setAccessibilityLabel(eject.label)
        button.toolTip = eject.label
        ejectAction = eject.action
    }

    @objc private func ejectPressed(_ sender: Any?) {
        ejectAction?()
    }

    /// The trailing slot the eject button takes.
    private var ejectSlot: CGFloat { ejectButton == nil ? 0 : Metrics.minimumHitTarget + 4 }

    private func layOutEjectButton() {
        guard let ejectButton else { return }
        let side = Metrics.minimumHitTarget
        let trailing = configuration?.presentation.style == .content ? (configuration?.presentation.contentTrailingPadding ?? 8) : 6
        ejectButton.frame = NSRect(x: bounds.width - trailing - side, y: ((bounds.height - side) / 2).rounded(), width: side, height: side)
    }

    /// Updates selection, hover, focus and drop-target state without reloading the icon.
    func update(state: ItemVisualState, showsFocusRing: Bool, checkBoxVisible: Bool) {
        guard var configuration, configuration.state != state || configuration.showsFocusRing != showsFocusRing
            || configuration.checkBoxVisible != checkBoxVisible else { return }
        configuration.state = state
        configuration.showsFocusRing = showsFocusRing
        configuration.checkBoxVisible = checkBoxVisible
        self.configuration = configuration
        checkBox?.check = state.isSelected ? .on : .off
        updateCheckBoxVisibility()
        applyColors()
        needsDisplay = true
    }

    private func configureLines(_ configuration: GridItemConfiguration) {
        let presentation = configuration.presentation
        var texts: [String] = []
        switch presentation.style {
        case .icons:
            if let info = configuration.infoText, renameField == nil { texts = [info] }
        case .tiles, .content:
            texts = configuration.lines
        case .smallIcons, .list:
            texts = []
        }
        lineLabels = syncLabels(lineLabels, count: texts.count)
        for (label, text) in zip(lineLabels, texts) {
            let isInfo = presentation.style.isIconStyle
            let font = isInfo ? presentation.infoFont : presentation.secondaryFont
            label.font = font
            label.centersLines = presentation.style == .icons(labelOnRight: false)
            label.layout = NameLabelLayout(lines: [NameLabelLayout.Line(text: text, width: NameLabelLayout.measure(text, font: font as CTFont))],
                                           isTruncated: false, lineHeight: isInfo ? Typography.lineHeight(of: font) : presentation.secondaryLineHeight)
        }
        configureSnippet(configuration)
        let right = presentation.style == .content ? configuration.rightLines : []
        rightLabels = syncLabels(rightLabels, count: right.count)
        for (label, text) in zip(rightLabels, right) {
            label.font = presentation.secondaryFont
            label.centersLines = false
            label.layout = NameLabelLayout(lines: [NameLabelLayout.Line(text: text, width: NameLabelLayout.measure(text, font: presentation.secondaryFont as CTFont))],
                                           isTruncated: false, lineHeight: presentation.secondaryLineHeight)
        }
    }

    /// The snippet line of Content search results: the text around the first content hit with
    /// the hits highlighted like names (bold, underlined, find highlight).
    private func configureSnippet(_ configuration: GridItemConfiguration) {
        let presentation = configuration.presentation
        guard presentation.showsSnippetLine, let snippet = configuration.snippet, !snippet.text.isEmpty else {
            snippetLabel?.removeFromSuperview()
            snippetLabel = nil
            return
        }
        let label = snippetLabel ?? {
            let label = ItemLabelView(frame: .zero)
            addSubview(label)
            snippetLabel = label
            return label
        }()
        label.font = presentation.secondaryFont
        label.centersLines = false
        label.fixedHighlights = snippet.highlightNSRanges
        label.layout = NameLabelLayout(lines: [NameLabelLayout.Line(text: snippet.text, width: NameLabelLayout.measure(snippet.text, font: presentation.secondaryFont as CTFont))],
                                       isTruncated: false, lineHeight: presentation.secondaryLineHeight)
    }

    private func syncLabels(_ labels: [ItemLabelView], count: Int) -> [ItemLabelView] {
        var labels = labels
        while labels.count > count { labels.removeLast().removeFromSuperview() }
        while labels.count < count {
            let label = ItemLabelView(frame: .zero)
            addSubview(label)
            labels.append(label)
        }
        return labels
    }

    private func configureCheckBox(_ configuration: GridItemConfiguration) {
        let style = configuration.presentation.style
        let rowBox = configuration.presentation.showsCheckBoxes && (style.isSingleLineRow || style == .content)
        if rowBox {
            let box = checkBox ?? makeCheckBox()
            box.check = configuration.state.isSelected ? .on : .off
        } else {
            checkBox?.removeFromSuperview()
            checkBox = nil
        }
        updateCheckBoxVisibility()
    }

    private func makeCheckBox() -> CheckboxOverlay {
        let box = CheckboxOverlay(kind: .item)
        box.onToggle = { [weak self] in
            guard let self, let id = self.configuration?.item.id else { return }
            self.onCheckBoxToggle?(id)
        }
        addSubview(box)
        checkBox = box
        return box
    }

    private func updateCheckBoxVisibility() {
        let visible = configuration?.checkBoxVisible ?? false
        let checked = configuration?.state.isSelected ?? false
        checkBox?.isHidden = !(visible || checked)
        iconView.checkbox?.isHidden = !(visible || checked)
    }

    private func configureCapacity(_ configuration: GridItemConfiguration) {
        if let capacity = configuration.capacity {
            let bar = capacityBar ?? {
                let bar = CapacityBarView(frame: .zero)
                bar.setAccessibilityElement(false)
                addSubview(bar)
                capacityBar = bar
                return bar
            }()
            bar.model = capacity
            bar.increasesContrast = configuration.styleEnvironment.increasesContrast
        } else {
            capacityBar?.removeFromSuperview()
            capacityBar = nil
        }
    }

    private var itemStyle: ItemStyle? {
        guard let configuration else { return nil }
        var state = configuration.state
        state.hasKeyboardFocus = configuration.showsFocusRing
        return ItemStyle(state: state, environment: configuration.styleEnvironment, shape: configuration.presentation.style.shape)
    }

    private func applyColors() {
        guard let configuration, let style = itemStyle else { return }
        let emphasized = style.usesEmphasizedSelection
        nameLabel.textColor = emphasized ? Theme.selectedText : style.nameColor
        nameLabel.plateColor = emphasized ? nil : configuration.labelPlate
        nameLabel.highlighter = configuration.highlighter
        nameLabel.underlines = switch configuration.presentation.underline {
        case .always?: true
        case .onHover?: configuration.state.isHovered
        case nil: false
        }
        for label in lineLabels {
            if configuration.presentation.style.isIconStyle {
                label.textColor = configuration.state.isGhosted ? style.secondaryTextColor : Theme.itemInfoText
                label.plateColor = configuration.labelPlate
            } else {
                label.textColor = emphasized ? Theme.selectedText : style.secondaryTextColor
            }
        }
        for label in rightLabels {
            label.textColor = emphasized ? Theme.selectedText : style.secondaryTextColor
        }
        snippetLabel?.textColor = emphasized ? Theme.selectedText : style.secondaryTextColor
    }

    // MARK: Layout

    /// The name lines for the current width.
    private func layOutName(width: CGFloat) {
        guard let configuration else { return }
        let presentation = configuration.presentation
        let lines = configuration.showsFullName && presentation.style.hasLabelBelow ? 0 : presentation.nameLines
        let indent = tagDotsIndent
        nameLabel.font = presentation.nameFont
        nameLabel.firstLineIndent = indent
        nameLabel.centersLines = presentation.style.hasLabelBelow
        let key = NameLayoutKey(name: configuration.displayName, width: width, lines: lines, fontSize: presentation.nameFontSize, indent: indent,
                                truncation: presentation.truncation)
        guard key != nameLayoutKey else { return }
        nameLayoutKey = key
        nameLabel.layout = NameLabelLayout.make(configuration.displayName, font: presentation.nameFont as CTFont, width: width, maximumLines: lines,
                                                truncation: presentation.truncation, firstLineIndent: indent, lineHeight: presentation.nameLineHeight)
    }

    /// Room before the first line for the tag dots of names below icons.
    private var tagDotsIndent: CGFloat {
        guard !tagDots.isHidden, configuration?.presentation.style.isIconStyle == true else { return 0 }
        return tagDots.intrinsicContentSize.width + 4
    }

    override func layout() {
        super.layout()
        guard let configuration else { return }
        let presentation = configuration.presentation
        let padding = presentation.labelPadding
        let icon = presentation.iconSize
        let bounds = self.bounds
        switch presentation.style {
        case .icons(let labelOnRight):
            if labelOnRight {
                let labelX = padding + icon + 8
                let width = max(10, bounds.width - labelX - padding)
                layOutName(width: width)
                let info = lineLabels.first
                let infoHeight = info.map { $0.layout.height } ?? 0
                let blockHeight = nameLabel.layout.height + infoHeight
                let top = ((bounds.height - blockHeight) / 2).rounded()
                iconView.frame = NSRect(x: padding, y: ((bounds.height - icon) / 2).rounded(), width: icon, height: icon)
                nameLabel.frame = NSRect(x: labelX, y: top, width: width, height: nameLabel.layout.height)
                info?.frame = NSRect(x: labelX, y: nameLabel.frame.maxY, width: width, height: infoHeight)
            } else {
                let width = max(10, bounds.width - 2 * padding)
                layOutName(width: width)
                iconView.frame = NSRect(x: ((bounds.width - icon) / 2).rounded(), y: padding, width: icon, height: icon)
                let labelTop = padding + icon + 4
                nameLabel.frame = NSRect(x: padding, y: labelTop, width: width, height: nameLabel.layout.height)
                if let info = lineLabels.first {
                    info.frame = NSRect(x: padding, y: nameLabel.frame.maxY, width: width, height: info.layout.height)
                }
            }
            placeTagDotsOnFirstLine()
        case .smallIcons, .list:
            var x: CGFloat = 4
            if let checkBox {
                let edge = CheckboxOverlay.edge
                checkBox.frame = Metrics.hitRect(for: NSRect(x: x, y: ((bounds.height - edge) / 2).rounded(), width: edge, height: edge))
                x += presentation.checkBoxSlot
            }
            iconView.frame = NSRect(x: x, y: ((bounds.height - icon) / 2).rounded(), width: icon, height: icon)
            x += icon + GridPresentation.iconLabelGap
            let dots = tagDots.isHidden ? 0 : tagDots.intrinsicContentSize.width + 6
            let width = max(10, bounds.width - x - 4 - dots)
            layOutName(width: width)
            let height = presentation.nameLineHeight
            nameLabel.frame = NSRect(x: x, y: ((bounds.height - height) / 2).rounded(), width: width, height: height)
            placeTagDotsAfterName()
        case .tiles:
            let x: CGFloat = 8
            iconView.frame = NSRect(x: x, y: ((bounds.height - icon) / 2).rounded(), width: icon, height: icon)
            let textX = x + icon + 8
            let dots = tagDots.isHidden ? 0 : tagDots.intrinsicContentSize.width + 6
            let width = max(10, bounds.width - textX - 8 - ejectSlot)
            layOutName(width: width - dots)
            layOutEjectButton()
            let lineCount = lineLabels.count + (capacityBar != nil ? 1 : 0)
            let nameSlot = nameSlotHeight
            let blockHeight = nameSlot + CGFloat(lineCount) * presentation.secondaryLineHeight
            var y = max(0, ((bounds.height - blockHeight) / 2).rounded())
            nameLabel.frame = NSRect(x: textX, y: y, width: width - dots, height: nameSlot)
            y += nameSlot
            if let capacityBar {
                let barHeight: CGFloat = 6
                capacityBar.barHeight = barHeight
                capacityBar.frame = NSRect(x: textX, y: y + ((presentation.secondaryLineHeight - barHeight) / 2).rounded(), width: min(width, 180), height: barHeight)
                y += presentation.secondaryLineHeight
            }
            for label in lineLabels {
                label.frame = NSRect(x: textX, y: y, width: width, height: presentation.secondaryLineHeight)
                truncate(label, to: width)
                y += presentation.secondaryLineHeight
            }
            placeTagDotsAfterName()
        case .content:
            var x: CGFloat = 8
            if let checkBox {
                let edge = CheckboxOverlay.edge
                checkBox.frame = Metrics.hitRect(for: NSRect(x: x, y: ((bounds.height - edge) / 2).rounded(), width: edge, height: edge))
                x += presentation.checkBoxSlot
            }
            iconView.frame = NSRect(x: x, y: ((bounds.height - icon) / 2).rounded(), width: icon, height: icon)
            let textX = x + icon + 8
            let trailing = presentation.contentTrailingPadding + ejectSlot
            layOutEjectButton()
            let rightWidth = configuration.isNarrow ? 0 : min(max(200, (bounds.width * 0.32).rounded()), 320)
            let leftWidth = max(10, bounds.width - textX - trailing - (rightWidth > 0 ? rightWidth + 16 : 0))
            let dots = tagDots.isHidden ? 0 : tagDots.intrinsicContentSize.width + 6
            layOutName(width: leftWidth - dots)
            // The snippet line keeps its slot (empty until extracted), so rows do not jump.
            let snippetLines = presentation.showsSnippetLine ? 1 : 0
            let leftLines = lineLabels.count + (capacityBar != nil ? 1 : 0) + snippetLines
            let belowLines = configuration.isNarrow ? rightLabels.count : 0
            let nameSlot = nameSlotHeight
            let leftHeight = nameSlot + CGFloat(leftLines + belowLines) * presentation.secondaryLineHeight
            // The right block starts on the name's line (Windows: "Date modified" beside the
            // name, "Size" beside the line under it).
            let rightHeight = configuration.isNarrow || rightLabels.isEmpty ? 0 : nameSlot + CGFloat(rightLabels.count - 1) * presentation.secondaryLineHeight
            let blockHeight = max(leftHeight, rightHeight)
            var y = max(0, ((bounds.height - blockHeight) / 2).rounded())
            let top = y
            nameLabel.frame = NSRect(x: textX, y: y, width: leftWidth - dots, height: nameSlot)
            y += nameSlot
            if let capacityBar {
                capacityBar.barHeight = 6
                capacityBar.frame = NSRect(x: textX, y: y + ((presentation.secondaryLineHeight - 6) / 2).rounded(), width: min(leftWidth, 180), height: 6)
                y += presentation.secondaryLineHeight
            }
            for label in lineLabels {
                label.frame = NSRect(x: textX, y: y, width: leftWidth, height: presentation.secondaryLineHeight)
                truncate(label, to: leftWidth)
                y += presentation.secondaryLineHeight
            }
            if configuration.isNarrow {
                for label in rightLabels {
                    label.frame = NSRect(x: textX, y: y, width: leftWidth, height: presentation.secondaryLineHeight)
                    truncate(label, to: leftWidth)
                    y += presentation.secondaryLineHeight
                }
            }
            if snippetLines > 0 {
                // The snippet spans the row up to the trailing padding (under the right block too).
                let snippetWidth = max(10, bounds.width - textX - trailing)
                if let snippetLabel {
                    snippetLabel.frame = NSRect(x: textX, y: y, width: snippetWidth, height: presentation.secondaryLineHeight)
                    truncate(snippetLabel, to: snippetWidth)
                }
                y += presentation.secondaryLineHeight
            }
            if !configuration.isNarrow {
                // The first line sits at the bottom of the name slot, so its baseline lines up
                // with the name's.
                var rightY = top + max(0, nameSlot - presentation.secondaryLineHeight)
                let rightX = bounds.width - trailing - rightWidth
                for label in rightLabels {
                    label.frame = NSRect(x: rightX, y: rightY, width: rightWidth, height: presentation.secondaryLineHeight)
                    truncate(label, to: rightWidth)
                    rightY += presentation.secondaryLineHeight
                }
            }
            placeTagDotsAfterName()
        }
        if let renameField { renameField.frame = renameFrame(for: renameField) }
        updateCheckBoxVisibility()
    }

    /// The height the name takes in Tiles and Content: one line, or the rename editor's height
    /// while renaming, so the property lines move down instead of being covered by the field.
    private var nameSlotHeight: CGFloat {
        guard let configuration else { return 0 }
        let line = configuration.presentation.nameLineHeight
        guard let renameField else { return line }
        return max(line, renameFieldHeight(renameField, lineHeight: line))
    }

    private func renameFieldHeight(_ field: FileNameTextField, lineHeight: CGFloat) -> CGFloat {
        max(lineHeight + 4, ceil(field.intrinsicContentSize.height))
    }

    /// Shortens a single-line label to `width` (tail truncation of property values).
    private func truncate(_ label: ItemLabelView, to width: CGFloat) {
        guard let line = label.layout.lines.first, line.width > width else { return }
        let text = NameLabelLayout.shorten(line.text, fullName: "", font: label.font as CTFont, width: width, truncation: .tail)
        label.layout = NameLabelLayout(lines: [NameLabelLayout.Line(text: text, width: NameLabelLayout.measure(text, font: label.font as CTFont))],
                                       isTruncated: true, lineHeight: label.layout.lineHeight)
    }

    private func placeTagDotsOnFirstLine() {
        guard !tagDots.isHidden, let first = nameLabel.firstLineRect else { return }
        let size = tagDots.intrinsicContentSize
        let origin = nameLabel.convert(first.origin, to: self)
        tagDots.frame = NSRect(x: origin.x, y: origin.y + ((first.height - size.height) / 2).rounded(), width: size.width, height: size.height)
    }

    private func placeTagDotsAfterName() {
        guard !tagDots.isHidden else { return }
        let size = tagDots.intrinsicContentSize
        let textWidth = min(nameLabel.layout.widestLine, nameLabel.bounds.width)
        tagDots.frame = NSRect(x: nameLabel.frame.minX + textWidth + 4, y: nameLabel.frame.midY - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: Geometry for the controller

    /// The icon frame in the view.
    var iconFrame: NSRect { iconView.frame }

    /// The name text as drawn (drags and slow-click rename start here).
    var nameTextFrame: NSRect {
        let text = nameLabel.textRect
        guard !text.isNull else { return .zero }
        return nameLabel.convert(text, to: self)
    }

    /// Whether the name is shortened (VIEW-173).
    var isNameTruncated: Bool { nameLabel.layout.isTruncated }

    /// The highlight area of the item (selection shapes, the focus ring and the drop highlight).
    private var highlightRects: (bounds: NSRect, icon: NSRect, label: NSRect) {
        guard let configuration else { return (bounds, .zero, .zero) }
        switch configuration.presentation.style {
        case .icons:
            let label = nameTextFrame.isEmpty ? NSRect(x: nameLabel.frame.midX, y: nameLabel.frame.minY, width: 1, height: 1) : nameTextFrame
            return (bounds, iconView.frame, label)
        case .smallIcons, .list:
            let text = nameTextFrame
            let dots = tagDots.isHidden ? 0 : tagDots.frame.width + 4
            let right = max(iconView.frame.maxX, text.maxX + dots) + 4
            let left = (checkBox?.isHidden == false ? checkBox?.frame.minX : nil) ?? (iconView.frame.minX - 3)
            return (NSRect(x: left, y: 1, width: min(bounds.width, right) - left, height: bounds.height - 2), iconView.frame, text)
        case .tiles:
            return (bounds.insetBy(dx: 1, dy: 1), iconView.frame, nameTextFrame)
        case .content:
            return (bounds, iconView.frame, nameTextFrame)
        }
    }

    /// The selection shape in the view (the focus ring and the rubber band use it).
    var highlightFrame: NSRect {
        let rects = highlightRects
        guard let configuration else { return bounds }
        switch configuration.presentation.style.shape {
        case .icon: return rects.icon.insetBy(dx: -4, dy: -4).union(rects.label.insetBy(dx: -4, dy: -1))
        case .tile, .row: return rects.bounds
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let configuration, let style = itemStyle else { return }
        let rects = highlightRects
        style.drawBackground(bounds: rects.bounds, iconRect: rects.icon, labelRect: rects.label)
        if configuration.presentation.style == .content {
            configuration.separatorColor.setFill()
            NSRect(x: 8, y: bounds.maxY - 1, width: max(0, bounds.width - 16), height: 1).fill()
        }
        guard configuration.showsFocusRing, let ring = focusRingShape else { return }
        if usesSystemFocusRing {
            // The host draws the system focus ring around ``focusRingShape`` (A11Y-G048).
            if configuration.styleEnvironment.increasesContrast { FocusRingSupport.drawContrastOutline(ring) }
            return
        }
        NSColor.keyboardFocusIndicatorColor.setStroke()
        ring.lineWidth = 2
        ring.setLineDash([3, 2], count: 2, phase: 0)
        ring.stroke()
        if configuration.styleEnvironment.increasesContrast { FocusRingSupport.drawContrastOutline(ring) }
    }

    /// The host draws the system focus ring around ``focusRingShape`` instead of the item's
    /// dashed ring (Home tiles, A11Y-G048).
    var usesSystemFocusRing = false {
        didSet { if usesSystemFocusRing != oldValue { needsDisplay = true } }
    }

    /// The focus ring's shape in the view, shaped like the item (`nil` before configuration).
    var focusRingShape: NSBezierPath? {
        guard let configuration else { return nil }
        switch configuration.presentation.style.shape {
        case .icon:
            return NSBezierPath(roundedRect: highlightFrame.insetBy(dx: -1, dy: -1), xRadius: Metrics.iconSelectionCornerRadius, yRadius: Metrics.iconSelectionCornerRadius)
        case .tile:
            return NSBezierPath(roundedRect: highlightRects.bounds.insetBy(dx: 1, dy: 1), xRadius: Metrics.tileSelectionCornerRadius,
                                yRadius: Metrics.tileSelectionCornerRadius)
        case .row:
            return NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        }
    }

    // MARK: RenameEditorHost

    func showRenameEditor(_ field: FileNameTextField) {
        renameField = field
        guard let configuration else { return }
        let presentation = configuration.presentation
        field.font = presentation.nameFont
        let wraps = presentation.style.isIconStyle
        field.usesSingleLineMode = !wraps
        field.cell?.wraps = wraps
        field.cell?.isScrollable = !wraps
        field.cell?.lineBreakMode = wraps ? .byCharWrapping : .byClipping
        field.alignment = presentation.style == .icons(labelOnRight: false) ? .center : .natural
        nameLabel.isHidden = true
        tagDots.isHidden = true
        for label in lineLabels where presentation.style.isIconStyle {
            label.isHidden = true
        }
        addSubview(field)
        // Tiles and Content make room for the editor (`nameSlotHeight`), so lay out again now.
        needsLayout = true
        layoutSubtreeIfNeeded()
        field.frame = renameFrame(for: field)
        if let renameObserver { NotificationCenter.default.removeObserver(renameObserver) }
        renameObserver = NotificationCenter.default.addObserver(forName: NSControl.textDidChangeNotification, object: field, queue: .main,
                                                                using: Self.deliver { [weak self] in self?.needsLayout = true })
    }

    func hideRenameEditor(_ field: FileNameTextField) {
        field.removeFromSuperview()
        if renameField === field { renameField = nil }
        if let renameObserver { NotificationCenter.default.removeObserver(renameObserver) }
        renameObserver = nil
        nameLabel.isHidden = false
        for label in lineLabels { label.isHidden = false }
        if let configuration {
            tagDots.isHidden = !configuration.presentation.showsTagDots || configuration.item.tags.isEmpty
        }
        needsLayout = true
    }

    /// Builds notification blocks in a nonisolated context (they run on the main queue).
    private nonisolated static func deliver(_ action: @escaping @MainActor @Sendable () -> Void) -> @Sendable (Notification) -> Void {
        { _ in MainActor.assumeIsolated { action() } }
    }

    private func renameFrame(for field: FileNameTextField) -> NSRect {
        guard let configuration else { return nameLabel.frame }
        let presentation = configuration.presentation
        let label = nameLabel.frame
        switch presentation.style {
        case .icons(let labelOnRight):
            let width = labelOnRight ? label.width : max(label.width, bounds.width - 2)
            let x = labelOnRight ? label.minX - 3 : (bounds.width - width) / 2
            let fitting = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)).height ?? label.height
            let height = max(presentation.nameLineHeight + 4, ceil(fitting))
            return NSRect(x: x, y: label.minY - 2, width: width, height: height)
        case .smallIcons, .list:
            let height = renameFieldHeight(field, lineHeight: presentation.nameLineHeight)
            return NSRect(x: label.minX - 3, y: (label.midY - height / 2).rounded(), width: max(60, bounds.width - label.minX), height: height)
        case .tiles, .content:
            // The name slot is as tall as the field while renaming (see `nameSlotHeight`).
            let height = renameFieldHeight(field, lineHeight: presentation.nameLineHeight)
            let trailing = presentation.style == .content ? presentation.contentTrailingPadding : 8
            return NSRect(x: label.minX - 3, y: label.minY, width: max(60, bounds.width - label.minX - trailing + 3), height: height)
        }
    }

    /// The height the view needs to show the rename editor or the full name (VIEW-014).
    func requiredHeight(forWidth width: CGFloat) -> CGFloat {
        guard let configuration else { return bounds.height }
        let presentation = configuration.presentation
        guard presentation.style == .icons(labelOnRight: false) else { return bounds.height }
        let labelWidth = max(10, width - 2 * presentation.labelPadding)
        let full = NameLabelLayout.make(configuration.displayName, font: presentation.nameFont as CTFont, width: labelWidth, maximumLines: 0,
                                        truncation: presentation.truncation, firstLineIndent: tagDotsIndent, lineHeight: presentation.nameLineHeight)
        let info = lineLabels.first.map { $0.layout.height } ?? 0
        return presentation.labelPadding + presentation.iconSize + 4 + full.height + info + presentation.labelPadding
    }

    // MARK: Reuse

    /// Drops the content (reuse, scrolled away): the icon and thumbnail loads are cancelled.
    override func prepareForReuse() {
        super.prepareForReuse()
        if let renameField { hideRenameEditor(renameField) }
        iconView.clear()
        configuration = nil
        toolTip = nil
        nameLayoutKey = nil
    }
}

/// The collection-view item of a ``GridItemView``.
@MainActor
final class GridItem: NSCollectionViewItem {
    /// The item view.
    var itemView: GridItemView {
        if let view = view as? GridItemView { return view }
        let view = GridItemView(frame: .zero)
        self.view = view
        return view
    }

    override func loadView() {
        view = GridItemView(frame: NSRect(x: 0, y: 0, width: 80, height: 80))
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        itemView.prepareForReuse()
    }
}

/// The group header of the collection layouts (VIEW-051, VIEW-052): Details' ``GroupHeaderView``
/// (chevron, "Label (count)", the line) in a supplementary view. The collection view exposes a
/// virtual heading for it (A11Y-G006); clicks are handled by the collection view's hit testing.
@MainActor
final class GridHeaderView: NSView, NSCollectionViewElement {
    /// The header.
    let header = GroupHeaderView(frame: .zero)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        header.setAccessibilityElement(false)
        header.autoresizingMask = [.width, .height]
        header.frame = bounds
        addSubview(header)
        setAccessibilityElement(false)
    }

    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        header.frame = bounds
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        header.hasKeyboardFocus = false
    }
}
